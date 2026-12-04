import Foundation
import AlbumistCore

/// How the trip film begins (`TripFlight.opening`).
public enum FilmOpening: Hashable, Sendable {
    /// Build 58's title card: the trip's time, name and numbers on the dark cover while the hidden map loads the first
    /// flight under it; then the camera glides in to the first stop.
    case titleCard
    /// Fable's beginning A „Unterschrift“ (idea 7; FABLE-IDEEN.md, Phase 2, Schritt 5; Fuchs 3.12.2026, 16:31: „Erst den
    /// Anfang für alle. Dann das Ende für alle“): warm, slightly muted paper with the trip's time at the top; a point of
    /// light draws the route across it, a dot staying at each stop while the places count up at the bottom; the trip's
    /// name sets in large, its photos under it, then a personal line; the paper goes, the line lies exactly on the map
    /// under it, seen from higher up, and the camera sinks to the first stop. Drawn by the app from the trip's own data,
    /// no film made beforehand (every trip has its own route and numbers). Not in the calm film (Reduce Motion), which
    /// keeps the title card (Fable's calm beginning C is not built).
    case signature
    /// Fable's beginning B „Mitten hinein“ (FABLE-IDEEN.md, Phase 2, Schritt 5; the beginning of Fable's version 2
    /// „Reisemagazin“, Schritt 6; Fuchs 3.12.2026, 18:24: „Ja“): out of the bright paper the first stop's region shows,
    /// low and tilted, the camera already gliding; the trip's name stands large over the place, anchored to the
    /// landscape; three lines take turns at the bottom („9 Tage“, „6 Orte“, „312 Fotos“); the camera sinks under the name
    /// to the place, where the first photo blooms (`FilmMidstFrame`). The map loads under the paper first (Fable:
    /// „Bedingung: Die Karte ist geladen“). Not in the calm film (Reduce Motion), which keeps the title card.
    case midst
}

