import Foundation
import AlbumistCore

extension TripFlight {
    // MARK: Camera

    /// From the eye to the stop when the camera lands (Fable 2.12.2026, idea 2 „Reiseflug: Strecke machen, dann
    /// näher“: „bis der Ort rund 2 km entfernt liegt“; Fuchs 2.12. 23:12 „näher an den Ort“). Build 58 landed at 3,800 m
    /// (blind check 6, M1: "nur bis erkennbar"); the sharpness of Apple's pictures stays the limit.
    static let landingDistance = 2_000.0
    /// Tilt near the ground and high up (blind check 6, S1: at most 15° at the top, so both ends show). A cruise keeps
    /// the landing tilt all the way (Fable, Schritt 7: „Blick höchstens 45 Grad, kein Horizont im Bild“; Apple allows
    /// 35° above 2,620 m).
    static let landingPitch = 33.0
    static let flightTopPitch = 10.0
    static let pitchLowDistance = 6_000.0
    static let pitchHighDistance = 120_000.0
    /// The tilt stays this far under Apple's cap (`FilmLens.maximumPitch(at:)`): over it the picture jumps.
    static let pitchBelowApple = 1.5
    /// Both ends of a leg are this far inside the screen at the top of its flight (Build 58's arc).
    static let topMargin = 0.1
    /// The rise of a flight (`FlightPath.rho`): from the first value up, until both ends show at the top.
    static let firstRho = 1.55
    static let rhoStep = 0.05
    static let largestRho = 2.8
    /// Path length (`FlightPath.pathLength`) per second, on average: a 30 km leg took about 7.5 s on Build 58's arc
    /// (blind check 6, M7: 6 to 7 s; a little longer, since the camera rose until both ends showed).
    static let flightPace = 0.6
    /// A leg's cruise (Fable 2.12.2026, idea 2 „Reiseflug: Strecke machen, dann näher“; Fuchs 2.12. 23:12 „Die Kamera
    /// geht etwas zu hoch, lieber etwas Strecke machen und dann näher an den Ort zoomen“): its top lies this many times
    /// the leg away, a third of Build 58's arc (about 2.5 times; Fable's test: at most half) ...
    static let cruiseHeight = 0.8
    /// ... its rise (`FlightPath.rho`): larger than the arc's, so rising and coming down take less of the way and the
    /// land runs slower under the glide (Fable, Schritt 7: „Tempo am Boden gedeckelt“) ...
    static let cruiseRho = 2.0
    /// ... its pace (path length per second, gathering speed and slowing down over these shares of its time): a 40 km
    /// leg in about 9.7 s (Fable: 8 s; Build 58: 8.3 s), the ground at most about 0.45 screen heights a second at the
    /// glide (Build 58: 0.4; measured on Linux 3.12.2026); with more than six stops faster, as their flights are
    /// shorter (`flightSeconds`). It slows down over 40 % of its time: coming down to 2 km, the point the camera looks
    /// at stays nearer the middle while Apple's height under it changes (`FilmFollow`) ...
    static func cruisePace(stops: Int) -> Double { stops <= 6 ? 0.75 : 0.9 }
    static let cruiseRamps = (in: 0.22, out: 0.4)
    /// ... and from this length on a leg keeps Build 58's arc (Fable, idea 3: over about 300 km a time jump; a little
    /// over 300 km, so a leg of 300 km cruises for sure).
    static let cruiseLongest = 310_000.0
    /// How fast the camera still comes closer when it lands (share of its distance per second).
    static let landingZoom = 0.08

    /// How long a flight takes at least and at most; with many stops a little shorter.
    static func flightSeconds(stops: Int) -> ClosedRange<Double> { stops <= 6 ? 5...13 : 4.5...10 }
    /// An arc (Build 58's flight: from home, up to the whole trip, a leg of `cruiseLongest` or more) may take this much
    /// longer than `flightSeconds`: landing at 2 km instead of 3.8 km (Fable's idea 2) adds the zoom between them at
    /// each end, ln(3.8 / 2) at the arc's ρ and pace, and the far ones, already as long as they may be, would zoom faster.
    static let closerLanding = 2 * log(3_800 / landingDistance) / (firstRho * flightPace)

    // MARK: Home

    /// The film starts at home when the first stop is this far away at least (closer the line would be a dot) ...
    static let shortestHomeLeg = 60_000.0
    /// ... and when first and last stop lie at most this far from home (farther the house is no longer shown).
    static let longestHomeLeg = 3_000_000.0

    static func keepsHome(_ home: GeoCoordinate, stops: [Stop], lens: FilmLens) -> Bool {
        guard let first = stops.first, let last = stops.last, home.isPlausible else { return false }
        let out = GeoMath.distance(home, first.coordinate), back = GeoMath.distance(home, last.coordinate)
        return out >= shortestHomeLeg && out <= longestHomeLeg && back <= longestHomeLeg
    }

    // MARK: Opening

