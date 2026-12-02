import Foundation
import AlbumistCore

extension TripFlight {
    // MARK: Camera

    /// From the eye to the stop when the camera lands: close enough to know the place, far enough that Apple's
    /// pictures stay sharp (blind check 6, M1: "nur bis erkennbar").
    static let landingDistance = 3_800.0
    /// Tilt near the ground and high up (blind check 6, S1: at most 15° at the top, so both ends show).
    static let landingPitch = 33.0
    static let flightTopPitch = 10.0
    static let openingPitch = 8.0
    static let finalePitch = 4.0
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
    static let flightPace = 0.6
    /// How fast the camera still comes closer when it lands (share of its distance per second).
    static let landingZoom = 0.08

    /// How long a flight takes at least and at most; with many stops a little shorter.
    static func flightSeconds(stops: Int) -> ClosedRange<Double> { stops <= 6 ? 5...13 : 4.5...10 }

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

    /// Seconds under the cover before the film shows: the hidden map draws the first landing, the way down and the
    /// first picture (blind check 6, M3: "erst fliegen, wenn die Karte gezeichnet ist").
    static let coverSeconds = 2.4
    static let coverFade = 0.8
    static let titleStart = 0.3
    static let titleFade = 0.6
    static let titleEnd = 3.2
    /// From home, the line first grows to the first stop while both are in view, then the camera goes down.
    static let openingLineStart = 1.4
    static let openingLineSeconds = 1.8
    static let descentStart = 3.6
    static let descentStartWithoutHome = 2.8
    static let dotFade = 0.4
    /// High enough to show the region (v2: 1,500 km over the Alps, "ein starkes erstes Bild").
    static let openingDistance = 1_500_000.0
    static let openingDistanceWithoutHome = 120_000.0

    // MARK: Photos

    static let photoDelay = 0.15
    /// The photo fills the screen in this time, without a long tail (blind check 6, M5).
    static let photoGrow = 0.6
    /// The map goes dark under the photo before the photo reaches Apple's logo and legal link at the bottom, and shows
    /// again only after it left them, so no map shows without them (blind check 6, M5). Growing from its place in the
    /// middle, the photo reaches them at about 0.85 of its growth (390 × 844 points: 0.85, 375 × 667: 0.81).
    static let dimSeconds = 0.15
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

    /// The whole trip at the end: north up, in the upper part of the screen; below it the name and the buttons
    /// (blind check 6, M2).
    static let finaleBand = Band(top: 0.1, bottom: 0.58, left: 0.08, right: 0.92)
    static let openingBand = Band(top: 0.24, bottom: 0.86, left: 0.1, right: 0.9)
    static let endCardDelay = 0.3
    static let endCardFade = 0.6
    static let smallestFinaleDistance = 20_000.0

    // MARK: Calm version

    static let calmCover = 1.0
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
        var visits: [Visit]
        var shots: [TimedShot]
        var lines: [LineGrowth]
        var title: (fadeIn: Double, fadeOut: Double)
        var endCard: Double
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
        let camera = Self.camera(looking: finale.target, height: 0, distance: finale.distance, pitch: finalePitch, heading: 0)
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
        return Plan(start: -calmCover, duration: endCard + endCardFade, reveals: [0], visits: visits,
                    shots: [TimedShot(start: -calmCover, shot: .still(camera))], lines: lines, title: (titleStart, titleEnd),
                    endCard: endCard)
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
        return Plan(start: 0, duration: 0, reveals: [], visits: [], shots: [TimedShot(start: 0, shot: .still(camera))], lines: [],
                    title: (0, 0), endCard: 0)
    }

    // MARK: Flights

    /// A pace that lands with the camera still coming closer at `landingZoom`.
    static func landingPace(_ path: FlightPath, seconds: Double) -> FlightPace {
        var ratio = 0.06
        var pace = FlightPace(endRatio: ratio, topShare: path.apexShare)
        let rate = abs(path.zoomRate(at: 1))
        guard rate > 1e-6, seconds > 0 else { return pace }
        for _ in 0..<3 {
            let actual = rate * pace.endSpeed / seconds
            ratio = min(max(ratio * landingZoom / max(actual, 1e-9), 0), 0.35)
            pace = FlightPace(endRatio: ratio, topShare: path.apexShare)
        }
        return pace
    }

    /// How fast the camera comes closer as it lands (share of its distance per second).
    static func landingRate(_ flight: FilmFlight) -> Double {
        guard flight.duration > 0 else { return 0 }
        return max(0, -flight.path.zoomRate(at: 1) * flight.pace.endSpeed / flight.duration)
    }
}

