import AppKit
import Metal
import QuartzCore
import simd
import CCore

/// What the HUD shows beyond the run itself: a line under the countdown, and the best run's score at each second.
struct RunInfo { var note = "", pace: [Float] = [] }
struct PerfSnapshot { var fps = 0.0, low = 0.0, gpuMs = 0.0, inputMs = 0.0, presentMs = 0.0 }

/// Owns the render thread. One loop does everything in latency order:
/// wait for the GPU, take a drawable, read the newest input, simulate, draw, present.
final class Engine {
    enum Mode { case idle, preview, play }
    let layer: CAMetalLayer
    private(set) var renderer: Renderer
    private let audio: Audio
    var onFinish: ((RunResult) -> Void)?
    var onThermalCap: ((Bool) -> Void)?

    private let lock = NSLock()
    private var inbox: [() -> Void] = []
    private let wake = DispatchSemaphore(value: 0)
    private let gpu = DispatchSemaphore(value: 1)     // a single frame in flight: never queue behind stale input
    private var alive = true

    // Render-thread state
    private var mode: Mode = .idle
    private var cfg = Settings()
    private var sim: Sim?, spec: ScenarioSpec?, info = RunInfo()
    private var goAt = 0.0, lastCount = 0, resumeAt = 0.0
    private var scene = SceneData()
    private var events = [fv_event](repeating: fv_event(), count: 4096)
    private var hudAt = 0.0, hudText: [HudQuad] = []
    private var refresh = 1.0 / 60
    private var pixelScale: Float = 1
    private var nextFrame = 0.0
    private var markerT = 0.0, markerKill = false, trackTick = 0.0, lastReaction: Float = 0, reactionAt = 0.0
    private struct Particle { var p: V3, v: V3, born: Double, life: Float, size: Float, color: V3, kind: Float, spin: Float }
    private var parts: [Particle] = []
    private var rng = RNG(UInt64(Date().timeIntervalSince1970 * 1000))
    private var thermal = false
    private var pilotSkill: Float?, pilot: Bot?, pilotT = 0.0

    // Timing
    private let perfLock = NSLock()
    private var frameTimes = [Double](repeating: 0, count: 2048), frameN = 0, lastStart = 0.0
    private var latSum = 0.0, latN = 0, preSum = 0.0, preN = 0, gpuSum = 0.0, gpuN = 0
    private var runFrames = 0, runLat = 0.0, runLatN = 0
    private var snap = PerfSnapshot(), snapAt = 0.0
    private var lastPresent = 0.0, budget = 0.0025
    var phases: [[Float]] = [[], [], [], [], []], trace = false
    var inflight = 1
    var bench: ((Double, Double, Double, Double) -> Void)?   // input sample, GPU done, presented, frame start

    init(layer: CAMetalLayer, audio: Audio, scale: Float) throws {
        guard let d = MTLCreateSystemDefaultDevice() else { throw NSError(domain: "Fovea", code: 1, userInfo: [NSLocalizedDescriptionKey: "No Metal GPU found"]) }
        self.layer = layer; self.audio = audio
        renderer = try Renderer(device: d, scale: scale); pixelScale = scale
        layer.device = d; layer.pixelFormat = Renderer.format; layer.framebufferOnly = true
        layer.isOpaque = true; layer.maximumDrawableCount = 3; layer.allowsNextDrawableTimeout = true
        layer.presentsWithTransaction = false; layer.colorspace = nil      // no colour matching pass
        let t = Thread { [unowned self] in self.loop() }
        t.name = "fovea.render"; t.stackSize = 4 << 20; t.start()
    }

    private func post(_ f: @escaping () -> Void) { lock.lock(); inbox.append(f); lock.unlock(); wake.signal() }
    func shutdown() { alive = false; wake.signal() }

