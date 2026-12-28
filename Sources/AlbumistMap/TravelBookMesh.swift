import Foundation

/// A corner of a thing in the album, as the graphics chip reads it: its place and the picture's u, its normal and the picture's v.
public struct TravelBookCorner: Hashable, Sendable {
    public var place: SIMD4<Float>
    public var normal: SIMD4<Float>

    init(_ place: SIMD3<Float>, _ normal: SIMD3<Float>, u: Float = 0, v: Float = 0) {
        self.place = SIMD4(place, u)
        self.normal = SIMD4(normal, v)
    }
}

/// The few shapes everything in the album is made of, each once; `TravelBookItem` says where and how big.
public struct TravelBookMesh: Sendable {
    public enum Shape: Int, CaseIterable, Hashable, Sendable {
        /// A cube one point wide around its middle.
        case box
        /// Four sides to a point: a house's roof, one point wide and tall, standing on 0.
        case roof
        /// A ball two points wide around its middle.
        case ball
        /// A tree of the north: a cone, two points wide and tall, standing on 0.
        case cone
        /// A flat picture facing the reader, one point wide and tall around its middle.
        case picture
        /// A small picture that can bend: lying, one point wide and deep.
        case card
        /// The table: lying, one point wide and deep.
        case ground
    }

    public private(set) var corners: [TravelBookCorner] = []
    public private(set) var indices: [UInt16] = []

    public init(_ shape: Shape) {
        switch shape {
        case .box: box()
        case .roof: round(4, [Ring(0.72, 0, up: 0.55), Ring(0, 1, up: 0.55)], flat: true)
        case .ball: ball()
        case .cone: round(9, [Ring(1, 0, up: 0.4), Ring(0.62, 0.8, up: 0.4), Ring(0.8, 0.7, up: 0.4), Ring(0, 2, up: 0.4)], flat: false)
        case .picture: grid(1) { SIMD3($0 - 0.5, 0.5 - $1, 0) } normal: { [0, 0, 1] }
        case .card: grid(6) { SIMD3($0 - 0.5, 0, $1 - 0.5) } normal: { [0, 1, 0] }
        case .ground: grid(1) { SIMD3($0 - 0.5, 0, $1 - 0.5) } normal: { [0, 1, 0] }
        }
    }

    private mutating func box() {
        let sides: [[SIMD3<Float>]] = [
            [[0, 0, 1], [1, 0, 0], [0, 1, 0]], [[0, 0, -1], [-1, 0, 0], [0, 1, 0]], [[1, 0, 0], [0, 0, -1], [0, 1, 0]],
            [[-1, 0, 0], [0, 0, 1], [0, 1, 0]], [[0, 1, 0], [1, 0, 0], [0, 0, -1]], [[0, -1, 0], [1, 0, 0], [0, 0, 1]],
        ]
        for side in sides {
            let out = side[0], right = side[1], up = side[2]
            let first = UInt16(corners.count)
            for (u, v) in [(Float(0), Float(1)), (1, 1), (1, 0), (0, 0)] {
                corners.append(TravelBookCorner(out * 0.5 + right * (u - 0.5) + up * (0.5 - v), out, u: u, v: v))
            }
            indices += [first, first + 1, first + 2, first, first + 2, first + 3]
        }
    }

    private struct Ring {
        var radius: Float, height: Float
        /// How far its corners' normal looks up.
        var up: Float

        init(_ radius: Float, _ height: Float, up: Float) { (self.radius, self.height, self.up) = (radius, height, up) }
    }

    /// Rings of `pieces` corners one over the other.
    private mutating func round(_ pieces: Int, _ rings: [Ring], flat: Bool) {
        func point(_ piece: Double, _ ring: Ring) -> SIMD3<Float> {
            let angle = (piece + (flat ? 0.5 : 0)) / Double(pieces) * 2 * .pi
            return SIMD3(ring.radius * Float(sin(angle)), ring.height, ring.radius * Float(cos(angle)))
        }
        for (low, high) in zip(rings, rings.dropFirst()) where low.radius > 0 {
            for piece in 0..<pieces {
                let middle = (Double(piece) + 1) / Double(pieces) * 2 * .pi, first = UInt16(corners.count)
                for (at, ring) in [(piece, low), (piece + 1, low), (piece + 1, high), (piece, high)] {
                    let angle = flat ? middle : Double(at) / Double(pieces) * 2 * .pi, side = Float((1 - Double(ring.up * ring.up)).squareRoot())
                    corners.append(TravelBookCorner(point(Double(at), ring), [side * Float(sin(angle)), ring.up, side * Float(cos(angle))]))
                }
                indices += [first, first + 1, first + 2, first, first + 2, first + 3]
            }
        }
    }

    private mutating func ball() {
        let around = 14, down = 9
        for ring in 0...down {
            for piece in 0...around {
                let fall = Double(ring) / Double(down) * .pi, angle = Double(piece) / Double(around) * 2 * .pi
                let out = SIMD3(Float(sin(fall) * sin(angle)), Float(cos(fall)), Float(sin(fall) * cos(angle)))
                corners.append(TravelBookCorner(out, out))
            }
        }
        for ring in 0..<down {
            for piece in 0..<around {
                let first = UInt16(ring * (around + 1) + piece), under = first + UInt16(around + 1)
                indices += [first, under, under + 1, first, under + 1, first + 1]
            }
        }
    }

