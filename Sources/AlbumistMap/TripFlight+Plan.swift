import Foundation
import AlbumistCore

extension TripFlight {
    // MARK: Camera

    /// From the eye to the stop when the camera lands: close enough to know the place, far enough that Apple's
    /// pictures stay sharp (blind check 6, M1: "nur bis erkennbar").
    /// Wow draft 3 (Fuchs 2.12.2026, 19:56: "Ja irgendwie fehlt das wow"): near and steep at each place, as the best
    /// travel films fly (Relive, Apple's Flyover), under Apple's cap of 60° below 2,620 m (`FilmLens.maximumPitch`).
    static let landingDistance = 2_200.0
    /// Tilt near the ground and high up (blind check 6, S1: at most 15° at the top, so both ends show).
    static let landingPitch = 33.0
    /// Below `steepFrom` (just under Apple's step from 35° to 60°) the camera tilts on to `steepPitch` at `steepAt`,
    /// coming down and while it circles the place.
    static let steepPitch = 56.0
    static let steepFrom = 2_600.0
    static let steepAt = 1_650.0
    static let flightTopPitch = 10.0
    static let pitchLowDistance = 6_000.0
    static let pitchHighDistance = 120_000.0
    /// The tilt stays this far under Apple's cap (`FilmLens.maximumPitch(at:)`): over it the picture jumps.
    static let pitchBelowApple = 1.5
    /// Both ends of a leg are this far inside the screen at the top of its flight.
    static let topMargin = 0.1
    /// The rise of a flight (`FlightPath.rho`): from the first value up, until both ends show at the top.
    static let firstRho = 1.55
    static let rhoStep = 0.05
    static let largestRho = 2.8
    /// Path length (`FlightPath.pathLength`) per second, on average: a 30 km leg takes about 7.5 s (blind check 6, M7:
    /// 6 to 7 s; a little longer, since the camera now rises until both ends show).
    static let flightPace = 1.0
    /// How fast the camera still comes closer when it lands (share of its distance per second).
    static let landingZoom = 0.12

    /// How long a flight takes at least and at most; with many stops a little shorter (wow draft 3: never more than
    /// about 5 s over the flat map, where the picture looks like a satellite image).
    static func flightSeconds(stops: Int) -> ClosedRange<Double> { stops <= 6 ? 3.6...5.6 : 3.4...5.0 }

    // MARK: At each place (wow draft 3)

