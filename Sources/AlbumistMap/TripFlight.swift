import Foundation
import AlbumistCore

/// "Reise abspielen" as the film "Durch deine Augen" (Fuchs picked it on 1.12.2026; v2 "Viel besser" on 2.12.2026;
/// 2.12.2026 05:29: "Am besten dann gleich in die App"): Apple's 3D satellite map, the camera flying from stop to stop
/// of the trip (`TripFilm`'s stations), the line growing with it, and at each stop the best photo growing out of its
/// place until it fills the screen, then going back into it as a small round photo.
///
/// After the first recording from the app (Fuchs 2.12.2026, 07:39–07:51: "ruckelt definitiv noch", "am Anfang ist noch
/// nicht alles fertig geladen", "Da fehlt ein richtig schönes Ende", "Der Anfang war nicht 3d und sollte evtl unten von
/// zuhause starten. Dann erst hochgehen", "Evtl mit ein paar coolen Start Infos"): it opens on a title card with the
/// trip's numbers while the hidden map loads the first flight, starts low over home, tilted, and rises to the first
/// stop; it ends on the whole trip, big and tilted, the camera gliding on under the closing titles.
///
/// Worked out ahead, as a pure function of the film's time (`frame(at:)`), so it can be tested on Linux and paused,
/// and the app only draws what it says, frame by frame:
/// - The camera flies each leg along the path of van Wijk and Nuij (`FlightPath`), looking along the leg, high enough
///   that both ends are in view at the top (blind check 6, S1). The big turns happen under the full-screen photos;
///   while the map shows, it turns only a little and slowly as it comes down to a stop, towards where the trip goes on
///   (`landingTurn`, Fuchs 2.12.2026: "bei einem stop etwas schräg Richtung Wegstrecke blicken"). A flight that gets
///   farther than Apple's globe border looks north all the way (`FilmLens.headingLimit`): Apple turns the picture there
///   at once.
/// - The line's end is the point the camera looks at while it rises, and runs on to the next stop only near the top,
///   where that stop is in view (Fuchs 2.12.2026: "Der Orange Strich sollte nie schneller als die Kammera sein").
/// - While the cover or a photo hides the map, the app takes the hidden map through the next flight's views
///   (`preloads`) until Apple has drawn each (Fuchs: "3D baut sich nicht schnell genug auf"), and waits at `reveals`
///   until the map is drawn.
/// - With Reduce Motion (`calm`) the camera stays on the whole trip, the legs and photos fade in and out.
public struct TripFlight: Sendable {
    /// A stop of the film: where its photo grows out of the map.
    public struct Stop: Hashable, Sendable {
        public var coordinate: GeoCoordinate
        /// Metres above sea level of the ground there (its photos' altitude); 0 when unknown.
        public var height: Double
        /// Exact capture coordinate of the stop's lead photo, when available.
        public var leadCoordinate: GeoCoordinate?
        /// True when this stop is selected as a detailed 3D Flyover / LookAround showcase stop.
        public var hasDetailed3D: Bool
        /// The lead photo shows a sight (`FilmLead`): the camera goes down close to it there too.
        public var showsSight: Bool

        public var focusCoordinate: GeoCoordinate { leadCoordinate ?? coordinate }
        /// Where the camera lands: right at the lead photo's place where it goes down close (over 3D, at a sight, and at the high
        /// point, `TripFlight.landing(at:)`), else at the place itself. The photos grow out of there: out of the lead photo's place at
        /// every stop they came from beyond the screen's edge (second check 22.12.2026, M2).
        public var landing: GeoCoordinate { hasDetailed3D || showsSight ? focusCoordinate : coordinate }

        public init(
            coordinate: GeoCoordinate,
            height: Double = 0,
            leadCoordinate: GeoCoordinate? = nil,
            hasDetailed3D: Bool = false,
            showsSight: Bool = false
        ) {
            self.coordinate = coordinate
            self.height = min(max(height, -450), 6_000)
            self.leadCoordinate = leadCoordinate
            self.hasDetailed3D = hasDetailed3D
            self.showsSight = showsSight
        }
    }

