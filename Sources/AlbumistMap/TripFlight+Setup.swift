import Foundation
import AlbumistCore

/// What a trip film is asked for: `TripFlight.init`'s options, as given.
struct FilmAsk {
    var stops: [TripFlight.Stop]
    var home: GeoCoordinate?
    var lens: FilmLens
    var calm: Bool
    var bloom: PhotoBloom
    var pairs: [Int: PhotoPair]
    var opening: FilmOpening
    var ending: FilmEnding
    var titles: Double?
    var legLines: Bool
    var highlight: Int?
    var lineupPhotos: Bool
    var wholeFirst: Int?
    var ride: Bool
    var passing: Set<Int>
    /// The characters of the words under each side place's postcard, by stop (`TripFlight.passCard(letters:)`).
    var postcardLengths: [Int: Int] = [:]
    var combined: Bool
    var longerCaptions: Bool
    var beginning: FilmBeginning
    var vias: [[GeoCoordinate]]
    /// The trip's places each leg passes without a stop, by the stop it leaves; nil: `vias` are these (`FilmRoute.Leg.placeShares`).
    var places: [[GeoCoordinate]]?
    /// The road of each leg as Apple's map has it (`FilmRoad`), by the stop it leaves; empty where the film knows none.
    var roads: [[GeoCoordinate]] = []
    /// Which film (`FilmEdition`): today's takes none of the options above but the stops, home, lens and calm (`asToday`).
    var edition: FilmEdition = .today

    /// Today's film (E30-42: „der bisherige Film bleibt Standard“): main's film, whatever else was asked.
    var asToday: FilmAsk {
        FilmAsk(stops: stops, home: home, lens: lens, calm: calm, bloom: .build58, pairs: [:], opening: .titleCard, ending: .closingTitles,
                titles: nil, legLines: false, highlight: nil, lineupPhotos: false, wholeFirst: nil, ride: false, passing: [], combined: false,
                longerCaptions: false, beginning: .photoAndRide, vias: [], edition: .today)
    }

    /// The new film's stops where its line really ends, and the side places it really passes (`FilmLandings`).
    mutating func land() {
        guard edition == .journey, !calm else { return }
        let landings = FilmLandings(stops, passing: passing, highlight: highlight, pairs: pairs, wholeFirst: wholeFirst, combined: combined)
        stops = landings.stops
        passing = landings.passing
    }
}

/// Where the new film's line ends at each stop and which of the wished side places the film passes, worked out from its wishes alone.
/// The ways are asked for between exactly these points, before the film is planned (`FilmRoadAsk.all`): asked from photo to photo, the
/// road began or ended beside the line's end and was silently dropped (Z473: one kilometre was too much on a way of ten).
public struct FilmLandings: Hashable, Sendable {
    /// The landings that take their time (`FilmPlanner.showcase`) are right where the place's best photo was taken: the line ends
    /// there too, and the place's point stands there (Fuchs 22.12.2026: „Kann man immer exakt dort landen, wo ein Foto entstanden
    /// ist?“; until then both stood in the middle of the town, up to 6 km beside the picture's middle).
    public private(set) var stops: [TripFlight.Stop]
    /// A side place the film cannot pass it lands at, as at every other stop, so its line ends where the camera stands: with a sight there
    /// the camera went along the road to the middle of the town and stood at the photo in the next frame (Z474, up to 2.8 km).
    public private(set) var passing: Set<Int>

    /// `passing`: the wished side places; the rest as `TripFlight.init` takes it.
    public init(_ stops: [TripFlight.Stop], passing: Set<Int> = [], highlight: Int? = nil, pairs: [Int: PhotoPair] = [:],
                wholeFirst: Int? = nil, combined: Bool = false) {
        self.stops = stops
        self.passing = passing
        let width = TripFlight.landingDistance(in: .journey) * FilmLens.extentPerDistance
        let landing = Set(pairs.keys).union([highlight, wholeFirst].compactMap { $0 })
        while true {
            for (index, stop) in stops.enumerated() where !self.passing.contains(index) {
                if stop.hasDetailed3D || stop.showsSight || (combined && index == highlight) { self.stops[index].coordinate = stop.focusCoordinate }
            }
            // A place that moved to its photo can lie too near to the next one for the film to pass that.
            let passed = FilmPlanner.passes(self.passing, stops: self.stops, landingWidth: width, landing: landing)
            guard passed.count < self.passing.count else { return }
            self.passing = Set(passed.keys)
        }
    }
}

/// What of `FilmAsk` the trip allows (`TripFlight.init`): the high point, the pairs and the photo standing whole first
/// at its stops, none in the calm version; beginning A's overview and paper, beginning B, the ride and its arc, the
/// combined film, home, the route and the ending.
struct FilmSetup {
    var ask: FilmAsk
    var highlight: Int?
    var pairs: [Int: PhotoPair]
    var wholeFirst: Int?
    var overview: FilmCamera?
    var paper: FilmPaperRoute?
    var midst: Bool
    var opening: FilmOpening
    var origin: FilmRideLight.Spot?
    var combines: Bool
    var beginning: FilmBeginning
    var times: TripFlight.PaperTimes
    var arc: FilmRideArc?
    var home: GeoCoordinate?
    var route: FilmRoute
    var ending: FilmEnding

    /// The camera rides the light to the first stop (`TripFlight.ride`).
    var rides: Bool { origin != nil }
    var legLines: Bool { ask.legLines && !ask.calm }
    var lineupPhotos: Bool { ask.lineupPhotos && ending.runsLight }

