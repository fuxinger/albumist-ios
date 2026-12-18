import Foundation
import AlbumistCore

/// Works out the film (`TripFlight.plan`): the first flight (from home, or gliding in to the first stop), then for each
/// stop its landing, its photo and the flight on, with what the hidden map visits while the photo fills the screen, and
/// the glide under the closing titles. Today's film (`FilmEdition.today`) flies as main: Build 58's arc on every leg,
/// landing at 3.8 km, no cruise, no time jump, the line home at sea level; only the new film has the rest.
struct FilmPlanner {
    typealias Film = TripFlight

    let stops: [TripFlight.Stop]
    let home: GeoCoordinate?
    let lens: FilmLens
    let route: FilmRoute
    /// Which film (`FilmEdition`): today's flies as main.
    let edition: FilmEdition
    let landingWidth: Double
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
    /// ... the characters of the words under each one's postcard (`TripFlight.passCard(letters:)`) ...
    let postcardLengths: [Int: Int]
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
         postcardLengths: [Int: Int] = [:], combined: Bool = false, arc: FilmRideArc? = nil, longerCaptions: Bool = false,
         paperTimes: Film.PaperTimes? = nil, edition: FilmEdition = .today) {
        self.stops = stops
        self.home = home
        self.lens = lens
        self.route = route
        self.edition = edition
        landingWidth = Film.landingDistance(in: edition) * FilmLens.extentPerDistance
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
        jumpingLegs = edition == .today ? []
            : Film.jumpingLegs(stops).filter { !route.legs.indices.contains($0 + firstLeg) || route.legs[$0 + firstLeg].vias.isEmpty }
        let landing = Set(pairs.keys).union([highlight, wholeFirst].compactMap { $0 })
        passes = Self.passes(passing, stops: stops, landingWidth: landingWidth, landing: landing)
        self.postcardLengths = postcardLengths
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
        let views = edition == .today ? Film.preloadViews(first) : Film.preloadViews(first, from: max(first.start, 0))
        plan.preloads = [FilmPreload(start: plan.start, reveal: 0, views: views)]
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

    /// How long a flight along `path` takes (`Film.flightSeconds`); in the new film an arc may take `Film.closerLanding`
    /// longer, as it lands nearer.
    func seconds(_ path: FlightPath) -> Double {
        min(max(path.pathLength / Film.flightPace, bounds.lowerBound), bounds.upperBound + (edition == .journey ? Film.closerLanding : 0))
    }

    /// The high point's calm before its photo comes, and its time on the whole screen: in the combined film „0,8 s Ruhe,
    /// langsameres Aufblühen, 5 s Foto“ (film review 4.12.2026), else Fable's (`TripFlight.highlightCalm`, `highlightSeconds`).
    var highCalm: Double { combined ? Film.combinedHighCalm : Film.highlightCalm }
    var highSeconds: Double { combined ? Film.combinedHighSeconds : Film.highlightSeconds }

    /// One stop: the landing gliding on, the photo, and the flight on (returned).
    mutating func visit(_ index: Int, arriving: FilmFlight, dot: Double) -> FilmFlight {
        let stop = stops[index]
        let arrival = arriving.end
        let visit = edition == .today ? Self.todayVisit(arrival: arrival, dot: dot, hold: Film.photoSeconds(stops: stops.count))
            : journeyVisit(index, arrival: arrival, dot: dot)
        plan.visits.append(visit)
        let landed = arriving.camera(at: arrival)
        plan.shots.append(TimedShot(start: arrival, shot: .drift(Drift(start: arrival, target: stop.coordinate, height: stop.height,
                                                                      distance: arriving.spot(at: arrival).width / FilmLens.extentPerDistance,
                                                                      pitch: landed.pitch, heading: arriving.baseHeading(at: arrival),
                                                                      rate: Film.landingRate(arriving), turn: arriving.turn))))
        // A time jump next (Fable's idea 3), or a side place (`FilmPass`).
        if index + 1 < stops.count, jumpingLegs.contains(index) { return jumpNext(after: index, visit: visit) }
        if index + 1 < stops.count, let pass = passes[index + 1] { return passNext(pass, after: index, visit: visit) }
        let next = index + 1 < stops.count ? leg(from: index, start: visit.shrink) : rise(start: visit.shrink)
        // Once the map is dark under the photo, the hidden map visits the next flight's views (`preloads`), and last the
        // view the photo goes back into, where the film's own camera stands.
        plan.shots.append(TimedShot(start: visit.dark, shot: .still(next.camera(at: next.start))))
        plan.preloads.append(FilmPreload(start: visit.dark, reveal: visit.fall, views: Film.preloadViews(next, edition: edition)))
        plan.shots.append(TimedShot(start: visit.shrink, shot: .flight(next)))
        return next
    }

    /// The new film (`FilmEdition.journey`): stop `index`'s photo times with its bloom, pair, high point and whole photo.
    func journeyVisit(_ index: Int, arrival: Double, dot: Double) -> TripFlight.Visit {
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
        return TripFlight.Visit(dot: dot, arrival: arrival, open: arrival + open, standing: arrival + standing, growing: growing,
                                full: full, shrink: shrink, closed: shrink + Film.photoShrink, dark: growing + (full - growing) * atLogo,
                                light: shrink + Film.photoShrink * Film.inverse(FlightPace.smoothstep, 1 - Film.growthAtLogo),
                                pair: pair, slide: slide, slid: slid, fall: fall, filling: filling)
    }

    /// The flight from stop `index` to the next one, and its line: today's film flies Build 58's arc (`todayLeg`).
    mutating func leg(from index: Int, start: Double) -> FilmFlight {
        if edition == .today { return todayLeg(from: index, start: start) }
        let stop = stops[index], target = stops[index + 1]
        let track = routeLeg(from: index)
        let cruise = Film.cruisePath(from: stop, to: target, width: landingWidth, way: track.flatMap { $0.vias.isEmpty ? nil : $0.length })
        let (path, heading) = cruise.map { ($0, nil) }
            ?? Film.legPath(from: stop, to: target, widths: (landingWidth, landingWidth), lens: lens, pitch: legPitch)
        let pace = Film.cruisePace(stops: stops.count)
        func time(_ path: FlightPath) -> Double {
            cruise == nil ? seconds(path) : min(max(path.pathLength / pace, bounds.lowerBound), bounds.upperBound)
        }
        var flight = FilmFlight(role: .leg, path: path, pace: Film.landingPace(path, seconds: time(path)), start: start, duration: time(path),
                                fromHeight: stop.height, toHeight: target.height, heading: heading, pitch: cruise == nil ? legPitch : cruisePitch)
        follow(&flight, track: track, seconds: time) { Film.landingPace($0, seconds: $1) }
        // A cruise and a flight along places keep the camera limits; Build 58's arc over a long leg keeps its own.
        if cruise != nil || flight.arc != nil { keepLimits(&flight) { Film.landingPace($0, seconds: $1) } }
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
            plan.lines.append(Film.returnGrowth(flight, leg: route.legs[plan.lines.count], lens: lens, homeInView: finale.showsHome,
                                                onGround: edition == .journey))
        }
        return flight
    }
}

