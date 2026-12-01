import AppKit
import MetalKit

struct Uniforms {
    var origin: SIMD2<Float>
    var size: SIMD2<Float>
    var time: Float
    var scale: Float
    var occN: Int32
    var pad: Int32 = 0
}

final class Renderer {
    let device: MTLDevice
    let queue: MTLCommandQueue
    let flakePSO: MTLRenderPipelineState
    let pilePSO: MTLRenderPipelineState
    let spritePSO: MTLRenderPipelineState
    let figurePSO: MTLRenderPipelineState
    let starPSO: MTLRenderPipelineState
    let labelPSO: MTLRenderPipelineState
    let labels: LabelAtlas
    let moonTex: MTLTexture?
    let skyTex: MTLTexture?

    init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        self.device = device
        self.queue = queue
        do {
            let lib = try device.makeLibrary(source: shaderSource + fireworksShaderSource + residentShaderSource + moonShaderSource + sakuraShaderSource + rainShaderSource + autumnShaderSource + qixiShaderSource + festiveShaderSource + labelShaderSource, options: nil)
            func pso(_ v: String, _ f: String) throws -> MTLRenderPipelineState {
                let d = MTLRenderPipelineDescriptor()
                d.vertexFunction = lib.makeFunction(name: v)
                d.fragmentFunction = lib.makeFunction(name: f)
                let c = d.colorAttachments[0]!
                c.pixelFormat = .bgra8Unorm
                c.isBlendingEnabled = true
                c.rgbBlendOperation = .add
                c.alphaBlendOperation = .add
                c.sourceRGBBlendFactor = .one
                c.sourceAlphaBlendFactor = .one
                c.destinationRGBBlendFactor = .oneMinusSourceAlpha
                c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
                return try device.makeRenderPipelineState(descriptor: d)
            }
            flakePSO = try pso("flakeV", "flakeF")
            pilePSO = try pso("pileV", "pileF")
            spritePSO = try pso("spriteV", "spriteF")
            figurePSO = try pso("figV", "figF")
            starPSO = try pso("starV", "starF")
            labelPSO = try pso("labelV", "labelF")
            guard let atlas = LabelAtlas(device: device) else { return nil }
            labels = atlas
            moonTex = Renderer.loadTexture(device, "moon", "jpg")
            skyTex = Renderer.loadTexture(device, "milkyway", "jpg")
        } catch {
            NSLog("初雪 shader error: \(error)")
            return nil
        }
    }

    /// Images shipped in Contents/Resources; a bare `swift build` binary reads them from the source tree.
    static func loadTexture(_ device: MTLDevice, _ name: String, _ ext: String) -> MTLTexture? {
        let dev = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Resources/\(name).\(ext)").standardized
        guard let url = Bundle.main.url(forResource: name, withExtension: ext)
                ?? (FileManager.default.fileExists(atPath: dev.path) ? dev : nil) else { return nil }
        let loader = MTKTextureLoader(device: device)
        return try? loader.newTexture(URL: url, options: [.SRGB: false, .generateMipmaps: true, .textureStorageMode: MTLStorageMode.private.rawValue])
    }

    /// Draws one screen's share of the world: far flakes, piles, figures, near flakes, the glass.
    func encode(_ world: World, into enc: MTLRenderCommandEncoder, arena: FrameArena, rect: CGRect, scale: Float) {
        var u = Uniforms(origin: SIMD2(Float(rect.minX), Float(rect.minY)),
                         size: SIMD2(Float(rect.width), Float(rect.height)),
                         time: Float(world.time), scale: scale,
                         occN: Int32(world.gOcc.count))
        let occ = arena.put("occ", world.gOcc.isEmpty ? [V4(-1e5, -1e5, 0, 0)] : world.gOcc)
        enc.setVertexBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
        enc.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
        enc.setFragmentBuffer(occ, offset: 0, index: 2)
        if let moonTex { enc.setFragmentTexture(moonTex, index: 1) }
        if let skyTex { enc.setFragmentTexture(skyTex, index: 2) }

        let flakes = arena.put("flakes", world.gFlakes)
        func drawFlakes(_ r: Range<Int>) {
            guard !r.isEmpty, let flakes else { return }
            enc.setRenderPipelineState(flakePSO)
            enc.setVertexBuffer(flakes, offset: r.lowerBound * MemoryLayout<FlakeGPU>.stride, index: 0)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: r.count)
        }
        func drawSprites(_ key: String, _ list: [SpriteGPU]) {
            guard !list.isEmpty, let b = arena.put(key, list) else { return }
            enc.setRenderPipelineState(spritePSO)
            enc.setVertexBuffer(b, offset: 0, index: 0)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: list.count)
        }

        drawFlakes(world.flakeRanges.far)

        if !world.gSky.isEmpty {
            var su = u
            su.pad = 1
            enc.setFragmentBytes(&su, length: MemoryLayout<Uniforms>.stride, index: 1)
            drawSprites("sky", world.gSky)
            enc.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
        }
        if !world.gStars.isEmpty, let stars = arena.put("stars", world.gStars) {
            var fw = SIMD4<Float>(Float(world.fireworks.clock), world.wind * 0.15, 0, 0)
            enc.setRenderPipelineState(starPSO)
            enc.setVertexBuffer(stars, offset: 0, index: 0)
            enc.setVertexBytes(&fw, length: MemoryLayout<SIMD4<Float>>.stride, index: 3)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: world.gStars.count * 8)
        }

        if !world.gPiles.isEmpty, let piles = arena.put("piles", world.gPiles), let heights = arena.put("heights", world.gHeights) {
            enc.setRenderPipelineState(pilePSO)
            enc.setVertexBuffer(piles, offset: 0, index: 0)
            enc.setFragmentBuffer(piles, offset: 0, index: 0)
            enc.setFragmentBuffer(heights, offset: 0, index: 3)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: world.gPiles.count)
        }

        drawSprites("back", world.gBack)

        if !world.gFigures.isEmpty, let figs = arena.put("figs", world.gFigures) {
            enc.setRenderPipelineState(figurePSO)
            enc.setVertexBuffer(figs, offset: 0, index: 0)
            enc.setFragmentBuffer(figs, offset: 0, index: 0)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: world.gFigures.count)
        }

        drawSprites("front", world.gFront)
        if !world.gLabels.isEmpty {
            let inst = labels.instances(world.gLabels)
            if !inst.isEmpty, let b = arena.put("labels", inst) {
                enc.setRenderPipelineState(labelPSO)
                enc.setVertexBuffer(b, offset: 0, index: 0)
                enc.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 1)
                if let occ { enc.setFragmentBuffer(occ, offset: 0, index: 2) }
                enc.setFragmentTexture(labels.texture, index: 0)
                enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: inst.count)
            }
        }
        drawFlakes(world.flakeRanges.mid)
        drawFlakes(world.flakeRanges.near)
        drawSprites("glass", world.gGlass)
    }
}

