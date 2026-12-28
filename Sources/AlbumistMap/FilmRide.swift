import Foundation
import AlbumistCore

/// The light the camera rides to the first stop at the end of beginning A (`TripFlight.ride`), on the ground: where it
/// is, where it was (its trail, newest first), how strongly it shines and how big its point is (1: as the line's light).
/// Fuchs 4.12.2026, 12:43–12:44: „Die Kamera sollte in die erste Station eintauchen und den Lichtblitzen entlang zur
/// ersten Station reisen. Dann kann es losgehen.“ – „Quasi auf dem Lichtblitz hin zur ersten Station.“
public struct FilmRideLight: Hashable, Sendable {
    /// A place of the light: over `coordinate`, `height` metres above sea level, at the height the camera looks at, so it
    /// shows where the camera goes (`FilmCamera.aim`; the app projects it with `FilmLens`).
    public struct Spot: Hashable, Sendable {
        public var coordinate: GeoCoordinate
        public var height: Double

        public init(coordinate: GeoCoordinate, height: Double) {
            self.coordinate = coordinate
            self.height = height
        }
    }

    public var head: Spot
    public var trail: [Spot]
    public var light: Double
    public var size: Double
    /// Where it flashed up, out of the trip's name as the paper goes, and how far the ring there has opened (0 ... 1),
    /// while it shows.
    public var origin: Spot
    public var burst: Double?
}

extension TripFlight {
    // MARK: The ride on the light to the first stop (Fuchs 4.12.2026)

    /// As the paper goes, the trip's name flashes into light this long after the map shows (the film's 0), where the
    /// name stands on the paper (`rideOriginShare` of the screen's height, in its middle) ...
    static let rideFlash = 0.5
    public static let rideOriginShare = 0.66
    /// ... the camera sets off once the paper has gone (`PaperTimes.ride.fade`) and reaches the first stop in this long
    /// (a trip much wider than Tuscany as beginning A's descent, at most `approachSeconds`), the light flying this far
    /// ahead of it, reached from the name in `rideCatch`: the camera rides on it ...
    static let rideSeconds = 3.0
    static let rideLead = 0.3
    static let rideCatch = 0.7
    /// ... its trail as long as its way in the last `rideTrail` seconds, in `rideTrailPoints` points ...
    static let rideTrail = 0.7
    static let rideTrailPoints = 28
    /// ... it flashes up big and settles in `rideFlashSeconds`, its ring opening for `rideBurst`; at the stop it flares up
    /// once more and goes out in `rideImpact`, as the stop's own ring opens (`lightRings`).
    static let rideFlashIn = 0.12
    static let rideFlashSeconds = 0.4
    static let rideBurst = 0.7
    static let rideImpact = 0.5
    static let rideSize = 1.8
    static let rideFlashSize = 3.4
    static let rideImpactSize = 3.2

    /// Where the trip's name stands on the paper as the map shows under it (`overview`): the place the overview camera
    /// shows in the screen's middle at `rideOriginShare` of its height, at the height it looks at, found along the
    /// meridian through the point it looks at (it looks straight down, north up). Nil where the lens cannot say.
    static func rideOrigin(overview: FilmCamera, lens: FilmLens) -> FilmRideLight.Spot? {
        let target = lens.height * rideOriginShare
        let center = overview.center
        func y(_ latitude: Double) -> Double? {
            lens.project(GeoCoordinate(latitude: latitude, longitude: center.longitude), height: overview.aim, camera: overview)?.y
        }
        // Far enough south to lie below the screen's bottom edge (half its height is less than the distance).
        var near = center.latitude, far = max(center.latitude - min(overview.distance / 111_000, 30), -89)
        guard let low = y(far), low > target else { return nil }
        for _ in 0..<60 {
            let middle = (near + far) / 2
            guard let point = y(middle) else { return nil }
            if point < target { near = middle } else { far = middle }
        }
        return FilmRideLight.Spot(coordinate: GeoCoordinate(latitude: (near + far) / 2, longitude: center.longitude), height: overview.aim)
    }

