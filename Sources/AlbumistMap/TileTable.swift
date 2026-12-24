import Foundation

/// The table „Auf dem Tisch“ under the start page's tiles "Weltkugel" and "Reisepass" (A197, Fuchs 24.12.2026: „So bauen“, E30-145): one
/// drawn table for both, cut where the tiles part. Its pictures lie in the app without the user's things; where the app puts these is
/// said here, in the units of a picture (179 by 176, wide 370 by 176), as the drawing measured it (`masse.json` of the draft).
public enum TileTable {
    public typealias Point = EarthView.Point

    public struct Size: Hashable, Sendable {
        public var width: Double
        public var height: Double

        public init(width: Double, height: Double) {
            self.width = width
            self.height = height
        }
    }

    /// `wide`: one tile across the page, at the largest text sizes and for the passport without the globe.
    public enum Picture: String, Sendable, CaseIterable {
        case globe, globeWide, pass, passWide

        public init(globe: Bool, wide: Bool) { self = globe ? (wide ? .globeWide : .globe) : wide ? .passWide : .pass }

        public var isWide: Bool { self == .globeWide || self == .passWide }
        public var size: Size { Size(width: isWide ? 370 : 179, height: 176) }

        /// The prints on the table that this picture shows, the first of the newest trip. The first of the narrow pictures lies over the
        /// cut: both tiles show their part of the same photo.
        public var prints: [Print] {
            switch self {
            case .globe: [Print(landscape: true, 131.69, 119.31, 236.57, 104.18, 251.8, 167.36, 143.82, 183.42)]
            case .globeWide: [Print(landscape: true, 241.31, 89.58, 346.42, 103.01, 339.03, 166.3, 230.79, 152.04),
                              Print(landscape: false, 12.75, 83.09, 79.53, 71.8, 95.62, 147.23, 26.46, 159.37)]
            case .pass: [Print(landscape: true, -59.31, 119.31, 45.57, 104.18, 60.8, 167.36, -47.18, 183.42),
                         Print(landscape: false, 104.92, 49.15, 170.4, 62.92, 152.04, 136.72, 84.33, 121.94)]
            case .passWide: [Print(landscape: true, 18.92, 105.46, 123.92, 90.52, 135.65, 152.86, 27.54, 168.71),
                             Print(landscape: false, 218.81, 53.75, 283.93, 67.58, 262.71, 141.74, 195.4, 126.89),
                             Print(landscape: false, 273.63, 82.65, 340.18, 75.07, 359.42, 151.86, 290.44, 160.02)]
            }
        }
    }

    /// The globe's middle and radius on its picture: measured 62.85, and a little more, so that nothing of the drawn white one shows.
    public static func globe(wide: Bool) -> (middle: Point, radius: Double) { (Point(x: wide ? 176.76 : 86.6, y: 70.17), 63.25) }

    /// The passport's cover, and the part of the sheet that looks out over it where the newest stamp stands.
    public static func cover(wide: Bool) -> TileQuad {
        wide ? TileQuad(132.55, 58.47, 221.69, 48.24, 239.94, 153.81, 146.19, 164.9) : TileQuad(34.52, 58.47, 123.39, 48.24, 146.47, 153.81, 53.03, 164.9)
    }

    public static func stampField(wide: Bool) -> TileQuad {
        wide ? TileQuad(142.68, 30.07, 209.79, 25.46, 212.61, 50.59, 144.84, 55.3) : TileQuad(43.52, 30.07, 110.42, 25.46, 114.12, 50.59, 46.57, 55.3)
    }

    // MARK: A photo

    public struct Print: Hashable, Sendable {
        /// The shape of the photo on its paper: wider than high, or higher than wide.
        public var isLandscape: Bool
        public var quad: TileQuad

        init(landscape isLandscape: Bool, _ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double, _ x3: Double, _ y3: Double) {
            self.isLandscape = isLandscape
            quad = TileQuad(x0, y0, x1, y1, x2, y2, x3, y3)
        }

        public var size: Size { isLandscape ? Size(width: 107, height: 77) : Size(width: 69, height: 95) }
    }

    /// The most prints there are: two on the wide globe's picture and three on the wide passport's, under one another.
    public static let mostPrints = 5

