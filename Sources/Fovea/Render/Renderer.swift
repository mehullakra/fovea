import AppKit
import Metal
import QuartzCore
import simd

struct FrameUniforms {
    var viewProj = matrix_identity_float4x4
    var cam = SIMD4<Float>(), right = SIMD4<Float>(), up = SIMD4<Float>(), fwd = SIMD4<Float>()
    var roomMin = SIMD4<Float>(), roomMax = SIMD4<Float>()
    var wall = SIMD4<Float>(), line = SIMD4<Float>(), floorC = SIMD4<Float>(), accent = SIMD4<Float>()
    var arena = SIMD4<Float>(), arena2 = SIMD4<Float>()
    var hitC = SIMD4<Float>(), outline = SIMD4<Float>(), second = SIMD4<Float>(), viewport = SIMD4<Float>()
}
struct Instance { var a: SIMD4<Float>, b: SIMD4<Float>, color: SIMD4<Float>, fx: SIMD4<Float> }
struct Sprite { var p: SIMD4<Float>, color: SIMD4<Float>, k: SIMD4<Float> }

struct SceneData {
    var yaw: Float = 0, pitch: Float = 0, eye = V3(), vfov: Float = 1.2, time: Float = 0
    var roomMin = V3(-10, -3, -17), roomMax = V3(10, 6, 12)
    var spheres: [Instance] = [], solids: [Instance] = [], sprites: [Sprite] = [], hud: [HudQuad] = []
}

final class Renderer {
    static let format = MTLPixelFormat.bgra8Unorm_srgb
    let device: MTLDevice, queue: MTLCommandQueue
    /// Apple GPUs draw in on-chip tile memory and share textures with the CPU. Intel and AMD GPUs in older Macs do neither.
    let tiled: Bool
    private var cpuTexture: MTLStorageMode { tiled ? .shared : .managed }
    static func isTiled(_ d: MTLDevice) -> Bool { d.supportsFamily(.apple1) && ProcessInfo.processInfo.environment["FOVEA_GPU"] != "generic" }
    private let lib: MTLLibrary
    private(set) var target = TargetLook(), arena = ArenaLook()
    private var samples = 4
    private var bgP, tgtP, outP, sprP, hudP: MTLRenderPipelineState!
    private let depthW: MTLDepthStencilState, depthR: MTLDepthStencilState, depthOff: MTLDepthStencilState
    private let capsule: MTLBuffer, capsuleN: Int
    private var solid: MTLBuffer!, solidN = 0
    private var msaa: MTLTexture?, depth: MTLTexture?
    private var sky: MTLTexture, image: MTLTexture, imageAspect: Float = 1
    private var skyKey = "", imageKey = ""
    private(set) var atlas: TextAtlas

    private struct Slot { let uni, inst, sprites, hud: MTLBuffer }
    private var slots: [Slot] = [], slot = 0
    static let maxInst = 1024, maxSprites = 4096, maxHud = 2048

    init(device: MTLDevice, scale: Float) throws {
        self.device = device; tiled = Self.isTiled(device); queue = device.makeCommandQueue(maxCommandBufferCount: 8)!
        let cpu: MTLStorageMode = Self.isTiled(device) ? .shared : .managed
        let o = MTLCompileOptions(); if #available(macOS 15, *) { o.mathMode = .fast } else { o.fastMathEnabled = true }
        lib = try device.makeLibrary(source: shaderSource, options: o)
        func ds(_ f: MTLCompareFunction, _ w: Bool) -> MTLDepthStencilState { let d = MTLDepthStencilDescriptor(); d.depthCompareFunction = f; d.isDepthWriteEnabled = w; return device.makeDepthStencilState(descriptor: d)! }
        depthW = ds(.less, true); depthR = ds(.less, false); depthOff = ds(.always, false)
        let c = Meshes.capsule(); capsuleN = c.count
        capsule = device.makeBuffer(bytes: c, length: MemoryLayout<Vertex>.stride * c.count, options: .storageModeShared)!
        func tex(_ t: MTLTextureType) -> MTLTexture { let d = MTLTextureDescriptor(); d.textureType = t; d.pixelFormat = .rgba8Unorm_srgb; d.width = 1; d.height = 1; d.usage = .shaderRead; d.storageMode = cpu; return device.makeTexture(descriptor: d)! }
        sky = tex(.typeCube); image = tex(.type2D)
        atlas = TextAtlas(device: device, scale: scale, storage: cpu)
        for _ in 0..<3 {
            func b(_ n: Int) -> MTLBuffer { device.makeBuffer(length: n, options: [.storageModeShared, .hazardTrackingModeUntracked])! }
            slots.append(Slot(uni: b(1024), inst: b(MemoryLayout<Instance>.stride * Self.maxInst), sprites: b(MemoryLayout<Sprite>.stride * Self.maxSprites), hud: b(MemoryLayout<HudQuad>.stride * Self.maxHud)))
        }
        try configure(target: TargetLook(), arena: ArenaLook(), samples: 4, force: true)
    }

