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

enum Page: String, CaseIterable { case home = "Home", benchmark = "Benchmark", training = "Training", scenarios = "Scenarios", lab = "Lab", progress = "Progress", look = "Look", settings = "Settings" }
enum Stage { case menu, playing, paused, results, complete }
/// A playlist being played.
struct Session: Equatable { var list: Playlist, index: Int; var item: PlayItem { list.items[index] } }
/// Something worth celebrating on the results screen.
struct RankUp: Equatable { var rank: Int, what: String }

final class AppModel: ObservableObject {
    @Published var settings: Settings { didSet { if settings != oldValue { settingsChanged(oldValue) } } }
    @Published var page: Page = .home { didSet { updatePreview() } }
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
    @Published var session: Session?
    @Published var log: TrainingLog { didSet { if log != oldValue { log.save() } } }
    @Published private(set) var standing = Standing()
    @Published var rankUps: [RankUp] = []
    @Published var autoLeft: Int?                       // seconds until a playlist moves on by itself
    @Published var benchTier = 0
    @Published var training: TrainingTab = .daily
    @Published var trainingPick: [TrainingTab: String] = [:]
    /// Runs since the current playlist was opened, for its summary.
    private(set) var sessionRuns: [(run: RunResult, best: Bool)] = []
    private var saveTimer: Timer?, autoTimer: Timer?

    init() {
        settings = Store.loadSettings(); log = TrainingLog.load()
        standing = Standing(history.best); benchTier = standing.difficulty
    }

    var allScenarios: [Scenario] { Catalog.all }
    func spec(_ id: String, _ tier: Int? = nil) -> ScenarioSpec? {
        Catalog.byId[id]?.spec(tier ?? (Benchmark.isBenchmark(id) ? benchTier : settings.tier)) ?? settings.custom.first { $0.id == id }
    }
    func name(_ id: String) -> String { Catalog.byId[id]?.name ?? settings.custom.first { $0.id == id }?.name ?? "Missing scenario" }
    /// The next score to aim for, and what it earns.
    func target(_ id: String, _ tier: Int) -> (score: Int, label: String)? {
        let best = history.best(id, tier) ?? 0
        if let th = Rank.thresholds(id, tier), let i = th.firstIndex(where: { best < Double($0) }) { return (th[i], Rank.names[tier * 4 + i + 1]) }
        if let th = Stars.thresholds(id, tier), let i = th.firstIndex(where: { best < Double($0) }) { return (th[i], "\(i + 1) star\(i == 0 ? "" : "s")") }
        return nil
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

    func refresh() { standing = Standing(history.best); benchTier = standing.difficulty; historyStamp += 1 }

    // MARK: flow
    func play(_ s: ScenarioSpec) {
        current = s; stopAuto(); stage = .playing
        host?.isHidden = true                      // nothing may sit above the Metal layer, or macOS has to composite
        engine.preview(nil); engine.play(s, info: info(s))
        if let w = window { w.makeFirstResponder(w.contentView); input.capture(in: w) }
    }
    /// What the player sees while they wait for the countdown, and the run to pace against.
    private func info(_ s: ScenarioSpec) -> RunInfo {
        var parts: [String] = []
        if let q = session, q.item.id == s.id { parts.append("Run \(min(log.done(q.list)[q.index] + 1, q.item.runs)) of \(q.item.runs)") }
        let b = history.bestRun(s.id, s.tier)
        if let b { parts.append("Best \(fmt(b.score))") }
        if let t = target(s.id, s.tier) { parts.append("\(t.label) at \(fmt(Double(t.score)))") }
        return RunInfo(note: parts.joined(separator: "    "), pace: b?.timeline ?? [])
    }
    func playOne(_ id: String, _ tier: Int? = nil) { session = nil; if let s = spec(id, tier) { play(s) } }
    func playSelected() { playOne(selected) }
    /// Opens a playlist where it was left, or at a chosen scenario.
    func start(_ p: Playlist, at: Int? = nil) {
        guard !p.items.isEmpty else { return }
        if at == nil, log.next(p) == nil { log.reset(p) }
        sessionRuns = []; session = Session(list: p, index: at ?? log.next(p) ?? 0); playItem()
    }
    private func playItem() {
        guard let q = session else { return }
        if let s = spec(q.item.id, q.item.tier) { play(s) } else { log.skip(q.list, q.index); next() }     // a deleted lab scenario
    }
    func again() { if let s = current { play(s) } }
    func next() {
        stopAuto()
        guard let q = session else { return again() }
        if let i = log.next(q.list, from: q.index) { session!.index = i; playItem() } else { complete(q.list) }
    }
    func skipItem() { guard let q = session else { return }; log.skip(q.list, q.index); next() }
    private func complete(_ p: Playlist) {
        engine.stop(); input.release()
        if !log.finished.contains(where: { $0.id == p.id && TrainingLog.day($0.date) == TrainingLog.day() }) { log.finished.append(.init(id: p.id, name: p.name, date: Date(), runs: log.done(p).reduce(0, +))) }
        stage = .complete; host?.isHidden = false
    }
    func stopAuto() { autoTimer?.invalidate(); autoTimer = nil; if autoLeft != nil { autoLeft = nil } }
    private func startAuto() {
        guard session != nil, settings.hud.autoNext > 0, NSApp.isActive else { return }
        autoLeft = settings.hud.autoNext
        autoTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let s = self, let l = s.autoLeft else { return }
            if s.stage != .results { s.stopAuto() } else if l <= 1 { s.next() } else { s.autoLeft = l - 1 }
        }
    }
    func pause() { guard stage == .playing else { return }; engine.pause(); input.release(); stage = .paused; host?.isHidden = false }
    func resume() { guard stage == .paused else { return }; stage = .playing; host?.isHidden = true; engine.resume(); if let w = window { input.capture(in: w) } }
    func toMenu() { engine.stop(); input.release(); stage = .menu; host?.isHidden = false; stopAuto(); session = nil; updatePreview() }
    func finished(_ r: RunResult) {
        input.release()
        let old = standing
        previousBest = history.best(r.scenario, r.tier); history.add(r); rankUps = []
        if Benchmark.isBenchmark(r.scenario) {
            standing = Standing(history.best)
            func rank(_ v: Double?) -> Int { (Rank.thresholds(r.scenario, r.tier) ?? []).filter { (v ?? 0) >= Double($0) }.count }
            if rank(r.score) > rank(previousBest) { rankUps.append(RankUp(rank: r.tier * 4 + rank(r.score), what: r.name)) }
            if standing.rank > old.rank { rankUps.insert(RankUp(rank: standing.rank, what: "overall"), at: 0) }
        }
        sessionRuns.append((r, r.score > (previousBest ?? 0)))
        if let q = session, q.item.id == r.scenario, q.item.tier == r.tier || Catalog.byId[r.scenario] == nil { log.mark(q.list, q.index) }
        result = r; historyStamp += 1; stage = .results; host?.isHidden = false; startAuto()
    }

