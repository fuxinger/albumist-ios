import MetalKit
import QuartzCore
import UIKit
import AlbumistCore
import AlbumistMap

/// Draws the earth of „Deine Welt“ (E30-111) with Metal: one triangle over the whole view, the earth worked out for each pixel
/// (`EarthShader`). It draws only while something moves; still, the iPhone does nothing. Each picture first moves the model on
/// (`EarthModel.advance`), so the photos over the earth and the earth under them always show the same moment.
@MainActor
final class EarthRenderer: NSObject {
    /// `EarthUniforms` in the shader, field by field.
    struct Uniforms {
        var right, up, back: SIMD4<Float>
        var size, middle: SIMD2<Float>
        var radius, scale, dark, contrast, appear, rolled, longitude: Float
        /// To the end of a row of four.
        var unused0: Float = 0
        var sheet: SIMD4<Float>
    }

    /// `EarthInk` in the shader.
    struct Ink {
        var start = SIMD4<Float>(0, 0, 1, 9)
        var level = SIMD4<Float>.zero
    }

    /// The numbers of the mask: one for each value of a byte.
    static let countries = 256
    static let picturesInFlight = 3
    static let appearSeconds = 0.35

    let model: EarthModel
    private let device: (any MTLDevice)?
    private let queue: (any MTLCommandQueue)?
    private weak var view: MTKView?
    private var isStopped = false
    private var pipeline: (any MTLRenderPipelineState)?
    private var textures: EarthTextures?
    /// Reading the pictures and building the shader; ended when the page closes meanwhile.
    private var loading: Task<Void, Never>?
    private var warning: (any NSObjectProtocol)?
    private var inks: [any MTLBuffer] = []
    private var slot = 0
    private let gate = DispatchSemaphore(value: picturesInFlight)
    private var last: Double?
    private var appear = 0.0
    /// Pictures in a row that found nothing to be drawn into.
    private var misses = 0

    /// From the traits of the view.
    var isDark = false { didSet { if isDark != oldValue { needsPicture() } } }
    var highContrast = false { didSet { if highContrast != oldValue { needsPicture() } } }

    init(model: EarthModel) {
        self.model = model
        device = MTLCreateSystemDefaultDevice()
        queue = device?.makeCommandQueue()
        super.init()
        model.needsPicture = { [weak self] in self?.needsPicture() }
        model.isDrawn = { [weak self] in self.map { $0.textures != nil && $0.appear == 1 } ?? true }
    }

