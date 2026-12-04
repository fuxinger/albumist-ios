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

        public init(coordinate: GeoCoordinate, height: Double = 0) {
            self.coordinate = coordinate
            self.height = min(max(height, -450), 6_000)
        }
    }

    public let stops: [Stop]
    /// Where the film starts and ends, when it does (`homeLegRange`); never shown closer than the house allows.
    public let home: GeoCoordinate?
    public let lens: FilmLens
    public let calm: Bool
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
    }

    /// `titles`: where the closing titles' dark band begins on this screen (points from its top), as the app measures its
    /// card; Fable's idea 9 keeps the whole trip above it (`standingBand`). Nil: as low as Build 58's trip.
    /// `legLines`: a line in each flight from the trip's own days (Fable's idea 8, `FilmLegLine`); `highlight`: the stop
    /// of the film's high point (Fable's version 2, Ort 4); `lineupPhotos`: its finale's row of photos; `wholeFirst`: the
    /// stop whose photo stands whole first (version 2, Ort 1). None in the calm version.
    public init(stops: [Stop], home: GeoCoordinate?, lens: FilmLens = .phone, calm: Bool = false, bloom: PhotoBloom = .build58,
                pairs: [Int: PhotoPair] = [:], opening: FilmOpening = .titleCard, ending: FilmEnding = .closingTitles,
                titles: Double? = nil, legLines: Bool = false, highlight: Int? = nil, lineupPhotos: Bool = false,
                wholeFirst: Int? = nil, ride: Bool = false, passing: Set<Int> = [], combined: Bool = false,
                longerCaptions: Bool = false, beginning: FilmBeginning = .photoAndRide, vias: [[GeoCoordinate]] = []) {
        self.stops = stops
        self.lens = lens
        self.calm = calm
        self.titles = titles
        self.legLines = legLines && !calm
        let highlight = calm ? nil : highlight.flatMap { stops.indices.contains($0) ? $0 : nil }
        self.highlight = highlight
        self.bloom = bloom
        self.pairs = calm ? [:] : pairs.filter { stops.indices.contains($0.key) }
        let paired = self.pairs
        let whole = calm ? nil : wholeFirst.flatMap { stops.indices.contains($0) && paired[$0] == nil ? $0 : nil }
        self.wholeFirst = whole
        // Beginning A draws the route through the stops, seen from straight above (`overview`), and sinks to the first
        // stop: never from home (decided 2.12.2026, 22:36: the film starts at the first stop). A trip that no view up to
        // Apple's reach shows whole keeps the title card.
        // The big trip (film review 4.12.2026, probe 5): each leg runs through the places between its stops (`vias`).
        let line = FilmRoute(stops.map(\.coordinate), vias: vias)
        let overview = calm || opening != .signature ? nil : Self.overview(stops: stops, route: line, lens: lens)
        let paper = overview.flatMap { Self.paperRoute(route: line, stops: stops, camera: $0, lens: lens) }
        // Beginning B starts in the middle of the trip's first place, never from home either.
        let midst = opening == .midst && !calm && !stops.isEmpty
        self.opening = paper != nil ? opening : midst ? .midst : .titleCard
        paperRoute = paper
        paperCamera = paper == nil ? nil : overview
        // The combined film's beginning with the photo first and no ride (`FilmBeginning.photoThenDrawing`) rides nothing.
        let sinks = combined && beginning == .photoThenDrawing
        let origin = ride && !sinks && paper != nil ? overview.flatMap { Self.rideOrigin(overview: $0, lens: lens) } : nil
        rideOrigin = origin
        self.ride = origin != nil
        let rides = origin != nil
        let combines = combined && paper != nil && (rides || sinks)
        self.combined = combines
        self.beginning = combines ? beginning : .photoAndRide
        let times = Self.paperTimes(combined: combines, ride: rides, beginning: self.beginning)
        let arc = combines && rides ? origin.flatMap {
            Self.rideArc(from: $0.coordinate, stops: stops, route: line, start: times.setOff ?? times.fade)
        } : nil
        let kept = paper != nil || midst ? nil : home.flatMap { Self.keepsHome($0, stops: stops, lens: lens) ? $0 : nil }
        self.home = kept
        var points = stops.map(\.coordinate)
        if let kept { points = [kept] + points + [kept] }
        let path = FilmRoute(points, vias: kept == nil ? vias : [[]] + vias)
        route = path
        let ends = calm || stops.isEmpty ? FilmEnding.closingTitles : ending
        self.ending = ends
        self.lineupPhotos = lineupPhotos && ends == .lightRun
        let pairs = self.pairs
        func planned(_ band: Band?) -> Plan {
            calm ? Self.calmPlan(stops: stops, home: kept, lens: lens, route: path)
                : Self.plan(stops: stops, home: kept, lens: lens, route: path, bloom: bloom, pairs: pairs,
                            overview: paper == nil ? nil : overview, midst: midst, ending: ends, band: band, highlight: highlight,
                            wholeFirst: whole, ride: rides, passing: passing, combined: combines, arc: arc,
                            longerCaptions: longerCaptions, paperTimes: times)
        }
        let band = ends == .lightRun ? Self.standingBand(stops: stops.count, lens: lens, titles: titles) : nil
        var plan = planned(band)
        // The camera glides on under the titles, a little farther and turning: where that brings a place lower than they
        // leave room for, the trip lies that much higher (as long as it keeps `smallestBand`).
        if let titles, var lowered = band {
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
        self.passing = Set(plan.passLeft.keys)
        passLeft = plan.passLeft
        openingDescent = plan.descent
        rideArc = plan.arc
        runTime = plan.run
        pops = plan.pops
        runShares = plan.run == nil ? [] : Self.runShares(route: route, firstLeg: kept == nil ? 0 : 1, stops: stops.count)
        let standing = plan.run.map { run in [Self.camera(plan.shots, at: run.upperBound), Self.camera(plan.shots, at: plan.duration)] }
        let side = standing.map { Self.standingSide(stops: stops, cameras: $0, lens: lens) } ?? Self.roundSide
        standingSide = side
        let leaning = standing.map { Self.leans(stops: stops, side: side, cameras: $0, lens: lens) } ?? Array(repeating: 0, count: stops.count)
        leans = leaning
        let shots = plan.shots
        let leaving = self.lineupPhotos ? plan.pops.max().map { $0 + Self.lineupSettle } : nil
        // The combined film: the row in the trip's order, the photos fading out and in one after the other (`lineupFades`).
        let order = leaving.map { t in
            combines ? (places: Array(stops.indices), turns: Array(stops.indices))
                : Self.lineupOrder(stops: stops, camera: Self.camera(shots, at: t), lens: lens, side: side, leans: leaning)
        } ?? (places: Array(stops.indices), turns: Array(stops.indices))
        lineupPlaces = order.places
        lineupTurns = order.turns
        let visits = plan.visits, jumps = plan.jumps
        // The combined film: the line goes before the next place's name comes (`approach`).
        let named = self.combined && !self.calm
        legLineStarts = self.legLines ? visits.indices.dropLast().map { from in
            jumps.contains { $0.from == from } ? nil
                : Self.legLineStart(leaving: from, stops: stops, visits: visits, lens: lens,
                                    lead: Self.legLineLead(before: from + 1, visits: visits, jumps: jumps, named: named)) { Self.camera(shots, at: $0) }
        } : []
    }

    // MARK: What shows

    /// Everything the film shows at `time` (clamped to `start ... duration`).
    public func frame(at time: Double) -> FilmFrame {
        let t = min(max(time, start), duration)
        let camera = camera(at: t)
        var tips: [Double] = []
        var opacities: [Double] = []
        var pen: GeoCoordinate?
        // Beginning A: the whole route under the paper and as it goes, fading as the camera sinks to the first stop.
        let opened = openingLine(at: t)
        for (index, line) in lines.enumerated() {
            var (tip, opacity) = line.state(at: t)
            if tip == 0, opened > 0 { (tip, opacity) = (1, opened) }
            tips.append(tip)
            opacities.append(opacity)
            if !calm, tip > 0, tip < 1 { pen = route.legs[index].point(along: tip) }
        }
        let jump = jumps.firstIndex { t > $0.start && t < $0.end }
        let line = jump.map { FilmJumpLine(jump: $0, opacity: jumps[$0].line(at: t)) }
        var frame = FilmFrame(camera: camera, lineTips: tips, lineOpacities: opacities, pen: pen, markers: markers(at: t),
                     house: houseOpacity(camera), photo: photo(at: t), mapDim: mapDim(at: t), cover: cover(at: t),
                     title: opening != .titleCard ? 0 : 1 - Self.ramp(t, from: 0, seconds: Self.titleFade),
                     endCard: Self.ramp(t, from: endCardTime, seconds: ending == .lightRun ? Self.endRowFade : Self.endCardFade),
                     endButtons: Self.ramp(t, from: endButtonsTime, seconds: Self.endButtonsFade),
                     veil: jump.map { jumps[$0].veil(at: t) } ?? 0, jumpLine: line, second: second(at: t),
                     opening: openingFrame(at: t), run: run(at: t), endRows: endRows(at: t), midst: midstFrame(at: t, camera: camera),
                     legLine: legLine(at: t))
        if lineupPhotos {
            frame.lineup = stops.indices.map { lineup($0, at: t) }
            frame.finalPhoto = finalPhoto(at: t)
        }
        frame.ride = rideLight(at: t)
        frame.postcard = postcard(at: t)
        frame.coldOpen = coldOpen(at: t)
        frame.approach = approach(at: t)
        return frame
    }

    /// The part of the film `time` lies in, for the measurement of how smoothly each part played.
    public func part(at time: Double) -> FilmPart {
        if visits.contains(where: { time >= $0.open && time < $0.closed }) { return .photo }
        if time < 0 { return .intro }
        if time >= endCardTime { return .ending }
        return .flight
    }

    /// Where the camera is at `time`.
    public func camera(at time: Double) -> FilmCamera {
        Self.camera(shots, at: min(max(time, start), duration))
    }

    /// Where the camera of `shots` is at `t`: the shots are in time order, the last one whose start has come.
    static func camera(_ shots: [TimedShot], at t: Double) -> FilmCamera {
        var low = 0, high = shots.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if shots[middle].start <= t { low = middle } else { high = middle - 1 }
        }
        return shots[low].shot.camera(at: t)
    }

    /// The width of the ground across the screen at the camera's point: what the house rule asks.
    public func viewWidth(_ camera: FilmCamera) -> Double { camera.distance * lens.widthPerDistance }

    // MARK: Pieces of the frame

    func markers(at t: Double) -> [FilmMarker] {
        visits.enumerated().map { index, visit in
            // Fable's idea 9: it springs up on its stem as the light at the end reaches it (`lift`).
            if t >= visit.closed { return FilmMarker(kind: .photo, opacity: 1, lift: lift(index, at: t)) }
            if calm, t >= visit.shrink {
                return FilmMarker(kind: .photo, opacity: Self.ramp(t, from: visit.shrink, seconds: visit.closed - visit.shrink))
            }
            // In two beats the dot stays under the small card, where the photo comes from, until the map is dark.
            if t >= visit.open { return FilmMarker(kind: .dot, opacity: visit.standing > visit.open && t < visit.dark ? 1 : 0) }
            // Beginning A: every stop's dot with the whole route (`openingLine`), as on the paper.
            return FilmMarker(kind: .dot, opacity: max(Self.ramp(t, from: visit.dot, seconds: Self.dotFade), openingLine(at: t)))
        }
    }

    func photo(at t: Double) -> FilmPhoto? {
        guard let index = visits.firstIndex(where: { t >= $0.open && t < $0.closed }) else { return nil }
        let visit = visits[index]
        // A photo standing whole first (`wholeFirst`) fills the screen only once it has gone from its whole place there.
        let pushes = visit.filling?.lowerBound ?? visit.full, fills = visit.filling?.upperBound ?? visit.full
        let push = Self.ramp(t, from: pushes, seconds: visit.shrink - pushes)
        let scale = calm ? 1 : 1 + Self.photoPush * push
        // The name comes 0.3 s before the photo fills the screen (Build 58: 0.3 s after it opened, 0.6 s growth), never
        // while it is still small over the map.
        let captionIn = calm ? visit.open + Self.captionDelay
            : max(visit.open + Self.captionDelay, fills - (Self.photoGrow - Self.captionDelay))
        let caption = Self.fade(t, in: captionIn, Self.captionFade, out: visit.fall - Self.captionLead, Self.captionLead)
        if calm {
            let opacity = t < visit.shrink ? Self.ramp(t, from: visit.open, seconds: visit.full - visit.open)
                : 1 - Self.ramp(t, from: visit.shrink, seconds: visit.closed - visit.shrink)
            return FilmPhoto(stop: index, growth: 1, opacity: opacity, scale: 1, caption: caption)
        }
        let (growth, lift) = Self.bloom(visit, at: t)
        // Stacked with the second, the first goes from the whole screen to its place above it as the second glides in.
        let share = visit.pair?.form == .stacked ? FlightPace.smootherstep((t - visit.slide) / (visit.slid - visit.slide)) : 0
        // Standing whole, it pushes on to the screen's cut softly („dann schiebt es sich zum bildfüllenden Ausschnitt“).
        let whole = visit.filling.map { 1 - FlightPace.smootherstep((t - $0.lowerBound) / max($0.upperBound - $0.lowerBound, 0.01)) } ?? 0
        return FilmPhoto(stop: index, growth: growth, opacity: 1, scale: scale, caption: caption, lift: lift, pair: share, whole: whole)
    }

    /// The second photo of a stop with two (Fable's idea 5): glides in over the first and goes back into the stop's
    /// point before it, fading as it gets there (the first's round photo shows in the marker).
    func second(at t: Double) -> FilmSecondPhoto? {
        guard !calm, let index = visits.firstIndex(where: { $0.pair != nil && t >= $0.slide && t < $0.fall + Self.photoShrink }),
              let pair = visits[index].pair else { return nil }
        let visit = visits[index]
        let x = min(max((t - visit.slide) / (visit.slid - visit.slide), 0), 1)
        // A print laid down: fast at first, settling softly.
        let slide = 1 - pow(1 - x, 3)
        let growth = t < visit.fall ? 1 : 1 - FlightPace.smoothstep((t - visit.fall) / Self.photoShrink)
        return FilmSecondPhoto(stop: index, pair: pair, slide: slide, growth: growth, opacity: min(growth / Self.secondFadeBelow, 1))
    }

    /// How far the photo of `visit` has grown at `t` (0 its round marker, 1 the whole screen) and how far it stands above
    /// its place (1 the small card of two beats just above it).
    static func bloom(_ visit: Visit, at t: Double) -> (growth: Double, lift: Double) {
        if t >= visit.shrink { return (1 - FlightPace.smoothstep((t - visit.shrink) / (visit.closed - visit.shrink)), 0) }
        let card = PhotoBloom.cardGrowth
        if visit.standing > visit.open {
            if t < visit.standing {
                let lifted = FlightPace.smootherstep((t - visit.open) / (visit.standing - visit.open))
                return (card * lifted, lifted)
            }
            if t < visit.growing { return (card, 1) }
            let grown = FlightPace.smootherstep((t - visit.growing) / (visit.full - visit.growing))
            return (card + (1 - card) * grown, 1 - grown)
        }
        return (FlightPace.smootherstep((t - visit.open) / (visit.full - visit.open)), 0)
    }

    func mapDim(at t: Double) -> Double {
        for visit in visits where t >= visit.open && t < visit.closed {
            if calm { return photo(at: t)?.opacity ?? 0 }
            if t < visit.light { return Self.ramp(t, from: visit.dark - Self.dimSeconds, seconds: Self.dimSeconds) }
            return 1 - Self.ramp(t, from: visit.light, seconds: Self.dimSeconds)
        }
        return 0
    }

    /// The dark cover at the start: none under beginning A's paper.
    func cover(at t: Double) -> Double { opening != .titleCard ? 0 : 1 - Self.ramp(t, from: 0, seconds: Self.coverFade) }

    func houseOpacity(_ camera: FilmCamera) -> Double {
        guard home != nil else { return 0 }
        let width = viewWidth(camera)
        let low = MapHome.houseMinimumWidthMeters, high = MapHome.houseMaximumWidthMeters
        guard MapHome.showsHouse(atWidth: width) else { return 0 }
        return FlightPace.smoothstep((width - low) / (low * 0.2)) * (1 - FlightPace.smoothstep((width - high * 0.9) / (high * 0.1)))
    }

    // MARK: Easing

    /// 0 before `from`, 1 after `seconds`, smooth in between.
    static func ramp(_ t: Double, from: Double, seconds: Double) -> Double {
        guard seconds > 0 else { return t >= from ? 1 : 0 }
        return FlightPace.smoothstep((t - from) / seconds)
    }

    /// In from `inStart` over `inSeconds`, out until `outEnd` over `outSeconds`.
    static func fade(_ t: Double, in inStart: Double, _ inSeconds: Double, out outEnd: Double, _ outSeconds: Double) -> Double {
        ramp(t, from: inStart, seconds: inSeconds) * (1 - ramp(t, from: outEnd - outSeconds, seconds: outSeconds))
    }
}

