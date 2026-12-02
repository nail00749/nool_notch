import AppKit
import MetalKit
import OSLog
import QuartzCore

/// A procedural reactor. The GPU owns animation; the CPU submits bounded instanced geometry and one uniform block.
@MainActor
final class LiveWallpaperReactorView: MTKView, MTKViewDelegate {
    var screenFrame = CGRect.zero
    var energy: Double = 0.25
    var settings = LiveWallpaperSceneSettings() {
        didSet { if settings != oldValue, isPaused { draw() } }
    }
    var onFailure: (() -> Void)?
    var presentedFrameCount: Int { presentation.count }

    private struct Uniforms {
        var resolution: SIMD2<Float>
        var cursor: SIMD2<Float>
        var time: Float
        var energy: Float
        var parallax: Float
        var cursorStrength: Float
    }

    private final class Presentation: @unchecked Sendable {
        let lock = NSLock()
        private var value = 0
        var count: Int {
            lock.lock()
            defer { lock.unlock() }
            return value
        }
        func record() {
            lock.lock()
            value += 1
            lock.unlock()
        }
    }

    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let flarePipeline: MTLRenderPipelineState
    private let orbitalPipeline: MTLRenderPipelineState
    private let particlePipeline: MTLRenderPipelineState
    private let radarPipeline: MTLRenderPipelineState
    private let inFlight = DispatchSemaphore(value: 3)
    private let presentation = Presentation()
    private var requestedPlaying = false
    private var clockStart: TimeInterval?
    private var elapsed: TimeInterval = 0
    private var hasFailed = false
    private var reducedMotion = false