/// Beginning A while the paper shows (`FilmFrame.opening`).
public struct FilmOpeningFrame: Hashable, Sendable {
    /// How much the paper and everything on it shows: 1 until the map shows (the film's 0), then it goes in 1.2 s.
    public var paper: Double
    /// The share of the route's length on the paper drawn so far (`FilmPaperRoute.drawn`).
    public var drawn: Double
    /// The point of light at the line's end: only while it draws.
    public var light: Double
    /// How many stops the line has reached (the places' count), and how much the count shows.
    public var reached: Int
    public var count: Double
    /// The trip's time and days at the top.
    public var top: Double
    /// The trip's name and its photos under it.
    public var name: Double
    /// The personal line under them (`FilmFacts.busiestDay`).
    public var personal: Double
}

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

    public init(points: [Point], stops: [Int], coordinates: [GeoCoordinate] = [], spots: [FilmRun.Spot] = []) {
        self.points = points
        self.stops = stops
        self.coordinates = coordinates
        self.spots = spots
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
        return FilmPaperRoute(points: points, stops: stops, coordinates: coordinates, spots: spots)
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
        return FilmPaperRoute(points: points, stops: other.stops, coordinates: other.coordinates, spots: other.spots)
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

extension TripFlight {
    // MARK: Beginning A (`FilmOpening.signature`), in seconds from the paper's first frame, as Fable wrote it

    /// „0,0 s: warmes, leicht gedämpftes Papier. Oben klein: SEPTEMBER 2026 · 9 TAGE.“ The map shows 4.3 s later, at the
    /// film's 0, where the film waits for the hidden map as under the title card (`FilmTimeline.longestTitle`).
    static let paperSeconds = 4.3
    /// „0,3 bis 2,3 s: Ein Lichtpunkt zeichnet die Route als eine Linie quer über das Bild. An jeder Station bleibt ein
    /// Punkt …, unten zählt „Orte“ von 1 bis 6.“
    static let drawFrom = 0.3
    static let drawUntil = 2.3
    /// „2,3 bis 3,3 s: Der Name der Reise setzt groß ein. Darunter „312 Fotos“.“
    static let nameFrom = 2.3
    /// „3,3 bis 4,3 s: eine persönliche Zeile, zum Beispiel „Dein längster Tag: 87 Fotos“.“
    static let personalFrom = 3.3
    /// Each line of words comes in this long; the count as the light leaves the first stop; the light comes up as it
    /// starts to draw (never before 0.3 s) and goes out once the line is drawn.
    static let wordsFade = 0.6
    static let countFade = 0.3
    static let lightFadeIn = 0.15
    static let lightFade = 0.3
    /// „4,3 bis 5,5 s: Das Papier wird durchsichtig. Die Linie bleibt stehen und liegt genau auf der Karte, die darunter
    /// erscheint, kurz von weiter oben (1,2 s).“
    static let paperFade = 1.2
    /// „5,5 bis 7,5 s: Die Kamera sinkt zur ersten Station.“ A trip much wider than Tuscany sinks a little longer, at most
    /// as long as the old glide in (`approachSeconds`): the same pace (path length per second, `FlightPath.pathLength`)
    /// from higher up.
    static let descentSeconds = 2.0
    /// Tuscany's descent (the film demo's trip, from 393 km: path length 3.5) in Fable's 2.0 s, measured 3.12.2026.
    static let descentPace = 1.75
    /// Where the route lies on the paper, between the time at the top and the name at the bottom (shares of the screen).
    static let paperBand = Band(top: 0.2, bottom: 0.6, left: 0.1, right: 0.9)
    /// Where the route's part of the paper ends, as a share of the screen's height: the name sets in under it.
    public static var paperRouteBottom: Double { paperBand.bottom }
    /// The view over the whole route is never nearer than this (a city trip): the camera still sinks to the first stop.
    static let nearestOverview = 10_000.0
    /// Each leg on the paper in this many pieces: a curve, never corners.
    static let paperPieces = 48

    /// The view over the whole route at the end of beginning A, from straight above, north up, the route in `paperBand`.
    static func overview(stops: [Stop], route: FilmRoute, lens: FilmLens) -> FilmCamera? {
        guard let first = stops.first else { return nil }
        var points = stops.map(\.coordinate)
        for leg in route.legs {
            points += stride(from: 0.125, to: 1, by: 0.125).map { leg.point(along: $0) }
        }
        let center = GeoMath.centroid(stops.map(\.coordinate)) ?? first.coordinate
        guard let view = framing(Framing(points: points, center: center, heading: 0, pitch: 0, band: paperBand,
                                         smallest: nearestOverview, farthest: farthestFinaleDistance), lens: lens) else { return nil }
        return camera(looking: view.target, height: 0, distance: view.distance, pitch: 0, heading: 0)
    }

    /// The route on the paper: every leg through `camera`, the view the map shows as the paper goes.
    static func paperRoute(route: FilmRoute, stops: [Stop], camera: FilmCamera, lens: FilmLens) -> FilmPaperRoute? {
        func point(_ coordinate: GeoCoordinate) -> FilmPaperRoute.Point? {
            lens.project(coordinate, camera: camera).map { FilmPaperRoute.Point(x: $0.x, y: $0.y) }
        }
        guard let start = stops.first, let first = point(start.coordinate) else { return nil }
        var points = [first]
        var places = [start.coordinate]
        var spots = [FilmRun.Spot(leg: 0, along: 0)]
        var indices = [0]
        for (index, leg) in route.legs.prefix(stops.count - 1).enumerated() {
            for piece in 1...paperPieces {
                let along = Double(piece) / Double(paperPieces)
                let place = leg.point(along: along)
                guard let next = point(place) else { continue }
                points.append(next)
                places.append(place)
                spots.append(FilmRun.Spot(leg: index, along: along))
            }
            indices.append(points.count - 1)
        }
        return FilmPaperRoute(points: points, stops: indices, coordinates: places, spots: spots)
    }

    /// Where the light draws the route (the film's times): while the hidden map still loads, the film runs slower there
    /// (Fable: „Lädt die Karte noch, zeichnet der Lichtpunkt langsamer: Die Linie ist die Ladeanzeige“,
    /// `FilmTimeline.slowWindow`). Nil in every other film.
    public var drawingWindow: ClosedRange<Double>? {
        opening == .signature ? (Self.drawFrom - Self.paperSeconds)...(Self.drawUntil - Self.paperSeconds) : nil
    }

    /// Beginning A at `t` (the film's time): nil once the paper has gone, and in every other film.
    func openingFrame(at t: Double) -> FilmOpeningFrame? {
        guard opening == .signature, let paperRoute else { return nil }
        let paper = 1 - Self.ramp(t, from: 0, seconds: Self.paperFade)
        guard paper > 0 else { return nil }
        let since = t + Self.paperSeconds
        let drawn = FlightPace.smoothstep((since - Self.drawFrom) / (Self.drawUntil - Self.drawFrom))
        let light = Self.ramp(since, from: Self.drawFrom, seconds: Self.lightFadeIn)
            * (1 - Self.ramp(since, from: Self.drawUntil, seconds: Self.lightFade))
        return FilmOpeningFrame(paper: paper, drawn: drawn, light: light * paper, reached: paperRoute.reached(drawn),
                                count: Self.ramp(since, from: Self.drawFrom, seconds: Self.countFade) * paper, top: paper,
                                name: Self.ramp(since, from: Self.nameFrom, seconds: Self.wordsFade) * paper,
                                personal: Self.ramp(since, from: Self.personalFrom, seconds: Self.wordsFade) * paper)
    }

    /// How much the whole route shows on the map in beginning A: all of it from the start (under the paper), so it is
    /// there as the paper goes, fading as the camera sinks to the first stop; then each leg grows with its flight as
    /// before (Fable's idea 1). Fable says nothing of the line after the paper; a line already drawn would hide idea 1.
    func openingLine(at t: Double) -> Double {
        guard opening == .signature, let descent = openingDescent else { return 0 }
        return 1 - Self.ramp(t, from: descent.lowerBound, seconds: descent.upperBound - descent.lowerBound)
    }
}
