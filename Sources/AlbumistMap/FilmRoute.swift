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
        /// The big trip (film review 4.12.2026, probe 5): the places the trip passed between `from` and `to` that the film
        /// neither lands at nor passes with a postcard, in the trip's order; the leg runs through each of them (each one of
        /// its points, the points evenly along the way between two of them), so the line shows the whole trip. Empty for a
        /// straight leg.
        public var vias: [GeoCoordinate] = []
        /// The share of the way (`point(along:)`) at each of `vias`.
        public var viaShares: [Double] = []
        /// The share of the way at each place of the trip the leg passes without a stop, in the trip's order: a small dot each, and only they
        /// count as „Orte“. `vias` are these places, unless the leg runs through other points as well: the photos taken on the way
        /// (`FilmJourney.routeWaypoints`) lead the line, but they are no places (a trip to 3 places said „33 Orte“, 23.12.2026).
        public var placeShares: [Double] = []
        /// The way on the ground in metres, along its points.
        public var length: Double = 0
        /// The road the leg runs along, if the film has one (`FilmRoad`): then `points` are some of its points, for what looks at the
        /// leg as a whole, and the line itself (`line(along:)`) lies right on it.
        public var road: FilmRoad?

        /// Whether it runs straight from `from` to `to`: through no other place and along no road.
        public var isStraight: Bool { vias.isEmpty && road == nil }

        /// What else of it than its ends a picture of the whole trip has to show: the places it runs through, and the bends of its road.
        var spread: [GeoCoordinate] {
            vias + (road.map { road in stride(from: 1.0 / 32, to: 1, by: 1.0 / 32).map { road.point($0) } } ?? [])
        }

        /// The way in metres as the film counts it (the light's run, `TripFlight.runShares`) and tells it (the words in a flight,
        /// `TripFlight.legMeters(from:)`): along its road, where the film has one (Fuchs 22.12.2026), else along its points through
        /// `vias`, without places between them straight from `from` to `to` (their great circle, as main).
        public var way: Double { isStraight ? GeoMath.distance(from, to) : length }

        /// The places it passes (`placeShares`) that the line has reached when it is drawn up to `tip` (a share of the way, as
        /// `FilmFrame.lineTips`): the light line over the map shows a small dot at each, as the paper does
        /// (`FilmPaperRoute.viasReached(_:)`).
        public func placesReached(_ tip: Double) -> [Double] { placeShares.filter { $0 <= tip + 1e-9 } }

        /// The share of the way where the line passes nearest to `place`, from `share` on.
        func nearest(to place: GeoCoordinate, from share: Double = 0) -> Double {
            if let road { return road.nearest(to: place, from: share) }
            let last = points.count - 1, start = min(max(share, 0), 1) * Double(last), narrow = cos(place.latitude * .pi / 180)
            var best = (at: start, away: Double.infinity)
            for index in min(Int(start), last - 1)..<last {
                let a = points[index], b = points[index + 1]
                let x = remainder(a.longitude - place.longitude, 360) * narrow, y = a.latitude - place.latitude
                let east = (b.longitude - a.longitude) * narrow, north = b.latitude - a.latitude, length = east * east + north * north
                let from = max(start - Double(index), 0), along = length > 0 ? min(max(-(x * east + y * north) / length, from), 1) : from
                let away = hypot(x + east * along, y + north * along)
                if away < best.away { best = (Double(index) + along, away) }
            }
            return best.at / Double(last)
        }

        /// The point `along` (0 ... 1) of the way, its longitude in -180 ... 180 (for the map's markers).
        public func point(along: Double) -> GeoCoordinate {
            let coordinate = line(along: along)
            return GeoCoordinate(latitude: coordinate.latitude, longitude: MapHome.normalizedLongitude(coordinate.longitude))
        }

        /// The point `along` (0 ... 1) of the way on the line as the map draws it: its longitude continuous with the
        /// line's own points, beyond 180° across the date line.
        public func line(along: Double) -> GeoCoordinate {
            if let road { return road.line(along) }
            let (index, fraction) = Self.place(along, count: points.count)
            let a = points[index], b = points[min(index + 1, points.count - 1)]
            return GeoCoordinate(latitude: a.latitude + (b.latitude - a.latitude) * fraction,
                                 longitude: a.longitude + (b.longitude - a.longitude) * fraction)
        }

        /// The line from the share `from` to `to` of the way (in either order): its ends and the line's own points
        /// between them, as the map draws the line (`line(along:)`). The part of the map drawn again as the line grows
        /// lies around these (`FilmMap.grown`; second check 2.12.2026, M2: with its ends in -180 ... 180 it lay a world's
        /// width beside a line over the date line, which then fell behind the pen).
        public func stretch(from: Double, to: Double) -> [GeoCoordinate] {
            let start = min(from, to), end = max(from, to)
            var stretch = [line(along: start)]
            for index in points.indices {
                let share = Double(index) / Double(points.count - 1)
                if share > start, share < end { stretch.append(points[index]) }
            }
            stretch.append(line(along: end))
            return stretch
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

    /// `vias`: for each leg (by the stop it leaves) the places it runs through (`Leg.vias`); none where it has none. `roads`: for
    /// each leg the points of the road it runs along (`FilmRoad`), straight where there is none. `places`: for each leg the trip's places
    /// it passes (`Leg.placeShares`); nil: `vias` are these.
    public init(_ stops: [GeoCoordinate], vias: [[GeoCoordinate]] = [], places: [[GeoCoordinate]]? = nil, roads: [[GeoCoordinate]] = []) {
        legs = zip(stops, stops.dropFirst()).enumerated().map { index, ends in
            let through = vias.indices.contains(index) ? vias[index] : []
            let road = roads.indices.contains(index) ? FilmRoad(roads[index], from: ends.0, to: ends.1, past: through) : nil
            var leg = road.map { Self.leg(from: ends.0, to: ends.1, through: through, on: $0) } ?? Self.leg(from: ends.0, to: ends.1, through: through)
            guard let places else {
                leg.placeShares = leg.viaShares
                return leg
            }
            for place in places.indices.contains(index) ? places[index] : [] {
                leg.placeShares.append(leg.nearest(to: place, from: leg.placeShares.last ?? 0))
            }
            return leg
        }
    }

    /// A leg along a road: its places where the road passes nearest to them, in the trip's order.
    static func leg(from: GeoCoordinate, to: GeoCoordinate, through vias: [GeoCoordinate], on road: FilmRoad) -> Leg {
        let count = min(max(Int(road.length / roadStep), pointsPerLeg - 1), mostPoints - 1) + 1
        let points = (0..<count).map { road.line(Double($0) / Double(count - 1)) }
        var shares: [Double] = []
        for via in vias { shares.append(road.nearest(to: via, from: shares.last ?? 0)) }
        return Leg(from: from, to: to, points: points, drawnShares: drawnShares(points), vias: vias, viaShares: shares, length: road.length,
                   road: road)
    }

    /// The points of a leg along a road lie about this far apart (metres).
    static let roadStep = 100.0

    /// A leg through places: this many more points for each place it runs through, so the line keeps their corners.
    static let pointsPerVia = 24
    static let mostPoints = 600

    static func leg(from: GeoCoordinate, to: GeoCoordinate, through vias: [GeoCoordinate] = []) -> Leg {
        let corners = [from] + vias + [to]
        // Along the great circle of each piece, then evenly along the whole way (by length on the ground).
        var dense: [GeoCoordinate] = [from]
        var ground = [0.0]
        var cornerAt = [0.0]
        for (a, b) in zip(corners, corners.dropFirst()) {
            let piece = FlightPath(from: a, width: 1, to: b, width: 1, rho: 1)
            let steps = vias.isEmpty ? pointsPerLeg - 1 : 64
            for index in 1...steps {
                let point = piece.point(along: Double(index) / Double(steps))
                ground.append(ground[ground.count - 1] + GeoMath.distance(dense[dense.count - 1], point))
                dense.append(point)
            }
            cornerAt.append(ground[ground.count - 1])
        }
        let total = ground[ground.count - 1]
        let count = vias.isEmpty ? pointsPerLeg : min(pointsPerLeg + pointsPerVia * vias.count, mostPoints)
        // Each piece between two places gets its share of the steps (one at least), evenly along it, and ends exactly at
        // its place: the line runs through every place. Evenly along the whole way it cut each place's corner by up to
        // half a step (`FilmBigTripTests`: 200 to 350 m on the test trip's first leg, 729 m a step).
        var even: [GeoCoordinate] = [from]
        var cornerIndices: [Int] = []
        var piece = 0
        for (corner, ends) in zip(cornerAt, cornerAt.dropFirst()).enumerated() {
            let steps = total > 0 ? max(Int(((ends.1 - ends.0) / total * Double(count - 1)).rounded()), 1) : 1
            for step in 1..<steps {
                let wanted = ends.0 + (ends.1 - ends.0) * Double(step) / Double(steps)
                while piece + 2 < ground.count, ground[piece + 1] < wanted { piece += 1 }
                let span = ground[piece + 1] - ground[piece]
                let share = span > 0 ? min(max((wanted - ground[piece]) / span, 0), 1) : 0
                even.append(FilmRideArc.between(dense[piece], dense[piece + 1], share))
            }
            even.append(corners[corner + 1])
            cornerIndices.append(even.count - 1)
        }
        if vias.isEmpty { even = dense }
        var points: [GeoCoordinate] = []
        var previousLongitude = from.longitude
        for point in even {
            // Keeps the longitudes continuous: a leg over the date line runs on to 181°, not back round the world.
            var longitude = point.longitude
            while longitude - previousLongitude > 180 { longitude -= 360 }
            while longitude - previousLongitude < -180 { longitude += 360 }
            previousLongitude = longitude
            points.append(GeoCoordinate(latitude: point.latitude, longitude: longitude))
        }
        // Each place's share of the way is that of its point (`point(along:)` takes the points as evenly apart).
        let viaShares = cornerIndices.dropLast().map { Double($0) / Double(max(points.count - 1, 1)) }
        return Leg(from: from, to: to, points: points, drawnShares: drawnShares(points), vias: vias, viaShares: viaShares, length: total)
    }

    /// Each point's share of the length MapKit draws, on its flat map.
    private static func drawnShares(_ points: [GeoCoordinate]) -> [Double] {
        var lengths = [0.0]
        for (a, b) in zip(points, points.dropFirst()) {
            let (ax, ay) = mercator(a), (bx, by) = mercator(b)
            lengths.append(lengths[lengths.count - 1] + ((bx - ax) * (bx - ax) + (by - ay) * (by - ay)).squareRoot())
        }
        let drawn = lengths[lengths.count - 1]
        return drawn > 0 ? lengths.map { $0 / drawn } : points.indices.map { Double($0) / Double(points.count - 1) }
    }

    /// The point on the flat map MapKit draws on (Mercator, in units of the world's width).
    static func mercator(_ point: GeoCoordinate) -> (x: Double, y: Double) {
        let latitude = min(max(point.latitude, -85), 85) * .pi / 180
        return (point.longitude / 360, -log(tan(.pi / 4 + latitude / 2)) / (2 * .pi))
    }
}