    /// After the landing the camera circles the place this long, coming closer and steeper, before the landscape
    /// becomes the photo ...
    static let orbitSeconds = 2.6
    /// ... this far around it (it began a little before the landing and goes on under the photo) ...
    static let orbitDegrees = 25.0
    /// ... and comes closer this slowly (the time over which its zoom falls to a third).
    static let orbitSettle = 4.0
    /// Before it circles, the camera turns at most this far off the way towards the photo's own direction.
    static let approachDegrees = 40.0
    /// The photo comes over the landscape in this time, the map still showing through it.
    static let dissolveSeconds = 0.9
    /// Each photo of a place shows this long; the next comes over it in `crossfadeSeconds`.
    static let shotSeconds = 1.9
    static let crossfadeSeconds = 0.6
    /// The bottom stays clear of the dissolving photo until the map is covered, then the photo comes down over it.
    static let clearSeconds = 0.35
    /// How much bigger each round photo springs as the light at the end passes it.
    static let popGrowth = 0.55
    /// At most this many photos per place.
    public static let mostShots = 3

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
    static let coverSeconds = 3.0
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
    static let photoShrink = 0.8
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
    static let finaleHomeFactor = 6.0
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
    static let endGlideSeconds = 14.0
    static let endGlideTurn = 16.0
    /// Wow draft 3: once the whole trip is in the picture a light runs over the route from home back home in this time,
    /// each place's round photo springing up as it passes, the numbers counting with it.
    static let lightDelay = 0.4
    static let lightSeconds = 4.6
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
        /// Wow draft 3: when the light starts to run over the whole route at the end (never in the calm version).
        var light = Double.infinity
    }

    // MARK: The film

    static func plan(stops: [Stop], home: GeoCoordinate?, lens: FilmLens, route: FilmRoute) -> Plan {
        guard !stops.isEmpty else { return emptyPlan(lens: lens) }
        var planner = FilmPlanner(stops: stops, home: home, lens: lens, route: route)
        return planner.run()
    }

    /// The calm version (Reduce Motion): the whole trip from above all the time; legs and photos fade in and out.
    static func calmPlan(stops: [Stop], home: GeoCoordinate?, lens: FilmLens, route: FilmRoute) -> Plan {
        guard !stops.isEmpty else { return emptyPlan(lens: lens) }
        let finale = finaleView(stops: stops, home: home, lens: lens)
        let camera = Self.camera(looking: finale.target, height: 0, distance: finale.distance, pitch: finale.pitch, heading: 0)
        var lines: [LineGrowth] = []
        var dot = 1.2
        if home != nil { lines.append(.fade(start: dot, seconds: calmLegFade)) }
        var visits: [Visit] = []
        var open = home == nil ? 3.0 : 3.6
        for index in stops.indices {
            let full = open + calmPhotoFade, shrink = full + calmPhotoSeconds, closed = shrink + calmPhotoFade
            visits.append(Visit(dot: dot, arrival: open, open: open, full: full, shrink: shrink, closed: closed, dark: full, light: shrink))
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

    /// A pace that lands with the camera still coming closer at `landingZoom`.
    static func landingPace(_ path: FlightPath, seconds: Double) -> FlightPace {
        pace(path, seconds: seconds, endRate: landingZoom)
    }

    /// A pace whose end still zooms at `endRate` (d ln(distance) per second, either way), not at rest.
    static func pace(_ path: FlightPath, seconds: Double, endRate: Double) -> FlightPace {
        var ratio = 0.06
        var pace = FlightPace(endRatio: ratio, topShare: path.apexShare)
        let rate = abs(path.zoomRate(at: 1))
        guard rate > 1e-6, seconds > 0 else { return pace }
        for _ in 0..<3 {
            let actual = rate * pace.endSpeed / seconds
            ratio = min(max(ratio * endRate / max(actual, 1e-9), 0), 0.35)
            pace = FlightPace(endRatio: ratio, topShare: path.apexShare)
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
    let legPitch = PitchPlan(low: Film.landingPitch, high: Film.flightTopPitch, steep: Film.steepPitch)
    let finale: TripFlight.Finale
    var plan: TripFlight.Plan
    /// The turn at the stop landed at last, in degrees (`TripFlight.landingTurn`): the next one turns the other way
    /// where the trip goes on straight.
    var lastTurn: Double?

    init(stops: [TripFlight.Stop], home: GeoCoordinate?, lens: FilmLens, route: FilmRoute) {
        self.stops = stops
        self.home = home
        self.lens = lens
        self.route = route
        bounds = Film.flightSeconds(stops: stops.count)
        finale = Film.finaleView(stops: stops, home: home, lens: lens)
        plan = TripFlight.Plan(start: -Film.coverSeconds, duration: 0, reveals: [0], preloads: [], visits: [], shots: [], lines: [],
                               endCard: 0, endButtons: 0)
    }

    mutating func run() -> TripFlight.Plan {
        let first = home.map { homeFlight(from: $0) } ?? approach()
        // Under the title card the hidden map visits the first flight's views and then shows its start.
        plan.shots = [TimedShot(start: -Film.coverSeconds, shot: .still(first.camera(at: first.start))),
                      TimedShot(start: first.start, shot: .flight(first))]
        plan.preloads = [FilmPreload(start: -Film.coverSeconds, reveal: 0, views: Film.preloadViews(first))]
        var arriving = first
        var dot = 0.0
        for index in stops.indices {
            arriving = visit(index, arriving: arriving, dot: dot)
            dot = plan.visits[index].shrink
        }
        // Under the closing titles the camera glides on, slower and slower, turning a little.
        let end = arriving.end
        let turn = finale.distance < FilmLens.headingLimit ? Film.endGlideTurn : 0
        plan.shots.append(TimedShot(start: end, shot: .glide(Glide(start: end, target: finale.target, distance: finale.distance,
                                                                   pitch: finale.pitch, heading: 0, rate: Film.endZoom(arriving),
                                                                   turn: turn))))
        // Wow draft 3: once the whole trip is in view, a light runs over the route and the closing titles count with it.
        plan.light = end + Film.lightDelay
        plan.endCard = plan.light
        plan.endButtons = plan.light + Film.lightSeconds + 0.6
        plan.duration = end + Film.endGlideSeconds
        plan.reveals += plan.visits.map(\.shrink)
        return plan
    }

    /// From home, low and tilted, up and over to the first stop, the line growing from home (Fuchs 2.12.2026: "unten von
    /// zuhause starten. Dann erst hochgehen").
    mutating func homeFlight(from home: GeoCoordinate) -> FilmFlight {
        let first = stops[0]
        let startDistance = Film.homeStartWidth / lens.widthPerDistance
        // Tilted like a landing from the start until high up, then as every flight.
        let pitch = PitchPlan(low: Film.homePitch, high: Film.flightTopPitch, lowDistance: startDistance,
                              highDistance: max(startDistance * 4, Film.pitchHighDistance), steep: Film.steepPitch)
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

    /// Gives `flight`, which lands at stop `index`, its turn towards the photo's direction and its circle around the
    /// place (wow draft 3, `TripFlight.arrivalTurns`).
    mutating func turning(_ flight: inout FilmFlight, at index: Int) {
        let turns = Film.arrivalTurns(flight, photo: stops[index].heading, onward: onward(from: index), before: lastTurn)
        flight.turn = turns.turn
        flight.orbit = turns.orbit
        lastTurn = turns.orbit.degrees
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

    func seconds(_ path: FlightPath) -> Double { min(max(path.pathLength / Film.flightPace, bounds.lowerBound), bounds.upperBound) }

    /// One stop: the landing gliding on, the photo, and the flight on (returned).
    mutating func visit(_ index: Int, arriving: FilmFlight, dot: Double) -> FilmFlight {
        let stop = stops[index]
        let arrival = arriving.end
        // Wow draft 3: the camera circles the place near and steep, then the landscape becomes the photo (dissolving
        // over it, `dissolveSeconds`), its other photos follow (`shotSeconds` each), and the last goes back into its place.
        let open = arrival + Film.orbitSeconds, full = open + Film.dissolveSeconds
        let shrink = full + Double(stop.photos) * Film.shotSeconds
        let visit = TripFlight.Visit(dot: dot, arrival: arrival, open: open, full: full, shrink: shrink, closed: shrink + Film.photoShrink,
                                     dark: full,
                                     light: shrink + Film.photoShrink * Film.inverse(FlightPace.smoothstep, 1 - Film.growthAtLogo))
        plan.visits.append(visit)
        let landed = arriving.camera(at: arrival)
        plan.shots.append(TimedShot(start: arrival, shot: .drift(Drift(start: arrival, target: stop.coordinate, height: stop.height,
                                                                      distance: arriving.spot(at: arrival).width / FilmLens.extentPerDistance,
                                                                      pitch: landed.pitch, heading: arriving.baseHeading(at: arrival),
                                                                      rate: Film.landingRate(arriving), turn: arriving.turn,
                                                                      orbit: arriving.orbit, pitchPlan: arriving.pitch,
                                                                      settle: Film.orbitSettle))))
        let next = index + 1 < stops.count ? leg(from: index, start: shrink) : rise(start: shrink)
        // Once the map is dark under the photo, the hidden map visits the next flight's views (`preloads`), and last the
        // view the photo goes back into, where the film's own camera stands.
        plan.shots.append(TimedShot(start: visit.dark, shot: .still(next.camera(at: next.start))))
        plan.preloads.append(FilmPreload(start: visit.dark, reveal: shrink, views: Film.preloadViews(next)))
        plan.shots.append(TimedShot(start: shrink, shot: .flight(next)))
        return next
    }

    /// The flight from stop `index` to the next one, and its line.
    mutating func leg(from index: Int, start: Double) -> FilmFlight {
        let stop = stops[index], target = stops[index + 1]
        let (path, heading) = Film.legPath(from: stop, to: target, widths: (landingWidth, landingWidth), lens: lens, pitch: legPitch)
        let time = seconds(path)
        var flight = FilmFlight(role: .leg, path: path, pace: Film.landingPace(path, seconds: time), start: start, duration: time,
                                fromHeight: stop.height, toHeight: target.height, heading: heading, pitch: legPitch)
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
        let time = seconds(path)
        // It reaches the last picture still moving, and the glide under the titles goes on from there.
        let flight = FilmFlight(role: .rise, path: path, pace: Film.pace(path, seconds: time, endRate: Film.endGlideRate), start: start,
                                duration: time, fromHeight: stop.height, toHeight: 0, heading: 0, pitch: pitch)
        if home != nil {
            plan.lines.append(Film.returnGrowth(flight, leg: route.legs[plan.lines.count], lens: lens, homeInView: finale.showsHome))
        }
        return flight
    }
}
