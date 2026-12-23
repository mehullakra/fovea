import Foundation
import simd
import CCore

typealias V3 = SIMD3<Float>
@inline(__always) func rad(_ d: Float) -> Float { d * .pi / 180 }
@inline(__always) func deg(_ r: Float) -> Float { r * 180 / .pi }
@inline(__always) func clampf(_ x: Float, _ a: Float, _ b: Float) -> Float { min(max(x, a), b) }
@inline(__always) func direction(_ yaw: Float, _ pitch: Float) -> V3 {
    let y = rad(yaw), p = rad(pitch), c = cosf(p)
    return V3(sinf(y) * c, sinf(p), -cosf(y) * c)
}
@inline(__always) func wrap180(_ d: Float) -> Float { d - 360 * floorf((d + 180) / 360) }

struct RNG {
    var s: UInt64
    init(_ seed: UInt64) { s = seed &+ 0x9E3779B97F4A7C15 }
    mutating func next() -> UInt64 {
        s = s &+ 0x9E3779B97F4A7C15
        var z = s
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    mutating func u() -> Float { Float(next() >> 40) / Float(1 << 24) }
    mutating func r(_ a: Float, _ b: Float) -> Float { a + (b - a) * u() }
    mutating func sign() -> Float { next() & 1 == 0 ? -1 : 1 }
    mutating func gauss() -> Float { sqrtf(-2 * logf(max(u(), 1e-7))) * cosf(2 * .pi * u()) }
}

struct Target {
    var yaw: Float = 0, pitch: Float = 0, dist: Float = 10
    var vy: Float = 0, vp: Float = 0        // current angular velocity, deg/s
    var ty: Float = 0, tp: Float = 0        // velocity it is steering toward
    var r: Float = 1, r0: Float = 1         // ball radius in metres (body scale otherwise)
    var hp: Float = 1, hpMax: Float = 1
    var born: Double = 0, life: Float = 0
    var timer: Float = 0
    var phase: Float = 0, w: Float = 0, sp: Float = 0
    var lift: Float = 0, vlift: Float = 0   // jump height in metres
    var flash: Float = 0
    var decoy = false, resting = false
    var tint: Float = 0
    var slot = -1
    var pos = V3()
    var id = 0
}

/// One capsule of a body, relative to the target's feet-centre frame.
struct Limb { var a: V3, b: V3, r: Float, head: Bool }

enum Bodies {
    static let pillHeight: Float = 1.8, pillR: Float = 0.36, botWidth: Float = 0.5
    static let pill: [Limb] = [Limb(a: V3(0, 0.36, 0), b: V3(0, 1.44, 0), r: 0.36, head: false)]
    static let bot: [Limb] = [
        Limb(a: V3(0, 1.66, 0), b: V3(0, 1.70, 0), r: 0.13, head: true),
        Limb(a: V3(0, 0.98, 0), b: V3(0, 1.32, 0), r: 0.20, head: false),
        Limb(a: V3(-0.27, 1.36, 0), b: V3(-0.31, 0.92, 0.06), r: 0.065, head: false),
        Limb(a: V3(0.27, 1.36, 0), b: V3(0.31, 0.92, 0.06), r: 0.065, head: false),
        Limb(a: V3(-0.11, 0.86, 0), b: V3(-0.14, 0.09, 0), r: 0.09, head: false),
        Limb(a: V3(0.11, 0.86, 0), b: V3(0.14, 0.09, 0), r: 0.09, head: false),
    ]
}

/// Convex solids for the cosmetic ball shapes. Each is scaled so its silhouette covers
/// the same area as the sphere, which keeps scores comparable between looks.
struct Solid {
    var planes: [SIMD4<Float>] = []     // xyz normal, w offset, in units of the ball radius
    var scale: Float = 1
    static let phi: Float = 1.61803399
    static func make(_ s: TargetShape) -> Solid {
        switch s {
        case .sphere: return Solid()
        case .cube:
            let h: Float = 0.8862
            return Solid(planes: [V3(1,0,0),V3(-1,0,0),V3(0,1,0),V3(0,-1,0),V3(0,0,1),V3(0,0,-1)].map { SIMD4($0, h) }, scale: h)
        case .diamond:
            let R: Float = 1.2533, k = 1 / sqrtf(3)
            var p: [SIMD4<Float>] = []
            for x in [k, -k] { for y in [k, -k] { for z in [k, -k] { p.append(SIMD4(x, y, z, R * k)) } } }
            return Solid(planes: p, scale: R)
        case .gem:
            let R: Float = 1.146
            let (v, f) = Meshes.icosa()
            return Solid(planes: f.map { t in
                let c = (v[t.0] + v[t.1] + v[t.2]) / 3 * R, n = simd_normalize(c)
                return SIMD4(n, simd_dot(c, n))
            }, scale: R)
        case .disc: return Solid(planes: [], scale: 1)
        case .hex:
            let R: Float = 1.0996, ap = R * cosf(.pi / 6)
            var p = [SIMD4<Float>(0, 0, 1, 0.22), SIMD4<Float>(0, 0, -1, 0.22)]
            for i in 0..<6 { let a = Float(i) * .pi / 3 + .pi / 6; p.append(SIMD4(cosf(a), sinf(a), 0, ap)) }
            return Solid(planes: p, scale: R)
        }
    }
}

enum SimEvent {
    case spawn(V3)
    case hit(V3, Bool)
    case kill(V3, Float, Float)          // position, tint, radius
    case miss
    case escape(V3)
    case decoy(V3)
    case early
    case reaction(Float)
}

final class Sim {
    let spec: ScenarioSpec
    let shape: TargetShape
    private let solid: Solid
    private(set) var targets: [Target] = []
    private var rng: RNG
    var events: [SimEvent] = []