    /// The title card with the trip's numbers shows at least this long before the map (Fuchs 2.12.2026: "Evtl mit ein
    /// paar coolen Start Infos"), from the film's start (`FilmTimeline.isWarm`); longer while the hidden map loads the
    /// first flight, at most `FilmTimeline.longestTitle` in all.
    static let coverSeconds = 2.6
    static let coverFade = 0.8
    /// The title card goes a little faster than the cover under it.
    static let titleFade = 0.6
    /// The first flight starts while the cover fades: no still picture after the title card.
    static let firstFlightStart = 0.5
    /// Home at the start (Fuchs 2.12.2026: "Der Anfang war nicht 3d und sollte evtl unten von zuhause starten. Dann erst
    /// hochgehen"): low and tilted, looking towards the first stop, about 15 km of ground across the screen. That is
    /// 1.5 times the 10 km rounding of home (`MapHome.gridMeters`): it shows the area, never a street, and no house (the
    /// house shows only in views 300 to 3,000 km wide).
    static let homeStartWidth = 1.5 * MapHome.gridMeters
    static let homePitch = 33.0
    /// Without home: the first stop from a little farther, gliding in.
    static let approachFactor = 2.2
    static let approachSeconds = 3.4
    static let dotFade = 0.4

    // MARK: Photos

    static let photoDelay = 0.15
    /// The photo fills the screen in this time, without a long tail (blind check 6, M5).
    static let photoGrow = 0.6
    /// The map goes under the photo's soft colours before the photo reaches Apple's logo and legal link at the bottom,
    /// and shows again only after it left them, so no map shows without them (blind check 6, M5). Growing from its place
    /// in the middle, the photo reaches them at about 0.85 of its growth (390 × 844 points: 0.85, 375 × 667: 0.81). The
    /// fade took 0.15 s while it went to black (a flash, fifth recording, M3); into the photo's colours it is softer.
    static let dimSeconds = 0.25
    static let growthAtLogo = 0.78
    /// How long a photo fills the screen (M7: 4.5 s); with many stops a little shorter.
    static func photoSeconds(stops: Int) -> Double { stops <= 6 ? 4.5 : 3.6 }
    /// Fable's version 2, Ort 1 (T1d): the whole photo stands this long over its soft tone, long enough to take in a
    /// landscape photo once whole, then pushes on to the screen's cut in this time, as softly as two beats' growth.
    static let wholeStands = 1.2
    static let wholePush = 1.0
    static let photoShrink = 0.8
    /// The second photo of a pair fades while it is smaller than this share of its print, going back into the point.
    static let secondFadeBelow = 0.25
    static let photoPush = 0.06
    static let captionDelay = 0.3
    static let captionFade = 0.5
    /// The caption goes 0.3 s before the photo shrinks (blind check 6, K3).
    static let captionLead = 0.3
    /// The view the map shows before the photo shrinks back, drawn by then.
    static let departureLead = 1.0

    // MARK: End

    /// The whole trip at the end in the upper part of the screen, north up and tilted in 3D, above the closing titles
    /// (Fuchs 2.12.2026: "Der Schluss ist auch sehr merkwürdig. Da fehlt ein richtig schönes Ende"; the first recording
    /// showed the trip small in a wide map, home far above it).
    static let finaleBand = Band(top: 0.14, bottom: 0.55, left: 0.1, right: 0.9)
    /// Home is part of the last picture only when the trip with it is at most this much farther away; else the way home
    /// leaves the picture and the trip stays big.
    static let finaleHomeFactor = 1.8
    /// The tilt of the last picture: 3D up to `finaleNearDistance`, flatter for a trip across a continent.
    static let finalePitchNear = 30.0
    static let finalePitchFar = 8.0
    static let finaleNearDistance = 150_000.0
    static let finaleFarDistance = 2_000_000.0
    static let smallestFinaleDistance = 20_000.0
    /// The last picture is never farther than this, so the glide under the closing titles (`Glide`) still moves away
    /// within Apple's reach (`FilmLens.farthestDistance`); upright the Earth is then a little wider than the screen.
    static let farthestFinaleDistance = FilmLens.farthestDistance * exp(-endGlideRate * Glide.slowing)
    /// The trip counts as in the middle of the band's height within this share of the screen's height (`framing`) ...
    static let centredBy = 0.01
    /// ... and the search for the middle stops within this many points.
    static let centredWithin = 0.5
    /// To put the trip in the middle of the band the last picture looks at most this far back from the trip's middle:
    /// half the picture's height, and never more than 40° of the globe (farther the globe squeezes the trip at its top;
    /// a trip across a continent and more then sits lower in the band).
    static func longestMove(at distance: Double) -> Double {
        min(0.5 * distance * FilmLens.extentPerDistance, GeoMath.earthRadiusMeters * 40 * .pi / 180)
    }
    /// A place in the last picture is seen at least this many degrees above the horizon, never on the globe's rim
    /// (`Framing.look`).
    static let aboveHorizon = 5.0
    /// Across nearly half the globe all places are at least this share of the screen from its edges (`globeView`).
    static let globeMargin = 0.05
    /// The camera reaches the last picture still moving away this fast (d ln(distance) per second), and glides on.
    static let endGlideRate = 0.025
    /// The glide under the closing titles lasts this long and turns this far (never hard to a stop).
    static let endGlideSeconds = 9.0
    static let endGlideTurn = 5.0
    /// The closing titles come while the camera glides into the last picture, the buttons after them.
    static let endCardLead = 0.5
    static let endCardFade = 0.8
    static let endButtonsDelay = 1.4
    static let endButtonsFade = 0.5