// MARK: - Camera shots

/// One piece of the camera's way: a still view, a flight, the slow glide after a landing, or the last glide under the
/// closing titles.
enum Shot: Sendable {
    case still(FilmCamera)
    case flight(FilmFlight)
    case drift(Drift)
    case glide(Glide)

    func camera(at t: Double) -> FilmCamera {
        switch self {
        case .still(let camera): camera
        case .flight(let flight): flight.camera(at: t)
        case .drift(let drift): drift.camera(at: t)
        case .glide(let glide): glide.camera(at: t)
        }
    }
}

struct TimedShot: Sendable {
    var start: Double
    var shot: Shot
}

/// How steep the camera looks at a distance: `low` near the ground (under `lowDistance`), `high` far up (over
/// `highDistance`), smooth in between.
struct PitchPlan: Sendable {
    var low: Double
    var high: Double
    var lowDistance = TripFlight.pitchLowDistance
    var highDistance = TripFlight.pitchHighDistance

    func pitch(at distance: Double) -> Double {
        let x = (log(max(distance, 1)) - log(lowDistance)) / (log(highDistance) - log(lowDistance))
        return low + (high - low) * FlightPace.smoothstep(x)
    }
}

struct FilmFlight: Sendable {
    /// Which flight of the film it is.
    enum Role: Sendable {
        /// From home to the first stop, or gliding in to it without home.
        case first
        /// From one stop to the next.
        case leg
        /// From the last stop up to the whole trip.
        case rise
        /// A time jump's departure (Fable's idea 3, `FilmJump`): the first seconds of a cruise out along the line ...
        case departure
        /// ... and its approach, the last seconds of a cruise in to the next stop.
        case approach
    }

