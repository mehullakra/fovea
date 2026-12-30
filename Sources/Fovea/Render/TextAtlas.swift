import AppKit
import Metal
import simd

struct HudQuad { var rect: SIMD4<Float>; var color: SIMD4<Float>; var uv = SIMD4<Float>(); var k = SIMD4<Float>() }

/// ASCII glyphs rasterised once at the exact pixel sizes the HUD uses.
final class TextAtlas {
    enum Face: Int, CaseIterable { case small, medium, large, huge }
    private struct Glyph { var uv: SIMD4<Float>; var w: Float; var adv: Float }
    let texture: MTLTexture
    private var glyphs: [[Glyph]] = []
    private var heights: [Float] = []
    let scale: Float

    init(device: MTLDevice, scale: Float, storage: MTLStorageMode) {
        self.scale = scale
        let sizes: [CGFloat] = [13, 20, 34, 84].map { $0 * CGFloat(scale) }
        let weights: [NSFont.Weight] = [.medium, .semibold, .semibold, .bold]
        let W = 2048; var H = 0
        var x = 2, y = 2
        struct Slot { var x: Int, y: Int, w: Int, h: Int, ch: String, attr: [NSAttributedString.Key: Any], face: Int, adv: CGFloat }
        var slots: [Slot] = []
        for f in Face.allCases {
            let font = NSFont.monospacedDigitSystemFont(ofSize: sizes[f.rawValue], weight: weights[f.rawValue])
            let attr: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
            let h = Int(ceil(font.ascender - font.descender)) + 4
            heights.append(Float(h))
            for c in 32..<127 {
                let s = String(UnicodeScalar(UInt8(c))), adv = (s as NSString).size(withAttributes: attr).width
                let w = Int(ceil(adv)) + 4
                if x + w + 2 > W { x = 2; y += h + 2 }
                slots.append(Slot(x: x, y: y, w: w, h: h, ch: s, attr: attr, face: f.rawValue, adv: adv)); x += w + 2
            }
            x = 2; y += h + 2
        }
        H = y + 2
        var px = [UInt8](repeating: 0, count: W * H)
        px.withUnsafeMutableBytes { b in
            let ctx = CGContext(data: b.baseAddress, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
            ctx.setAllowsFontSmoothing(false)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            for s in slots { (s.ch as NSString).draw(at: NSPoint(x: s.x + 2, y: H - s.y - s.h + 2), withAttributes: s.attr) }
            NSGraphicsContext.restoreGraphicsState()
        }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: W, height: H, mipmapped: false)
        d.usage = .shaderRead; d.storageMode = storage
        texture = device.makeTexture(descriptor: d)!
        texture.replace(region: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0, withBytes: px, bytesPerRow: W)
        glyphs = Face.allCases.map { _ in [] }
        for s in slots {
            glyphs[s.face].append(Glyph(uv: SIMD4(Float(s.x) / Float(W), Float(s.y) / Float(H), Float(s.x + s.w) / Float(W), Float(s.y + s.h) / Float(H)), w: Float(s.w), adv: Float(s.adv)))
        }
    }
    func width(_ s: String, _ f: Face) -> Float { s.utf8.reduce(0) { $0 + glyph(f, $1).adv } }
    private func glyph(_ f: Face, _ c: UInt8) -> Glyph { glyphs[f.rawValue][c >= 32 && c < 127 ? Int(c) - 32 : 31] }
    func height(_ f: Face) -> Float { heights[f.rawValue] }
    /// `align`: 0 left, 0.5 centre, 1 right. `y` is the top of the line.
    func draw(_ s: String, _ x: Float, _ y: Float, _ f: Face, _ color: SIMD4<Float>, align: Float = 0, into out: inout [HudQuad]) {
        var cx = (x - width(s, f) * align).rounded(); let h = heights[f.rawValue], ty = y.rounded()
        for c in s.utf8 {
            let g = glyph(f, c)
            if c != 32 { out.append(HudQuad(rect: SIMD4(cx - 2 + g.w / 2, ty + h / 2, g.w / 2, h / 2), color: color, uv: g.uv, k: SIMD4(1, 0, 0, 0))) }
            cx += g.adv
        }
    }
}
