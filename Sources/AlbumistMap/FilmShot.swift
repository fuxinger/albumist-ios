import Foundation
import AlbumistCore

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

extension TripFlight {
    static let highlightLandingDistance = 1_450.0
    static let highlightTiltFromDistance = 2_580.0
    /// At the high point the camera tilts on: from 33° at 2,580 m (above it Apple's map allows 35°) to this at the landing, and by
    /// `highlightPitchGain` more while it stands. All 15° between 2,580 and 1,450 m tipped the picture by 44° a second just
    /// where the zoom runs fastest (`FilmEvenCameraTests`, 22.12.2026).
    static let highlightLandingPitch = 42.0
    static let highlightOrbitDegrees = 18.0
    static let highlightPitchGain = 12.0
    static let regularJourneyOrbitDegrees = 8.5
    static let regularJourneyPitchGain = 9.5
}

struct PitchPlan: Sendable {
    var low: Double
    var high: Double
    var lowDistance = TripFlight.pitchLowDistance
    var highDistance = TripFlight.pitchHighDistance
    var closeLow: Double? = nil
    var closeLowDistance = TripFlight.highlightLandingDistance
    var closeHighDistance = TripFlight.highlightTiltFromDistance

    func pitch(at distance: Double) -> Double {
        let d = max(distance, 1)
        let x = (log(d) - log(lowDistance)) / (log(highDistance) - log(lowDistance))
        let base = low + (high - low) * FlightPace.smoothstep(x)
        guard let closeLow, d < closeHighDistance, closeHighDistance > closeLowDistance else { return base }
        let c = (log(d) - log(closeLowDistance)) / (log(closeHighDistance) - log(closeLowDistance))
        return closeLow + (base - closeLow) * FlightPace.smoothstep(c)
    }
}

struct FilmFlight: Sendable {
    enum Role: Sendable {
        case first
        case leg
        case rise
        case departure
        case approach
    }

    var role: Role
    var path: FlightPath
    var pace: FlightPace
    var start: Double
    var duration: Double
    var fromHeight: Double
    var toHeight: Double
    var heading: Double?
    var pitch: PitchPlan
    var turn: HeadingTurn?
    var startBearing: Double?
    var endBearing: Double?
    var arc: FilmRideArc?
    /// The road under the flight, if its leg has one: the camera goes softly along it.
    var ride: FilmRoadRide?
    var smoothShortHorizon = false

    var end: Double { start + duration }

    func spot(at t: Double) -> FlightPath.Spot {
        var spot = path.at(pace.share(at: timeShare(t)))
        if let ride { spot.center = ride.center(along: spot.along, width: spot.width) }
        if let arc { spot.center = arc.center(at: t, along: spot.along, straight: spot.center) }
        return spot
    }

    func timeShare(_ t: Double) -> Double { duration > 0 ? min(max((t - start) / duration, 0), 1) : 1 }

    func camera(at t: Double) -> FilmCamera {
        camera(for: spot(at: t), at: t)
    }

    func heading(at t: Double) -> Double {
        FilmCamera.normalized(baseHeading(at: t) + (turn?.angle(at: t) ?? 0))
    }

    func baseHeading(at t: Double) -> Double {
        if let heading { return heading }
        let start = startBearing ?? path.bearing(along: 0)
        return FilmCamera.normalized(start + FilmCamera.turn(from: start, to: endBearing ?? path.bearing(along: 1)) * FlightPace.smoothstep(timeShare(t)))
    }

    var fastestBaseTurn: Double {
        guard heading == nil, duration > 0 else { return 0 }
        return 1.5 * abs(FilmCamera.turn(from: startBearing ?? path.bearing(along: 0), to: endBearing ?? path.bearing(along: 1))) / duration
    }

    func camera(for spot: FlightPath.Spot, at t: Double) -> FilmCamera {
        let distance = spot.width / FilmLens.extentPerDistance
        let height = fromHeight + (toHeight - fromHeight) * spot.along
        let maxPitch = FilmLens.maximumPitch(at: distance)
        var p = min(pitch.pitch(at: distance), maxPitch)
        if smoothShortHorizon, role == .leg, distance < 2_520.0 {
            let apexDistance = path.at(0.5).width / FilmLens.extentPerDistance
            if apexDistance < 2_520.0 {
                let rise = FlightPace.smoothstep(timeShare(t) / 0.68)
                let lowFactor = FlightPace.smoothstep((2_520.0 - distance) / 620.0)
                // Softly up to 41.5° and past it: stopping there at once, the tilt set off again within one frame (22.12.2026).
                let missing = 41.5 - p, lift = (missing + (missing * missing + 4).squareRoot()) / 2
                p = min(p + lift * rise * lowFactor, max(maxPitch - 1.2, p))
            }
        }
        return TripFlight.camera(looking: spot.center, height: height, distance: distance,
                                 pitch: min(p, maxPitch), heading: heading(at: t))
    }
}

struct Drift: Sendable {
    var start: Double
    var target: GeoCoordinate
    var height: Double
    var distance: Double
    var pitch: Double
    var heading: Double
    var rate: Double
    var turn: HeadingTurn?
    var orbitDegrees = 0.0
    var orbitSeconds = 2.0
    var pitchGain = 0.0
    /// Where the landing takes its time the camera goes on down instead (`FilmDive`).
    var dive: FilmDive?

    static let seconds = 1.2

    func camera(at t: Double) -> FilmCamera {
        let elapsed = max(t - start, 0)
        if let now = dive?.state(elapsed, from: distance, tilt: pitch, rate: rate) {
            return TripFlight.camera(looking: target, height: height, distance: now.distance, pitch: now.pitch,
                                     heading: heading + (turn?.angle(at: t) ?? 0) + now.turned)
        }
        let closer = rate * Self.seconds * (1 - exp(-elapsed / Self.seconds))
        let currentDistance = distance * exp(-closer)
        let progress = orbitSeconds > 0 ? FlightPace.smoothstep(elapsed / orbitSeconds) : 0
        let orbit = orbitDegrees * progress
        let ceiling = FilmLens.maximumPitch(at: currentDistance)
        let clampedBase = min(pitch, ceiling)
        let maxAllowed = max(ceiling - 1.0, clampedBase)
        let effectiveGain = min(pitchGain, max(maxAllowed - clampedBase, 0))
        return TripFlight.camera(looking: target, height: height, distance: currentDistance,
                                 pitch: min(clampedBase + effectiveGain * progress, ceiling),
                                 heading: heading + (turn?.angle(at: t) ?? 0) + orbit)
    }
}

struct Glide: Sendable {
    var start: Double
    var target: GeoCoordinate
    var distance: Double
    var pitch: Double
    var heading: Double
    var rate: Double
    var turn: Double

    static let slowing = 3.0

    func camera(at t: Double) -> FilmCamera {
        let elapsed = max(t - start, 0)
        let away = rate * Self.slowing * (1 - exp(-elapsed / Self.slowing))
        let turned = turn * FlightPace.smoothstep(elapsed / TripFlight.endGlideSeconds)
        return TripFlight.camera(looking: target, height: 0, distance: distance * exp(away), pitch: pitch, heading: heading + turned)
    }
}

enum LineGrowth: Sendable {
    case table(start: Double, step: Double, tips: [Double])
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
            if tips[index + 1] == 1, 1 - tips[index] > 0.05 { return (tips[index], 1) }
            let fraction = x - Double(index)
            return (tips[index] + (tips[index + 1] - tips[index]) * fraction, 1)
        }
    }
}