    // MARK: commands (any thread)
    func apply(_ s: Settings) {
        post { [self] in
            cfg = s
            layer.displaySyncEnabled = mode == .preview || s.video.mode == .vsync
            gpu.wait(); gpu.signal()                       // nothing may still be using the old resources
            do { try renderer.configure(target: s.target, arena: s.arena, samples: s.video.msaa) } catch { NSLog("Fovea renderer: \(error)") }
            sim?.autoFire = s.aim.autoFire
            if mode == .preview, let q = sim, q.shape != s.target.shape { sim = Sim(q.spec, seed: 11, shape: s.target.shape); sim!.look(-17, 0); sim!.start(at: fv_now()) }
        }
    }
    func display(refresh r: Double, scale: Float) {
        post { [self] in refresh = 1 / max(r, 30); pixelScale = scale; gpu.wait(); gpu.signal(); renderer.setScale(scale) }
    }
    func play(_ s: ScenarioSpec, seed: UInt64 = UInt64.random(in: 0..<UInt64.max), info: RunInfo = RunInfo()) {
        post { [self] in
            spec = s; self.info = info; sim = Sim(s, seed: seed, shape: cfg.target.shape); sim!.autoFire = cfg.aim.autoFire
            let now = fv_now()
            sim!.rebase(to: now); goAt = now + Double(cfg.hud.countdown); lastCount = 0; resumeAt = 0
            parts.removeAll(); fv_input_clear(); mode = .play
            runFrames = 0; runLat = 0; runLatN = 0; frameN = 0; lastStart = 0
            layer.displaySyncEnabled = cfg.video.mode == .vsync
        }
    }
    func pause() { post { [self] in if mode == .play { sim?.release(); mode = .idle } } }
    func resume() {
        post { [self] in
            guard let s = sim else { return }
            let now = fv_now(); fv_input_clear(); s.keys = SIMD4()
            if s.running { resumeAt = now + 1 } else { goAt = now + Double(cfg.hud.countdown); lastCount = 0 }
            s.rebase(to: now); mode = .play; lastStart = 0
        }
    }
    func stop() { post { [self] in mode = .idle; sim = nil } }
    /// Live scene behind the customisation page.
    func preview(_ s: ScenarioSpec?) {
        post { [self] in
            guard let s else { if mode == .preview { mode = .idle; sim = nil }; return }
            sim = Sim(s, seed: 11, shape: cfg.target.shape); sim!.look(-17, 0); sim!.start(at: fv_now()); spec = s
            mode = .preview; layer.displaySyncEnabled = true; parts.removeAll()
        }
    }
    func setInflight(_ n: Int) { post { [self] in while inflight < n { gpu.signal(); inflight += 1 }; while inflight > n { gpu.wait(); inflight -= 1 } } }
    /// Copies the current frame off screen, for tests.
    func grab(_ w: Int, _ h: Int, _ done: @escaping (CGImage?) -> Void) {
        post { [self] in
            gpu.wait(); gpu.signal()
            var img: CGImage?
            if let s = sim { build(s, fv_now(), Float(w), Float(h)); img = renderer.snapshot(scene, w, h) }
            DispatchQueue.main.async { done(img) }
        }
    }
    /// Plays a scenario with the simulated player on a virtual clock and hands back every frame, for demo clips.
    func record(_ sp: ScenarioSpec, _ s: Settings, skill: Float, seed: UInt64, from: Double, secs: Double, fps: Double, w: Int, h: Int, _ frame: @escaping (CGImage) -> Void) {
        let done = DispatchSemaphore(value: 0)
        post { [self] in
            cfg = s; cfg.hud.countdown = 0
            try! renderer.configure(target: s.target, arena: s.arena, samples: s.video.msaa)
            var t = fv_now(); goAt = t; hudAt = 0; markerT = 0; reactionAt = 0; resumeAt = 0; lastCount = 0; parts.removeAll()
            spec = sp; sim = Sim(sp, seed: seed, shape: s.target.shape); sim!.rebase(to: t); pilotSkill = skill; pilot = nil; mode = .play
            let sub = 6, dt = 1 / fps / Double(sub)
            for _ in 0..<Int(from / dt) { t += dt; simulate(0, t) }
            for _ in 0..<Int(secs * fps) {
                for _ in 0..<sub { t += dt; simulate(0, t) }
                autoreleasepool { build(sim!, t, Float(w), Float(h)); if let i = renderer.snapshot(scene, w, h) { frame(i) } }
            }
            mode = .idle; sim = nil; pilotSkill = nil; done.signal()
        }
        done.wait()
    }
    struct Probe { var yaw: Float = 0, pitch: Float = 0, shots = 0, elapsed = 0.0, running = false, playing = false, kills = 0 }
    func probe() -> Probe {
        let s = DispatchSemaphore(value: 0); var p = Probe()
        post { [self] in if let q = sim { p = Probe(yaw: q.camYaw, pitch: q.camPitch, shots: q.shots, elapsed: q.elapsed, running: q.running, playing: mode == .play, kills: q.kills) }; s.signal() }
        s.wait(); return p
    }
    func autopilot(_ skill: Float?) { post { [self] in pilotSkill = skill; pilot = nil } }
    func resetFrames() { post { [self] in frameN = 0; lastStart = 0; snapAt = 0; phases = [[], [], [], [], []] } }
    func setThermal(_ hot: Bool) { post { [self] in thermal = hot } }
    var perf: PerfSnapshot { perfLock.lock(); defer { perfLock.unlock() }; return snap }

