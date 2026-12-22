import AppKit
import SwiftUI
import QuartzCore
import CCore

final class MetalView: NSView {
    let metal = CAMetalLayer()
    var onResize: (() -> Void)?
    override init(frame: NSRect) { super.init(frame: frame); wantsLayer = true; layerContentsRedrawPolicy = .never }
    required init?(coder: NSCoder) { nil }
    override func makeBackingLayer() -> CALayer { metal }
    override var isOpaque: Bool { true }
    override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); onResize?() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); onResize?() }
}
final class GameWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    var onToggle: (() -> Void)?
    /// The menu item, its shortcut and the green button all land here, and change the setting rather than the window.
    override func toggleFullScreen(_ sender: Any?) { onToggle?() }
    func switchFullScreen() { super.toggleFullScreen(nil) }
    override func keyDown(with e: NSEvent) { if e.keyCode != 53 { super.keyDown(with: e) } }   // Esc must never leave full screen
}

enum Page: String, CaseIterable { case train = "Train", routines = "Routines", lab = "Lab", progress = "Progress", look = "Look", settings = "Settings" }
enum Stage { case menu, playing, paused, results }

final class AppModel: ObservableObject {
    @Published var settings: Settings { didSet { if settings != oldValue { settingsChanged(oldValue) } } }
    @Published var page: Page = .train { didSet { updatePreview() } }
    @Published var stage: Stage = .menu
    @Published var result: RunResult?
    @Published var previousBest: Double?
    @Published var selected = "sixfold"
    @Published var focus: AimType?
    @Published var uiScale: CGFloat = 1
    @Published var historyStamp = 0
    @Published var screenName = ""
    @Published var bindingFire = false
    @Published var previewBody: BodyKind = .ball { didSet { updatePreview() } }
    @Published var hidStatus = ""
    @Published var isFull = false

    let history = History(), audio = Audio(), input = InputHub()
    var engine: Engine!
    weak var window: NSWindow?
    var host: NSView?
    private(set) var current: ScenarioSpec?
    @Published var routine: Routine?
    @Published var routineIndex = 0
    private var saveTimer: Timer?

    init() { settings = Store.loadSettings() }

    var allScenarios: [Scenario] { Catalog.all }
    func spec(_ id: String, _ tier: Int? = nil) -> ScenarioSpec? {
        Catalog.byId[id]?.spec(tier ?? settings.tier) ?? settings.custom.first { $0.id == id }
    }

    // MARK: settings
    private func settingsChanged(_ old: Settings) {
        engine?.apply(settings)
        if settings.sound != old.sound { audio.apply(settings.sound) }
        if settings.input != old.input { input.setSource(settings.input); hidStatus = input.hidStatus }
        input.fireKey = settings.aim.fireKey
        if settings.video.renderScale != old.video.renderScale || settings.video.display != old.video.display { (NSApp.delegate as? AppDelegate)?.layoutChanged(moveDisplay: settings.video.display != old.video.display) }
        if settings.video.fullscreen != old.video.fullscreen { (NSApp.delegate as? AppDelegate)?.applyWindowMode() }
        saveTimer?.invalidate()
        saveTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { [weak self] _ in self.map { Store.save($0.settings) } }
    }
    func updatePreview() {
        guard stage == .menu, page == .look else { engine?.preview(nil); return }
        var s = ScenarioSpec(); s.id = "preview"; s.duration = 600; s.count = previewBody == .ball ? 6 : 3; s.size = previewBody == .ball ? 5.2 : 6
        s.fire = .beam; s.score = .switching; s.hp = 1; s.motion = .bounce; s.speed = 4; s.vertical = 1; s.yaw = 24; s.pitchLo = -13; s.pitchHi = 15; s.body = previewBody; s.sepMin = 9
        engine?.preview(s)
    }

    // MARK: flow
    func play(_ s: ScenarioSpec) {
        current = s; stage = .playing
        host?.isHidden = true                      // nothing may sit above the Metal layer, or macOS has to composite
        engine.preview(nil); engine.play(s)
        if let w = window { w.makeFirstResponder(w.contentView); input.capture(in: w) }
    }
    func playSelected() { routine = nil; if let s = spec(selected) { play(s) } }
    func start(_ r: Routine) { routine = r; routineIndex = 0; if let s = spec(r.items[0]) { play(s) } }
    func again() { if let s = current { play(s) } }
    func next() {
        guard let r = routine else { return again() }
        if routineIndex + 1 < r.items.count { routineIndex += 1; if let s = spec(r.items[routineIndex]) { play(s) } } else { routine = nil; toMenu() }
    }
    func pause() { guard stage == .playing else { return }; engine.pause(); input.release(); stage = .paused; host?.isHidden = false }
    func resume() { guard stage == .paused else { return }; stage = .playing; host?.isHidden = true; engine.resume(); if let w = window { input.capture(in: w) } }
    func toMenu() { engine.stop(); input.release(); stage = .menu; host?.isHidden = false; routine = nil; updatePreview() }
    func finished(_ r: RunResult) {
        input.release()
        previousBest = history.best(r.scenario, r.tier); history.add(r)
        result = r; historyStamp += 1; stage = .results; host?.isHidden = false
    }

