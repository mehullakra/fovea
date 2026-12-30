import Metal
import Foundation
import simd

struct RGB: Codable, Hashable {
    var r: Float, g: Float, b: Float
    init(_ r: Float, _ g: Float, _ b: Float) { self.r = r; self.g = g; self.b = b }
    init(_ hex: UInt32) {
        r = Float((hex >> 16) & 255) / 255; g = Float((hex >> 8) & 255) / 255; b = Float(hex & 255) / 255
    }
    /// Shaders work in linear light; the drawable converts back to sRGB.
    var linear: SIMD3<Float> {
        func f(_ c: Float) -> Float { c <= 0.04045 ? c / 12.92 : powf((c + 0.055) / 1.055, 2.4) }
        return SIMD3(f(r), f(g), f(b))
    }
    static func hue(_ h: Float, s: Float = 0.75, v: Float = 1) -> RGB {
        let i = floorf(h * 6), f = h * 6 - i, p = v * (1 - s), q = v * (1 - f * s), t = v * (1 - (1 - f) * s)
        switch Int(i) % 6 {
        case 0: return RGB(v, t, p); case 1: return RGB(q, v, p); case 2: return RGB(p, v, t)
        case 3: return RGB(p, q, v); case 4: return RGB(t, p, v); default: return RGB(v, p, q)
        }
    }
}

enum GameSens: String, Codable, CaseIterable, Identifiable {
    case cm360, valorant, cs2, apex, overwatch, cod, r6, fortnite, rivals
    var id: String { rawValue }
    var label: String {
        switch self {
        case .cm360: return "cm / 360°"; case .valorant: return "Valorant"; case .cs2: return "CS2 / Source"
        case .apex: return "Apex Legends"; case .overwatch: return "Overwatch 2"; case .cod: return "Call of Duty"
        case .r6: return "Rainbow Six"; case .fortnite: return "Fortnite (%)"; case .rivals: return "Marvel Rivals"
        }
    }
    /// Degrees turned per mouse count at sensitivity 1.
    var yaw: Double {
        switch self {
        case .cm360: return 0; case .valorant: return 0.07; case .cs2, .apex: return 0.022
        case .overwatch, .cod: return 0.0066; case .r6: return 0.00572957795
        case .fortnite: return 0.005555; case .rivals: return 0.0175
        }
    }
    var range: ClosedRange<Double> {
        switch self {
        case .cm360: return 5...120; case .valorant: return 0.02...3; case .cs2, .apex: return 0.1...10
        case .overwatch, .cod: return 0.3...35; case .r6: return 0.5...60; case .fortnite: return 0.5...40; case .rivals: return 0.1...10
        }
    }
}

struct AimSettings: Codable, Hashable {
    var game: GameSens = .cm360
    var value: Double = 40
    var dpi: Double = 800
    var fov: Double = 103          // horizontal, measured at 16:9
    var invertY = false
    var autoFire = false           // tracking scenarios fire without holding the button
    var fireKey: Int = -1          // optional keyboard fire key (virtual key code)

    var degPerCount: Double { AimSettings.degPerCount(game: game, value: value, dpi: dpi) }
    var cm360: Double { 360 / max(degPerCount, 1e-9) / dpi * 2.54 }
    static func degPerCount(game: GameSens, value: Double, dpi: Double) -> Double {
        game == .cm360 ? 360 / (value / 2.54 * dpi) : game.yaw * value
    }
    /// Switches the unit while keeping the physical sensitivity identical.
    mutating func convert(to g: GameSens) {
        let d = degPerCount
        value = g == .cm360 ? 360 / d / dpi * 2.54 : d / g.yaw
        game = g
    }
    var verticalFOV: Double { 2 * atan(tan(fov * .pi / 360) * 9 / 16) }
}