    // MARK: loop
    private func loop() {
        _ = fv_thread_boost()
        while alive {
            autoreleasepool {
                lock.lock(); let jobs = inbox; inbox.removeAll(); lock.unlock()
                jobs.forEach { $0() }
                if mode == .idle || sim == nil { wake.wait(); return }
                frame()
            }
        }
    }

    private var cap: Double {
        if mode == .preview { return 1 / 100 }
        if thermal && cfg.video.thermalGuard { return max(refresh / 1.5, 1 / 300) }
        switch cfg.video.mode {
        case .auto: return refresh / 2.5       // just under the display's limit of three swaps per refresh, where stalls begin
        case .capped: return 1 / Double(max(cfg.video.cap, 30))
        default: return 0
        }
    }

    private func frame() {
        let p0 = trace ? fv_now() : 0
        gpu.wait()
        let p1 = trace ? fv_now() : 0
        // Pace before touching input, never after.
        if cfg.video.mode == .vsync && mode == .play && lastPresent > 0 {
            // Start just early enough to make the next refresh, so input is as fresh as possible.
            let now = fv_now(), n = ceil((now + budget - lastPresent) / refresh)
            fv_sleep_until(lastPresent + n * refresh - budget)
        } else if cap > 0 {
            let now = fv_now(); if nextFrame < now - cap { nextFrame = now }
            fv_sleep_until(nextFrame); nextFrame += cap
        }
        guard let d = layer.nextDrawable() else { gpu.signal(); return }
        let p2 = trace ? fv_now() : 0

        let n = Int(fv_input_drain(&events, Int32(events.count)))
        let now = fv_now()
        var newest = 0.0
        for i in 0..<n where events[i].kind == FV_MOVE || events[i].kind == FV_FIRE_DOWN { newest = max(newest, events[i].t) }
        simulate(n, now)
        guard let sim else { gpu.signal(); return }
        build(sim, now, Float(d.texture.width), Float(d.texture.height))
        let p3 = trace ? fv_now() : 0
        guard let cb = renderer.encode(scene, to: d.texture) else { gpu.signal(); return }
        let start = now, sampled = newest
        cb.addCompletedHandler { [self] c in
            let done = fv_now()
            gpu.signal()
            perfLock.lock()
            gpuSum += c.gpuEndTime - c.gpuStartTime; gpuN += 1
            if sampled > 0 { latSum += done - sampled; latN += 1; runLat += done - sampled; runLatN += 1 }
            perfLock.unlock()
        }
        if cfg.video.mode == .vsync || bench != nil {
            d.addPresentedHandler { [self] p in
                let t = p.presentedTime; if t <= 0 { return }
                perfLock.lock()
                if cfg.video.mode == .vsync && lastPresent > 0 {
                    // Missed the intended refresh: leave more room. Otherwise creep closer to the deadline.
                    budget = t - lastPresent > refresh * 1.5 ? min(budget + 0.0003, refresh * 0.85) : max(budget - 0.0000015, 0.0010)
                }
                lastPresent = t; perfLock.unlock()
                bench?(start, 0, t, start)
            }
        }
        cb.present(d); cb.commit()
        if trace && p0 > 0 {
            let p4 = fv_now()
            for (i, v) in [p1 - p0, p2 - p1, p3 - p2, p4 - p3, p4 - p0].enumerated() { phases[i].append(Float(v * 1000)) }
        }
        measure(now)
    }

