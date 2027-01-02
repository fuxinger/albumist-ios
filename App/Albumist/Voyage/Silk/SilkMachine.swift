#if ALBUMIST_OWNER
import CoreGraphics
import Metal

/// What the start page's pictures are drawn with (A299): the graphics chip's programs for the photos in the dark, for the dark under the words, for
/// the silk and for its light (`SilkShader`, `VoyageLightShader`, `SilkGlowShader`), and the one yarn all threads are made of. Made off the main
/// thread, once; Metal's things may be used from any thread when they are made.
struct SilkMachine: @unchecked Sendable {
    let device: any MTLDevice
    let queue: any MTLCommandQueue
    private let fibres, shades, photos, darks, gleams, fields, hazes, cores: any MTLRenderPipelineState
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
        let library = try device.makeLibrary(source: SilkShader.common + SilkShader.metal + VoyageLightShader.metal + SilkGlowShader.metal, options: nil)
        func program(_ vertex: String, _ fragment: String, _ format: MTLPixelFormat = Self.format) throws -> any MTLRenderPipelineState {
            let asked = MTLRenderPipelineDescriptor()
            asked.label = vertex
            (asked.vertexFunction, asked.fragmentFunction) = (library.makeFunction(name: vertex), library.makeFunction(name: fragment))
            guard let colour = asked.colorAttachments[0] else { throw Missing() }
            colour.pixelFormat = format
            // The colour comes ready with its share, as Core Animation wants it. Light without a share adds to what is there.
            colour.isBlendingEnabled = format == Self.format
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
        (gleams, hazes) = (try program("silkGleam", "silkGleamPoint"), try program("hazeSpot", "hazePoint"))
        (fields, cores) = (try program("hazeSpot", "fieldPoint", SilkField.format), try program("sparkSpot", "sparkPoint"))
    }

    /// The colours as the eye wants them already (`onScreen` in the programs): the chip adds nothing to them.
    static let format = MTLPixelFormat.bgra8Unorm

    // MARK: A whole picture