    /// Keys handled outside text fields.
    func key(_ c: UInt16) -> Bool {
        if bindingFire { bindingFire = false; if c != 53 { settings.aim.fireKey = Int(c) }; return true }
        switch (stage, c) {
        case (.playing, 53): pause(); return true
        case (.playing, 15): engine.play(current!); return true
        case (.paused, 53): resume(); return true
        case (.paused, 15), (.results, 15): again(); return true
        case (.results, 36), (.results, 49): next(); return true
        case (.results, 53): toMenu(); return true
        case (.menu, 53): if window?.firstResponder is NSTextView { window?.makeFirstResponder(nil) }; return true
        case (.menu, 36) where page == .train && settings.seenSetup && !(window?.firstResponder is NSTextView): playSelected(); return true
        default: return false
        }
    }
    func toggleFavorite(_ id: String) {
        if let i = settings.favorites.firstIndex(of: id) { settings.favorites.remove(at: i) } else { settings.favorites.append(id) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let model = AppModel()
    var window: GameWindow!, metal: MetalView!
    private var activity: NSObjectProtocol?
    private var windowed = CommandLine.arguments.contains("--windowed")

    static func fastest() -> NSScreen? { NSScreen.screens.max { ($0.maximumFramesPerSecond, $0 == NSScreen.main ? 1 : 0) < ($1.maximumFramesPerSecond, $1 == NSScreen.main ? 1 : 0) } }
    func chosenScreen() -> NSScreen {
        let p = model.settings.video.display
        return NSScreen.screens.first { $0.localizedName == p } ?? Self.fastest() ?? NSScreen.main!
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        buildMenu()
        // Keeps App Nap, timer coalescing and display sleep away during training.
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical, .idleDisplaySleepDisabled], reason: "Aim training")
        let screen = chosenScreen(), v = screen.visibleFrame
        let size = NSSize(width: min(1480, v.width * 0.92), height: min(900, v.height * 0.92))
        window = GameWindow(contentRect: NSRect(x: v.midX - size.width / 2, y: v.midY - size.height / 2, width: size.width, height: size.height),
                            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "Fovea"; window.titlebarAppearsTransparent = true; window.titleVisibility = .hidden
        window.collectionBehavior = [.fullScreenPrimary]; window.minSize = NSSize(width: 1040, height: 660)
        window.backgroundColor = .black; window.isReleasedWhenClosed = false; window.acceptsMouseMovedEvents = true; window.delegate = self
        window.appearance = NSAppearance(named: .darkAqua)
        window.onToggle = { [weak self] in
            guard let s = self else { return }
            s.windowed = false; s.model.settings.video.fullscreen = !s.window.styleMask.contains(.fullScreen); s.applyWindowMode()
        }

        let root = NSView(frame: NSRect(origin: .zero, size: size))
        metal = MetalView(frame: root.bounds); metal.autoresizingMask = [.width, .height]
        root.addSubview(metal); window.contentView = root
        do { model.engine = try Engine(layer: metal.metal, audio: model.audio, scale: Float(screen.backingScaleFactor)) } catch {
            let a = NSAlert(); a.messageText = "Fovea could not start its renderer"; a.informativeText = "\(error)"; a.runModal(); NSApp.terminate(nil); return
        }
        model.window = window; model.input.window = window
        model.engine.onFinish = { [weak self] r in self?.model.finished(r) }
        model.audio.start(); model.audio.apply(model.settings.sound)
        model.input.onKey = { [weak self] k in self?.model.key(k) ?? false }
        model.input.fireKey = model.settings.aim.fireKey
        model.input.start(); model.input.setSource(model.settings.input); model.hidStatus = model.input.hidStatus
        model.engine.apply(model.settings)
        let h = NSHostingView(rootView: RootView().environmentObject(model))
        h.frame = root.bounds; h.autoresizingMask = [.width, .height]; h.sizingOptions = []
        root.addSubview(h); model.host = h
        metal.onResize = { [weak self] in self?.layoutChanged(moveDisplay: false) }
        layoutChanged(moveDisplay: false)
        NotificationCenter.default.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main) { [weak self] _ in self?.thermal() }
        thermal()
        if let i = CommandLine.arguments.firstIndex(of: "--uishots") {
            window.setContentSize(NSSize(width: 1660, height: 960)); window.orderBack(nil); UIShots.start(self, CommandLine.arguments[i + 1]); return
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        applyWindowMode()
        if CommandLine.arguments.contains("--bench") { Bench.start(self) }
        if CommandLine.arguments.contains("--e2e") { E2E.start(self) }
        if CommandLine.arguments.contains("--e2e-window") { WindowTest.start(self) }
    }

    private func thermal() { let s = ProcessInfo.processInfo.thermalState; model.engine.setThermal(s == .serious || s == .critical) }

    func layoutChanged(moveDisplay: Bool) {
        if moveDisplay {
            let s = chosenScreen()
            if window.screen != s {
                if window.styleMask.contains(.fullScreen) { pendingMove = true; applyWindowMode() } else { move(to: s) }
            }
        }
        guard let s = window.screen ?? NSScreen.main, model.engine != nil else { return }
        let b = s.backingScaleFactor, k = CGFloat(model.settings.video.renderScale), z = metal.bounds.size
        metal.metal.contentsScale = b
        let d = CGSize(width: max((z.width * b * k).rounded(), 2), height: max((z.height * b * k).rounded(), 2))
        if metal.metal.drawableSize != d { metal.metal.drawableSize = d }
        model.engine.display(refresh: Double(s.maximumFramesPerSecond), scale: Float(b * k))
        let u = min(max(min(z.width / 1500, z.height / 900), 0.72), 2.2)
        if abs(u - model.uiScale) > 0.01 { UI.k = u; model.uiScale = u }
        let name = "\(s.localizedName), \(s.maximumFramesPerSecond) Hz"
        if model.screenName != name { model.screenName = name }
    }
    private var pendingMove = false
    private func move(to s: NSScreen) { let v = s.visibleFrame, f = window.frame; window.setFrameOrigin(NSPoint(x: v.midX - f.width / 2, y: v.midY - f.height / 2)) }
    func windowDidExitFullScreen(_ n: Notification) {
        if pendingMove { pendingMove = false; move(to: chosenScreen()) }
        modeChanged()
    }
    // The setting decides the window mode. Any change that did not come from it is undone.
    private var changing = false, failures = 0
    func applyWindowMode() {
        let full = window.styleMask.contains(.fullScreen), want = model.settings.video.fullscreen && !windowed && !pendingMove
        guard !changing, full != want else { return }
        changing = true; window.switchFullScreen()
        // If macOS drops the request there is no callback at all, so look again.
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in if let s = self, s.changing { s.modeFailed() } }
    }
    private func modeChanged() {
        changing = false; failures = 0; model.isFull = window.styleMask.contains(.fullScreen)
        recheck(0.4)                               // macOS ignores a switch made inside its own callback
    }
    private func recheck(_ s: Double) { DispatchQueue.main.asyncAfter(deadline: .now() + s) { [weak self] in if NSApp.isActive { self?.applyWindowMode() } } }
    private func modeFailed() { changing = false; failures += 1; if failures < 4 { recheck(1) } }
    func windowDidFailToEnterFullScreen(_ w: NSWindow) { modeFailed() }
    func windowDidFailToExitFullScreen(_ w: NSWindow) { modeFailed() }
    func applicationDidBecomeActive(_ n: Notification) { if window != nil, window.isVisible { recheck(0.3) } }
    private var settled = false
    func windowDidEnterFullScreen(_ n: Notification) {
        // At launch macOS can open the full-screen space on another display. Correct that once.
        if !settled { settled = true; if window.screen != chosenScreen() {
            changing = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.layoutChanged(moveDisplay: true) }; return
        } }
        modeChanged()
    }
    func applicationDidChangeScreenParameters(_ n: Notification) { layoutChanged(moveDisplay: false) }
    func windowDidChangeScreen(_ n: Notification) { layoutChanged(moveDisplay: false) }
    func windowWillEnterFullScreen(_ n: Notification) { changing = true; model.pause() }
    func windowWillExitFullScreen(_ n: Notification) { changing = true; model.pause() }
    func windowDidResignKey(_ n: Notification) { model.pause() }
    func applicationDidResignActive(_ n: Notification) { model.pause() }
    func windowWillClose(_ n: Notification) { NSApp.terminate(nil) }
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ n: Notification) { model.input.release(); Store.save(model.settings); model.history.flush() }

    private func buildMenu() {
        let bar = NSMenu(), app = NSMenuItem(), view = NSMenuItem(), edit = NSMenuItem()
        app.submenu = NSMenu(); app.submenu!.addItem(withTitle: "Hide Fovea", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.submenu!.addItem(.separator()); app.submenu!.addItem(withTitle: "Quit Fovea", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        edit.submenu = NSMenu(title: "Edit")
        for (t, a, k) in [("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"), ("Paste", #selector(NSText.paste(_:)), "v"), ("Select All", #selector(NSText.selectAll(_:)), "a")] { edit.submenu!.addItem(withTitle: t, action: a, keyEquivalent: k) }
        view.submenu = NSMenu(title: "View")
        let f = view.submenu!.addItem(withTitle: "Toggle Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f"); f.keyEquivalentModifierMask = [.command, .control]
        bar.addItem(app); bar.addItem(edit); bar.addItem(view); NSApp.mainMenu = bar
    }
}