    // player
    var camYaw: Float = 0, camPitch: Float = 0
    var eye = V3(), vel = V3()
    var keys = SIMD4<Float>()            // W A S D held
    var firing = false
    var autoFire = false
    static let runSpeed: Float = 5.2
    var armed = false                    // stop-and-pop: has reached speed since last kill

    // room
    let eyeHeight: Float
    let roomMin: V3, roomMax: V3

    // clock
    private(set) var now: Double = 0
    private(set) var running = false
    private(set) var elapsed: Double = 0
    var finished: Bool { running && elapsed >= spec.duration }

    // spawning
    private var pending: [Float] = []
    private var nextId = 0
    private var side: Float = 1
    private var atHome = false
    private var lastPos = SIMD2<Float>(0, 0)
    private var usedCells = Set<Int>()
    private var cluster = SIMD2<Float>(0, 0), clusterLeft = 0

    // stats
    private(set) var kills = 0, shots = 0, hits = 0, escaped = 0
    private(set) var damage: Double = 0, onTime: Double = 0, fireTime: Double = 0
    private(set) var points: Double = 0, reps = 0
    private(set) var reactions: [Float] = []
    private(set) var killTimes: [Float] = []
    private var lastKillAt: Double = 0
    private(set) var timeline: [Float] = []
    private(set) var map: [Float] = []
    private var aimAtLastKill = SIMD2<Float>(0, 0)
    private var mapClock: Float = 0
    private(set) var onTarget = false
    private(set) var streak = 0

    init(_ spec: ScenarioSpec, seed: UInt64, shape: TargetShape = .sphere) {
        var s = spec
        // Bots and pills are life-size: distance follows from how wide they should look.
        if s.body != .ball {
            let w = s.body == .bot ? Bodies.botWidth : Bodies.pillR * 2
            s.dist = w / (2 * tanf(rad(s.size) / 2))
        }
        self.spec = s; self.shape = shape; solid = Solid.make(shape); rng = RNG(seed)
        let far = s.dist * (1 + s.distSpread) + 3
        var over: Float = 0
        if s.body == .ball {
            // A target that turns slowly drifts past its limits, so the floor and ceiling make room for that.
            if s.motion == .strafe && s.accel > 0 { let v = s.speed * (1 + s.speedVar) * s.vertical; over = min(v * v / (2 * s.accel), 16) }
            let low = s.dist * sinf(rad(max(-s.pitchLo, 0) + s.size + 6 + over)) + 0.6
            eyeHeight = max(s.move == .none ? 3 : 1.7, low)
        } else { eyeHeight = 1.64 }
        let halfW = max(far * sinf(rad(min(s.yaw, 90))) + 3, 9)
        let top = max(far * sinf(rad(min(s.pitchHi + s.size + over, 89))) + 2, 5)
        let wide = s.yaw > 90 ? far : halfW
        roomMin = V3(-wide, -eyeHeight, -far); roomMax = V3(wide, top, s.yaw > 90 ? far : max(far * 0.7, 8))
        for i in 0..<(s.count) { pending.append(s.motion == .toss || s.motion == .fall ? Float(i) * 0.35 : 0) }
        if s.spawn == .aim || s.lockView || s.score == .reaction { pending = [delay()] }
        if s.decoys > 0 { pending = Array(repeating: 0.3, count: s.count) }
        if s.move == .stopped { pending = [0] }
        for i in 0..<s.decoys { spawnTarget(decoy: true, stagger: Float(i) * 0.2) }
        fill()
    }