    static func make(frame: CGRect) -> LiveWallpaperReactorView? {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        let library: MTLLibrary
        do { library = try device.makeLibrary(source: LiveWallpaperReactorShader.source, options: nil) }
        catch {
            Logger(subsystem: "com.nool.NotchApp", category: "ReactorWallpaper")
                .error("Unable to compile reactor shader: \(error.localizedDescription, privacy: .public)")
            return nil
        }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "reactorVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "reactorFragment")
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        let pipeline: MTLRenderPipelineState
        do { pipeline = try device.makeRenderPipelineState(descriptor: descriptor) }
        catch {
            Logger(subsystem: "com.nool.NotchApp", category: "ReactorWallpaper")
                .error("Unable to create reactor pipeline: \(error.localizedDescription, privacy: .public)")
            return nil
        }
        descriptor.vertexFunction = library.makeFunction(name: "prominenceVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "prominenceFragment")
        let attachment = descriptor.colorAttachments[0]!
        attachment.isBlendingEnabled = true
        attachment.sourceRGBBlendFactor = .one
        attachment.destinationRGBBlendFactor = .one
        attachment.sourceAlphaBlendFactor = .zero
        attachment.destinationAlphaBlendFactor = .one
        guard let flarePipeline = try? device.makeRenderPipelineState(descriptor: descriptor) else { return nil }
        func additive(vertex: String, fragment: String) -> MTLRenderPipelineState? {
            descriptor.vertexFunction = library.makeFunction(name: vertex)
            descriptor.fragmentFunction = library.makeFunction(name: fragment)
            do { return try device.makeRenderPipelineState(descriptor: descriptor) }
            catch {
                Logger(subsystem: "com.nool.NotchApp", category: "ReactorWallpaper")
                    .error("Unable to create \(vertex, privacy: .public) pipeline: \(error.localizedDescription, privacy: .public)")
                return nil
            }
        }
        guard let orbitalPipeline = additive(vertex: "orbitalVertex", fragment: "orbitalFragment"),
              let particlePipeline = additive(vertex: "particleVertex", fragment: "particleFragment"),
              let radarPipeline = additive(vertex: "radarVertex", fragment: "radarFragment") else { return nil }
        return LiveWallpaperReactorView(frame: frame, device: device, queue: queue,
                                       pipeline: pipeline, flarePipeline: flarePipeline,
                                       orbitalPipeline: orbitalPipeline, particlePipeline: particlePipeline,
                                       radarPipeline: radarPipeline)
    }

    private init(frame: CGRect, device: MTLDevice, queue: MTLCommandQueue,
                 pipeline: MTLRenderPipelineState, flarePipeline: MTLRenderPipelineState,
                 orbitalPipeline: MTLRenderPipelineState, particlePipeline: MTLRenderPipelineState,
                 radarPipeline: MTLRenderPipelineState) {
        self.queue = queue
        self.pipeline = pipeline
        self.flarePipeline = flarePipeline
        self.orbitalPipeline = orbitalPipeline
        self.particlePipeline = particlePipeline
        self.radarPipeline = radarPipeline
        super.init(frame: frame, device: device)
        colorPixelFormat = .bgra8Unorm
        clearColor = MTLClearColorMake(0.002, 0.008, 0.018, 1)
        framebufferOnly = true
        autoResizeDrawable = true
        enableSetNeedsDisplay = false
        preferredFramesPerSecond = 60
        isPaused = true
        layer?.isOpaque = true
        delegate = self
        reducedMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(accessibilityChanged),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    override var isOpaque: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        reducedMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        updateDrawableScale()
        synchronizeClock()
        if window != nil, isPaused { draw() }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateDrawableScale()
        if isPaused, window != nil { draw() }
    }

    private func updateDrawableScale() {
        guard window != nil else { return }
        let size = convertToBacking(bounds).size
        if size.width > 0, size.height > 0, drawableSize != size { drawableSize = size }
    }

    @objc private func accessibilityChanged() {
        reducedMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        synchronizeClock()
        if isPaused, window != nil { draw() }
    }

    func setPlaying(_ playing: Bool) {
        requestedPlaying = playing
        synchronizeClock()
    }

    private func synchronizeClock() {
        let shouldRun = requestedPlaying && window != nil && !hasFailed && !reducedMotion
        if shouldRun, clockStart == nil {
            clockStart = CACurrentMediaTime()
        } else if !shouldRun, let start = clockStart {
            elapsed += max(0, CACurrentMediaTime() - start)
            clockStart = nil
        }
        isPaused = !shouldRun
    }

    private func uniforms(size: CGSize, time: TimeInterval? = nil) -> Uniforms {
        let configuration = settings.sanitized
        let now = elapsed + (clockStart.map { max(0, CACurrentMediaTime() - $0) } ?? 0)
        var cursor = SIMD2<Float>(repeating: 0)
        if configuration.cursorMode != .off, screenFrame.width > 0, screenFrame.height > 0 {
            let point = NSEvent.mouseLocation
            if screenFrame.contains(point) {
                cursor = SIMD2(Float((point.x - screenFrame.midX) / screenFrame.width),
                               Float((point.y - screenFrame.midY) / screenFrame.height))
            }
        }
        let cursorSign: Float = configuration.cursorMode == .repel ? -1 : 1
        // Angular rates are integer multiples of .001, including the environment.
        // A common period keeps Float precision without a visible phase discontinuity.
        let animationTime = (time ?? (reducedMotion ? 0 : now)).truncatingRemainder(dividingBy: 2 * .pi * 1_000)
        return Uniforms(resolution: SIMD2(Float(size.width), Float(size.height)), cursor: cursor,
                        time: Float(animationTime),
                        energy: Float(energy.isFinite ? min(1, max(0, energy)) : 0.25),
                        parallax: reducedMotion ? 0 : Float(configuration.parallax),
                        cursorStrength: reducedMotion ? 0 : Float(configuration.cursorStrength) * cursorSign)
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard !hasFailed, drawableSize.width > 0, drawableSize.height > 0,
              inFlight.wait(timeout: .now()) == .success else { return }
        guard let pass = currentRenderPassDescriptor, let drawable = currentDrawable,
              let command = queue.makeCommandBuffer() else { inFlight.signal(); return }
        guard encode(pass: pass, command: command, size: drawableSize) else {
            inFlight.signal()
            fail()
            return
        }
        let inFlight = inFlight
        command.addCompletedHandler { [weak self] command in
            inFlight.signal()
            if command.status == .error { Task { @MainActor [weak self] in self?.fail() } }
        }
        let presentation = presentation
        drawable.addPresentedHandler { _ in presentation.record() }
        command.present(drawable)
        command.commit()
    }

    private func encode(pass: MTLRenderPassDescriptor, command: MTLCommandBuffer, size: CGSize,
                        time: TimeInterval? = nil) -> Bool {
        guard let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { return false }
        var uniforms = uniforms(size: size, time: time)
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.setRenderPipelineState(orbitalPipeline)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 96 * 6, instanceCount: 5)
        encoder.setRenderPipelineState(particlePipeline)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: 96)
        encoder.setRenderPipelineState(flarePipeline)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 32 * 6, instanceCount: 2)
        encoder.setRenderPipelineState(radarPipeline)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: 2)
        encoder.endEncoding()
        return true
    }

    private func fail() {
        guard !hasFailed else { return }
        hasFailed = true
        synchronizeClock()
        onFailure?()
    }

    /// Explicit export uses an independent render target and preserves the paused animation time.
    func snapshot() -> CGImage? { capture(at: nil) }

    /// Deterministic visual verification/export; never alters the live or paused animation clock.
    func snapshot(at time: TimeInterval) -> CGImage? {
        guard time.isFinite, time >= 0 else { return nil }
        return capture(at: time)
    }

    private func capture(at time: TimeInterval?) -> CGImage? {
        let size = drawableSize.width > 0 && drawableSize.height > 0 ? drawableSize : bounds.size
        guard size.width.isFinite, size.height.isFinite, size.width >= 1, size.height >= 1,
              size.width <= 16_384, size.height <= 16_384,
              size.width * size.height <= 33_554_432, let device, !hasFailed else { return nil }
        let width = Int(size.width), height = Int(size.height)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: colorPixelFormat,
                                                                 width: width, height: height, mipmapped: false)
        descriptor.storageMode = .shared
        descriptor.usage = .renderTarget
        guard let texture = device.makeTexture(descriptor: descriptor),
              let command = queue.makeCommandBuffer() else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        guard encode(pass: pass, command: command, size: size, time: time) else { return nil }
        command.commit()
        command.waitUntilCompleted()
        guard command.status == .completed else { return nil }
        let rowBytes = width * 4
        var bytes = [UInt8](repeating: 0, count: rowBytes * height)
        bytes.withUnsafeMutableBytes {
            texture.getBytes($0.baseAddress!, bytesPerRow: rowBytes,
                             from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                       bytesPerRow: rowBytes, space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue)
                        .union(.byteOrder32Little), provider: provider, decode: nil,
                       shouldInterpolate: true, intent: .defaultIntent)
    }
}
