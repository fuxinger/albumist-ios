import MetalKit
import AlbumistCore
import AlbumistMap

struct TravelBookError: Error {
    let message: String
}

/// What the album is drawn with, the same for every trip: the graphics chip's programs (`TravelBookShader`), the shapes
/// (`TravelBookMesh`) and the surfaces that lie in the app (`TravelBookSource.txt`). Made off the main thread; Metal's things may be
/// used from any thread once they are made.
struct TravelBookMachine: @unchecked Sendable {
    struct Shape {
        let corners: any MTLBuffer
        let indices: any MTLBuffer
        let count: Int
    }

    let device: any MTLDevice
    let queue: any MTLCommandQueue
    let paints: [TravelBookDraw.Paint: any MTLRenderPipelineState]
    let land, dark, landDark, soft, clouds, finish: any MTLRenderPipelineState
    /// Nearer wins and is kept; nearer wins but is not kept; everything is laid over.
    let keeps, looks, over: any MTLDepthStencilState
    let shapes: [Shape]
    let leaf, grid: any MTLBuffer
    let wood, grain, paper, leaves, blank, none: any MTLTexture
    let noStack, shadow: any MTLTexture

    var press: TravelBookPress { TravelBookPress(device: device, queue: queue) }

    static let light = MTLPixelFormat.rgba16Float
    static let deep = MTLPixelFormat.depth32Float
    static let samples = 4
    static let shadowSide = 2_048

    @concurrent
    static func made() async -> Result<TravelBookMachine, TravelBookError> {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return .failure(TravelBookError(message: "Metal")) }
        do {
            return .success(try TravelBookMachine(device: device, queue: queue))
        } catch let error as TravelBookError {
            return .failure(error)
        } catch {
            return .failure(TravelBookError(message: error.localizedDescription))
        }
    }

    init(device: any MTLDevice, queue: any MTLCommandQueue) throws {
        (self.device, self.queue) = (device, queue)
        let scene = try device.makeLibrary(source: TravelBookShader.metal + TravelBookShader.scene + TravelBookShader.metalEnd, options: nil)
        let veil = try device.makeLibrary(source: TravelBookShader.metalVeil + TravelBookShader.veil + TravelBookShader.metalVeilEnd, options: nil)
        let maker = Maker(device: device, scene: scene, veil: veil)
        paints = try Dictionary(uniqueKeysWithValues: TravelBookDraw.Paint.allCases.map { paint in
            let fragment = switch paint {
            case .solid, .letters: "bookPoint"
            case .shown: "bookShown"
            case .living, .over: "bookOver"
            }
            return (paint, try maker.state("bookThing", fragment, paint: paint))
        })
        land = try maker.state("bookLand", "bookLandPoint")
        dark = try maker.state("bookThingDark", "bookPointDark", isDark: true)
        landDark = try maker.state("bookLandDark", nil, isDark: true)
        soft = try maker.veiled("veilSoft", Self.light)
        clouds = try maker.veiled("veilClouds", Self.light)
        finish = try maker.veiled("veilPoint", .bgra8Unorm)
        (keeps, looks, over) = (try maker.depth(.lessEqual, keeps: true), try maker.depth(.lessEqual, keeps: false), try maker.depth(.always, keeps: false))
        shapes = try TravelBookMesh.Shape.allCases.map { shape in
            let mesh = TravelBookMesh(shape)
            return Shape(corners: try maker.buffer(mesh.corners), indices: try maker.buffer(mesh.indices), count: mesh.indices.count)
        }
        (leaf, grid) = (try maker.buffer(TravelBookMesh.leafIndices), try maker.buffer(TravelBookMesh.landIndices))
        let press = TravelBookPress(device: device, queue: queue)
        (wood, grain) = (try press.surface("TravelBookWood", isColour: true), try press.surface("TravelBookGrain", isColour: false))
        (paper, leaves) = (try press.surface("TravelBookPaper", isColour: false), try press.surface("TravelBookLeaves", isColour: false))
        blank = try press.plain([201, 223, 233, 255], isColour: true)
        none = try press.plain([0, 0, 0, 0], isColour: false)
        noStack = try press.stacked([], side: 1)
        // The app was left right after the tap: the surfaces may be black, so rather no album this time.
        guard queue.isAnswering else { throw TravelBookError(message: "in the background") }
        let asked = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.deep, width: Self.shadowSide, height: Self.shadowSide, mipmapped: false)
        (asked.usage, asked.storageMode) = ([.renderTarget, .shaderRead], .private)
        guard let shadow = device.makeTexture(descriptor: asked) else { throw TravelBookError(message: "shadow") }
        self.shadow = shadow
    }
}

/// Makes what the chip needs once: how things are drawn, what is kept of their distance, and their shapes.
private struct Maker {
    let device: any MTLDevice
    let scene, veil: any MTLLibrary

    func state(_ vertex: String, _ fragment: String?, paint: TravelBookDraw.Paint? = nil, isDark: Bool = false) throws -> any MTLRenderPipelineState {
        let asked = MTLRenderPipelineDescriptor()
        asked.label = fragment ?? vertex
        asked.vertexFunction = scene.makeFunction(name: vertex)
        asked.fragmentFunction = fragment.flatMap { scene.makeFunction(name: $0) }
        asked.depthAttachmentPixelFormat = TravelBookMachine.deep
        if !isDark {
            asked.rasterSampleCount = TravelBookMachine.samples
            asked.colorAttachments[0].pixelFormat = TravelBookMachine.light
            asked.isAlphaToCoverageEnabled = paint == .letters
        }
        if paint == .living || paint == .over, let colour = asked.colorAttachments[0] {
            // The colour comes ready with its share; the alpha is a distance (`farAway`), it stays that of what lies below.
            colour.isBlendingEnabled = true
            (colour.sourceRGBBlendFactor, colour.destinationRGBBlendFactor) = (.one, .oneMinusSourceAlpha)
            (colour.sourceAlphaBlendFactor, colour.destinationAlphaBlendFactor) = (.zero, .one)
        }
        return try device.makeRenderPipelineState(descriptor: asked)
    }

    func veiled(_ fragment: String, _ format: MTLPixelFormat) throws -> any MTLRenderPipelineState {
        let asked = MTLRenderPipelineDescriptor()
        asked.label = fragment
        asked.vertexFunction = veil.makeFunction(name: "veilCorner")
        asked.fragmentFunction = veil.makeFunction(name: fragment)
        asked.colorAttachments[0].pixelFormat = format
        return try device.makeRenderPipelineState(descriptor: asked)
    }

    func depth(_ compare: MTLCompareFunction, keeps: Bool) throws -> any MTLDepthStencilState {
        let asked = MTLDepthStencilDescriptor()
        (asked.depthCompareFunction, asked.isDepthWriteEnabled) = (compare, keeps)
        guard let made = device.makeDepthStencilState(descriptor: asked) else { throw TravelBookError(message: "depth") }
        return made
    }

    func buffer<Value>(_ values: [Value]) throws -> any MTLBuffer {
        guard let made = values.withUnsafeBytes({ bytes in
            bytes.baseAddress.flatMap { device.makeBuffer(bytes: $0, length: bytes.count, options: .storageModeShared) }
        }) else { throw TravelBookError(message: "buffer") }
        return made
    }
}