    // MARK: Calm version

    /// The title card stands as long as in the film: its numbers stand still, and 1.0 s was hardly enough to read them
    /// (second check 2.12.2026, K8).
    static let calmCover = coverSeconds
    static let calmPhotoFade = 0.6
    static let calmPhotoSeconds = 4.0
    static let calmLegFade = 0.6
    static let calmPause = 1.4

    /// A part of the screen, as shares of its width and height from the top left corner.
    struct Band: Sendable {
        var top: Double
        var bottom: Double
        var left: Double
        var right: Double

        var middle: Double { (top + bottom) / 2 }
    }

    struct Plan {
        var start: Double
        var duration: Double
        var reveals: [Double]
        var preloads: [FilmPreload]
        var visits: [Visit]
        var shots: [TimedShot]
        var lines: [LineGrowth]
        var endCard: Double
        var endButtons: Double
        var jumps: [FilmJump] = []
        /// Beginning A (`FilmOpening.signature`): when the camera sinks from the whole route to the first stop.
        var descent: ClosedRange<Double>?
        /// Fable's idea 9 (`FilmEnding.lightRun`): when the light runs along the line, and reaches each stop.
        var run: ClosedRange<Double>?
        var pops: [Double] = []
        /// The side places passed (`TripFlight.passing`), each with the side its postcard stands on.
        var passLeft: [Int: Bool] = [:]
        /// The combined film: the light's curve to the first stop, if the camera can ride it (`FilmRideArc`).
        var arc: FilmRideArc?
    }

    // MARK: The film

    /// `overview`: beginning A's view over the whole route (`FilmOpening.signature`), where the film starts under the
    /// paper; else it starts under the title card.
    /// `band`: where the whole trip lies in the last picture (`finaleBand`, Fable's idea 9 `standingBand`).
    static func plan(stops: [Stop], home: GeoCoordinate?, lens: FilmLens, route: FilmRoute, bloom: PhotoBloom = .build58,
                     pairs: [Int: PhotoPair] = [:], overview: FilmCamera? = nil, midst: Bool = false, ending: FilmEnding = .closingTitles,
                     band: Band? = nil, highlight: Int? = nil, wholeFirst: Int? = nil, ride: Bool = false, passing: Set<Int> = [],
                     combined: Bool = false, arc: FilmRideArc? = nil, longerCaptions: Bool = false,
                     paperTimes: PaperTimes? = nil) -> Plan {
        guard !stops.isEmpty else { return emptyPlan(lens: lens) }
        var planner = FilmPlanner(stops: stops, home: home, lens: lens, route: route, bloom: bloom, pairs: pairs, overview: overview,
                                  midst: midst, ending: ending, band: band, highlight: highlight, wholeFirst: wholeFirst, ride: ride,
                                  passing: passing, combined: combined, arc: arc, longerCaptions: longerCaptions, paperTimes: paperTimes)
        return planner.run()
    }

    /// The calm version (Reduce Motion): the whole trip from above all the time; legs and photos fade in and out.
    static func calmPlan(stops: [Stop], home: GeoCoordinate?, lens: FilmLens, route: FilmRoute) -> Plan {
        guard !stops.isEmpty else { return emptyPlan(lens: lens) }
        let finale = finaleView(stops: stops, home: home, lens: lens, vias: route.legs.flatMap(\.vias))
        let camera = Self.camera(looking: finale.target, height: 0, distance: finale.distance, pitch: finale.pitch, heading: 0)
        var lines: [LineGrowth] = []
        var dot = 1.2
        if home != nil { lines.append(.fade(start: dot, seconds: calmLegFade)) }
        var visits: [Visit] = []
        var open = home == nil ? 3.0 : 3.6
        for index in stops.indices {
            let full = open + calmPhotoFade, shrink = full + calmPhotoSeconds, closed = shrink + calmPhotoFade
            visits.append(Visit(dot: dot, arrival: open, open: open, standing: open, growing: open, full: full, shrink: shrink,
                                closed: closed, dark: full, light: shrink, pair: nil, slide: shrink, slid: shrink, fall: shrink))
            dot = closed + 0.2
            if index + 1 < stops.count || home != nil { lines.append(.fade(start: dot, seconds: calmLegFade)) }
            open = closed + calmPause
        }
        let endCard = (visits.last?.closed ?? 0) + 0.9
        return Plan(start: -calmCover, duration: endCard + endButtonsDelay + endButtonsFade + 2, reveals: [0],
                    preloads: [FilmPreload(start: -calmCover, reveal: 0, views: [camera])], visits: visits,
                    shots: [TimedShot(start: -calmCover, shot: .still(camera))], lines: lines, endCard: endCard,
                    endButtons: endCard + endButtonsDelay)
    }