    func setScale(_ s: Float) { if s != atlas.scale { atlas = TextAtlas(device: device, scale: s, storage: cpuTexture) } }

    func configure(target t: TargetLook, arena a: ArenaLook, samples s: Int, force: Bool = false) throws {
        let s = device.supportsTextureSampleCount(s) ? s : 4
        let p = force || s != samples || t.material != target.material || t.pattern != target.pattern || a.style != arena.style
        if force || t.shape != target.shape {
            let m = Meshes.solid(t.shape); solidN = m.count
            solid = device.makeBuffer(bytes: m, length: MemoryLayout<Vertex>.stride * m.count, options: .storageModeShared)
        }
        target = t; arena = a; samples = s
        if p { try buildPipelines() }
        try loadImage()
        try bakeSky()
    }

    private func constants() -> MTLFunctionConstantValues {
        let c = MTLFunctionConstantValues()
        var s = Int32(arena.style.index), m = Int32(target.material.index), p = Int32(target.pattern.index)
        c.setConstantValue(&s, type: .int, index: 0); c.setConstantValue(&m, type: .int, index: 1); c.setConstantValue(&p, type: .int, index: 2)
        return c
    }
    private func pipeline(_ v: String, _ f: String, blend: Bool, samples: Int, depth: Bool = true) throws -> MTLRenderPipelineState {
        let d = MTLRenderPipelineDescriptor(), c = constants()
        d.label = f
        d.vertexFunction = try lib.makeFunction(name: v, constantValues: c); d.fragmentFunction = try lib.makeFunction(name: f, constantValues: c)
        d.rasterSampleCount = samples
        d.colorAttachments[0].pixelFormat = Self.format
        if depth { d.depthAttachmentPixelFormat = .depth32Float }
        if blend {
            let a = d.colorAttachments[0]!
            a.isBlendingEnabled = true
            a.sourceRGBBlendFactor = .one; a.sourceAlphaBlendFactor = .one
            a.destinationRGBBlendFactor = .oneMinusSourceAlpha; a.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        }
        return try device.makeRenderPipelineState(descriptor: d)
    }
    private func buildPipelines() throws {
        bgP = try pipeline("bg_v", "bg_f", blend: false, samples: samples)
        tgtP = try pipeline("tgt_v", "tgt_f", blend: true, samples: samples)
        outP = try pipeline("out_v", "out_f", blend: true, samples: samples)
        sprP = try pipeline("spr_v", "spr_f", blend: true, samples: samples)
        hudP = try pipeline("hud_v", "hud_f", blend: true, samples: samples)
    }

