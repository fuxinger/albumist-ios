import Foundation
import AlbumistCore

/// The globe on the passport's overview (E30-109): the half of the earth with the visited countries, as seen from far away.
public struct PassportGlobe: Sendable {
    /// Seen from above this place.
    public let middle: GeoCoordinate
    public let radius: Double

    public init(middle: GeoCoordinate, radius: Double) {
        self.middle = middle
        self.radius = radius
    }

    /// Turned to where most of these lands lie; never to a pole, where nobody knows the way around.
    public init(over places: [GeoCoordinate], radius: Double) {
        let sum = places.reduce(SIMD3<Double>.zero) { $0 + Self.vector($1) }
        // Lands all around the earth have no middle: Europe and Africa then.
        let clear = !places.isEmpty && (sum * sum).sum().squareRoot() > 0.15 * Double(places.count)
        let middle = clear ? Self.place(sum) : GeoCoordinate(latitude: 25, longitude: 12)
        self.init(middle: GeoCoordinate(latitude: min(38, max(-30, middle.latitude)), longitude: middle.longitude), radius: radius)
    }

    /// A place as a direction from the middle of the earth.
    private static func vector(_ place: GeoCoordinate) -> SIMD3<Double> {
        let latitude = place.latitude * .pi / 180, longitude = place.longitude * .pi / 180
        return SIMD3(cos(latitude) * cos(longitude), cos(latitude) * sin(longitude), sin(latitude))
    }

    private static func place(_ direction: SIMD3<Double>) -> GeoCoordinate {
        GeoCoordinate(latitude: atan2(direction.z, hypot(direction.x, direction.y)) * 180 / .pi, longitude: atan2(direction.y, direction.x) * 180 / .pi)
    }

    /// A place, from the middle of the globe; behind the edge it is moved to the edge.
    public func point(_ place: GeoCoordinate) -> (point: NaturalEarthProjection.Point, isInFront: Bool) {
        let latitude = place.latitude * .pi / 180, away = (place.longitude - middle.longitude) * .pi / 180
        let tilt = middle.latitude * .pi / 180
        let x = cos(latitude) * sin(away), y = cos(tilt) * sin(latitude) - sin(tilt) * cos(latitude) * cos(away)
        let front = sin(tilt) * sin(latitude) + cos(tilt) * cos(latitude) * cos(away)
        guard front < 0 else { return (.init(x: radius * x, y: -radius * y), true) }
        let edge = max(1e-9, hypot(x, y))
        return (.init(x: radius * x / edge, y: -radius * y / edge), false)
    }

    /// The land in front, points closer than half a point left out.
    public func rings(_ rings: [[GeoCoordinate]]) -> [[NaturalEarthProjection.Point]] {
        rings.compactMap { ring in
            var kept: [NaturalEarthProjection.Point] = [], seen = false
            for place in ring {
                let (point, isInFront) = point(place)
                seen = seen || isInFront
                if let last = kept.last, hypot(point.x - last.x, point.y - last.y) < 0.5 { continue }
                kept.append(point)
            }
            return seen && kept.count >= 3 ? kept : nil
        }
    }

    /// Meridians and parallels every 20 degrees, in front.
    public var graticule: [[NaturalEarthProjection.Point]] {
        let meridians = stride(from: -180.0, to: 180, by: 20).map { longitude in
            stride(from: -80.0, through: 80, by: 5).map { GeoCoordinate(latitude: $0, longitude: longitude) }
        }
        let parallels = stride(from: -60.0, through: 60, by: 20).map { latitude in
            stride(from: -180.0, through: 180, by: 5).map { GeoCoordinate(latitude: latitude, longitude: $0) }
        }
        return (meridians + parallels).flatMap { line in
            line.map(point).split { !$0.isInFront }.filter { $0.count > 1 }.map { $0.map(\.point) }
        }
    }

    /// The shortest way over the earth between two places, as far as it lies in front.
    public func arc(from start: GeoCoordinate, to end: GeoCoordinate) -> [NaturalEarthProjection.Point] {
        let a = Self.vector(start), b = Self.vector(end), angle = acos(min(1, max(-1, (a * b).sum())))
        // The same place, or its opposite on the earth: no one shortest way.
        guard angle > 1e-6, angle < .pi - 1e-3 else { return [] }
        let steps = max(2, Int((angle * 180 / .pi / 4).rounded(.up)))
        let line = (0...steps).map { step -> (point: NaturalEarthProjection.Point, isInFront: Bool) in
            let part = Double(step) / Double(steps), first = sin((1 - part) * angle) / sin(angle), second = sin(part * angle) / sin(angle)
            return point(Self.place(first * a + second * b))
        }
        let front = line.split { !$0.isInFront }.max { $0.count < $1.count } ?? []
        return front.count > 1 ? front.map(\.point) : []
    }

    /// The first of these points that stand clear of each other and of `other`: small photos on the globe never cover one another.
    public static func apart(_ points: [(id: String, point: NaturalEarthProjection.Point)], from other: NaturalEarthProjection.Point?, by gap: Double,
                             atMost count: Int, where fits: (NaturalEarthProjection.Point) -> Bool) -> [String] {
        var kept: [(id: String, point: NaturalEarthProjection.Point)] = []
        for next in points where kept.count < count && fits(next.point) {
            if let other, hypot(next.point.x - other.x, next.point.y - other.y) < gap * 0.7 { continue }
            if kept.allSatisfy({ hypot($0.point.x - next.point.x, $0.point.y - next.point.y) >= gap }) { kept.append(next) }
        }
        return kept.map(\.id)
    }
}
