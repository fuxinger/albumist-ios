import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Film review 4.12.2026, the combined film („Gesamtfilm“, a probe for Fuchs): the first own photo at 0 s drawing back
/// into the paper, the paper without idling (light 3.5 s, the name 0.8 s readable, then the flash), the light's way to
/// the first place bowed around the route instead of across it, tighter two beats, side places passed, a calmer and
/// shorter high point only where the numbers say so, the line's tone changing only under the photos, the row at the end
/// in the trip's order; about 82 to 86 s to the buttons. The camera limits of every film stay (flights: ground at most
/// 0.5 screen heights a second, zoom at most 2.2, turns at most 8° a second; the dive to the first place as beginning A's).
@Suite("Trip flight: the combined film")
struct TripFlightCombinedTests {
    static let tuscany = TripFlightCruiseTests.tuscany
    /// Test data (as `TripFlightPassTests.photos`, 312 in all): Siena the most, Montalcino and San Gimignano the fewest.
    static let photos = TripFlightPassTests.photos
    static let pair = TripFlightPassTests.pair
    /// The same places the other way round: the first place lies at the top, so the light has to go round the route.
    static let northFirst = Array(tuscany.reversed())

    static func film(_ stops: [TripFlight.Stop] = tuscany, longerCaptions: Bool = false, combined: Bool = true,
                     beginning: FilmBeginning = .photoAndRide) -> TripFlight {
        let passing = stops == tuscany ? TripFlight.sidePlaces(photos: photos, keep: [1, 3]) : []
        return TripFlight(stops: stops, home: nil, bloom: .tightBeats, pairs: [1: pair], opening: .signature, ending: .lightRun, legLines: true,
                          highlight: stops == tuscany ? TripFlight.highPoint(photos: photos) : nil, lineupPhotos: true, ride: true,
                          passing: passing, combined: combined, longerCaptions: longerCaptions, beginning: beginning, edition: .journey)
    }

    /// The film of video 12 (Fuchs 4.12.2026, 12:43: the magazine with the ride): the old ride, the reference.
    static func oldRide() -> TripFlight {
        TripFlight(stops: tuscany, home: nil, bloom: .twoBeats, pairs: [1: pair], opening: .signature, ending: .lightRun, legLines: true,
                   highlight: 3, lineupPhotos: true, wholeFirst: 0, ride: true, edition: .journey)
    }

    /// The film's time `seconds` after its first frame.
    static func at(_ seconds: Double) -> Double { seconds - TripFlight.PaperTimes.combined.seconds }

    @Test("The first place's photo opens the film at 0 s and draws back into a light where it lies on the paper by 2.3 s")
    func photoFirst() throws {
        let flight = Self.film()
        #expect(flight.combined && flight.ride && abs(flight.start - Self.at(0)) < 1e-9)
        let first = try #require(flight.frame(at: flight.start).coldOpen)
        #expect(first.photo == 1 && first.retreat == 0 && first.glow == 0 && first.breath == 0)
        let standing = try #require(flight.coldOpen(at: Self.at(1.5)))
        #expect(standing.retreat == 0 && standing.breath > 0.5 && standing.breath < 1)
        let back = try #require(flight.coldOpen(at: Self.at(2.3 + 1e-9)))
        #expect(back.retreat > 0.999 && back.breath > 0.999 && back.glow > 0.9)
        // The light that draws the route takes over at the same place: the route's first point, the first place.
        let drawing = try #require(flight.openingFrame(at: Self.at(2.3 + TripFlight.lightFadeIn)))
        #expect(drawing.light == 1 && drawing.drawn < 0.05)
        #expect(flight.coldOpen(at: Self.at(2.3 + TripFlight.lightFadeIn + TripFlight.coldGlowOut)) == nil)
        // Only in the combined film.
        #expect(Self.film(combined: false).frame(at: Self.film(combined: false).start).coldOpen == nil)
    }

