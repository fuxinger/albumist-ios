import Foundation
import AlbumistCore

public struct FilmPostcard: Hashable, Sendable {
    public var stop: Int
    public var growth: Double
    public var caption: Double
    public var left: Bool
    public var progress: Double = 0.5
    /// How far it has flown back into its place, where it becomes the round photo on the map: 0 hovering, 1 there.
    public var into: Double = 0

    public static let widthShare = 0.58
    public static let aspect = 1.5
    public static let overPlace = 0.25
    public static let gap = 16.0
    public static let margin = 16.0

    public static func place(origin: (x: Double, y: Double), left: Bool, screen: (width: Double, height: Double), words: Double,
                             top: Double, bottomClearance: Double = 0) -> PhotoPair.Rect {
        let width = screen.width, height = screen.height
        let w = width * widthShare, h = w / aspect
        let reach = w * overPlace
        let x = min(max(left ? origin.x + reach - w : origin.x - reach, margin), max(width - margin - w, margin))
        let maxY = max(height - max(margin, bottomClearance) - words - h, top)
        let above = origin.y - gap - words - h
        let y = above >= top ? min(above, maxY) : min(origin.y + gap, maxY)
        return PhotoPair.Rect(x: x, y: y, width: w, height: h)
    }
}

struct FilmPass: Sendable {
    var into: FlightPath
    var onward: FlightPath
    var heading: Double
    var left: Bool
}

extension TripFlight {
    static let passLead = 0.3
    static let passSeconds = 2.2
    static let passIn = 0.35
    static let passOut = 0.45
    static let passWordsIn = 0.25
    /// The print flies back into its place in this long, as the photos of a stop do.
    static let passInto = 0.5
    static let postcardReading = 17.0

    static func passCard(letters: Int) -> Double {
        let effective = letters > 0 ? letters + 2 : 0
        return max(passSeconds, 3 * passWordsIn + passOut + Double(effective) / postcardReading)
    }

    static func passHold(letters: Int) -> Double { passCard(letters: letters) - passSeconds }

    static let passHeight = 0.9
    static let passLowest = 1.2
    static let passFewestStops = 5
    static let passEvery = 3

    public static func sidePlaces(photos: [Int], favorites: Set<Int> = [], keep: Set<Int> = []) -> Set<Int> {
        let count = photos.count
        guard count >= passFewestStops else { return [] }
        let candidates = (1..<(count - 1)).filter { !favorites.contains($0) && !keep.contains($0) }
            .sorted { photos[$0] != photos[$1] ? photos[$0] < photos[$1] : $0 < $1 }
        var chosen: Set<Int> = []
        for stop in candidates where chosen.count < count / passEvery {
            guard !chosen.contains(stop - 1), !chosen.contains(stop + 1) else { continue }
            chosen.insert(stop)
        }
        return chosen
    }

    func postcard(at t: Double) -> FilmPostcard? {
        guard let index = visits.firstIndex(where: { $0.pass?.contains(t) ?? false }), let card = visits[index].pass else { return nil }
        let out = card.upperBound - Self.passOut
        let growth = t < out ? FlightPace.smootherstep((t - card.lowerBound) / Self.passIn)
            : 1 - FlightPace.smootherstep((t - out) / Self.passOut)
        let caption = Self.fade(t, in: card.lowerBound + Self.passWordsIn, Self.passWordsIn, out: out, Self.passWordsIn)
        let span = max(card.upperBound - card.lowerBound, 0.01)
        let u = min(max((t - card.lowerBound) / span, 0), 1)
        return FilmPostcard(stop: index, growth: growth, caption: caption, left: passLeft[index] ?? true, progress: u,
                            into: FlightPace.smootherstep((t - card.upperBound + Self.passInto) / Self.passInto))
    }
}

extension FilmPlanner {
    static func pass(at p: Int, stops: [TripFlight.Stop], landingWidth: Double,
                     fromWidth: Double? = nil, toWidth: Double? = nil) -> FilmPass? {
        guard p > 0, p + 1 < stops.count else { return nil }
        let a = stops[p - 1].coordinate, b = stops[p].coordinate, c = stops[p + 1].coordinate
        let before = GeoMath.distance(a, b), after = GeoMath.distance(b, c)
        guard before < Film.cruiseLongest, after < Film.cruiseLongest else { return nil }
        let extent = FilmLens.extentPerDistance
        let width = Film.passHeight * Film.cruiseHeight * min(before, after) * extent
        guard width >= Film.passLowest * landingWidth else { return nil }
        let into = FlightPath(from: a, width: fromWidth ?? landingWidth, to: b, width: width, rho: Film.cruiseRho,
                              cruise: Film.cruiseHeight * before * extent)
        let onward = FlightPath(from: b, width: width, to: c, width: toWidth ?? landingWidth, rho: Film.cruiseRho,
                                cruise: Film.cruiseHeight * after * extent)
        guard into.glideShares != nil, onward.glideShares != nil else { return nil }
        let arriving = into.bearing(along: 1)
        let turn = FilmCamera.turn(from: arriving, to: onward.bearing(along: 0))
        return FilmPass(into: into, onward: onward, heading: FilmCamera.normalized(arriving + turn / 2), left: turn >= 0)
    }