    private func measure(_ now: Double) {
        if lastStart > 0 { frameTimes[frameN % 2048] = now - lastStart; frameN += 1; runFrames += 1 }
        lastStart = now
        if now - snapAt > 0.25 && frameN > 10 {
            snapAt = now
            // The last two seconds of frames, so the reading follows what is happening now.
            var recent: [Double] = [], span = 0.0
            for i in 0..<min(frameN, 2048) { let f = frameTimes[(frameN - 1 - i) % 2048]; recent.append(f); span += f; if span > 2 { break } }
            let n = recent.count, t = recent.sorted()
            let avg = t.reduce(0, +) / Double(n), worst = t.suffix(max(n / 100, 1)), low = worst.reduce(0, +) / Double(worst.count)
            perfLock.lock()
            snap = PerfSnapshot(fps: 1 / avg, low: 1 / low, gpuMs: gpuN > 0 ? gpuSum / Double(gpuN) * 1000 : 0, inputMs: latN > 0 ? latSum / Double(latN) * 1000 : snap.inputMs)
            gpuSum = 0; gpuN = 0; latSum = 0; latN = 0
            perfLock.unlock()
        }
    }

    // MARK: input and simulation
    private func simulate(_ n: Int, _ now: Double) {
        guard let s = sim else { return }
        if mode == .preview { let dt = Float(now - s.now); s.advance(to: now); if s.spec.fire == .beam { s.demo(min(dt, 0.05)) }; drainSim(s, now, silent: true); if s.elapsed > s.spec.duration - 1 { sim = Sim(s.spec, seed: 11, shape: cfg.target.shape); sim!.look(-17, 0); sim!.start(at: now) }; return }
        let k = Float(cfg.aim.degPerCount), kp = cfg.aim.invertY ? -k : k
        let frozen = resumeAt > now
        if resumeAt > 0 && !frozen { s.rebase(to: max(resumeAt, s.now)); resumeAt = 0 }
        if !s.running {
            let left = goAt - now, c = Int(ceil(left))
            if c != lastCount && c > 0 && c <= 5 { lastCount = c; audio.play(.count) }
            if left <= 0 { s.start(at: goAt); audio.play(.go, gain: 0.8) }
        }
        for i in 0..<n {
            let e = events[i], t = min(max(e.t, s.now), now)
            // Advance to the instant of each event, so a shot is judged where things were at the click.
            if s.running && !frozen { s.advance(to: t) } else if !frozen { s.idle(to: t) }
            switch Int(e.kind) {
            case Int(FV_MOVE): s.look(e.dx * k, e.dy * kp)
            case Int(FV_FIRE_DOWN): if s.running && !frozen { s.press() } else { s.firing = true }
            case Int(FV_FIRE_UP): s.release()
            default:
                let on: Float = Int(e.kind) == Int(FV_KEY_DOWN) ? 1 : 0
                switch e.code { case 13, 126: s.keys.x = on; case 0, 123: s.keys.y = on; case 1, 125: s.keys.z = on; case 2, 124: s.keys.w = on; default: break }
            }
        }
        if frozen { return }
        if s.running { s.advance(to: now) } else { s.idle(to: now) }
        if let k = pilotSkill, s.running {
            if pilot?.sim !== s { pilot = Bot(s, skill: k, seed: 4); pilotT = now }
            pilot!.step(Float(min(now - pilotT, 0.05))); pilotT = now
        }
        if s.spec.fire == .beam && s.onTarget && cfg.sound.tracking && now - trackTick > 0.055 { trackTick = now; audio.play(.track, gain: 0.8) }
        drainSim(s, now, silent: false)
        if s.finished { finish(s) }
    }

    private func finish(_ s: Sim) {
        var r = s.result(cfg.aim)
        perfLock.lock()
        r.fps = Double(runFrames) / max(s.elapsed + (cfg.hud.countdown > 0 ? Double(cfg.hud.countdown) : 0), 1); r.latency = runLatN > 0 ? runLat / Double(runLatN) * 1000 : 0
        perfLock.unlock()
        r.custom = Catalog.byId[s.spec.id] == nil
        audio.play(.end); mode = .idle
        DispatchQueue.main.async { [self] in onFinish?(r) }
    }

