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
            main { m.start(Routine(id: "t", name: "Test", blurb: "", items: ["roundup", "juke"])) }; wait(3); let q = m.engine.probe()
            ok(q.kills > 2, "live engine: simulated player got \(q.kills) kills in 3 s")
            main { m.toMenu(); ok(m.stage == .menu && m.routine == nil, "quit returns to the menu") }
            // Changing every look option during play must not disturb the run.
            main { m.play(Catalog.byId["hydra"]!.spec(1)) }
            for (i, st) in ArenaStyle.allCases.enumerated() { main { m.settings.arena.style = st; m.settings.target.material = TargetMaterial.allCases[i % 7]; m.settings.target.pattern = TargetPattern.allCases[i % 6]; m.settings.target.shape = TargetShape.allCases[i % 6]; m.settings.video.msaa = [1, 2, 4][i % 3] }; wait(0.09) }
            let z = m.engine.probe(); ok(z.running && z.playing, "all \(ArenaStyle.allCases.count) arenas, materials and patterns switch live")
            main { m.toMenu(); m.settings = Settings(); m.history.flush() }
            let reload = History().runs.count; ok(reload == before + 1, "history reloads from disk (\(reload) runs)")
            print("\(n - bad)/\(n) end-to-end checks passed"); fflush(stdout); exit(bad == 0 ? 0 : 1)
        }
    }
}
