import Foundation
import simd

/// A simulated player used for tests, previews and rank estimates. It sees the world late,
/// flicks with speed-dependent error, corrects, and tracks with a lagging controller.
final class Bot {
    let sim: Sim
    private let k: Float                 // skill 0...1
    private var rng: RNG
    private var t: Float = 0
    private var targetId = -1
    private var hist: [(t: Float, p: V3)] = []
    private var drift = SIMD2<Float>()
    private enum Phase { case choose(Float), flick, settle(Float) }
    private var phase: Phase = .choose(0.1)
    private var from = SIMD2<Float>(), to = SIMD2<Float>(), t0: Float = 0, mt: Float = 0
    private var camV = SIMD2<Float>()
    private var tremor = SIMD2<Float>()
    private var strafe: Float = 1, strafeT: Float = 0
    private var clickAt: Float = -1
    private var seen: [Int: Float] = [:]
    private var visibleSince: Float = -1

    init(_ sim: Sim, skill: Float, seed: UInt64) { self.sim = sim; k = skill; rng = RNG(seed &* 7919 &+ 13) }
    private func mix(_ a: Float, _ b: Float) -> Float { a + (b - a) * k }
    private var cam: SIMD2<Float> { SIMD2(sim.camYaw, sim.camPitch) }
    private func delta(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> SIMD2<Float> { SIMD2(wrap180(a.x - b.x), a.y - b.y) }
    private func set(_ p: SIMD2<Float>) { let d = delta(p, cam); sim.look(d.x, d.y) }

    /// Call once per control step, after the simulation has advanced by `dt`.
    func step(_ dt: Float) {
        t += dt
        let spec = sim.spec
        for x in sim.targets where seen[x.id] == nil && x.born <= sim.now { seen[x.id] = t }
        footwork(dt)
        tremor += (-tremor * 9 * dt) + SIMD2(rng.gauss(), rng.gauss()) * mix(26, 6) * sqrtf(dt)
        if spec.lockView { return timing() }
        if spec.spawn == .aim { return react() }

        let react = mix(0.25, 0.15)
        if !sim.targets.contains(where: { $0.id == targetId }) {
            targetId = -1; hist.removeAll()
            if case .choose = phase {} else { phase = .choose(t + mix(0.10, 0.03)) }
        }
        if targetId < 0 {
            camV *= max(0, 1 - 18 * dt)
            guard case .choose(let at) = phase, t >= at else { return }
            var best: Target?, bd = Float.infinity
            for x in sim.targets where !x.decoy && t - (seen[x.id] ?? t) >= react {
                let d = simd_length(delta(sim.aimPoint(x), cam)); if d < bd { bd = d; best = x }
            }
            guard let b = best else { return }
            targetId = b.id
            if spec.fire == .click { flick(b, lead: true) }
            hist = [(t, sim.aimWorld(b))]
            if spec.fire == .beam { return }
        }
        guard let x = sim.targets.first(where: { $0.id == targetId }) else { return }
        hist.append((t, sim.aimWorld(x))); if hist.count > 160 { hist.removeFirst(40) }
        if spec.fire == .beam { if !sim.firing { sim.press() }; track(dt) } else { click(x, dt) }
    }

    private func seenAt(_ ago: Float) -> SIMD2<Float> {
        // The target is seen late, but players always know where their own body is.
        for h in hist.reversed() where h.t <= t - ago { return sim.angles(h.p) }
        return hist.first.map { sim.angles($0.p) } ?? cam
    }
    private func velocity(_ ago: Float) -> SIMD2<Float> {
        let w: Float = 0.04
        return delta(seenAt(ago), seenAt(ago + w)) / w
    }

    /// How fast the view must turn to cancel the player's own strafing.
    private var selfTurn: SIMD2<Float> {
        guard sim.spec.move != .none, let h = hist.last else { return SIMD2() }
        return delta(sim.angles(h.p - sim.vel * 0.01), sim.angles(h.p)) / 0.01 * mix(0.8, 0.98)
    }
    private func track(_ dt: Float) {
        let lag = mix(0.19, 0.115)
        // Predictable paths can be anticipated; reactive ones cannot.
        let acc = sim.spec.type == .smooth || sim.spec.type == .control ? (velocity(lag) - velocity(lag + 0.05)) / 0.05 * mix(0.5, 0.95) * (sim.spec.type == .control ? 0.6 : 1) : SIMD2()
        let v = velocity(lag) + acc * lag
        let speed = simd_length(v) + simd_length(selfTurn) * 0.5
        // Attention wanders slowly around the target, more so at speed.
        let spread = mix(1.25, 0.38) + speed * mix(0.030, 0.0105)
        drift += -drift * 3.2 * dt + SIMD2(rng.gauss(), rng.gauss() * 0.7) * spread * sqrtf(2 * 3.2 * dt)
        let p = seenAt(lag) + (v - acc * lag * 0.5) * lag * mix(0.85, 1) + drift
        let e = delta(p, cam), d = simd_length(e)
        var want = v * mix(0.88, 1) + selfTurn + e * mix(6, 12)
        let cap = mix(220, 520) * min(1, 0.35 + d / 25), l = simd_length(want)
        if l > cap { want *= cap / l }
        let dv = want - camV, m = simd_length(dv), a = mix(2600, 7000) * dt
        camV += m > a ? dv / m * a : dv
        set(cam + (camV + tremor * (1 + simd_length(camV) * 0.012)) * dt)
    }

    private var gravity: Float { sim.spec.motion == .toss || sim.spec.motion == .hop ? sim.spec.accel : 0 }
    private func flick(_ x: Target, lead: Bool) {
        let a = sim.aimPoint(x), r = sim.aimRadius(x)
        let d0 = simd_length(delta(a, cam))
        mt = mix(0.10, 0.055) + mix(0.105, 0.062) * log2f(d0 / max(r * 2, 0.05) + 1)
        let v = SIMD2(x.vy, x.vp)
        from = cam
        let goal = a + v * mt * mix(0.75, 1.0) - SIMD2(0, 0.5 * gravity * mt * mt) * mix(0.6, 1)
        let d = delta(goal, cam), n = simd_length(d)
        let s = n * mix(0.10, 0.045) + mix(0.10, 0.03)
        let u = n > 0.01 ? d / n : SIMD2(1, 0)
        to = cam + d + u * rng.gauss() * s + SIMD2(-u.y, u.x) * rng.gauss() * s * 0.45
        t0 = t; phase = .flick
    }
    private func click(_ x: Target, _ dt: Float) {
        switch phase {
        case .choose: flick(x, lead: true)
        case .flick:
            let s = min((t - t0) / mt, 1), q = s * s * s * (10 - 15 * s + 6 * s * s)
            set(from + (to - from) * q)
            if s >= 1 { phase = .settle(t + mix(0.10, 0.05)) }
        case .settle(let at):
            set(cam + (velocity(0.12) * mix(0.8, 1) + selfTurn - SIMD2(0, gravity * 0.14) + tremor * 0.6) * dt)
            guard t >= at else { return }
            let e = simd_length(delta(sim.aimPoint(x), cam))
            if e < sim.aimRadius(x) * mix(1.12, 0.92) {
                if sim.strafeOK { sim.press(); sim.release(); phase = .settle(t + mix(0.16, 0.10)) }
            } else { flick(x, lead: false) }
        }
    }
    private func timing() {
        guard let x = sim.targets.first else { clickAt = -1; targetId = -1; return }
        if targetId != x.id {
            targetId = x.id
            let left = abs(wrap180(x.yaw - sim.camYaw)) / max(abs(x.vy), 1)
            clickAt = t + left + rng.gauss() * mix(0.055, 0.016)
        }
        if clickAt > 0 && t >= clickAt { sim.press(); sim.release(); clickAt = -1 }
    }
    private func react() {
        guard let x = sim.targets.first else { targetId = -1; return }
        if targetId != x.id { targetId = x.id; clickAt = t + mix(0.30, 0.165) + abs(rng.gauss()) * mix(0.05, 0.02) }
        if t >= clickAt { sim.press(); sim.release() }
    }
    private func footwork(_ dt: Float) {
        guard sim.spec.move != .none else { return }
        strafeT -= dt
        if strafeT <= 0 { strafe = -strafe; strafeT = rng.r(0.5, 0.9) }
        if sim.spec.move == .stopped && !sim.targets.isEmpty {
            // Counter-strafe: hold the opposite key until nearly still.
            let y = rad(sim.camYaw), side = simd_dot(sim.vel, V3(cosf(y), 0, sinf(y)))
            sim.keys = abs(side) > 0.6 ? SIMD4(0, side > 0 ? 1 : 0, 0, side > 0 ? 0 : 1) : SIMD4()
            return
        }
        sim.keys = strafe > 0 ? SIMD4(0, 0, 0, 1) : SIMD4(0, 1, 0, 0)
    }

    static func play(_ spec: ScenarioSpec, skill: Float, seed: UInt64, hz: Double = 240, shape: TargetShape = .sphere,
                     duration: Double? = nil, watch: ((Sim) -> Void)? = nil) -> Sim {
        var s = spec; if let d = duration { s.duration = d }
        let sim = Sim(s, seed: seed, shape: shape), bot = Bot(sim, skill: skill, seed: seed)
        var t = 100.0; sim.start(at: t)
        let dt = 1 / hz
        while !sim.finished { t += dt; sim.advance(to: t); bot.step(Float(dt)); watch?(sim); sim.events.removeAll(keepingCapacity: true) }
        return sim
    }
}
