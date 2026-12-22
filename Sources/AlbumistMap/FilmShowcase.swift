import Foundation
import AlbumistCore

/// A landing that takes its time (Fuchs 22.12.2026, a recording to look at): the film's high point, and the places Apple has
/// in 3D. First the map alone with the place's name written large, then the place's best photo by itself, its subject in front
/// of the name where the photo carries it (`FilmCutout`), then the fan with the others.
public struct FilmShowcase: Hashable, Sendable {
    /// Seconds from the landing until the photo comes ...
    public var map: Double
    /// ... it stands by itself, growing included ...
    public var alone: Double
    /// ... and all of them lie there.
    public var fan: Double
    /// The camera leaves the place this long before its photos do (`TripFlight.Visit.departs`).
    var leaves: Double

    /// Over houses in 3D the camera goes on down and round the place (`FilmDive`), and the photo waits for that.
    static let close = FilmShowcase(map: 3.0, alone: 3.5, fan: 3.5, leaves: 3.0)
    /// At a high point without them.
    static let high = FilmShowcase(map: 1.2, alone: 3.6, fan: 3.8, leaves: 2.4)

    /// The large name comes as the camera arrives, once the small one over the place has gone (`FilmApproach`).
    static let nameFrom = 0.3
    static let nameComes = 0.6
    static let nameGoes = 0.35
    /// The small one goes this long after the landing.
    static let approachGoes = 0.35
}

extension TripFlight.Visit {
    /// When the stop's further photos join the first one (`FilmStopFanLayout`).
    public var fanStart: Double { open + (show?.alone ?? FilmStopFanLayout.stageOneSeconds) }

    /// When the place's large name is settled at a landing that takes its time: from here on nothing about it changes any more,
    /// whatever is still being worked out.
    public var nameSettles: Double? { show == nil ? nil : arrival + FilmShowcase.nameFrom }

    /// How much the place's large name shows; `stays`: it has its room beside the photo or behind its subject, so it stays until
    /// the fan. Else it goes as the photo comes.
    public func largeName(at time: Double, stays: Bool) -> Double {
        guard let from = nameSettles else { return 0 }
        let end = stays ? fanStart - FilmShowcase.nameGoes / 2 : open
        return TripFlight.ramp(time, from: from, seconds: FilmShowcase.nameComes) * (1 - TripFlight.ramp(time, from: end, seconds: FilmShowcase.nameGoes))
    }

    /// How much of the line under the photo shows beside the large name, which already says where this is: from the fan on.
    public func captionBesideName(at time: Double) -> Double {
        show == nil ? 1 : TripFlight.ramp(time, from: fanStart, seconds: FilmShowcase.nameComes)
    }
}

extension TripFlight {
    /// Where the camera lands at `stop`: right where its best photo was taken where it takes its time (`FilmShowcase`), else
    /// `Stop.landing`.
    public func landing(at stop: Int) -> GeoCoordinate {
        visits.indices.contains(stop) && visits[stop].show != nil ? stops[stop].focusCoordinate : stops[stop].landing
    }
}

/// The camera's way on after it landed over houses Apple has in 3D: on down between them and tilted far, while it goes slowly
/// round the place. It takes up the landing's own speed, so nothing stops in between.
struct FilmDive: Sendable {
    struct State: Sendable {
        var distance: Double
        var pitch: Double
        /// Degrees round the place since the landing.
        var turned: Double
    }

    var distance = 780.0
    var pitch = 65.0
    var seconds = 5.0
    /// Round the place in degrees a second (positive: clockwise), reached after `gathers` seconds.
    var orbit: Double
    static let gathers = 1.2
    /// So far it goes round the place at least and at most, in degrees (`Drift.circle`).
    static let shortestWay = 40.0, longestWay = 120.0
    /// The landing before it still comes closer this fast (share of its distance a second).
    static let landingZoom = 0.3

    /// `elapsed` seconds after the landing at `from` metres, tilted by `tilt` degrees and still coming closer at `rate`.
    func state(_ elapsed: Double, from: Double, tilt: Double, rate: Double) -> State {
        let x = min(max(elapsed / seconds, 0), 1), whole = max(log(from / distance), 0)
        // Hermite's curve: off at the landing's rate, at rest at the end.
        let closer = whole * FlightPace.smoothstep(x) + min(rate, 3 * whole / seconds) * seconds * x * (1 - x) * (1 - x)
        let now = from * exp(-closer), ceiling = FilmLens.maximumPitch(at: now) - TripFlight.pitchBelowApple
        let t = max(elapsed, 0)
        return State(distance: now, pitch: min(tilt + (pitch - tilt) * FlightPace.smoothstep(x), max(ceiling, tilt)),
                     turned: orbit * (t < Self.gathers ? t * t / (2 * Self.gathers) : t - Self.gathers / 2))
    }
}

extension Drift {
    /// Lets the camera go round the place so that it looks where the next flight sets off, at `next` degrees, by the time it leaves
    /// (`end`); what is missing beyond the longest way it turns with that flight (`TripFlight.openCamera`).
    mutating func circle(toward next: Double, until end: Double) {
        guard let way = dive?.orbit else { return }
        let missing = FilmCamera.turn(from: heading + (turn?.angle(at: end) ?? 0), to: next)
        let whole = min(max(abs(missing), FilmDive.shortestWay), FilmDive.longestWay), left = (abs(missing) < 5 ? way : missing) < 0
        dive?.orbit = (left ? -whole : whole) / max(end - start - FilmDive.gathers / 2, 1)
    }
}

extension FilmPlanner {
    /// How a landing shows its place when it takes its time; nil at every other.
    func showcase(_ index: Int) -> FilmShowcase? {
        guard edition == .journey, combined, wholeFirst != index else { return nil }
        if hasDetailed3D(index) { return .close }
        return isHighlightStop(index) ? .high : nil
    }

    /// The pace of a flight to stop `index`: over houses in 3D it does not come to rest, the camera goes on down (`FilmDive`).
    func landingPace(to index: Int) -> (FlightPath, Double) -> FlightPace {
        let rate = hasDetailed3D(index) && showcase(index) != nil ? FilmDive.landingZoom : TripFlight.landingZoom
        return { TripFlight.pace($0, seconds: $1, endRate: rate) }
    }
}
