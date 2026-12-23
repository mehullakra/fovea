import AppKit
import CCore

/// `Fovea --e2e`: drives the real window, render thread and input queue, then checks the outcome.
enum E2E {
    static func start(_ d: AppDelegate) {
        precondition(ProcessInfo.processInfo.environment["FOVEA_DATA"] != nil, "set FOVEA_DATA so your real history is untouched")
        let m = d.model
        DispatchQueue.global().async {
            var bad = 0, n = 0
            func ok(_ c: Bool, _ s: String) { n += 1; if !c { bad += 1 }; print(c ? "  ok  " : "  FAIL", s) }
            func main(_ f: @escaping () -> Void) { DispatchQueue.main.sync(execute: f) }
            func wait(_ s: Double) { Thread.sleep(forTimeInterval: s) }
            wait(0.6)
            main { m.settings.seenSetup = true; m.settings.hud.countdown = 0; m.settings.aim.game = .cs2; m.settings.aim.value = 1.5; m.settings.aim.dpi = 800; m.settings.aim.invertY = false }
            var sp = Catalog.byId["sixfold"]!.spec(0); sp.duration = 4
            main { m.play(sp) }
            wait(0.25)
            main { ok(m.host!.isHidden && m.stage == .playing, "menus are removed from above the game layer"); ok(m.input.capturing, "mouse is captured") }
            fv_input_enable(true)
            let a = m.engine.probe()
            // 400 reports at 1 kHz, 3 counts right and 1 up each.
            for i in 0..<400 { fv_input_push(fv_now(), 3, 1, Int32(FV_MOVE), 0); if i % 100 == 50 { fv_input_push(fv_now(), 0, 0, Int32(FV_FIRE_DOWN), 0); fv_input_push(fv_now(), 0, 0, Int32(FV_FIRE_UP), 0) }; usleep(700) }
            wait(0.05)
            let b = m.engine.probe(), want = Float(400 * 3 * 0.022 * 1.5)
            ok(abs(b.yaw - a.yaw - want) < 0.02 || m.input.rawMeter.total > 0 && abs(b.yaw - a.yaw - want) < 3, "1200 counts turn \(b.yaw - a.yaw)° (expected \(want)°)")
            ok(abs(b.pitch - a.pitch - want / 3) < 0.02 || m.input.rawMeter.total > 0 && abs(b.pitch - a.pitch - want / 3) < 3, "vertical matches: \(b.pitch - a.pitch)°")
            ok(b.shots - a.shots >= 4, "4 clicks registered \(b.shots - a.shots) shots")
            main { m.pause() }; wait(0.1); let p1 = m.engine.probe(); wait(0.6); let p2 = m.engine.probe()
            main { ok(m.stage == .paused && !m.host!.isHidden && !m.input.capturing, "pause shows the menu and frees the cursor") }
            ok(p1.elapsed == p2.elapsed && !p2.playing, "clock stops while paused")
            main { m.resume() }; wait(0.5); let p3 = m.engine.probe(); ok(abs(p3.elapsed - p2.elapsed) < 0.01, "one-second hold after resuming")
            wait(1.0); let p4 = m.engine.probe(); ok(p4.elapsed > p3.elapsed + 0.3 && p4.elapsed < p3.elapsed + 0.8, "clock continues without jumping (\(p4.elapsed - p3.elapsed) s)")
            let before = m.history.runs.count
            wait(4.2)
            main {
                ok(m.stage == .results && m.result != nil, "run ends on the results screen"); ok(m.history.runs.count == before + 1, "run was saved"); ok(!m.input.capturing, "cursor is released after the run")
                if let r = m.result { ok(r.timeline.count >= 3, "score timeline has \(r.timeline.count) points"); print(String(format: "       fps %.0f, input to frame %.2f ms", r.fps, r.latency)) }
            }
            // A full routine step, played by the simulated player through the live engine.
            m.engine.autopilot(0.9)
            main { m.settings.hud.autoNext = 0; m.start(Playlist(id: "t", name: "Test", blurb: "", sections: [PlaySection(title: "", items: [PlayItem(id: "roundup", tier: 1, runs: 1)])])) }; wait(3); let q = m.engine.probe()
            ok(q.kills > 2, "live engine: simulated player got \(q.kills) kills in 3 s")
            main { m.toMenu(); ok(m.stage == .menu && m.session == nil, "quit returns to the menu") }
            // Every run must end on its own, and a routine must carry on to its next scenario.
            func ends(_ s: Double) -> Bool { let e = fv_now() + s; while fv_now() < e { var r = false; main { r = m.stage == .results }; if r { return true }; wait(0.02) }; return false }
            var short = Catalog.byId["gridlock"]!.spec(0); short.duration = 0.35
            var ended = 0; for _ in 0..<16 { main { m.play(short) }; if ends(1.5) { ended += 1 }; main { m.toMenu() } }
            ok(ended == 16, "\(ended) of 16 runs end when the timer does")
            main { m.settings.custom = ["t1", "t2", "t3"].map { var c = short; c.id = $0; c.name = $0; return c } }
            let pl = Playlist(id: "my.e2e", name: "Test", blurb: "", sections: [PlaySection(title: "A", items: [PlayItem(id: "t1", tier: 0, runs: 2)]), PlaySection(title: "B", items: [PlayItem(id: "t2", tier: 0, runs: 1), PlayItem(id: "t3", tier: 0, runs: 1)])])
            main { m.start(pl) }; ok(ends(1.5), "playlist: first run ends")
            main { ok(m.autoLeft == nil, "playlist: waits when auto-continue is off"); m.next(); ok(m.stage == .playing && m.current?.id == "t1", "playlist: repeats a scenario for its second run") }
            ok(ends(1.5), "playlist: second run ends"); main { m.next(); ok(m.current?.id == "t2", "playlist: then moves to the next scenario"); m.pause(); m.toMenu() }
            main { ok(m.log.left(pl) == 2, "playlist: progress is kept after leaving"); ok(TrainingLog.load().left(pl) == 2, "playlist: progress is on disk"); m.start(pl); ok(m.current?.id == "t2", "playlist: continues where it was left") }
            ok(ends(1.5), "playlist: continues to the results"); main { m.next(); m.pause(); m.skipItem(); ok(m.stage == .complete && m.log.finished.last?.id == "my.e2e", "playlist: skipping the last scenario completes it") }
            main { m.toMenu(); m.log.reset(pl); m.settings.hud.autoNext = 1; m.start(pl) }; ok(ends(1.5), "auto-continue: run ends")
            main { ok(m.autoLeft == 1, "auto-continue: counts down") }; wait(1.2); main { ok(m.stage == .playing, "auto-continue: starts the next run by itself") }
            ok(ends(1.5), "auto-continue: next run ends"); main { m.stopAuto() }; wait(1.4); main { ok(m.stage == .results, "auto-continue: Hold stays on the results"); m.toMenu(); m.settings.hud.autoNext = 0 }
            // A benchmark score changes the standing and announces the rank.
            main {
                for t in AimType.skills { var r = RunResult(scenario: Benchmark.of(t)[0].id, name: "x", type: t, tier: 0, duration: 60, score: Double(Rank.thresholds(Benchmark.of(t)[0].id, 0)![1]), accuracy: 1); r.fps = 1; m.finished(r) }
                ok(m.standing.rank == 2 && m.rankUps.first?.what == "overall", "nine benchmark scores give an overall rank: \(Rank.names[m.standing.rank])"); ok(m.history.energyLine.last?.energy == m.standing.energy, "rank history matches"); m.toMenu()
            }
            // Numbers typed into the setup screen are kept without pressing Return.
            func fields() -> [NSTextField] { func all(_ v: NSView) -> [NSTextField] { (v as? NSTextField).map { $0.isEditable ? [$0] : [] } ?? v.subviews.flatMap(all) }; return all(m.host!).sorted { $0.convert(NSPoint.zero, to: nil).x < $1.convert(NSPoint.zero, to: nil).x } }
            func type(_ i: Int, _ s: String) {
                main { d.window.makeFirstResponder(fields()[i]) }; wait(0.15)
                main { if let e = d.window.firstResponder as? NSTextView { e.selectAll(nil); e.insertText("", replacementRange: e.selectedRange()); for c in s { e.insertText(String(c), replacementRange: e.selectedRange()) } } }; wait(0.15)
            }
            main { var s = Settings(); s.aim.dpi = 800; s.hud.countdown = 0; m.settings = s; m.page = .home }; wait(0.4)
            main { ok(fields().count == 2, "setup shows \(fields().count) number fields") }
            type(1, "1600"); type(0, "27.5"); main { m.settings.seenSetup = true }; wait(0.8)
            let kept = Store.loadSettings().aim; ok(kept.value == 27.5 && kept.dpi == 1600, "typed sensitivity is saved on Start training: \(kept.value) cm at \(Int(kept.dpi)) DPI")
            main { m.page = .settings }; wait(0.4); type(0, "33"); main { m.page = .home }; wait(0.8)
            ok(Store.loadSettings().aim.value == 33, "typed sensitivity is saved when leaving Settings")
            main { m.page = .settings }; wait(0.4); type(0, "")
            main { ok(m.settings.aim.value == 33, "an empty field keeps the last number"); m.settings.aim.convert(to: .valorant) }; wait(0.2)
            main { let v = m.settings.aim.value; ok(fields().first.flatMap { Double($0.stringValue) }.map { abs($0 - v) < 0.0001 } ?? false, "switching game while typing shows the converted number"); m.page = .home }; wait(0.4)
            main { ok(abs(m.settings.aim.cm360 - 33) < 0.01, "and keeps the same turn distance") }
            // Changing every look option during play must not disturb the run.
            main { m.play(Catalog.byId["hydra"]!.spec(1)) }
            for (i, st) in ArenaStyle.allCases.enumerated() { main { m.settings.arena.style = st; m.settings.target.material = TargetMaterial.allCases[i % 7]; m.settings.target.pattern = TargetPattern.allCases[i % 6]; m.settings.target.shape = TargetShape.allCases[i % 6]; m.settings.video.msaa = [1, 2, 4][i % 3] }; wait(0.09) }
            let z = m.engine.probe(); ok(z.running && z.playing, "all \(ArenaStyle.allCases.count) arenas, materials and patterns switch live")
            main { m.toMenu(); m.settings = Settings(); m.history.flush() }
            let reload = History().runs.count; ok(reload == m.history.runs.count && reload > before, "history reloads from disk (\(reload) runs)")
            print("\(n - bad)/\(n) end-to-end checks passed"); fflush(stdout); exit(bad == 0 ? 0 : 1)
        }
    }
}
