import Foundation
import AlbumistCore

/// A time jump over a long leg (Fable 2.12.2026, idea 3 „Zeitsprung für lange Etappen“, FABLE-IDEEN.md, Phase 2,
/// Schritt 4: „0 bis 2 s Abflug entlang der Linie. 2,0 bis 2,6 s legt sich ein weicher, heller Schleier im Ton der Reise
/// über das Bild, darin die Zeile „Zwei Tage später · 900 km“. 2,6 bis 5,5 s gibt er den Anflug frei“; Schritt 7: „nur
/// über etwa 300 km, höchstens zweimal je Film, hell statt dunkel“): the film cuts the leg like a film, instead of
/// rising until both ends show. The camera leaves low along the line as on a cruise, the veil covers the picture while
/// the camera goes to the approach, and the film shows the map again once it has drawn it.
public struct FilmJump: Hashable, Sendable {
    /// The leg of `TripFlight.route` it jumps over, and the stops it leaves and comes to.
    public var leg: Int
    public var from: Int
    public var to: Int
    /// The way between the two stops (metres): „900 km“.
    public var meters: Double
    /// The veil begins to come (the end of the departure) ...
    public var start: Double
    /// ... covers all, and the camera is at the approach ...
    public var cut: Double
    /// ... begins to go, the map showing again (one of `TripFlight.reveals`: the film waits here until the map is drawn) ...
    public var reveal: Double
    /// ... and is gone.
    public var end: Double

    /// How much the veil covers at `t` (0 ... 1).
    public func veil(at t: Double) -> Double {
        guard t > start, t < end else { return 0 }
        let coming = FlightPace.smoothstep((t - start) / (cut - start))
        let going = 1 - FlightPace.smoothstep((t - reveal) / (end - reveal))
        return min(coming, going)
    }

    /// How much its line shows at `t` (0 ... 1): it comes just after the veil and fades out before the veil opens,
    /// never stronger than the veil, so the words never stand over the map.
    public func line(at t: Double) -> Double {
        let coming = FlightPace.smoothstep((t - start - TripFlight.jumpLineDelay) / TripFlight.jumpLineFade)
        let going = 1 - FlightPace.smoothstep((t - reveal) / TripFlight.jumpLineOut)
        return min(max(coming, 0), max(going, 0), 1, veil(at: t))
    }
}

/// The time jump under way (`FilmFrame.jumpLine`): which, and how much the line in its veil shows (0 ... 1).
public struct FilmJumpLine: Hashable, Sendable {
    public var jump: Int
    public var opacity: Double
}

extension TripFlight {
    // MARK: Time jump (Fable's idea 3)

    /// A leg this long or longer jumps (Fable, Schritt 7: „nur über etwa 300 km“; a leg up to 300 km cruises,
    /// `cruiseLongest`) ...
    static let jumpShortest = cruiseLongest
    /// ... at most this many in a film, the longest (Schritt 7: „höchstens zweimal je Film“); the others keep Build 58's
    /// arc.
    static let jumpsMost = 2
    /// The departure until the veil comes, as Fable times it („0 bis 2 s Abflug“) ...
    static let jumpDeparture = 2.0
    /// ... the veil covers all after this (soft, not a flash: Fable, „Ein schneller dunkler Wechsel wirkte … wie ein
    /// Blitz … Also hell, weich“) ...
    static let veilIn = 0.25
    /// ... the map shows again this long after it began to come (extended from 0.6 to 1.1 s so laypeople can read the
    /// line comfortably and the map gets extra time to draw under the veil) ...
    static let jumpCover = 1.1
    /// ... it goes in this time ...
    static let veilOut = 0.7
    /// The line fades out in this time once the veil begins to open, before the map shows clearly behind it.
    static let jumpLineOut = 0.25
    /// ... and the camera lands this long after the map showed again („2,6 bis 5,5 s gibt er den Anflug frei“).
    static let jumpApproach = 2.9
    /// The departure and the approach fly as the first and last seconds of a cruise this long (Fable's idea 2): the
    /// camera rises only briefly, to 11 km, and flies along the line before the veil (T4b „kurz steigen“, T4c „2 s
    /// Abflug entlang der Linie … Spart Höhe, Zeit und Kartenkacheln“), the target coming into view ahead. With 40 km the
    /// departure only rose, to 21 km, its light under the start's marker until shortly before the veil (Mac proof run
    /// 47019949987, blind critique 3.12.2026); with this length and `jumpRampIn` the light is near half a picture along
    /// when the veil comes. Lower, the correction of where Apple aims (`FilmFollow`) no longer keeps the line's end near
    /// the middle on the way down (Linux 3.12.2026: 12 km, 54 points off where 49 are allowed).
    static let jumpCruise = 14_000.0
    /// The departure gathers speed over this share of its cruise's time (a leg's cruise: `cruiseRamps`), so it is on its
    /// way along the line by the time the photo has gone back.
    static let jumpRampIn = 0.08
    /// The line in the veil comes this long after the veil and in this time (then it goes with the veil).
    static let jumpLineDelay = 0.05
    static let jumpLineFade = 0.25

    /// The legs between stops (by the stop they leave) that jump: the `jumpsMost` longest of `jumpShortest` or more.
    static func jumpingLegs(_ stops: [Stop]) -> Set<Int> {
        let long = stops.indices.dropLast().filter { GeoMath.distance(stops[$0].coordinate, stops[$0 + 1].coordinate) >= jumpShortest }
        let longest = long.sorted {
            GeoMath.distance(stops[$0].coordinate, stops[$0 + 1].coordinate) > GeoMath.distance(stops[$1].coordinate, stops[$1 + 1].coordinate)
        }
        return Set(longest.prefix(jumpsMost))
    }