    func attach(to view: MTKView) {
        view.device = device
        view.delegate = self
        view.colorPixelFormat = .bgra8Unorm
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.framebufferOnly = true
        view.isOpaque = false
        view.backgroundColor = .clear
        // The photos over the earth move in the same step of Core Animation as the earth.
        view.presentsWithTransaction = true
        view.isPaused = true
        view.enableSetNeedsDisplay = true
        (view.layer as? CAMetalLayer)?.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        self.view = view
        warning = NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil,
                                                         queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.memoryIsShort() }
        }
        load()
    }

    func stop() {
        isStopped = true
        loading?.cancel()
        if let warning { NotificationCenter.default.removeObserver(warning) }
        warning = nil
        view?.isPaused = true
        view?.delegate = nil
        view = nil
    }

    // MARK: Loading

    /// Reads the pictures and builds the shader, off the main thread; `EarthModel.ready` or `.failed` says how it went.
    func load() {
        guard let device, queue != nil else { return model.failed("Metal") }
        inks = (0..<Self.picturesInFlight).compactMap { _ in
            device.makeBuffer(length: MemoryLayout<Ink>.stride * Self.countries, options: .storageModeShared)
        }
        guard inks.count == Self.picturesInFlight else { return model.failed("Metal buffer") }
        isStopped = false
        let box = EarthDevice(device: device), began = CACurrentMediaTime()
        loading?.cancel()
        loading = Task { [weak self] in
            // Off the main thread as parts of this task, so they end with it.
            async let drawn = EarthImages.loaded(box)
            async let built = Self.built(box)
            let (textures, pipeline) = await (drawn, built)
            guard let self, !isStopped, !Task.isCancelled else { return }
            loading = nil
            switch (textures, pipeline) {
            case (.success(let textures), .success(let pipeline)):
                (self.textures, self.pipeline) = (textures, pipeline.state)
                model.ready(milliseconds: Int((CACurrentMediaTime() - began) * 1_000), megabytes: textures.megabytes)
                needsPicture()
            case (.failure(let error), _), (_, .failure(let error)):
                model.failed(error.message)
            }
        }
    }

    /// About 170 MB lie under the film, Apple's map or another page: they come again when the earth is in sight, or near it on the way
    /// up from the ground (`needsPicture`).
    private func memoryIsShort() {
        guard model.isCovered || model.isOnGround || view?.window == nil, textures != nil else { return }
        (textures, appear) = (nil, 0)
    }

    struct Pipeline: @unchecked Sendable {
        let state: any MTLRenderPipelineState
    }

    @concurrent
    nonisolated static func built(_ box: EarthDevice) async -> Result<Pipeline, EarthLoadError> { pipeline(box) }

    nonisolated static func pipeline(_ box: EarthDevice) -> Result<Pipeline, EarthLoadError> {
        do {
            let library = try box.device.makeLibrary(source: EarthShader.source, options: nil)
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "earthVertex")
            descriptor.fragmentFunction = library.makeFunction(name: "earthFragment")
            descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
            return .success(Pipeline(state: try box.device.makeRenderPipelineState(descriptor: descriptor)))
        } catch {
            return .failure(EarthLoadError(message: error.localizedDescription))
        }
    }

    // MARK: Drawing on demand

    func needsPicture() {
        guard let view else { return }
        loadAgain()
        view.preferredFramesPerSecond = ProcessInfo.processInfo.isLowPowerModeEnabled ? 60 : view.window?.windowScene?.screen.maximumFramesPerSecond ?? 60
        guard view.isPaused else { return }
        last = nil
        view.enableSetNeedsDisplay = false
        view.isPaused = false
    }

    /// The pictures went while nobody saw the earth (`memoryIsShort`).
    private func loadAgain() {
        if textures == nil, pipeline != nil, loading == nil, !model.isCovered, !model.isOnGround, model.problem == nil { load() }
    }

    private func rest() {
        last = nil
        view?.isPaused = true
        view?.enableSetNeedsDisplay = true
    }

    private func draw(_ view: MTKView) {
        let now = CACurrentMediaTime(), before = last, step = before.map { min(0.1, max(0, now - $0)) } ?? 0
        last = now
        loadAgain()
        let isReady = pipeline != nil && textures != nil
        var moves = model.advance(by: step)
        if let before { model.drew(after: now - before) }
        if isReady, appear < 1 {
            appear = min(1, appear + step / Self.appearSeconds)
            moves = true
        }
        // Under the map alone nothing of the earth is seen.
        let isShown = !isReady || model.landing == 1 || encode(in: view)
        misses = isShown ? 0 : misses + 1
        // Never rest on a picture that did not reach the screen (no drawable free), and never try for ever.
        if !moves, isShown || misses > 5 { rest() }
    }

    /// False when Metal had nothing to draw into. A view without a size is fine: it asks again once it has one.
    private func encode(in view: MTKView) -> Bool {
        guard let pipeline, let textures, let queue, view.drawableSize.width > 0, view.bounds.width > 0 else { return true }
        gate.wait()
        guard let commands = queue.makeCommandBuffer(), let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else {
            gate.signal()
            return false
        }
        slot = (slot + 1) % Self.picturesInFlight
        encode(uniforms(size: view.bounds.size, scale: view.drawableSize.width / view.bounds.width, appear: appear), pipeline, textures, with: encoder)
        let gate = gate
        commands.addCompletedHandler { @Sendable _ in gate.signal() }
        commands.commit()
        commands.waitUntilScheduled()
        drawable.present()
        return true
    }

    private func encode(_ given: Uniforms, _ pipeline: any MTLRenderPipelineState, _ textures: EarthTextures, with encoder: any MTLRenderCommandEncoder) {
        fill(inks[slot])
        encoder.setRenderPipelineState(pipeline)
        var uniforms = given
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setFragmentBuffer(inks[slot], offset: 0, index: 1)
        encoder.setFragmentTextures(textures.all, range: 0..<textures.all.count)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    #if DEBUG
    /// AlbumistTests only: the earth as it stands now, drawn into memory. What Metal puts on the screen cannot be read back there.
    func pictureForTesting(size: CGSize, scale: Double) -> CGImage? {
        guard let device, let queue, let pipeline, let textures, !inks.isEmpty else { return nil }
        let width = Int(size.width * scale), height = Int(size.height * scale)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = .shared
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = device.makeTexture(descriptor: descriptor)
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        guard let target = pass.colorAttachments[0].texture, let commands = queue.makeCommandBuffer(),
              let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        encode(uniforms(size: size, scale: scale, appear: 1), pipeline, textures, with: encoder)
        commands.commit()
        commands.waitUntilCompleted()
        let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard commands.status == .completed,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(), bitmapInfo: info),
              let bytes = context.data else { return nil }
        target.getBytes(bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        return context.makeImage()
    }
    #endif

    private func uniforms(size: CGSize, scale: Double, appear: Double) -> Uniforms {
        let camera = model.view, axes = camera.axes, sheet = camera.sheet, turn = camera.heading * .pi / 180
        func four(_ v: GlobeVector) -> SIMD4<Float> { SIMD4(Float(v.x), Float(v.y), Float(v.z), 0) }
        return Uniforms(right: four(axes.right), up: four(axes.up), back: four(axes.back), size: SIMD2(Float(size.width), Float(size.height)),
                        middle: SIMD2(Float(camera.centre.x), Float(camera.centre.y)), radius: Float(camera.radius), scale: Float(scale),
                        dark: isDark ? 1 : 0, contrast: highContrast ? 1 : 0, appear: Float(appear), rolled: Float(camera.flat),
                        longitude: Float(camera.middle.longitude * .pi / 180),
                        sheet: SIMD4(Float(sheet.wide), Float(sheet.north), Float(cos(turn)), Float(sin(turn))))
    }

    private func fill(_ buffer: any MTLBuffer) {
        let table = buffer.contents().bindMemory(to: Ink.self, capacity: Self.countries)
        for number in 0..<Self.countries { table[number] = Ink() }
        for code in model.colours.codes {
            guard let number = EarthCountries.numbers[code], let ink = model.colours.ink(code) else { continue }
            table[number].level.x = 1
            if let start = ink.start, let reach = ink.reach {
                let from = GlobeVector(start)
                table[number].start = SIMD4(Float(from.x), Float(from.y), Float(from.z), Float(reach))
            }
        }
        if let front = model.front, let number = EarthCountries.numbers[front] { table[number].level.y = 1 }
        if let tapped = model.tappedCode, let number = EarthCountries.numbers[tapped] { table[number].level.y = 2 }
    }
}

extension EarthRenderer: @preconcurrency MTKViewDelegate {
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { needsPicture() }
    func draw(in view: MTKView) { draw(view) }
}
