import AppKit
import Metal

/// `Fovea --shots <dir>`: renders contact sheets offscreen for visual checks.
enum Shots {
    static func color(_ l: TargetLook) -> (Float, Bool) -> V3 {
        { t, d in d ? l.decoy.linear : (l.coloring == .rainbow ? RGB.hue(t, s: 0.86).linear : (l.coloring == .duo && t >= 0.5 ? l.second.linear : l.color.linear)) }
    }
    static func scene(_ id: String, _ tier: Int, _ l: TargetLook, _ c: Crosshair, t: Double = 6, settings: Settings = Settings()) -> SceneData {
        let sim = Bot.play(Catalog.byId[id]!.spec(tier), skill: 0.8, seed: 5, shape: l.shape, duration: t)
        var s = SceneData(); Engine.build(sim, look: l, color: color(l), now: sim.now, into: &s)
        s.vfov = Float(settings.aim.verticalFOV); s.time = 3
        return s
    }
    static func sheet(_ r: Renderer, _ items: [(String, SceneData, TargetLook, ArenaLook, Crosshair)], cols: Int, w: Int, h: Int, to url: URL) {
        let rows = (items.count + cols - 1) / cols
        let ctx = CGContext(data: nil, width: cols * w, height: rows * h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        for (i, it) in items.enumerated() {
            try! r.configure(target: it.2, arena: it.3, samples: 4)
            var s = it.1; s.hud.removeAll()
            Engine.crosshair(it.4, cx: Float(w / 2), cy: Float(h / 2), scale: 1, into: &s.hud)
            r.atlas.draw(it.0, 10, 8, .small, SIMD4(1, 1, 1, 1), into: &s.hud)
            if let img = r.snapshot(s, w, h) { ctx.draw(img, in: CGRect(x: (i % cols) * w, y: (rows - 1 - i / cols) * h, width: w, height: h)) }
        }
        let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
        try! rep.representation(using: .png, properties: [:])!.write(to: url)
    }
    static func run(_ dir: String) {
        let d = URL(fileURLWithPath: dir), r = try! Renderer(device: MTLCreateSystemDefaultDevice()!, scale: 1)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        let ids = ["sixfold", "gridlock", "driftwood", "floodgate", "hydra", "trine", "gnats", "roundup", "juke", "headline"]
        sheet(r, Preset.all.enumerated().map { i, p in
            var t = TargetLook(), a = ArenaLook(), c = Crosshair(); p.apply(&t, &a, &c)
            return (p.id + " / " + ids[i], scene(ids[i], 0, t, c), t, a, c)
        }, cols: 3, w: 640, h: 360, to: d.appendingPathComponent("presets.png"))
        sheet(r, ArenaStyle.allCases.filter { !$0.needsImage }.map { st in
            var a = ArenaLook(); a.style = st
            if st.isSky { for p in Preset.all { var t = TargetLook(), b = ArenaLook(), c = Crosshair(); p.apply(&t, &b, &c); if b.style == st { a = b } } }
            if st == .dusk { a.wall = RGB(0x2B3560); a.line = RGB(0x8A4B6B); a.floor = RGB(0x2A2433); a.accent = RGB(0xFFA15C) }
            return (st.label, scene("sixfold", 0, TargetLook(), Crosshair()), TargetLook(), a, Crosshair())
        }, cols: 4, w: 480, h: 270, to: d.appendingPathComponent("arenas.png"))
        if let img = Bench.arg("--image") {
            sheet(r, [(ArenaStyle.wallpaper, Float(-90)), (.panorama, -90), (.wallpaper, 0), (.panorama, 0), (.wallpaper, 90), (.panorama, 90), (.wallpaper, 180), (.panorama, 180)].map { st, yaw in
                var a = ArenaLook(); a.style = st; a.imagePath = img
                var s = scene("sixfold", 0, TargetLook(), Crosshair()); s.yaw = yaw; s.pitch = 0
                return ("\(st.label) \(yaw)", s, TargetLook(), a, Crosshair())
            }, cols: 2, w: 720, h: 405, to: d.appendingPathComponent("image.png"))
        }
        var mats: [(String, SceneData, TargetLook, ArenaLook, Crosshair)] = []
        for (i, m) in TargetMaterial.allCases.enumerated() {
            var t = TargetLook(); t.material = m; t.shape = TargetShape.allCases[i % 6]; t.outline = i % 2 == 0 ? 0 : 2
            mats.append(("\(m.label) \(t.shape.label)", scene("gridlock", 0, t, Crosshair()), t, ArenaLook(), Crosshair()))
        }
        for p in TargetPattern.allCases { var t = TargetLook(); t.pattern = p; t.shape = p == .stripes ? .cube : .sphere; mats.append(("Pattern \(p.label)", scene("gridlock", 0, t, Crosshair()), t, ArenaLook(), Crosshair())) }
        for i in mats.indices { mats[i].1.vfov = 0.42 }
        sheet(r, mats, cols: 4, w: 480, h: 270, to: d.appendingPathComponent("targets.png"))
        sheet(r, ["pointblank", "hopscotch", "bodyguard", "carousel", "stopandpop", "signals", "dominoes", "peekaboo", "crossing"].map { ($0, scene($0, 1, TargetLook(), Crosshair(), t: 6.3), TargetLook(), ArenaLook(), Crosshair()) },
              cols: 3, w: 640, h: 360, to: d.appendingPathComponent("scenes.png"))
    }
}