/// Works out the film (`TripFlight.plan`): the opening, then for each stop its landing, its photo and the flight on,
/// with what the hidden map draws while the photo fills the screen.
struct FilmPlanner {
    typealias Film = TripFlight

    let stops: [TripFlight.Stop]
    let home: GeoCoordinate?
    let lens: FilmLens
    let route: FilmRoute
    let landingWidth = Film.landingDistance * FilmLens.extentPerDistance
    let bounds: ClosedRange<Double>
    let legPitch = PitchPlan(low: Film.landingPitch, high: Film.flightTopPitch)
    var plan: TripFlight.Plan

    init(stops: [TripFlight.Stop], home: GeoCoordinate?, lens: FilmLens, route: FilmRoute) {
        self.stops = stops
        self.home = home
        self.lens = lens
        self.route = route
        bounds = Film.flightSeconds(stops: stops.count)
        plan = TripFlight.Plan(start: -Film.coverSeconds, duration: 0, reveals: [0], visits: [], shots: [], lines: [],
                               title: (Film.titleStart, Film.titleEnd), endCard: 0)
    }

    mutating func run() -> TripFlight.Plan {
        let descent = descentFlight()
        // Under the cover the hidden map draws the first landing, the way down and the first picture.
        plan.shots = [
            TimedShot(start: -Film.coverSeconds, shot: .still(descent.camera(at: descent.end))),
            TimedShot(start: -Film.coverSeconds * 2 / 3, shot: .still(descent.camera(at: descent.start + descent.duration / 2))),
            TimedShot(start: -Film.coverSeconds / 3, shot: .still(descent.camera(at: descent.start))),
            TimedShot(start: descent.start, shot: .flight(descent))
        ]
        if home != nil {
            // From home the line first grows to the first stop while both are in view; then the camera goes down.
            let samples = Int(Film.openingLineSeconds * 60)
            plan.lines.append(.table(start: Film.openingLineStart, step: 1.0 / 60,
                                     tips: (0...samples).map { FlightPace.smootherstep(Double($0) / Double(samples)) }))
        }
        var arriving = descent
        var dot = home == nil ? 0.6 : Film.openingLineStart - 0.2
        for index in stops.indices {
            arriving = visit(index, arriving: arriving, dot: dot)
            dot = plan.visits[index].shrink
        }
        plan.shots.append(TimedShot(start: arriving.end, shot: .still(arriving.camera(at: arriving.end))))
        plan.endCard = arriving.end + Film.endCardDelay
        plan.duration = plan.endCard + Film.endCardFade
        plan.reveals += plan.visits.map(\.shrink)
        return plan
    }

    /// From high over home and the first stop (or the whole trip) down to the first stop, looking along the first way.
    func descentFlight() -> FilmFlight {
        let first = stops[0]
        let opening = Film.openingView(stops: stops, home: home, lens: lens)
        let path = FlightPath(from: opening.target, width: opening.distance * FilmLens.extentPerDistance, to: first.coordinate,
                              width: landingWidth, rho: Film.firstRho)
        let time = seconds(path)
        return FilmFlight(path: path, pace: Film.landingPace(path, seconds: time),
                          start: home == nil ? Film.descentStartWithoutHome : Film.descentStart, duration: time, fromHeight: 0,
                          toHeight: first.height, heading: opening.heading, pitch: PitchPlan(low: Film.landingPitch, high: Film.openingPitch))
    }