enum TargetShape: String, Codable, CaseIterable, Identifiable {
    case sphere, cube, diamond, gem, disc, hex
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}
enum TargetMaterial: String, Codable, CaseIterable, Identifiable {
    case matte, gloss, neon, flat, toon, hologram, metal
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    var index: Int { TargetMaterial.allCases.firstIndex(of: self)! }
}
enum TargetPattern: String, Codable, CaseIterable, Identifiable {
    case none, bullseye, core, stripes, checker, wire
    var id: String { rawValue }
    var label: String { self == .none ? "Plain" : rawValue.capitalized }
    var index: Int { TargetPattern.allCases.firstIndex(of: self)! }
}
enum TargetColoring: String, Codable, CaseIterable, Identifiable {
    case single, duo, rainbow
    var id: String { rawValue }
    var label: String { ["single": "One colour", "duo": "Two colours", "rainbow": "Rainbow"][rawValue]! }
}
enum SpawnAnim: String, Codable, CaseIterable, Identifiable {
    case instant, pop, fade
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}
enum KillEffect: String, Codable, CaseIterable, Identifiable {
    case none, burst, ring, confetti
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}
enum HealthStyle: String, Codable, CaseIterable, Identifiable {
    case none, bar, tint
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

struct TargetLook: Codable, Hashable {
    var shape: TargetShape = .sphere
    var material: TargetMaterial = .matte
    var pattern: TargetPattern = .none
    var coloring: TargetColoring = .single
    var color = RGB(0xFF5A36)
    var second = RGB(0xFFD23F)
    var hit = RGB(0xFFFFFF)
    var head = RGB(0xFFD23F)
    var decoy = RGB(0x4E8DFF)
    var outline: Float = 0          // pixels
    var outlineColor = RGB(0x101114)
    var glow: Float = 0             // 0...1
    var opacity: Float = 1
    var spawn: SpawnAnim = .pop
    var kill: KillEffect = .burst
    var health: HealthStyle = .bar
    var shadow = true
}

enum ArenaStyle: String, Codable, CaseIterable, Identifiable {
    case studio, grid, blueprint, checker, dots, hex, panels, concrete, stripes, wallpaper
    case daylight, space, synthwave, aurora, dusk, panorama
    var id: String { rawValue }
    var label: String {
        switch self {
        case .wallpaper: return "Your image"; case .panorama: return "Your sky"; case .space: return "Deep space"
        default: return rawValue.capitalized
        }
    }
    var index: Int { ArenaStyle.allCases.firstIndex(of: self)! }
    var isSky: Bool { index >= ArenaStyle.daylight.index }
    var needsImage: Bool { self == .wallpaper || self == .panorama }
}

struct ArenaLook: Codable, Hashable {
    var style: ArenaStyle = .grid
    var wall = RGB(0x2D3138)
    var line = RGB(0x4C535F)
    var floor = RGB(0x212429)
    var accent = RGB(0x7C8596)
    var scale: Float = 2.0          // metres per tile
    var lineWidth: Float = 0.05     // metres
    var brightness: Float = 1
    var fog: Float = 0.25
    var shading: Float = 0.5        // corner darkening
    var imagePath: String = ""
}

enum CrossStyle: String, Codable, CaseIterable, Identifiable {
    case cross, tee, dot, circle, circleDot, chevron
    var id: String { rawValue }
    var label: String { self == .circleDot ? "Circle + dot" : rawValue.capitalized }
}
struct Crosshair: Codable, Hashable {
    var style: CrossStyle = .cross
    var color = RGB(0x5CFFB0)
    var size: Float = 6
    var gap: Float = 3
    var thickness: Float = 2
    var dot = false
    var outline: Float = 1
    var opacity: Float = 1
    var hitmarker = true
}

enum HitSound: String, Codable, CaseIterable, Identifiable {
    case none, tick, pop, bell, thock, glass, coin
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}
struct SoundSettings: Codable, Hashable {
    var volume: Float = 0.6
    var hit: HitSound = .tick
    var kill: HitSound = .pop
    var miss = true
    var tracking = true
    var streakPitch = true
    var spatial = false
}

enum FrameMode: String, Codable, CaseIterable, Identifiable {
    case auto, uncapped, capped, vsync
    var id: String { rawValue }
    var label: String { ["auto": "Auto", "uncapped": "Uncapped", "capped": "Capped", "vsync": "VSync"][rawValue]! }
}
struct VideoSettings: Codable, Hashable {
    var mode: FrameMode = .auto
    var cap: Int = 400
    var msaa: Int = 4
    var renderScale: Float = 1
    var fullscreen = true
    var display: String = "auto"     // "auto" picks the fastest connected display
    var thermalGuard = true
}
enum InputSource: String, Codable, CaseIterable, Identifiable {
    case raw, hid, system
    var id: String { rawValue }
    var label: String { ["raw": "Raw", "hid": "Direct HID", "system": "macOS pointer"][rawValue]! }
}
struct HUDSettings: Codable, Hashable {
    var timer = true, score = true, accuracy = true, perf = true
    var scale: Float = 1
    var countdown: Int = 3
    var pace = true          // live difference from your best run
    var autoNext: Int = 5    // seconds before a playlist moves on by itself, 0 = never
}

struct Settings: Codable, Hashable {
    var aim = AimSettings()
    var target = TargetLook()
    var arena = ArenaLook()
    var cross = Crosshair()
    var sound = SoundSettings()
    var video = VideoSettings()
    var input: InputSource = .raw
    var hud = HUDSettings()
    var tier: Int = 1
    var favorites: [String] = []
    var custom: [ScenarioSpec] = []
    var seenSetup = false
}

enum Store {
    static let dir: URL = {
        var u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Fovea")
        if let o = ProcessInfo.processInfo.environment["FOVEA_DATA"] { u = URL(fileURLWithPath: o) }
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()

    /// Overlays saved JSON on the defaults, so adding a setting never resets the others.
    static func merged<T: Codable>(_ base: T, with data: Data) -> T? {
        guard let b = try? JSONSerialization.jsonObject(with: JSONEncoder().encode(base)),
              let s = try? JSONSerialization.jsonObject(with: data) else { return nil }
        func mix(_ a: Any, _ b: Any) -> Any {
            guard var x = a as? [String: Any], let y = b as? [String: Any] else { return b }
            for (k, v) in y { x[k] = x[k].map { mix($0, v) } ?? v }
            return x
        }
        var m = mix(b, s)
        // Saved scenarios sit in a list, so fill in anything a newer version added to them one by one.
        if var o = m as? [String: Any], let c = o["custom"] as? [Any], let e = try? JSONSerialization.jsonObject(with: JSONEncoder().encode(ScenarioSpec())) { o["custom"] = c.map { mix(e, $0) }; m = o }
        guard let d = try? JSONSerialization.data(withJSONObject: m) else { return nil }
        return try? JSONDecoder().decode(T.self, from: d)
    }
    /// Sensible picture quality for the Mac's own graphics. Everything can be changed in Settings.
    static func firstRun() -> Settings {
        var s = Settings()
        if let d = MTLCreateSystemDefaultDevice(), !Renderer.isTiled(d) { s.video.msaa = 2; if d.isLowPower || ProcessInfo.processInfo.environment["FOVEA_GPU"] == "generic" { s.video.renderScale = 0.75 } }
        return s
    }
    static func loadSettings() -> Settings {
        let u = dir.appendingPathComponent("settings.json")
        guard let d = try? Data(contentsOf: u) else { return firstRun() }
        if let s = merged(Settings(), with: d) { return s }
        // Unreadable: keep the old file for recovery rather than overwriting it.
        try? FileManager.default.copyItem(at: u, to: dir.appendingPathComponent("settings.unreadable.json"))
        return Settings()
    }
    static func save(_ s: Settings) {
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? e.encode(s).write(to: dir.appendingPathComponent("settings.json"), options: .atomic)
    }
}