    /// The light the camera rides to the first stop at `t` (the film's time): from where the name flashes up until it goes
    /// out at the first stop; nil before and after, and in every film without the ride.
    public func rideLight(at t: Double) -> FilmRideLight? {
        guard ride, let origin = rideOrigin, let descent = openingDescent else { return nil }
        // Under the album's clouds it is on its way already: no name flashes up into it.
        let flashes = opening == .album ? descent.lowerBound : paperTimes.flash
        guard t >= flashes, t < descent.upperBound + Self.rideImpact else { return nil }
        let step = Self.rideTrail / Double(Self.rideTrailPoints)
        // Standing where the name was until the camera sets off: no trail yet.
        let trail = (1...Self.rideTrailPoints).compactMap { k -> FilmRideLight.Spot? in
            let then = t - Double(k) * step
            guard then > descent.lowerBound - step else { return nil }
            return ridePlace(at: then, origin: origin, descent: descent)
        }
        let shine = Self.ramp(t, from: flashes, seconds: Self.rideFlashIn) * (1 - Self.ramp(t, from: descent.upperBound, seconds: Self.rideImpact))
        let flash = 1 - Self.ramp(t, from: flashes, seconds: Self.rideFlashSeconds)
        let impact = Self.ramp(t, from: descent.upperBound, seconds: Self.rideImpact)
        let size = Self.rideSize + (Self.rideFlashSize - Self.rideSize) * flash + (Self.rideImpactSize - Self.rideSize) * impact
        let age = t - flashes
        return FilmRideLight(head: ridePlace(at: t, origin: origin, descent: descent), trail: trail, light: shine, size: size,
                             origin: origin, burst: age < Self.rideBurst ? age / Self.rideBurst : nil)
    }

    /// Where the light is at `t`: where the name was until the camera sets off, then on its way to just ahead of the
    /// point the camera looks at (`rideLead` later), which it reaches in `rideCatch`; at the first stop as the camera
    /// lands there.
    func ridePlace(at t: Double, origin: FilmRideLight.Spot, descent: ClosedRange<Double>) -> FilmRideLight.Spot {
        guard let first = stops.first else { return origin }
        guard t > descent.lowerBound else { return origin }
        guard t < descent.upperBound else { return FilmRideLight.Spot(coordinate: landing(at: 0), height: first.height) }
        let caught = Self.ramp(t, from: descent.lowerBound, seconds: Self.rideCatch)
        // The combined film: along its curve around the route (`rideArc`), as far ahead as the camera will be `rideLead`
        // later (its lead growing in as it sets off), the camera riding on it.
        if let arc = rideArc, let sinking = descentFlight {
            let later = min(t + Self.rideLead * caught, descent.upperBound)
            let ahead = camera(at: later)
            return FilmRideLight.Spot(coordinate: arc.point(sinking.spot(at: later).along),
                                      height: origin.height + (ahead.aim - origin.height) * caught)
        }
        let ahead = camera(at: min(t + Self.rideLead, descent.upperBound))
        let from = origin.coordinate, to = ahead.center
        // The short way round, also across the date line.
        let east = (to.longitude - from.longitude + 540).truncatingRemainder(dividingBy: 360) - 180
        var longitude = from.longitude + east * caught
        if longitude > 180 { longitude -= 360 } else if longitude < -180 { longitude += 360 }
        return FilmRideLight.Spot(coordinate: GeoCoordinate(latitude: from.latitude + (to.latitude - from.latitude) * caught,
                                                            longitude: longitude),
                                  height: origin.height + (ahead.aim - origin.height) * caught)
    }

    /// The camera's flight down to the first stop in beginning A (`openingDescent`), if the film has one.
    var descentFlight: FilmFlight? {
        guard let descent = openingDescent else { return nil }
        for shot in shots {
            if case .flight(let flight) = shot.shot, flight.role == .first, abs(flight.start - descent.lowerBound) < 1e-9 { return flight }
        }
        return nil
    }
}
