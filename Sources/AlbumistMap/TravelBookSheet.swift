import Foundation
import AlbumistCore

/// The double page as a map of the trip: Mercator, as Apple's flat pictures of the ground have it, so a picture of just this piece lies on
/// the paper point for point, and a trip over the date line stays in one piece.
public struct TravelBookSheet: Hashable, Sendable {
    /// The middle of the double page on the world map (0 ... 1 from the west and the north; past 1 beyond the date line).
    public let middleX: Double
    public let middleY: Double
    /// The book's points for the whole world's width.
    public let scale: Double

    public static let width = 2 * TravelBook.pageWidth
    public static let height = TravelBook.pageHeight
    /// The trip's places lie in this part of the page, where the camera looks: so wide and tall, its middle this far above the page's.
    static let room = (width: 322.0, height: 349.0, above: 88.0)
    /// So much country at least lies across that part (metres): a short trip comes nearer than one to a single place, so its places lie
    /// apart (Fuchs 24.12.2026: „weil die Punkte fest aufeinander liegen“). Nearer still, the app's heights (about 600 m a point) would
    /// show no land any more, and the dive to the film's first camera (`TripFlight.albumDistance`) would hardly come down.
    static let leastMetres = 6_000.0, onePlaceMetres = 14_000.0
    /// Places no farther apart than this are one point even from there (`TravelBookCountry.towns`).
    static let onePlaceReach = 800.0

    init(middleX: Double, middleY: Double, scale: Double) {
        (self.middleX, self.middleY, self.scale) = (middleX, middleY, scale)
    }

    public init?(places: [GeoCoordinate]) {
        guard let first = places.first else { return nil }
        let start = Self.world(first)
        let points = places.map { place -> (x: Double, y: Double) in
            let point = Self.world(place)
            return (start.x + (point.x - start.x + 1.5).truncatingRemainder(dividingBy: 1) - 0.5, point.y)
        }
        let west = points.map(\.x).min() ?? start.x, east = points.map(\.x).max() ?? start.x
        let north = points.map(\.y).min() ?? start.y, south = points.map(\.y).max() ?? start.y
        let metres = Self.metres(atY: (north + south) / 2), isOne = max(east - west, south - north) * metres < Self.onePlaceReach
        let least = (isOne ? Self.onePlaceMetres : Self.leastMetres) / metres
        let wanted = min(Self.room.width / max(east - west, least), Self.room.height / max(south - north, least))
        scale = max(wanted, Self.width)
        middleX = (west + east) / 2
        let y = (north + south) / 2 + Self.room.above / scale, half = Self.height / 2 / scale
        middleY = min(max(y, half), 1 - half)
    }

    /// A place on the world map: 0 ... 1 from the west, 0 ... 1 from the north (85 degrees at each end).
    static func world(_ place: GeoCoordinate) -> (x: Double, y: Double) {
        let latitude = min(max(place.latitude, -85), 85) * .pi / 180
        return (place.longitude / 360 + 0.5, 0.5 - log(tan(.pi / 4 + latitude / 2)) / (2 * .pi))
    }

    /// The world's width in metres along the parallel at `y`.
    static func metres(atY y: Double) -> Double {
        let latitude = 2 * atan(exp((0.5 - y) * 2 * .pi)) - .pi / 2
        return 2 * .pi * GeoMath.earthRadiusMeters * cos(latitude)
    }

    /// Where `place` lies on the double page.
    public func point(_ place: GeoCoordinate) -> (x: Double, z: Double) {
        let at = Self.world(place), aside = (at.x - middleX + 1.5).truncatingRemainder(dividingBy: 1)
        return (((aside < 0 ? aside + 1 : aside) - 0.5) * scale, (at.y - middleY) * scale)
    }

    public func place(x: Double, z: Double) -> GeoCoordinate {
        let at = (x: middleX + x / scale, y: middleY + z / scale)
        var longitude = (at.x - at.x.rounded(.down)) * 360 - 180
        if longitude < -180 { longitude += 360 }
        return GeoCoordinate(latitude: (2 * atan(exp((0.5 - at.y) * 2 * .pi)) - .pi / 2) * 180 / .pi, longitude: longitude)
    }

    /// Metres for one of the book's points at `z`.
    public func metresPerPoint(z: Double) -> Double { Self.metres(atY: middleY + z / scale) / scale }

    /// A piece of the world map: its corner in the north west and its size (0 ... 1 for the whole world).
    public struct Piece: Hashable, Sendable {
        public var x: Double, y: Double, width: Double, height: Double
    }

    /// A piece of the page around a point of it.
    public func piece(x: Double, z: Double, width: Double, height: Double) -> Piece {
        Piece(x: middleX + (x - width / 2) / scale, y: middleY + (z - height / 2) / scale, width: width / scale, height: height / scale)
    }
}
