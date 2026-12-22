import Foundation

/// The part of the world a small map shows round one place, square on screen (A159 point 13: „Andere Orte“ showed each
/// place by its name only). The app draws it from the offline map like the travel atlas (`AtlasShapes`), so nothing
/// leaves the iPhone. `widthKilometers` across at the place, the place in the middle; near the poles the window stops
/// widening (the cosine is held at 0.1).
public struct LocatorWindow: Sendable, Equatable {
    public let center: GeoCoordinate
    /// The degrees of latitude and of longitude the window spans.
    public let latitudeSpan: Double
    public let longitudeSpan: Double

    /// Kilometres to a degree of latitude, and to a degree of longitude at the equator.
    static let kilometersPerDegree = 111.32

    public init(center: GeoCoordinate, widthKilometers: Double = 800) {
        self.center = center
        let span = max(widthKilometers, 1) / Self.kilometersPerDegree
        latitudeSpan = span
        longitudeSpan = min(span / max(cos(center.latitude * .pi / 180), 0.1), 360)
    }

    /// Where `coordinate` lands in a square `side` points wide: x from the left, y from the top, the place in the middle.
    /// The longitude counts the short way round from the place, so a place by the date line has land on both sides.
    public func point(_ coordinate: GeoCoordinate, side: Double) -> (x: Double, y: Double) {
        project(east: Self.shortWay(coordinate.longitude - center.longitude), north: coordinate.latitude - center.latitude, side: side)
    }

    /// `ring` in a square `side` points wide, as the pieces to draw: its longitudes run on without a jump from its first
    /// point (a country across the date line, or across the meridian opposite the place, stays one closed shape instead of
    /// a band across the picture), and it is drawn once for each turn of the world round the place that comes near the
    /// window. A ring far away gives none; a near one is given whole, and the picture cuts off what runs past its edges.
    public func pieces(_ ring: [GeoCoordinate], side: Double) -> [[(x: Double, y: Double)]] {
        guard let first = ring.first else { return [] }
        var east = Self.shortWay(first.longitude - center.longitude)
        var previous = first.longitude
        var steps: [(east: Double, north: Double)] = []
        steps.reserveCapacity(ring.count)
        var minEast = Double.infinity, maxEast = -Double.infinity, minNorth = Double.infinity, maxNorth = -Double.infinity
        for coordinate in ring {
            east += Self.shortWay(coordinate.longitude - previous)
            previous = coordinate.longitude
            let north = coordinate.latitude - center.latitude
            steps.append((east, north))
            minEast = min(minEast, east)
            maxEast = max(maxEast, east)
            minNorth = min(minNorth, north)
            maxNorth = max(maxNorth, north)
        }
        // Near: within one window round the window itself, as the atlas would draw it.
        guard maxNorth > -1.5 * latitudeSpan, minNorth < 1.5 * latitudeSpan else { return [] }
        var pieces: [[(x: Double, y: Double)]] = []
        for turn in [-360.0, 0, 360] where maxEast + turn > -1.5 * longitudeSpan && minEast + turn < 1.5 * longitudeSpan {
            pieces.append(steps.map { project(east: $0.east + turn, north: $0.north, side: side) })
        }
        return pieces
    }

    private func project(east: Double, north: Double, side: Double) -> (x: Double, y: Double) {
        (side / 2 + east / longitudeSpan * side, side / 2 - north / latitudeSpan * side)
    }

    /// An angle in degrees as the short way round: between -180 and 180.
    static func shortWay(_ degrees: Double) -> Double {
        degrees - 360 * (degrees / 360).rounded()
    }
}
