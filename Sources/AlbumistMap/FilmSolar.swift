import Foundation
import AlbumistCore

/// Real astronomical sunlight of a trip's photos (`Sprint B`), computed locally on the device from GPS coordinates and
/// EXIF capture instants (`Date`, UTC) with zero external services or models.
public struct FilmSolar: Hashable, Sendable {
    public enum Phase: String, Codable, Hashable, Sendable, CaseIterable {
        case daylight
        case goldenHour
        case blueHour
        case night
    }

    /// One stop's geographic place and the UTC instant its photo was taken (`nil` when unknown).
    public struct Anchor: Hashable, Sendable {
        public var coordinate: GeoCoordinate
        public var taken: Date?

        public init(coordinate: GeoCoordinate, taken: Date?) {
            self.coordinate = coordinate
            self.taken = taken
        }
    }

    /// Solar altitude above the horizon in degrees (`-90 ... 90`).
    public var elevation: Double
    /// Solar compass azimuth in degrees clockwise from North (`0 ..< 360`: `90` East, `180` South, `270` West).
    public var azimuth: Double

    /// Neutral clear mid-afternoon fallback when a trip has no known capture clocks.
    public static let neutral = FilmSolar(elevation: 42.0, azimuth: 195.0)

    public init(elevation: Double, azimuth: Double) {
        self.elevation = min(max(elevation, -90), 90)
        self.azimuth = FilmCamera.normalized(azimuth)
    }

    public var phase: Phase {
        if elevation > 18.0 { return .daylight }
        if elevation >= -1.0 { return .goldenHour }
        if elevation >= -9.0 { return .blueHour }
        return .night
    }

    /// Golden-hour amber warmth (`0 ... 1`), peaking around `+3° ... +8°` solar altitude and fading out into high day
    /// (`> 22°`) and deep twilight (`< -4°`).
    public var warmth: Double {
        if elevation >= 6.0 {
            return 1 - FlightPace.smoothstep((elevation - 6.0) / 16.0)
        }
        return FlightPace.smoothstep((elevation + 4.5) / 10.5)
    }

    /// Blue-hour and night indigo depth (`0 ... 1`), rising smoothly once the sun drops below `+2°` down to `-12°`.
    public var twilight: Double {
        1 - FlightPace.smoothstep((elevation + 12.0) / 14.0)
    }

    /// Strength of directional horizon sunlight (`0 ... 1`): strongest during low sun (`-3° ... 24°`), subtle at noon.
    public var directionalStrength: Double {
        let up = FlightPace.smoothstep((elevation + 5.0) / 7.0)
        let low = 1 - 0.72 * FlightPace.smoothstep((elevation - 14.0) / 28.0)
        return up * low
    }

    /// Computes solar altitude and azimuth from `coordinate` and `taken` (Julian-Day solar position equations).
    public static func position(at coordinate: GeoCoordinate, taken: Date) -> FilmSolar {
        let days = (taken.timeIntervalSince1970 - 946_728_000.0) / 86_400.0
        let deg2rad = Double.pi / 180.0
        let rad2deg = 180.0 / Double.pi

        let meanLongitude = FilmCamera.normalized(280.460 + 0.9856474 * days)
        let meanAnomaly = FilmCamera.normalized(357.528 + 0.9856003 * days) * deg2rad
        let eclipticLongitude = (meanLongitude + 1.915 * sin(meanAnomaly) + 0.020 * sin(2 * meanAnomaly)) * deg2rad
        let obliquity = (23.439 - 0.0000004 * days) * deg2rad

        let rightAscension = atan2(cos(obliquity) * sin(eclipticLongitude), cos(eclipticLongitude)) * rad2deg
        let declination = asin(min(max(sin(obliquity) * sin(eclipticLongitude), -1), 1))

        let gmst = FilmCamera.normalized(280.46061837 + 360.98564736629 * days)
        let localHour = FilmCamera.turn(from: 0, to: gmst + coordinate.longitude - rightAscension) * deg2rad

        let lat = min(max(coordinate.latitude, -89.9), 89.9) * deg2rad
        let sinAlt = min(max(sin(lat) * sin(declination) + cos(lat) * cos(declination) * cos(localHour), -1), 1)
        let elevation = asin(sinAlt) * rad2deg

        let east = -cos(declination) * sin(localHour)
        let north = sin(declination) * cos(lat) - cos(declination) * sin(lat) * cos(localHour)
        let azimuth = FilmCamera.normalized(atan2(east, north) * rad2deg)
        return FilmSolar(elevation: elevation, azimuth: azimuth)
    }

