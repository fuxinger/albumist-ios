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

    public init(points: [Point], stops: [Int], coordinates: [GeoCoordinate] = []) {
        self.points = points
        self.stops = stops
        self.coordinates = coordinates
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
        return FilmPaperRoute(points: points, stops: stops, coordinates: coordinates)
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
        var indices = [0]
        for leg in route.legs.prefix(stops.count - 1) {
            for piece in 1...paperPieces {
                let place = leg.point(along: Double(piece) / Double(paperPieces))
                guard let next = point(place) else { continue }
                points.append(next)
                places.append(place)
            }
            indices.append(points.count - 1)
        }
        return FilmPaperRoute(points: points, stops: indices, coordinates: places)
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
