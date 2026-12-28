import Foundation
import AlbumistCore

struct FilmPlanner {
    typealias Film = TripFlight

    let stops: [TripFlight.Stop]
    let home: GeoCoordinate?
    let lens: FilmLens
    let route: FilmRoute
    let edition: FilmEdition
    let landingWidth: Double
    let bounds: ClosedRange<Double>
    let legPitch = PitchPlan(low: Film.landingPitch, high: Film.flightTopPitch)
    let cruisePitch = PitchPlan(low: Film.landingPitch, high: Film.landingPitch)
    let finale: TripFlight.Finale
    let jumpingLegs: Set<Int>
    let bloom: PhotoBloom
    let pairs: [Int: PhotoPair]
    let overview: FilmCamera?
    let midst: Bool
    let album: Bool
    let highlight: Int?
    let wholeFirst: Int?
    let ride: Bool
    let combined: Bool
    let arc: FilmRideArc?
    let longerCaptions: Bool
    let paperTimes: Film.PaperTimes
    let passes: [Int: FilmPass]
    let postcardLengths: [Int: Int]
    var passOnward: FilmFlight?
    /// Views of the dives so far, for the loading at the start (`Drift.diveViews`).
    var dives: [[FilmCamera]] = []
    let ending: FilmEnding
    var plan: TripFlight.Plan
    var lastTurn: Double?

    init(stops: [TripFlight.Stop], home: GeoCoordinate?, lens: FilmLens, route: FilmRoute, bloom: PhotoBloom = .build58,
         pairs: [Int: PhotoPair] = [:], overview: FilmCamera? = nil, midst: Bool = false, album: Bool = false, ending: FilmEnding = .closingTitles,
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
        self.album = album && overview != nil
        self.highlight = highlight
        self.wholeFirst = wholeFirst
        self.ride = ride && overview != nil
        self.combined = combined && overview != nil
        self.arc = self.combined && self.ride ? arc : nil
        self.paperTimes = paperTimes ?? Film.paperTimes(combined: self.combined, ride: self.ride, beginning: .photoAndRide)
        self.longerCaptions = longerCaptions
        self.ending = ending
        bounds = Film.flightSeconds(stops: stops.count)
        var resolvedBand = band ?? (ending.runsLight ? Film.standingBand(stops: stops.count, lens: lens) : Film.finaleBand)
        if self.combined, edition == .journey, ending.runsLight {
            let reserve = FilmEditorialFinale.galleryReserveShare(stopCount: stops.count, lens: lens)
            resolvedBand.bottom = max(resolvedBand.bottom - reserve, resolvedBand.top + Film.smallestBand)
        }
        finale = Film.finaleView(stops: stops, home: home, lens: lens, band: resolvedBand, vias: route.legs.flatMap(\.spread))
        let firstLeg = home == nil ? 0 : 1
        jumpingLegs = edition == .today ? []
            : Film.jumpingLegs(stops).filter { !route.legs.indices.contains($0 + firstLeg) || route.legs[$0 + firstLeg].isStraight }
        let landing = Set(pairs.keys).union([highlight, wholeFirst].compactMap { $0 })
        passes = Self.passes(passing, stops: stops, landingWidth: landingWidth, landing: landing)
        self.postcardLengths = postcardLengths
        let start = self.album ? -Film.albumSeconds : overview != nil ? -self.paperTimes.seconds : self.midst ? -Film.midstPaperSeconds : -Film.coverSeconds
        plan = TripFlight.Plan(start: start, duration: 0, reveals: [0], preloads: [], visits: [], shots: [], lines: [], endCard: 0,
                               endButtons: 0)
        plan.passLeft = passes.mapValues(\.left)
    }

    func isHighlightStop(_ index: Int) -> Bool {
        edition == .journey && combined && highlight == index && !passes.keys.contains(index)
    }

    func hasDetailed3D(_ index: Int) -> Bool {
        edition == .journey && stops.indices.contains(index) && stops[index].hasDetailed3D && !passes.keys.contains(index)
    }

    /// Whether the camera comes lower and tilts farther at stop `index`: at the high point, at a sight and over houses in 3D.
    func landsLow(_ index: Int) -> Bool { isHighlightStop(index) || hasDetailed3D(index) || showsSight(index) }

    func showsSight(_ index: Int) -> Bool {
        edition == .journey && combined && stops.indices.contains(index) && stops[index].showsSight && !passes.keys.contains(index)
    }

    func stopLandingWidth(_ index: Int) -> Double {
        landsLow(index) ? Film.highlightLandingDistance * FilmLens.extentPerDistance : landingWidth
    }

