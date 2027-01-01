#if ALBUMIST_OWNER
import CoreGraphics
import Metal

/// What the start page's pictures are drawn with (A299): the graphics chip's programs for the photos in the dark, for the dark under the words and
/// for the silk (`SilkShader`, `VoyageLightShader`), and the one yarn all threads are made of. Made off the main thread, once; Metal's things may be
/// used from any thread when they are made.
struct SilkMachine: @unchecked Sendable {
    let device: any MTLDevice
    let queue: any MTLCommandQueue
    private let fibres, shades, photos, darks: any MTLRenderPipelineState
    private let sampler: any MTLSamplerState
    /// Stands in where nothing covers the thread.
    private let nothing: any MTLTexture
    private let table, kinds: any MTLBuffer
    /// For each bundle which fibre lies in front of which (`SilkYarn.Bundle`).
    private let orders: [any MTLBuffer]

    /// nil: this iPhone has no Metal, or a program did not compile. The page then shows its photos without the thread.
    static let shared = Task { await made() }

    @concurrent
    private static func made() async -> SilkMachine? {
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        return try? SilkMachine(device: device)
    }

    struct Missing: Error {}

    init(device: any MTLDevice) throws {
        guard let queue = device.makeCommandQueue() else { throw Missing() }
        let library = try device.makeLibrary(source: SilkShader.common + SilkShader.metal + VoyageLightShader.metal, options: nil)
        func program(_ vertex: String, _ fragment: String) throws -> any MTLRenderPipelineState {
            let asked = MTLRenderPipelineDescriptor()
            asked.label = vertex
            (asked.vertexFunction, asked.fragmentFunction) = (library.makeFunction(name: vertex), library.makeFunction(name: fragment))
            guard let colour = asked.colorAttachments[0] else { throw Missing() }
            colour.pixelFormat = Self.format
            // The colour comes ready with its share, as Core Animation wants it.
            colour.isBlendingEnabled = true
            (colour.sourceRGBBlendFactor, colour.destinationRGBBlendFactor) = (.one, .oneMinusSourceAlpha)
            (colour.sourceAlphaBlendFactor, colour.destinationAlphaBlendFactor) = (.one, .oneMinusSourceAlpha)
            return try device.makeRenderPipelineState(descriptor: asked)
        }
        let soft = MTLSamplerDescriptor()
        (soft.minFilter, soft.magFilter, soft.mipFilter) = (.linear, .linear, .linear)
        (soft.sAddressMode, soft.tAddressMode) = (.clampToEdge, .clampToEdge)
        let small = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: 1, height: 1, mipmapped: false), yarn = SilkYarn()
        let orders = yarn.orders.compactMap { device.silkBuffer($0) }
        guard let sampler = device.makeSamplerState(descriptor: soft), let nothing = device.makeTexture(descriptor: small),
              let table = device.silkBuffer(yarn.table), let kinds = device.silkBuffer(yarn.kinds), orders.count == yarn.orders.count else { throw Missing() }
        nothing.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: [UInt8(0)], bytesPerRow: 1)
        (self.device, self.queue, self.sampler, self.nothing, self.table, self.kinds, self.orders) = (device, queue, sampler, nothing, table, kinds, orders)
        (fibres, shades) = (try program("silkFibre", "silkFibrePoint"), try program("silkShade", "silkShadePoint"))
        (photos, darks) = (try program("lightSpot", "lightPoint"), try program("darkSpot", "darkPoint"))
    }

    /// The colours as the eye wants them already (`onScreen` in the programs): the chip adds nothing to them.
    static let format = MTLPixelFormat.bgra8Unorm

    // MARK: A whole picture

    /// On a sheet of its own, which is clear (or black, `isSolid`) before.
    func pass(on target: any MTLTexture, isSolid: Bool = false, with buffer: any MTLCommandBuffer, _ draws: (any MTLRenderCommandEncoder) -> Void) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        (pass.colorAttachments[0].loadAction, pass.colorAttachments[0].storeAction) = (.clear, .store)
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: isSolid ? 1 : 0)
        guard let pen = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        draws(pen)
        pen.endEncoding()
    }

    /// The photos, the older ones first, and over them the page's own dark. `prints`: what is known by name is drawn.
    func draw(_ shots: [VoyagePicture.Shot], _ shade: VoyageShade?, _ prints: [String: SilkPrint], _ screen: SilkScreen,
              with pen: any MTLRenderCommandEncoder) {
        pen.setFragmentSamplerState(sampler, index: 0)
        pen.setRenderPipelineState(photos)
        for shot in shots where shot.solid > 0.001 && shot.light > 0.001 {
            guard let print = prints[shot.photo] else { continue }
            pen.setSilkValues(VoyageLightValues(shot, on: screen, wide: Double(print.picture.width)))
            pen.setFragmentTexture(print.picture, index: 0)
            pen.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
        guard let shade, shade.much > 0.001 else { return }
        pen.setRenderPipelineState(darks)
        pen.setSilkValues(VoyageShadeValues(shade, on: screen))
        pen.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
    }

    /// The silk, the first thread lowest. Around it the sheet stays as it was.
    func draw(_ threads: [VoyagePicture.Thread], _ prints: [String: SilkPrint], _ screen: SilkScreen, with pen: any MTLRenderCommandEncoder) {
        pen.setFragmentSamplerState(sampler, index: 0)
        for thread in threads { draw(thread, prints, screen, with: pen) }
    }

    private func draw(_ thread: VoyagePicture.Thread, _ prints: [String: SilkPrint], _ screen: SilkScreen, with pen: any MTLRenderCommandEncoder) {
        let last = thread.way.points.count - 1, from = max(thread.part?.lowerBound ?? 0, 0), until = min(thread.part?.upperBound ?? last, last)
        guard from < until, thread.solid > 0.001 else { return }
        let part = from...until, pieces = thread.way.pieces(of: part, on: screen)
        guard !pieces.isEmpty, let way = device.silkBuffer(thread.way.forTheChip) else { return }
        let front = thread.cover.flatMap { prints[$0.photo]?.front }, other = thread.cover?.other.flatMap { prints[$0]?.front }
        let values = SilkValues(thread.light, on: screen, points: last + 1, solid: thread.solid, cover: front == nil && other == nil ? nil : thread.cover)
        pen.setVertexBuffer(way, offset: 0, index: 1)
        pen.setFragmentTexture(front ?? nothing, index: 0)
        pen.setFragmentTexture(other ?? nothing, index: 1)
        if let shadow = thread.shadow, shadow.dark > 0.002 {
            let cast = values.casting(shadow, of: part, solid: thread.solid), first = Int(cast.shadowPart.x), end = Int(cast.shadowPart.y)
            if end > first {
                pen.setRenderPipelineState(shades)
                pen.setSilkValues(cast)
                pen.drawPrimitives(type: .triangleStrip, vertexStart: first * 2, vertexCount: (end - first + 1) * 2)
            }
        }
        pen.setRenderPipelineState(fibres)
        pen.setSilkValues(values)
        pen.setVertexBuffer(table, offset: 0, index: 2)
        pen.setVertexBuffer(kinds, offset: 0, index: 3)
        var bundle: Int?
        for piece in pieces {
            if bundle != piece.bundle { pen.setVertexBuffer(orders[piece.bundle], offset: 0, index: 4) }
            bundle = piece.bundle
            pen.drawPrimitives(type: .triangle, vertexStart: piece.from * 6, vertexCount: (piece.until - piece.from) * 6,
                               instanceCount: SilkYarn.Bundle.all[piece.bundle])
        }
    }
}