    @Test("The paper without idling: the light draws 2.3 to 5.8 s, the name 0.8 s readable, then it flashes and the camera sets off")
    func paperTimes() throws {
        let flight = Self.film()
        let count = Self.tuscany.count
        let drawn = try #require(flight.openingFrame(at: Self.at(5.8)))
        #expect(drawn.drawn == 1 && drawn.reached == count && drawn.name == 0)
        let named = try #require(flight.openingFrame(at: Self.at(6.1 + 0.3)))
        #expect(named.name == 1 && named.personal == 0 && named.paper == 1)
        // No personal line at all: the longest day goes to its place's caption.
        for t in stride(from: flight.start, through: 0.6, by: 0.05) { #expect(flight.openingFrame(at: t)?.personal ?? 0 == 0) }
        // The name flashes into light at 6.9 s, as the paper goes; the camera sets off at once.
        #expect(flight.rideLight(at: -0.01) == nil && flight.rideLight(at: 0) != nil)
        let descent = try #require(flight.openingDescent)
        #expect(abs(descent.lowerBound - TripFlight.PaperTimes.quickSetOff) < 1e-9)
        #expect(abs(descent.upperBound - descent.lowerBound - TripFlight.rideSeconds) < 1e-9)
        #expect(flight.openingFrame(at: 0.6) == nil)
        // It lands at the first place about 10 s after the first frame, its photo filling the screen about 2 s later.
        #expect(abs(flight.visits[0].arrival - flight.start - 10.1) < 0.05)
        // v6: a calm lead of 0.32 s before the bloom of every landing in the combined film (`TripFlight.photoTimes`).
        #expect(abs(flight.visits[0].full - flight.visits[0].arrival - 2.22) < 1e-9 && flight.visits[0].filling == nil,
                "\(flight.visits[0].full - flight.visits[0].arrival) s")
    }