    private func drainSim(_ s: Sim, _ now: Double, silent: Bool) {
        func pan(_ p: V3) -> Float { let (_, r, _) = Renderer.basis(s.camYaw, 0); return clampf(simd_dot(simd_normalize(p - s.eye), r) * 1.2, -1, 1) }
        for e in s.events {
            switch e {
            case .hit(let p, _): markerT = now; markerKill = false; if !silent { audio.play(.hit, pan: pan(p)) }
            case .kill(let p, let tint, let r):
                markerT = now; markerKill = true
                if !silent { audio.play(cfg.sound.kill == .none ? .hit : .kill, pan: pan(p), rate: cfg.sound.streakPitch ? 1 + 0.02 * Float(min(s.streak, 24)) : 1) }
                burst(p, tint, r, now)
            case .miss: if !silent && cfg.sound.miss { audio.play(.miss) }
            case .decoy: if !silent { audio.play(.early) }
            case .early: if !silent { audio.play(.early) }
            case .escape: if !silent && cfg.sound.miss { audio.play(.escape) }
            case .reaction(let ms): lastReaction = ms; reactionAt = now
            case .spawn: break
            }
        }
        s.events.removeAll(keepingCapacity: true)
    }

    // MARK: scene
    private func color(_ tint: Float, _ decoy: Bool) -> V3 {
        let l = cfg.target
        if decoy { return l.decoy.linear }
        switch l.coloring {
        case .single: return l.color.linear
        case .duo: return tint < 0.5 ? l.color.linear : l.second.linear
        case .rainbow: return RGB.hue(tint, s: 0.86).linear
        }
    }
    private func burst(_ p: V3, _ tint: Float, _ r: Float, _ now: Double) {
        guard cfg.target.kill != .none, parts.count < 1500 else { return }
        let c = color(tint, false)
        if cfg.target.kill == .ring { parts.append(Particle(p: p, v: V3(), born: now, life: 0.28, size: r, color: c, kind: 2, spin: 0)); return }
        let confetti = cfg.target.kill == .confetti
        for _ in 0..<(confetti ? 22 : 14) {
            var v = V3(rng.gauss(), rng.gauss(), rng.gauss()); v = simd_normalize(v + V3(1e-4, 0, 0)) * r * rng.r(5, 16)
            if confetti { v.y += r * 6 }
            parts.append(Particle(p: p, v: v, born: now, life: confetti ? rng.r(0.35, 0.7) : rng.r(0.16, 0.34), size: r * (confetti ? rng.r(0.10, 0.2) : rng.r(0.07, 0.16)),
                                  color: confetti ? RGB.hue(rng.u(), s: 0.7).linear : c, kind: 1, spin: rng.r(-12, 12)))
        }
    }

