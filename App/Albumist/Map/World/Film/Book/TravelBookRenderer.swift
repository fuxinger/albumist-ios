import MetalKit
import QuartzCore
import Synchronization
import AlbumistCore
import AlbumistMap

/// Draws the album's pictures (`TravelBookFrame`) with Metal: first the sun's shadows, then the things and the country, then what lies
/// over the whole picture (`TravelBookShader.veil`). It knows nothing of time: whoever plays the film hands it one picture after the other.
@MainActor
final class TravelBookRenderer {
    /// The trip's own pictures by what reads them; one that has not come yet is blank paper.
    var pictures: [TravelBookPicture: any MTLTexture] = [:]
    /// The country: its colours, its heights, the line, and the finer pictures of the first place.
    var ground, relief, way, near: (any MTLTexture)?
    /// The cover's words and its photo, and the film's last picture.
    var title, cover, film: (any MTLTexture)?
    let pace = TravelBookPace()

    let machine: TravelBookMachine
    private var kept: Targets?
    private var buffers: [(any MTLBuffer)?]
    private var slot = 0
    private let gate = DispatchSemaphore(value: picturesInFlight)

    static let picturesInFlight = 3

    private struct Targets {
        let width, height: Int
        let colour, depth, sharp, soft, clouds: any MTLTexture
    }

    init(machine: TravelBookMachine) {
        self.machine = machine
        buffers = Array(repeating: nil, count: Self.picturesInFlight)
    }

    /// False when there was nothing to draw into: the next picture tries again.
    @discardableResult
    func show(_ frame: TravelBookFrame, on layer: CAMetalLayer) -> Bool {
        guard layer.drawableSize.width >= 1, layer.drawableSize.height >= 1 else { return true }
        gate.wait()
        guard let commands = machine.queue.makeCommandBuffer(), let drawable = layer.nextDrawable() else {
            gate.signal()
            return false
        }
        let isMade = encode(frame, into: drawable.texture, commands)
        let gate = gate, pace = pace
        commands.addCompletedHandler { @Sendable done in
            pace.note(done.gpuEndTime - done.gpuStartTime)
            gate.signal()
        }
        if isMade { commands.present(drawable) }
        commands.commit()
        return isMade
    }