    @Test("The light's way to the first place bows around the route and never crosses it; the camera rides on it")
    func aroundTheRoute() throws {
        let stops = Self.tuscany
        let flight = Self.film(stops)
        let arc = try #require(flight.rideArc, "no curve")
        let descent = try #require(flight.openingDescent)
        // The light's way on the ground, in metres east and north of its start, against the route through the stops.
        let origin = arc.points[0]
        func flat(_ c: GeoCoordinate) -> (x: Double, y: Double) {
            ((c.longitude - origin.longitude) * cos(origin.latitude * .pi / 180) * 111_195, (c.latitude - origin.latitude) * 111_195)
        }
        var line: [(x: Double, y: Double)] = []
        for leg in flight.route.legs { line += stride(from: 0.0, through: 1, by: 1.0 / 64).map { flat(leg.point(along: $0)) } }
        let end = flat(stops[0].coordinate)
        let length = hypot(end.x, end.y)
        var way: [(x: Double, y: Double)] = []
        for t in stride(from: descent.lowerBound, through: descent.upperBound, by: 1.0 / 60) {
            let light = try #require(flight.rideLight(at: t))
            way.append(flat(light.head.coordinate))
        }
        // Its curve keeps off the route over its first 85 % (measured: the nearest 3.4 km, a tenth of the way) ...
        let curve = arc.points.map(flat)
        let nearest = curve.prefix(curve.count * 85 / 100).map { TripFlight.distance($0, to: line) }.min() ?? 0
        #expect(nearest > 0.05 * length, "the light comes within \(Int(nearest)) m of the route")
        // ... and the light on it never crosses the route on its way, only meets it at the first place.
        for index in way.indices.dropLast() {
            for piece in line.indices.dropLast() {
                guard let cross = TripFlight.crossing(way[index], way[index + 1], line[piece], line[piece + 1]) else { continue }
                #expect(hypot(cross.x - end.x, cross.y - end.y) < 0.05 * length, "the light crosses the route")
            }
        }
        // Before, as in the ride, the light flew straight from the name to the camera's point and crossed the route.
        let ride = TripFlight(stops: stops, home: nil, opening: .signature, ride: true, edition: .journey)
        let straight = try #require(ride.openingDescent)
        let crossed = stride(from: straight.lowerBound, through: straight.upperBound, by: 1.0 / 60).compactMap { ride.rideLight(at: $0) }
            .map { flat($0.head.coordinate) }
        #expect(crossed.indices.dropLast().contains { index in
            line.indices.dropLast().contains { TripFlight.crossing(crossed[index], crossed[index + 1], line[$0], line[$0 + 1]) != nil }
        })
        // The camera rides on it: once caught, the light stays near the screen's middle, a little ahead.
        let lens = flight.lens
        for t in stride(from: descent.lowerBound + TripFlight.rideCatch, through: descent.upperBound, by: 1.0 / 60) {
            let light = try #require(flight.rideLight(at: t))
            let head = try #require(lens.project(light.head.coordinate, height: light.head.height, camera: flight.camera(at: t)))
            #expect(hypot(head.x - lens.width / 2, head.y - lens.height / 2) < lens.width * 0.3, "off the middle at \(t) s")
        }
        let landed = flight.camera(at: descent.upperBound)
        #expect(GeoMath.distance(landed.center, stops[0].coordinate) < 1)
    }

    @Test("Where the curve is too long to ride within the limits, the light flies straight as in the ride", arguments: [0, 1, 2])
    func tooFarAround(trip: Int) throws {
        let stops = [Self.northFirst, TripFlightJumpTests.farTrip, TripFlightOpeningTests.city][trip]
        let flight = Self.film(stops)
        let descent = try #require(flight.openingDescent)
        let sinking = try #require(flight.descentFlight)
        // Never faster over the ground than the flights, or than the ride's straight way where that is already faster.
        let ride = try #require(TripFlight(stops: stops, home: nil, opening: .signature, ride: true, edition: .journey).descentFlight)
        let limit = max(TripFlight.arcGround, ride.fastestGround(lens: flight.lens))
        #expect(sinking.fastestGround(lens: flight.lens) <= limit + 1e-9, "trip \(trip)")
        // The far side: Tuscany the other way round and Copenhagen–Paris keep the straight way; Paris rides its curve.
        #expect((flight.rideArc == nil) == (trip < 2), "trip \(trip)")
        #expect(GeoMath.distance(flight.camera(at: descent.upperBound).center, stops[0].coordinate) < 1)
    }

    @Test("The camera keeps every limit: flights at most 0.5 screen heights and 2.2 a second, the dive as beginning A's, turns at most 12° a second")
    func limits() throws {
        let flight = Self.film()
        let descent = try #require(flight.openingDescent)
        let rise = try #require(TripFlightTests.flights(flight).first { $0.role == .rise })
        var before: FilmCamera?
        var legZoom = 0.0, diveZoom = 0.0, turn = 0.0
        for (t, frame) in TripFlightTests.frames(flight) where t < rise.start {
            guard frame.mapShows else { before = nil; continue }
            let camera = frame.camera
            if let before {
                let view = camera.distance * FilmLens.extentPerDistance
                #expect(GeoMath.distance(before.center, camera.center) < 0.05 * view, "the picture jumps at \(t) s")
                let zoom = abs(log(camera.distance / before.distance)) * 60
                if descent.contains(t) { diveZoom = max(diveZoom, zoom) } else { legZoom = max(legZoom, zoom) }
                turn = max(turn, abs(FilmCamera.turn(from: before.heading, to: camera.heading)) * 60)
            }
            #expect(camera.pitch <= FilmLens.maximumPitch(at: camera.distance) - 1, "tilt over the cap at \(t) s")
            before = camera
        }
        // v6 (Sprint B): the camera circles each landing a little (8.5°, the high point 18°), up to about 11° a second.
        #expect(legZoom <= 2.2 && diveZoom <= 4.2 && turn <= 12, "zoom \(legZoom), dive \(diveZoom), turn \(turn)")
        for leg in TripFlightTests.flights(flight) where leg.role != .rise {
            let fastest = leg.fastestGround(lens: flight.lens, rate: 60)
            #expect(fastest <= TripFlightCruiseTests.fastestGround, "\(leg.role) at \(leg.start) s: ground \(fastest)")
        }
        // Every landing's photo covers the map more than 4 s (the hidden map loads the next flight meanwhile).
        for visit in flight.visits where visit.pass == nil { #expect(visit.shrink - visit.full > 4, "photo at \(visit.arrival) s") }
    }

    @Test("About 82 to 89 s to the buttons: side places, tighter beats and a shorter high point, the bridges a little faster")
    func length() {
        let flight = Self.film()
        let total = flight.endButtonsTime - flight.start
        // A second and a half more since the high point's map goes on down close (22.12.2026).
        #expect(total >= 82 && total <= 89, "\(total) s")
        #expect(flight.passing == [2, 4] && flight.highlight == 3 && flight.wholeFirst == nil)
        // The same legs as the magazine with the same side places; v6 flies the combined film's bridges up to
        // `TripFlight.bridgePaceBoost` faster, never slower.
        let magazine = TripFlightPassTests.magazine(passing: [2, 4])
        let legs = TripFlightTests.legs(flight).map(\.duration), before = TripFlightTests.legs(magazine).map(\.duration)
        #expect(legs.count == before.count)
        for (leg, old) in zip(legs, before) {
            #expect(leg <= old + 1e-9 && leg >= old / TripFlight.bridgePaceBoost * 0.75, "\(leg) s, before \(old) s")
        }
    }

    @Test("Two beats, tighter, after 0.32 s of calm: lifting from 0.15 s, standing from 0.6 s, growing from 1.0 s, full at 1.9 s")
    func tighterBeats() {
        let flight = Self.film()
        let first = flight.visits[0]
        // v6: the combined film lets each landing settle 0.32 s before its photo blooms.
        let calm = 0.32
        #expect(abs(first.open - first.arrival - calm - 0.15) < 1e-9 && abs(first.standing - first.arrival - calm - 0.6) < 1e-9)
        #expect(abs(first.growing - first.arrival - calm - 1.0) < 1e-9 && abs(first.full - first.arrival - calm - 1.9) < 1e-9)
        #expect(TripFlight.bloom(first, at: first.standing + 0.1) == (PhotoBloom.cardGrowth, 1))
    }

    @Test("The high point only where the numbers say so: the most photos, from three places, never a tie")
    func highPointRule() {
        #expect(TripFlight.highPoint(photos: Self.photos) == 3)
        #expect(TripFlight.highPoint(photos: [10, 40, 40, 5]) == nil)
        #expect(TripFlight.highPoint(photos: [10, 40]) == nil)
        #expect(TripFlight.highPoint(photos: [0, 0, 0]) == nil)
        #expect(TripFlight.highPoint(photos: [3, 9, 4]) == 1)
    }

    @Test("At the high point the place's name stands over the map, a slower bloom, the photo by itself, then all; with two it keeps its time")
    func highPoint() {
        let flight = Self.film()
        let siena = flight.visits[3]
        #expect(siena.show == .high && flight.visits.indices.allSatisfy { $0 == 3 || flight.visits[$0].show == nil })
        #expect(abs(siena.open - siena.arrival - (FilmShowcase.high.map + 0.15 * TripFlight.highlightSlower)) < 1e-9)
        #expect(abs(siena.full - siena.arrival - (FilmShowcase.high.map + 1.9 * TripFlight.highlightSlower)) < 1e-9)
        // 3.6 s by itself, 3.8 s with the others (22.12.2026; before: 5.6 s from `full` on, about as long).
        #expect(abs(siena.fanStart - siena.open - 3.6) < 1e-9 && abs(siena.shrink - siena.fanStart - 3.8) < 1e-9)
        // Two photos at the high point (Fable's magazine): today the pair took its time; now it keeps the longer one.
        let paired = TripFlight(stops: Self.tuscany, home: nil, bloom: .twoBeats, pairs: [3: Self.pair], highlight: 3, edition: .journey)
        let high = paired.visits[3]
        #expect(abs(high.fall - high.full - TripFlight.highlightSeconds) < 1e-9)
        let combined = TripFlight(stops: Self.tuscany, home: nil, bloom: .tightBeats, pairs: [3: Self.pair], opening: .signature,
                                  highlight: 3, ride: true, combined: true, edition: .journey)
        #expect(abs(combined.visits[3].fall - combined.visits[3].full - PhotoPair.bothUntil) < 0.15,
                "\(combined.visits[3].fall - combined.visits[3].full) s")
    }

    @Test("The line's tone changes only while a photo covers the map; in each flight it is the next landing's, past side places")
    func toneUnderPhotos() throws {
        let flight = Self.film()
        for (t, frame) in TripFlightTests.frames(flight) where frame.mapShows {
            let tone = try #require(flight.lineTone(at: t))
            let covered = flight.visits.contains { $0.pass == nil && t >= $0.full && t < $0.shrink }
            if !covered { #expect(tone.from == tone.to && tone.share == 1, "the tone changes at \(t) s, the map showing") }
        }
        // Flying to Siena past Montalcino the line has Siena's tone, and to Florence past San Gimignano Florence's.
        let toSiena = (flight.visits[1].closed + flight.visits[3].arrival) / 2, toFlorence = (flight.visits[3].closed + flight.visits[5].arrival) / 2
        #expect(flight.lineTone(at: toSiena) == FilmLineTone(from: 3, to: 3, share: 1))
        #expect(flight.lineTone(at: toFlorence) == FilmLineTone(from: 5, to: 5, share: 1))
        // Under San Quirico's photos it goes over to Siena's.
        let quirico = flight.visits[1]
        #expect(flight.lineTone(at: (quirico.full + quirico.shrink) / 2)?.to == 3)
    }

    @Test("The row at the end stands in the trip's order; each photo fades out on its stem and in at its place, one after the other")
    func rowInTripOrder() throws {
        let flight = Self.film()
        #expect(flight.lineupFades && flight.lineupPlaces == Array(Self.tuscany.indices))
        let start = try #require(flight.lineupStart)
        for index in Self.tuscany.indices {
            let leaves = start + Double(index) * TripFlight.lineupFadeStagger
            #expect(flight.lineupLook(index, at: leaves - 0.01) == (1, 0))
            let gone = flight.lineupLook(index, at: leaves + TripFlight.lineupFadeSeconds / 2)
            #expect(gone.stem < 0.05 && gone.row < 0.05, "photo \(index) shows halfway")
            #expect(flight.lineupLook(index, at: leaves + TripFlight.lineupFadeSeconds) == (0, 1))
        }
        // Never two photos showing over each other: each one stands on its stem or at its place, never on the way.
        let slots = Self.tuscany.indices.map { flight.lineupSlot($0) }
        for a in slots.indices {
            for b in slots.indices where b > a { #expect(abs(slots[a].x - slots[b].x) >= slots[a].side) }
        }
        // All in the row before the buttons come.
        #expect(start + Double(Self.tuscany.count - 1) * TripFlight.lineupFadeStagger + TripFlight.lineupFadeSeconds < flight.endButtonsTime + 1)
    }

    @Test("At the largest text each landing's photo and caption stand 1 s longer")
    func longerCaptions() {
        let flight = Self.film(), longer = Self.film(longerCaptions: true)
        for (a, b) in zip(flight.visits, longer.visits) where a.pass == nil {
            #expect(abs((b.shrink - b.full) - (a.shrink - a.full) - TripFlight.longerCaption) < 1e-9)
        }
    }
}

extension TripFlightCombinedTests {
    @Test("Before each landing after the first the place's name comes, after the flight's line has gone: one line at a time")
    func destinationName() throws {
        let flight = Self.film()
        // San Quirico, Siena and Florenz: not the first place (its photo opens the film), not the side places passed.
        let named = flight.visits.indices.filter { TripFlight.approachWindow($0, visits: flight.visits, jumps: flight.jumps, named: true) != nil }
        #expect(named == [1, 3, 5])
        for stop in named {
            let window = try #require(TripFlight.approachWindow(stop, visits: flight.visits, jumps: flight.jumps, named: true))
            let visit = flight.visits[stop]
            // From 2.2 s before the landing until the photo begins to grow, long enough to read the longest name (19
            // characters, at most 17 a second).
            // At the high point it goes as the large one comes (`FilmShowcase`).
            let end = stop == 3 ? visit.arrival + FilmShowcase.approachGoes : visit.open
            #expect(abs(window.lowerBound - (visit.arrival - TripFlight.approachLead)) < 1e-9 && window.upperBound == end)
            #expect(window.upperBound - window.lowerBound >= 19.0 / 17)
            #expect(flight.approach(at: window.lowerBound + TripFlight.approachFade + 0.01)?.opacity == 1)
            #expect(flight.approach(at: window.lowerBound + TripFlight.approachFade + 0.01)?.stop == stop)
            #expect(flight.approach(at: visit.open + 0.01) == nil && flight.approach(at: window.lowerBound - 0.01) == nil)
            // The flight's line still stands at least `legLineShortest` before it.
            let start = try #require(flight.legLineStarts[stop - 1])
            #expect(window.lowerBound - TripFlight.approachGap - start >= TripFlight.legLineShortest)
        }
        // Never the line and the name at once, the whole film through.
        for t in stride(from: flight.start, through: flight.duration, by: 0.02) {
            #expect(!(flight.approach(at: t) != nil && flight.legLine(at: t) != nil), "line and name at \(t)")
        }
        // Only in the combined film, and not in its calm version.
        let old = Self.film(combined: false)
        #expect(stride(from: old.start, through: old.duration, by: 0.1).allSatisfy { old.approach(at: $0) == nil })
        #expect(!TripFlight(stops: Self.tuscany, home: nil, calm: true, ride: true, combined: true, edition: .journey).namesLandings)
    }

    @Test("The short beginnings to compare: the old ride, the tight ride, the photo first without a ride, and the combined one")
    func beginnings() throws {
        let old = Self.oldRide(), tight = Self.film(beginning: .tightRide), sinking = Self.film(beginning: .photoThenDrawing)
        let combined = Self.film()
        // The tight ride: no photo first, the paper 4.9 s (the light 3.5 s, the name 0.8 s), the ride round the route; the
        // first place's photo on the whole screen about 2 s sooner than with the old ride (12.1 s).
        #expect(tight.combined && tight.ride && tight.rideArc != nil && !tight.opensOnPhoto && abs(tight.start + 4.9) < 1e-9)
        #expect(tight.coldOpen(at: tight.start) == nil)
        // v6: the combined film's 0.32 s of calm at each landing comes on top.
        #expect(abs(old.visits[0].full - old.start - 12.1) < 0.05 && abs(tight.visits[0].full - tight.start - 10.32) < 0.05,
                "\(tight.visits[0].full - tight.start) s")
        // The photo first, then the paper; no ride: no flash, no curve, the camera sinks once the paper has gone, the
        // light drawing the route as in the ride (its stops flaring).
        #expect(sinking.combined && !sinking.ride && sinking.rideArc == nil && sinking.opensOnPhoto)
        #expect(sinking.coldOpen(at: sinking.start)?.photo == 1 && sinking.rideLight(at: 0) == nil)
        let descent = try #require(sinking.openingDescent)
        #expect(abs(descent.lowerBound - TripFlight.PaperTimes.photoFirst.fade) < 1e-9)
        #expect(!(sinking.openingFrame(at: Self.at(4))?.flares.isEmpty ?? true))
        // The combined one: the photo at 0 s, the first place on the whole screen at 12 s.
        #expect(combined.opensOnPhoto && abs(combined.visits[0].full - combined.start - 12.32) < 0.05,
                "\(combined.visits[0].full - combined.start) s")
        // Each keeps the dive's limits: the ground at most half a screen height a second, the zoom as beginning A's.
        for flight in [old, tight, sinking, combined] {
            let dive = try #require(flight.openingDescent)
            #expect((flight.descentFlight?.fastestGround(lens: flight.lens) ?? 1) <= TripFlightCruiseTests.fastestGround)
            var zoom = 0.0
            for t in stride(from: dive.lowerBound, through: dive.upperBound, by: 1.0 / 60) {
                zoom = max(zoom, abs(log(flight.camera(at: t + 1.0 / 60).distance / flight.camera(at: t).distance)) * 60)
            }
            #expect(zoom <= 4.2, "zooms \(zoom) a second")
        }
        // Only the combined film knows them.
        #expect(Self.film(combined: false, beginning: .photoThenDrawing).ride && !Self.film(combined: false, beginning: .tightRide).combined)
    }

    @Test("One line as the paper goes: the map under it has hardly moved while the paper's line still shows")
    func oneLine() throws {
        // Mac run 47416603574 (FILM_OPENING_FADE): with the camera setting off at 0.1 s under a paper going in 0.6 s, the
        // paper's line and the map's stood up to 175 points apart, both seen. Now: at most 6 points while the paper shows
        // more than a tenth, and never more than a point's worth (how far apart times how much the paper shows).
        let films = [Self.oldRide(), Self.film(beginning: .tightRide), Self.film(beginning: .photoThenDrawing), Self.film(),
                     Self.film(Self.northFirst), Self.film(combined: false)]
        for flight in films {
            let paper = try #require(flight.paperCamera)
            var worst = 0.0
            for t in stride(from: 0.0, through: 1.0, by: 0.005) {
                guard let shows = flight.openingFrame(at: t)?.paper, shows > 0 else { continue }
                let camera = flight.camera(at: t)
                let apart = flight.stops.compactMap { stop -> Double? in
                    guard let drawn = flight.lens.project(stop.coordinate, camera: paper),
                          let now = flight.lens.project(stop.coordinate, camera: camera) else { return nil }
                    return hypot(drawn.x - now.x, drawn.y - now.y)
                }.max() ?? 0
                if shows > 0.1 { #expect(apart <= 6, "\(apart) points apart at \(t), the paper at \(shows)") }
                worst = max(worst, apart * shows)
            }
            #expect(worst <= 1, "\(worst)")
        }
    }
}