    private mutating func grid(_ columns: Int, _ point: (Float, Float) -> SIMD3<Float>, normal: () -> SIMD3<Float>) {
        for column in 0...columns {
            for row in 0...1 {
                let u = Float(column) / Float(columns), v = Float(row)
                corners.append(TravelBookCorner(point(u, v), normal(), u: u, v: v))
            }
        }
        for column in 0..<columns {
            let first = UInt16(2 * column)
            indices += [first, first + 1, first + 3, first, first + 3, first + 2]
        }
    }

    /// The corners of a turning leaf (`TravelBook.Leaf`), front and back the same ones: from the spine to the edge, above and below.
    public static func leaf(_ leaf: TravelBook.Leaf) -> [TravelBookCorner] {
        let curve = leaf.curve, half = Float(TravelBook.pageHeight / 2)
        return curve.indices.flatMap { index -> [TravelBookCorner] in
            let before = curve[max(index - 1, 0)], after = curve[min(index + 1, curve.count - 1)]
            let length = max(hypotf(after.x - before.x, after.y - before.y), 0.001), point = curve[index]
            let normal = SIMD3(-(after.y - before.y) / length, (after.x - before.x) / length, 0)
            let u = Float(index) / Float(curve.count - 1)
            return [TravelBookCorner([point.x, point.y + point.z, -half], normal, u: u, v: 0), TravelBookCorner([point.x, point.y, half], normal, u: u, v: 1)]
        }
    }

    /// The country's grid (`TravelBookRelief.foldColumns` by `foldRows`): its corners are worked out by the shader, by their number.
    public static let landIndices: [UInt32] = (0..<TravelBookRelief.foldRows - 1).flatMap { row -> [UInt32] in
        (0..<TravelBookRelief.foldColumns - 1).flatMap { column -> [UInt32] in
            let a = UInt32(row * TravelBookRelief.foldColumns + column), b = a + UInt32(TravelBookRelief.foldColumns)
            return [a, b, b + 1, a, b + 1, a + 1]
        }
    }

    public static let leafIndices: [UInt16] = (0..<TravelBook.leafPieces).flatMap { piece -> [UInt16] in
        let first = UInt16(2 * piece)
        return [first, first + 1, first + 3, first, first + 3, first + 2]
    }
}

/// One thing in the album: where it stands, its colour, and how it looks (`TravelBookShader`).
public struct TravelBookItem: Hashable, Sendable {
    /// What a thing is made of; the shader knows it by this number.
    public enum Material: Int, Sendable {
        case paper, table, linen, cover, edges, page, print, letter, card, living, big, evening, glow, back
    }

    public var place: TravelBookMatrix
    /// Its colour on linear light, and in w how much it shines by itself.
    public var colour: SIMD4<Float>
    /// Its material, how rough it is, and two numbers the material knows.
    public var look: SIMD4<Float>
    /// The part of its picture: left, top, width, height (0 ... 1).
    public var part: SIMD4<Float>

    init(_ place: TravelBookMatrix, _ material: Material, colour: SIMD3<Float> = [1, 1, 1], shines: Float = 0, rough: Float = 0.85,
         first: Float = 0, second: Float = 0, part: SIMD4<Float> = [0, 0, 1, 1]) {
        self.place = place
        self.colour = SIMD4(colour, shines)
        look = [Float(material.rawValue), rough, first, second]
        self.part = part
    }
}

/// Which picture a draw reads.
public enum TravelBookPicture: Hashable, Sendable {
    /// The front (right) and the back (left) of leaf `index`.
    case front(Int)
    case back(Int)
    /// The photo `print` of such a page while it lives.
    case living(leaf: Int, back: Bool, print: Int)
    /// The trip's photos that stand in the country, and the letters of its name.
    case prints
    case letters
    /// The many small photos of the ending, one of its big ones, the evening photo, and one that comes back.
    case cards
    case big(Int)
    case evening
    case returned(Int)
}

/// Some things of one shape and one picture, drawn at once.
public struct TravelBookDraw: Hashable, Sendable {
    public enum Form: Hashable, Sendable {
        case shape(TravelBookMesh.Shape)
        /// The leaf `index`, seen from its front or its back (`TravelBookFrame.leaves`).
        case leaf(Int, back: Bool)
    }

    /// How a draw is laid over the picture so far.
    public enum Paint: CaseIterable, Hashable, Sendable {
        /// Things of the album, lit; letters, whose edges the picture itself has; photos that shine by themselves.
        case solid, letters, shown
        /// A photo that lives, over its still one on the page; and what lies over everything, wherever that is.
        case living, over
    }

    public var paint: Paint {
        switch items.first.flatMap({ TravelBookItem.Material(rawValue: Int($0.look.x)) }) {
        case .letter: .letters
        case .big, .evening: .shown
        case .living: .living
        case .glow, .back: .over
        default: .solid
        }
    }

    public var form: Form
    public var picture: TravelBookPicture?
    public var items: [TravelBookItem]
    public var casts: Bool

    init(_ form: Form, _ items: [TravelBookItem], picture: TravelBookPicture? = nil, casts: Bool = true) {
        self.form = form
        self.items = items
        self.picture = picture
        self.casts = casts
    }
}