// MARK: - Today's film (E30-42)

extension FilmPlanner {
    /// Today's film (`FilmEdition.today`): a stop's photo times as main works them out (Build 58's bloom, one photo).
    static func todayVisit(arrival: Double, dot: Double, hold: Double) -> TripFlight.Visit {
        let open = arrival + Film.photoDelay, full = open + Film.photoGrow, shrink = full + hold
        return TripFlight.Visit(dot: dot, arrival: arrival, open: open, standing: open, growing: open, full: full, shrink: shrink,
                                closed: shrink + Film.photoShrink,
                                dark: open + Film.photoGrow * Film.inverse(FlightPace.smootherstep, Film.growthAtLogo),
                                light: shrink + Film.photoShrink * Film.inverse(FlightPace.smoothstep, 1 - Film.growthAtLogo),
                                pair: nil, slide: shrink, slid: shrink, fall: shrink, filling: nil)
    }

    /// Today's film (`FilmEdition.today`): the flight from stop `index` to the next one as main flies it, up until both
    /// ends show at the top (`Film.legPath`), and its line.
    mutating func todayLeg(from index: Int, start: Double) -> FilmFlight {
        let stop = stops[index], target = stops[index + 1]
        let (path, heading) = Film.legPath(from: stop, to: target, widths: (landingWidth, landingWidth), lens: lens, pitch: legPitch)
        let time = seconds(path)
        var flight = FilmFlight(role: .leg, path: path, pace: Film.landingPace(path, seconds: time), start: start, duration: time,
                                fromHeight: stop.height, toHeight: target.height, heading: heading, pitch: legPitch)
        if heading == nil { turning(&flight, at: index + 1) } else { lastTurn = nil }
        plan.lines.append(Film.legGrowth(flight))
        return flight
    }
}
