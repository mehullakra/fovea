import Foundation

struct Preset: Identifiable {
    let id: String
    let apply: (inout TargetLook, inout ArenaLook, inout Crosshair) -> Void
    static let all: [Preset] = [
        Preset(id: "Ember") { t, a, c in t = TargetLook(); a = ArenaLook(); c.color = RGB(0x5CFFB0) },
        Preset(id: "Clinic") { t, a, c in
            t = TargetLook(); t.color = RGB(0xE5342B); t.material = .flat; t.kill = .none; t.shadow = false
            a = ArenaLook(style: .studio, wall: RGB(0xC9CDD2), line: RGB(0xA9AEB5), floor: RGB(0xB4B9BF), accent: RGB(0x8E949C), scale: 2, lineWidth: 0.03, brightness: 1, fog: 0.05, shading: 0.35)
            c.color = RGB(0x101114) },
        Preset(id: "Blueprint") { t, a, c in
            t = TargetLook(); t.color = RGB(0xFFE14D); t.material = .toon; t.outline = 2; t.outlineColor = RGB(0x071A33)
            a = ArenaLook(style: .blueprint, wall: RGB(0x0F3A6B), line: RGB(0x5E9BD6), floor: RGB(0x0C2F58), accent: RGB(0xE8F2FF), scale: 2.5, lineWidth: 0.035, brightness: 1, fog: 0.15, shading: 0.4)
            c.color = RGB(0xFFFFFF) },
        Preset(id: "Outrun") { t, a, c in
            t = TargetLook(); t.color = RGB(0x29F3FF); t.material = .neon; t.glow = 0.6; t.kill = .ring; t.shadow = false
            a = ArenaLook(style: .synthwave, wall: RGB(0x12062E), line: RGB(0xD62A7A), floor: RGB(0x0D0420), accent: RGB(0xFF8A3D), scale: 2, lineWidth: 0.05, brightness: 1, fog: 0.4, shading: 0.5)
            c.color = RGB(0xFFFFFF) },
        Preset(id: "Orbit") { t, a, c in
            t = TargetLook(); t.color = RGB(0xF5F0E6); t.material = .gloss; t.shadow = false
            a = ArenaLook(style: .space, wall: RGB(0x3A2A78), line: RGB(0x2A3350), floor: RGB(0x05060D), accent: RGB(0x1F8C9C), scale: 2, lineWidth: 0.04, brightness: 1, fog: 0.2, shading: 0.5)
            c.color = RGB(0xFFB02E) },
        Preset(id: "Meadow") { t, a, c in
            t = TargetLook(); t.color = RGB(0xD81E5B); t.material = .matte; t.outline = 1.5; t.outlineColor = RGB(0x2B0713)
            a = ArenaLook(style: .daylight, wall: RGB(0x3F86D8), line: RGB(0xCFE4F2), floor: RGB(0x6E9A58), accent: RGB(0xFFF1C9), scale: 3, lineWidth: 0.05, brightness: 0.95, fog: 0.3, shading: 0.4)
            c.color = RGB(0x101114) },
        Preset(id: "Boreal") { t, a, c in
            t = TargetLook(); t.color = RGB(0xFF9F5A); t.material = .neon; t.glow = 0.35; t.shape = .gem
            a = ArenaLook(style: .aurora, wall: RGB(0x040A18), line: RGB(0x123047), floor: RGB(0x07111C), accent: RGB(0x2BE88F), scale: 3, lineWidth: 0.03, brightness: 1, fog: 0.35, shading: 0.4)
            c.color = RGB(0xFFFFFF) },
        Preset(id: "Warehouse") { t, a, c in
            t = TargetLook(); t.color = RGB(0x31D6C4); t.material = .matte; t.pattern = .core; t.second = RGB(0xFFFFFF)
            a = ArenaLook(style: .concrete, wall: RGB(0x7E7B76), line: RGB(0x4A4844), floor: RGB(0x5E5B57), accent: RGB(0xD98E32), scale: 2.4, lineWidth: 0.04, brightness: 0.8, fog: 0.35, shading: 0.8)
            c.color = RGB(0xFF3B6B) },
        Preset(id: "Arcade") { t, a, c in
            t = TargetLook(); t.coloring = .rainbow; t.material = .toon; t.outline = 2.5; t.kill = .confetti
            a = ArenaLook(style: .checker, wall: RGB(0x2B2350), line: RGB(0x4A3D86), floor: RGB(0x1D1838), accent: RGB(0xFF5FA2), scale: 1.6, lineWidth: 0.04, brightness: 1, fog: 0.2, shading: 0.5)
            c.color = RGB(0xFFFFFF) },
        Preset(id: "Range") { t, a, c in
            t = TargetLook(); t.shape = .disc; t.pattern = .bullseye; t.color = RGB(0xF2EFE8); t.second = RGB(0xC8261B); t.material = .matte
            a = ArenaLook(style: .panels, wall: RGB(0x5A4634), line: RGB(0x2E2219), floor: RGB(0x3F3126), accent: RGB(0x8F6E4C), scale: 1.4, lineWidth: 0.04, brightness: 0.9, fog: 0.25, shading: 0.8)
            c.color = RGB(0x3DFF6E) },
    ]
}