    /// The `x` in 0 ... 1 where the rising `curve` reaches `y`.
    static func inverse(_ curve: (Double) -> Double, _ y: Double) -> Double {
        var low = 0.0, high = 1.0
        for _ in 0..<40 {
            let middle = (low + high) / 2
            if curve(middle) < y { low = middle } else { high = middle }
        }
        return (low + high) / 2
    }

    static func emptyPlan(lens: FilmLens) -> Plan {
        let camera = FilmCamera(center: GeoCoordinate(latitude: 0, longitude: 0), distance: 20_000_000, pitch: 0, heading: 0)
        return Plan(start: 0, duration: 0, reveals: [], preloads: [], visits: [], shots: [TimedShot(start: 0, shot: .still(camera))],
                    lines: [], endCard: 0, endButtons: 0)
    }

    // MARK: Flights

    /// A pace that lands with the camera still coming closer at `landingZoom`: on an arc it slows at the top, where both
    /// ends show; on a cruise it glides evenly over the way (Fable's idea 2: „gleitet sie der Linie nach“), with
    /// `cruiseRamps`.
    static func landingPace(_ path: FlightPath, seconds: Double, rampIn: Double? = nil) -> FlightPace {
        pace(path, seconds: seconds, endRate: landingZoom, rampIn: rampIn)
    }

    /// A pace whose end still zooms at `endRate` (d ln(distance) per second, either way), not at rest; a cruise gathers
    /// speed over `rampIn` of its time if given (a time jump's departure, `jumpRampIn`).
    static func pace(_ path: FlightPath, seconds: Double, endRate: Double, rampIn: Double? = nil) -> FlightPace {
        var ratio = 0.06
        let cruise = path.glideShares != nil
        let top = cruise ? nil : path.apexShare
        let ramps = cruise ? (rampIn ?? cruiseRamps.in, cruiseRamps.out) : (FlightPace.rampIn, FlightPace.rampOut)
        var pace = FlightPace(endRatio: ratio, topShare: top, ramps: ramps)
        let rate = abs(path.zoomRate(at: 1))
        guard rate > 1e-6, seconds > 0 else { return pace }
        for _ in 0..<3 {
            let actual = rate * pace.endSpeed / seconds
            ratio = min(max(ratio * endRate / max(actual, 1e-9), 0), 0.35)
            pace = FlightPace(endRatio: ratio, topShare: top, ramps: ramps)
        }
        return pace
    }

    /// How fast the camera zooms at the end of `flight`: d ln(distance) per second (negative while it comes closer).
    static func endZoom(_ flight: FilmFlight) -> Double {
        guard flight.duration > 0 else { return 0 }
        return flight.path.zoomRate(at: 1) * flight.pace.endSpeed / flight.duration
    }

    /// How fast the camera comes closer as it lands (share of its distance per second).
    static func landingRate(_ flight: FilmFlight) -> Double {
        guard flight.duration > 0 else { return 0 }
        return max(0, -flight.path.zoomRate(at: 1) * flight.pace.endSpeed / flight.duration)
    }
}

/// Works out the film (`TripFlight.plan`): the first flight (from home, or gliding in to the first stop), then for each
/// stop its landing, its photo and the flight on, with what the hidden map visits while the photo fills the screen, and
/// the glide under the closing titles.
struct FilmPlanner {
    typealias Film = TripFlight

    let stops: [TripFlight.Stop]
    let home: GeoCoordinate?
    let lens: FilmLens
    let route: FilmRoute
    let landingWidth = Film.landingDistance * FilmLens.extentPerDistance
    let bounds: ClosedRange<Double>
    let legPitch = PitchPlan(low: Film.landingPitch, high: Film.flightTopPitch)
    /// A cruise keeps the landing tilt (its top lies under `Film.cruiseLongest` times `Film.cruiseHeight`).
    let cruisePitch = PitchPlan(low: Film.landingPitch, high: Film.landingPitch)
    let finale: TripFlight.Finale
    /// The legs that jump (by the stop they leave; Fable's idea 3, `TripFlight.jumpingLegs`).
    let jumpingLegs: Set<Int>
    /// How each photo comes out of its place (Fable's idea 4, `PhotoBloom`).
    let bloom: PhotoBloom
    /// The stops with two photos (Fable's idea 5, `PhotoPair`).
    let pairs: [Int: PhotoPair]
    /// Beginning A's view over the whole route (`FilmOpening.signature`), if the film begins so.
    let overview: FilmCamera?
    /// Whether the film begins in the middle of its first place (beginning B, `FilmOpening.midst`).
    let midst: Bool
    /// The stop of the film's high point (`TripFlight.highlight`), if any.
    let highlight: Int?
    /// The stop whose photo stands whole first (`TripFlight.wholeFirst`), if any.
    let wholeFirst: Int?
    /// Whether the camera rides a light to the first stop (Fuchs 4.12.2026, `TripFlight.ride`).
    let ride: Bool
    /// The combined film (`TripFlight.combined`): its paper's moments, the light's curve to the first stop (`arc`), a
    /// calmer and shorter high point; and with the largest text each landing's photo a little longer (`longerCaptions`).
    let combined: Bool
    let arc: FilmRideArc?
    let longerCaptions: Bool
    /// Beginning A's moments on the paper (`TripFlight.paperTimes`).
    let paperTimes: Film.PaperTimes
    /// The side places the camera passes, by stop (`TripFlight.passing`, `FilmPass`) ...
    let passes: [Int: FilmPass]
    /// ... and the flight on from the one it flies to now, planned with the flight in to it.
    var passOnward: FilmFlight?
    /// How the film ends (`FilmEnding`).
    let ending: FilmEnding
    var plan: TripFlight.Plan
    /// The turn at the stop landed at last, in degrees (`TripFlight.landingTurn`): the next one turns the other way
    /// where the trip goes on straight.
    var lastTurn: Double?

