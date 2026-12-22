import AppKit
import CCore

/// `Fovea --bench [seconds] [--mode uncapped|capped|vsync] [--windowed]`: real on-screen timing, then quits.
enum Bench {
    static func arg(_ n: String) -> String? { let a = CommandLine.arguments; return a.firstIndex(of: n).flatMap { $0 + 1 < a.count ? a[$0 + 1] : nil } }
    static func start(_ d: AppDelegate) {
        let secs = arg("--bench").flatMap(Double.init) ?? 8, m = d.model
        var s = m.settings; s.hud.countdown = 0
        if let x = arg("--mode").flatMap(FrameMode.init) { s.video.mode = x }
        if let x = arg("--cap").flatMap(Int.init) { s.video.cap = x }
        if let x = arg("--msaa").flatMap(Int.init) { s.video.msaa = x }
        s.video.thermalGuard = false
        if let x = arg("--drawables").flatMap(Int.init) { m.engine.layer.maximumDrawableCount = x }
        let warm = arg("--warm").flatMap(Double.init) ?? 1
        let id = arg("--scenario") ?? "floodgate"
        let l = NSLock(); var pres: [Double] = [], delay: [Double] = []
        m.engine.bench = { start, _, p, _ in l.lock(); pres.append(p); delay.append(p - start); l.unlock() }
        DispatchQueue.main.asyncAfter(deadline: .now() + (d.window.styleMask.contains(.fullScreen) || !CommandLine.arguments.contains("--windowed") ? 2.5 : 0.8) + (arg("--settle").flatMap(Double.init) ?? 0)) {
            let t0 = fv_now()
            m.engine.apply(s)
            var sp = m.spec(id, 1)!; sp.duration = 1000
            m.host?.isHidden = true; m.stage = .menu
            m.engine.play(sp)
            if let sw = arg("--sweep") { return sweep(d, s, sw.split(separator: " ").map(String.init), secs, l, { (pres, delay) }, { pres = []; delay = [] }) }
            DispatchQueue.main.asyncAfter(deadline: .now() + warm) { l.lock(); pres.removeAll(); delay.removeAll(); l.unlock(); m.engine.phases = [[], [], [], [], []]; m.engine.trace = true }
            var perSec: [Int] = []
            m.engine.bench = { start, _, p, _ in l.lock(); pres.append(p); delay.append(p - start); let i = Int((p - t0) * 2); while perSec.count <= max(i, 0) { perSec.append(0) }; if i >= 0 { perSec[i] += 1 }; l.unlock() }
            DispatchQueue.main.asyncAfter(deadline: .now() + warm + secs) {
                let p = m.engine.perf; l.lock()
                let dl = delay.sorted(), iv = zip(pres.dropFirst(), pres).map { $0 - $1 }.sorted()
                func q(_ a: [Double], _ f: Double) -> Double { a.isEmpty ? 0 : a[min(Int(Double(a.count) * f), a.count - 1)] * 1000 }
                m.engine.trace = false
                for (i, n) in ["wait gpu", "drawable", "sim+scene", "encode", "total"].enumerated() {
                    let a = m.engine.phases[i].sorted(); if a.isEmpty { continue }
                    print(String(format: "  %@: p50 %.3f p95 %.3f p99 %.3f max %.2f", n.padding(toLength: 10, withPad: " ", startingAt: 0), a[a.count / 2], a[a.count * 95 / 100], a[a.count * 99 / 100], a.last!))
                }
                let sc = d.window.screen!
                print(String(format: "%@ %dHz %@ drawable %.0fx%.0f mode=%@ fullscreen=%d active=%d", sc.localizedName, sc.maximumFramesPerSecond, id, m.engine.layer.drawableSize.width, m.engine.layer.drawableSize.height, s.video.mode.rawValue, d.window.styleMask.contains(.fullScreen) ? 1 : 0, NSApp.isActive ? 1 : 0))
                print(String(format: "  fps %.0f  1%%low %.0f  gpu %.3f ms", p.fps, p.low, p.gpuMs))
                print(String(format: "  input sample -> on screen ms: median %.2f  p95 %.2f  p99 %.2f   (%d presented)", q(dl, 0.5), q(dl, 0.95), q(dl, 0.99), dl.count))
                print(String(format: "  present interval ms: median %.2f p99 %.2f", q(iv, 0.5), q(iv, 0.99)))
                print("  low-power", ProcessInfo.processInfo.isLowPowerModeEnabled, "occluded", !d.window.occlusionState.contains(.visible), "frame", d.window.frame)
                print("  presents per half second, x2:", perSec.map { $0 * 2 }, "thermal", ProcessInfo.processInfo.thermalState.rawValue)
                print(String(format: "  mouse: raw %d events %.0f Hz, system %.0f Hz, devices %@, audio buffer %.2f ms", m.input.rawMeter.total, m.input.rawMeter.hz, m.input.sysMeter.hz, m.input.pointerNames.joined(separator: ", "), m.audio.bufferMs))
                fflush(stdout); exit(0)
            }
        }
    }

    /// Each step is mode:cap:msaa:inflight:drawables:scenario:style
    static func sweep(_ d: AppDelegate, _ base: Settings, _ steps: [String], _ secs: Double, _ l: NSLock, _ get: @escaping () -> ([Double], [Double]), _ reset: @escaping () -> Void) {
        let m = d.model; var i = 0
        print("LG/builtin:", d.window.screen!.localizedName, m.engine.layer.drawableSize, "active", NSApp.isActive)
        func next() {
            guard i < steps.count else { fflush(stdout); exit(0) }
            let f = steps[i].split(separator: ":").map(String.init); i += 1
            var s = base; s.video.mode = FrameMode(rawValue: f[0])!; s.video.cap = Int(f[1])!; s.video.msaa = Int(f[2])!
            m.engine.setInflight(Int(f[3])!); m.engine.layer.maximumDrawableCount = Int(f[4])!
            if f.count > 6 { s.arena.style = ArenaStyle(rawValue: f[6])! }
            m.engine.apply(s); var sp = m.spec(f.count > 5 ? f[5] : "floodgate", 1)!; sp.duration = 1000; m.engine.play(sp)
            DispatchQueue.main.asyncAfter(deadline: .now() + (i == 1 ? 3.5 : 0.8)) {
                l.lock(); reset(); l.unlock(); m.engine.resetFrames(); m.engine.trace = true
                DispatchQueue.main.asyncAfter(deadline: .now() + secs) {
                    m.engine.trace = false; l.lock(); let (_, dl0) = get(); l.unlock(); let dl = dl0.sorted(), p = m.engine.perf, t = m.engine.phases
                    func q(_ a: [Double], _ x: Double) -> Double { a.isEmpty ? 0 : a[min(Int(Double(a.count) * x), a.count - 1)] * 1000 }
                    func w(_ k: Int, _ x: Double) -> Float { let a = t[k].sorted(); return a.isEmpty ? 0 : a[Int(Double(a.count - 1) * x)] }
                    print(String(format: "%@  fps %4.0f low %4.0f gpu %.2f | input->screen p50 %.2f p95 %.2f p99 %.2f | wait p50 %.2f p95 %.2f, drawable p50 %.2f p95 %.2f", f.joined(separator: ":").padding(toLength: 40, withPad: " ", startingAt: 0), p.fps, p.low, p.gpuMs, q(dl, 0.5), q(dl, 0.95), q(dl, 0.99), w(0, 0.5), w(0, 0.95), w(1, 0.5), w(1, 0.95)))
                    next()
                }
            }
        }
        next()
    }
}
