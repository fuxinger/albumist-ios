import Foundation
import AlbumistCore

/// The route as beginning A draws it on the paper, in points of the screen: where the map under the paper shows it
/// when the paper goes (`TripFlight.overview`), so the line lies exactly on the map.
public struct FilmPaperRoute: Hashable, Sendable {
    public struct Point: Hashable, Sendable {
        public var x: Double
        public var y: Double

        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }
    }

    /// The route through every stop, in order.
    public let points: [Point]
    /// Each stop's index in `points`.
    public let stops: [Int]
    /// The line's length on the screen up to each point.
    public let lengths: [Double]
    /// The place on the ground of each point: the app draws the paper where Apple's map shows these places
    /// (`placed(_:)`), not where the film's own lens has them.
    public let coordinates: [GeoCoordinate]
    /// Where each point lies on the film's route (`TripFlight.route`: its leg and the share of the leg): the app draws
    /// it where the map draws its own line there, off the coordinate alone by what the markers along the leg tell
    /// (`FilmLight.lift(at:lifts:shares:)`).
    public let spots: [FilmRun.Spot]
    /// The big trip (film review 4.12.2026, probe 5): the index in `points` of each place a leg passes without a stop of
    /// the film (`FilmRoute.Leg.placeShares`): a small dot each, and the places' count counts them too (`places(_:)`).
    public let vias: [Int]

    public init(points: [Point], stops: [Int], coordinates: [GeoCoordinate] = [], spots: [FilmRun.Spot] = [], vias: [Int] = []) {
        self.points = points
        self.stops = stops
        self.coordinates = coordinates
        self.spots = spots
        self.vias = vias
        var lengths: [Double] = []
        var length = 0.0
        for (index, point) in points.enumerated() {
            if index > 0 { length += hypot(point.x - points[index - 1].x, point.y - points[index - 1].y) }
            lengths.append(length)
        }
        self.lengths = lengths
    }

    public var total: Double { lengths.last ?? 0 }

    /// The same route at `points` (one for each of `coordinates`, where Apple's map draws them under the paper's camera,
    /// `TripFlight.paperCamera`): Fable „liegt genau auf der Karte“, and the film's own lens is a few points off far
    /// from the screen's middle (Mac run 47149867768, FILM_OPENING: up to 17 points at the top of the screen). Nil for
    /// points that do not fit.
    public func placed(_ points: [Point]) -> FilmPaperRoute? {
        guard points.count == self.points.count, points.count == coordinates.count,
              points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return nil }
        return FilmPaperRoute(points: points, stops: stops, coordinates: coordinates, spots: spots, vias: vias)
    }

    /// How far the farthest point of this route lies from the same point of `other`, in points (infinitely far when
    /// they do not have the same points).
    public func farthest(from other: FilmPaperRoute) -> Double {
        guard points.count == other.points.count else { return .infinity }
        return zip(points, other.points).map { hypot($0.x - $1.x, $0.y - $1.y) }.max() ?? 0
    }

    /// `share` of the way from this route to `other` (0 ... 1), point by point; `other` itself when they do not have the
    /// same points.
    public func blended(to other: FilmPaperRoute, _ share: Double) -> FilmPaperRoute {
        let k = min(max(share, 0), 1)
        guard k < 1, points.count == other.points.count else { return other }
        let points = zip(points, other.points).map { a, b in Point(x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k) }
        return FilmPaperRoute(points: points, stops: other.stops, coordinates: other.coordinates, spots: other.spots, vias: other.vias)
    }

    /// The line drawn when `share` of its length is: its points up to the light's point, which is the last.
    public func drawn(_ share: Double) -> [Point] {
        guard let first = points.first else { return [] }
        let length = min(max(share, 0), 1) * total
        guard length > 0 else { return [first] }
        var drawn = [first]
        for index in points.indices.dropFirst() {
            if lengths[index] <= length {
                drawn.append(points[index])
                continue
            }
            let before = lengths[index - 1], piece = lengths[index] - before
            let x = piece > 0 ? (length - before) / piece : 0
            let a = points[index - 1], b = points[index]
            drawn.append(Point(x: a.x + (b.x - a.x) * x, y: a.y + (b.y - a.y) * x))
            break
        }
        return drawn
    }

    /// How many stops the line has reached when `share` of it is drawn: the first from the start on.
    public func reached(_ share: Double) -> Int {
        let length = min(max(share, 0), 1) * total
        return stops.filter { lengths[$0] <= length + 1e-9 }.count
    }

    /// The places the line has reached when `share` of it is drawn: its stops and the places it ran through (`vias`).
    public func places(_ share: Double) -> Int {
        let length = min(max(share, 0), 1) * total
        return reached(share) + vias.filter { lengths[$0] <= length + 1e-9 }.count
    }

    /// The places it ran through (`vias`) reached when `share` of it is drawn, by their index in `points`.
    public func viasReached(_ share: Double) -> [Int] {
        let length = min(max(share, 0), 1) * total
        return vias.filter { lengths[$0] <= length + 1e-9 }
    }

    /// With the ride to the first stop (Fuchs 4.12.2026: „Die Zeichnung auf dem Papier könnte etwas langsamer und
    /// spektakulärer sein“): the light goes from stop to stop, quick between them and slowing into each, every leg in a
    /// time by the square root of its length, so a short one is not a blink. When it reaches each stop, as shares of the
    /// drawing's time (the first at 0, the last at 1).
    public var stopTimes: [Double] {
        guard stops.count > 1 else { return stops.map { _ in 0 } }
        let weights = zip(stops, stops.dropFirst()).map { (lengths[$1] - lengths[$0]).squareRoot() + 1 }
        let all = weights.reduce(0, +)
        var times = [0.0]
        for weight in weights { times.append(min((times.last ?? 0) + weight / all, 1)) }
        times[times.count - 1] = 1
        return times
    }

    /// The share of the line drawn at `time` (a share of the drawing's time) when it goes from stop to stop
    /// (`stopTimes`): each leg eased in and out, so the light rests a moment at each stop.
    public func paced(_ time: Double) -> Double {
        let x = min(max(time, 0), 1)
        let times = stopTimes
        guard total > 0, times.count == stops.count, stops.count > 1 else { return FlightPace.smoothstep(x) }
        for leg in 0..<(stops.count - 1) where x <= times[leg + 1] {
            let span = times[leg + 1] - times[leg]
            let k = span > 0 ? FlightPace.smoothstep((x - times[leg]) / span) : 1
            let from = lengths[stops[leg]], to = lengths[stops[leg + 1]]
            return (from + (to - from) * k) / total
        }
        return 1
    }
}