    public let stops: [Stop]
    /// Where the film starts and ends, when it does (`homeLegRange`); never shown closer than the house allows.
    public let home: GeoCoordinate?
    public let lens: FilmLens
    public let calm: Bool
    /// Which film this is (E30-42): today's, exactly as main plays it, or the new film behind the hidden switch. Today's
    /// takes none of the options below (`FilmAsk.asToday`) and flies as Build 58 (`FilmPlanner`).
    public let edition: FilmEdition
    /// How each photo comes out of its place (Fable's idea 4); the calm version fades it in place.
    public let bloom: PhotoBloom
    /// The stops that show two photos (Fable's idea 5, `PhotoPair`), by stop; not in the calm version.
    public let pairs: [Int: PhotoPair]
    /// How the film begins (`FilmOpening`): the calm version always on the title card.
    public let opening: FilmOpening
    /// Beginning A's route on the paper (`FilmOpening.signature`), and when the camera sinks from the whole route to the
    /// first stop; nil in every other film.
    public let paperRoute: FilmPaperRoute?
    /// The camera over the whole route as beginning A's paper shows and goes (`TripFlight.overview`): the app places the
    /// paper's line where Apple's map draws the route under it (`FilmPaperRoute.placed(_:)`).
    public let paperCamera: FilmCamera?
    public let openingDescent: ClosedRange<Double>?
    /// Fuchs 4.12.2026, 12:43: beginning A draws slower, and the camera rides a light from the trip's name on the paper
    /// down to the first stop (`rideLight(at:)`, `PaperTimes.ride`). Only with beginning A, and where the lens finds the
    /// place under the name (`rideOrigin`).
    public let ride: Bool
    let rideOrigin: FilmRideLight.Spot?
    /// How the film ends (`FilmEnding`): the calm version always on the closing titles.
    public let ending: FilmEnding
    /// Fable's idea 9 (`FilmEnding.lightRun`): when the light runs along the whole line, when it reaches each stop (its
    /// photo springing up there), and how big the standing photos are (points); nil, none and `roundSide` in every other
    /// film.
    public let runTime: ClosedRange<Double>?
    /// When the map becomes the album's page and the album says goodbye (`FilmEnding.album`, `TravelBookFarewell`); nil in every other film.
    public let farewell: Double?
    public let pops: [Double]
    public let standingSide: Double
    /// How far each stop's stem leans from upright at the end (radians, to the right; `standing`): 0 where its photo
    /// clears every other place standing straight up, and in every other film.
    public let leans: [Double]
    /// Where the closing titles' band begins, as the app measured it (`init`).
    public let titles: Double?
    /// Fable's idea 8: a line in each flight from the trip's own days (`FilmLegLine`).
    public let legLines: Bool
    /// The stop of the film's high point (Fable's version 2: „Ort 4, der Höhepunkt“): a second of calm, the photo slower
    /// and 6 s on the whole screen; nil in every other film.
    public let highlight: Int?
    /// Fable's version 2, its finale: the photos leave their stems and line up above the closing titles, the last photo
    /// bright behind them (`FilmLineup.swift`); only after the light run.
    public let lineupPhotos: Bool
    /// Fable's version 2, Ort 1 („das Foto steht erst ganz auf seinem Farbton, dann füllt es das Bild“): the stop whose
    /// photo first stands whole over its soft tone, then fills the screen (`FilmPhoto.whole`); never one of two photos,
    /// nil in the calm version and in every other film.
    public let wholeFirst: Int?
    /// With `lineupPhotos`: each stop's place in the row, counted from the left of the upper row (`lineupOrder`); the
    /// trip's order in every other film.
    public let lineupPlaces: [Int]
    /// ... and when it leaves its stem, counted from the first (`lineup(_:at:)`).
    let lineupTurns: [Int]
    /// With `legLines`: when the line in each flight may come (`legLineStart`), by the stop it leaves; empty otherwise.
    let legLineStarts: [Double?]
    /// Film review 4.12.2026, probe „Streiflicht“: the side places the camera passes without landing, each with a
    /// postcard beside the line (`FilmPostcard`), and on which side of its place that stands; none in the calm version.
    public let passing: Set<Int>
    let passLeft: [Int: Bool]
    /// Film review 4.12.2026, the combined film („Gesamtfilm“): the first place's photo opens the film and draws back into
    /// the paper (`coldOpen(at:)`), the paper's moments without idling (`PaperTimes.combined`), the light's way to the first
    /// stop bowed around the route (`rideArc`), the line's tone changing only under the photos (`coveredTone(at:)`), the
    /// high point calmer and shorter, and the row at the end in the trip's order (`lineupFades`). Only with the ride.
    public let combined: Bool
    /// The combined film's beginning (`FilmBeginning`, film review 4.12.2026: the short beginnings Fuchs compares).
    public let beginning: FilmBeginning
    let rideArc: FilmRideArc?
    /// The share of the line before each stop (`runShares(route:firstLeg:stops:)`).
    let runShares: [Double]
    /// The line: from home (if any) through every stop and back home.
    public let route: FilmRoute
    /// The film starts here, under the cover (negative: the map draws its first pictures before it shows).
    public let start: Double
    public let duration: Double
    /// When the map shows again after the cover or a full-screen photo: the app may wait there until it is drawn.
    public let reveals: [Double]
    /// What the hidden map visits before each reveal, one window per reveal.
    public let preloads: [FilmPreload]
    /// When each stop's photo fills the screen and when it starts to go back.
    public let visits: [Visit]
    /// When the closing titles come, and the buttons under them.
    public let endCardTime: Double
    public let endButtonsTime: Double
    /// The time jumps over long legs (Fable's idea 3), in time order.
    public let jumps: [FilmJump]