/// Grow-only buffer ring so each in-flight frame owns its memory.
final class FrameArena {
    private var buffers: [String: MTLBuffer] = [:]
    let device: MTLDevice
    init(device: MTLDevice) { self.device = device }

    func put<T>(_ key: String, _ array: [T]) -> MTLBuffer? {
        let bytes = max(array.count * MemoryLayout<T>.stride, 16)
        if buffers[key] == nil || buffers[key]!.length < bytes {
            buffers[key] = device.makeBuffer(length: bytes * 3 / 2 + 1024, options: .storageModeShared)
        }
        guard let b = buffers[key] else { return nil }
        array.withUnsafeBytes { raw in
            if let base = raw.baseAddress { b.contents().copyMemory(from: base, byteCount: raw.count) }
        }
        return b
    }
}

final class OverlayView: MTKView, MTKViewDelegate {
    let renderer: Renderer
    unowned let controller: Controller
    var screenRect: CGRect
    private var arenas: [FrameArena]
    private var frameIndex = 0
    private let inflight = DispatchSemaphore(value: 3)

    init(frame: CGRect, renderer: Renderer, controller: Controller, screenRect: CGRect, scale: CGFloat) {
        self.renderer = renderer
        self.controller = controller
        self.screenRect = screenRect
        self.arenas = (0..<3).map { _ in FrameArena(device: renderer.device) }
        super.init(frame: frame, device: renderer.device)
        delegate = self
        colorPixelFormat = .bgra8Unorm
        clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        layer?.isOpaque = false
        (layer as? CAMetalLayer)?.isOpaque = false
        (layer as? CAMetalLayer)?.maximumDrawableCount = 3
        (layer as? CAMetalLayer)?.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        preferredFramesPerSecond = 60
        autoResizeDrawable = true
        layer?.contentsScale = scale
    }

    required init(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var acceptsFirstResponder: Bool { false }

    override func mouseDown(with event: NSEvent) { controller.mouseDown() }
    override func mouseDragged(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) { controller.mouseUp() }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        controller.tick()
        let world = controller.world
        guard inflight.wait(timeout: .now() + .milliseconds(30)) == .success else { return }
        guard let rpd = currentRenderPassDescriptor, let drawable = currentDrawable,
              let cb = renderer.queue.makeCommandBuffer() else { inflight.signal(); return }
        frameIndex = (frameIndex + 1) % 3
        let arena = arenas[frameIndex]
        rpd.colorAttachments[0].loadAction = .clear
        rpd.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let enc = cb.makeRenderCommandEncoder(descriptor: rpd) else { inflight.signal(); return }

        renderer.encode(world, into: enc, arena: arena, rect: screenRect, scale: Float(window?.backingScaleFactor ?? 2))

        enc.endEncoding()
        let sem = inflight
        cb.addCompletedHandler { _ in sem.signal() }
        cb.present(drawable)
        cb.commit()
    }
}

final class OverlayPanel: NSPanel {
    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isMovable = false
        animationBehavior = .none
        setFrame(screen.frame, display: false)
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
