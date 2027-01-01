#if ALBUMIST_OWNER
import Metal

/// What the silk thread is drawn with, the same for every thread: the graphics chip's programs (`SilkShader`). Made off the main thread, once;
/// Metal's things may be used from any thread when they are made.
struct SilkMachine: @unchecked Sendable {
    let device: any MTLDevice
    let queue: any MTLCommandQueue
    let fibres, shades: any MTLRenderPipelineState
    let sampler: any MTLSamplerState
    /// Stands in where nothing covers the thread.
    let nothing: any MTLTexture

    /// nil: this iPhone has no Metal, or the program did not compile. The page then goes without the thread.
    static let shared = Task { await made() }

    @concurrent
    private static func made() async -> SilkMachine? {
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        return try? SilkMachine(device: device)
    }

    struct Missing: Error {}

    init(device: any MTLDevice) throws {
        guard let queue = device.makeCommandQueue() else { throw Missing() }
        let library = try device.makeLibrary(source: SilkShader.metal, options: nil)
        func program(_ vertex: String, _ fragment: String) throws -> any MTLRenderPipelineState {
            let asked = MTLRenderPipelineDescriptor()
            asked.label = vertex
            asked.vertexFunction = library.makeFunction(name: vertex)
            asked.fragmentFunction = library.makeFunction(name: fragment)
            guard let colour = asked.colorAttachments[0] else { throw Missing() }
            colour.pixelFormat = Self.format
            // The colour comes ready with its share, as Core Animation wants it.
            colour.isBlendingEnabled = true
            (colour.sourceRGBBlendFactor, colour.destinationRGBBlendFactor) = (.one, .oneMinusSourceAlpha)
            (colour.sourceAlphaBlendFactor, colour.destinationAlphaBlendFactor) = (.one, .oneMinusSourceAlpha)
            return try device.makeRenderPipelineState(descriptor: asked)
        }
        let soft = MTLSamplerDescriptor()
        (soft.minFilter, soft.magFilter) = (.linear, .linear)
        (soft.sAddressMode, soft.tAddressMode) = (.clampToEdge, .clampToEdge)
        let small = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: 1, height: 1, mipmapped: false)
        guard let sampler = device.makeSamplerState(descriptor: soft), let nothing = device.makeTexture(descriptor: small) else { throw Missing() }
        nothing.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: [UInt8(0)], bytesPerRow: 1)
        (self.device, self.queue, self.sampler, self.nothing) = (device, queue, sampler, nothing)
        (fibres, shades) = (try program("silkFibre", "silkFibrePoint"), try program("silkShade", "silkShadePoint"))
    }

    /// What stands in front of a thread, for the chip.
    func picture(of front: VoyageFront.Full) -> (any MTLTexture)? {
        guard front.isSound else { return nil }
        let asked = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: front.columns, height: front.rows, mipmapped: false)
        guard let made = device.makeTexture(descriptor: asked) else { return nil }
        front.part.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            made.replace(region: MTLRegionMake2D(0, 0, front.columns, front.rows), mipmapLevel: 0, withBytes: base, bytesPerRow: front.columns)
        }
        return made
    }

    /// The screen's usual colours, already as the eye wants them (`onScreen` in the shader).
    static let format = MTLPixelFormat.bgra8Unorm

    /// Draws the threads on `target`, the first one lowest. Nothing else is on it: around them it stays clear.
    func draw(_ strands: [SilkStrand], on target: any MTLTexture, _ screen: SilkScreen, with buffer: any MTLCommandBuffer) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        guard let pen = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        draw(strands, screen, with: pen)
        pen.endEncoding()
    }

    /// Into a picture something else is drawn in too (`VoyageEarth`).
    func draw(_ strands: [SilkStrand], _ screen: SilkScreen, with pen: any MTLRenderCommandEncoder) {
        pen.setFragmentSamplerState(sampler, index: 0)
        for strand in strands { draw(strand, screen, with: pen) }
    }

    private func draw(_ strand: SilkStrand, _ screen: SilkScreen, with pen: any MTLRenderCommandEncoder) {
        let points = strand.way.points.count
        // A way with another number of points than the fibres were made for would read beyond their table.
        guard points > 1, points == strand.bundle.points, let way = device.silkBuffer(strand.way.forTheChip) else { return }
        let values = SilkValues(strand.light, on: screen, points: points, solid: strand.solid, cover: strand.cover?.place)
        pen.setVertexBuffer(way, offset: 0, index: 1)
        pen.setFragmentTexture(strand.cover?.texture ?? nothing, index: 0)
        pen.setRenderPipelineState(shades)
        for shadow in strand.shadows {
            let cast = values.casting(shadow, points: points), first = Int(cast.shadowPart.x), last = Int(cast.shadowPart.y)
            guard last > first else { continue }
            pen.setSilkValues(cast)
            pen.drawPrimitives(type: .triangleStrip, vertexStart: first * 2, vertexCount: (last - first + 1) * 2)
        }
        pen.setRenderPipelineState(fibres)
        pen.setSilkValues(values)
        pen.setVertexBuffer(strand.bundle.table, offset: 0, index: 2)
        pen.setVertexBuffer(strand.bundle.kinds, offset: 0, index: 3)
        pen.setVertexBuffer(strand.bundle.order, offset: 0, index: 4)
        pen.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: (points - 1) * 6, instanceCount: strand.bundle.fibres)
    }
}

/// The fibres of one thread in the chip's memory, made once (`SilkYarn`).
struct SilkBundle: @unchecked Sendable {
    let points, fibres: Int
    let table, kinds, order: any MTLBuffer

    init?(_ yarn: SilkYarn, on machine: SilkMachine) {
        guard yarn.points > 1, let table = machine.device.silkBuffer(yarn.table), let kinds = machine.device.silkBuffer(yarn.kinds),
              let order = machine.device.silkBuffer(yarn.order) else { return nil }
        (points, fibres, self.table, self.kinds, self.order) = (yarn.points, yarn.fibres, table, kinds, order)
    }
}

/// One thread of a picture.
struct SilkStrand {
    var way: SilkWay
    var bundle: SilkBundle
    var light = SilkLight()
    var shadows: [SilkShadow] = []
    var solid = 1.0
    var cover: Cover?

    /// What stands in front of it: white hides, black shows.
    struct Cover {
        var texture: any MTLTexture
        var place: SilkCoverPlace
    }
}

private extension MTLDevice {
    func silkBuffer<Value>(_ values: [Value]) -> (any MTLBuffer)? {
        values.withUnsafeBytes { bytes in bytes.baseAddress.flatMap { makeBuffer(bytes: $0, length: bytes.count, options: .storageModeShared) } }
    }
}

private extension MTLRenderCommandEncoder {
    func setSilkValues(_ values: SilkValues) {
        var values = values
        setVertexBytes(&values, length: MemoryLayout<SilkValues>.stride, index: 0)
        setFragmentBytes(&values, length: MemoryLayout<SilkValues>.stride, index: 0)
    }
}
#endif
