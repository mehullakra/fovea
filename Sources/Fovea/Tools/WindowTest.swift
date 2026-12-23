import AppKit
import CCore

/// `Fovea --e2e-window`: opens in full screen and checks that nothing but the setting ever changes that.
enum WindowTest {
    static func start(_ d: AppDelegate) {
        precondition(ProcessInfo.processInfo.environment["FOVEA_DATA"] != nil, "set FOVEA_DATA so your real settings are untouched")
        let m = d.model
        DispatchQueue.global().async {
            var bad = 0, n = 0
            func ok(_ c: Bool, _ s: String) { n += 1; if !c { bad += 1 }; print(c ? "  ok  " : "  FAIL", s); fflush(stdout) }
            func main<T>(_ f: @escaping () -> T) -> T { DispatchQueue.main.sync(execute: f) }
            func wait(_ s: Double) { Thread.sleep(forTimeInterval: s) }
            func full() -> Bool { main { d.window.styleMask.contains(.fullScreen) } }
            func until(_ s: Double, _ f: () -> Bool) -> Bool { let e = fv_now() + s; while fv_now() < e { if f() { return true }; wait(0.05) }; return f() }
            func event(_ down: Bool, _ code: UInt16, _ c: String, _ again: Bool) -> NSEvent {
                NSEvent.keyEvent(with: down ? .keyDown : .keyUp, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: d.window.windowNumber, context: nil, characters: c, charactersIgnoringModifiers: c, isARepeat: again, keyCode: code)!
            }
            /// A key press through the app's own event queue; `held` adds the repeats macOS sends for a long press.
            func press(_ code: UInt16, _ c: String, held: Int = 0) {
                main { NSApp.postEvent(event(true, code, c, false), atStart: false); for _ in 0..<held { NSApp.postEvent(event(true, code, c, true), atStart: false) }; NSApp.postEvent(event(false, code, c, false), atStart: false) }
                wait(0.15)
            }
            func esc(_ held: Int = 0) { press(53, "\u{1b}", held: held) }
            /// Stays in full screen for longer than the exit animation takes to begin.
            func stays(_ s: String) { wait(1.0); let f = full(); ok(f, s); if !f { _ = until(4, full); wait(0.8) } }

            ok(until(6, full), "opens in full screen"); wait(1)
            func on(_ s: NSScreen?) -> Bool { main { d.window.screen == s } }
            ok(on(main { d.chosenScreen() }), "opens on the chosen display: \(main { d.window.screen?.localizedName ?? "none" })")
            if let other = main({ NSScreen.screens.first { $0 != d.chosenScreen() } }) {
                main { m.settings.video.display = other.localizedName }
                ok(until(7) { on(other) && full() }, "changing the display moves full screen to \(other.localizedName)"); wait(1.2)
                main { m.settings.video.display = "auto" }
                ok(until(7) { on(AppDelegate.fastest()) && full() }, "and back to the fastest display"); wait(1.2)
            }
            main { m.settings.seenSetup = true; m.settings.hud.countdown = 0; m.playSelected() }; wait(0.4)
            esc(); ok(main { m.stage } == .paused, "Esc pauses"); stays("still full screen after a tap of Esc")
            esc(); ok(main { m.stage } == .playing, "Esc resumes"); wait(0.3)
            esc(6); ok(main { m.stage } == .paused, "holding Esc pauses once"); stays("still full screen after holding Esc")
            main { m.resume() }; wait(0.3); main { m.pause(); m.toMenu() }
            esc(); stays("still full screen after Esc in the menu")
            main { d.window.sendEvent(event(true, 53, "\u{1b}", false)) }; stays("still full screen when Esc reaches the window directly")
            ok(main { m.isFull }, "menus know they are in full screen")
            // Something outside Fovea takes the window out of full screen: it goes back by itself.
            main { d.window.switchFullScreen() }
            ok(until(4) { !full() }, "forced out of full screen"); ok(until(6, full), "returns to full screen on its own"); wait(1); ok(on(main { d.chosenScreen() }), "on the same display")
            // Changing the setting switches at once, sticks, and is saved.
            main { m.settings.video.fullscreen = false }
            ok(until(4) { !full() }, "the setting switches to a window"); wait(1.5); ok(!full(), "stays a window")
            wait(0.3); ok(!Store.loadSettings().video.fullscreen, "window choice is saved")
            main { m.play(Catalog.byId["sixfold"]!.spec(0)) }; wait(0.3); esc(); ok(main { m.stage } == .paused, "Esc pauses in a window"); wait(1); ok(!full(), "pausing keeps the window")
            main { m.toMenu() }
            // The shortcut and the green button are real changes of mind, so they change the setting.
            let cmdF = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command, .control], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: d.window.windowNumber, context: nil, characters: "\u{06}", charactersIgnoringModifiers: "f", isARepeat: false, keyCode: 3)!
            main { NSApp.postEvent(cmdF, atStart: false) }
            ok(until(4, full) && main { m.settings.video.fullscreen }, "Control Command F goes full screen and updates the setting"); wait(1)
            main { d.window.standardWindowButton(.zoomButton)?.performClick(nil) }
            ok(until(4) { !full() } && main { !m.settings.video.fullscreen }, "the green button leaves full screen and updates the setting"); wait(1.2); ok(!full(), "and it stays a window")
            print("\(n - bad)/\(n) window checks passed"); fflush(stdout); exit(bad == 0 ? 0 : 1)
        }
    }
}