/// A photo in the graphics chip's memory, and what stands in front in it.
final class SilkPrint: @unchecked Sendable {
    let picture: any MTLTexture
    let front: (any MTLTexture)?

    /// `picture`: as `TravelBookCut` makes it, in the wide colours. `front`: over the same part of the photo. Not for the main thread: it copies all of it.
    init?(_ picture: CGImage, front: VoyageFront.Full? = nil, on machine: SilkMachine) {
        let width = picture.width, height = picture.height
        // The chip reads the colours as they are on the screen and reckons with their light; smaller and smaller copies are for what is out of focus.
        let asked = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: width, height: height, mipmapped: true)
        (asked.storageMode, asked.usage) = (.shared, .shaderRead)
        guard picture.bitsPerPixel == 32, width > 1, height > 1, let bytes = picture.dataProvider?.data, let start = CFDataGetBytePtr(bytes),
              CFDataGetLength(bytes) >= picture.bytesPerRow * (height - 1) + width * 4, let made = machine.device.makeTexture(descriptor: asked),
              let buffer = machine.queue.makeCommandBuffer(), let pen = buffer.makeBlitCommandEncoder() else { return nil }
        made.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: start, bytesPerRow: picture.bytesPerRow)
        pen.generateMipmaps(for: made)
        pen.endEncoding()
        buffer.commit()
        (self.picture, self.front) = (made, front.flatMap { Self.mask($0, on: machine.device) })
    }

    private static func mask(_ front: VoyageFront.Full, on device: any MTLDevice) -> (any MTLTexture)? {
        guard front.isSound else { return nil }
        let asked = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: front.columns, height: front.rows, mipmapped: false)
        asked.storageMode = .shared
        guard let made = device.makeTexture(descriptor: asked) else { return nil }
        front.part.withUnsafeBytes { bytes in
            guard let start = bytes.baseAddress else { return }
            made.replace(region: MTLRegionMake2D(0, 0, front.columns, front.rows), mipmapLevel: 0, withBytes: start, bytesPerRow: front.columns)
        }
        return made
    }
}

private extension MTLDevice {
    func silkBuffer<Value>(_ values: [Value]) -> (any MTLBuffer)? {
        values.withUnsafeBytes { bytes in bytes.baseAddress.flatMap { makeBuffer(bytes: $0, length: bytes.count, options: .storageModeShared) } }
    }
}

private extension MTLRenderCommandEncoder {
    func setSilkValues<Values>(_ values: Values) {
        withUnsafeBytes(of: values) { bytes in
            guard let start = bytes.baseAddress else { return }
            setVertexBytes(start, length: MemoryLayout<Values>.stride, index: 0)
            setFragmentBytes(start, length: MemoryLayout<Values>.stride, index: 0)
        }
    }
}
#endif