    static func passes(_ passing: Set<Int>, stops: [TripFlight.Stop], landingWidth: Double, landing: Set<Int>) -> [Int: FilmPass] {
        let jumping = Film.jumpingLegs(stops)
        var passes: [Int: FilmPass] = [:]
        for p in passing.sorted() {
            guard !landing.contains(p), passes[p - 1] == nil, !jumping.contains(p - 1), !jumping.contains(p),
                  let pass = pass(at: p, stops: stops, landingWidth: landingWidth) else { continue }
            passes[p] = pass
        }
        return passes
    }

    /// The tilt of a flight past a small place, from or to the stop at `index`. At a high point the camera comes down to
    /// 320 m (`stopLandingWidth`), and it tilts all the way there: until 22.12.2026 only between 2,580 and 1,450 m, which it
    /// passes in 0.3 s, so the picture tipped by 15° at once just as the zoom ran fastest (recording 51023099073, 46.4 and
    /// 59.7 s: 71 and 85° a second, everywhere else in the film's flights at most 32).
    func passPitchPlan(_ index: Int) -> PitchPlan {
        var plan = cruisePitchPlan(highlightEndpoint: isHighlightStop(index))
        if isHighlightStop(index), hasDetailed3D(index) {
            plan.closeLow = Film.passed3DLandingPitch
            plan.closeLowDistance = Film.detailed3DLandingDistance
        }
        return plan
    }

    mutating func passFlights(_ basePass: FilmPass, at p: Int, start: Double) -> (into: FilmFlight, onward: FilmFlight) {
        let before = landed(p - 1), stop = stops[p], after = landed(p + 1)
        let fromWidth = stopLandingWidth(p - 1), toWidth = stopLandingWidth(p + 1)
        var resolved = Self.pass(at: p, stops: stops, landingWidth: landingWidth, fromWidth: fromWidth, toWidth: toWidth) ?? basePass
        resolved.into = resolved.into.leading(from: before.coordinate, to: stop.coordinate)
        resolved.onward = resolved.onward.leading(from: stop.coordinate, to: after.coordinate)
        let pace = Film.cruisePace(stops: stops.count) * (combined ? Film.bridgePaceBoost : 1.0)
        let inLower = combined ? max(bounds.lowerBound * 0.68, 1.8) : bounds.lowerBound
        let outLower = combined ? max(bounds.lowerBound * 0.85, 2.4) : bounds.lowerBound
        func inSeconds(_ path: FlightPath) -> Double { min(max(path.pathLength / pace, inLower), bounds.upperBound) }
        func outSeconds(_ path: FlightPath) -> Double { min(max(path.pathLength / pace, outLower), bounds.upperBound) }

        let hold = Film.passHold(letters: postcardLengths[p] ?? 0)
        let inPitch = passPitchPlan(p - 1)
        let inTime = inSeconds(resolved.into)
        var into = FilmFlight(role: .leg, path: resolved.into, pace: Film.pace(resolved.into, seconds: inTime, endRate: 0),
                              start: start, duration: inTime, fromHeight: before.height, toHeight: stop.height,
                              heading: nil, pitch: inPitch)
        into.endBearing = resolved.heading
        follow(&into, from: p - 1, seconds: inSeconds) { Film.pace($0, seconds: $1, endRate: 0) }
        keepLimits(&into) { Film.pace($0, seconds: $1, endRate: 0) }
        lastTurn = nil
        plan.lines.append(Film.legGrowth(into))

        let outPitch = passPitchPlan(p + 1)
        let outTime = outSeconds(resolved.onward)
        var onward = FilmFlight(role: .leg, path: resolved.onward, pace: Film.landingPace(resolved.onward, seconds: outTime),
                                start: into.end + hold, duration: outTime, fromHeight: stop.height, toHeight: after.height,
                                heading: nil, pitch: outPitch)
        onward.startBearing = resolved.heading
        follow(&onward, from: p, seconds: outSeconds) { Film.landingPace($0, seconds: $1) }
        keepLimits(&onward) { Film.landingPace($0, seconds: $1) }
        turning(&onward, at: p + 1)
        plan.lines.append(Film.legGrowth(onward))
        return (into, onward)
    }

    mutating func passNext(_ pass: FilmPass, after index: Int, visit: TripFlight.Visit) -> FilmFlight {
        let (into, onward) = passFlights(pass, at: index + 1, start: visit.shrink)
        passOnward = onward
        plan.shots.append(TimedShot(start: visit.dark, shot: .still(into.camera(at: into.start))))
        let half = Film.preloadMostViews / 2
        let intoViews = Film.preloadViews(into, most: half, edition: edition)
        let onwardViews = Film.preloadViews(onward, most: half, edition: edition)
        let orderedViews = Array(intoViews.dropLast()) + onwardViews + intoViews.suffix(1)
        plan.preloads.append(FilmPreload(start: visit.dark, reveal: visit.fall, views: orderedViews))
        plan.shots.append(TimedShot(start: visit.shrink, shot: .flight(into)))
        return into
    }

    mutating func passBy(_ p: Int, arriving: FilmFlight, dot: Double, onward: FilmFlight) -> FilmFlight {
        let arrival = arriving.end
        let card = (arrival - Film.passLead)...(arrival - Film.passLead + Film.passCard(letters: postcardLengths[p] ?? 0))
        let end = card.upperBound
        plan.visits.append(TripFlight.Visit(dot: dot, arrival: arrival, open: end, standing: end, growing: end, full: end, shrink: end,
                                            closed: end, dark: end, light: end, pair: nil, slide: end, slid: end, fall: end, filling: nil,
                                            pass: card))
        plan.shots.append(TimedShot(start: onward.start, shot: .flight(onward)))
        return onward
    }
}
