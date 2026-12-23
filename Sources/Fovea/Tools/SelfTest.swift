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
            if jobs[i].0.type != .reaction && !["stopandpop", "peek"].contains(jobs[i].0.id) { ok(o.empty < 0.35, "\(n): no target on screen \(Int(o.empty * 100))% of the time") }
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
        // Stars: ascending, reachable, and not trivially low.
        for (sc, t) in jobs {
            let v = Stars.thresholds(sc.id, t) ?? []
            ok(v.count == 5 && zip(v, v.dropFirst()).allSatisfy { $0 < $1 }, "\(sc.id)#\(t): bad rank table \(v)")
            if let a = v.first, let b = v.last { ok(Double(a) > Double(b) * 0.04, "\(sc.id)#\(t): first rank is trivial \(v)") }
            if sc.spec(t).score == .track, let b = v.last { ok(b < 5900, "\(sc.id)#\(t): top rank unreachable \(b)") }
        }
        // 9. Every variation of every benchmark scenario is playable at all six levels.
        let vj = Benchmark.variations.flatMap { v in (0..<6).map { (v, $0) } }
        let vr = parallel(vj.count) { i -> (Double, Double, Bool) in
            let sp = vj[i].0.spec(vj[i].1); let a = Bot.play(sp, skill: 0.15, seed: 2, duration: 30), b = Bot.play(sp, skill: 0.95, seed: 2, duration: 30)
            return (a.score, b.score, b.targets.allSatisfy { $0.pos.x.isFinite && $0.pos.y.isFinite && $0.pos.y > b.roomMin.y - 3 && abs($0.pos.x) < b.roomMax.x + 1 })
        }
        for (i, r) in vr.enumerated() { ok(r.1 > 0 && r.1 > r.0 && r.2, "\(vj[i].0.id)#\(vj[i].1): skill \(r.0) vs \(r.1), in room \(r.2)") }
        // 10. Benchmark: harder difficulties are harder, and rank scores rise.
        for b in Benchmark.all {
            let sc = (0..<3).map { d in (0..<3).map { Bot.play(b.spec(d), skill: 0.5, seed: UInt64($0) + 9, duration: 40).score }.reduce(0, +) }
            ok(sc[0] > sc[1] && sc[1] > sc[2], "\(b.id): difficulties out of order \(sc.map { Int($0) })")
            for d in 0..<3 {
                let v = Rank.thresholds(b.id, d) ?? []
                ok(v.count == 4 && zip(v, v.dropFirst()).allSatisfy { $0 < $1 } && v[0] > 0, "\(b.id)#\(d): bad rank table \(v)")
                if b.spec(d).score == .track, let t = v.last { ok(t < 5700, "\(b.id)#\(d): top rank unreachable \(t)") }
            }
        }
        for t in AimType.skills { ok((2...3).contains(Benchmark.of(t).count), "\(t): \(Benchmark.of(t).count) benchmark scenarios") }
        // 11. Energy.
        let th = [660, 760, 850, 940]
        for (i, x) in th.enumerated() { ok(abs(Standing.scenarioEnergy(Double(x), th, 1) - Double(500 + i * 100)) < 1e-9, "energy at threshold \(x)") }
        ok(abs(Standing.scenarioEnergy(560, th, 1) - 400) < 1e-9 && abs(Standing.scenarioEnergy(280, th, 1) - 200) < 1e-9 && Standing.scenarioEnergy(0, th, 1) == 0, "energy below the first rank")
        ok(abs(Standing.scenarioEnergy(1030, th, 1) - 900) < 1e-9 && abs(Standing.scenarioEnergy(330, th, 0) - 50) < 1e-9, "energy above the last rank, and on the first difficulty")
        ok(Standing.harmonic([100, 300]) == 150 && Standing.harmonic([100, 0]) == 0, "harmonic mean")
        func stand(_ f: @escaping (Scenario, Int) -> Double?) -> Standing { Standing { id, d in f(Catalog.byId[id]!, d) } }
        let gold = stand { b, d in d == 0 ? Rank.thresholds(b.id, 0).map { Double($0[3]) } : nil }
        ok(gold.rank == 4 && gold.energy == 400 && gold.complete == 4 && gold.difficulty == 1, "all Gold: rank \(gold.rank) energy \(gold.energy) complete \(gold.complete)")
        let hole = stand { b, d in d == 0 && b.type != .linear ? 1e6 : nil }
        ok(hole.rank == 0 && hole.energy == 0 && hole.skill(.flick) == 499 && hole.measured == 8, "a missing skill means no rank")
        let weak = stand { b, d in d == 0 ? (b.type == .control ? Rank.thresholds(b.id, 0).map { Double($0[0]) } : 1e6) : nil }
        ok(weak.rank == 3 && weak.complete == 1 && weak.energy == 345, "one weak skill holds the rank down: \(weak.energy)")
        let one = stand { b, d in d == 0 ? (Benchmark.of(b.type)[0].id == b.id ? Rank.thresholds(b.id, 0).map { Double($0[1]) } : nil) : nil }
        ok(one.rank == 2 && one.complete == 0 && one.tiers[0].played == 9, "one scenario per skill is enough for a rank: \(one.rank)")
        let peak = stand { b, d in d == 2 ? Rank.thresholds(b.id, 2).map { Double($0[3]) * 1.1 } : nil }
        ok(peak.rank == 12 && peak.energy > 1200, "the last rank has no ceiling: \(peak.energy)")
        ok([0, 150, 200, 399, 400, 600, 800, 1000].map(Standing.level) == [0, 0, 1, 1, 2, 3, 4, 5], "training levels")
        // 12. Every built-in playlist, at every level, uses real scenarios at real difficulties.
        var lists: [Playlist] = (0..<3).flatMap { [Program.placement($0), Program.benchmark($0)] }
        for l in 0..<6 {
            for d in 0..<6 { for n in Program.Length.allCases { lists.append(Program.daily(d, l, n)) } }
            lists += AimType.skills.map { Program.focus($0, l) } + Program.games.flatMap(\.lists).map { $0.build(l) } + Program.weaknesses.map { $0.build(l) }
        }
        for p in lists {
            ok(!p.items.isEmpty && p.items.allSatisfy { i in Catalog.byId[i.id].map { i.tier < $0.tiers.count && i.runs > 0 } ?? false }, "playlist \(p.id): \(p.items.filter { Catalog.byId[$0.id] == nil }.map(\.id))")
            ok(!p.blurb.isEmpty && Set(p.sections.map(\.title)).count >= 1, "playlist \(p.id) has no description")
        }
        ok(Set(lists.map(\.id)).count == lists.count, "playlist ids repeat")
        for d in 0..<6 { let m = Program.Length.allCases.map { Program.daily(d, 1, $0).minutes }; ok((55...90).contains(m[0]) && (25...50).contains(m[1]) && (10...22).contains(m[2]), "\(Program.days[d].name) lasts \(m)") }
        for l in 0..<6 { let ids = Set((0..<6).flatMap { Program.daily($0, l, .full).items.map(\.id) }); ok(Benchmark.all.allSatisfy { ids.contains($0.id) }, "the week misses \(Benchmark.all.filter { !ids.contains($0.id) }.map(\.name)) at level \(l)") }
        // 13. Session bookkeeping, share codes, and settings saved by an older version.
        var log = TrainingLog(); let pl = Playlist(id: "x", name: "X", blurb: "", sections: [PlaySection(title: "", items: [PlayItem(id: "sixfold", tier: 0, runs: 2), PlayItem(id: "juke", tier: 1, runs: 1)])])
        log.mark(pl, 0); ok(log.next(pl) == 0 && log.left(pl) == 2, "one of two runs"); log.mark(pl, 0); ok(log.next(pl) == 1, "moves on after the last run"); log.skip(pl, 1); ok(log.next(pl) == nil && log.left(pl) == 0, "skipping finishes the list")
        log.progress["x"]!.day = "2000-01-01"; ok(log.next(pl) == 0 && log.left(pl) == 3, "progress starts fresh the next day")
        let lab = Generator.make(.control, tier: 2, seed: 5); var shared = pl; shared.sections[0].items.append(PlayItem(id: lab.id, tier: 2, runs: 3))
        let back = ShareCode.read(ShareCode.make(shared, custom: [lab]))
        ok(back?.0.items == shared.items && back?.1.first?.name == lab.name, "share code round trip"); ok(ShareCode.read("FOVEA1-nonsense") == nil && ShareCode.read("") == nil, "bad share codes are refused")
        var evil = lab; evil.count = 100_000; evil.speed = .greatestFiniteMagnitude; evil.duration = 1e12; ok(evil.safe.count <= 16 && evil.safe.speed <= 300 && evil.safe.duration <= 600, "shared scenarios are limited")
        if var o = try? JSONSerialization.jsonObject(with: JSONEncoder().encode({ var s = Settings(); s.custom = [lab]; s.aim.value = 35; return s }())) as? [String: Any], var c = (o["custom"] as? [[String: Any]])?.first {
            c["regen"] = nil; o["custom"] = [c]; let d = try! JSONSerialization.data(withJSONObject: o), s = Store.merged(Settings(), with: d)
            ok(s?.custom.first?.name == lab.name && s?.aim.value == 35, "settings from an older version with saved scenarios still load")
        }

        print("\(checks - fails.count)/\(checks) checks passed: \(Catalog.all.count) library, \(Benchmark.all.count) benchmark and \(Benchmark.variations.count) training scenarios, \(lists.count) playlists")
        for f in fails.prefix(60) { print("FAIL", f) }
        return fails.isEmpty ? 0 : 1
    }

    /// Lists every built-in playlist with its length on the Novice level.
    static func playlists() {
        func show(_ g: String, _ p: Playlist) { print("\(g.padding(toLength: 30, withPad: " ", startingAt: 0)) \(p.name.padding(toLength: 26, withPad: " ", startingAt: 0)) \(p.items.count) scenarios, \(p.minutes) min") }
        for d in 0..<6 { for n in Program.Length.allCases { show("Daily, \(n.label)", Program.daily(d, 1, n)) } }
        for t in AimType.skills { show("Focus", Program.focus(t, 1)) }
        for g in Program.games { for l in g.lists { show(g.name, l.build(1)) } }
        for w in Program.weaknesses { show("Weak spots", w.build(1)) }
    }

    /// Skill of the simulated player who earns each benchmark rank, Iron to Fovea.
    static let rankSkills: [Float] = (0..<12).map { 0.06 + 0.09 * Float($0) }

    /// Prints the tables used for stars and benchmark ranks.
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
        // Benchmark: every scenario is measured at all twelve skills, then each difficulty keeps its own four.
        let bj = Benchmark.all.flatMap { b in (0..<3).map { (b, $0) } }
        let bench = parallel(bj.count) { i -> String in
            let (b, d) = bj[i], n = 16
            // A straight line through the neighbouring skills smooths out luck.
            let ks = (0..<8).map { rankSkills[d * 4] - 0.09 + 0.09 * 5 / 7 * Float($0) }
            let ys = ks.map { k in (0..<n).map { Bot.play(b.spec(d), skill: k, seed: UInt64($0) + 300).score }.reduce(0, +) / Double(n) }
            let mx = Double(ks.reduce(0, +)) / 8, my = ys.reduce(0, +) / 8
            let m = zip(ks, ys).reduce(0.0) { $0 + (Double($1.0) - mx) * ($1.1 - my) } / ks.reduce(0.0) { $0 + pow(Double($1) - mx, 2) }
            let step = b.spec(d).score == .track || b.spec(d).score == .switching ? 25.0 : 50.0
            let v = (0..<4).map { r in Int(((my + m * (Double(rankSkills[d * 4 + r]) - mx)) / step).rounded() * step) }
            return "        \"\(b.id)#\(d)\": \(v),"
        }
        print("// Generated by `Fovea --calibrate`: mean scores of simulated players.\nenum Pars {\n    /// Five skill levels, for stars.\n    static let table: [String: [Int]] = [")
        rows.forEach { print($0) }
        print("    ]\n    /// Four ranks for each benchmark scenario and difficulty.\n    static let bench: [String: [Int]] = [")
        bench.forEach { print($0) }
        print("    ]\n}")
    }
}
