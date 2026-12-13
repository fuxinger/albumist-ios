import Foundation
import AlbumistCore

// MARK: - Camera shots

/// One piece of the camera's way: a still view, a flight, the slow glide after a landing, or the last glide under the
/// closing titles.
enum Shot: Sendable {
    case still(FilmCamera)
    case flight(FilmFlight)
    case drift(Drift)
    case glide(Glide)

    func camera(at t: Double) -> FilmCamera {
        switch self {
        case .still(let camera): camera
        case .flight(let flight): flight.camera(at: t)
        case .drift(let drift): drift.camera(at: t)
        case .glide(let glide): glide.camera(at: t)
        }
    }
}

struct TimedShot: Sendable {
    var start: Double
    var shot: Shot
}

/// How steep the camera looks at a distance: `low` near the ground (under `lowDistance`), `high` far up (over
/// `highDistance`), smooth in between.
struct PitchPlan: Sendable {
    var low: Double
    var high: Double
    var lowDistance = TripFlight.pitchLowDistance
    var highDistance = TripFlight.pitchHighDistance

    func pitch(at distance: Double) -> Double {
        let x = (log(max(distance, 1)) - log(lowDistance)) / (log(highDistance) - log(lowDistance))
        return low + (high - low) * FlightPace.smoothstep(x)
    }
}

struct FilmFlight: Sendable {
    /// Which flight of the film it is.
    enum Role: Sendable {
        /// From home to the first stop, or gliding in to it without home.
        case first
        /// From one stop to the next.
        case leg
        /// From the last stop up to the whole trip.
        case rise
        /// A time jump's departure (Fable's idea 3, `FilmJump`): the first seconds of a cruise out along the line ...
        case departure
        /// ... and its approach, the last seconds of a cruise in to the next stop.
        case approach
    }

    var role: Role
    var path: FlightPath
    var pace: FlightPace
    var start: Double
    var duration: Double
    var fromHeight: Double
    var toHeight: Double
    /// A fixed compass direction, or `nil`: along the way.
    var heading: Double?
    var pitch: PitchPlan
    /// The turn off the way as the camera comes down to the stop it lands at (`TripFlight.landingTurn`), if any.
    var turn: HeadingTurn?
    /// Where the camera looks at the start and at the end instead of along the way: past a side place (`FilmPass`) it
    /// looks halfway between the legs there.
    var startBearing: Double?
    var endBearing: Double?
    /// The combined film's flight down to the first stop: the point the camera looks at rides the light's curve around
    /// the route (`FilmRideArc`) instead of the straight way.
    var arc: FilmRideArc?

    var end: Double { start + duration }

    func spot(at t: Double) -> FlightPath.Spot {
        var spot = path.at(pace.share(at: timeShare(t)))
        if let arc { spot.center = arc.center(at: t, along: spot.along, straight: spot.center) }
        return spot
    }

    func timeShare(_ t: Double) -> Double { duration > 0 ? min(max((t - start) / duration, 0), 1) : 1 }

    func camera(at t: Double) -> FilmCamera {
        camera(for: spot(at: t), at: t)
    }

    /// Where the camera looks at `t`: along the way (`baseHeading(at:)`), turned off it as it comes down to the stop
    /// (`turn`).
    func heading(at t: Double) -> Double {
        FilmCamera.normalized(baseHeading(at: t) + (turn?.angle(at: t) ?? 0))
    }

    /// Along the way, the camera turns from the way's direction at the start to the one at the end evenly over the
    /// flight: on a long leg the great circle turns most near its middle, where the camera passes it fastest
    /// (3,000 km: 20° a second), so following it there would spin the globe.
    func baseHeading(at t: Double) -> Double {
        if let heading { return heading }
        let start = startBearing ?? path.bearing(along: 0)
        return FilmCamera.normalized(start + FilmCamera.turn(from: start, to: endBearing ?? path.bearing(along: 1)) * FlightPace.smoothstep(timeShare(t)))
    }