    /// The line of a leg that jumps: during the departure the point the camera looks at, under the veil the rest of the
    /// way up to the approach's, then the approach's to the stop (`legGrowth`: never ahead of the camera).
    static func jumpGrowth(departure: FilmFlight, approach: FilmFlight, share: Double, cut: Double) -> LineGrowth {
        let duration = approach.end - departure.start
        let count = max(Int((duration * 120).rounded(.up)), 1)
        let step = max(duration / Double(count), 1e-9)
        var tips: [Double] = []
        tips.reserveCapacity(count + 1)
        var tip = 0.0
        for index in 0..<count {
            let t = departure.start + Double(index) * step
            let along = t < cut ? departure.spot(at: t).along * share : 1 - (1 - approach.spot(at: t).along) * share
            tip = min(1, max(tip, along))
            tips.append(tip)
        }
        tips.append(1)
        return .table(start: departure.start, step: step, tips: tips)
    }
}

/// The flights of a time jump (`FilmPlanner.jumpFlights`): the departure, the approach, and the jump itself.
struct FilmJumpFlights {
    var departure: FilmFlight
    var approach: FilmFlight
    var jump: FilmJump
}

extension FilmPlanner {
    /// The time jump from stop `index` to the next one, from `start` (the photo going back): the departure, the
    /// approach, the jump itself, and the line.
    mutating func jumpFlights(from index: Int, start: Double) -> FilmJumpFlights {
        let stop = landed(index), target = landed(index + 1)
        let leg = plan.lines.count
        let way = route.legs[leg]
        let meters = GeoMath.distance(stops[index].coordinate, stops[index + 1].coordinate)
        let share = min(Film.jumpCruise / max(meters, 1), 0.5)
        func stand(_ along: Double) -> TripFlight.Stop {
            TripFlight.Stop(coordinate: way.point(along: along), height: stop.height + (target.height - stop.height) * along)
        }
        let out = stand(share), back = stand(1 - share)
        let veil = start + Film.jumpDeparture
        let cut = veil + Film.veilIn, reveal = veil + Film.jumpCover
        let landing = reveal + Film.jumpApproach
        // The first seconds of a cruise out along the line, the last of one in to the target.
        func cruise(_ role: FilmFlight.Role, from a: TripFlight.Stop, to b: TripFlight.Stop, start: Double?, end: Double?) -> FilmFlight {
            let path = Film.cruisePath(from: a, to: b, width: landingWidth)
                ?? FlightPath(from: a.coordinate, width: landingWidth, to: b.coordinate, width: landingWidth, rho: Film.cruiseRho)
            let time = min(max(path.pathLength / Film.cruisePace(stops: stops.count), bounds.lowerBound), bounds.upperBound)
            let pace = Film.landingPace(path, seconds: time, rampIn: role == .departure ? Film.jumpRampIn : nil)
            return FilmFlight(role: role, path: path, pace: pace, start: start ?? (end ?? 0) - time,
                              duration: time, fromHeight: a.height, toHeight: b.height, heading: nil, pitch: cruisePitch)
        }
        let departure = cruise(.departure, from: stop, to: out, start: start, end: nil)
        var approach = cruise(.approach, from: back, to: target, start: nil, end: landing)
        turning(&approach, at: index + 1)
        plan.lines.append(Film.jumpGrowth(departure: departure, approach: approach, share: share, cut: cut))
        let jump = FilmJump(leg: leg, from: index, to: index + 1, meters: meters, start: veil, cut: cut, reveal: reveal,
                            end: reveal + Film.veilOut)
        return FilmJumpFlights(departure: departure, approach: approach, jump: jump)
    }

    /// The time jump after stop `index`'s photo (`visit`, from its `shrink`): under the photo the hidden map visits the
    /// departure and the approach. Under the veil the camera waits where the approach shows again: the map draws that
    /// picture (the camera given to it stands still there, `FilmPlayback`), and the map shows again once it has drawn it.
    /// Returns the approach.
    mutating func jumpNext(after index: Int, visit: TripFlight.Visit) -> FilmFlight {
        let flights = jumpFlights(from: index, start: visit.shrink)
        let departure = flights.departure, approach = flights.approach, jump = flights.jump
        plan.shots.append(TimedShot(start: visit.dark, shot: .still(departure.camera(at: departure.start))))
        plan.preloads.append(FilmPreload(start: visit.dark, reveal: visit.fall,
                                         views: jumpPreloadViews(departure: departure, approach: approach, jump: jump)))
        plan.shots.append(TimedShot(start: visit.shrink, shot: .flight(departure)))
        plan.shots.append(TimedShot(start: jump.cut, shot: .still(approach.camera(at: jump.reveal))))
        plan.shots.append(TimedShot(start: jump.reveal, shot: .flight(approach)))
        plan.reveals.append(jump.reveal)
        plan.jumps.append(jump)
        return approach
    }

    /// What the hidden map visits under the photo before a jump (Fable: „Das Ziel muss schon unter dem Foto davor
    /// vorgeladen sein“): the departure's start, the approach's views from where the map shows it again, the departure's
    /// up to the veil, and last the departure's start again, the picture the photo goes back into.
    func jumpPreloadViews(departure: FilmFlight, approach: FilmFlight, jump: FilmJump) -> [FilmCamera] {
        let leaving = Film.preloadViews(departure, to: jump.cut, most: Film.preloadMostViews / 2)
        let coming = Film.preloadViews(approach, from: jump.reveal, most: Film.preloadMostViews / 2)
        return [leaving[0]] + coming.dropLast() + leaving.dropFirst()
    }
}