    // MARK: spawning
    private func delay() -> Float { spec.delay + spec.delayVar * rng.u() }
    private func gap(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float {
        let dy = wrap180(a.x - b.x) * cosf(rad((a.y + b.y) / 2)), dp = a.y - b.y
        return sqrtf(dy * dy + dp * dp)
    }
    private func place() -> SIMD2<Float> {
        let lo = spec.pitchLo, hi = spec.pitchHi, ym = spec.yaw
        let ground = spec.body != .ball
        func any() -> SIMD2<Float> { SIMD2(rng.r(-ym, ym), ground ? 0 : rng.r(lo, hi)) }
        switch spec.spawn {
        case .grid:
            for _ in 0..<64 {
                let c = Int(rng.next() % UInt64(spec.cols * spec.rows))
                if usedCells.contains(c) { continue }
                usedCells.insert(c); pendingCell = c
                let x = Float(c % spec.cols) / Float(max(spec.cols - 1, 1)), y = Float(c / spec.cols) / Float(max(spec.rows - 1, 1))
                return SIMD2(-ym + 2 * ym * x, lo + (hi - lo) * y)
            }
            return any()
        case .alternate:
            side = -side
            if spec.motion == .toss { return SIMD2(side * ym, lo) }
            return SIMD2(side * ym * rng.r(0.65, 1), rng.r(lo, hi))
        case .home:
            atHome.toggle()
            if atHome { return SIMD2(0, (lo + hi) / 2) }
        case .aim: return SIMD2(camYaw, camPitch)
        case .cluster:
            // A tight group, then another group somewhere else.
            let r = spec.sepMax
            if clusterLeft <= 0 {
                let old = cluster
                for _ in 0..<30 {
                    cluster = SIMD2(rng.r(-ym + r, ym - r), ground ? 0 : rng.r(min(lo + r, hi), max(hi - r, lo)))
                    if gap(cluster, old) > r * 2 { break }
                }
                clusterLeft = max(spec.count, 3)
            }
            clusterLeft -= 1
            for _ in 0..<30 {
                let a = rng.r(0, 2 * .pi), d = r * sqrtf(rng.u())
                let c = SIMD2(clampf(cluster.x + cosf(a) * d, -ym, ym), ground ? 0 : clampf(cluster.y + sinf(a) * d, lo, hi))
                if targets.allSatisfy({ gap(c, SIMD2($0.yaw, $0.pitch)) > spec.size * 1.2 }) { return c }
            }
            return cluster
        case .line, .random, .near: break
        }
        var best = any(), bestScore = -Float.infinity
        for _ in 0..<40 {
            var c = any()
            if spec.spawn == .near {
                let a = rng.r(0, 2 * .pi), d = rng.r(spec.sepMin, spec.sepMax)
                c = SIMD2(lastPos.x + cosf(a) * d, lastPos.y + sinf(a) * d)
                if abs(c.x) > ym || c.y < lo || c.y > hi { continue }
                return c
            }
            var near: Float = gap(c, lastPos)
            for t in targets { near = min(near, gap(c, SIMD2(t.yaw, t.pitch))) }
            if near >= spec.sepMin { return c }
            if near > bestScore { bestScore = near; best = c }
        }
        return best
    }
    private var pendingCell = -1

    private func fill() {
        if spec.wave {
            if targets.isEmpty, pending.contains(where: { $0 <= 0 }) {
                pending.removeAll()
                let p = rng.r(spec.pitchLo, spec.pitchHi), tilt = rng.r(-5, 5)
                for i in 0..<spec.count {
                    let f = Float(i) / Float(max(spec.count - 1, 1)) * 2 - 1
                    spawnTarget(decoy: false, at: SIMD2(f * spec.yaw, clampf(p + tilt * f, spec.pitchLo, spec.pitchHi)))
                }
            }
            return
        }
        var i = 0
        while i < pending.count {
            if pending[i] <= 0, spec.move != .stopped || armed {
                pending.remove(at: i); armed = false
                spawnTarget(decoy: false)
            } else { i += 1 }
        }
    }

    private func spawnTarget(decoy: Bool, at fixed: SIMD2<Float>? = nil, stagger: Float = 0) {
        var t = Target()
        let ground = spec.body != .ball
        t.dist = spec.dist * (1 + spec.distSpread * rng.r(-1, 1))
        pendingCell = -1
        let p = fixed ?? place()
        t.slot = pendingCell
        t.yaw = p.x; t.pitch = p.y
        t.r0 = ground ? 1 : t.dist * sinf(rad(spec.size) / 2); t.r = t.r0
        if spec.distSpread > 0 && !ground { t.r0 = spec.dist * sinf(rad(spec.size) / 2); t.r = t.r0 }
        t.hp = spec.hp == 0 ? 1 : spec.hp; t.hpMax = t.hp
        t.born = now + Double(stagger); t.life = spec.life * (decoy ? rng.r(0.9, 1.5) : 1)
        t.decoy = decoy; t.id = nextId; nextId += 1
        t.tint = rng.u()
        t.sp = spec.speed * (1 + spec.speedVar * rng.r(-1, 1))
        t.phase = rng.r(0, 2 * .pi); t.w = rng.r(0.5, 1.1) * rng.sign()
        t.timer = rng.r(spec.turnLo, spec.turnHi)
        let a = rng.r(0, 2 * .pi)
        switch spec.motion {
        case .still: break
        case .bounce, .blink:
            t.vy = cosf(a) * t.sp; t.vp = sinf(a) * t.sp * spec.vertical
            if spec.vertical == 0 { t.vy = rng.sign() * t.sp }
        case .strafe: steer(&t); t.vy = t.ty; t.vp = t.tp
        case .wander: t.phase = a; t.vy = cosf(a) * t.sp; t.vp = sinf(a) * t.sp * spec.vertical
        case .sine: t.phase = 0; t.yaw = 0; t.pitch = (spec.pitchLo + spec.pitchHi) / 2
        case .orbit: t.w = rng.sign(); t.pitch = 2
        case .toss:
            if spec.spawn != .alternate { t.yaw = rng.r(-spec.yaw, spec.yaw) * 0.8 }
            t.pitch = spec.pitchLo - spec.size
            let apex = rng.r(0.55, 1) * (spec.pitchHi - spec.pitchLo)
            t.vp = sqrtf(2 * spec.accel * apex)
            t.vy = spec.spawn == .alternate ? -side * t.sp : (t.yaw > 0 ? -1 : 1) * t.sp * rng.u()
        case .hop: t.vy = rng.sign() * t.sp; t.vp = 0
        case .dash: t.resting = true
        case .fall: t.pitch = spec.pitchHi + spec.size * rng.r(0, 2); t.vp = -t.sp
        case .cross:
            let s = rng.sign(); t.yaw = camYaw + s * spec.yaw; t.vy = -s * t.sp; t.pitch = camPitch
        }
        t.pos = position(t)
        lastPos = SIMD2(t.yaw, t.pitch)
        targets.append(t)
        if running { events.append(.spawn(t.pos)) }
    }

    private func position(_ t: Target) -> V3 {
        if spec.body != .ball {
            let d = direction(t.yaw, 0) * t.dist
            return V3(d.x, -eyeHeight + t.lift, d.z)
        }
        return direction(t.yaw, t.pitch) * t.dist
    }

    // MARK: motion
    private func steer(_ t: inout Target) {
        let s = spec.speed * (1 + spec.speedVar * rng.r(-1, 1))
        if spec.vertical == 0 {
            let dir: Float = t.ty == 0 ? rng.sign() : (t.ty > 0 ? -1 : 1)
            t.ty = dir * s; t.tp = 0
        } else {
            // Pick a heading clearly different from the current one.
            let old = atan2f(t.tp, t.ty), a = old + rng.r(0.7, 2 * .pi - 0.7)
            t.ty = cosf(a) * s; t.tp = sinf(a) * s * spec.vertical
        }
        t.timer = rng.r(spec.turnLo, spec.turnHi)
    }

    private func integrate(_ t: inout Target, _ dt: Float) {
        let lo = spec.pitchLo, hi = spec.pitchHi, ym = spec.yaw
        let c = 1 / max(cosf(rad(t.pitch)), 0.35)
        switch spec.motion {
        case .still: break
        case .bounce:
            t.yaw += t.vy * c * dt; t.pitch += t.vp * dt
        case .strafe, .dash:
            t.timer -= dt
            if t.timer <= 0 {
                if spec.motion == .dash {
                    t.resting.toggle()
                    if t.resting { t.ty = 0 } else {
                        let d: Float = abs(t.yaw) > ym * 0.6 ? (t.yaw > 0 ? -1 : 1) : rng.sign()
                        t.ty = d * spec.speed * rng.r(0.75, 1.15)
                    }
                    t.timer = rng.r(spec.turnLo, spec.turnHi)
                } else { steer(&t) }
            }
            if (t.yaw > ym && t.ty > 0) || (t.yaw < -ym && t.ty < 0) { t.ty = -t.ty; if spec.accel == 0 { t.vy = t.ty } }
            if spec.vertical > 0, (t.pitch > hi && t.tp > 0) || (t.pitch < lo && t.tp < 0) { t.tp = -t.tp; if spec.accel == 0 { t.vp = t.tp } }
            if spec.accel == 0 { t.vy = t.ty; t.vp = t.tp } else {
                let m = spec.accel * dt
                t.vy += clampf(t.ty - t.vy, -m, m); t.vp += clampf(t.tp - t.vp, -m, m)
            }
            t.yaw += t.vy * c * dt; t.pitch += t.vp * dt
        case .wander:
            // Heading turns at a slowly varying rate, pulled back toward the middle near the edges.
            t.phase += dt
            let turn = sinf(t.phase * 0.83 + t.tint * 9) * 1.5 + sinf(t.phase * 1.97 + t.tint * 23) * 1.1
            var h = atan2f(t.vp, t.vy) + turn * dt * max(t.sp / 26, 0.6)
            let cx = t.yaw / ym, cy = (t.pitch - (lo + hi) / 2) / max((hi - lo) / 2, 1)
            let edge = max(abs(cx), abs(cy))
            if edge > 0.6 {
                let want = atan2f(-cy, -cx)
                var d = want - h; d -= 2 * .pi * floorf((d + .pi) / (2 * .pi))
                h += d * dt * (edge - 0.6) * 9 * max(t.sp / 26, 0.8)
            }
            let s = spec.speed * (1 + spec.speedVar * sinf(t.phase * 0.61 + t.tint * 5))
            t.vy = cosf(h) * s; t.vp = sinf(h) * s
            t.yaw += t.vy * c * dt; t.pitch += t.vp * spec.vertical * dt
            t.yaw = clampf(t.yaw, -ym * 1.15, ym * 1.15); t.pitch = clampf(t.pitch, lo - 4, hi + 4)
            if spec.distSpread > 0 && spec.body == .ball { t.dist = spec.dist * (1 + spec.distSpread * sinf(t.phase * 0.7)) }
        case .sine:
            let amp = ym, w = spec.speed / amp
            t.phase += w * dt
            let ny = amp * sinf(t.phase)
            t.vy = amp * w * cosf(t.phase)
            let mid = (lo + hi) / 2, pa = (hi - lo) / 2
            if spec.vertical > 0 { t.pitch = mid + pa * sinf(2 * t.phase); t.vp = 2 * pa * w * cosf(2 * t.phase) }
            else { t.pitch = mid + pa * sinf(t.phase * 0.37); t.vp = pa * w * 0.37 * cosf(t.phase * 0.37) }
            t.yaw = ny
        case .orbit:
            t.phase += dt
            t.vy = t.w * spec.speed * (1 + spec.speedVar * sinf(t.phase * 0.9))
            t.yaw = wrap180(t.yaw + t.vy * dt)
            let mid = (lo + hi) / 2, pa = (hi - lo) / 2
            t.pitch = mid + pa * sinf(t.phase * 0.63); t.vp = pa * 0.63 * cosf(t.phase * 0.63)
        case .toss:
            t.vp -= spec.accel * dt; t.yaw += t.vy * c * dt; t.pitch += t.vp * dt
        case .hop:
            t.vp -= spec.accel * dt; t.yaw += t.vy * c * dt; t.pitch += t.vp * dt
            if t.pitch < lo && t.vp < 0 {
                t.pitch = lo
                t.vp = sqrtf(2 * spec.accel * rng.r(0.55, 1) * (hi - lo))
            }
        case .blink:
            t.timer -= dt
            t.yaw += t.vy * c * dt; t.pitch += t.vp * dt
            if t.timer <= 0 {
                t.timer = rng.r(spec.turnLo, spec.turnHi)
                for _ in 0..<24 {
                    let a = rng.r(0, 2 * .pi), d = rng.r(spec.sepMin, spec.sepMax)
                    let y = t.yaw + cosf(a) * d, p = t.pitch + sinf(a) * d
                    if abs(y) < ym && p > lo && p < hi { t.yaw = y; t.pitch = p; break }
                }
                let a = rng.r(0, 2 * .pi); t.vy = cosf(a) * t.sp; t.vp = sinf(a) * t.sp * spec.vertical
                t.pos = position(t); events.append(.spawn(t.pos))
            }
        case .fall: t.pitch += t.vp * dt
        case .cross: t.yaw += t.vy * dt
        }
        if spec.motion == .bounce || spec.motion == .hop || spec.motion == .blink {
            if t.yaw > ym && t.vy > 0 || t.yaw < -ym && t.vy < 0 { t.vy = -t.vy }
            if spec.motion != .hop, t.pitch > hi && t.vp > 0 || t.pitch < lo && t.vp < 0 { t.vp = -t.vp }
        }
        if spec.jump > 0 {
            if t.lift <= 0 && t.vlift <= 0 {
                t.lift = 0
                if rng.u() < spec.jump * dt { t.vlift = 5.4 }
            } else { }
            if t.lift > 0 || t.vlift > 0 {
                t.vlift -= 15 * dt; t.lift += t.vlift * dt
                if t.lift <= 0 { t.lift = 0; t.vlift = 0 }
            }
        }
        if spec.shrink && t.life > 0 {
            t.r = t.r0 * max(1 - Float(now - t.born) / t.life, 0.02)
        }
        t.flash = max(0, t.flash - dt * 7)
        t.pos = position(t)
    }

    // MARK: hit testing
    /// Distance along the ray, or nil. `dir` must be unit length.
    @inline(__always) private func hitBall(_ t: Target, _ ro: V3, _ dir: V3) -> Float? {
        let oc = t.pos - ro
        let along = simd_dot(oc, dir)
        if along <= 0 { return nil }
        let perp2 = simd_length_squared(oc) - along * along
        // Reject quickly: no solid reaches past 1.6 radii.
        if perp2 > t.r * t.r * 2.6 { return nil }
        if shape == .sphere { return perp2 <= t.r * t.r ? along : nil }
        let f = -simd_normalize(t.pos), rx = simd_normalize(simd_cross(V3(0, 1, 0), f)), uy = simd_cross(f, rx)
        let o = -oc / t.r
        let lo = V3(simd_dot(o, rx), simd_dot(o, uy), simd_dot(o, f))
        let ld = V3(simd_dot(dir, rx), simd_dot(dir, uy), simd_dot(dir, f))
        if shape == .disc {
            if ld.z >= -1e-4 { return nil }
            let k = -lo.z / ld.z, h = lo + ld * k
            return h.x * h.x + h.y * h.y <= 1 ? along : nil
        }
        var tn = -Float.infinity, tf = Float.infinity
        for p in solid.planes {
            let n = V3(p.x, p.y, p.z), dn = simd_dot(n, ld), dist = p.w - simd_dot(n, lo)
            if abs(dn) < 1e-7 { if dist < 0 { return nil }; continue }
            let k = dist / dn
            if dn < 0 { tn = max(tn, k) } else { tf = min(tf, k) }
            if tn > tf { return nil }
        }
        return along
    }
    private func hitCapsule(_ a: V3, _ b: V3, _ r: Float, _ ro: V3, _ dir: V3) -> Float? {
        // Closest approach between the view ray and the capsule's core segment.
        let u = b - a, w = ro - a
        let uu = simd_dot(u, u), ud = simd_dot(u, dir), uw = simd_dot(u, w), dw = simd_dot(dir, w)
        let den = uu - ud * ud
        var s = den > 1e-8 ? clampf((uw - ud * dw) / den, 0, 1) : 0
        var k = simd_dot(a + u * s - ro, dir)
        if k < 0 { k = 0 }
        s = uu > 1e-8 ? clampf(simd_dot(ro + dir * k - a, u) / uu, 0, 1) : 0
        k = max(simd_dot(a + u * s - ro, dir), 0)
        return simd_length_squared(ro + dir * k - (a + u * s)) <= r * r && k > 0 ? k : nil
    }
    func limbs(_ t: Target) -> [Limb] { spec.body == .bot ? Bodies.bot : Bodies.pill }
    @inline(__always) func limbWorld(_ t: Target, _ p: V3) -> V3 {
        // Bodies face the player.
        let s = sinf(rad(t.yaw)), c = cosf(rad(t.yaw))
        return t.pos + V3(p.x * c - p.z * s, p.y, p.x * s + p.z * c)
    }
    func hitTest(_ t: Target, _ ro: V3, _ dir: V3) -> (dist: Float, head: Bool)? {
        if t.born > now { return nil }
        if spec.body == .ball { return hitBall(t, ro, dir).map { ($0, false) } }
        var best: (Float, Bool)?
        for l in limbs(t) {
            if let k = hitCapsule(limbWorld(t, l.a), limbWorld(t, l.b), l.r, ro, dir), k < (best?.0 ?? .infinity) { best = (k, l.head) }
        }
        return best.map { (dist: $0.0, head: $0.1) }
    }
    private func pick() -> (Int, Bool)? {
        let d = direction(camYaw, camPitch)
        var best = -1, bd = Float.infinity, head = false
        for i in targets.indices { if let h = hitTest(targets[i], eye, d), h.dist < bd { bd = h.dist; best = i; head = h.head } }
        return best < 0 ? nil : (best, head)
    }

    /// Where the player should aim, as angles from the eye.
    func aimPoint(_ t: Target) -> SIMD2<Float> { angles(aimWorld(t)) }
    func aimWorld(_ t: Target) -> V3 {
        var p = t.pos
        if spec.body == .bot { p = limbWorld(t, V3(0, spec.headOnly ? 1.68 : 1.16, 0)) } else if spec.body == .pill { p.y += 0.95 }
        return p
    }
    func angles(_ p: V3) -> SIMD2<Float> {
        let d = p - eye
        return SIMD2(deg(atan2f(d.x, -d.z)), deg(atan2f(d.y, sqrtf(d.x * d.x + d.z * d.z))))
    }
    func aimRadius(_ t: Target) -> Float {
        let d = simd_length(t.pos - eye)
        let r: Float = spec.body == .ball ? t.r : (spec.body == .pill ? Bodies.pillR : (spec.headOnly ? 0.13 : 0.2))
        return deg(atanf(r / max(d, 0.1)))
    }

    /// Half the full width of what can be hit, used to scale the aim map.
    private func mapRadius(_ t: Target) -> Float { spec.body == .bot && !spec.headOnly ? aimRadius(t) * 1.85 : max(aimRadius(t), 0.01) }

    // MARK: actions
    var strafeOK: Bool {
        let s = simd_length(vel)
        switch spec.move {
        case .none: return true
        case .moving: return s > Sim.runSpeed * 0.45
        case .stopped: return s < Sim.runSpeed * 0.25
        }
    }
    func look(_ dy: Float, _ dp: Float) {
        if spec.lockView { return }
        camYaw = wrap180(camYaw + dy); camPitch = clampf(camPitch + dp, -89, 89)
    }

    func press() {
        firing = true
        guard running, !finished, spec.fire == .click else { return }
        shots += 1
        recordShot()
        guard let (i, head) = pick(), strafeOK else { // nothing under the crosshair, or wrong footwork
            streak = 0
            if spec.score == .reaction && spec.spawn == .aim && targets.isEmpty {
                reps += 1; events.append(.early); pending = [delay()]
            } else { events.append(.miss) }
            return
        }
        if targets[i].decoy {
            streak = 0; kills = max(0, kills - 1); events.append(.decoy(targets[i].pos))
            targets.remove(at: i); spawnTarget(decoy: true, stagger: 0.5); return
        }
        if spec.headOnly && !head { streak = 0; targets[i].flash = 0.5; events.append(.miss); return }
        hits += 1; streak += 1
        targets[i].hp -= 1; targets[i].flash = 1
        if targets[i].hp <= 0.001 { kill(i) } else { events.append(.hit(targets[i].pos, head)) }
    }
    func release() { firing = false }
    /// Wears one target down, so the customisation preview shows damage and kill effects.
    func demo(_ dt: Float) {
        guard let i = targets.firstIndex(where: { !$0.decoy }) else { return }
        targets[i].hp -= dt * 0.7 * targets[i].hpMax; targets[i].flash = max(targets[i].flash, 0.45)
        if targets[i].hp <= 0 { kill(i) }
    }

    private func kill(_ i: Int) {
        let t = targets[i]
        kills += 1
        killTimes.append(Float(now - max(lastKillAt, t.born))); lastKillAt = now
        if spec.score == .reaction {
            let dt = Float(now - t.born); reps += 1
            reactions.append(dt * 1000)
            // Full marks at 100 ms, the limit of human reaction; nothing once it would have escaped.
            points += Double(1000 * clampf(1 - (dt - 0.1) / max(spec.life - 0.1, 0.05), 0, 1))
            events.append(.reaction(dt * 1000))
        }
        let r = spec.body == .ball ? t.r : 0.4
        events.append(.kill(spec.body == .ball ? t.pos : limbWorld(t, V3(0, 1.1, 0)), t.tint, r))
        aimAtLastKill = SIMD2(camYaw, camPitch)
        remove(i)
    }
    private func remove(_ i: Int) {
        let t = targets[i]
        lastPos = SIMD2(t.yaw, t.pitch)
        targets.remove(at: i)
        if spec.wave { if targets.isEmpty { pending = [max(delay(), 0.001)] } } else { pending.append(delay()) }
        fill()
        if t.slot >= 0 { usedCells.remove(t.slot) }
    }

    private func nearest() -> (Target, SIMD2<Float>, Float)? {
        var out: (Target, SIMD2<Float>, Float)?, bd = Float.infinity
        for t in targets where !t.decoy && t.born <= now {
            let a = aimPoint(t), d = gap(a, SIMD2(camYaw, camPitch)) / mapRadius(t)
            if d < bd { bd = d; out = (t, a, d) }
        }
        return out
    }
    /// Stores the aim error in target radii, turned so +x is the direction you were moving.
    private func recordShot() {
        guard map.count < 1800, let (t, a, d) = nearest(), d < 8 else { return }
        let c = cosf(rad(a.y)), rr = mapRadius(t)
        let e = SIMD2(wrap180(camYaw - a.x) * c, camPitch - a.y) / rr
        var dir = SIMD2(wrap180(a.x - aimAtLastKill.x) * c, a.y - aimAtLastKill.y)
        if spec.lockView { dir = SIMD2(t.vy > 0 ? -1 : 1, 0) }
        let l = simd_length(dir); dir = l > 0.2 ? dir / l : SIMD2(1, 0)
        map.append(simd_dot(e, dir)); map.append(e.x * -dir.y + e.y * dir.x); map.append(d <= 1.05 ? 1 : 0)
    }
    private func recordTrack() {
        guard map.count < 3900, let (t, a, d) = nearest(), d < 8 else { return }
        let c = cosf(rad(a.y)), rr = mapRadius(t)
        let e = SIMD2(wrap180(camYaw - a.x) * c, camPitch - a.y) / rr
        var dir = SIMD2(t.vy, t.vp)
        if spec.move != .none { dir.x -= deg(vel.x / max(t.dist, 1)) }
        let l = simd_length(dir); if l < 1 { return }
        dir /= l
        map.append(simd_dot(e, dir)); map.append(e.x * -dir.y + e.y * dir.x); map.append(onTarget ? 1 : 0)
    }

    // MARK: time
    func start(at t: Double) { now = t; running = true; lastKillAt = t; for i in targets.indices { targets[i].born = t } }
    /// Jumps the clock without simulating, used when resuming from pause.
    func rebase(to t: Double) {
        let d = t - now
        for i in targets.indices { targets[i].born += d }
        lastKillAt += d; now = t
    }
    /// Lets the player look around and settle before the clock starts.
    func idle(to t: Double) { stepPlayer(Float(clampf(Float(t - now), 0, 0.05))); now = t }

    func advance(to t: Double) {
        guard running else { return }
        var left = min(t - now, spec.duration - elapsed)
        while left > 1e-7 {
            let dt = min(left, 0.002)
            step(Float(dt)); left -= dt
        }
        // Rounding can leave the clock a hair short of the end, too little to simulate. Without this the run never finishes.
        if spec.duration - elapsed < 1e-6 { elapsed = spec.duration; if Int(elapsed) > timeline.count { timeline.append(Float(score)) } }
        if t > now { now = t }
    }

    private func stepPlayer(_ dt: Float) {
        guard spec.move != .none else { return }
        let y = rad(camYaw)
        let f = V3(sinf(y), 0, -cosf(y)), r = V3(cosf(y), 0, sinf(y))
        var wish = f * (keys.x - keys.z) + r * (keys.w - keys.y)
        let l = simd_length(wish); if l > 1 { wish /= l }
        let dv = wish * Sim.runSpeed - vel, m = simd_length(dv), a = 46 * dt
        vel += m > a ? dv / m * a : dv
        eye += vel * dt
        let bx = min(roomMax.x - 1, 6), bz: Float = 2.5
        if abs(eye.x) > bx { eye.x = clampf(eye.x, -bx, bx); vel.x = 0 }
        if abs(eye.z) > bz { eye.z = clampf(eye.z, -bz, bz); vel.z = 0 }
        if simd_length(vel) > Sim.runSpeed * 0.8 { armed = true }
    }

    private func step(_ dt: Float) {
        now += Double(dt); elapsed += Double(dt)
        stepPlayer(dt)
        if spec.count > 0 {
            for i in pending.indices { pending[i] -= dt }
            fill()
        }
        var i = 0
        while i < targets.count {
            integrate(&targets[i], dt)
            let t = targets[i], age = Float(now - t.born)
            var gone = t.life > 0 && age > t.life
            if spec.motion == .toss { gone = gone || (t.pitch < spec.pitchLo - spec.size * 1.5 && t.vp < 0) || abs(t.yaw) > spec.yaw + 5 }
            if spec.motion == .fall { gone = gone || t.pitch < spec.pitchLo }
            if spec.motion == .cross { gone = gone || (t.yaw - camYaw) * (t.vy > 0 ? 1 : -1) > spec.yaw }
            if gone {
                if t.decoy { targets.remove(at: i); spawnTarget(decoy: true, stagger: rng.r(0, 0.6)); continue }
                escaped += 1; reps += 1; streak = 0
                events.append(.escape(t.pos)); remove(i); continue
            }
            i += 1
        }
        if spec.fire == .beam {
            let p = pick()
            let shooting = firing || autoFire
            let ok = shooting && strafeOK
            onTarget = p != nil && ok
            if shooting { fireTime += Double(dt) }
            if let (i, _) = p, ok {
                onTime += Double(dt)
                targets[i].flash = max(targets[i].flash, 0.55)
                if spec.hp > 0 {
                    let d = min(dt, targets[i].hp)
                    damage += Double(d); targets[i].hp -= dt
                    if targets[i].hp <= 0 { streak += 1; kill(i) }
                }
            }
            if spec.regen > 0 {
                // An ignored target heals, and the damage it healed no longer counts.
                let on = ok ? p?.0 : nil
                for i in targets.indices where i != on && targets[i].hp < targets[i].hpMax {
                    let h = min(spec.regen * dt, targets[i].hpMax - targets[i].hp); targets[i].hp += h; damage = max(0, damage - Double(h))
                }
            }
            mapClock += dt
            if mapClock > 0.05 { mapClock = 0; recordTrack() }
        }
        if Int(elapsed) > timeline.count { timeline.append(Float(score)) }
    }

    // MARK: results
    var accuracy: Double {
        if spec.fire == .click { return shots == 0 ? 0 : Double(hits) / Double(shots) }
        let base = spec.score == .track ? elapsed : fireTime
        return base <= 0 ? 0 : min(onTime / base, 1)
    }
    var score: Double {
        switch spec.score {
        case .click: return 100 * Double(kills) * accuracy
        case .track: return 100 * onTime
        case .switching: return 100 * damage + 25 * Double(kills)
        case .sweep: return 100 * Double(kills)
        case .reaction: return reps == 0 ? 0 : points / Double(reps) * (shots == 0 ? 0 : max(accuracy, 0.01))
        }
    }
    func result(_ aim: AimSettings) -> RunResult {
        var r = RunResult(scenario: spec.id, name: spec.name, type: spec.type, tier: spec.tier, duration: spec.duration,
                          score: score, accuracy: accuracy)
        r.kills = kills; r.shots = shots; r.hits = hits; r.escaped = escaped; r.onTarget = onTime
        r.avgTTK = killTimes.isEmpty ? 0 : Double(killTimes.reduce(0, +)) / Double(killTimes.count)
        r.reaction = reactions.isEmpty ? 0 : Double(reactions.reduce(0, +)) / Double(reactions.count)
        r.bestReaction = Double(reactions.min() ?? 0)
        r.timeline = timeline; r.map = map; r.times = reactions
        let n = map.count / 3
        r.bias = n == 0 ? 0 : (0..<n).reduce(0) { $0 + map[$1 * 3] } / Float(n)
        r.cm360 = aim.cm360
        return r
    }
}