    init(_ asked: FilmAsk) {
        var ask = asked.edition == .today ? asked.asToday : asked
        let lens = ask.lens, calm = ask.calm, high = calm ? nil : ask.highlight.flatMap { ask.stops.indices.contains($0) ? $0 : nil }
        ask.land()
        self.ask = ask
        let stops = ask.stops
        highlight = high
        let paired = calm ? [:] : ask.pairs.filter { stops.indices.contains($0.key) }
        pairs = paired
        wholeFirst = calm ? nil : ask.wholeFirst.flatMap { stops.indices.contains($0) && paired[$0] == nil ? $0 : nil }
        // Beginning A draws the route through the stops, seen from straight above (`overview`), and sinks to the first
        // stop: never from home (decided 2.12.2026, 22:36: the film starts at the first stop). A trip that no view up to
        // Apple's reach shows whole keeps the title card.
        // The big trip (film review 4.12.2026, probe 5): each leg runs through the places between its stops (`vias`).
        let line = FilmRoute(stops.map(\.coordinate), vias: ask.vias, places: ask.places, roads: ask.roads)
        // The album comes down the same way, over a trip that no view shows whole from over its first stop; it draws no paper.
        let isAlbum = ask.opening == .album && !calm && !stops.isEmpty
        let whole = calm || !(ask.opening == .signature || isAlbum) ? nil : TripFlight.overview(stops: stops, route: line, lens: lens)
        let overview = whole ?? (isAlbum ? stops.first.map { TripFlight.over($0) } : nil)
        let paper = isAlbum ? nil : overview.flatMap { TripFlight.paperRoute(route: line, stops: stops, camera: $0, lens: lens) }
        self.overview = overview
        self.paper = paper
        // Beginning B starts in the middle of the trip's first place, never from home either.
        let midst = ask.opening == .midst && !calm && !stops.isEmpty
        self.midst = midst
        opening = paper != nil || isAlbum ? ask.opening : midst ? .midst : .titleCard
        // The combined film's beginning with the photo first and no ride (`FilmBeginning.photoThenDrawing`) rides nothing.
        let sinks = ask.combined && ask.beginning == .photoThenDrawing
        let origin = ask.ride && !sinks && (paper != nil || isAlbum) ? overview.flatMap { TripFlight.rideOrigin(overview: $0, lens: lens) } : nil
        self.origin = origin
        let combines = ask.combined && (paper != nil || isAlbum) && (origin != nil || sinks)
        self.combines = combines
        let beginning = combines ? ask.beginning : .photoAndRide
        self.beginning = beginning
        let times = TripFlight.paperTimes(combined: combines, ride: origin != nil, beginning: beginning)
        self.times = times
        // The camera's curve runs on the film's own times; of the album's way down only its straight last part shows.
        arc = combines && origin != nil && !isAlbum ? origin.flatMap {
            TripFlight.rideArc(from: $0.coordinate, stops: stops, route: line, start: times.setOff ?? times.fade)
        } : nil
        let kept = paper != nil || midst || isAlbum ? nil : ask.home.flatMap { TripFlight.keepsHome($0, stops: stops, lens: lens) ? $0 : nil }
        home = kept
        route = kept.map {
            FilmRoute([$0] + stops.map(\.coordinate) + [$0], vias: [[]] + ask.vias, places: ask.places.map { [[]] + $0 }, roads: [[]] + ask.roads)
        } ?? line
        ending = calm || stops.isEmpty ? FilmEnding.closingTitles : ask.ending
    }
}

/// The film's last picture as `TripFlight.init` works it out from its plan: the light run's shares, the photos' side and
/// lean on their stems, the row's order at the end, and where each flight's line starts.
struct FilmFinale {
    var runShares: [Double]
    var side: Double
    var leans: [Double]
    var places: [Int]
    var turns: [Int]
    var legLineStarts: [Double?]

    init(_ setup: FilmSetup, plan: TripFlight.Plan) {
        let stops = setup.ask.stops, lens = setup.ask.lens, shots = plan.shots
        runShares = plan.run == nil ? [] : TripFlight.runShares(route: setup.route, firstLeg: setup.home == nil ? 0 : 1, stops: stops.count)
        let standing = plan.run.map { run in [TripFlight.camera(shots, at: run.upperBound), TripFlight.camera(shots, at: plan.duration)] }
        let side = standing.map { TripFlight.standingSide(stops: stops, cameras: $0, lens: lens) } ?? TripFlight.roundSide
        self.side = side
        let leaning = standing.map { TripFlight.leans(stops: stops, side: side, cameras: $0, lens: lens) }
            ?? Array(repeating: 0, count: stops.count)
        leans = leaning
        let leaving = setup.lineupPhotos ? plan.pops.max().map { $0 + TripFlight.lineupSettle } : nil
        // The combined film: the row in the trip's order, the photos fading out and in one after the other (`lineupFades`).
        let order = leaving.map { t in
            setup.combines ? (places: Array(stops.indices), turns: Array(stops.indices))
                : TripFlight.lineupOrder(stops: stops, camera: TripFlight.camera(shots, at: t), lens: lens, side: side, leans: leaning)
        } ?? (places: Array(stops.indices), turns: Array(stops.indices))
        places = order.places
        turns = order.turns
        let visits = plan.visits, jumps = plan.jumps
        // The combined film: the line goes before the next place's name comes (`approach`).
        let named = setup.combines && !setup.ask.calm
        legLineStarts = setup.legLines ? visits.indices.dropLast().map { from in
            jumps.contains { $0.from == from } ? nil
                : TripFlight.legLineStart(leaving: from, stops: stops, visits: visits, lens: lens,
                                          lead: TripFlight.legLineLead(before: from + 1, visits: visits, jumps: jumps, named: named)) {
                    TripFlight.camera(shots, at: $0)
                }
        } : []
    }
}