    var role: Role
    var path: FlightPath
    var pace: FlightPace
    var start: Double
    var duration: Double
    var fromHeight: Double
    var toHeight: Double
    /// A fixed compass direction, or `nil`: along the way.
    var heading: Double?
    var pitch: PitchPlan
    /// The turn off the way as the camera comes down to the stop it lands at (`TripFlight.landingTurn`), if any.
    var turn: HeadingTurn?
    /// Where the camera looks at the start and at the end instead of along the way: past a side place (`FilmPass`) it
    /// looks halfway between the legs there.
    var startBearing: Double?
    var endBearing: Double?
    /// The combined film's flight down to the first stop: the point the camera looks at rides the light's curve around
    /// the route (`FilmRideArc`) instead of the straight way.
    var arc: FilmRideArc?

    var end: Double { start + duration }

    func spot(at t: Double) -> FlightPath.Spot {
        var spot = path.at(pace.share(at: timeShare(t)))
        if let arc { spot.center = arc.center(at: t, along: spot.along, straight: spot.center) }
        return spot
    }

    func timeShare(_ t: Double) -> Double { duration > 0 ? min(max((t - start) / duration, 0), 1) : 1 }

    func camera(at t: Double) -> FilmCamera {
        camera(for: spot(at: t), at: t)
    }