    /// `plan`, tilted on near the ground where one of the stops at its ends is such a landing.
    func landingPitch(_ plan: PitchPlan, at ends: [Int]) -> PitchPlan {
        var plan = plan
        if ends.contains(where: landsLow) { plan.closeLow = Film.highlightLandingPitch }
        return plan
    }

    mutating func run() -> TripFlight.Plan {
        let first = overview.map { descent(from: $0) } ?? (midst ? midstFlight() : nil) ?? home.map { homeFlight(from: $0) } ?? approach()
        plan.shots = [TimedShot(start: plan.start, shot: .still(first.camera(at: first.start))),
                      TimedShot(start: first.start, shot: .flight(first))]
        // The album's film begins in the middle of its first flight.
        if album { plan.shots.removeFirst() }
        let views = edition == .today ? Film.preloadViews(first) : Film.preloadViews(first, from: max(first.start, 0))
        plan.preloads = [FilmPreload(start: plan.start, reveal: 0, views: views)]
        if overview != nil { plan.descent = first.start...first.end }
        var arriving = first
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
        let end = arriving.end
        let calmFinale = combined && edition == .journey
        let turn = calmFinale ? 0 : (finale.distance < FilmLens.headingLimit ? Film.endGlideTurn : 0)
        let glideRate = calmFinale ? 0 : Film.endZoom(arriving)
        plan.shots.append(TimedShot(start: end, shot: .glide(Glide(start: end, target: finale.target, distance: finale.distance,
                                                                   pitch: finale.pitch, heading: 0, rate: glideRate,
                                                                   turn: turn))))
        if ending.runsLight {
            let run = end...(end + Film.runSeconds)
            plan.run = run
            plan.pops = Film.pops(shares: Film.runShares(route: route, firstLeg: home == nil ? 0 : 1, stops: stops.count), run: run)
            plan.endCard = run.upperBound
            plan.endButtons = run.upperBound + Film.endRowsSeconds
            if ending == .album {
                let farewell = run.upperBound + Film.farewellRest
                plan.farewell = farewell
                (plan.endCard, plan.endButtons) = (farewell + TravelBookFarewell.titles[0], farewell + TravelBookFarewell.buttons)
            }
        } else {
            plan.endCard = end - Film.endCardLead
            plan.endButtons = plan.endCard + Film.endButtonsDelay
        }
        plan.duration = plan.farewell.map { $0 + TravelBookFarewell.seconds } ?? end + Film.endGlideSeconds
        if combined, edition == .journey { Film.loadAhead(&plan.preloads, dives: dives, survey: route.legs.compactMap { $0.surveyView(lens: lens) }) }
        plan.reveals = (plan.reveals + plan.visits.filter { $0.pass == nil }.map(\.fall)).sorted()
        return plan
    }

    mutating func homeFlight(from home: GeoCoordinate) -> FilmFlight {
        let first = stops[0]
        let startDistance = Film.homeStartWidth / lens.widthPerDistance
        let pitch = PitchPlan(low: Film.homePitch, high: Film.flightTopPitch, lowDistance: startDistance,
                              highDistance: max(startDistance * 4, Film.pitchHighDistance))
        let (path, heading) = Film.legPath(from: TripFlight.Stop(coordinate: home), to: landed(0),
                                           widths: (startDistance * FilmLens.extentPerDistance, landingWidth), lens: lens, pitch: pitch)
        let time = seconds(path)
        var flight = FilmFlight(role: .first, path: path, pace: Film.landingPace(path, seconds: time), start: Film.firstFlightStart,
                                duration: time, fromHeight: 0, toHeight: first.height, heading: heading, pitch: pitch)
        if heading == nil { turning(&flight, at: 0) }
        plan.lines.append(Film.legGrowth(flight))
        return flight
    }

    func onward(from index: Int) -> Double {
        index + 1 < stops.count ? FlightPath.bearing(from: stops[index].coordinate, to: stops[index + 1].coordinate) : 0
    }

    mutating func turning(_ flight: inout FilmFlight, at index: Int) {
        flight.turn = Film.landingTurn(flight, onward: onward(from: index), before: lastTurn)
        lastTurn = flight.turn?.degrees
    }