    init(stops: [TripFlight.Stop], home: GeoCoordinate?, lens: FilmLens, route: FilmRoute, bloom: PhotoBloom = .build58,
         pairs: [Int: PhotoPair] = [:], overview: FilmCamera? = nil, midst: Bool = false, ending: FilmEnding = .closingTitles,
         band: Film.Band? = nil, highlight: Int? = nil, wholeFirst: Int? = nil, ride: Bool = false, passing: Set<Int> = [],
         combined: Bool = false, arc: FilmRideArc? = nil, longerCaptions: Bool = false, paperTimes: Film.PaperTimes? = nil) {
        self.stops = stops
        self.home = home
        self.lens = lens
        self.route = route
        self.bloom = bloom
        self.pairs = pairs
        self.overview = overview
        self.midst = midst && overview == nil
        self.highlight = highlight
        self.wholeFirst = wholeFirst
        self.ride = ride && overview != nil
        self.combined = combined && overview != nil
        self.arc = self.combined && self.ride ? arc : nil
        self.paperTimes = paperTimes ?? Film.paperTimes(combined: self.combined, ride: self.ride, beginning: .photoAndRide)
        self.longerCaptions = longerCaptions
        self.ending = ending
        bounds = Film.flightSeconds(stops: stops.count)
        // Fable's idea 9: the photos stand up above their places in the last picture, so the trip lies lower.
        finale = Film.finaleView(stops: stops, home: home, lens: lens,
                                 band: band ?? (ending == .lightRun ? Film.standingBand(stops: stops.count, lens: lens) : Film.finaleBand),
                                 vias: route.legs.flatMap(\.vias))
        // The big trip: a leg through places never jumps; its camera goes along them (`follow`).
        let firstLeg = home == nil ? 0 : 1
        jumpingLegs = Film.jumpingLegs(stops).filter { !route.legs.indices.contains($0 + firstLeg) || route.legs[$0 + firstLeg].vias.isEmpty }
        passes = Self.passes(passing, stops: stops, landingWidth: Film.landingDistance * FilmLens.extentPerDistance, pairs: pairs,
                             highlight: highlight, wholeFirst: wholeFirst)
        let start = overview != nil ? -self.paperTimes.seconds : self.midst ? -Film.midstPaperSeconds : -Film.coverSeconds
        plan = TripFlight.Plan(start: start, duration: 0, reveals: [0], preloads: [], visits: [], shots: [], lines: [], endCard: 0,
                               endButtons: 0)
        plan.passLeft = passes.mapValues(\.left)
    }