    /// Where the camera looks at `t`: along the way (`baseHeading(at:)`), turned off it as it comes down to the stop
    /// (`turn`).
    func heading(at t: Double) -> Double {
        FilmCamera.normalized(baseHeading(at: t) + (turn?.angle(at: t) ?? 0))
    }

    /// Along the way, the camera turns from the way's direction at the start to the one at the end evenly over the
    /// flight: on a long leg the great circle turns most near its middle, where the camera passes it fastest
    /// (3,000 km: 20° a second), so following it there would spin the globe.
    func baseHeading(at t: Double) -> Double {
        if let heading { return heading }
        let start = startBearing ?? path.bearing(along: 0)
        return FilmCamera.normalized(start + FilmCamera.turn(from: start, to: endBearing ?? path.bearing(along: 1)) * FlightPace.smoothstep(timeShare(t)))
    }

    /// The fastest the way's own direction turns the camera (`baseHeading(at:)`), in degrees a second.
    var fastestBaseTurn: Double {
        guard heading == nil, duration > 0 else { return 0 }
        return 1.5 * abs(FilmCamera.turn(from: startBearing ?? path.bearing(along: 0), to: endBearing ?? path.bearing(along: 1))) / duration
    }

    func camera(for spot: FlightPath.Spot, at t: Double) -> FilmCamera {
        let distance = spot.width / FilmLens.extentPerDistance
        let height = fromHeight + (toHeight - fromHeight) * spot.along
        return TripFlight.camera(looking: spot.center, height: height, distance: distance, pitch: pitch.pitch(at: distance),
                                 heading: heading(at: t))
    }
}