    /// Draws a picture nobody sees, as large as the canvas: the first one that is seen then needs no more than any other. False when it failed.
    func warm(_ frame: TravelBookFrame, width: Int, height: Int) async -> Bool {
        let asked = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: max(width, 1), height: max(height, 1), mipmapped: false)
        (asked.usage, asked.storageMode) = (.renderTarget, .private)
        guard let texture = machine.device.makeTexture(descriptor: asked), let commands = machine.queue.makeCommandBuffer(),
              encode(frame, into: texture, commands) else { return false }
        return await withCheckedContinuation { continuation in
            commands.addCompletedHandler { @Sendable done in continuation.resume(returning: done.status == .completed) }
            commands.commit()
        }
    }

    #if DEBUG
    /// One picture into memory: what Metal puts on the screen cannot be read back in the simulator.
    func pictureForTesting(_ frame: TravelBookFrame, width: Int, height: Int) -> CGImage? {
        let asked = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        (asked.usage, asked.storageMode) = (.renderTarget, .shared)
        guard let texture = machine.device.makeTexture(descriptor: asked), let commands = machine.queue.makeCommandBuffer(),
              encode(frame, into: texture, commands) else { return nil }
        commands.commit()
        commands.waitUntilCompleted()
        let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard commands.status == .completed, let space = CGColorSpace(name: CGColorSpace.displayP3),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space, bitmapInfo: info),
              let bytes = context.data else { return nil }
        texture.getBytes(bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        return context.makeImage()
    }
    #endif

    // MARK: One picture

    private func encode(_ frame: TravelBookFrame, into target: any MTLTexture, _ commands: any MTLCommandBuffer) -> Bool {
        guard let targets = room(target.width, target.height), let written = write(frame) else { return false }
        // Behind closed clouds, and once the album has gone, there is nothing of it to draw.
        let shows = frame.veil.clouds.w > 0
        if shows {
            shadows(frame, written, commands)
            things(frame, written, targets, commands)
        }
        var veil = frame.veil
        func pass(_ state: any MTLRenderPipelineState, _ into: any MTLTexture, _ read: [any MTLTexture], draws: Bool = true) {
            let asked = MTLRenderPassDescriptor()
            asked.colorAttachments[0].texture = into
            asked.colorAttachments[0].loadAction = draws ? .dontCare : .clear
            asked.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            asked.colorAttachments[0].storeAction = .store
            guard let encoder = commands.makeRenderCommandEncoder(descriptor: asked) else { return }
            if draws {
                encoder.setRenderPipelineState(state)
                encoder.setFragmentBytes(&veil, length: MemoryLayout<TravelBookVeil>.stride, index: 1)
                encoder.setFragmentTextures(read, range: 0..<read.count)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            }
            encoder.endEncoding()
        }
        pass(machine.soft, targets.soft, [targets.sharp], draws: shows && frame.veil.focus.x > 0)
        pass(machine.clouds, targets.clouds, [], draws: frame.veil.clouds.x > 0)
        pass(machine.finish, target, [targets.sharp, targets.soft, targets.clouds])
        return true
    }

    /// Where in the picture's own buffer each draw's items and each leaf's corners lie.
    private struct Written {
        let buffer: any MTLBuffer
        let items, leaves: [Int]
    }

    private func write(_ frame: TravelBookFrame) -> Written? {
        func even(_ bytes: Int) -> Int { (bytes + 255) & ~255 }
        let item = MemoryLayout<TravelBookItem>.stride, corner = MemoryLayout<TravelBookCorner>.stride
        let needed = frame.draws.reduce(0) { $0 + even($1.items.count * item) } + frame.leaves.reduce(0) { $0 + even($1.count * corner) }
        slot = (slot + 1) % Self.picturesInFlight
        if (buffers[slot]?.length ?? 0) < needed { buffers[slot] = machine.device.makeBuffer(length: max(needed, 1 << 18), options: .storageModeShared) }
        guard let buffer = buffers[slot] else { return nil }
        var at = 0
        func put<Value>(_ values: [Value]) -> Int {
            let from = at
            values.withUnsafeBytes { bytes in
                if let start = bytes.baseAddress { buffer.contents().advanced(by: from).copyMemory(from: start, byteCount: bytes.count) }
                at += even(bytes.count)
            }
            return from
        }
        return Written(buffer: buffer, items: frame.draws.map { put($0.items) }, leaves: frame.leaves.map { put($0) })
    }

    private func shadows(_ frame: TravelBookFrame, _ written: Written, _ commands: any MTLCommandBuffer) {
        let asked = MTLRenderPassDescriptor()
        asked.depthAttachment.texture = machine.shadow
        (asked.depthAttachment.loadAction, asked.depthAttachment.storeAction, asked.depthAttachment.clearDepth) = (.clear, .store, 1)
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: asked) else { return }
        begin(encoder, frame)
        encoder.setRenderPipelineState(machine.dark)
        for (index, draw) in frame.draws.enumerated() where draw.casts { put(draw, index, written, encoder) }
        if frame.showsLand {
            encoder.setRenderPipelineState(machine.landDark)
            land(encoder)
        }
        encoder.endEncoding()
    }

    private func things(_ frame: TravelBookFrame, _ written: Written, _ targets: Targets, _ commands: any MTLCommandBuffer) {
        let asked = MTLRenderPassDescriptor()
        asked.colorAttachments[0].texture = targets.colour
        asked.colorAttachments[0].resolveTexture = targets.sharp
        (asked.colorAttachments[0].loadAction, asked.colorAttachments[0].storeAction) = (.clear, .multisampleResolve)
        // The dark room behind the table; its alpha is far away (`farAway`).
        asked.colorAttachments[0].clearColor = MTLClearColor(red: 0.006, green: 0.0037, blue: 0.0024, alpha: 9)
        asked.depthAttachment.texture = targets.depth
        (asked.depthAttachment.loadAction, asked.depthAttachment.storeAction, asked.depthAttachment.clearDepth) = (.clear, .dontCare, 1)
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: asked) else { return }
        begin(encoder, frame)
        encoder.setFragmentTexture(machine.shadow, index: 11)
        if frame.showsLand {
            encoder.setRenderPipelineState(machine.land)
            land(encoder)
        }
        for (index, draw) in frame.draws.enumerated() {
            guard let state = machine.paints[draw.paint] else { continue }
            encoder.setRenderPipelineState(state)
            encoder.setDepthStencilState(draw.paint == .over ? machine.over : draw.paint == .living ? machine.looks : machine.keeps)
            if case .leaf(_, let back) = draw.form { encoder.setCullMode(back ? .front : .back) } else { encoder.setCullMode(.none) }
            put(draw, index, written, encoder)
        }
        encoder.endEncoding()
    }

    private func begin(_ encoder: any MTLRenderCommandEncoder, _ frame: TravelBookFrame) {
        var values = frame.values
        encoder.setFrontFacing(.counterClockwise)
        encoder.setCullMode(.none)
        encoder.setDepthStencilState(machine.keeps)
        encoder.setVertexBytes(&values, length: MemoryLayout<TravelBookValues>.stride, index: 1)
        encoder.setFragmentBytes(&values, length: MemoryLayout<TravelBookValues>.stride, index: 1)
        let read: [(any MTLTexture)?] = [machine.wood, machine.grain, machine.paper, machine.leaves, title ?? machine.none, ground ?? machine.blank,
                                         way ?? machine.none, relief ?? machine.none, machine.blank, film ?? machine.blank]
        for (index, texture) in read.enumerated() { encoder.setFragmentTexture(texture, index: index) }
        encoder.setFragmentTexture(near ?? machine.noStack, index: 10)
        encoder.setFragmentTexture(cover ?? machine.blank, index: 12)
        encoder.setVertexTexture(relief ?? machine.none, index: 7)
    }

    private func put(_ draw: TravelBookDraw, _ index: Int, _ written: Written, _ encoder: any MTLRenderCommandEncoder) {
        guard !draw.items.isEmpty else { return }
        encoder.setVertexBuffer(written.buffer, offset: written.items[index], index: 2)
        encoder.setFragmentTexture(draw.picture.flatMap { pictures[$0] } ?? machine.blank, index: 8)
        switch draw.form {
        case .shape(let shape):
            let mesh = machine.shapes[shape.rawValue]
            encoder.setVertexBuffer(mesh.corners, offset: 0, index: 0)
            encoder.drawIndexedPrimitives(type: .triangle, indexCount: mesh.count, indexType: .uint16, indexBuffer: mesh.indices, indexBufferOffset: 0,
                                          instanceCount: draw.items.count)
        case .leaf(let number, _):
            guard written.leaves.indices.contains(number) else { return }
            encoder.setVertexBuffer(written.buffer, offset: written.leaves[number], index: 0)
            encoder.drawIndexedPrimitives(type: .triangle, indexCount: TravelBookMesh.leafIndices.count, indexType: .uint16, indexBuffer: machine.leaf,
                                          indexBufferOffset: 0, instanceCount: draw.items.count)
        }
    }

    private func land(_ encoder: any MTLRenderCommandEncoder) {
        encoder.setCullMode(.none)
        encoder.drawIndexedPrimitives(type: .triangle, indexCount: TravelBookMesh.landIndices.count, indexType: .uint32, indexBuffer: machine.grid,
                                      indexBufferOffset: 0)
    }

    // MARK: What is drawn into

    private func room(_ width: Int, _ height: Int) -> Targets? {
        if let kept, kept.width == width, kept.height == height { return kept }
        func texture(_ format: MTLPixelFormat, _ share: Int = 1, isRead: Bool) -> (any MTLTexture)? {
            let asked = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: max(width / share, 1), height: max(height / share, 1),
                                                                 mipmapped: false)
            asked.usage = isRead ? [.renderTarget, .shaderRead] : .renderTarget
            asked.storageMode = .private
            if !isRead {
                (asked.textureType, asked.sampleCount) = (.type2DMultisample, TravelBookMachine.samples)
                #if !targetEnvironment(simulator)
                // Only on the chip while it draws: these two would be the largest pictures of all.
                asked.storageMode = .memoryless
                #endif
            }
            return machine.device.makeTexture(descriptor: asked)
        }
        kept = nil
        guard let colour = texture(TravelBookMachine.light, isRead: false), let depth = texture(TravelBookMachine.deep, isRead: false),
              let sharp = texture(TravelBookMachine.light, isRead: true), let soft = texture(TravelBookMachine.light, 2, isRead: true),
              let clouds = texture(TravelBookMachine.light, 2, isRead: true) else { return nil }
        kept = Targets(width: width, height: height, colour: colour, depth: depth, sharp: sharp, soft: soft, clouds: clouds)
        return kept
    }
}

