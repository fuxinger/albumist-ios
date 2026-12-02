import Foundation

/// The camera turning off the way as it comes down to each stop, around the point it looks at (`HeadingTurn`).
extension TripFlight {
    /// How far the camera turns off the way, around the point it looks at, as it comes down to a stop: the line then
    /// comes into the picture at a slant, and the mountains turn in 3D (Fuchs 2.12.2026, 16:09: "Die kammera könnte
    /// etwas schräger sein oder so variieren das es gut aussieht. Zum Beispiel bei einem stop etwas schräg Richtung
    /// Wegstrecke blicken"; 20° to 40° in the handover of the same day) ...
    static let landingTurnDegrees = 25.0
    /// ... from this share of the flight's time on, until this long after the landing: it still turns while the photo
    /// grows, slower and slower, never stopping at the landing (as the zoom, blind check 6, M4) ...
    static let landingTurnFrom = 0.3
    static let landingTurnAfter = 1.4
    /// ... and never faster than this, the way's own turn added (blind check v2, M6: at most 8° a second while the map
    /// shows). A turn that would be smaller than `smallestTurn` is left out.
    static let fastestTurn = 7.5
    static let smallestTurn = 6.0
    /// Where the trip goes on within this many degrees of the way the camera came, the camera turns to the other side
    /// than at the stop before (else towards where the trip goes on).
    static let straightOn = 10.0

    /// The turn as `flight` comes down to its stop: towards `onward` (the compass direction the trip goes on in from
    /// that stop), or, nearly straight on, to the other side than `before` (the turn at the stop before, in degrees).
    static func landingTurn(_ flight: FilmFlight, onward: Double, before: Double?) -> HeadingTurn? {
        let start = flight.start + landingTurnFrom * flight.duration
        let end = flight.end + landingTurnAfter
        let largest = min(landingTurnDegrees, (fastestTurn - flight.fastestBaseTurn) * (end - start) / 1.5)
        guard largest >= smallestTurn else { return nil }
        let towards = FilmCamera.turn(from: flight.baseHeading(at: flight.end), to: onward)
        let side: Double = abs(towards) >= straightOn ? (towards > 0 ? 1 : -1) : ((before ?? -1) > 0 ? -1 : 1)
        return HeadingTurn(start: start, end: end, degrees: side * largest)
    }

    /// Wow draft 3, "Durch deine Augen" (Fuchs 1.12.2026: stand where you took the photo, look where you looked): as
    /// `flight` comes down to its stop the camera turns towards the direction the stop's photo looks in (`photo`; at most
    /// `approachDegrees`, within `fastestTurn`), and from just before the landing it circles the place by `orbitDegrees`,
    /// on under the photo, ending about where the photo looks. Without the photo's direction it circles towards where the
    /// trip goes on (`onward`); nearly straight on, to the other side than at the stop before (`before`).
    static func arrivalTurns(_ flight: FilmFlight, photo: Double?, onward: Double, before: Double?) -> (turn: HeadingTurn?, orbit: HeadingTurn) {
        let landing = flight.end
        let base = flight.baseHeading(at: landing)
        let towards = photo.map { FilmCamera.turn(from: base, to: $0) } ?? FilmCamera.turn(from: base, to: onward)
        let side: Double = abs(towards) >= straightOn ? (towards > 0 ? 1 : -1) : ((before ?? -1) > 0 ? -1 : 1)
        // The circle goes as far towards the photo's direction as it may (20° to 30°), from 1.2 s before the landing.
        let degrees = min(max(abs(towards), orbitDegrees - 5), orbitDegrees + 5)
        let orbit = HeadingTurn(start: landing - 1.2, end: landing + orbitSeconds + 1.2, degrees: side * degrees)
        guard let photo else { return (nil, orbit) }
        // Before the circle: the rest of the way to the photo's direction.
        let start = flight.start + 0.15 * flight.duration, end = landing + 0.6
        let room = min(approachDegrees, max(wowFastestTurn - flight.fastestBaseTurn, 0) * max(end - start, 0) / 1.5)
        let rest = min(max(FilmCamera.turn(from: base + side * degrees, to: photo), -room), room)
        return (abs(rest) >= smallestTurn ? HeadingTurn(start: start, end: end, degrees: rest) : nil, orbit)
    }

    /// Wow draft 3: near the ground the camera may turn a little faster than high up (blind check v2, M6: 8° a second).
    static let wowFastestTurn = 12.0
}

/// The camera turning off the way around the point it looks at as it comes down to a stop (Fuchs 2.12.2026, 16:09: "Die
/// kammera könnte etwas schräger sein oder so variieren das es gut aussieht. Zum Beispiel bei einem stop etwas schräg
/// Richtung Wegstrecke blicken"): `degrees` in all, eased from `start` to `end`, which lies after the landing, so it
/// still turns slowly while the photo grows (no stop, as the landing's zoom: blind check 6, M4).
struct HeadingTurn: Hashable, Sendable {
    var start: Double
    var end: Double
    /// Clockwise, as seen from above (negative: anticlockwise).
    var degrees: Double

    func angle(at t: Double) -> Double {
        guard end > start else { return t >= end ? degrees : 0 }
        return degrees * FlightPace.smoothstep((t - start) / (end - start))
    }

    /// The fastest it turns, in degrees a second (smoothstep's steepest slope is 1.5).
    var fastest: Double { end > start ? 1.5 * abs(degrees) / (end - start) : 0 }
}