    mutating func approach() -> FilmFlight {
        let first = landed(0)
        let path = FlightPath(from: first.coordinate, width: landingWidth * Film.approachFactor, to: first.coordinate, width: landingWidth,
                              rho: Film.firstRho)
        var flight = FilmFlight(role: .first, path: path, pace: Film.landingPace(path, seconds: Film.approachSeconds),
                                start: Film.firstFlightStart, duration: Film.approachSeconds, fromHeight: first.height,
                                toHeight: first.height, heading: onward(from: 0), pitch: legPitch)
        turning(&flight, at: 0)
        return flight
    }

    mutating func descent(from overview: FilmCamera) -> FilmFlight {
        let first = landed(0)
        let lowFirst = landsLow(0), landing = landingPace(to: 0)
        let toWidth = stopLandingWidth(0)
        let path = FlightPath(from: overview.center, width: overview.distance * FilmLens.extentPerDistance, to: first.coordinate,
                              width: toWidth, rho: Film.firstRho)
        // Over a trip in one town the film begins only 16 km up: tilted between there and half of it, the picture tipped by 49° a
        // second (`FilmEvenCameraTests`). An eighth, or down to the landing, is as even as from far up.
        var pitch = PitchPlan(low: Film.landingPitch, high: 0,
                              lowDistance: min(Film.pitchLowDistance, max(overview.distance / 8, Film.landingDistance * 1.05)),
                              highDistance: overview.distance)
        pitch = landingPitch(pitch, at: [0])
        let sinking = min(max(path.pathLength / Film.descentPace, Film.descentSeconds), Film.approachSeconds)
        let time = ride || combined ? max(sinking, Film.rideSeconds) : sinking
        let times = paperTimes
        var flight = FilmFlight(role: .first, path: path, pace: landing(path, time), start: times.setOff ?? times.fade,
                                duration: time, fromHeight: 0, toHeight: first.height, heading: 0, pitch: pitch)
        if let arc {
            let straight = flight.fastestGround(lens: lens)
            flight.arc = arc.leading(to: first.coordinate)
            if flight.fastestGround(lens: lens) > max(Film.arcGround, straight) { flight.arc = nil }
        }
        if lowFirst { keepLimits(&flight, pace: landing) }
        if combined { keepZoom(&flight, pace: landing) }
        if album { flight.start = -Film.albumEntry(flight) }
        plan.arc = flight.arc
        turning(&flight, at: 0)
        return flight
    }

    func seconds(_ path: FlightPath) -> Double {
        min(max(path.pathLength / Film.flightPace, bounds.lowerBound), bounds.upperBound + (edition == .journey ? Film.closerLanding : 0))
    }

    var highCalm: Double { combined ? Film.combinedHighCalm : Film.highlightCalm }
    var highSeconds: Double { combined ? Film.combinedHighSeconds : Film.highlightSeconds }

    mutating func visit(_ index: Int, arriving: FilmFlight, dot: Double) -> FilmFlight {
        let visit = edition == .today ? Self.todayVisit(arrival: arriving.end, dot: dot, hold: Film.photoSeconds(stops: stops.count))
            : journeyVisit(index, arrival: arriving.end, dot: dot)
        plan.visits.append(visit)
        var drift = drift(at: index, arriving: arriving, visit: visit)
        let here = plan.shots.count
        plan.shots.append(TimedShot(start: arriving.end, shot: .drift(drift)))
        let next = leave(index, visit: visit)
        if drift.dive != nil {
            drift.circle(toward: Film.camera(plan.shots, at: visit.shrink).heading, until: visit.shrink)
            plan.shots[here].shot = .drift(drift)
            dives.append(drift.diveViews(until: visit.departs ?? visit.shrink))
        }
        return next
    }

    /// The camera over stop `index` from the landing on.
    func drift(at index: Int, arriving: FilmFlight, visit: TripFlight.Visit) -> Drift {
        let stop = landed(index), arrival = arriving.end, landed = arriving.camera(at: arrival), low = landsLow(index)
        let journeyLanding = edition == .journey && combined && !passes.keys.contains(index)
        let orbitSign = (arriving.turn?.degrees ?? 1) >= 0 ? 1.0 : -1.0
        let orbitSpan = max((visit.show == nil ? visit.dark : visit.shrink) - arrival, 0.9)
        let rawGain = low ? Film.highlightPitchGain : (journeyLanding ? Film.regularJourneyPitchGain : 0)
        let alreadyLifted = low ? 0 : max(landed.pitch - Film.landingPitch, 0)
        let orbitDeg = low ? orbitSign * Film.highlightOrbitDegrees : (journeyLanding ? orbitSign * Film.regularJourneyOrbitDegrees : 0)
        let distance = arriving.spot(at: arrival).width / FilmLens.extentPerDistance, rate = Film.landingRate(arriving)
        return Drift(
            start: arrival, target: stop.coordinate, height: stop.height,
            distance: distance,
            pitch: landed.pitch, heading: arriving.baseHeading(at: arrival),
            rate: rate, turn: arriving.turn,
            orbitDegrees: orbitDeg,
            orbitSeconds: orbitSpan,
            pitchGain: max(rawGain - alreadyLifted, 0),
            dive: visit.show.flatMap { _ in dive(index, orbit: orbitSign) }?.paced(from: distance, tilt: landed.pitch, rate: rate)
        )
    }

