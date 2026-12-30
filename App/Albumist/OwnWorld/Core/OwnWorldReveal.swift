#if ALBUMIST_OWNER
import Foundation

/// How a photo arises out of the landscape where the film ends exactly in it (A272, Fuchs 30.12.2026: „Ja, so einbauen“): in which order its points
/// come, from far to near, how the landscape's colours turn into its own, and what goes on beyond its edges. Reckoned once before the film, on the
/// iPhone alone, from the photo and from what the page draws in the photo's directions (`OwnWorldSight`); the page only plays it (`welt.genau`).
struct OwnWorldReveal: Codable, Hashable, Sendable {
    /// A picture for the page: `b` across, `h` down, three bytes for every point from the top.
    struct Map: Codable, Hashable, Sendable {
        var b: Int
        var h: Int
        var d: Data

        init(_ field: OwnWorldField) {
            (b, h) = (field.width, field.height)
            d = Data(field.points.flatMap { point in
                [point.x, point.y, point.z].map { UInt8((min(max($0.isFinite ? $0 : 0, 0), 1) * 255).rounded()) }
            })
        }
    }

    /// Red: when a point comes, 0 first, 1 last. Green: what stands close before the lens and the landscape does not know. Blue: the photo's sky.
    var welle: Map
    /// The upper half: the photo's sky, gone on over the whole screen; the lower half: the colours beyond its edges.
    var rand: Map
    /// The tangent of half the angle that `rand` is high.
    var hoch: Double
    var weiss: Double
    /// From the landscape's colours to the photo's, one number for each colour, or (`m`) every colour out of all three; and a little way back.
    var ma: [Double]
    var mb: [Double]
    var na: [Double]
    var nb: [Double]
    var m: [[Double]]?

    /// A change of how it is reckoned reckons every photo again.
    static let rules = 1
    /// Points across: as many as the maps have.
    static let width = 256
    /// The page's rules were found at 990 points across.
    static let scale = Double(width) / 990

    /// - Parameter halfWidth: the tangent of half the angle the photo's width covers.
    init?(_ photo: OwnWorldRevealPhoto, over sight: OwnWorldSight, halfWidth: Double) {
        guard photo.colours.width == Self.width, sight.colours.width == Self.width, photo.colours.height == sight.colours.height,
              halfWidth > 0 else { return nil }
        let order = OwnWorldRevealOrder(photo, over: sight)
        guard let order else { return nil }
        let high = max(Self.screen, 1.05 * Double(photo.colours.height) / Double(Self.width)) * halfWidth
        let around = OwnWorldSurround(photo, above: (high / halfWidth * Double(Self.width) - Double(photo.colours.height)) / 2)
        let tone = OwnWorldTone(photo, over: sight, near: order.near)
        welle = Map(order.field)
        rand = Map(around.field)
        hoch = Self.short(high)
        weiss = Self.short(tone.white)
        (ma, mb, na, nb) = (tone.gain.map(Self.short), tone.lift.map(Self.short), tone.backGain.map(Self.short), tone.backLift.map(Self.short))
        m = tone.table?.map { $0.map(Self.short) }
    }

    /// The highest iPhone's screen is so many times as high as wide, with a little more for the way.
    static let screen = 2.35

    private static func short(_ value: Double) -> Double { (value * 10_000).rounded() / 10_000 }
}

/// What the page draws in the directions of a photo (`welt.sicht`).
struct OwnWorldSight: Hashable, Sendable {
    /// Red, green and blue from 0 to 1.
    let colours: OwnWorldField
    /// How far away it is, in metres; from `sky` on it is the sky.
    let metres: [Float]

    static let sky: Float = 550_000

    init?(width: Int, height: Int, colours: Data, metres: Data) {
        guard width > 1, height > 1, colours.count == 3 * width * height, metres.count == 4 * width * height else { return nil }
        let bytes = [UInt8](colours), rest = [UInt8](metres)
        self.colours = OwnWorldField(width: width, height: height, points: (0..<width * height).map { point in
            SIMD4(Float(bytes[3 * point]), Float(bytes[3 * point + 1]), Float(bytes[3 * point + 2]), 0) / 255
        })
        self.metres = (0..<width * height).map { point in
            let value = Float(bitPattern: (0..<4).reduce(UInt32(0)) { $0 | UInt32(rest[4 * point + $1]) << UInt32(8 * $1) })
            return value.isFinite ? max(value, 1) : Self.sky
        }
    }

    init(colours: OwnWorldField, metres: [Float]) { (self.colours, self.metres) = (colours, metres) }

    func isSky(_ point: Int) -> Bool { metres[point] >= Self.sky }
}

