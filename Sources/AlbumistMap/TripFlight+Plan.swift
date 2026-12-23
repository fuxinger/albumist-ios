import Foundation
import AlbumistCore

extension TripFlight {
    // MARK: Camera

    /// From the eye to the stop when the camera lands (Fable 2.12.2026, idea 2 „Reiseflug: Strecke machen, dann
    /// näher“: „bis der Ort rund 2 km entfernt liegt“; Fuchs 2.12. 23:12 „näher an den Ort“). Build 58 landed at 3,800 m
    /// (blind check 6, M1: "nur bis erkennbar"); the sharpness of Apple's pictures stays the limit.
    static let landingDistance = 2_000.0
    /// Today's film (`FilmEdition.today`) lands where Build 58 and main land: 3,800 m.
    static let todayLandingDistance = 3_800.0

    /// From the eye to the stop when the camera lands in `edition`'s film.
    static func landingDistance(in edition: FilmEdition) -> Double { edition == .journey ? landingDistance : todayLandingDistance }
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
        /// When the map becomes the album's page (`FilmEnding.album`).
        var farewell: Double?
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
                     pairs: [Int: PhotoPair] = [:], overview: FilmCamera? = nil, midst: Bool = false, album: Bool = false,
                     ending: FilmEnding = .closingTitles, band: Band? = nil, highlight: Int? = nil, wholeFirst: Int? = nil,
                     ride: Bool = false, passing: Set<Int> = [], postcardLengths: [Int: Int] = [:], combined: Bool = false,
                     arc: FilmRideArc? = nil, longerCaptions: Bool = false, paperTimes: PaperTimes? = nil, edition: FilmEdition = .today) -> Plan {
        guard !stops.isEmpty else { return emptyPlan(lens: lens) }
        var planner = FilmPlanner(stops: stops, home: home, lens: lens, route: route, bloom: bloom, pairs: pairs, overview: overview,
                                  midst: midst, album: album, ending: ending, band: band, highlight: highlight, wholeFirst: wholeFirst, ride: ride,
                                  passing: passing, postcardLengths: postcardLengths, combined: combined, arc: arc,
                                  longerCaptions: longerCaptions, paperTimes: paperTimes, edition: edition)
        return planner.run()
    }

    /// The calm version (Reduce Motion): the whole trip from above all the time; legs and photos fade in and out.
    static func calmPlan(stops: [Stop], home: GeoCoordinate?, lens: FilmLens, route: FilmRoute) -> Plan {
        guard !stops.isEmpty else { return emptyPlan(lens: lens) }
        let finale = finaleView(stops: stops, home: home, lens: lens, vias: route.legs.flatMap(\.spread))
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