    mutating func run() -> TripFlight.Plan {
        let first = overview.map { descent(from: $0) } ?? (midst ? midstFlight() : nil) ?? home.map { homeFlight(from: $0) } ?? approach()
        // Under the title card (or beginning A's paper) the hidden map visits the first flight's views and then shows its
        // start; beginning B's flight sets off under the paper, so the views from where it is as the map shows (the film's 0).
        plan.shots = [TimedShot(start: plan.start, shot: .still(first.camera(at: first.start))),
                      TimedShot(start: first.start, shot: .flight(first))]
        plan.preloads = [FilmPreload(start: plan.start, reveal: 0, views: Film.preloadViews(first, from: max(first.start, 0)))]
        if overview != nil { plan.descent = first.start...first.end }
        var arriving = first
        // Beginning A: the first stop's dot stays from the paper on (`TripFlight.openingLine`).
        var dot = overview == nil ? 0.0 : plan.start
        for index in stops.indices {
            if passes[index] != nil, let onward = passOnward {
                passOnward = nil
                arriving = passBy(index, arriving: arriving, dot: dot, onward: onward)
            } else {
                arriving = visit(index, arriving: arriving, dot: dot)
            }
            dot = plan.visits[index].shrink
        }
        // Under the closing titles the camera glides on, slower and slower, turning a little.
        let end = arriving.end
        let turn = finale.distance < FilmLens.headingLimit ? Film.endGlideTurn : 0
        plan.shots.append(TimedShot(start: end, shot: .glide(Glide(start: end, target: finale.target, distance: finale.distance,
                                                                   pitch: finale.pitch, heading: 0, rate: Film.endZoom(arriving),
                                                                   turn: turn))))
        if ending == .lightRun {
            // Fable's idea 9: the light runs along the line as the camera glides on, the closing titles' lines come after it.
            let run = end...(end + Film.runSeconds)
            plan.run = run
            plan.pops = Film.pops(shares: Film.runShares(route: route, firstLeg: home == nil ? 0 : 1, stops: stops.count), run: run)
            plan.endCard = run.upperBound
            plan.endButtons = run.upperBound + Film.endRowsSeconds
        } else {
            plan.endCard = end - Film.endCardLead
            plan.endButtons = plan.endCard + Film.endButtonsDelay
        }
        plan.duration = end + Film.endGlideSeconds
        // A side place's postcard never hides the map: nothing to wait for there.
        plan.reveals = (plan.reveals + plan.visits.filter { $0.pass == nil }.map(\.fall)).sorted()
        return plan
    }

    /// From home, low and tilted, up and over to the first stop, the line growing from home (Fuchs 2.12.2026: "unten von
    /// zuhause starten. Dann erst hochgehen").
    mutating func homeFlight(from home: GeoCoordinate) -> FilmFlight {
        let first = stops[0]
        let startDistance = Film.homeStartWidth / lens.widthPerDistance
        // Tilted like a landing from the start until high up, then as every flight.
        let pitch = PitchPlan(low: Film.homePitch, high: Film.flightTopPitch, lowDistance: startDistance,
                              highDistance: max(startDistance * 4, Film.pitchHighDistance))
        let (path, heading) = Film.legPath(from: TripFlight.Stop(coordinate: home), to: first,
                                           widths: (startDistance * FilmLens.extentPerDistance, landingWidth), lens: lens, pitch: pitch)
        let time = seconds(path)
        var flight = FilmFlight(role: .first, path: path, pace: Film.landingPace(path, seconds: time), start: Film.firstFlightStart,
                                duration: time, fromHeight: 0, toHeight: first.height, heading: heading, pitch: pitch)
        if heading == nil { turning(&flight, at: 0) }
        plan.lines.append(Film.legGrowth(flight))
        return flight
    }

    /// The direction the trip goes on in from stop `index`: to the next stop, or north up to the whole trip.
    func onward(from index: Int) -> Double {
        index + 1 < stops.count ? FlightPath.bearing(from: stops[index].coordinate, to: stops[index + 1].coordinate) : 0
    }

    /// Gives `flight`, which lands at stop `index`, its turn off the way as it comes down (`TripFlight.landingTurn`).
    mutating func turning(_ flight: inout FilmFlight, at index: Int) {
        flight.turn = Film.landingTurn(flight, onward: onward(from: index), before: lastTurn)
        lastTurn = flight.turn?.degrees
    }

    /// Without home: the first stop from a little farther, gliding in, looking along the first leg and turning off it.
    mutating func approach() -> FilmFlight {
        let first = stops[0]
        let path = FlightPath(from: first.coordinate, width: landingWidth * Film.approachFactor, to: first.coordinate, width: landingWidth,
                              rho: Film.firstRho)
        var flight = FilmFlight(role: .first, path: path, pace: Film.landingPace(path, seconds: Film.approachSeconds),
                                start: Film.firstFlightStart, duration: Film.approachSeconds, fromHeight: first.height,
                                toHeight: first.height, heading: onward(from: 0), pitch: legPitch)
        turning(&flight, at: 0)
        return flight
    }

    /// Beginning A (Fable: „5,5 bis 7,5 s: Die Kamera sinkt zur ersten Station“): from the view over the whole route,
    /// straight down and north up, where the paper's line lay, down to the first stop, tilting to the landing's tilt,
    /// after the paper has gone (`Film.paperFade`). A trip much wider than Tuscany sinks a little longer
    /// (`Film.descentPace`), at most as long as the old glide in.
    mutating func descent(from overview: FilmCamera) -> FilmFlight {
        let first = stops[0]
        let path = FlightPath(from: overview.center, width: overview.distance * FilmLens.extentPerDistance, to: first.coordinate,
                              width: landingWidth, rho: Film.firstRho)
        // Straight down exactly at the start, where the paper's line lies on the map, also over a city.
        let pitch = PitchPlan(low: Film.landingPitch, high: 0, lowDistance: min(Film.pitchLowDistance, overview.distance / 2),
                              highDistance: overview.distance)
        let sinking = min(max(path.pathLength / Film.descentPace, Film.descentSeconds), Film.approachSeconds)
        // Riding the light (Fuchs 4.12.2026) takes a little longer, so the eye can follow it (`Film.rideSeconds`); so does
        // the combined film's sinking without a ride (`FilmBeginning.photoThenDrawing`), keeping the flights' limits.
        let time = ride || combined ? max(sinking, Film.rideSeconds) : sinking
        let times = paperTimes
        var flight = FilmFlight(role: .first, path: path, pace: Film.landingPace(path, seconds: time), start: times.setOff ?? times.fade,
                                duration: time, fromHeight: 0, toHeight: first.height, heading: 0, pitch: pitch)
        // The combined film: the camera rides the light along its curve around the route (`FilmRideArc`), where the ground
        // runs no faster than in the flights (`Film.arcGround`) or on the straight way; else it flies straight as in the ride.
        if arc != nil {
            let straight = flight.fastestGround(lens: lens)
            flight.arc = arc
            if flight.fastestGround(lens: lens) > max(Film.arcGround, straight) { flight.arc = nil }
        }
        plan.arc = flight.arc
        turning(&flight, at: 0)
        return flight
    }

