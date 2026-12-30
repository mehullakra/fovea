import AppKit
import SwiftUI

/// `Fovea --windowed --uishots <dir>`: fills a throwaway profile with simulated runs and saves every page as an image, at double resolution.
enum UIShots {
    static func start(_ d: AppDelegate, _ dir: String) {
        precondition(ProcessInfo.processInfo.environment["FOVEA_DATA"] != nil, "set FOVEA_DATA so your real history is untouched")
        let m = d.model, u = URL(fileURLWithPath: dir)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        let fresh = CommandLine.arguments.contains("--fresh")      // the first day, with nothing played
        if m.history.runs.isEmpty && !fresh {
            // A believable player: strong at clicking, weaker at evasive switching, improving over five weeks.
            var jobs: [(String, Int, Float, Double)] = []
            for w in 0..<5 { for (i, b) in Benchmark.all.enumerated() where w < 4 || i % 3 == 0 { let g: Float = b.type == .evasive ? -0.1 : (b.type.group == .clicking ? 0.07 : 0); jobs.append((b.id, w < 3 ? 0 : 1, 0.14 + 0.085 * Float(w) + g + Float(i % 4) * 0.012, Double(w * 7 + i % 6))) } }
            for i in 0..<150 { jobs.append((Catalog.all[(i * 7) % Catalog.all.count].id, 1, 0.2 + 0.4 * Float(i) / 150, Double(i) * 0.23)) }
            let v = jobs.sorted { $0.3 < $1.3 }
            var rs = SelfTest.parallel(v.count) { i -> RunResult in var r = Bot.play(Catalog.byId[v[i].0]!.spec(v[i].1), skill: v[i].2, seed: UInt64(i)).result(m.settings.aim); r.fps = 498; r.latency = 1.6; return r }
            for i in rs.indices { rs[i].date = Date().addingTimeInterval((v[i].3 - 34.6) * 86400 + Double(i % 17) * 240) }
            rs.sort { $0.date < $1.date }; rs.forEach(m.history.add)
        }
        m.refresh()
        let monday = TrainingLog.weekStart().addingTimeInterval(3600 * 14)
        for d in 0..<TrainingLog.weekday() where d < 6 && !fresh { m.log.finished.append(.init(id: Program.daily(d, 2, .full).id, name: Program.days[d].name, date: monday.addingTimeInterval(Double(d) * 86400), runs: 60)) }
        m.settings.seenSetup = true; m.settings.favorites = ["sixfold", "juke", "hydra"]
        if m.settings.custom.isEmpty { m.settings.custom = [Generator.make(.evasive, tier: 2, seed: 9), Generator.make(.flick, tier: 1, seed: 21)] }
        func run(_ id: String, _ t: Int, _ k: Float) -> RunResult { var r = Bot.play(Catalog.byId[id]!.spec(t), skill: k, seed: 777).result(m.settings.aim); r.fps = 500; r.latency = 1.6; return r }
        let day = Program.daily(2, m.level("daily.tracking1", [.smooth, .control]), .full)
        if !fresh { for i in 0..<5 { for _ in 0..<day.items[i].runs { m.log.mark(day, i) } }; m.log.mark(day, 5) }
        var mine = Program.weaknesses[2].build(1); mine.id = "my.demo"; mine.name = "Lunch break"; if !fresh { m.log.mine = [mine] }
        var steps: [(String, () -> Void)] = Page.allCases.map { p in (p.rawValue.lowercased(), { m.stage = .menu; m.page = p }) }
        if fresh { steps = Array(steps.prefix(3)); steps.append(("progress", { m.page = .progress })) }
        else {
        steps.append(("training-day", { m.page = .training; m.training = .daily; m.trainingPick[.daily] = "tracking1" }))
        steps.append(("training-focus", { m.training = .focus }))
        steps.append(("training-games", { m.training = .games; m.trainingPick[.games] = "game.valorant.full" }))
        steps.append(("training-skills", { m.training = .skills }))
        steps.append(("training-mine", { m.training = .mine }))
        steps.append(("training-new", { let p = Playlist(id: "my.new", name: "New playlist", blurb: "", sections: []); m.log.mine.append(p); m.trainingPick[.mine] = "my.new" }))
        steps.append(("training-edit", { m.log.mine[1].sections = [PlaySection(title: "Scenarios", items: [PlayItem(id: "b.quartet", tier: 1, runs: 3), PlayItem(id: "juke", tier: 2, runs: 2), PlayItem(id: "b.anchor~smooth", tier: 2, runs: 1)])] }))
        steps.append(("scenarios-type", { m.page = .home; m.focus = .reactive; m.selected = "juke"; m.page = .scenarios }))
        steps.append(("results-click", { m.previousBest = 9000; m.result = run("sixfold", 1, 0.7); m.stage = .results }))
        steps.append(("results-track", { m.previousBest = nil; m.result = run("juke", 1, 0.4) }))
        steps.append(("results-session", {
            let r = run("b.threadline", 1, 0.66), k = (Rank.thresholds(r.scenario, 1) ?? []).filter { r.score >= Double($0) }.count
            m.session = Session(list: day, index: 5); m.previousBest = r.score - 212; m.result = r; m.rankUps = [RankUp(rank: 4 + k, what: "Threadline")]; m.autoLeft = 4
        }))
        steps.append(("results-reaction", { m.session = nil; m.autoLeft = nil; m.rankUps = []; m.previousBest = 640; m.result = { var r = run("greenlight", 1, 0.6); r.fps = 96; return r }() }))
        steps.append(("complete", { m.session = Session(list: day, index: 5); m.stage = .complete }))
        steps.append(("paused", { m.stage = .paused }))
        steps.append(("setup", { m.session = nil; m.stage = .menu; m.page = .home; m.settings.seenSetup = false }))
        steps.append(("look-target", { m.settings.seenSetup = true; var q = m.settings; Preset.all[3].apply(&q.target, &q.arena, &q.cross); m.settings = q; m.page = .look }))
        steps.append(("game-countdown", { m.host?.isHidden = true; m.engine.play(Catalog.byId["b.starlings"]!.spec(0), info: RunInfo(note: "Run 2 of 4    Best 1,840    Gold at 2,050", pace: (1...60).map { Float($0) * 30 })) }))
        steps.append(("wait", {})); steps.append(("wait", {})); steps.append(("wait", {})); steps.append(("wait", {})); steps.append(("wait", {}))
        steps.append(("game-play", {}))
        }
        var i = 0
        let k = 2
        m.engine.display(refresh: 60, scale: Float(k)); m.engine.autopilot(0.8)
        func next() {
            guard i < steps.count else { exit(0) }
            let s = steps[i]; i += 1; s.1()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                let v = m.host!, W = Int(v.bounds.width) * k, H = Int(v.bounds.height) * k
                let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: W, pixelsHigh: H, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
                r.size = v.bounds.size
                v.cacheDisplay(in: v.bounds, to: r)
                func save(_ img: CGImage?) {
                    let rect = CGRect(x: 0, y: 0, width: W, height: H)
                    let c = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                    if let img { c.draw(img, in: rect) }
                    if !v.isHidden { c.draw(r.cgImage!, in: rect) }
                    try? NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])?.write(to: u.appendingPathComponent(s.0 + ".png")); next()
                }
                m.engine.grab(W, H, save)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: next)
    }
}