    let shots: [TimedShot]
    let lines: [LineGrowth]

    /// One stop's photo: grows (or fades) in from `open`, fills the screen from `full`, goes back from `shrink`, is
    /// back in its place at `closed`. Its dot shows from `dot`. In two beats (`PhotoBloom.twoBeats`) it stands as a small
    /// card above its place from `standing` and grows on from `growing`; else both are `open`. With two photos (`pair`)
    /// the second glides in from `slide`, lies in its place from `slid` and goes back from `fall`, before the first;
    /// with one, all three are `shrink`.
    public struct Visit: Hashable, Sendable {
        public var dot: Double
        public var arrival: Double
        public var open: Double
        public var standing: Double
        public var growing: Double
        public var full: Double
        public var shrink: Double
        public var closed: Double
        /// The map is dark under the photo from `dark` until `light` (it fades over `dimSeconds` before and after).
        public var dark: Double
        public var light: Double
        public var pair: PhotoPair?
        public var slide: Double
        public var slid: Double
        /// The first photo of the stop goes back from here: the second of a pair, else the only one. The map shows the
        /// view the next flight starts from by then (one of `reveals`).
        public var fall: Double
        /// The stop whose photo stands whole first (`TripFlight.wholeFirst`): it goes from its whole place to the whole
        /// screen in this time, after standing whole from `full` on; nil at every other stop.
        public var filling: ClosedRange<Double>?
        /// A side place the camera passes (`TripFlight.passing`): when its postcard shows; nil at every landing. Its photo
        /// never fills the screen (all its other times are the postcard's end, where its round photo lies on the map).
        public var pass: ClosedRange<Double>?
        /// A landing that takes its time (`FilmShowcase`): when its photo and the others come; nil at every other.
        public var show: FilmShowcase?
        /// From when the camera goes over to the next flight's first view with the map in sight (`openCamera`), where that is
        /// not at `dark`: a landing that takes its time stays over its place longer.
        public var departs: Double?
    }

    /// `titles`: where the closing titles' dark band begins on this screen (points from its top), as the app measures its
    /// card; Fable's idea 9 keeps the whole trip above it (`standingBand`). Nil: as low as Build 58's trip.
    /// `legLines`: a line in each flight from the trip's own days (Fable's idea 8, `FilmLegLine`); `highlight`: the stop
    /// of the film's high point (Fable's version 2, Ort 4); `lineupPhotos`: its finale's row of photos; `wholeFirst`: the
    /// stop whose photo stands whole first (version 2, Ort 1). None in the calm version.
    /// `postcardLengths`: the characters of the words under each side place's postcard (of `passing`), by stop: long
    /// words stand longer (`passCard(letters:)`).
    /// `vias`: the points each leg runs through; `places`: the trip's places among or beside them, which get a dot and count as „Orte“
    /// (nil: all of `vias`, `FilmRoute.Leg.placeShares`).
    /// `roads`: the way by car to each next stop, as Apple's map has it (`FilmRoad`); a leg without one runs straight.
    /// `edition`: today's film (the standard) takes none of these options; the new film takes them all.
    public init(stops: [Stop], home: GeoCoordinate?, lens: FilmLens = .phone, calm: Bool = false, bloom: PhotoBloom = .build58,
                pairs: [Int: PhotoPair] = [:], opening: FilmOpening = .titleCard, ending: FilmEnding = .closingTitles,
                titles: Double? = nil, legLines: Bool = false, highlight: Int? = nil, lineupPhotos: Bool = false,
                wholeFirst: Int? = nil, ride: Bool = false, passing: Set<Int> = [], postcardLengths: [Int: Int] = [:],
                combined: Bool = false, longerCaptions: Bool = false, beginning: FilmBeginning = .photoAndRide,
                vias: [[GeoCoordinate]] = [], places: [[GeoCoordinate]]? = nil, roads: [[GeoCoordinate]] = [], edition: FilmEdition = .today) {
        self.init(FilmSetup(FilmAsk(stops: stops, home: home, lens: lens, calm: calm, bloom: bloom, pairs: pairs, opening: opening,
                                    ending: ending, titles: titles, legLines: legLines, highlight: highlight, lineupPhotos: lineupPhotos,
                                    wholeFirst: wholeFirst, ride: ride, passing: passing, postcardLengths: postcardLengths, combined: combined,
                                    longerCaptions: longerCaptions, beginning: beginning, vias: vias, places: places, roads: roads,
                                    edition: edition)))
    }