    /// Interpolates between two solar states along the shorter compass arc (`share` in `0 ... 1`).
    public static func blended(from a: FilmSolar, to b: FilmSolar, share: Double) -> FilmSolar {
        let k = min(max(share, 0), 1)
        let elevation = a.elevation + (b.elevation - a.elevation) * k
        let azimuth = FilmCamera.normalized(a.azimuth + FilmCamera.turn(from: a.azimuth, to: b.azimuth) * k)
        return FilmSolar(elevation: elevation, azimuth: azimuth)
    }
}

/// Camera-relative sunlight state for one rendered frame of `FilmMap`.
public struct FilmSolarFrame: Hashable, Sendable {
    public var solar: FilmSolar
    public var relativeAzimuth: Double
    public var horizonWeight: Double

    public init(solar: FilmSolar, relativeAzimuth: Double, horizonWeight: Double) {
        self.solar = solar
        self.relativeAzimuth = relativeAzimuth
        self.horizonWeight = horizonWeight
    }
}

/// Precomputed per-stop solar states along a `TripFlight`, smoothly interpolating lighting across flights while
/// filling any missing timestamps from neighbouring stops so lighting does not snap.
public struct FilmSolarTimeline: Hashable, Sendable {
    public let stops: [FilmSolar]
    public let hasRealTimestamps: Bool

    public init(anchors: [FilmSolar.Anchor]) {
        let raw: [FilmSolar?] = anchors.map { anchor in
            guard let taken = anchor.taken else { return nil }
            return FilmSolar.position(at: anchor.coordinate, taken: taken)
        }
        let knownIndices = raw.indices.filter { raw[$0] != nil }
        hasRealTimestamps = !knownIndices.isEmpty
        guard let firstKnown = knownIndices.first, let lastKnown = knownIndices.last else {
            stops = Array(repeating: .neutral, count: anchors.count)
            return
        }
        var filled: [FilmSolar] = []
        filled.reserveCapacity(anchors.count)
        var cursor = 0
        for index in raw.indices {
            if let direct = raw[index] {
                filled.append(direct)
                continue
            }
            if index < firstKnown {
                filled.append(raw[firstKnown] ?? .neutral)
                continue
            }
            if index > lastKnown {
                filled.append(raw[lastKnown] ?? .neutral)
                continue
            }
            while cursor + 1 < knownIndices.count, knownIndices[cursor + 1] < index {
                cursor += 1
            }
            let left = knownIndices[cursor], right = knownIndices[min(cursor + 1, knownIndices.count - 1)]
            let share = right > left ? Double(index - left) / Double(right - left) : 0
            filled.append(FilmSolar.blended(from: raw[left] ?? .neutral, to: raw[right] ?? .neutral, share: share))
        }
        stops = filled
    }

    public func frame(at t: Double, visits: [TripFlight.Visit], camera: FilmCamera) -> FilmSolarFrame {
        let solar = solarState(at: t, visits: visits)
        let relative = FilmCamera.turn(from: camera.heading, to: solar.azimuth)
        let horizon = FlightPace.smoothstep((camera.pitch - 12.0) / 30.0)
        return FilmSolarFrame(solar: solar, relativeAzimuth: relative, horizonWeight: horizon)
    }

    public func solarState(at t: Double, visits: [TripFlight.Visit]) -> FilmSolar {
        guard !stops.isEmpty, stops.count == visits.count else { return .neutral }
        for from in visits.indices.dropLast() {
            let leave = visits[from].closed
            let arrive = visits[from + 1].arrival
            if t <= leave { return stops[from] }
            if t < arrive {
                let share = arrive > leave ? FlightPace.smoothstep((t - leave) / (arrive - leave)) : 1
                return FilmSolar.blended(from: stops[from], to: stops[from + 1], share: share)
            }
        }
        return stops[stops.count - 1]
    }
}