/// The photo at the same points, and what is where in it.
struct OwnWorldRevealPhoto: Hashable, Sendable {
    /// Red, green and blue from 0 to 1.
    let colours: OwnWorldField
    /// The sky's sharpened mask, the network's own sky, trees, and people, cars and boats.
    let kinds: OwnWorldField
    /// Trees, grass, ground and things that go down to the picture's lower edge.
    let near: [Bool]

    /// - Parameter picture: what the rules had of the photo.
    init?(colours: OwnWorldField, picture: LandingPicture) {
        let width = colours.width, height = colours.height
        self.colours = colours
        let across = picture.kindsWidth, down = picture.kindsHeight, count = across * down
        func share(_ kind: LandingPicture.Kind, _ point: Int) -> Float { Float(picture.kinds[kind.rawValue * count + point]) / 255 }
        let sky = OwnWorldField(width: picture.width, height: picture.height, points: picture.sky.map { SIMD4(repeating: Float($0)) }).sized(width, height)
        let network = OwnWorldField(width: across, height: down, points: (0..<count).map { point in
            SIMD4(share(.tree, point) + share(.ground, point) + share(.front, point), share(.sky, point), share(.tree, point),
                  share(.front, point) + share(.other, point))
        }).sized(width, height)
        kinds = OwnWorldField(width: width, height: height, points: zip(sky.points, network.points).map { SIMD4($0.x, $1.y, $1.z, $1.w) })
        near = Self.near(network.map { SIMD4(repeating: $0.x) }.blurred(1.5), sky: sky)
    }

    /// What goes down to the lower edge, without its small holes.
    private static func near(_ floor: OwnWorldField, sky: OwnWorldField) -> [Bool] {
        let width = floor.width, height = floor.height
        let all = OwnWorldPieces(floor.points.indices.map { floor.points[$0].x > 0.5 && sky.points[$0].x < 0.5 }, width: width, height: height)
        let large = all.pieces.map { $0 >= 0 && all.lowest[$0] >= height - 2 && all.areas[$0] > 28 }
        let holes = OwnWorldPieces(large.map { !$0 }, width: width, height: height)
        return large.indices.map { large[$0] || holes.areas[holes.pieces[$0]] < 60 }
    }

    init(colours: OwnWorldField, kinds: OwnWorldField, near: [Bool]) { (self.colours, self.kinds, self.near) = (colours, kinds, near) }

    // MARK: Kept

    /// Eight bytes for every point.
    var data: Data {
        func byte(_ value: Float) -> UInt8 { UInt8((min(max(value.isFinite ? value : 0, 0), 1) * 255).rounded()) }
        return Data(near.indices.flatMap { point -> [UInt8] in
            let colour = colours.points[point], kind = kinds.points[point]
            return [byte(colour.x), byte(colour.y), byte(colour.z), byte(kind.x), byte(kind.y), byte(kind.z), byte(kind.w), near[point] ? 255 : 0]
        })
    }

    init?(_ data: Data) {
        let width = OwnWorldReveal.width, bytes = [UInt8](data), height = bytes.count / (8 * width)
        guard height > 7, bytes.count == 8 * width * height else { return nil }
        func part(_ first: Int) -> OwnWorldField {
            OwnWorldField(width: width, height: height, points: (0..<width * height).map { point in
                let at = 8 * point + first
                return SIMD4(Float(bytes[at]), Float(bytes[at + 1]), Float(bytes[at + 2]), Float(bytes[at + 3])) / 255
            })
        }
        var colours = part(0)
        for point in colours.points.indices { colours.points[point].w = 0 }
        (self.colours, kinds, near) = (colours, part(3), (0..<width * height).map { bytes[8 * $0 + 7] > 127 })
    }
}

/// The pieces of a mask: points that touch belong together.
struct OwnWorldPieces {
    /// Each point's piece, -1 outside the mask.
    private(set) var pieces: [Int]
    private(set) var areas: [Int] = []
    /// The lowest row each reaches.
    private(set) var lowest: [Int] = []

    init(_ mask: [Bool], width: Int, height: Int) {
        pieces = Array(repeating: -1, count: mask.count)
        var open: [Int] = []
        for start in mask.indices where mask[start] && pieces[start] < 0 {
            let piece = areas.count
            var area = 0, low = 0
            pieces[start] = piece
            open.append(start)
            while let point = open.popLast() {
                area += 1
                let row = point / width, column = point % width
                low = max(low, row)
                for down in max(row - 1, 0)...min(row + 1, height - 1) {
                    for across in max(column - 1, 0)...min(column + 1, width - 1) where mask[down * width + across] && pieces[down * width + across] < 0 {
                        pieces[down * width + across] = piece
                        open.append(down * width + across)
                    }
                }
            }
            areas.append(area)
            lowest.append(low)
        }
    }
}
#endif