    /// The flight on from stop `index`, with what the hidden map draws of it before.
    mutating func leave(_ index: Int, visit: TripFlight.Visit) -> FilmFlight {
        if index + 1 < stops.count, jumpingLegs.contains(index) { return jumpNext(after: index, visit: visit) }
        if index + 1 < stops.count, let pass = passes[index + 1] { return passNext(pass, after: index, visit: visit) }
        let next = index + 1 < stops.count ? leg(from: index, start: visit.shrink) : rise(start: visit.shrink)
        plan.shots.append(TimedShot(start: visit.dark, shot: .still(next.camera(at: next.start))))
        plan.preloads.append(FilmPreload(start: visit.dark, reveal: visit.fall, views: Film.preloadViews(next, edition: edition)))
        plan.shots.append(TimedShot(start: visit.shrink, shot: .flight(next)))
        return next
    }

    func journeyVisit(_ index: Int, arrival: Double, dot: Double) -> TripFlight.Visit {
        let pair = pairs[index]
        let high = index == highlight
        let times = bloom.times
        let show = showcase(index)
        let calmLead = show?.map ?? (high ? highCalm : (edition == .journey && combined ? 0.32 : 0.0))
        func bloomTime(_ time: Double) -> Double { calmLead + (high ? time * Film.highlightSlower : time) }
        let open = bloomTime(times.open), standing = bloomTime(times.standing)
        let growing = arrival + bloomTime(times.growing), full = arrival + bloomTime(times.full)
        let filling = index == wholeFirst && pair == nil ? (full + Film.wholeStands)...(full + Film.wholeStands + Film.wholePush) : nil
        let fills = filling?.upperBound ?? full
        let alone = high ? highSeconds : Film.photoSeconds(stops: stops.count)
        let fall = max(show.map { arrival + open + $0.alone + $0.fan } ?? 0,
                       fills + (pair != nil ? (high && show == nil ? max(PhotoPair.bothUntil, highSeconds) : PhotoPair.bothUntil)
                                   : (show == nil ? alone : 0)))
            + (longerCaptions ? Film.longerCaption : 0)
        let shrink = fall + (pair == nil ? 0 : PhotoPair.fallGap)
        let slide = pair == nil ? shrink : full + PhotoPair.slideStart, slid = pair == nil ? shrink : full + PhotoPair.slideEnd
        let before = bloom.growthBeforeLastBeat
        let atLogo = Film.inverse(FlightPace.smootherstep, (Film.growthAtLogo - before) / (1 - before))
        return TripFlight.Visit(dot: dot, arrival: arrival, open: arrival + open, standing: arrival + standing, growing: growing,
                                full: full, shrink: shrink, closed: shrink + Film.photoShrink, dark: growing + (full - growing) * atLogo,
                                light: shrink + Film.photoShrink * Film.inverse(FlightPace.smoothstep, 1 - Film.growthAtLogo),
                                pair: pair, slide: slide, slid: slid, fall: fall, filling: filling,
                                show: show, departs: show.map { shrink - $0.leaves })
    }