    static func build(_ sim: Sim, look l: TargetLook, color: (Float, Bool) -> V3, now: Double, into s: inout SceneData) {
        s.yaw = sim.camYaw; s.pitch = sim.camPitch; s.eye = sim.eye; s.roomMin = sim.roomMin; s.roomMax = sim.roomMax
        s.spheres.removeAll(keepingCapacity: true); s.solids.removeAll(keepingCapacity: true); s.sprites.removeAll(keepingCapacity: true)
        let body = sim.spec.body
        if l.shadow {
            for t in sim.targets where t.born <= now {
                let h = body == .ball ? t.pos.y - sim.roomMin.y : t.lift, r: Float = body == .ball ? t.r : 0.42
                let a = 0.5 * max(0, 1 - h / 9); if a > 0.02 { s.sprites.append(Sprite(p: SIMD4(t.pos.x, sim.roomMin.y + 0.02, t.pos.z, r * (1.5 + h * 0.12)), color: SIMD4(0, 0, 0, a), k: SIMD4(4, 0, 0, 1))) }
            }
        }
        for t in sim.targets where t.born <= now {
            let age = Float(now - t.born), c = color(t.tint, t.decoy)
            // Growth and fade are cosmetic and finish within a tenth of a second.
            let grow: Float = l.spawn == .pop && sim.elapsed > 0 ? 0.55 + 0.45 * min(age / 0.07, 1) : 1
            let al: Float = l.spawn == .fade && sim.elapsed > 0 ? 0.25 + 0.75 * min(age / 0.1, 1) : 1
            let hp = t.hp / t.hpMax, fx = SIMD4<Float>(t.flash, hp, t.tint, 1)
            if l.glow > 0 {
                let p = body == .ball ? t.pos : t.pos + V3(0, 1.05, 0), r: Float = body == .ball ? t.r : 0.75
                s.sprites.append(Sprite(p: SIMD4(p, r * (1.8 + 1.6 * l.glow)), color: SIMD4(c * l.glow * 0.9 * al, 0), k: SIMD4(0, 0, 0, 1)))
            }
            if body == .ball {
                let i = Instance(a: SIMD4(t.pos, t.r * grow), b: SIMD4(t.pos, l.shape == .sphere ? 0 : 1), color: SIMD4(c, al), fx: fx)
                if l.shape == .sphere { s.spheres.append(i) } else { s.solids.append(i) }
            } else {
                for m in sim.limbs(t) {
                    s.spheres.append(Instance(a: SIMD4(sim.limbWorld(t, m.a), m.r), b: SIMD4(sim.limbWorld(t, m.b), 0),
                                              color: SIMD4(m.head ? l.head.linear : (sim.spec.headOnly ? c * 0.35 : c), al), fx: SIMD4(t.flash, hp, t.tint, 0)))
                }
            }
            if l.health == .bar && sim.spec.hp > 0 && sim.spec.fire == .beam && hp < 0.999 {
                let r: Float = body == .ball ? t.r : 0.5, y: Float = body == .ball ? t.r * 1.45 : 2.05
                s.sprites.append(Sprite(p: SIMD4(t.pos + V3(0, y, 0), r * 0.95), color: SIMD4(c, 1), k: SIMD4(3, hp, 0, 0.11)))
            }
        }
    }

    private func build(_ sim: Sim, _ now: Double, _ w: Float, _ h: Float) {
        Self.build(sim, look: cfg.target, color: color, now: now, into: &scene)
        scene.vfov = Float(cfg.aim.verticalFOV); scene.time = Float(now.truncatingRemainder(dividingBy: 1000))
        parts.removeAll { Float(now - $0.born) > $0.life }
        for p in parts {
            let a = Float(now - p.born), f = 1 - a / p.life
            if p.kind == 2 { scene.sprites.append(Sprite(p: SIMD4(p.p, p.size * (1 + 1.6 * (1 - f * f))), color: SIMD4(p.color * f, f * 0.6), k: SIMD4(2, 0.16 * f, 0, 1))) }
            else {
                let q = p.p + p.v * a * (1 - 0.5 * a / p.life) - V3(0, 4 * a * a, 0)
                scene.sprites.append(Sprite(p: SIMD4(q, p.size * f), color: SIMD4(p.color, 1), k: SIMD4(1, 0, p.spin * a, 0.7)))
            }
        }
        scene.hud.removeAll(keepingCapacity: true)
        if mode == .preview {
            // Shifted right: the left side of the window holds the controls.
            Self.crosshair(cfg.cross, cx: (w * 0.66).rounded(), cy: (h * 0.5).rounded(), scale: pixelScale, into: &scene.hud); return
        }
        hud(sim, now, w, h)
    }

