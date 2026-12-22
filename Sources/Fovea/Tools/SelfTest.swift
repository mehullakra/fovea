import Foundation
import simd

/// Headless checks: `Fovea --selftest`. Rank estimates: `Fovea --calibrate`.
enum SelfTest {
    static let skills: [Float] = [0.05, 0.3, 0.52, 0.74, 0.96]

    static func parallel<T>(_ n: Int, _ f: @escaping (Int) -> T) -> [T] {
        var out = [T?](repeating: nil, count: n); let l = NSLock()
        DispatchQueue.concurrentPerform(iterations: n) { i in let v = f(i); l.lock(); out[i] = v; l.unlock() }
        return out.map { $0! }
    }

    static func run() -> Int32 {
        var fails: [String] = [], checks = 0
        func ok(_ c: Bool, _ m: @autoclosure () -> String) { checks += 1; if !c { fails.append(m()) } }

        // 1. Every scenario at every difficulty: playable, bounded, and skill matters.
        let jobs = Catalog.all.flatMap { s in (0..<5).map { (s, $0) } }
        struct Out { var lo = 0.0, hi = 0.0, bad: [String] = [], empty = 0.0, tl = 0 }
        let res = parallel(jobs.count) { i -> Out in
            let (sc, t) = jobs[i]; let spec = sc.spec(t); var o = Out()
            for seed in 0..<2 {
                o.lo += Bot.play(spec, skill: 0.1, seed: UInt64(seed), duration: 40).score
                var idle = 0, n = 0
                let sim = Bot.play(spec, skill: 0.95, seed: UInt64(seed), duration: 40) { s in
                    n += 1; if s.targets.isEmpty { idle += 1 }
                    for x in s.targets where x.born <= s.now {
                        let p = x.pos, r = s.spec.body == .ball ? x.r : 0.3
                        if !(p.x.isFinite && p.y.isFinite && p.z.isFinite) { o.bad.append("non-finite") }
                        if p.x - r < s.roomMin.x || p.x + r > s.roomMax.x || p.z - r < s.roomMin.z || p.z + r > s.roomMax.z || p.y + r > s.roomMax.y
                            || (p.y - r < s.roomMin.y && s.spec.body == .ball && s.spec.motion != .toss) { if o.bad.count < 3 { o.bad.append("outside room \(p) r\(r) room \(s.roomMin) \(s.roomMax)") } }
                    }
                }
                o.hi += sim.score; o.empty = Double(idle) / Double(max(n, 1)); o.tl = sim.timeline.count
                let r = sim.result(AimSettings())
                if !(0...1).contains(r.accuracy) || !r.score.isFinite { o.bad.append("accuracy \(r.accuracy)") }
            }
            return o
        }
        for (i, o) in res.enumerated() {
            let n = "\(jobs[i].0.id)#\(jobs[i].1)"
            ok(o.hi > 0, "\(n): strong player scores nothing")
            ok(o.hi > o.lo, "\(n): skill does not raise the score (\(o.lo) vs \(o.hi))")
            ok(o.bad.isEmpty, "\(n): \(o.bad.prefix(2))")
            ok(o.tl >= 39, "\(n): timeline \(o.tl)")
            if jobs[i].0.type != .reaction && jobs[i].0.id != "stopandpop" { ok(o.empty < 0.35, "\(n): no target on screen \(Int(o.empty * 100))% of the time") }
        }
        // 2. Harder tiers are harder for the same player.
        for sc in Catalog.all {
            let i = jobs.firstIndex { $0.0.id == sc.id }!
            ok(res[i].hi + res[i].lo > res[i + 4].hi + res[i + 4].lo, "\(sc.id): Master is not harder than Easy")
        }
        // 3. Frame rate must not change results: same player, frames at 60 and 1000 fps.
        let fr = ["glide", "juke", "hydra", "driftwood", "rubber", "pendulum"]
        let frs = parallel(fr.count * 2) { i -> Double in
            let spec = Catalog.byId[fr[i / 2]]!.spec(1); var sum = 0.0
            for seed in 0..<6 {
                var s = spec; s.duration = 40
                let sim = Sim(s, seed: UInt64(seed)), bot = Bot(sim, skill: 0.6, seed: UInt64(seed))
                sim.start(at: 0); var t = 0.0
                // The player always acts at 240 Hz; only how the time is sliced differs.
                let slices = i % 2 == 0 ? 1 : 5
                while !sim.finished { for _ in 0..<slices { t += 1 / 240 / Double(slices); sim.advance(to: t) }; bot.step(1 / 240); sim.events.removeAll() }
                sum += sim.score
            }
            return sum
        }
        for i in fr.indices { let a = frs[i * 2], b = frs[i * 2 + 1]; ok(abs(a - b) / max(a, b) < 0.08, "\(fr[i]): frame rate changes score \(a) vs \(b)") }

        // Every run ends when its time is up, however the frames happen to fall.
        let ends = parallel(400) { i -> Double? in
            var sp = Catalog.byId["gridlock"]!.spec(i % 5); sp.duration = [10, 30, 60, 90][i % 4]
            let s = Sim(sp, seed: UInt64(i)); var rng = RNG(UInt64(i) &+ 900), t = 5000 + Double(rng.u()) * 9
            s.start(at: t); let stop = t + sp.duration + 0.05
            while t < stop && !s.finished { t += 0.002 + 0.0005 * Double(rng.gauss()); s.advance(to: t); s.events.removeAll() }
            return s.finished ? nil : sp.duration - s.elapsed
        }
        let stuck = ends.compactMap { $0 }
        ok(stuck.isEmpty, "\(stuck.count) of \(ends.count) runs never ended, stuck \(stuck.max() ?? 0) s short")

        // 4. Every cosmetic shape covers the same area as the sphere, and the hitbox matches its mesh.
        for sh in TargetShape.allCases {
            var sp = ScenarioSpec(); sp.size = 4; sp.yaw = 0.01; sp.pitchLo = -0.01; sp.pitchHi = 0.01; sp.count = 1
            let sim = Sim(sp, seed: 1, shape: sh); let t = sim.targets[0]
            var rng = RNG(5), inside = 0, mismatch = 0; let n = 40000
            let mesh = Meshes.solid(sh)
            for i in 0..<n {
                let a = sim.aimPoint(t), y = a.x + rng.r(-3.2, 3.2), p = a.y + rng.r(-3.2, 3.2)
                let d = direction(y, p), h = sim.hitTest(t, V3(), d) != nil
                if h { inside += 1 }
                if i < 2500 && sh != .sphere {
                    let f = -simd_normalize(t.pos), rx = simd_normalize(simd_cross(V3(0, 1, 0), f)), uy = simd_cross(f, rx)
                    func w(_ v: Vertex) -> V3 { t.pos + (rx * v.p.x + uy * v.p.y + f * v.p.z) * t.r }
                    var m = false
                    for q in stride(from: 0, to: mesh.count, by: 3) where !m {
                        let A = w(mesh[q]), e1 = w(mesh[q + 1]) - A, e2 = w(mesh[q + 2]) - A
                        let pv = simd_cross(d, e2), det = simd_dot(e1, pv); if abs(det) < 1e-9 { continue }
                        let u = simd_dot(-A, pv) / det, qv = simd_cross(-A, e1), v = simd_dot(d, qv) / det
                        if u >= 0 && v >= 0 && u + v <= 1 { m = true }
                    }
                    if m != h { mismatch += 1 }
                }
            }
            let area = Float(inside) / Float(n) * 6.4 * 6.4, want = Float.pi * 4
            ok(abs(area / want - 1) < 0.06, "\(sh): silhouette area \(area) vs sphere \(want)")
            ok(mismatch < 25, "\(sh): hitbox differs from the drawn mesh on \(mismatch)/2500 rays")
        }
        // 5. Clicks land where the crosshair was at the click, not at the end of the frame.
        do {
            var sp = ScenarioSpec(); sp.size = 1; sp.count = 1; sp.yaw = 0.01; sp.pitchLo = 0; sp.pitchHi = 0.01
            let s = Sim(sp, seed: 3); s.start(at: 0)
            let a = s.aimPoint(s.targets[0]); s.look(a.x, a.y); s.advance(to: 0.001); s.press(); s.look(20, 0); s.advance(to: 0.016)
            ok(s.kills == 1, "sub-frame click was lost")
        }
        // 6. Sensitivity conversions keep the same physical distance.
        for g in GameSens.allCases {
            var a = AimSettings(); a.value = 34; let c = a.cm360; a.convert(to: g)
            ok(abs(a.cm360 - c) < 1e-6, "\(g): cm/360 changed to \(a.cm360)")
        }
        ok(abs(AimSettings(game: .valorant, value: 0.4, dpi: 800).cm360 - 40.82) < 0.05, "Valorant 0.4 at 800 DPI should be 40.8 cm")
        ok(abs(AimSettings(game: .cs2, value: 1, dpi: 800).cm360 - 51.95) < 0.05, "CS2 1.0 at 800 DPI should be 51.95 cm")
        // 7. Settings survive missing and extra keys.
        let part = Store.merged(Settings(), with: Data(#"{"aim":{"value":27},"future":1}"#.utf8))
        ok(part?.aim.value == 27 && part?.aim.dpi == 800, "partial settings file is not merged")
        // 8. Generated scenarios are playable too.
        let gen = parallel(90) { i -> (String, Double) in
            let s = Generator.make(AimType.allCases[i % 9], tier: i % 5, seed: UInt64(i)); return ("\(s.name) \(s.type) t\(s.tier) seed \(i)", Bot.play(s, skill: 0.95, seed: 1, duration: 30).score)
        }
        for g in gen { ok(g.1 > 0, "generated \(g.0) is unplayable") }
        // Ranks: ascending, reachable, and not trivially low.
        for (sc, t) in jobs {
            let v = Ranks.thresholds(sc.id, t) ?? []
            ok(v.count == 5 && zip(v, v.dropFirst()).allSatisfy { $0 < $1 }, "\(sc.id)#\(t): bad rank table \(v)")
            if let a = v.first, let b = v.last { ok(Double(a) > Double(b) * 0.04, "\(sc.id)#\(t): first rank is trivial \(v)") }
            if sc.spec(t).score == .track, let b = v.last { ok(b < 5900, "\(sc.id)#\(t): top rank unreachable \(b)") }
        }
        // 9. Routines point at real scenarios.
        for r in Routine.all { for i in r.items { ok(Catalog.byId[i] != nil, "routine \(r.id) -> \(i)") } }

        print("\(checks - fails.count)/\(checks) checks passed, \(Catalog.all.count) scenarios x 5 difficulties")
        for f in fails.prefix(60) { print("FAIL", f) }
        return fails.isEmpty ? 0 : 1
    }

    /// Prints the table used for rank thresholds.
    static func calibrate() {
        let jobs = Catalog.all.flatMap { s in (0..<5).map { (s, $0) } }
        let rows = parallel(jobs.count) { i -> String in
            let (sc, t) = jobs[i]
            var v = skills.map { k in Int((0..<7).map { Bot.play(sc.spec(t), skill: k, seed: UInt64($0) + 40).score }.reduce(0, +) / 7) }
            if sc.spec(t).score == .track { v[4] = min(v[4], 5800) }
            let floor = [0.10, 0.25, 0.45, 0.70]
            for i in 0..<4 { v[i] = max(v[i], Int(Double(v[4]) * floor[i])) }
            // Keep ranks in order by pulling lower ones down, never by raising the top out of reach.
            for i in (0..<4).reversed() { v[i] = min(v[i], Int(Double(v[i + 1]) * 0.94)) }
            return "        \"\(sc.id)#\(t)\": \(v),"
        }
        print("// Generated by `Fovea --calibrate`: mean scores of simulated players at five skill levels.\nenum Pars {\n    static let table: [String: [Int]] = [")
        rows.forEach { print($0) }
        print("    ]\n}")
    }
}