/// How long the graphics chip took for the last pictures: the album gets coarser on an iPhone that cannot keep up.
final class TravelBookPace: Sendable {
    private struct State {
        var last: [Double] = []
        var all = 0
        var slow = 0
        var longest = 0.0
    }

    private let state = Mutex(State())
    /// A picture has 16.7 ms; what the film itself needs is left over.
    static let most = 0.012
    static let counted = 24

    func note(_ seconds: Double) {
        guard seconds > 0, seconds.isFinite else { return }
        state.withLock {
            $0.last = $0.last.suffix(Self.counted - 1) + [seconds]
            $0.all += 1
            if seconds > Self.most { $0.slow += 1 }
            $0.longest = max($0.longest, seconds)
        }
    }

    /// Most of the last pictures took too long.
    var isShort: Bool { state.withLock { $0.last.count == Self.counted && $0.last.filter { $0 > Self.most }.count > Self.counted / 2 } }

    func startAgain() { state.withLock { $0.last = [] } }

    /// Pictures, those that took too long, and the longest in milliseconds (the diagnostics report).
    struct Counts {
        var all = 0, slow = 0, longest = 0
    }

    var counts: Counts { state.withLock { Counts(all: $0.all, slow: $0.slow, longest: Int($0.longest * 1_000)) } }
}