    /// On a sheet of its own, which is clear (or black, `isSolid`) before.
    private func pass(on target: any MTLTexture, isSolid: Bool = false, with buffer: any MTLCommandBuffer, _ draws: (any MTLRenderCommandEncoder) -> Void) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        (pass.colorAttachments[0].loadAction, pass.colorAttachments[0].storeAction) = (.clear, .store)
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: isSolid ? 1 : 0)
        guard let pen = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        draws(pen)
        pen.endEncoding()
    }

    /// One moment made ready for the chip: every thread's way, for its gleam, its shadow and its fibres, and the lamps its light is made of.
    struct Moment {
        let scene: SilkScene
        let screen: SilkScreen
        let lamps: [SilkLamp]
        /// The single lights that are seen, three at most.
        let sparks: ArraySlice<SilkSpark>
        fileprivate let laid: [Laid]
    }

    /// A thread in the chip's memory.
    fileprivate struct Laid {
        let way: any MTLBuffer
        let part: ClosedRange<Int>
        let pieces: [SilkWay.Piece]
        let values: SilkValues
        let front, other: (any MTLTexture)?
        let shadow: SilkShadow?
        let solid: Double
        let shines: Bool
    }

    func moment(_ scene: SilkScene, on screen: SilkScreen) -> Moment {
        let picture = scene.picture, size = SIMD2(screen.width, screen.height)
        let sparks = picture.sparks.filter { $0.strength > 0.002 }.suffix(SilkHazeValues.most)
        return Moment(scene: scene, screen: screen, lamps: picture.lamps(on: size), sparks: sparks,
                      laid: picture.threads.compactMap { laid($0, scene.prints, screen) })
    }

    private func laid(_ thread: VoyagePicture.Thread, _ prints: [String: SilkPrint], _ screen: SilkScreen) -> Laid? {
        let last = thread.way.points.count - 1, from = max(thread.part?.lowerBound ?? 0, 0), until = min(thread.part?.upperBound ?? last, last)
        guard from < until, thread.solid > 0.001 else { return nil }
        let part = from...until, pieces = thread.way.pieces(of: part, on: screen)
        guard !pieces.isEmpty, let way = device.silkBuffer(thread.way.forTheChip(thread.glow)) else { return nil }
        let front = thread.cover.flatMap { prints[$0.photo]?.front }, other = thread.cover?.other.flatMap { prints[$0]?.front }
        let values = SilkValues(thread.light, on: screen, points: last + 1, solid: thread.solid, cover: front == nil && other == nil ? nil : thread.cover)
        return Laid(way: way, part: part, pieces: pieces, values: values, front: front, other: other, shadow: thread.shadow, solid: thread.solid,
                    shines: thread.glow.much > 0)
    }

    /// Before anything is drawn with it: how much of the silk's light arrives where, on a small sheet of its own. nil: nothing shines.
    @MainActor private func light(_ moment: Moment, in room: SilkField, with buffer: any MTLCommandBuffer) -> (any MTLTexture)? {
        guard !moment.lamps.isEmpty, let sheet = room.canvas(for: moment.screen, on: device), let lamps = device.silkBuffer(moment.lamps) else { return nil }
        pass(on: sheet, with: buffer) { pen in
            let small = SilkScreen(width: moment.screen.width, height: moment.screen.height, scale: Double(sheet.width) / max(moment.screen.width, 1))
            var values = SilkHazeValues(on: small, lamps: moment.lamps.count)
            (values.screen.x, values.screen.y) = (Float(sheet.width), Float(sheet.height))
            pen.setRenderPipelineState(fields)
            pen.setSilkValues(values)
            pen.setFragmentBuffer(lamps, offset: 0, index: 1)
            pen.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
        return sheet
    }

    /// The page's two sheets: the floor lies under everything on the page, the top over everything. `alone`: there is no floor under it.
    enum Sheet { case floor, top, alone }

    /// One of the sheets, whole. The silk's light falls where the photos are: on the floor, or on the top while they lie over the page.
    @MainActor func draw(_ sheet: Sheet, of moment: Moment, in room: SilkField, on target: any MTLTexture, with buffer: any MTLCommandBuffer) {
        let hasPhotos = sheet != .alone && (sheet == .floor) != moment.scene.picture.isAbove, isLit = hasPhotos || sheet == .alone
        let field = isLit ? light(moment, in: room, with: buffer) : nil
        pass(on: target, isSolid: sheet == .floor, with: buffer) { pen in
            pen.setFragmentSamplerState(sampler, index: 0)
            if hasPhotos { draw(photosOf: moment, lit: field, with: pen) }
            if isLit { shine(moment, lit: field, isAlone: sheet != .floor, with: pen) }
            if sheet != .floor { draw(silkOf: moment, with: pen) }
        }
    }

    /// The photos, the older ones first, and over them the page's own dark. Only those are drawn that are there.
    private func draw(photosOf moment: Moment, lit field: (any MTLTexture)?, with pen: any MTLRenderCommandEncoder) {
        let picture = moment.scene.picture, screen = moment.screen
        pen.setFragmentTexture(field ?? nothing, index: 1)
        pen.setRenderPipelineState(photos)
        for shot in picture.shots where shot.solid > 0.001 && shot.light > 0.001 {
            guard let print = moment.scene.prints[shot.photo] else { continue }
            pen.setSilkValues(VoyageLightValues(shot, on: screen, wide: Double(print.picture.width), isLit: field != nil, isAbove: picture.isAbove))
            pen.setFragmentTexture(print.picture, index: 0)
            pen.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
        if let shade = picture.shade, shade.much > 0.001 {
            pen.setRenderPipelineState(darks)
            pen.setSilkValues(VoyageShadeValues(shade, on: screen))
            pen.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
    }

    /// The silk, the first thread lowest, and the hearts of the single lights. Around it the sheet stays as it was.
    private func draw(silkOf moment: Moment, with pen: any MTLRenderCommandEncoder) {
        for laid in moment.laid { draw(laid, moment.screen, with: pen) }
        pen.setRenderPipelineState(cores)
        for spark in moment.sparks {
            pen.setSilkValues(SilkHazeValues(on: moment.screen, sparks: [spark]))
            pen.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
    }

    /// The silk alone, on whatever there is.
    func draw(_ threads: [VoyagePicture.Thread], _ screen: SilkScreen, with pen: any MTLRenderCommandEncoder) {
        pen.setFragmentSamplerState(sampler, index: 0)
        draw(silkOf: moment(SilkScene(picture: VoyagePicture(threads: threads)), on: screen), with: pen)
    }

    /// The haze the silk lights, the single lights, and the gleam right at the silk.
    private func shine(_ moment: Moment, lit field: (any MTLTexture)?, isAlone: Bool, with pen: any MTLRenderCommandEncoder) {
        if let field {
            pen.setRenderPipelineState(hazes)
            pen.setSilkValues(SilkHazeValues(on: moment.screen, sparks: moment.sparks, isAlone: isAlone))
            pen.setFragmentTexture(field, index: 0)
            pen.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
        for laid in moment.laid where laid.shines {
            pen.setRenderPipelineState(gleams)
            pen.setSilkValues(laid.values.gleaming(of: laid.part, isAlone: isAlone))
            pen.setVertexBuffer(laid.way, offset: 0, index: 1)
            pen.setFragmentTexture(laid.front ?? nothing, index: 0)
            pen.setFragmentTexture(laid.other ?? nothing, index: 1)
            pen.drawPrimitives(type: .triangleStrip, vertexStart: laid.part.lowerBound * 2, vertexCount: laid.part.count * 2)
        }
    }

    private func draw(_ laid: Laid, _ screen: SilkScreen, with pen: any MTLRenderCommandEncoder) {
        pen.setVertexBuffer(laid.way, offset: 0, index: 1)
        pen.setFragmentTexture(laid.front ?? nothing, index: 0)
        pen.setFragmentTexture(laid.other ?? nothing, index: 1)
        if let shadow = laid.shadow, shadow.dark > 0.002 {
            let cast = laid.values.casting(shadow, of: laid.part, solid: laid.solid), first = Int(cast.shadowPart.x), end = Int(cast.shadowPart.y)
            if end > first {
                pen.setRenderPipelineState(shades)
                pen.setSilkValues(cast)
                pen.drawPrimitives(type: .triangleStrip, vertexStart: first * 2, vertexCount: (end - first + 1) * 2)
            }
        }
        pen.setRenderPipelineState(fibres)
        pen.setSilkValues(laid.values)
        pen.setVertexBuffer(table, offset: 0, index: 2)
        pen.setVertexBuffer(kinds, offset: 0, index: 3)
        var bundle: Int?
        for piece in laid.pieces {
            if bundle != piece.bundle { pen.setVertexBuffer(orders[piece.bundle], offset: 0, index: 4) }
            bundle = piece.bundle
            pen.drawPrimitives(type: .triangle, vertexStart: piece.from * 6, vertexCount: (piece.until - piece.from) * 6,
                               instanceCount: SilkYarn.Bundle.all[piece.bundle])
        }
    }
}

/// The small sheet that says how much of the silk's light arrives where: one for each view that draws silk, and only while it shines.
@MainActor
final class SilkField {
    nonisolated static let format = MTLPixelFormat.rgba16Float
    private var made: (any MTLTexture)?

    /// As many points of the screen to one of its own as `SilkGlowShader.cell` says.
    fileprivate func canvas(for screen: SilkScreen, on device: any MTLDevice) -> (any MTLTexture)? {
        let width = max(Int((screen.width / SilkGlowShader.cell).rounded()), 1), height = max(Int((screen.height / SilkGlowShader.cell).rounded()), 1)
        if let made, made.width == width, made.height == height { return made }
        let asked = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.format, width: width, height: height, mipmapped: false)
        (asked.storageMode, asked.usage) = (.private, [.renderTarget, .shaderRead])
        made = device.makeTexture(descriptor: asked)
        return made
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