    /// Which photos lie on the table: the photo of each of the newest trips, a trip once; with fewer trips than prints the next photos of
    /// the same ones, in turn. `trips`: newest first, of each its photos, best first (`SuggestionCovers`: without those the user took out,
    /// never a document). Fewer than `count` when there are no more: the other prints stay empty paper.
    public static func photos<ID: Hashable>(of trips: [[ID]], count: Int) -> [ID] {
        var chosen: [ID] = [], seen = Set<ID>(), waiting = trips.map { $0[...] }
        while chosen.count < count, waiting.contains(where: { !$0.isEmpty }) {
            for trip in waiting.indices where chosen.count < count {
                // One photo can belong to two trips: it lies there once.
                while let next = waiting[trip].popFirst() {
                    guard seen.insert(next).inserted else { continue }
                    chosen.append(next)
                    break
                }
            }
        }
        return chosen
    }

    // MARK: The stamp

    /// The stamp on the sheet that looks out of the passport, in the units of the sheet: the passport covers about the lowest 2, so the
    /// stamp stands a little higher than the field's middle. Turned with the page's own unevenness.
    public enum Stamp {
        public static let field = Size(width: 74, height: 29)
        public static let size = Size(width: 52, height: 23)
        public static let middle = Point(x: 37, y: 14)
        public static let degrees = -3.0
    }
}

/// Four corners in a picture, clockwise from the upper left one, and how a flat picture is laid onto them.
public struct TileQuad: Hashable, Sendable {
    public typealias Point = EarthView.Point

    /// Upper left, upper right, lower right, lower left.
    public var corners: [Point]

    init(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double, _ x3: Double, _ y3: Double) {
        corners = [Point(x: x0, y: y0), Point(x: x1, y: y1), Point(x: x2, y: y2), Point(x: x3, y: y3)]
    }

    public func scaled(by scale: Double) -> TileQuad {
        var scaled = self
        scaled.corners = corners.map { Point(x: $0.x * scale, y: $0.y * scale) }
        return scaled
    }

    /// The perspective way of a point: `x' = (a x + c y + e) / w`, `y' = (b x + d y + f) / w`, `w = g x + h y + 1`.
    public struct Way: Hashable, Sendable {
        public var a, b, c, d, e, f, g, h: Double

        public func point(_ x: Double, _ y: Double) -> Point {
            let w = g * x + h * y + 1
            return Point(x: (a * x + c * y + e) / w, y: (b * x + d * y + f) / w)
        }
    }

    /// Lays a flat picture of this size onto the corners, its upper left corner onto the first.
    public func way(from size: TileTable.Size) -> Way {
        let (p, q, r, s) = (corners[0], corners[1], corners[2], corners[3])
        let (dx1, dx2, sx) = (q.x - r.x, s.x - r.x, p.x - q.x + r.x - s.x), (dy1, dy2, sy) = (q.y - r.y, s.y - r.y, p.y - q.y + r.y - s.y)
        let whole = dx1 * dy2 - dx2 * dy1, g = (sx * dy2 - dx2 * sy) / whole, h = (dx1 * sy - sx * dy1) / whole
        return Way(a: (q.x - p.x + g * q.x) / size.width, b: (q.y - p.y + g * q.y) / size.width, c: (s.x - p.x + h * s.x) / size.height,
                   d: (s.y - p.y + h * s.y) / size.height, e: p.x, f: p.y, g: g / size.width, h: h / size.height)
    }

    /// How a flat thing `proportion` times as high as wide comes to lie here by turning alone: where the book of the passport's moment
    /// lands (`PassportMomentView`). `back`: tipped away from the eye; `turn`: turned on the table; both in degrees.
    public struct Lying: Hashable, Sendable {
        public var middle: Point
        public var width: Double
        public var height: Double
        public var back: Double
        public var turn: Double
    }

    public func lying(proportion: Double) -> Lying {
        let (p, q, r, s) = (corners[0], corners[1], corners[2], corners[3])
        let width = (p.distance(to: q) + s.distance(to: r)) / 2, height = (p.distance(to: s) + q.distance(to: r)) / 2
        let along = atan2(q.y - p.y + r.y - s.y, q.x - p.x + r.x - s.x), down = atan2(p.x - s.x + q.x - r.x, s.y - p.y + r.y - q.y)
        return Lying(middle: Point(x: corners.map(\.x).reduce(0, +) / 4, y: corners.map(\.y).reduce(0, +) / 4), width: width, height: height,
                     back: acos(min(1, height / (width * proportion))) * 180 / .pi, turn: (along + down) / 2 * 180 / .pi)
    }
}