/// After a landing the camera keeps coming closer, slower and slower, while the photo grows (blind check 6, M4: no
/// stop at the landing), and goes on turning as it came down (`HeadingTurn`).
struct Drift: Sendable {
    var start: Double
    var target: GeoCoordinate
    var height: Double
    var distance: Double
    var pitch: Double
    /// The way's direction at the landing; the camera looks this far turned by `turn`.
    var heading: Double
    /// How fast it comes closer at the start (share of the distance per second).
    var rate: Double
    var turn: HeadingTurn?

    static let seconds = 1.2

    func camera(at t: Double) -> FilmCamera {
        let elapsed = max(t - start, 0)
        let closer = rate * Self.seconds * (1 - exp(-elapsed / Self.seconds))
        return TripFlight.camera(looking: target, height: height, distance: distance * exp(-closer), pitch: pitch,
                                 heading: heading + (turn?.angle(at: t) ?? 0))
    }
}

/// Under the closing titles the camera glides on the way it came, slower and slower, and turns a little (Fuchs
/// 2.12.2026: "Da fehlt ein richtig schönes Ende"): the picture stays alive and never stops hard.
struct Glide: Sendable {
    var start: Double
    var target: GeoCoordinate
    var distance: Double
    var pitch: Double
    var heading: Double
    /// How fast it moved away (positive) or closer at the start: d ln(distance) per second.
    var rate: Double
    /// Degrees it turns in all, evenly eased over `TripFlight.endGlideSeconds`.
    var turn: Double

