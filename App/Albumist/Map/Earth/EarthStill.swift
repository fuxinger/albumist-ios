import CoreGraphics
import Foundation
import Metal
import AlbumistCore
import AlbumistMap

/// One small picture of the earth for the start page's tile "Weltkugel" (A197, E30-145), drawn once by the globe's own shader in the
/// tile's colours (`EarthShader`, `small`): on smaller pictures of the earth, which are let go of with everything else once it is done.
/// The globe itself keeps about 170 MB while it is open (`EarthRenderer`), far too much for a tile.
enum EarthStill {
    /// Everything the picture depends on; another one is another picture.
    struct Order: Hashable, Sendable, Codable {
        /// Goes up when the shader or its pictures change: a kept picture of before is drawn anew.
        static let look = 1

        var middle: GeoCoordinate
        /// The countries in colour, sorted.
        var countries: [String]
        var isDark: Bool
        var highContrast: Bool
        /// In points, and the pixels of one.
        var radius: Double
        var scale: Double
        var look = Self.look
    }

    /// A finished picture: nobody writes into it any more.
    struct Drawn: @unchecked Sendable {
        var image: CGImage
        var milliseconds: Int
        /// What the pictures of the earth took while it was drawn.
        var megabytes: Int
    }

    /// So much stands free around the earth, in points.
    static let margin = 1.0
    /// The width of the earth's pictures: at three pixels a point a tile shows about 1,200 pixels around the earth.
    static let width = 2_048

    /// Off the main thread; ends early when the task that asks is cancelled.
    @concurrent
    static func drawn(_ order: Order) async -> Result<Drawn, EarthLoadError> {
        let clock = ContinuousClock(), began = clock.now
        switch EarthBrush.make() {
        case .failure(let error): return .failure(error)
        case .success(let brush):
            guard !Task.isCancelled else { return .failure(EarthLoadError(message: "closed")) }
            guard let image = brush.picture(order) else { return .failure(EarthLoadError(message: "Metal picture")) }
            return .success(Drawn(image: image, milliseconds: Int((clock.now - began) / .milliseconds(1)), megabytes: brush.textures.megabytes))
        }
    }

    /// What `encode` draws, in memory instead of on the screen, and read back. `encode` ends its encoding itself.
    static func picture(width: Int, height: Int, queue: any MTLCommandQueue, encode: (any MTLRenderCommandEncoder) -> Void) -> CGImage? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = .shared
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = queue.device.makeTexture(descriptor: descriptor)
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        guard let target = pass.colorAttachments[0].texture, let commands = queue.makeCommandBuffer(),
              let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        encode(encoder)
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
}

/// What the small earth is drawn with: the shader and the smaller pictures of the earth, let go of together with this. One task after the
/// other has it, never two at once.
struct EarthBrush: @unchecked Sendable {
    let textures: EarthTextures
    let pipeline: any MTLRenderPipelineState
    private let queue: any MTLCommandQueue
    private let inks: any MTLBuffer

    static func make() -> Result<EarthBrush, EarthLoadError> {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let inks = device.makeBuffer(length: MemoryLayout<EarthRenderer.Ink>.stride * EarthRenderer.countries, options: .storageModeShared) else {
            return .failure(EarthLoadError(message: "Metal"))
        }
        let box = EarthDevice(device: device)
        switch (EarthImages.load(box, width: EarthStill.width), EarthRenderer.pipeline(box)) {
        case (.success(let textures), .success(let built)):
            return .success(EarthBrush(textures: textures, pipeline: built.state, queue: queue, inks: inks))
        case (.failure(let error), _), (_, .failure(let error)): return .failure(error)
        }
    }

    /// `fresh`: the countries whose colour only comes, `strength` 0…1 of it.
    func picture(_ order: EarthStill.Order, fresh: Set<String> = [], strength: Double = 1) -> CGImage? {
        let table = inks.contents().bindMemory(to: EarthRenderer.Ink.self, capacity: EarthRenderer.countries)
        for number in 0..<EarthRenderer.countries { table[number] = EarthRenderer.Ink() }
        for code in order.countries {
            if let number = EarthCountries.numbers[code] { table[number].level.x = fresh.contains(code) ? Float(strength) : 1 }
        }
        let side = 2 * (order.radius + EarthStill.margin), pixels = Int((side * order.scale).rounded(.up))
        let camera = EarthView(middle: order.middle, radius: order.radius, centre: EarthView.Point(x: side / 2, y: side / 2))
        var uniforms = EarthRenderer.Uniforms(camera, size: CGSize(width: side, height: side), scale: order.scale, isDark: order.isDark,
                                              highContrast: order.highContrast, small: 1)
        return EarthStill.picture(width: pixels, height: pixels, queue: queue) { encoder in
            encoder.setRenderPipelineState(pipeline)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<EarthRenderer.Uniforms>.stride, index: 0)
            encoder.setFragmentBuffer(inks, offset: 0, index: 1)
            encoder.setFragmentTextures(textures.all, range: 0..<textures.all.count)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            encoder.endEncoding()
        }
    }
}
