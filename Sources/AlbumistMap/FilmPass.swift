import Foundation
import AlbumistCore

/// A side place the film passes without landing (film review 4.12.2026, probe „Streiflicht“: „keine Landung, sondern im
/// Vorbeiflug eine Postkarte (2,2 s, 58 % der Breite) neben der Lichtlinie mit „Ort · Tag“ darunter“): the camera glides
/// on low over the way, slows over the place without coming down, and the place's photo stands beside the line as a
/// postcard while it passes, growing out of the place's dot and going back into it. A probe for Fuchs; off in the app.
public struct FilmPostcard: Hashable, Sendable {
    public var stop: Int
    /// 0 the place's dot on the map, 1 the postcard beside it (already eased).
    public var growth: Double
    /// The place and its day under it (0 ... 1).
    public var caption: Double
    /// Whether it stands left of its place: the line comes and goes on the side the camera turns to, so the postcard
    /// stands on the other (`FilmPass.left`).
    public var left: Bool

    /// The postcard's width as a share of the screen's, and its shape: a landscape postcard.
    public static let widthShare = 0.58
    public static let aspect = 1.5
    /// How much of the postcard reaches over its place to the line's side, as a share of its width.
    public static let overPlace = 0.25
    /// Points between the place's dot and the postcard with its words, and from the screen's sides.
    public static let gap = 16.0
    public static let margin = 16.0

    /// Where the postcard stands on a screen `screen.width` × `screen.height` points: above its place at `origin` with
    /// `words` points for the place and its day under it, most of it on the side away from the line, inside the screen's
    /// sides; below the place where the top (`top` points kept free for the film's buttons) leaves no room.
    public static func place(origin: (x: Double, y: Double), left: Bool, screen: (width: Double, height: Double), words: Double,
                             top: Double) -> PhotoPair.Rect {
        let width = screen.width, height = screen.height
        let w = width * widthShare, h = w / aspect
        let reach = w * overPlace
        let x = min(max(left ? origin.x + reach - w : origin.x - reach, margin), max(width - margin - w, margin))
        let above = origin.y - gap - words - h
        let y = above >= top ? above : min(origin.y + gap, height - margin - words - h)
        return PhotoPair.Rect(x: x, y: y, width: w, height: h)
    }
}

/// The two flights past a side place (`TripFlight.passing`): in to it, staying up over it, and on from there.
struct FilmPass: Sendable {
    var into: FlightPath
    var onward: FlightPath
    /// The compass direction the camera looks in over the place: halfway between the two legs, so it turns evenly
    /// through the pass and never at once.
    var heading: Double
    /// The trip turns clockwise there: the line lies right of the place, the postcard stands left of it.
    var left: Bool
}

extension TripFlight {
    /// The postcard begins this long before the camera is over its place (the line reaches it), stands `passSeconds`
    /// in all, growing out of the dot in `passIn` and going back into it in `passOut`; its words come `passWordsIn`
    /// after it and go before it shrinks.
    static let passLead = 0.3
    static let passSeconds = 2.2
    static let passIn = 0.35
    static let passOut = 0.45
    static let passWordsIn = 0.25
    /// The words stand at least a second for every this many of their characters, from showing fully until they begin
    /// to go (second check of #120, 4.12.2026: „Castellina in Chianti · Tag 18“ stood 1.0 s, 30 characters a second,
    /// where 17 is the usual limit for subtitles) ...
    static let postcardReading = 17.0

    /// ... so the postcard of a side place whose words have `letters` characters stands `passSeconds`, longer where its
    /// words need it.
    static func passCard(letters: Int) -> Double {
        max(passSeconds, 3 * passWordsIn + passOut + Double(max(letters, 0)) / postcardReading)
    }

    /// How much longer than with short words the camera waits over a side place whose words have `letters` characters,
    /// at rest there as at the end of its flight in: the postcard then goes as far along the flight on as with short
    /// words. Standing longer while the camera flies on, it would stand where its place has gone: 1.5 to 2.5 s after the
    /// camera was over it, the place leaves the screen on the test trips (Linux 12.12.2026).
    static func passHold(letters: Int) -> Double { passCard(letters: letters) - passSeconds }

    /// The camera stays up over a side place: this share of the lower cruise of its two legs (`cruiseHeight`), never
    /// lower than this many times a landing.
    static let passHeight = 0.9
    static let passLowest = 1.2
    /// Side places from this many stops on (the probe's rule: „ab 5 Orten“), at most every `passEvery`-th stop.
    static let passFewestStops = 5
    static let passEvery = 3

    /// The rule for side places (probe „Streiflicht“): from five stops on, the places with the fewest photos, never
    /// a favourite, never the first or the last, never two in a row, at most a third of the stops. `photos`: each stop's
    /// number of photos; `keep`: stops that land in any case (two photos, the high point).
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

    /// The postcard of the side place the camera passes at `t`, while it shows.
    func postcard(at t: Double) -> FilmPostcard? {
        guard let index = visits.firstIndex(where: { $0.pass?.contains(t) ?? false }), let card = visits[index].pass else { return nil }
        let out = card.upperBound - Self.passOut
        let growth = t < out ? FlightPace.smootherstep((t - card.lowerBound) / Self.passIn)
            : 1 - FlightPace.smootherstep((t - out) / Self.passOut)
        let caption = Self.fade(t, in: card.lowerBound + Self.passWordsIn, Self.passWordsIn, out: out, Self.passWordsIn)
        return FilmPostcard(stop: index, growth: growth, caption: caption, left: passLeft[index] ?? true)
    }
}

