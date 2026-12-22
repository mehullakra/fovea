import AppKit
import QuartzCore

/// `Fovea --demo <dir>`: renders short gameplay clips off screen, played by the simulated player.
/// Each clip becomes a folder of numbered PNG frames. `scripts/media.sh` turns them into the README media.
enum Demo {
    struct Clip {
        var name: String, scenario: String, tier: Int, theme: String, skill: Float, from: Double, secs: Double
        var fov = 90.0, size = (960, 540), tweak: ((inout Settings) -> Void)? = nil
    }
    static let fps = 40.0
    static let clips: [Clip] = [
        Clip(name: "hero-1", scenario: "sixfold", tier: 0, theme: "Ember", skill: 0.92, from: 4, secs: 2),
        Clip(name: "hero-2", scenario: "floodgate", tier: 0, theme: "Outrun", skill: 0.85, from: 5, secs: 2),
        Clip(name: "hero-3", scenario: "bodyguard", tier: 1, theme: "Arcade", skill: 0.8, from: 6, secs: 2),
        Clip(name: "hero-4", scenario: "gnats", tier: 0, theme: "Boreal", skill: 0.85, from: 5, secs: 2),
        Clip(name: "hero-5", scenario: "headline", tier: 0, theme: "Range", skill: 0.85, from: 5, secs: 2),
        Clip(name: "clicking", scenario: "gridlock", tier: 1, theme: "Clinic", skill: 0.9, from: 5, secs: 3, size: (640, 360)),
        Clip(name: "dynamic", scenario: "driftwood", tier: 0, theme: "Blueprint", skill: 0.85, from: 7, secs: 3, size: (640, 360)),
        Clip(name: "tracking", scenario: "juke", tier: 1, theme: "Warehouse", skill: 0.8, from: 8, secs: 3, size: (640, 360)),
        Clip(name: "switching", scenario: "hydra", tier: 0, theme: "Orbit", skill: 0.85, from: 6, secs: 3, size: (640, 360)),
    ]