    /// The time over which its speed falls to a third.
    static let slowing = 3.0

    func camera(at t: Double) -> FilmCamera {
        let elapsed = max(t - start, 0)
        let away = rate * Self.slowing * (1 - exp(-elapsed / Self.slowing))
        let turned = turn * FlightPace.smoothstep(elapsed / TripFlight.endGlideSeconds)
        return TripFlight.camera(looking: target, height: 0, distance: distance * exp(away), pitch: pitch, heading: heading + turned)
    }
}

/// How far a leg of the line is drawn over time.
enum LineGrowth: Sendable {
    /// The share of the way at `start + i * step` (the film's own version).
    case table(start: Double, step: Double, tips: [Double])
    /// The whole leg fading in from `start` (the calm version).
    case fade(start: Double, seconds: Double)

    func state(at t: Double) -> (tip: Double, opacity: Double) {
        switch self {
        case .fade(let start, let seconds):
            let opacity = TripFlight.ramp(t, from: start, seconds: seconds)
            return (opacity > 0 ? 1 : 0, opacity)
        case .table(let start, let step, let tips):
            guard t > start, !tips.isEmpty else { return (0, 1) }
            let x = (t - start) / step
            guard x < Double(tips.count - 1) - 1e-6 else { return (tips[tips.count - 1], 1) }
            let index = Int(x)
            // The way home drawn at once out of view (`TripFlight.returnGrowth`): no end in between.
            if tips[index + 1] == 1, 1 - tips[index] > 0.05 { return (tips[index], 1) }
            let fraction = x - Double(index)
            return (tips[index] + (tips[index + 1] - tips[index]) * fraction, 1)
        }
    }
}
