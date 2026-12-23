import Foundation

public enum GeoMath {
    public static let earthRadiusMeters = 6_371_008.8

    /// Great-circle distance in metres (haversine).
    public static func distance(_ a: GeoCoordinate, _ b: GeoCoordinate) -> Double {
        let lat1 = a.latitude * .pi / 180
        let lat2 = b.latitude * .pi / 180
        let dLat = lat2 - lat1
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let h = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * earthRadiusMeters * asin(min(1, sqrt(h)))
    }

    /// Spherical centroid – correct across the antimeridian.
    public static func centroid<S: Sequence>(_ coordinates: S) -> GeoCoordinate? where S.Element == GeoCoordinate {
        var x = 0.0, y = 0.0, z = 0.0, n = 0.0
        for c in coordinates {
            let lat = c.latitude * .pi / 180
            let lon = c.longitude * .pi / 180
            x += cos(lat) * cos(lon)
            y += cos(lat) * sin(lon)
            z += sin(lat)
            n += 1
        }
        guard n > 0 else { return nil }
        x /= n; y /= n; z /= n
        let hyp = sqrt(x * x + y * y)
        guard hyp > 1e-12 || abs(z) > 1e-12 else { return nil }
        return GeoCoordinate(latitude: atan2(z, hyp) * 180 / .pi, longitude: atan2(y, x) * 180 / .pi)
    }

    /// Metres per degree of latitude (approximately constant).
    public static let metersPerDegreeLatitude = 111_320.0

    /// At most this many photos of one day are compared to find where the day was (`dayPoint`).
    public static let daySample = 15

    /// Photos of one day this close to each other count as one place (`dayPoint`).
    public static let dayPlaceRadius = 1_000.0

    /// Where a day was. `coordinates` are the day's photos in time order (callers sort them).
    /// The sample: all photos up to `daySample`, else the middle photo of each of `daySample`
    /// equal parts of the day's photos, so each part of the day is in it by its number of
    /// photos; a burst at the start of the day no longer decides (review 18.11.2026, G1-02: only
    /// the first 15 were read, and 8 early photos at work 49 km away moved home there).
    /// The day's point is the sample photo with the most sample photos within `dayPlaceRadius`
    /// (the place of most of the day's photos); among equally many, the most central one (the
    /// smallest sum of distances to the whole sample, a medoid). The medoid alone could pick a
    /// minority place lying between two others (5 photos west, 4 in the middle, 6 east: the
    /// middle). A day of photos all far apart (a hike, a drive) gets its medoid, as before.
    /// The cost stays at `daySample`² distances per day, however many photos the day has.
    public static func dayPoint(_ coordinates: [GeoCoordinate]) -> GeoCoordinate? {
        let sample = daySampleIndices(count: coordinates.count).map { coordinates[$0] }
        var best: (index: Int, near: Int, sum: Double)?
        for (i, candidate) in sample.enumerated() {
            var near = 0, sum = 0.0
            for other in sample {
                let d = distance(other, candidate)
                sum += d
                if d <= dayPlaceRadius { near += 1 }
            }
            if let current = best, near < current.near || (near == current.near && sum >= current.sum) { continue }
            best = (i, near, sum)
        }
        return best.map { sample[$0.index] }
    }

    /// The photos `dayPoint` compares: all up to `daySample`, otherwise the middle photo of each
    /// of `daySample` equal parts of the day's photos.
    static func daySampleIndices(count: Int) -> [Int] {
        guard count > daySample else { return Array(0..<count) }
        return (0..<daySample).map { ((2 * $0 + 1) * count) / (2 * daySample) }
    }
}

/// Quantized geographic cell. Used as spatial index for clustering and as cache key for
/// reverse geocoding ("a resolved place is not re-requested for every photo", §4.1).
public struct GeoCell: Hashable, Sendable, Codable, CustomStringConvertible {
    public let x: Int
    public let y: Int
    public let sizeMeters: Double

    public init(x: Int, y: Int, sizeMeters: Double) {
        self.x = x
        self.y = y
        self.sizeMeters = sizeMeters
    }

    public init(_ c: GeoCoordinate, sizeMeters: Double) {
        let latStep = sizeMeters / GeoMath.metersPerDegreeLatitude
        let yIndex = Int((c.latitude / latStep).rounded(.down))
        // Use the cell's latitude band so the longitude step is stable within a band.
        let bandLat = (Double(yIndex) + 0.5) * latStep
        let lonStep = latStep / max(cos(bandLat * .pi / 180), 0.01)
        self.x = Int((c.longitude / lonStep).rounded(.down))
        self.y = yIndex
        self.sizeMeters = sizeMeters
    }

    /// The middle of the cell (on the map, clamped to valid latitudes and longitudes): the same point for every
    /// coordinate in it.
    public var center: GeoCoordinate {
        let latStep = sizeMeters / GeoMath.metersPerDegreeLatitude
        let latitude = (Double(y) + 0.5) * latStep
        let lonStep = latStep / max(cos(latitude * .pi / 180), 0.01)
        return GeoCoordinate(latitude: min(max(latitude, -90), 90), longitude: min(max((Double(x) + 0.5) * lonStep, -180), 180))
    }

    public var description: String { Self.description(sizeMeters: sizeMeters) + "\(x):\(y)" }

    /// What the description of every cell of this size begins with.
    public static func description(sizeMeters: Double) -> String { "\(Int(sizeMeters))m:" }
}
