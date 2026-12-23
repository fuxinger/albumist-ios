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
    /// The album (A185, Fuchs 23.12.2026: „Top! Mach“, „Passt!“): „Meine Reisen“ opens, its pages turn to this trip, its country rises from the
    /// paper, and the camera dives into it through clouds, onto the first stop. The app plays all that on a clock of its own
    /// (`TravelBookClock`); the film begins under the thickest clouds (its 0), `albumDistance` over the first stop, on the way down that
    /// beginning A takes, and loads its map until then. Not in the calm film (Reduce Motion), which keeps the title card.
    case album
}

/// Beginning A while the paper shows (`FilmFrame.opening`).
public struct FilmOpeningFrame: Hashable, Sendable {
    /// How much the paper and everything on it shows: 1 until the map shows (the film's 0), then it goes in 1.2 s.
    public var paper: Double
    /// The share of the route's length on the paper drawn so far (`FilmPaperRoute.drawn`).
    public var drawn: Double
    /// The point of light at the line's end: only while it draws.
    public var light: Double
    /// How many stops the line has reached (their dots), and how much the places' count shows.
    public var reached: Int
    public var count: Double
    /// The trip's time and days at the top.
    public var top: Double
    /// The trip's name and its photos under it.
    public var name: Double
    /// The personal line under them (`FilmFacts.busiestDay`).
    public var personal: Double
    /// With the ride to the first stop (`TripFlight.ride`): how long ago the light reached each stop, in seconds
    /// (negative: not yet), so each one flares up as the light comes (Fuchs 4.12.2026: „spektakulärer“); empty otherwise.
    public var flares: [Double] = []
    /// The light the trip's name flashes into as the paper goes (`TripFlight.rideLight`): the paper shows it too, so it
    /// shines over the paper while the map's light under it comes through; nil otherwise.
    public var flash: FilmRideLight?
    /// The places' count at the bottom: the stops reached and, on the big trip, the places the line ran through
    /// (`FilmPaperRoute.places(_:)`); as `reached` on every other trip.
    public var places = 0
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

    /// Beginning A's moments on the paper, in seconds from its first frame: Fable's, or slower with the ride to the first
    /// stop (`ride`).
    struct PaperTimes: Hashable, Sendable {
        /// The map shows this long after the paper's first frame (the film's 0) ...
        var seconds: Double
        /// ... the light draws the route from `drawFrom` to `drawUntil` (leg by leg with the ride, `FilmPaperRoute.paced`),
        /// the name sets in at `nameFrom`, the personal line at `personalFrom`, and the paper goes in `fade` from 0.
        var drawFrom: Double
        var drawUntil: Double
        var nameFrom: Double
        var personalFrom: Double
        var fade: Double
        /// With the ride: the name flashes into light this long after the film's 0, and the camera sets off this long after
        /// it (nil: once the paper has gone, `fade`); the name comes in in `nameFade`.
        var flash = TripFlight.rideFlash
        var setOff: Double?
        var nameFade = TripFlight.wordsFade

        static let fable = PaperTimes(seconds: TripFlight.paperSeconds, drawFrom: TripFlight.drawFrom, drawUntil: TripFlight.drawUntil,
                                      nameFrom: TripFlight.nameFrom, personalFrom: TripFlight.personalFrom, fade: TripFlight.paperFade)
        /// Fuchs 4.12.2026, 12:43: „Die Zeichnung auf dem Papier könnte etwas langsamer und spektakulärer sein“: the light
        /// draws in 3.5 s instead of Fable's 2, each stop flaring as it comes; the name as the light reaches the last stop,
        /// a second each for it and the personal line as in Fable's; the paper goes a little quicker (0.9 s), and the light
        /// flies on to the first stop (`TripFlight.rideLight`).
        static let ride = PaperTimes(seconds: 5.6, drawFrom: 0.3, drawUntil: 3.8, nameFrom: 3.8, personalFrom: 4.6, fade: 0.9)
        /// When the camera sets off before the paper has quite gone (the combined film and the tight ride): the paper goes
        /// in 0.35 s and the camera sets off at 0.2 s, so the map under it has hardly moved while the paper's line still
        /// shows. Set off at 0.1 s under a paper going in 0.6 s, the two lines stood up to 175 points apart (Mac run
        /// 47416603574, FILM_OPENING_FADE; `TripFlightCombinedTests.oneLine`).
        static let quickFade = 0.35
        static let quickSetOff = 0.2
        /// The combined film (film review 4.12.2026, „Papier ohne Leerlauf“): the first photo until 2.3 s
        /// (`TripFlight.coldOpen`), the light drawing in Fuchs' 3.5 s, the name 0.8 s readable from 6.1 s, no personal
        /// line (its longest day goes to its place's caption), the name flashing into light at 6.9 s as the paper goes,
        /// and the camera setting off as it goes (`quickSetOff`).
        static let combined = PaperTimes(seconds: 6.9, drawFrom: 2.3, drawUntil: 5.8, nameFrom: 6.1, personalFrom: .infinity,
                                         fade: quickFade, flash: 0, setOff: quickSetOff, nameFade: 0.3)
        /// The short beginnings Fuchs compares (`FilmBeginning`): the ride without idling (the light draws at once, the
        /// name 0.8 s, the flash, the camera sets off) ...
        static let tight = PaperTimes(seconds: 4.9, drawFrom: 0.3, drawUntil: 3.8, nameFrom: 4.1, personalFrom: .infinity,
                                      fade: quickFade, flash: 0, setOff: quickSetOff, nameFade: 0.3)
        /// ... and the photo first and the paper after it, as in the combined film, but no ride: the camera sinks to the
        /// first place once the paper has gone, as in Fable's beginning A.
        static let photoFirst = PaperTimes(seconds: 6.9, drawFrom: 2.3, drawUntil: 5.8, nameFrom: 6.1, personalFrom: .infinity, fade: 0.6,
                                           nameFade: 0.3)
    }