    private func loadImage() throws {
        guard arena.style.needsImage, arena.imagePath != imageKey else { return }
        guard let img = NSImage(contentsOfFile: arena.imagePath)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        imageKey = arena.imagePath
        let k = min(1, 4096 / CGFloat(max(img.width, img.height))), w = max(1, Int(CGFloat(img.width) * k)), h = max(1, Int(CGFloat(img.height) * k))
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm_srgb, width: w, height: h, mipmapped: true)
        d.usage = [.shaderRead, .renderTarget]; d.storageMode = cpuTexture
        guard let t = device.makeTexture(descriptor: d) else { return }
        var px = [UInt8](repeating: 0, count: w * h * 4)
        px.withUnsafeMutableBytes { b in
            let c = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            c?.interpolationQuality = .high; c?.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: px, bytesPerRow: w * 4)
        if let cb = queue.makeCommandBuffer(), let b = cb.makeBlitCommandEncoder() { b.generateMipmaps(for: t); b.endEncoding(); cb.commit() }
        image = t; imageAspect = Float(w) / Float(h); skyKey = ""
    }

    /// Procedural skies are far too slow to evaluate per frame, so they are rendered once
    /// into a cube map and only sampled during play.
    private func bakeSky() throws {
        guard arena.style.isSky else { return }
        let key = "\(arena.style)|\(arena.wall)|\(arena.line)|\(arena.floor)|\(arena.accent)|\(imageKey)"
        guard key != skyKey else { return }
        skyKey = key
        let n = tiled ? 2048 : 1024                 // slower GPUs bake a smaller sky
        let d = MTLTextureDescriptor.textureCubeDescriptor(pixelFormat: .bgra8Unorm_srgb, size: n, mipmapped: true)
        d.usage = [.renderTarget, .shaderRead]; d.storageMode = .private
        guard let t = device.makeTexture(descriptor: d) else { return }
        let p = try pipeline("bg_v", "sky_f", blend: false, samples: 1, depth: false)
        let faces: [(V3, V3, V3)] = [
            (V3(0,0,-1), V3(0,1,0), V3(1,0,0)), (V3(0,0,1), V3(0,1,0), V3(-1,0,0)), (V3(1,0,0), V3(0,0,-1), V3(0,1,0)),
            (V3(1,0,0), V3(0,0,1), V3(0,-1,0)), (V3(1,0,0), V3(0,1,0), V3(0,0,1)), (V3(-1,0,0), V3(0,1,0), V3(0,0,-1))]
        var u = FrameUniforms(); fill(&u)
        for i in 0..<6 {
            let r = MTLRenderPassDescriptor()
            r.colorAttachments[0].texture = t; r.colorAttachments[0].slice = i; r.colorAttachments[0].loadAction = .dontCare; r.colorAttachments[0].storeAction = .store
            // One submission per face, so a slow GPU never works long enough for macOS to stop it.
            guard let cb = queue.makeCommandBuffer(), let e = cb.makeRenderCommandEncoder(descriptor: r) else { continue }
            e.setRenderPipelineState(p)
            // Cube maps are left-handed; the world is right-handed, so z flips here and on lookup.
            let m = V3(1, 1, -1)
            var f = [SIMD4(faces[i].0 * m, 0), SIMD4(faces[i].1 * m, 0), SIMD4(faces[i].2 * m, 0)]
            e.setFragmentBytes(&u, length: MemoryLayout<FrameUniforms>.stride, index: 0)
            e.setFragmentBytes(&f, length: 48, index: 1); e.setFragmentTexture(image, index: 0)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); e.endEncoding(); cb.commit()
        }
        if let cb = queue.makeCommandBuffer(), let b = cb.makeBlitCommandEncoder() { b.generateMipmaps(for: t); b.endEncoding(); cb.commit(); cb.waitUntilCompleted() }
        sky = t
    }

    private func fill(_ u: inout FrameUniforms) {
        u.wall = SIMD4(arena.wall.linear, 1); u.line = SIMD4(arena.line.linear, 1)
        u.floorC = SIMD4(arena.floor.linear, 1); u.accent = SIMD4(arena.accent.linear, 1)
        u.arena = SIMD4(max(arena.scale, 0.2), arena.lineWidth, arena.brightness, arena.fog)
        u.arena2 = SIMD4(arena.shading, imageAspect, 0, 0)
        u.hitC = SIMD4(target.hit.linear, target.opacity)
        u.outline = SIMD4(target.outlineColor.linear, target.outline * atlas.scale)
        u.second = SIMD4(target.second.linear, target.health == .tint ? 1 : 0)
    }

    private func attachments(_ w: Int, _ h: Int) {
        if let d = depth, d.width == w, d.height == h, d.sampleCount == samples { return }
        func make(_ f: MTLPixelFormat) -> MTLTexture? {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: w, height: h, mipmapped: false)
            d.usage = .renderTarget; d.storageMode = tiled ? .memoryless : .private      // on Apple GPUs it lives only in tile memory
            if samples > 1 { d.textureType = .type2DMultisample; d.sampleCount = samples }
            return device.makeTexture(descriptor: d)
        }
        depth = make(.depth32Float); msaa = samples > 1 ? make(Self.format) : nil
    }

    static func basis(_ yaw: Float, _ pitch: Float) -> (f: V3, r: V3, u: V3) {
        let f = direction(yaw, pitch), y = rad(yaw), r = V3(cosf(y), 0, sinf(y))
        return (f, r, simd_cross(r, f))
    }

    func encode(_ s: SceneData, to out: MTLTexture) -> MTLCommandBuffer? {
        let w = out.width, h = out.height
        attachments(w, h)
        slot = (slot + 1) % slots.count
        let b = slots[slot]

        var u = FrameUniforms(); fill(&u)
        let (f, r, up) = Self.basis(s.yaw, s.pitch), tv = tanf(s.vfov / 2), th = tv * Float(w) / Float(h)
        let near: Float = 0.05, far: Float = 400, e = s.eye
        let view = simd_float4x4(columns: (SIMD4(r.x, up.x, -f.x, 0), SIMD4(r.y, up.y, -f.y, 0), SIMD4(r.z, up.z, -f.z, 0),
                                           SIMD4(-simd_dot(r, e), -simd_dot(up, e), simd_dot(f, e), 1)))
        let k = far / (near - far)
        let proj = simd_float4x4(columns: (SIMD4(1 / th, 0, 0, 0), SIMD4(0, 1 / tv, 0, 0), SIMD4(0, 0, k, -1), SIMD4(0, 0, k * near, 0)))
        u.viewProj = proj * view
        u.cam = SIMD4(e, s.time); u.right = SIMD4(r * th, 0); u.up = SIMD4(up * tv, 0); u.fwd = SIMD4(f, 2 * tv / Float(h))
        u.roomMin = SIMD4(s.roomMin, 0); u.roomMax = SIMD4(s.roomMax, 0); u.viewport = SIMD4(Float(w), Float(h), 0, 0)
        b.uni.contents().storeBytes(of: u, as: FrameUniforms.self)
        let ns = min(s.spheres.count, Self.maxInst / 2), nb = min(s.solids.count, Self.maxInst / 2)
        let st = MemoryLayout<Instance>.stride, off = st * Self.maxInst / 2
        s.spheres.withUnsafeBytes { if ns > 0 { b.inst.contents().copyMemory(from: $0.baseAddress!, byteCount: ns * st) } }
        s.solids.withUnsafeBytes { if nb > 0 { (b.inst.contents() + off).copyMemory(from: $0.baseAddress!, byteCount: nb * st) } }
        let np = min(s.sprites.count, Self.maxSprites), nh = min(s.hud.count, Self.maxHud)
        s.sprites.withUnsafeBytes { if np > 0 { b.sprites.contents().copyMemory(from: $0.baseAddress!, byteCount: np * MemoryLayout<Sprite>.stride) } }
        s.hud.withUnsafeBytes { if nh > 0 { b.hud.contents().copyMemory(from: $0.baseAddress!, byteCount: nh * MemoryLayout<HudQuad>.stride) } }

        let rp = MTLRenderPassDescriptor(), ca = rp.colorAttachments[0]!
        ca.loadAction = .dontCare                                   // the arena covers every pixel
        if let m = msaa { ca.texture = m; ca.resolveTexture = out; ca.storeAction = .multisampleResolve } else { ca.texture = out; ca.storeAction = .store }
        rp.depthAttachment.texture = depth; rp.depthAttachment.loadAction = .clear; rp.depthAttachment.clearDepth = 1; rp.depthAttachment.storeAction = .dontCare
        guard let cb = queue.makeCommandBufferWithUnretainedReferences(), let c = cb.makeRenderCommandEncoder(descriptor: rp) else { return nil }
        c.setVertexBuffer(b.uni, offset: 0, index: 0); c.setFragmentBuffer(b.uni, offset: 0, index: 0)
        c.setFrontFacing(.counterClockwise)
        c.setRenderPipelineState(bgP); c.setDepthStencilState(depthOff)
        c.setFragmentTexture(image, index: 0); c.setFragmentTexture(sky, index: 1)
        c.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)

        // Floor shadows sit first in the sprite list so targets draw over them.
        let shadows = s.sprites.prefix { $0.k.x == 4 }.count
        func sprites(_ a: Int, _ n: Int) {
            guard n > 0 else { return }
            c.setRenderPipelineState(sprP); c.setDepthStencilState(depthR); c.setCullMode(.none); c.setVertexBuffer(b.sprites, offset: 0, index: 1)
            c.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: n, baseInstance: a)
        }
        sprites(0, min(shadows, np))
        func bodies(_ v: MTLBuffer, _ nv: Int, _ o: Int, _ n: Int) {
            guard n > 0 else { return }
            c.setVertexBuffer(v, offset: 0, index: 1); c.setVertexBuffer(b.inst, offset: o, index: 2); c.setDepthStencilState(depthW)
            if target.outline > 0 { c.setRenderPipelineState(outP); c.setCullMode(.front); c.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: nv, instanceCount: n) }
            c.setRenderPipelineState(tgtP); c.setCullMode(.back); c.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: nv, instanceCount: n)
        }
        bodies(capsule, capsuleN, 0, ns); bodies(solid, solidN, off, nb)
        sprites(shadows, np - shadows)
        if nh > 0 {
            c.setRenderPipelineState(hudP); c.setDepthStencilState(depthOff); c.setCullMode(.none)
            c.setVertexBuffer(b.hud, offset: 0, index: 1); c.setFragmentTexture(atlas.texture, index: 0)
            c.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: nh)
        }
        c.endEncoding()
        return cb
    }

    /// Offscreen render, used for screenshots and visual tests.
    func snapshot(_ s: SceneData, _ w: Int, _ h: Int) -> CGImage? {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.format, width: w, height: h, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]; d.storageMode = cpuTexture
        guard let t = device.makeTexture(descriptor: d), let cb = encode(s, to: t) else { return nil }
        if !tiled, let b = cb.makeBlitCommandEncoder() { b.synchronize(resource: t); b.endEncoding() }
        cb.commit(); cb.waitUntilCompleted()
        if let e = cb.error { print("GPU error:", e) }
        var px = [UInt8](repeating: 0, count: w * h * 4)
        t.getBytes(&px, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        for i in stride(from: 3, to: px.count, by: 4) { px[i] = 255 }
        let p = CGDataProvider(data: Data(px) as CFData)!
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue), provider: p, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