    mutating func leg(from index: Int, start: Double) -> FilmFlight {
        if edition == .today { return todayLeg(from: index, start: start) }
        let stop = landed(index), target = landed(index + 1)
        let track = routeLeg(from: index)
        let fromWidth = stopLandingWidth(index), toWidth = stopLandingWidth(index + 1)
        let low = landsLow(index) || landsLow(index + 1), landing = landingPace(to: index + 1)
        let longer = track.flatMap { $0.isStraight ? nil : $0.length }
        let way = longer ?? GeoMath.distance(stop.coordinate, target.coordinate)
        let cruise: FlightPath?
        if !low {
            cruise = Film.cruisePath(from: stop, to: target, width: landingWidth, way: longer)
        } else if way < Film.cruiseLongest {
            let candidate = FlightPath(from: stop.coordinate, width: fromWidth, to: target.coordinate, width: toWidth, rho: Film.cruiseRho,
                                       cruise: Film.cruiseHeight * way * FilmLens.extentPerDistance, way: track?.road?.length)
            cruise = candidate.glideShares != nil ? candidate : nil
        } else {
            cruise = nil
        }
        let arcPitch = landingPitch(legPitch, at: [index, index + 1]), lowPitch = landingPitch(cruisePitch, at: [index, index + 1])
        let (path, heading) = cruise.map { ($0, nil) }
            ?? Film.legPath(from: stop, to: target, widths: (fromWidth, toWidth), lens: lens, pitch: arcPitch)
        let pace = Film.cruisePace(stops: stops.count) * (combined ? Film.bridgePaceBoost : 1.0)
        let cruiseLower = combined ? max(bounds.lowerBound * 0.88, 2.2) : bounds.lowerBound
        func time(_ path: FlightPath) -> Double {
            cruise == nil ? seconds(path) : min(max(path.pathLength / pace, cruiseLower), bounds.upperBound)
        }
        var flight = FilmFlight(role: .leg, path: path, pace: landing(path, time(path)), start: start,
                                duration: time(path), fromHeight: stop.height, toHeight: target.height, heading: heading,
                                pitch: cruise == nil ? arcPitch : lowPitch, smoothShortHorizon: true)
        follow(&flight, from: index, seconds: time, pace: landing)
        if heading == nil { turning(&flight, at: index + 1) } else { lastTurn = nil }
        if cruise != nil || flight.arc != nil || flight.ride != nil || low { keepLimits(&flight, pace: landing) }
        plan.lines.append(Film.legGrowth(flight))
        return flight
    }

    mutating func rise(start: Double) -> FilmFlight {
        let lastIndex = stops.count - 1
        let stop = landed(lastIndex)
        let fromWidth = stopLandingWidth(lastIndex)
        let path = Film.underApplesReach(rho: Film.firstRho) {
            FlightPath(from: stop.coordinate, width: fromWidth, to: finale.target,
                       width: finale.distance * FilmLens.extentPerDistance, rho: $0)
        }
        // As `descent`: rising over a trip in one town, the picture tipped by up to 54° a second at the end.
        let tilted = edition == .journey ? max(finale.distance / 8, Film.landingDistance * 1.05) : finale.distance / 2
        var pitch = PitchPlan(low: Film.landingPitch, high: finale.pitch, lowDistance: min(Film.pitchLowDistance, tilted),
                              highDistance: min(Film.pitchHighDistance, finale.distance))
        pitch = landingPitch(pitch, at: [lastIndex])
        let time = ending.runsLight ? min(max(path.pathLength / Film.risePace, Film.riseSeconds), Film.longestRise) : seconds(path)
        func pace(_ path: FlightPath, _ seconds: Double) -> FlightPace {
            let glides = Film.pace(path, seconds: seconds, endRate: Film.endGlideRate), pan = path.lastPan * glides.endSpeed / seconds
            // Up over half the world it hardly widens at its end: to glide on at that rate, the ground ran as fast as ever when the
            // camera got there, and stood within one frame (22.12.2026, random trips). There it glides on more slowly.
            guard edition == .journey, pan > Film.endPan else { return glides }
            return Film.pace(path, seconds: seconds, endRate: Film.endGlideRate * Film.endPan / pan)
        }
        var flight = FilmFlight(role: .rise, path: path, pace: pace(path, time), start: start, duration: time, fromHeight: stop.height,
                                toHeight: 0, heading: 0, pitch: pitch)
        keepZoom(&flight, pace: pace)
        if home != nil {
            plan.lines.append(Film.returnGrowth(flight, leg: route.legs[plan.lines.count], lens: lens, homeInView: finale.showsHome,
                                                onGround: edition == .journey))
        }
        return flight
    }
}

// MARK: - Today's film (E30-42)

extension FilmPlanner {
    static func todayVisit(arrival: Double, dot: Double, hold: Double) -> TripFlight.Visit {
        let open = arrival + Film.photoDelay, full = open + Film.photoGrow, shrink = full + hold
        return TripFlight.Visit(dot: dot, arrival: arrival, open: open, standing: open, growing: open, full: full, shrink: shrink,
                                closed: shrink + Film.photoShrink,
                                dark: open + Film.photoGrow * Film.inverse(FlightPace.smootherstep, Film.growthAtLogo),
                                light: shrink + Film.photoShrink * Film.inverse(FlightPace.smoothstep, 1 - Film.growthAtLogo),
                                pair: nil, slide: shrink, slid: shrink, fall: shrink, filling: nil)
    }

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