/// How the paper's line moves when the app places it where Apple's map draws the route (`FilmMap`) after it showed
/// where the film's own lens has it: it glides there in `seconds`, never jumps; the first route shows at once.
public struct FilmPaperGlide: Sendable {
    /// As the paper goes, the line glides to its new place this quickly, so it lies on the map's while both show ...
    public static let seconds = 0.3
    /// ... and while the paper still stands whole, this slowly, so the figure is not seen to move. Its place changes then
    /// once: after the hidden map has visited the descent's views (FILM_PRELOAD 1 to 8 of 8, 1.1 to 1.9 s into the paper)
    /// it draws the route 6.7 points lower, and in 0.3 s the whole figure slid while the light drew it (Mac run
    /// 47227838491, five of six films; the blind check of beginning A: „Sichtbares Rutschen auf dem Papier“).
    public static let standing = 1.5

    private var from: FilmPaperRoute?
    private var target: FilmPaperRoute?
    private var since = 0.0
    private var seconds = FilmPaperGlide.seconds
    /// The route drawn last.
    public private(set) var shown: FilmPaperRoute?

    public init() {}

    /// The route to draw at `now` (seconds), on the way to `next`: from the one shown when `next` came, smoothly; in
    /// `standing` seconds when it came while the paper stood whole (`slowly`), else in `seconds`.
    public mutating func route(to next: FilmPaperRoute, now: Double, slowly: Bool = false) -> FilmPaperRoute {
        if next != target {
            from = shown
            target = next
            since = now
            seconds = slowly ? Self.standing : Self.seconds
        }
        guard let start = from else {
            shown = next
            return next
        }
        let share = FlightPace.smoothstep((now - since) / seconds)
        if share >= 1 { from = nil }
        let route = start.blended(to: next, share)
        shown = route
        return route
    }
}

/// Where beginning A's paper has its line while it shows (`FilmMap.placePaper`): where Apple's map draws the route
/// under the paper's camera, once two frames in a row find it there, and anew whenever two frames in a row find it
/// elsewhere (Mac run 47196972110: placed at the paper's first picture, the map drew its places 6 to 11 points lower
/// by the time the paper began to go). One frame off is not enough, nor a change within `steady` points.
public struct FilmPaperFollow: Sendable {
    /// Two routes count as the same when no point lies farther than this from its place in the other (points).
    public static let steady = 0.5

    /// The route as placed: nil until two frames in a row found the same.
    public private(set) var route: FilmPaperRoute?
    /// The route as the frame before found it, which the next frame must find again.
    private var found: FilmPaperRoute?

    public init() {}

    /// What this frame found: where the map draws the route now, or nil when it cannot say (not under the paper's
    /// camera, a marker missing), which forgets the frame before.
    public mutating func find(_ placed: FilmPaperRoute?) {
        guard let placed else {
            found = nil
            return
        }
        if let found, found.farthest(from: placed) <= Self.steady, route.map({ $0.farthest(from: placed) > Self.steady }) ?? true {
            route = placed
        }
        found = placed
    }
}
