import Foundation
import AlbumistCore

/// The line of the trip film (`TripFlight`): one leg from each stop to the next (from home first and back home last,
/// when the film starts there), each along its great circle as `FlightPath` flies it, as points for the map's line.
///
/// MapKit draws a line up to a share of its length on the map (`MKPolylineRenderer.strokeEnd`), measured on its flat
/// map (Mercator); `drawnShare(along:)` turns the share of the way into that share, so the drawn end is exactly at the
/// point the film means.
public struct FilmRoute: Hashable, Sendable {
    public struct Leg: Hashable, Sendable {
        public var from: GeoCoordinate
        public var to: GeoCoordinate
        /// Points on the great circle from `from` to `to`, longitudes kept continuous across the date line.
        public var points: [GeoCoordinate]
        /// Each point's share of the drawn length (0 for the first, 1 for the last).
        public var drawnShares: [Double]

        /// The point `along` (0 ... 1) of the way.
        public func point(along: Double) -> GeoCoordinate {
            let (index, fraction) = Self.place(along, count: points.count)
            let a = points[index], b = points[min(index + 1, points.count - 1)]
            let coordinate = GeoCoordinate(latitude: a.latitude + (b.latitude - a.latitude) * fraction,
                                           longitude: a.longitude + (b.longitude - a.longitude) * fraction)
            return GeoCoordinate(latitude: coordinate.latitude, longitude: MapHome.normalizedLongitude(coordinate.longitude))
        }

        /// The share of the drawn length up to the point `along` of the way.
        public func drawnShare(along: Double) -> Double {
            guard along > 0 else { return 0 }
            guard along < 1 else { return 1 }
            let (index, fraction) = Self.place(along, count: points.count)
            let a = drawnShares[index], b = drawnShares[min(index + 1, drawnShares.count - 1)]
            return a + (b - a) * fraction
        }

        /// The points lie at even shares of the way.
        private static func place(_ along: Double, count: Int) -> (index: Int, fraction: Double) {
            let t = min(max(along, 0), 1) * Double(count - 1)
            let index = min(Int(t), count - 2)
            return (index, t - Double(index))
        }
    }

    public var legs: [Leg]

    /// Points per leg: enough that the line between them is the great circle to the eye, also across an ocean.
    static let pointsPerLeg = 65

    public init(_ stops: [GeoCoordinate]) {
        legs = zip(stops, stops.dropFirst()).map { Self.leg(from: $0, to: $1) }
    }

    static func leg(from: GeoCoordinate, to: GeoCoordinate) -> Leg {
        let path = FlightPath(from: from, width: 1, to: to, width: 1, rho: 1)
        var points: [GeoCoordinate] = []
        var previousLongitude = from.longitude
        for index in 0..<pointsPerLeg {
            let point = path.point(along: Double(index) / Double(pointsPerLeg - 1))
            // Keeps the longitudes continuous: a leg over the date line runs on to 181°, not back round the world.
            var longitude = point.longitude
            while longitude - previousLongitude > 180 { longitude -= 360 }
            while longitude - previousLongitude < -180 { longitude += 360 }
            previousLongitude = longitude
            points.append(GeoCoordinate(latitude: point.latitude, longitude: longitude))
        }
        var lengths = [0.0]
        for (a, b) in zip(points, points.dropFirst()) {
            let (ax, ay) = mercator(a), (bx, by) = mercator(b)
            lengths.append(lengths[lengths.count - 1] + ((bx - ax) * (bx - ax) + (by - ay) * (by - ay)).squareRoot())
        }
        let total = lengths[lengths.count - 1]
        let shares = total > 0 ? lengths.map { $0 / total } : points.indices.map { Double($0) / Double(points.count - 1) }
        return Leg(from: from, to: to, points: points, drawnShares: shares)
    }

    /// The point on the flat map MapKit draws on (Mercator, in units of the world's width).
    static func mercator(_ point: GeoCoordinate) -> (x: Double, y: Double) {
        let latitude = min(max(point.latitude, -85), 85) * .pi / 180
        return (point.longitude / 360, -log(tan(.pi / 4 + latitude / 2)) / (2 * .pi))
    }
}