    static func crosshair(_ c: Crosshair, cx: Float, cy: Float, scale k: Float, into out: inout [HudQuad]) {
        let col = SIMD4<Float>(c.color.linear, c.opacity), dark = SIMD4<Float>(0, 0, 0, c.opacity * 0.85), o = c.outline * k
        let t = max((c.thickness * k).rounded(), 1), g = (c.gap * k).rounded(), s = (c.size * k).rounded()
        var bars: [SIMD4<Float>] = [], dots: [(Float, Float)] = []
        func add(_ q: SIMD4<Float>, _ kind: SIMD4<Float>) {
            if o > 0 { var k2 = kind; if kind.x == 3 { k2.y += 2 * o }; out.append(HudQuad(rect: SIMD4(q.x, q.y, q.z + o, q.w + o), color: dark, k: k2)) }
        }
        switch c.style {
        case .cross, .tee:
            if s > 0 {
                bars = [SIMD4(cx - g - s / 2, cy, s / 2, t / 2), SIMD4(cx + g + s / 2, cy, s / 2, t / 2), SIMD4(cx, cy + g + s / 2, t / 2, s / 2)]
                if c.style == .cross { bars.append(SIMD4(cx, cy - g - s / 2, t / 2, s / 2)) }
            }
            if c.dot { bars.append(SIMD4(cx, cy, t / 2, t / 2)) }
            for b in bars { add(b, SIMD4()) }
            for b in bars { out.append(HudQuad(rect: b, color: col)) }
        case .dot: dots = [(max(s / 2, 1), 2)]
        case .circle, .circleDot:
            let r = g + s, q = SIMD4<Float>(cx, cy, r + 1, r + 1); add(q, SIMD4(3, t, 0, 0)); out.append(HudQuad(rect: q, color: col, k: SIMD4(3, t, 0, 0)))
            if c.style == .circleDot || c.dot { dots = [(max(t * 0.9, 1), 2)] }
        case .chevron:
            for sg: Float in [-1, 1] { let b = SIMD4<Float>(cx + sg * s * 0.36, cy + g * 0.4 + s * 0.36, s * 0.56, t / 2); add(b, SIMD4(0, 0, sg * .pi / 4, 0)) }
            for sg: Float in [-1, 1] { out.append(HudQuad(rect: SIMD4(cx + sg * s * 0.36, cy + g * 0.4 + s * 0.36, s * 0.56, t / 2), color: col, k: SIMD4(0, 0, sg * .pi / 4, 0))) }
            if c.dot { dots = [(max(t * 0.8, 1), 2)] }
        }
        for d in dots { let q = SIMD4<Float>(cx, cy, d.0 + 0.5, d.0 + 0.5); add(q, SIMD4(d.1, 0, 0, 0)); out.append(HudQuad(rect: q, color: col, k: SIMD4(d.1, 0, 0, 0))) }
    }