    /// Keys handled outside text fields.
    func key(_ c: UInt16) -> Bool {
        if bindingFire { bindingFire = false; if c != 53 { settings.aim.fireKey = Int(c) }; return true }
        switch (stage, c) {
        case (.playing, 53): pause(); return true
        case (.playing, 15): engine.play(current!, info: info(current!)); return true
        case (.paused, 53): resume(); return true
        case (.paused, 15), (.results, 15): again(); return true
        case (.results, 36), (.results, 49): next(); return true
        case (.results, 4) where autoLeft != nil: stopAuto(); return true          // H holds the results
        case (.results, 53), (.complete, 53), (.complete, 36), (.complete, 49): toMenu(); return true
        case (.menu, 53): if window?.firstResponder is NSTextView { window?.makeFirstResponder(nil) }; return true
        case (.menu, 36) where page == .scenarios && settings.seenSetup && !(window?.firstResponder is NSTextView): playSelected(); return true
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
        h.frame = root.bounds; h.autoresizingMask = [.width, .height]; if #available(macOS 13, *) { h.sizingOptions = [] }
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
    private func move(to s: NSScreen) {
        let v = s.visibleFrame, w = min(window.frame.width, v.width), h = min(window.frame.height, v.height)
        window.setFrame(NSRect(x: v.midX - w / 2, y: v.midY - h / 2, width: w, height: h), display: true)
    }
    func windowDidExitFullScreen(_ n: Notification) {
        if pendingMove { pendingMove = false; relocate = true }      // macOS still has the window for a moment, so move it at the next check
        modeChanged()
    }
    // The setting decides the window mode. Any change that did not come from it is undone.
    private var changing = false, failures = 0, relocate = false
    func applyWindowMode() {
        let full = window.styleMask.contains(.fullScreen), want = model.settings.video.fullscreen && !windowed && !pendingMove
        guard !changing else { return }
        if relocate && !full { relocate = false; move(to: chosenScreen()) }
        guard full != want else { return }
        // Full screen opens on whichever display holds the window, and macOS may have put a new window on another one.
        if want && window.screen != chosenScreen() { move(to: chosenScreen()) }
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
    func applicationDidResignActive(_ n: Notification) { model.pause(); model.stopAuto() }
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
