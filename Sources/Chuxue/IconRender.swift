import AppKit
import Metal

/// `CHUXUE_ICON_OUT=<dir>` renders the icon's character layers with the app's own shaders,
/// so the icon shows the same snowman people meet on their Dock. scripts/icon.swift composes them.
enum IconRender {
    static let N = 1024

    static func run(out: String) -> Never {
        guard let r = Renderer() else { FileHandle.standardError.write("no Metal\n".data(using: .utf8)!); exit(1) }
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)

        let s: Float = 15
        let ground: Float = 902
        let man = FigureGPU(
            f0: V4(512, ground, s, 1),
            f1: V4(0.22, 1, -0.04, 0),
            f2: V4(0, 0.95, -0.15, 0),
            f3: V4(0.28, -0.12, 0, 1),
            f4: V4(1, 0, 0, 0),
            f5: V4(31, 0.35, 0, 1),
            f6: V4(10, 7.4, 0, 0.9))
        write(r, figures: [man], to: "\(out)/man.png")

        // The drift, drawn by the same pile shader as the Dock's snow.
        let n = N
        var h = [Float](repeating: 0, count: n)
        for i in 0..<n {
            let x = Float(i)
            h[i] = 150 + 16 * sin(x * 0.0062 + 0.4) + 7 * sin(x * 0.019 + 2.1) + 3 * sin(x * 0.05)
        }
        let drift = PileGPU(p0: V4(0, 968, Float(n), 0), p1: V4(0, 200, 0, 2), p2: V4(1, 0, 7.3, 0))

        var bulbs: [SpriteGPU] = [], glows: [SpriteGPU] = []
        let k: Float = 7
        for i in 0..<7 {
            let x = 170 + Float(i) * 114
            let y = 968 - h[Int(x)] + 4
            let col = World.bulbColors[i % World.bulbColors.count]
            let tilt = (hashf(Float(i) * 1.37) - 0.5) * 0.7
            let tip = V2(x + sin(tilt) * 2.4 * k, y - 2.4 * k * cos(tilt))
            glows.append(sprite(.glow, V2(x, y + 4), r: 26 * k, a: 0.55, w: 0.32, c: col))
            bulbs.append(sprite(.bulb, tip, r: 2.15 * k, a: 1, rot: tilt, seed: 1, c: col))
            glows.append(sprite(.glow, tip + V2(sin(tilt) * 1.2 * k, -1.2 * k), r: 13 * k, a: 0.75, w: 1, c: col))
        }
        write(r, piles: [drift], heights: h, sprites: bulbs, to: "\(out)/front.png")
        write(r, sprites: glows, black: true, to: "\(out)/glow.png")
        exit(0)
    }

    private static func write(_ r: Renderer, figures: [FigureGPU] = [], piles: [PileGPU] = [], heights: [Float] = [],
                              sprites: [SpriteGPU] = [], black: Bool = false, to path: String) {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: N, height: N, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .shared
        let tex = r.device.makeTexture(descriptor: d)!
        let rpd = MTLRenderPassDescriptor()
        rpd.colorAttachments[0].texture = tex
        rpd.colorAttachments[0].loadAction = .clear
        rpd.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: black ? 1 : 0)
        rpd.colorAttachments[0].storeAction = .store
        let cb = r.queue.makeCommandBuffer()!
        let enc = cb.makeRenderCommandEncoder(descriptor: rpd)!
        var u = Uniforms(origin: .zero, size: SIMD2(Float(N), Float(N)), time: 1.3, scale: 1, occN: 0)
        enc.setVertexBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
        enc.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
        var none = [V4(-1e5, -1e5, 0, 0)]
        enc.setFragmentBytes(&none, length: MemoryLayout<V4>.stride, index: 2)
        if !piles.isEmpty {
            let pb = r.device.makeBuffer(bytes: piles, length: piles.count * MemoryLayout<PileGPU>.stride)!
            let hb = r.device.makeBuffer(bytes: heights, length: heights.count * MemoryLayout<Float>.stride)!
            enc.setRenderPipelineState(r.pilePSO)
            enc.setVertexBuffer(pb, offset: 0, index: 0)
            enc.setFragmentBuffer(pb, offset: 0, index: 0)
            enc.setFragmentBuffer(hb, offset: 0, index: 3)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: piles.count)
        }
        if !figures.isEmpty {
            let b = r.device.makeBuffer(bytes: figures, length: figures.count * MemoryLayout<FigureGPU>.stride)!
            enc.setRenderPipelineState(r.figurePSO)
            enc.setVertexBuffer(b, offset: 0, index: 0)
            enc.setFragmentBuffer(b, offset: 0, index: 0)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: figures.count)
        }
        if !sprites.isEmpty {
            let b = r.device.makeBuffer(bytes: sprites, length: sprites.count * MemoryLayout<SpriteGPU>.stride)!
            enc.setRenderPipelineState(r.spritePSO)
            enc.setVertexBuffer(b, offset: 0, index: 0)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: sprites.count)
        }
        enc.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()

        var bytes = [UInt8](repeating: 0, count: N * N * 4)
        tex.getBytes(&bytes, bytesPerRow: N * 4, from: MTLRegionMake2D(0, 0, N, N), mipmapLevel: 0)
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        let ctx = CGContext(data: &bytes, width: N, height: N, bitsPerComponent: 8, bytesPerRow: N * 4, space: cs, bitmapInfo: info.rawValue)!
        let img = ctx.makeImage()!
        try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
