import Foundation
import AlbumistCore

/// A landing that takes its time (Fuchs 22.12.2026, a recording to look at): the film's high point, the places Apple has in 3D, and
/// where the first photo shows a sight. The camera goes on down there („Ja immer wenn viel 3D ist oder eine Sehenswürdigkeit/
/// Highlight kann man runter“). First the map alone with the place's name written large, then the place's best photo by itself, its
/// subject in front of the name where the photo carries it (`FilmCutout`), then the fan with the others.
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
    static let high = FilmShowcase(map: 2.6, alone: 3.6, fan: 3.8, leaves: 3.2)
    /// At any other sight: a trip may have many, so hardly longer than an ordinary landing, the camera still going down behind the
    /// photo as it comes.
    static let sight = FilmShowcase(map: 1.4, alone: 2.4, fan: 3.0, leaves: 2.7)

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

/// The camera's way on after it landed: on down, over houses Apple has in 3D between them and tilted far, while it goes slowly round
/// the place. It takes up the landing's own speed, so nothing stops in between.
struct FilmDive: Sendable {
    struct State: Sendable {
        var distance: Double
        var pitch: Double
        /// Degrees round the place since the landing.
        var turned: Double
    }

    /// So far away what stands behind the place still shows in full, over its name: at the Ponte Vecchio Florence's whole cathedral,
    /// 600 m on (from 780 m the top of its dome was cut off).
    var distance = 1_000.0
    var pitch = 67.0
    /// Down to there, and sooner tilted there: what stands behind the place rises over the roofs while the map shows alone.
    var seconds = 5.0, tilts = 2.6
    /// Round the place in degrees a second (positive: clockwise), reached after `gathers` seconds.
    var orbit: Double
    static let gathers = 1.2

    /// Where the map is a picture from above on its ground, a cathedral lies flat: down until it just fills the width (Siena's, 90 m,
    /// at the high point; from 300 m its ends were cut off), and tilted less. Not nearer than this: from 430 m on Apple's map asks for
    /// its next finer pictures, and over Siena one of them is missing, a grey square for 4 s in both recordings (51206631729 and
    /// 51212497430: grey at 430 m, back at 440 m). A tenth more for the larger iPhones, whose maps change sooner.
    static func toSight(orbit: Double) -> FilmDive { FilmDive(distance: 520, pitch: 50, seconds: 4.0, tilts: 3.0, orbit: orbit) }
    /// At a high point without a sight: open country is less sharp from close by.
    static func toHighPoint(orbit: Double) -> FilmDive { FilmDive(distance: 600, pitch: 50, seconds: 4.0, tilts: 3.0, orbit: orbit) }

    /// So far it goes round the place at least and at most, in degrees (`Drift.circle`).
    static let shortestWay = 30.0, longestWay = 120.0
    /// The landing before it still comes closer this fast (share of its distance a second).
    static let landingZoom = 0.22

    /// The dive from a landing at `from` metres, tilted by `tilt` degrees and still coming closer at `rate`: tilting slower the farther
    /// away that is. Apple's map tilts far only near the ground (`FilmLens.maximumPitch`); held at that limit and let go below it
    /// the camera would tip by 8° at once.
    func paced(from: Double, tilt: Double, rate: Double) -> FilmDive {
        var dive = self
        while dive.tilts < seconds, stride(from: 0, through: seconds, by: 1.0 / 60).contains(where: {
            dive.tilted($0, from: tilt) > FilmDive.steepest(at: dive.away($0, from: from, rate: rate)) - 0.5
        }) { dive.tilts += 0.1 }
        return dive
    }

    /// `elapsed` seconds after that landing.
    func state(_ elapsed: Double, from: Double, tilt: Double, rate: Double) -> State {
        let t = max(elapsed, 0), now = away(t, from: from, rate: rate)
        return State(distance: now, pitch: min(tilted(t, from: tilt), max(FilmDive.steepest(at: now), tilt)),
                     turned: orbit * (t < Self.gathers ? t * t / (2 * Self.gathers) : t - Self.gathers / 2))
    }

    private static func steepest(at distance: Double) -> Double { FilmLens.maximumPitch(at: distance) - TripFlight.pitchBelowApple }

    private func tilted(_ t: Double, from tilt: Double) -> Double { tilt + (pitch - tilt) * FlightPace.smoothstep(t / tilts) }

    /// How far away `t` seconds after the landing: on Hermite's curve, off at the landing's rate, at rest at the end.
    private func away(_ t: Double, from: Double, rate: Double) -> Double {
        let x = min(max(t / seconds, 0), 1), whole = max(log(from / distance), 0)
        return from * exp(-whole * FlightPace.smoothstep(x) - min(rate, 3 * whole / seconds) * seconds * x * (1 - x) * (1 - x))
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

    /// What Apple's map needs to have of a dive before the camera comes there, until it leaves at `end` (`TripFlight.loadAhead`): its
    /// lowest view first, then the way there and round the place. Behind the photos nothing can be visited, and houses the map has
    /// not loaded yet are holes in the town (recording 51115406438).
    func diveViews(until end: Double) -> [FilmCamera] {
        guard let dive else { return [] }
        var views = [camera(at: min(start + dive.seconds, end))]
        for time in stride(from: start, through: end, by: 1.0 / 30) {
            let view = camera(at: time)
            if !views.contains(where: { TripFlight.isNearInDive($0, view) }) { views.append(view) }
        }
        return views
    }
}

extension FilmPlanner {
    /// How a landing shows its place when it takes its time; nil at every other.
    func showcase(_ index: Int) -> FilmShowcase? {
        guard edition == .journey, combined, wholeFirst != index else { return nil }
        if hasDetailed3D(index) { return .close }
        return isHighlightStop(index) ? .high : showsSight(index) ? .sight : nil
    }

    /// How the camera goes on down at such a landing; `orbit`: which way round.
    func dive(_ index: Int, orbit: Double) -> FilmDive? {
        guard showcase(index) != nil else { return nil }
        if hasDetailed3D(index) { return FilmDive(orbit: orbit) }
        return showsSight(index) ? .toSight(orbit: orbit) : .toHighPoint(orbit: orbit)
    }

    /// The pace of a flight to stop `index`: where the camera goes on down (`FilmDive`) it does not come to rest.
    func landingPace(to index: Int) -> (FlightPath, Double) -> FlightPace {
        let rate = showcase(index) != nil ? FilmDive.landingZoom : TripFlight.landingZoom
        return { TripFlight.pace($0, seconds: $1, endRate: rate) }
    }
}