    /// The fastest the way's own direction turns the camera (`baseHeading(at:)`), in degrees a second.
    var fastestBaseTurn: Double {
        guard heading == nil, duration > 0 else { return 0 }
        return 1.5 * abs(FilmCamera.turn(from: startBearing ?? path.bearing(along: 0), to: endBearing ?? path.bearing(along: 1))) / duration
    }

    func camera(for spot: FlightPath.Spot, at t: Double) -> FilmCamera {
        let distance = spot.width / FilmLens.extentPerDistance
        let height = fromHeight + (toHeight - fromHeight) * spot.along
        return TripFlight.camera(looking: spot.center, height: height, distance: distance, pitch: pitch.pitch(at: distance),
                                 heading: heading(at: t))
    }
}

/// After a landing the camera keeps coming closer, slower and slower, while the photo grows (blind check 6, M4: no
/// stop at the landing), and goes on turning as it came down (`HeadingTurn`).
struct Drift: Sendable {
    var start: Double
    var target: GeoCoordinate
    var height: Double
    var distance: Double
    var pitch: Double
    /// The way's direction at the landing; the camera looks this far turned by `turn`.
    var heading: Double
    /// How fast it comes closer at the start (share of the distance per second).
    var rate: Double
    var turn: HeadingTurn?

    static let seconds = 1.2

    func camera(at t: Double) -> FilmCamera {
        let elapsed = max(t - start, 0)
        let closer = rate * Self.seconds * (1 - exp(-elapsed / Self.seconds))
        return TripFlight.camera(looking: target, height: height, distance: distance * exp(-closer), pitch: pitch,
                                 heading: heading + (turn?.angle(at: t) ?? 0))
    }
}

/// Under the closing titles the camera glides on the way it came, slower and slower, and turns a little (Fuchs
/// 2.12.2026: "Da fehlt ein richtig schönes Ende"): the picture stays alive and never stops hard.
struct Glide: Sendable {
    var start: Double
    var target: GeoCoordinate
    var distance: Double
    var pitch: Double
    var heading: Double
    /// How fast it moved away (positive) or closer at the start: d ln(distance) per second.
    var rate: Double
    /// Degrees it turns in all, evenly eased over `TripFlight.endGlideSeconds`.
    var turn: Double

    /// The time over which its speed falls to a third.
    static let slowing = 3.0

    func camera(at t: Double) -> FilmCamera {
        let elapsed = max(t - start, 0)
        let away = rate * Self.slowing * (1 - exp(-elapsed / Self.slowing))
        let turned = turn * FlightPace.smoothstep(elapsed / TripFlight.endGlideSeconds)
        return TripFlight.camera(looking: target, height: 0, distance: distance * exp(away), pitch: pitch, heading: heading + turned)
    }
}

/// How far a leg of the line is drawn over time.
enum LineGrowth: Sendable {
    /// The share of the way at `start + i * step` (the film's own version).
    case table(start: Double, step: Double, tips: [Double])
    /// The whole leg fading in from `start` (the calm version).
    case fade(start: Double, seconds: Double)

    func state(at t: Double) -> (tip: Double, opacity: Double) {
        switch self {
        case .fade(let start, let seconds):
            let opacity = TripFlight.ramp(t, from: start, seconds: seconds)
            return (opacity > 0 ? 1 : 0, opacity)
        case .table(let start, let step, let tips):
            guard t > start, !tips.isEmpty else { return (0, 1) }
            let x = (t - start) / step
            guard x < Double(tips.count - 1) - 1e-6 else { return (tips[tips.count - 1], 1) }
            let index = Int(x)
            // The way home drawn at once out of view (`TripFlight.returnGrowth`): no end in between.
            if tips[index + 1] == 1, 1 - tips[index] > 0.05 { return (tips[index], 1) }
            let fraction = x - Double(index)
            return (tips[index] + (tips[index + 1] - tips[index]) * fraction, 1)
        }
    }
}