    /// The film `setup` allows: planned (`plannedFilm`), with its last picture (`FilmFinale`).
    init(_ setup: FilmSetup) {
        let ask = setup.ask, plan = Self.plannedFilm(setup)
        let finale = FilmFinale(setup, plan: plan)
        stops = ask.stops
        lens = ask.lens
        calm = ask.calm
        edition = ask.edition
        titles = ask.titles
        legLines = setup.legLines
        highlight = setup.highlight
        bloom = ask.bloom
        pairs = setup.pairs
        wholeFirst = setup.wholeFirst
        opening = setup.opening
        paperRoute = setup.paper
        paperCamera = setup.paper == nil ? nil : setup.overview
        rideOrigin = setup.origin
        ride = setup.rides
        combined = setup.combines
        beginning = setup.beginning
        home = setup.home
        route = setup.route
        ending = setup.ending
        lineupPhotos = setup.lineupPhotos
        start = plan.start
        duration = plan.duration
        reveals = plan.reveals
        preloads = plan.preloads
        visits = plan.visits
        shots = plan.shots
        lines = plan.lines
        endCardTime = plan.endCard
        endButtonsTime = plan.endButtons
        jumps = plan.jumps
        passing = Set(plan.passLeft.keys)
        passLeft = plan.passLeft
        openingDescent = plan.descent
        rideArc = plan.arc
        runTime = plan.run
        farewell = plan.farewell
        pops = plan.pops
        runShares = finale.runShares
        standingSide = finale.side
        leans = finale.leans
        lineupPlaces = finale.places
        lineupTurns = finale.turns
        legLineStarts = finale.legLineStarts
    }

    /// The film's plan for `setup` (`plan`, or `calmPlan` in the calm version). The camera glides on under the titles, a
    /// little farther and turning: where that brings a place lower than they leave room for, the trip lies that much
    /// higher (as long as it keeps `smallestBand`).
    static func plannedFilm(_ setup: FilmSetup) -> Plan {
        let ask = setup.ask, stops = ask.stops, lens = ask.lens
        func planned(_ band: Band?) -> Plan {
            ask.calm ? Self.calmPlan(stops: stops, home: setup.home, lens: lens, route: setup.route)
                : Self.plan(stops: stops, home: setup.home, lens: lens, route: setup.route, bloom: ask.bloom, pairs: setup.pairs,
                            overview: setup.paper == nil && setup.opening != .album ? nil : setup.overview, midst: setup.midst,
                            album: setup.opening == .album, ending: setup.ending, band: band,
                            highlight: setup.highlight, wholeFirst: setup.wholeFirst, ride: setup.rides, passing: ask.passing,
                            postcardLengths: ask.postcardLengths, combined: setup.combines, arc: setup.arc,
                            longerCaptions: ask.longerCaptions, paperTimes: setup.times, edition: ask.edition)
        }
        let band = setup.ending.runsLight ? Self.standingBand(stops: stops.count, lens: lens, titles: ask.titles) : nil
        var plan = planned(band)
        if let titles = ask.titles, var lowered = band {
            for _ in 0..<3 {
                guard let run = plan.run else { break }
                let cameras = [run.lowerBound, run.upperBound, plan.duration].map { Self.camera(plan.shots, at: $0) }
                let over = Self.lowestPlace(stops: stops, cameras: cameras, lens: lens) - Self.lowestPlace(titles: titles)
                let bottom = max(lowered.bottom - over / lens.height, lowered.top + Self.smallestBand)
                guard over > 0.5, bottom < lowered.bottom else { break }
                lowered.bottom = bottom
                plan = planned(lowered)
            }
        }
        return plan
    }
}
