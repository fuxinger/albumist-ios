import Foundation

/// The passport's world map as the draft drew it (E30-109): the Natural Earth projection (Tom Patterson, 2008; its formula by
/// Šavrič, Jenny, Patterson and others, 2011), turned by ten degrees so that no large land is cut at the edge, fitted into a box.
/// The land is Albumist's own offline map; no picture of an online map is in it.
public struct NaturalEarthProjection: Sendable, Equatable {
    /// A point on the page, from the top left of the box.
    public struct Point: Sendable, Equatable {
        public var x: Double
        public var y: Double

        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }
    }

    public let width: Double
    public let height: Double
    /// Points on the page per unit of the formula, and where its origin lies on the page.
    private let scale: Double
    private let originX: Double
    private let originY: Double

    /// The land shown reaches from Cape Horn to the north of Greenland; Antarctica is left out.
    static let south = -56.0, north = 83.7
    /// The meridian in the middle of the map.
    static let middle = 10.0

    /// The whole world, one point off the edges, in the middle of a box.
    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
        let top = Self.vertical(Self.north), bottom = Self.vertical(Self.south)
        scale = max(0.01, min((width - 2) / (2 * Self.horizontal(180, latitude: 0)), (height - 2) / (top - bottom)))
        originX = width / 2
        originY = height / 2 + scale * (top + bottom) / 2
    }

    /// Where a place lies. `near`: of a place on the edge of the map (the Bering Strait), the side on which this longitude lies, so
    /// a coast is never drawn across the whole map.
    public func point(_ place: GeoCoordinate, near: Double? = nil) -> Point {
        var turned = Self.turned(place.longitude)
        if let near {
            let side = Self.turned(near)
            if turned - side > 180 { turned -= 360 } else if side - turned > 180 { turned += 360 }
        }
        return Point(x: originX + scale * Self.horizontal(turned, latitude: place.latitude),
                     y: originY - scale * Self.vertical(place.latitude))
    }

    /// The place at a point; nil beside the world.
    public func place(at point: Point) -> GeoCoordinate? {
        let target = (originY - point.y) / scale
        var angle = target
        for _ in 0..<24 {
            let square = angle * angle, fourth = square * square
            let value = angle * (1.007226 + square * (0.015085 + fourth * (-0.044475 + 0.028874 * square - 0.005916 * fourth)))
            let slope = 1.007226 + square * (3 * 0.015085 + fourth * (-7 * 0.044475 + 9 * 0.028874 * square - 11 * 0.005916 * fourth))
            let step = (value - target) / slope
            angle -= step
            if abs(step) < 1e-9 { break }
        }
        let latitude = angle * 180 / .pi
        guard abs(latitude) <= 90 else { return nil }
        let turned = (point.x - originX) / scale / Self.horizontal(1, latitude: latitude)
        guard abs(turned) <= 180 else { return nil }
        var longitude = turned + Self.middle
        if longitude > 180 { longitude -= 360 }
        return GeoCoordinate(latitude: latitude, longitude: longitude)
    }

    /// Degrees of longitude under one point of the page at the equator, for a finger's slack.
    public var degreesPerPoint: Double { 1 / (scale * Self.horizontal(1, latitude: 0)) }

    /// The outline of a land: every ring in one piece, on the side of the map where most of it lies.
    public func rings(_ rings: [[GeoCoordinate]]) -> [[Point]] {
        rings.map { ring in
            let middle = ring.reduce(0) { $0 + $1.longitude } / Double(max(1, ring.count))
            return ring.map { point($0, near: middle) }
        }
    }

    /// Meridians and parallels every 30 degrees.
    public var graticule: [[Point]] {
        let meridians = stride(from: -180.0, through: 180, by: 30).map { turned in
            stride(from: Self.south, through: Self.north, by: 3).map { latitude in
                Point(x: originX + scale * Self.horizontal(turned, latitude: latitude), y: originY - scale * Self.vertical(latitude))
            }
        }
        let parallels = [-30.0, 0, 30, 60].map { latitude in
            [-180.0, 180].map { Point(x: originX + scale * Self.horizontal($0, latitude: latitude), y: originY - scale * Self.vertical(latitude)) }
        }
        return meridians + parallels
    }

    /// Degrees from the middle meridian, −180 to 180.
    private static func turned(_ longitude: Double) -> Double {
        var turned = longitude - middle
        if turned < -180 { turned += 360 }
        if turned > 180 { turned -= 360 }
        return turned
    }

    private static func horizontal(_ turned: Double, latitude: Double) -> Double {
        let square = pow(latitude * .pi / 180, 2), fourth = square * square
        return turned * .pi / 180 * (0.8707 - 0.131979 * square + fourth * (-0.013791 + fourth * (0.003971 * square - 0.001529 * fourth)))
    }

    private static func vertical(_ latitude: Double) -> Double {
        let angle = latitude * .pi / 180, square = angle * angle, fourth = square * square
        return angle * (1.007226 + square * (0.015085 + fourth * (-0.044475 + 0.028874 * square - 0.005916 * fourth)))
    }
}
