// Draws Fovea.icns: swift scripts/icon.swift <output.iconset>
import AppKit
let out = URL(fileURLWithPath: CommandLine.arguments[1])
try! FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
func draw(_ n: Int) -> Data {
    let c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let s = CGFloat(n), k = s / 1024
    func rgb(_ h: Int, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a) }
    let box = CGRect(x: 100 * k, y: 100 * k, width: 824 * k, height: 824 * k)
    c.addPath(CGPath(roundedRect: box, cornerWidth: 186 * k, cornerHeight: 186 * k, transform: nil)); c.clip()
    c.drawLinearGradient(CGGradient(colorsSpace: nil, colors: [rgb(0x2B2F36), rgb(0x0E0F11)] as CFArray, locations: [0, 1])!, start: CGPoint(x: 0, y: 924 * k), end: CGPoint(x: 0, y: 100 * k), options: [])
    let m = CGPoint(x: s / 2, y: s / 2)
    func ring(_ r: CGFloat, _ w: CGFloat, _ col: CGColor) { c.setStrokeColor(col); c.setLineWidth(w * k); c.strokeEllipse(in: CGRect(x: m.x - r * k, y: m.y - r * k, width: 2 * r * k, height: 2 * r * k)) }
    ring(300, 34, rgb(0xEDEAE3)); ring(196, 26, rgb(0xEDEAE3, 0.42))
    c.drawRadialGradient(CGGradient(colorsSpace: nil, colors: [rgb(0xFF5A36, 0.55), rgb(0xFF5A36, 0)] as CFArray, locations: [0, 1])!, startCenter: m, startRadius: 0, endCenter: m, endRadius: 190 * k, options: [])
    c.setFillColor(rgb(0xFF5A36)); c.fillEllipse(in: CGRect(x: m.x - 86 * k, y: m.y - 86 * k, width: 172 * k, height: 172 * k))
    return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
}
for b in [16, 32, 128, 256, 512] { for x in [1, 2] { try! draw(b * x).write(to: out.appendingPathComponent("icon_\(b)x\(b)\(x == 2 ? "@2x" : "").png")) } }