    /// This film's moments on the paper (`PaperTimes`).
    var paperTimes: PaperTimes { Self.paperTimes(combined: combined, ride: ride, beginning: beginning) }

    /// The paper's moments of a film with these options: the combined film's by its beginning (`FilmBeginning`).
    static func paperTimes(combined: Bool, ride: Bool, beginning: FilmBeginning) -> PaperTimes {
        guard combined else { return ride ? .ride : .fable }
        switch beginning {
        case .photoAndRide: return .combined
        case .tightRide: return .tight
        case .photoThenDrawing: return .photoFirst
        }
    }

    /// Whether the paper's light draws as in the ride (`paced`, each stop flaring): with the ride, and in the beginning
    /// with the photo first and no ride.
    var drawsLikeRide: Bool { ride || (combined && beginning == .photoThenDrawing) }

    /// How long ago the light reached each stop on the paper at `since` (seconds from the paper's first frame), when it
    /// draws as in the ride (`FilmOpeningFrame.flares`, `drawsLikeRide`); empty otherwise.
    func flares(_ route: FilmPaperRoute, since: Double) -> [Double] {
        guard drawsLikeRide else { return [] }
        let times = paperTimes, drawing = times.drawUntil - times.drawFrom
        return route.stopTimes.map { since - times.drawFrom - $0 * drawing }
    }

    /// The view over the whole route at the end of beginning A, from straight above, north up, the route in `paperBand`.
    static func overview(stops: [Stop], route: FilmRoute, lens: FilmLens) -> FilmCamera? {
        guard let first = stops.first else { return nil }
        var points = stops.map(\.coordinate)
        for leg in route.legs {
            points += stride(from: 0.125, to: 1, by: 0.125).map { leg.point(along: $0) } + leg.spread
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
        var vias: [Int] = []
        for (index, leg) in route.legs.prefix(stops.count - 1).enumerated() {
            // The big trip: more pieces where the leg runs through places, and each of them exactly (`FilmRoute.Leg.vias`); along a
            // road as many as its bends need on the paper.
            let scale = camera.distance * FilmLens.extentPerDistance / lens.height
            let pieces = leg.road.map { max(min(Int($0.length / scale / paperRoadStep), paperRoadPieces), paperPieces) }
                ?? paperPieces * (1 + leg.vias.count)
            let alongs = Set((1...pieces).map { Double($0) / Double(pieces) }).union(leg.viaShares).union(leg.placeShares).sorted()
            for along in alongs {
                let place = leg.shown(along: along, scale: scale)
                guard let next = point(place) else { continue }
                points.append(next)
                places.append(place)
                spots.append(FilmRun.Spot(leg: index, along: along))
                // Two places can be passed at the same point of the way: both count.
                for share in leg.placeShares where share == along { vias.append(points.count - 1) }
            }
            indices.append(points.count - 1)
        }
        return FilmPaperRoute(points: points, stops: indices, coordinates: places, spots: spots, vias: vias)
    }

    /// Where the light draws the route (the film's times): while the hidden map still loads, the film runs slower there
    /// (Fable: „Lädt die Karte noch, zeichnet der Lichtpunkt langsamer: Die Linie ist die Ladeanzeige“,
    /// `FilmTimeline.slowWindow`). Nil in every other film.
    public var drawingWindow: ClosedRange<Double>? {
        let times = paperTimes
        return opening == .signature ? (times.drawFrom - times.seconds)...(times.drawUntil - times.seconds) : nil
    }

    /// Beginning A at `t` (the film's time): nil once the paper has gone, and in every other film.
    func openingFrame(at t: Double) -> FilmOpeningFrame? {
        guard opening == .signature, let paperRoute else { return nil }
        let times = paperTimes
        let paper = 1 - Self.ramp(t, from: 0, seconds: times.fade)
        guard paper > 0 else { return nil }
        let since = t + times.seconds
        let share = (since - times.drawFrom) / (times.drawUntil - times.drawFrom)
        let drawn = drawsLikeRide ? paperRoute.paced(share) : FlightPace.smoothstep(share)
        let light = Self.ramp(since, from: times.drawFrom, seconds: Self.lightFadeIn)
            * (1 - Self.ramp(since, from: times.drawUntil, seconds: Self.lightFade))
        var frame = FilmOpeningFrame(paper: paper, drawn: drawn, light: light * paper, reached: paperRoute.reached(drawn),
                                     count: Self.ramp(since, from: times.drawFrom, seconds: Self.countFade) * paper, top: paper,
                                     name: Self.ramp(since, from: times.nameFrom, seconds: times.nameFade) * paper,
                                     personal: Self.ramp(since, from: times.personalFrom, seconds: Self.wordsFade) * paper)
        frame.flares = flares(paperRoute, since: since)
        frame.flash = rideLight(at: t)
        frame.places = paperRoute.places(drawn)
        return frame
    }

    /// How much the whole route shows on the map in beginning A: all of it from the start (under the paper), so it is
    /// there as the paper goes, fading as the camera sinks to the first stop; then each leg grows with its flight as
    /// before (Fable's idea 1). Fable says nothing of the line after the paper; a line already drawn would hide idea 1.
    func openingLine(at t: Double) -> Double {
        guard opening == .signature || opening == .album, let descent = openingDescent else { return 0 }
        return 1 - Self.ramp(t, from: descent.lowerBound, seconds: descent.upperBound - descent.lowerBound)
    }
}