    func seconds(_ path: FlightPath) -> Double { min(max(path.pathLength / Film.flightPace, bounds.lowerBound), bounds.upperBound) }

    /// One stop: the landing gliding on, the photo, and the flight on (returned).
    mutating func visit(_ index: Int, arriving: FilmFlight, dot: Double) -> FilmFlight {
        let stop = stops[index]
        let arrival = arriving.end
        let hold = Film.photoSeconds(stops: stops.count)
        let open = arrival + Film.photoDelay, full = open + Film.photoGrow, shrink = full + hold
        plan.visits.append(TripFlight.Visit(dot: dot, arrival: arrival, open: open, full: full, shrink: shrink, closed: shrink + Film.photoShrink,
                                            dark: open + Film.photoGrow * Film.inverse(FlightPace.smootherstep, Film.growthAtLogo),
                                            light: shrink + Film.photoShrink * Film.inverse(FlightPace.smoothstep, 1 - Film.growthAtLogo)))
        let landed = arriving.camera(at: arrival)
        plan.shots.append(TimedShot(start: arrival, shot: .drift(Drift(start: arrival, target: stop.coordinate, height: stop.height,
                                                                      distance: arriving.spot(at: arrival).width / FilmLens.extentPerDistance,
                                                                      pitch: landed.pitch, heading: landed.heading,
                                                                      rate: Film.landingRate(arriving)))))
        let next = index + 1 < stops.count ? leg(from: index, start: shrink) : rise(start: shrink)
        // While the photo fills the screen the hidden map draws the next flight's top, its end and its way down, and
        // last the view the photo goes back into.
        let top = next.path.apexShare.map { next.pace.time(atShare: $0) } ?? 0.5
        let previews = [next.camera(at: next.start + next.duration * top), next.camera(at: next.end),
                        next.camera(at: next.start + next.duration * 0.85)]
        let slot = (hold - Film.departureLead) / Double(previews.count)
        for (offset, preview) in previews.enumerated() {
            plan.shots.append(TimedShot(start: full + slot * Double(offset), shot: .still(preview)))
        }
        plan.shots.append(TimedShot(start: shrink - Film.departureLead, shot: .still(next.camera(at: next.start))))
        plan.shots.append(TimedShot(start: shrink, shot: .flight(next)))
        return next
    }

    /// The flight from stop `index` to the next one, and its line.
    mutating func leg(from index: Int, start: Double) -> FilmFlight {
        let stop = stops[index], target = stops[index + 1]
        let path = Film.legPath(from: stop, to: target, width: landingWidth, lens: lens, pitch: legPitch)
        let time = seconds(path)
        let flight = FilmFlight(path: path, pace: Film.landingPace(path, seconds: time), start: start, duration: time,
                                fromHeight: stop.height, toHeight: target.height, heading: nil, pitch: legPitch)
        plan.lines.append(Film.legGrowth(flight, leg: route.legs[plan.lines.count], lens: lens))
        return flight
    }

    /// The flight up from the last stop to the whole trip, north up, and the line back home.
    mutating func rise(start: Double) -> FilmFlight {
        let stop = stops[stops.count - 1]
        let finale = Film.finaleView(stops: stops, home: home, lens: lens)
        let path = FlightPath(from: stop.coordinate, width: landingWidth, to: finale.target,
                              width: finale.distance * FilmLens.extentPerDistance, rho: Film.firstRho)
        // Tilts down to `finalePitch` exactly at the end, also when the whole trip is a small one.
        let pitch = PitchPlan(low: Film.landingPitch, high: Film.finalePitch, lowDistance: min(Film.pitchLowDistance, finale.distance / 2),
                              highDistance: min(Film.pitchHighDistance, finale.distance))
        let flight = FilmFlight(path: path, pace: FlightPace(endRatio: 0, topShare: path.apexShare), start: start,
                                duration: seconds(path), fromHeight: stop.height, toHeight: 0, heading: 0, pitch: pitch)
        if home != nil { plan.lines.append(Film.returnGrowth(flight, leg: route.legs[plan.lines.count], lens: lens)) }
        return flight
    }
}
