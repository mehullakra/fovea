import AppKit
import SwiftUI

/// `Fovea --windowed --uishots <dir>`: fills a throwaway profile with simulated runs and saves every page as an image, at double resolution.
enum UIShots {
    static func start(_ d: AppDelegate, _ dir: String) {
        precondition(ProcessInfo.processInfo.environment["FOVEA_DATA"] != nil, "set FOVEA_DATA so your real history is untouched")
        let m = d.model, u = URL(fileURLWithPath: dir)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        if m.history.runs.isEmpty {
            let ids = Catalog.all.map(\.id)
            let rs = SelfTest.parallel(90) { i -> RunResult in
                let id = i < 14 ? "sixfold" : ids[(i * 7) % ids.count]
                var r = Bot.play(Catalog.byId[id]!.spec(i % 5 == 4 ? 2 : 1), skill: 0.25 + 0.5 * Float(i) / 90, seed: UInt64(i)).result(m.settings.aim)
                r.date = Date().addingTimeInterval(Double(i - 90) * 5400); r.fps = 498; r.latency = 1.6; return r
            }
            rs.forEach(m.history.add)
        }
        m.settings.seenSetup = true; m.settings.favorites = ["sixfold", "juke", "hydra"]
        if m.settings.custom.isEmpty { m.settings.custom = [Generator.make(.evasive, tier: 2, seed: 9), Generator.make(.flick, tier: 1, seed: 21)] }
        func run(_ id: String, _ k: Float) -> RunResult { var r = Bot.play(Catalog.byId[id]!.spec(1), skill: k, seed: 777).result(m.settings.aim); r.fps = 500; r.latency = 1.6; return r }
        var steps: [(String, () -> Void)] = Page.allCases.map { p in (p.rawValue.lowercased(), { m.stage = .menu; m.page = p }) }
        steps.append(("train-type", { m.page = .train; m.focus = .reactive; m.selected = "juke" }))
        steps.append(("results-click", { m.previousBest = 9000; m.result = run("sixfold", 0.7); m.stage = .results }))
        steps.append(("results-track", { m.previousBest = nil; m.result = run("juke", 0.4); m.stage = .results }))
        steps.append(("results-reaction", { m.previousBest = 640; m.routine = Routine.all[4]; m.routineIndex = 3; m.result = run("greenlight", 0.6); m.stage = .results }))
        steps.append(("paused", { m.routine = nil; m.stage = .paused }))
        steps.append(("setup", { m.stage = .menu; m.focus = nil; m.page = .train; m.settings.seenSetup = false }))
        steps.append(("look-target", { m.settings.seenSetup = true; var q = m.settings; Preset.all[3].apply(&q.target, &q.arena, &q.cross); m.settings = q; m.page = .look }))
        steps.append(("game-countdown", { m.host?.isHidden = true; m.engine.play(Catalog.byId["hydra"]!.spec(1)) }))
        steps.append(("wait", {})); steps.append(("wait", {})); steps.append(("wait", {}))
        steps.append(("game-play", {}))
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