    func seconds(_ path: FlightPath) -> Double {
        min(max(path.pathLength / Film.flightPace, bounds.lowerBound), bounds.upperBound + Film.closerLanding)
    }

    /// The high point's calm before its photo comes, and its time on the whole screen: in the combined film „0,8 s Ruhe,
    /// langsameres Aufblühen, 5 s Foto“ (film review 4.12.2026), else Fable's (`TripFlight.highlightCalm`, `highlightSeconds`).
    var highCalm: Double { combined ? Film.combinedHighCalm : Film.highlightCalm }
    var highSeconds: Double { combined ? Film.combinedHighSeconds : Film.highlightSeconds }

    /// One stop: the landing gliding on, the photo, and the flight on (returned).
    mutating func visit(_ index: Int, arriving: FilmFlight, dot: Double) -> FilmFlight {
        let stop = stops[index]
        let arrival = arriving.end
        let pair = pairs[index]
        // The high point (Fable's version 2, Ort 4): a second of calm, the photo slower, 6 s on the whole screen.
        let high = index == highlight
        let times = bloom.times
        func bloomTime(_ time: Double) -> Double { high ? highCalm + time * Film.highlightSlower : time }
        let open = bloomTime(times.open), standing = bloomTime(times.standing)
        let growing = arrival + bloomTime(times.growing), full = arrival + bloomTime(times.full)
        // Fable's version 2, Ort 1: the whole photo stands over its tone, then pushes on to fill the screen; that time comes
        // on top of its time on the whole screen (T1c: „Die Zeit kommt obendrauf, nicht von den 4,5 s Vollbild weg“).
        let filling = index == wholeFirst && pair == nil ? (full + Film.wholeStands)...(full + Film.wholeStands + Film.wholePush) : nil
        let fills = filling?.upperBound ?? full
        // Two photos (Fable's idea 5): the first alone 2.2 s, the second glides in until 3.0 s, both stand until 5.5 s, then
        // the second goes back, the first 0.4 s later.
        // The high point keeps its time also with two photos (film review 4.12.2026, decision 9: the pair took it away), and
        // with the largest text each landing's caption stands a little longer (`longerCaptions`).
        let alone = high ? highSeconds : Film.photoSeconds(stops: stops.count)
        let fall = fills + (pair != nil ? (high ? max(PhotoPair.bothUntil, highSeconds) : PhotoPair.bothUntil) : alone)
            + (longerCaptions ? Film.longerCaption : 0)
        let shrink = fall + (pair == nil ? 0 : PhotoPair.fallGap)
        let slide = pair == nil ? shrink : full + PhotoPair.slideStart, slid = pair == nil ? shrink : full + PhotoPair.slideEnd
        // The map is dark once the photo has grown to `growthAtLogo`, in its last growth to the whole screen.
        let before = bloom.growthBeforeLastBeat
        let atLogo = Film.inverse(FlightPace.smootherstep, (Film.growthAtLogo - before) / (1 - before))
        let visit = TripFlight.Visit(dot: dot, arrival: arrival, open: arrival + open, standing: arrival + standing, growing: growing,
                                     full: full, shrink: shrink, closed: shrink + Film.photoShrink, dark: growing + (full - growing) * atLogo,
                                     light: shrink + Film.photoShrink * Film.inverse(FlightPace.smoothstep, 1 - Film.growthAtLogo),
                                     pair: pair, slide: slide, slid: slid, fall: fall, filling: filling)
        plan.visits.append(visit)
        let landed = arriving.camera(at: arrival)
        plan.shots.append(TimedShot(start: arrival, shot: .drift(Drift(start: arrival, target: stop.coordinate, height: stop.height,
                                                                      distance: arriving.spot(at: arrival).width / FilmLens.extentPerDistance,
                                                                      pitch: landed.pitch, heading: arriving.baseHeading(at: arrival),
                                                                      rate: Film.landingRate(arriving), turn: arriving.turn))))
        if index + 1 < stops.count, jumpingLegs.contains(index) {
            // A time jump (Fable's idea 3): under the photo the hidden map visits the departure and the approach. Under
            // the veil the camera waits where the approach shows again: the map draws that picture (the camera given to
            // it stands still there, `FilmPlayback`), and the map shows again once it has drawn it.
            let (departure, approach, jump) = jumpFlights(from: index, start: shrink)
            plan.shots.append(TimedShot(start: visit.dark, shot: .still(departure.camera(at: departure.start))))
            plan.preloads.append(FilmPreload(start: visit.dark, reveal: fall,
                                             views: jumpPreloadViews(departure: departure, approach: approach, jump: jump)))
            plan.shots.append(TimedShot(start: shrink, shot: .flight(departure)))
            plan.shots.append(TimedShot(start: jump.cut, shot: .still(approach.camera(at: jump.reveal))))
            plan.shots.append(TimedShot(start: jump.reveal, shot: .flight(approach)))
            plan.reveals.append(jump.reveal)
            plan.jumps.append(jump)
            return approach
        }
        if index + 1 < stops.count, let pass = passes[index + 1] {
            // A side place next (`FilmPass`): no photo there to load the flight on under, so the hidden map visits that
            // flight's views here too, before the flight in.
            let (into, onward) = passFlights(pass, at: index + 1, start: shrink)
            passOnward = onward
            plan.shots.append(TimedShot(start: visit.dark, shot: .still(into.camera(at: into.start))))
            plan.preloads.append(FilmPreload(start: visit.dark, reveal: fall, views: Film.preloadViews(onward, most: Film.preloadMostViews / 2)
                                                 + Film.preloadViews(into, most: Film.preloadMostViews / 2)))
            plan.shots.append(TimedShot(start: shrink, shot: .flight(into)))
            return into
        }
        let next = index + 1 < stops.count ? leg(from: index, start: shrink) : rise(start: shrink)
        // Once the map is dark under the photo, the hidden map visits the next flight's views (`preloads`), and last the
        // view the photo goes back into, where the film's own camera stands.
        plan.shots.append(TimedShot(start: visit.dark, shot: .still(next.camera(at: next.start))))
        plan.preloads.append(FilmPreload(start: visit.dark, reveal: fall, views: Film.preloadViews(next)))
        plan.shots.append(TimedShot(start: shrink, shot: .flight(next)))
        return next
    }

