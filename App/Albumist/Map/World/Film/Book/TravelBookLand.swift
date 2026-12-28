import ImageIO
import MapKit
import MetalKit
import QuartzCore
import AlbumistCore
import AlbumistMap

/// The country on the album's double page: its heights from the app's own map of the world (`TravelBookHeights.bin`), its colours from Apple's
/// flat satellite map, asked for the same region the film then flies over and nothing more.
enum TravelBookLand {
    /// Heights and line, worked out off the main thread.
    struct Shape: Sendable {
        var relief: TravelBookRelief
        let way: TravelBookWay
        let stops: [Place]
        let latitude: Double
    }

    struct Place: Sendable {
        let x: Double, z: Double
    }

    @concurrent
    static func shape(_ sheet: TravelBookSheet, stops: [GeoCoordinate], line: [GeoCoordinate]) async -> Shape {
        let world = Bundle.main.url(forResource: "TravelBookHeights", withExtension: "bin")
            .flatMap { try? Data(contentsOf: $0, options: .alwaysMapped) }.flatMap { TravelBookHeights($0) }
        let relief = world.map { TravelBookRelief(sheet, from: $0, decode: heights) } ?? .flat
        let places = stops.map { sheet.point($0) }.map { Place(x: $0.x, z: $0.z) }
        return Shape(relief: relief, way: TravelBookWay(line.map(sheet.point)), stops: places, latitude: sheet.place(x: 0, z: 0).latitude)
    }

    /// The lakes only Apple's picture knows lie flat.
    @concurrent
    static func withLakes(_ shape: Shape, _ ground: TravelBookGround?) async -> Shape {
        var made = shape
        made.relief = shape.relief.withLakes(ground)
        return made
    }

    /// The grey values of one piece of the map, as they are: 256 by 256.
    private static func heights(_ data: Data) -> [UInt8]? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let space = image.colorSpace, space.model == .monochrome,
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width, space: space,
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue), let bytes = context.data else { return nil }
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return Array(UnsafeRawBufferPointer(start: bytes, count: image.width * image.height))
    }

    // MARK: Apple's pictures

    /// An iPhone needs about a second for one. After `patience` the country is made of paper alone, in case it is needed before the picture comes;
    /// without an answer within `timeLimit` it stays so. In recording 51295351566 the first pictures took more than ten seconds, and with a
    /// limit of nine the land rose white.
    static let patience = Duration.seconds(3), timeLimit = Duration.seconds(30)

    /// A part of the page around a point of it, in the book's points.
    struct Part {
        var x = 0.0
        var z = 0.0
        let width: Double
        let height: Double
    }

    #if DEBUG
    /// A drawn ground instead of Apple's map, whose picture never leaves the Mac (`TravelBookPictureTests`).
    @MainActor static var drawnForTesting: ((Part) -> CGImage?)?
    #endif

    /// The part from straight above.
    @MainActor
    static func picture(_ sheet: TravelBookSheet, _ part: Part, pixels: CGSize) async -> CGImage? {
        #if DEBUG
        if let drawnForTesting { return drawnForTesting(part) }
        #endif
        let piece = sheet.piece(x: part.x, z: part.z, width: part.width, height: part.height), world = MKMapRect.world.size.width
        let options = MKMapSnapshotter.Options()
        options.mapRect = MKMapRect(x: piece.x * world, y: piece.y * world, width: piece.width * world, height: piece.height * world)
        options.scale = 2
        options.size = CGSize(width: pixels.width / 2, height: pixels.height / 2)
        options.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .flat)
        return await TravelBookStill.taken(options, within: timeLimit)
    }

    struct Colours: @unchecked Sendable {
        let texture: any MTLTexture
        let ground: TravelBookGround?
    }

    /// Apple's picture of the page as the page shows it, and small as the trees and houses ask it for meadow, wood and water.
    @concurrent
    static func colours(_ image: CGImage, press: TravelBookPress) async -> Colours? {
        let wide = TravelBookGround.columns, tall = TravelBookGround.rows
        guard let texture = try? press.drawn(image.width, image.height, { context in
            TravelBookPress.put(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height), of: context)
        }), let space = CGColorSpace(name: CGColorSpace.sRGB),
            let small = CGContext(data: nil, width: wide, height: tall, bitsPerComponent: 8, bytesPerRow: wide * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue), let bytes = small.data else { return nil }
        small.interpolationQuality = .high
        small.draw(image, in: CGRect(x: 0, y: 0, width: wide, height: tall))
        return Colours(texture: texture, ground: TravelBookGround(rgba: Array(UnsafeRawBufferPointer(start: bytes, count: wide * tall * 4))))
    }

    struct Finer: @unchecked Sendable {
        let texture: any MTLTexture
        let sides: [Double]
    }

    static let finerSide = 1_024

    /// The finer pictures of the first place, from wide to narrow, as far as they came without a gap.
    @concurrent
    static func finer(_ images: [CGImage], sides: [Double], press: TravelBookPress) async -> Finer? {
        guard !images.isEmpty, let texture = try? press.stacked(images, side: finerSide) else { return nil }
        return Finer(texture: texture, sides: Array(sides.prefix(images.count)))
    }

    struct Field: @unchecked Sendable {
        let relief, way: any MTLTexture
    }

    /// Heights and line as the shader reads them.
    @concurrent
    static func field(_ shape: Shape, press: TravelBookPress) async -> Field? {
        guard let relief = try? press.numbers(shape.relief.numbers, TravelBookRelief.columns, TravelBookRelief.rows, .r16Unorm),
              let way = try? press.numbers(shape.way.numbers, TravelBookWay.columns, TravelBookWay.rows, .rg16Unorm) else { return nil }
        return Field(relief: relief, way: way)
    }
}