    private func hud(_ s: Sim, _ now: Double, _ w: Float, _ h: Float) {
        let k = pixelScale * cfg.hud.scale, A = renderer.atlas, cx = (w / 2).rounded(), cy = (h / 2).rounded()
        let white = SIMD4<Float>(0.93, 0.92, 0.88, 1), dim = SIMD4<Float>(0.93, 0.92, 0.88, 0.55), panel = SIMD4<Float>(0.004, 0.005, 0.006, 0.62)
        // Text only changes a few times a second, so it is laid out then and reused.
        if now - hudAt > 0.05 || !s.running {
            hudAt = now; hudText.removeAll(keepingCapacity: true)
            let top = 14 * k, ph = 46 * k
            var items: [(String, String)] = [], ahead: Int?
            if cfg.hud.accuracy { items.append(s.spec.score == .track ? ("ON TARGET", "\(Int((s.accuracy * 100).rounded()))%") : ("ACCURACY", "\(Int((s.accuracy * 100).rounded()))%")) }
            if cfg.hud.timer { let l = max(0, Int(ceil(s.spec.duration - s.elapsed))); items.append(("TIME", String(format: "%d:%02d", l / 60, l % 60))) }
            if cfg.hud.score { items.append(("SCORE", "\(Int(s.score.rounded()))")) }
            if cfg.hud.pace, !info.pace.isEmpty, s.spec.score != .reaction, s.running {
                // The best run's score at this moment, between its per-second marks.
                let v = info.pace, e = Float(s.elapsed), i = min(Int(e), v.count), a = i > 0 ? v[i - 1] : 0, b = i < v.count ? v[i] : a
                let d = Int((Float(s.score) - (a + (b - a) * (e - Float(i)))).rounded()); items.append(("VS BEST", (d > 0 ? "+" : "") + "\(d)")); ahead = d
            }
            let cw = 118 * k, tw = cw * Float(items.count)
            if !items.isEmpty { hudText.append(HudQuad(rect: SIMD4(cx, top + ph / 2, tw / 2, ph / 2), color: panel, k: SIMD4(4, 9 * k, 0, 0))) }
            for (i, it) in items.enumerated() {
                let x = cx - tw / 2 + cw * (Float(i) + 0.5)
                A.draw(it.0, x, top + 5 * k, .small, dim, align: 0.5, into: &hudText); A.draw(it.1, x, top + 18 * k, .medium, it.0 == "VS BEST" && ahead != 0 ? (ahead! > 0 ? SIMD4(0.25, 0.9, 0.5, 1) : SIMD4(1, 0.45, 0.25, 1)) : white, align: 0.5, into: &hudText)
            }
            if s.spec.move != .none {
                let ok = s.strafeOK, m = s.spec.move == .moving ? (ok ? "MOVING" : "KEEP MOVING") : (s.targets.isEmpty ? "RUN TO CALL A TARGET" : (ok ? "STEADY" : "STOP TO SHOOT"))
                A.draw(m, cx, h - 58 * k, .medium, ok ? SIMD4(0.25, 0.9, 0.5, 0.95) : SIMD4(1, 0.45, 0.15, 0.95), align: 0.5, into: &hudText)
            }
            if s.spec.score == .reaction && now - reactionAt < 0.9 && lastReaction > 0 { A.draw("\(Int(lastReaction.rounded())) ms", cx, cy + 46 * k, .medium, white, align: 0.5, into: &hudText) }
            if cfg.hud.perf {
                let p = perf
                let t = "\(Int(p.fps.rounded())) fps   1% low \(Int(p.low.rounded()))   input to frame " + (p.inputMs > 0 ? String(format: "%.1f ms", p.inputMs) : "--")
                let tw = A.width(t, .small) / 2 + 9 * k
                hudText.append(HudQuad(rect: SIMD4(8 * k + tw, h - 20 * k, tw, 12 * k), color: panel, k: SIMD4(4, 6 * k, 0, 0)))
                A.draw(t, 17 * k, h - 27 * k, .small, SIMD4(0.93, 0.92, 0.88, 0.8), into: &hudText)
            }
            if !s.running || resumeAt > now {
                let l = s.running ? resumeAt - now : goAt - now
                if l > 0 { A.draw("\(Int(ceil(l)))", cx, cy - 190 * k, .huge, white, align: 0.5, into: &hudText) }
                let hint = s.spec.lockView ? "Click as it crosses. Your view is locked." : (s.spec.spawn == .aim ? "Click when the target appears." : (s.spec.move != .none ? (s.spec.fire == .beam && !cfg.aim.autoFire ? "W A S D to move, hold click to fire" : "W A S D to move") : (s.spec.fire == .beam && !cfg.aim.autoFire ? "Hold click to fire" : "")))
                let note = s.running ? "" : info.note
                let tw = max(A.width(s.spec.name, .large), A.width(hint, .medium), A.width(note, .small)) / 2 + 26 * k, th = (56 + (hint.isEmpty ? 0 : 32) + (note.isEmpty ? 0 : 26)) * k
                hudText.append(HudQuad(rect: SIMD4(cx, cy + 64 * k + th / 2, tw, th / 2), color: panel, k: SIMD4(4, 10 * k, 0, 0)))
                A.draw(s.spec.name, cx, cy + 70 * k, .large, white, align: 0.5, into: &hudText)
                if !hint.isEmpty { A.draw(hint, cx, cy + 114 * k, .medium, dim, align: 0.5, into: &hudText) }
                if !note.isEmpty { A.draw(note, cx, cy + (hint.isEmpty ? 114 : 146) * k, .small, SIMD4(0.93, 0.92, 0.88, 0.8), align: 0.5, into: &hudText) }
            }
        }
        scene.hud.append(contentsOf: hudText)
        Self.crosshair(cfg.cross, cx: cx, cy: cy, scale: pixelScale, into: &scene.hud)
        let m = Float(now - markerT)
        if cfg.cross.hitmarker && m < 0.13 {
            let a = 1 - m / 0.13, r = (cfg.cross.gap + cfg.cross.size + 5) * pixelScale, c: SIMD4<Float> = markerKill ? SIMD4(1, 0.13, 0.05, a) : SIMD4(1, 1, 1, a)
            for i in 0..<4 { let an = Float(i) * .pi / 2 + .pi / 4; scene.hud.append(HudQuad(rect: SIMD4(cx + cosf(an) * r, cy + sinf(an) * r, 4.5 * pixelScale, 1 * pixelScale), color: c, k: SIMD4(0, 0, an, 0))) }
        }
    }
}