    /// The flight from stop `index` to the next one, and its line.
    mutating func leg(from index: Int, start: Double) -> FilmFlight {
        let stop = stops[index], target = stops[index + 1]
        let track = routeLeg(from: index)
        let cruise = Film.cruisePath(from: stop, to: target, width: landingWidth, reach: track.map(Film.reach))
        let (path, heading) = cruise.map { ($0, nil) }
            ?? Film.legPath(from: stop, to: target, widths: (landingWidth, landingWidth), lens: lens, pitch: legPitch)
        let time = cruise.map { min(max($0.pathLength / Film.cruisePace(stops: stops.count), bounds.lowerBound), bounds.upperBound) }
            ?? seconds(path)
        var flight = FilmFlight(role: .leg, path: path, pace: Film.landingPace(path, seconds: time), start: start, duration: time,
                                fromHeight: stop.height, toHeight: target.height, heading: heading, pitch: cruise == nil ? legPitch : cruisePitch)
        follow(&flight, track: track) { Film.landingPace(path, seconds: $0) }
        if heading == nil { turning(&flight, at: index + 1) } else { lastTurn = nil }
        plan.lines.append(Film.legGrowth(flight))
        return flight
    }

    /// The flight up from the last stop to the whole trip, north up, and the line back home.
    mutating func rise(start: Double) -> FilmFlight {
        let stop = stops[stops.count - 1]
        let path = Film.underApplesReach(rho: Film.firstRho) {
            FlightPath(from: stop.coordinate, width: landingWidth, to: finale.target, width: finale.distance * FilmLens.extentPerDistance, rho: $0)
        }
        // Tilts to the last picture's tilt exactly at the end, also when the whole trip is a small one.
        let pitch = PitchPlan(low: Film.landingPitch, high: finale.pitch, lowDistance: min(Film.pitchLowDistance, finale.distance / 2),
                              highDistance: min(Film.pitchHighDistance, finale.distance))
        // Fable's idea 9: 2.5 s, a wider trip at the same pace (`risePace`).
        let time = ending == .lightRun ? min(max(path.pathLength / Film.risePace, Film.riseSeconds), Film.longestRise) : seconds(path)
        // It reaches the last picture still moving, and the glide under the titles goes on from there.
        let flight = FilmFlight(role: .rise, path: path, pace: Film.pace(path, seconds: time, endRate: Film.endGlideRate), start: start,
                                duration: time, fromHeight: stop.height, toHeight: 0, heading: 0, pitch: pitch)
        if home != nil {
            plan.lines.append(Film.returnGrowth(flight, leg: route.legs[plan.lines.count], lens: lens, homeInView: finale.showsHome))
        }
        return flight
    }
}