extension FilmPlanner {
    /// The flights past side place `p`, if it can be passed: both its legs cruise (`TripFlight.cruisePath`) and the
    /// camera stays above a landing's height over it.
    static func pass(at p: Int, stops: [TripFlight.Stop], landingWidth: Double) -> FilmPass? {
        guard p > 0, p + 1 < stops.count else { return nil }
        let a = stops[p - 1].coordinate, b = stops[p].coordinate, c = stops[p + 1].coordinate
        let before = GeoMath.distance(a, b), after = GeoMath.distance(b, c)
        guard before < Film.cruiseLongest, after < Film.cruiseLongest else { return nil }
        let extent = FilmLens.extentPerDistance
        let width = Film.passHeight * Film.cruiseHeight * min(before, after) * extent
        guard width >= Film.passLowest * landingWidth else { return nil }
        let into = FlightPath(from: a, width: landingWidth, to: b, width: width, rho: Film.cruiseRho,
                              cruise: Film.cruiseHeight * before * extent)
        let onward = FlightPath(from: b, width: width, to: c, width: landingWidth, rho: Film.cruiseRho,
                                cruise: Film.cruiseHeight * after * extent)
        guard into.glideShares != nil, onward.glideShares != nil else { return nil }
        let arriving = into.bearing(along: 1)
        let turn = FilmCamera.turn(from: arriving, to: onward.bearing(along: 0))
        return FilmPass(into: into, onward: onward, heading: FilmCamera.normalized(arriving + turn / 2), left: turn >= 0)
    }

    /// The side places of `passing` the film can pass (`pass(at:stops:landingWidth:)`): never one of `landing` (a stop
    /// with two photos, the high point, the photo standing whole first), next to a time jump, or right after another side
    /// place.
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

    /// The flight in to side place `p` from the stop before it (leaving at `start`), and the flight on from it as soon
    /// as the camera is over it (after its long words, `TripFlight.passHold(letters:)`): in, it cruises like every leg but
    /// stays up over the place and slows to it, turning to look halfway between the legs; on, it gathers speed from there
    /// and lands at the next stop.
    mutating func passFlights(_ pass: FilmPass, at p: Int, start: Double) -> (into: FilmFlight, onward: FilmFlight) {
        let before = stops[p - 1], stop = stops[p], after = stops[p + 1]
        let pace = Film.cruisePace(stops: stops.count)
        func seconds(_ path: FlightPath) -> Double { min(max(path.pathLength / pace, bounds.lowerBound), bounds.upperBound) }
        let inTime = seconds(pass.into)
        var into = FilmFlight(role: .leg, path: pass.into, pace: Film.pace(pass.into, seconds: inTime, endRate: 0), start: start,
                              duration: inTime, fromHeight: before.height, toHeight: stop.height, heading: nil, pitch: cruisePitch)
        into.endBearing = pass.heading
        follow(&into, track: routeLeg(from: p - 1), seconds: seconds) { Film.pace($0, seconds: $1, endRate: 0) }
        keepLimits(&into) { Film.pace($0, seconds: $1, endRate: 0) }
        lastTurn = nil
        plan.lines.append(Film.legGrowth(into))
        let outTime = seconds(pass.onward)
        let hold = Film.passHold(letters: postcardLengths[p] ?? 0)
        var onward = FilmFlight(role: .leg, path: pass.onward, pace: Film.landingPace(pass.onward, seconds: outTime), start: into.end + hold,
                                duration: outTime, fromHeight: stop.height, toHeight: after.height, heading: nil, pitch: cruisePitch)
        onward.startBearing = pass.heading
        follow(&onward, track: routeLeg(from: p), seconds: seconds) { Film.landingPace($0, seconds: $1) }
        keepLimits(&onward) { Film.landingPace($0, seconds: $1) }
        turning(&onward, at: p + 1)
        plan.lines.append(Film.legGrowth(onward))
        return (into, onward)
    }

    /// A side place next after stop `index`'s photo (`visit`, from its `shrink`): no photo there to load the flight on
    /// under, so the hidden map visits that flight's views here too, before the flight in (returned).
    mutating func passNext(_ pass: FilmPass, after index: Int, visit: TripFlight.Visit) -> FilmFlight {
        let (into, onward) = passFlights(pass, at: index + 1, start: visit.shrink)
        passOnward = onward
        plan.shots.append(TimedShot(start: visit.dark, shot: .still(into.camera(at: into.start))))
        plan.preloads.append(FilmPreload(start: visit.dark, reveal: visit.fall, views: Film.preloadViews(onward, most: Film.preloadMostViews / 2)
                                             + Film.preloadViews(into, most: Film.preloadMostViews / 2)))
        plan.shots.append(TimedShot(start: visit.shrink, shot: .flight(into)))
        return into
    }

    /// Side place `p`: the camera over it at the end of `arriving`, the postcard while it passes, and the flight on
    /// (`onward`, returned), which starts at once.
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