    /// Twelve looks, then twelve target styles, each as one labelled picture.
    static func galleries(_ root: URL) {
        let r = try! Renderer(device: MTLCreateSystemDefaultDevice()!, scale: 2.4)
        typealias Tile = (String, SceneData, TargetLook, ArenaLook, Crosshair)
        func sheet(_ items: [Tile], _ name: String) {
            let cols = 4, w = 600, h = 338, g = 12, rows = (items.count + cols - 1) / cols
            let W = cols * w + (cols - 1) * g, H = rows * h + (rows - 1) * g
            let x = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            x.interpolationQuality = .high
            for (i, it) in items.enumerated() {
                try! r.configure(target: it.2, arena: it.3, samples: 4)
                var s = it.1; s.hud.removeAll()
                let W2 = Float(w * 2), H2 = Float(h * 2), tw = r.atlas.width(it.0, .medium) / 2 + 24
                if it.4.opacity > 0 { Engine.crosshair(it.4, cx: W2 / 2, cy: H2 / 2, scale: 2, into: &s.hud) }
                s.hud.append(HudQuad(rect: SIMD4(24 + tw, H2 - 24 - 34, tw, 34), color: SIMD4(0.004, 0.005, 0.006, 0.72), k: SIMD4(4, 16, 0, 0)))
                r.atlas.draw(it.0, 48, H2 - 24 - 56, .medium, SIMD4(0.93, 0.92, 0.88, 1), into: &s.hud)
                let box = CGRect(x: (i % cols) * (w + g), y: (rows - 1 - i / cols) * (h + g), width: w, height: h)
                x.saveGState(); x.addPath(CGPath(roundedRect: box, cornerWidth: 14, cornerHeight: 14, transform: nil)); x.clip()
                x.draw(r.snapshot(s, w * 2, h * 2)!, in: box); x.restoreGState()
            }
            try! NSBitmapImageRep(cgImage: x.makeImage()!).representation(using: .png, properties: [:])!.write(to: root.appendingPathComponent(name))
        }
        var set = Settings(); set.aim.fov = 84
        let ids = ["sixfold", "gridlock", "driftwood", "floodgate", "hydra", "sixfold", "gnats", "roundup", "bodyguard", "headline"]
        var looks: [Tile] = Preset.all.enumerated().map { i, p in
            var t = TargetLook(), a = ArenaLook(), c = Crosshair(); p.apply(&t, &a, &c)
            return (p.id, Shots.scene(ids[i], 0, t, c, settings: set), t, a, c)
        }
        do {
            var t = TargetLook(), a = ArenaLook(); t.coloring = .rainbow; t.material = .gloss
            a.style = .hex; a.wall = RGB(0x16343A); a.line = RGB(0x2F7A80); a.floor = RGB(0x0F2428); a.scale = 2.6
            looks.append(("Your own: rainbow hex", Shots.scene("sixfold", 0, t, Crosshair(), t: 9, settings: set), t, a, Crosshair()))
            t = TargetLook(); a = ArenaLook(); t.shape = .diamond; t.material = .neon; t.color = RGB(0x7CF7FF); t.glow = 0.4; t.shadow = false
            a.style = .dusk; a.wall = RGB(0x2B3560); a.line = RGB(0x8A4B6B); a.floor = RGB(0x2A2433); a.accent = RGB(0xFFA15C)
            looks.append(("Your own: dusk", Shots.scene("driftwood", 0, t, Crosshair(), t: 8, settings: set), t, a, Crosshair()))
        }
        sheet(looks, "themes.png")
        func close(_ t: TargetLook) -> SceneData {
            var sp = Catalog.byId["sixfold"]!.spec(0); sp.count = 2; sp.size = 7; sp.sepMin = 9; sp.sepMax = 11
            let sim = Sim(sp, seed: 3, shape: t.shape); sim.start(at: 100); sim.advance(to: 100.5)
            let x = sim.targets[0]; sim.look(x.yaw - sim.camYaw, x.pitch - 0.8 - sim.camPitch)
            var s = SceneData(); Engine.build(sim, look: t, color: Shots.color(t), now: sim.now, into: &s); s.vfov = 0.24; s.time = 3
            return s
        }
        var none = Crosshair(); none.opacity = 0
        let hues: [UInt32] = [0xFF5A36, 0x5CC8FF, 0x7CFF6B, 0xFFD23F, 0xFF6BB5, 0x6BE3FF, 0xE8B84A]
        var tiles: [Tile] = TargetMaterial.allCases.enumerated().map { i, m in
            var t = TargetLook(); t.material = m; t.shape = TargetShape.allCases[i % 6]; t.color = RGB(hues[i]); if m == .neon { t.glow = 0.5 }; if m == .toon { t.outline = 4 }
            return ("\(m.label), \(t.shape.label.lowercased())", close(t), t, ArenaLook(), none)
        }
        for (i, p) in TargetPattern.allCases.filter({ $0 != .none }).enumerated() {
            var t = TargetLook(); t.pattern = p; t.color = RGB(hues[(i * 2 + 1) % 7]); t.second = p == .bullseye ? RGB(0xF2EFE8) : RGB(0x22262D); if p == .stripes { t.shape = .cube }
            tiles.append(("\(p.label) pattern", close(t), t, ArenaLook(), none))
        }
        sheet(tiles, "targets.png")
        print("galleries done")
    }

    static func run(_ dir: String) {
        let root = URL(fileURLWithPath: dir), fm = FileManager.default
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
        if CommandLine.arguments.contains("--galleries") { return galleries(root) }
        let only = Bench.arg("--clip")
        let e = try! Engine(layer: CAMetalLayer(), audio: Audio(), scale: 1.5)
        for c in clips where only == nil || c.name.hasPrefix(only!) {
            let d = root.appendingPathComponent(c.name)
            try? fm.createDirectory(at: d, withIntermediateDirectories: true)
            var s = Settings(); s.aim.fov = c.fov; s.hud.perf = false; s.video.msaa = 4
            Preset.all.first { $0.id == c.theme }!.apply(&s.target, &s.arena, &s.cross)
            c.tweak?(&s)
            var n = 0
            // Drawn at twice the size and scaled down, so edges stay clean after compression.
            e.record(Catalog.byId[c.scenario]!.spec(c.tier), s, skill: c.skill, seed: 5, from: c.from, secs: c.secs, fps: fps, w: c.size.0 * 2, h: c.size.1 * 2) { img in
                let x = CGContext(data: nil, width: c.size.0, height: c.size.1, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
                x.interpolationQuality = .high; x.draw(img, in: CGRect(x: 0, y: 0, width: c.size.0, height: c.size.1))
                let png = NSBitmapImageRep(cgImage: x.makeImage()!).representation(using: .png, properties: [:])!
                try! png.write(to: d.appendingPathComponent(String(format: "%04d.png", n))); n += 1
            }
            print("\(c.name): \(n) frames")
        }
    }
}
