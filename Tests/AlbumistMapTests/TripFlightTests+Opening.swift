import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Fable's beginning A „Unterschrift“ (idea 7; FABLE-IDEEN.md, Phase 2, Schritt 5; Fuchs 3.12.2026, 16:31: „Erst den
/// Anfang für alle. Dann das Ende für alle“), second by second as Fable wrote it: the paper with the trip's time, the
/// light drawing the route while the places count up, the name and its photos, a personal line; the paper goes, the
/// line lies on the map under it, seen from higher up, and the camera sinks to the first stop.
@Suite("Trip flight: beginning A")
struct TripFlightOpeningTests {
    static let tuscany = TripFlightCruiseTests.tuscany
    /// Three public places in Paris, a city trip: the view over it is never nearer than `TripFlight.nearestOverview`.
    static let city = [
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 48.8566, longitude: 2.3522), height: 35),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 48.8606, longitude: 2.3376), height: 35),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 48.8530, longitude: 2.3499), height: 35),
    ]
    static let trips = [tuscany, TripFlightJumpTests.farTrip, city]

    /// The film with beginning A; home is given and never used (it starts at the first stop).
    static func film(_ stops: [TripFlight.Stop] = tuscany, bloom: PhotoBloom = .build58) -> TripFlight {
        TripFlight(stops: stops, home: TripFlightTests.home, bloom: bloom, opening: .signature)
    }

    /// The film's time `seconds` after the paper's first frame, as Fable counts.
    static func at(_ seconds: Double) -> Double { seconds - TripFlight.paperSeconds }

    @Test("Fable's times: the light draws 0.3 to 2.3 s, the name from 2.3 s, the personal line from 3.3 s, the paper goes 4.3 to 5.5 s")
    func fablesTimes() throws {
        let flight = Self.film()
        #expect(flight.opening == .signature && abs(flight.start - Self.at(0)) < 1e-9)
        let first = try #require(flight.openingFrame(at: Self.at(0)))
        #expect(first.paper == 1 && first.top == 1)
        #expect(first.drawn == 0 && first.light == 0 && first.count == 0 && first.name == 0 && first.personal == 0)
        let early = try #require(flight.openingFrame(at: Self.at(0.29)))
        #expect(early.drawn == 0 && early.light == 0)
        let half = try #require(flight.openingFrame(at: Self.at(1.3)))
        #expect(abs(half.drawn - 0.5) < 1e-9 && half.light == 1 && half.count == 1 && half.reached >= 1 && half.name == 0)
        let drawn = try #require(flight.openingFrame(at: Self.at(2.3)))
        #expect(drawn.drawn == 1 && drawn.reached == Self.tuscany.count && drawn.name == 0 && drawn.light == 1)
        let named = try #require(flight.openingFrame(at: Self.at(2.3 + TripFlight.wordsFade)))
        #expect(named.name == 1 && named.light == 0 && named.personal == 0)
        let personal = try #require(flight.openingFrame(at: Self.at(3.3 + TripFlight.wordsFade)))
        #expect(personal.personal == 1 && personal.name == 1 && personal.paper == 1 && personal.top == 1)
        // The paper goes in 1.2 s, everything on it with it; the line stays drawn.
        let going = try #require(flight.openingFrame(at: Self.at(4.9)))
        #expect(abs(going.paper - 0.5) < 1e-9 && abs(going.name - 0.5) < 1e-9 && abs(going.top - 0.5) < 1e-9 && going.drawn == 1)
        #expect(flight.openingFrame(at: Self.at(5.5)) == nil)
        // „5,5 bis 7,5 s: Die Kamera sinkt zur ersten Station“, and the first photo comes as everywhere.
        let descent = try #require(flight.openingDescent)
        #expect(abs(descent.lowerBound - Self.at(5.5)) < 1e-9 && abs(descent.upperBound - Self.at(7.5)) < 0.01)
        #expect(flight.visits[0].arrival == descent.upperBound)
        // Nothing of the title card or the dark cover.
        for (t, frame) in TripFlightTests.frames(flight) where t < 0.5 {
            #expect(frame.cover == 0 && frame.title == 0, "title card at \(t) s")
        }
    }

    @Test("The line on the paper lies where the map shows the route as the paper goes, between the time and the name",
          arguments: trips.indices)
    func lineLiesOnTheMap(trip: Int) throws {
        let stops = Self.trips[trip]
        let flight = Self.film(stops)
        let paper = try #require(flight.paperRoute)
        let lens = flight.lens
        let overview = flight.camera(at: flight.start)
        #expect(overview.pitch == 0 && overview.heading == 0)
        #expect(paper.stops.count == stops.count && paper.stops.first == 0 && paper.stops.last == paper.points.count - 1)
        // The camera stands still over the route all the while the paper shows and goes („kurz von weiter oben, 1,2 s“).
        for t in stride(from: flight.start, to: Self.at(5.5), by: 1.0 / 60) {
            #expect(flight.camera(at: t) == overview, "the camera moves at \(t) s")
        }
        for (index, stop) in stops.enumerated() {
            let drawn = paper.points[paper.stops[index]]
            let shown = try #require(lens.project(stop.coordinate, camera: overview))
            #expect(hypot(shown.x - drawn.x, shown.y - drawn.y) < 0.01)
            // Apple's map draws the stop at its height: from this high it lies within a point of the paper's.
            let high = try #require(lens.project(stop.coordinate, height: stop.height, camera: overview))
            #expect(hypot(high.x - drawn.x, high.y - drawn.y) < 1, "stop \(index) lies \(hypot(high.x - drawn.x, high.y - drawn.y)) pt off")
        }
        // Each leg along the great circle the map's line follows (`FilmRoute`).
        for (leg, range) in zip(flight.route.legs, zip(paper.stops, paper.stops.dropFirst())) {
            for index in range.0...range.1 {
                let share = Double(index - range.0) / Double(range.1 - range.0)
                let shown = try #require(lens.project(leg.point(along: share), camera: overview))
                #expect(hypot(shown.x - paper.points[index].x, shown.y - paper.points[index].y) < 0.01)
            }
        }
        let band = TripFlight.paperBand
        for point in paper.points {
            #expect(point.x >= lens.width * band.left - 0.5 && point.x <= lens.width * band.right + 0.5)
            #expect(point.y >= lens.height * band.top - 0.5 && point.y <= lens.height * band.bottom + 0.5)
        }
    }

    @Test("The paper knows each point's place on the ground, so the app lays the line exactly where Apple's map draws it",
          arguments: trips.indices)
    func paperKnowsItsPlaces(trip: Int) throws {
        let flight = Self.film(Self.trips[trip])
        let paper = try #require(flight.paperRoute)
        let camera = try #require(flight.paperCamera)
        // The camera the map has as the paper shows and as it goes.
        #expect(flight.camera(at: flight.start) == camera && flight.camera(at: 0) == camera)
        #expect(paper.coordinates.count == paper.points.count)
        for (stop, index) in paper.stops.enumerated() {
            #expect(paper.coordinates[index] == flight.stops[stop].coordinate)
        }
        for (point, place) in zip(paper.points, paper.coordinates) {
            let seen = try #require(flight.lens.project(place, camera: camera))
            #expect(hypot(seen.x - point.x, seen.y - point.y) < 1e-6)
        }
        // Mac run 47149867768 (FILM_OPENING): Apple's map drew Tuscany about 4 % smaller than the film's lens, the top
        // stop 17 points off. Placed there, the route keeps its stops and places and measures its own length.
        let moved = paper.points.map { FilmPaperRoute.Point(x: 0.961 * $0.x + 7.5, y: 0.958 * $0.y + 24.4) }
        let placed = try #require(paper.placed(moved))
        #expect(placed.points == moved && placed.stops == paper.stops && placed.coordinates == paper.coordinates)
        #expect(abs(placed.total - paper.total) > 1 && placed.total < paper.total)
        for share in stride(from: 0.0, through: 1, by: 0.05) {
            #expect(abs(placed.reached(share) - paper.reached(share)) <= 1)
            #expect(placed.drawn(share).count == paper.drawn(share).count || abs(placed.drawn(share).count - paper.drawn(share).count) <= 1)
        }
        #expect(placed.drawn(1).last == moved.last)
        #expect(paper.placed(Array(moved.dropLast())) == nil)
        #expect(paper.placed(moved.map { FilmPaperRoute.Point(x: $0.x, y: .nan) }) == nil)
        // Every other film has no paper and no camera for it.
        #expect(TripFlight(stops: Self.trips[trip], home: nil).paperCamera == nil)
        #expect(TripFlight(stops: Self.trips[trip], home: nil, calm: true, opening: .signature).paperCamera == nil)
    }

    @Test("Each point of the paper knows its place on the film's route, so the app draws it where the map draws its own line",
          arguments: trips.indices)
    func paperKnowsItsSpots(trip: Int) throws {
        let flight = Self.film(Self.trips[trip])
        let paper = try #require(flight.paperRoute)
        #expect(paper.spots.count == paper.points.count)
        for (spot, place) in zip(paper.spots, paper.coordinates) {
            try #require(flight.route.legs.indices.contains(spot.leg))
            #expect(flight.route.legs[spot.leg].point(along: spot.along) == place)
        }
        // The first stop at the start of the first leg, every other at the end of the leg before it; in order, never back.
        for (stop, index) in paper.stops.enumerated() {
            #expect(paper.spots[index] == (stop == 0 ? FilmRun.Spot(leg: 0, along: 0) : FilmRun.Spot(leg: stop - 1, along: 1)))
        }
        for (a, b) in zip(paper.spots, paper.spots.dropFirst()) {
            #expect(b.leg > a.leg || (b.leg == a.leg && b.along > a.along))
        }
        // Placed where the map draws it (Mac run 47172980121: its markers 6.4 points lower), the route keeps them.
        let placed = try #require(paper.placed(paper.points.map { FilmPaperRoute.Point(x: $0.x + 0.4, y: $0.y + 6.4) }))
        #expect(placed.spots == paper.spots)
        #expect(abs(placed.farthest(from: paper) - hypot(0.4, 6.4)) < 1e-9)
        #expect(paper.farthest(from: FilmPaperRoute(points: [], stops: [])) == .infinity)
    }

    @Test("Placed on the map once the light has begun, the paper's line glides there in 0.3 s, never jumps; the first shows at once")
    func paperLineGlides() throws {
        let lens = try #require(Self.film().paperRoute)
        let map = try #require(lens.placed(lens.points.map { FilmPaperRoute.Point(x: $0.x + 0.4, y: $0.y + 6.4) }))
        var glide = FilmPaperGlide()
        #expect(glide.route(to: lens, now: 10) == lens)
        #expect(glide.route(to: lens, now: 10.5) == lens)
        // The map's route comes: from where the line is, at most a point a frame (60 frames a second), there after 0.3 s.
        var last = lens
        var largest = 0.0
        for frame in 0...30 {
            let shown = glide.route(to: map, now: 11 + Double(frame) / 60)
            largest = max(largest, shown.farthest(from: last))
            last = shown
        }
        #expect(last == map && largest < 1)
        // Halfway through the glide, halfway there; a new route then goes on from there, never back to the start.
        var again = FilmPaperGlide()
        _ = again.route(to: lens, now: 0)
        _ = again.route(to: map, now: 1)
        let middle = again.route(to: map, now: 1 + FilmPaperGlide.seconds / 2)
        #expect(abs(middle.farthest(from: lens) - map.farthest(from: lens) / 2) < 1e-9)
        let other = try #require(lens.placed(lens.points.map { FilmPaperRoute.Point(x: $0.x - 2, y: $0.y + 8) }))
        #expect(again.route(to: other, now: 1 + FilmPaperGlide.seconds / 2) == middle)
        #expect(again.route(to: other, now: 1 + FilmPaperGlide.seconds) != other)
        #expect(again.route(to: other, now: 1 + FilmPaperGlide.seconds * 2) == other)
        // Blended: the points on the way, the stops, places and spots of the route it goes to.
        let half = lens.blended(to: map, 0.5)
        #expect(half.stops == map.stops && half.coordinates == map.coordinates && half.spots == map.spots)
        #expect(lens.blended(to: map, 0) == lens && lens.blended(to: map, 1) == map)
        #expect(lens.blended(to: FilmPaperRoute(points: [], stops: []), 0.5).points.isEmpty)
    }

    @Test("The paper's line goes where the map draws the route once two frames agree, and follows when two frames find it elsewhere")
    func paperLineFollowsTheMap() throws {
        let lens = try #require(Self.film().paperRoute)
        func moved(_ x: Double, _ y: Double) throws -> FilmPaperRoute {
            try #require(lens.placed(lens.points.map { FilmPaperRoute.Point(x: $0.x + x, y: $0.y + y) }))
        }
        var follow = FilmPaperFollow()
        // One frame is not enough; the next must find the same (within half a point).
        follow.find(lens)
        #expect(follow.route == nil)
        let near = try moved(0.3, 0.2)
        follow.find(near)
        #expect(follow.route == near)
        // Mac run 47196972110: the map then drew its places 6.7 points lower. One frame there is not enough either.
        let lower = try moved(0, 6.7)
        follow.find(lower)
        #expect(follow.route == near)
        follow.find(lower)
        #expect(follow.route == lower)
        // A frame that cannot say (not under the paper's camera, a marker missing) forgets the frame before.
        let other = try moved(-3, 2)
        follow.find(other)
        follow.find(nil)
        follow.find(other)
        #expect(follow.route == lower)
        follow.find(other)
        #expect(follow.route == other)
        // A single frame off and back changes nothing, nor a drift within half a point.
        follow.find(lower)
        follow.find(other)
        #expect(follow.route == other)
        let drift = try moved(-3, 2.4)
        follow.find(drift)
        follow.find(drift)
        #expect(follow.route == other)
    }

    @Test("The places count from 1 up to the last stop exactly as the light reaches each, never back")
    func placesCountUp() throws {
        let flight = Self.film()
        var last = 1
        for t in stride(from: Self.at(TripFlight.drawFrom), through: Self.at(TripFlight.drawUntil), by: 1.0 / 60) {
            let frame = try #require(flight.openingFrame(at: t))
            #expect(frame.reached >= last, "the count goes back at \(t) s")
            last = frame.reached
        }
        #expect(last == Self.tuscany.count)
        let paper = try #require(flight.paperRoute)
        #expect(paper.reached(0) == 1 && paper.drawn(0) == [paper.points[0]])
        for (count, index) in paper.stops.enumerated().dropFirst() {
            let share = paper.lengths[index] / paper.total
            #expect(paper.reached(share) == count + 1 && paper.reached(share - 0.001) == count)
            let tip = try #require(paper.drawn(share).last)
            #expect(hypot(tip.x - paper.points[index].x, tip.y - paper.points[index].y) < 1e-6)
        }
        // The light's point runs along the line at the drawn share of its length.
        let points = paper.drawn(0.37)
        let length = zip(points, points.dropFirst()).reduce(0.0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
        #expect(abs(length - 0.37 * paper.total) < 1e-6)
    }

    @Test("Then the camera sinks to the first stop in Fable's 2 s, tilting to the landing's tilt, and lands as everywhere",
          arguments: trips.indices)
    func sinksToTheFirstStop(trip: Int) throws {
        let stops = Self.trips[trip]
        let flight = Self.film(stops)
        let descent = try #require(flight.openingDescent)
        let seconds = descent.upperBound - descent.lowerBound
        // Tuscany in Fable's 2.0 s; much wider trips at the same pace from higher up, at most as long as the old glide in.
        #expect(trip == 0 ? abs(seconds - TripFlight.descentSeconds) < 0.01 : seconds >= TripFlight.descentSeconds - 1e-9)
        #expect(seconds <= TripFlight.approachSeconds + 1e-9)
        var before = flight.camera(at: descent.lowerBound)
        var fastest = 0.0
        for t in stride(from: descent.lowerBound + 1.0 / 60, through: descent.upperBound, by: 1.0 / 60) {
            let camera = flight.camera(at: t)
            #expect(camera.distance <= before.distance + 1e-6 && camera.pitch >= before.pitch - 1e-6, "back up at \(t) s")
            let view = camera.distance * FilmLens.extentPerDistance
            #expect(GeoMath.distance(before.center, camera.center) < 0.05 * view, "the picture jumps at \(t) s")
            #expect(abs(FilmCamera.turn(from: before.heading, to: camera.heading)) * 60 <= 8, "turns fast at \(t) s")
            #expect(camera.pitch <= FilmLens.maximumPitch(at: camera.distance) - 1)
            fastest = max(fastest, abs(log(camera.distance / before.distance)) * 60)
            before = camera
        }
        // Fable's 2 s from 393 km over Tuscany: the zoom at its fastest is about twice the flights' (`calmCamera`), the
        // same for every trip; the recording shows whether Apple's map keeps up.
        #expect(fastest <= 4.2, "zooms \(fastest) a second")
        let landed = flight.camera(at: descent.upperBound)
        #expect(abs(landed.distance - TripFlight.landingDistance) < 1 && abs(landed.pitch - TripFlight.landingPitch) < 0.5)
        #expect(GeoMath.distance(landed.center, stops[0].coordinate) < 1)
        // It lands still coming closer (M4) and goes on turning off the way, towards where the trip goes on.
        #expect(flight.camera(at: descent.upperBound + 0.2).distance < landed.distance)
        #expect(flight.camera(at: descent.upperBound + 0.2).heading != landed.heading)
    }

    @Test("Under the paper the map has the whole route and every dot; they fade as the camera sinks, then each leg grows as before")
    func lineFadesThenGrows() throws {
        let flight = Self.film()
        let descent = try #require(flight.openingDescent)
        for t in [flight.start, Self.at(4.3), descent.lowerBound] {
            let frame = flight.frame(at: t)
            #expect(frame.lineTips.allSatisfy { $0 == 1 } && frame.lineOpacities.allSatisfy { $0 == 1 } && frame.pen == nil)
            #expect(frame.markers.allSatisfy { $0.kind == .dot && $0.opacity == 1 })
        }
        let middle = flight.frame(at: (descent.lowerBound + descent.upperBound) / 2)
        #expect(middle.lineOpacities.allSatisfy { abs($0 - 0.5) < 1e-6 } && middle.markers[0].opacity == 1)
        #expect(middle.markers.dropFirst().allSatisfy { abs($0.opacity - 0.5) < 1e-6 })
        let landed = flight.frame(at: descent.upperBound)
        #expect(landed.lineTips.allSatisfy { $0 == 0 } && landed.markers[0].opacity == 1)
        #expect(landed.markers.dropFirst().allSatisfy { $0.opacity == 0 })
        // From the landing on, every leg grows with its flight exactly as in the film without beginning A (Fable's idea 1).
        for (t, frame) in TripFlightTests.frames(flight) where t >= descent.upperBound {
            for (index, line) in flight.lines.enumerated() {
                let state = line.state(at: t)
                #expect(frame.lineTips[index] == state.tip && frame.lineOpacities[index] == state.opacity, "leg \(index) at \(t) s")
            }
        }
    }

    @Test("The map shows once the paper begins to go, and while it shows the camera never jumps, also in two beats",
          arguments: [PhotoBloom.build58, .twoBeats])
    func mapShowsAfterThePaper(bloom: PhotoBloom) {
        let flight = Self.film(bloom: bloom)
        var previous: FilmCamera?
        for (t, frame) in TripFlightTests.frames(flight) {
            if t <= 0 { #expect(!frame.mapShows, "the map shows under the paper at \(t) s") }
            guard frame.mapShows else { previous = nil; continue }
            if let before = previous {
                let view = frame.camera.distance * FilmLens.extentPerDistance
                #expect(GeoMath.distance(before.center, frame.camera.center) < 0.05 * view, "the picture jumps at \(t) s")
                #expect(abs(FilmCamera.turn(from: before.heading, to: frame.camera.heading)) * 60 <= 8, "turns fast at \(t) s")
            }
            previous = frame.camera
        }
        #expect(flight.frame(at: 0.6).mapShows)
    }

    @Test("Under the paper the hidden map visits the descent's views, last the view over the whole route")
    func hiddenMapVisitsTheDescent() throws {
        let flight = Self.film()
        let window = try #require(flight.preloads.first)
        #expect(window.start == flight.start && window.reveal == 0 && flight.reveals.first == 0)
        #expect(window.views.count >= 3 && window.views.last == flight.camera(at: flight.start))
        #expect(window.views.contains { $0.distance < 20_000 }, "nothing near the first stop")
    }

    @Test("Beginning A starts at the first stop, never at home; with Reduce Motion the film keeps the title card")
    func titleCardStaysElsewhere() {
        let signature = Self.film()
        #expect(signature.home == nil && signature.route.legs.count == Self.tuscany.count - 1)
        let titled = TripFlight(stops: Self.tuscany, home: TripFlightTests.home)
        #expect(titled.home != nil && titled.opening == .titleCard && titled.paperRoute == nil && titled.drawingWindow == nil)
        #expect(titled.frame(at: titled.start).opening == nil && titled.frame(at: titled.start).cover == 1)
        #expect(abs(titled.start + TripFlight.coverSeconds) < 1e-9 && titled.openingDescent == nil)
        // Fable's calm beginning C is not built: Reduce Motion keeps the title card.
        let calm = TripFlight(stops: Self.tuscany, home: nil, calm: true, opening: .signature)
        #expect(calm.opening == .titleCard && calm.paperRoute == nil && calm.openingDescent == nil && calm.drawingWindow == nil)
        #expect(calm.frame(at: calm.start).opening == nil && calm.frame(at: calm.start).cover == 1)
        #expect(TripFlight(stops: [], home: nil, opening: .signature).opening == .titleCard)
    }

    @Test("Still loading, the light draws at half pace (Fable: „Die Linie ist die Ladeanzeige“), never with a jolt")
    func drawsSlowerWhileLoading() throws {
        let flight = Self.film()
        let window = try #require(flight.drawingWindow)
        #expect(abs(window.lowerBound - Self.at(0.3)) < 1e-9 && abs(window.upperBound - Self.at(2.3)) < 1e-9)
        // The map loaded at once: Fable's 2 s.
        var quick = FilmTimeline(flight)
        let fast = FilmTimelineTests.run(&quick, from: 10, seconds: 6)
        #expect(abs(Self.seconds(in: window, fast) - 2) < 0.05)
        // The map still loading: up to twice as long, at half pace, easing in and out of it.
        var slow = FilmTimeline(flight)
        let shown = FilmTimelineTests.run(&slow, from: 10, seconds: 9) { now in now >= 16 }
        #expect(Self.seconds(in: window, shown) > 3.7)
        // Frame by frame the film's step changes by at most what easing over `paceEase` allows (up to the reveal at 0).
        let before = shown.filter { $0.time < -0.5 }
        let steps = zip(before, before.dropFirst()).map { $1.time - $0.time }
        let change = (1.0 / 60) / FilmTimeline.paceEase * (1 - FilmTimeline.slowPace) / 60
        for (a, b) in zip(steps, steps.dropFirst()) where a > 0 && b > 0 {
            #expect(abs(b - a) <= change + 1e-9, "the pace jumps by \(abs(b - a)) in a frame")
        }
        #expect(steps.contains { abs($0 - FilmTimeline.slowPace / 60) < 1e-9 }, "never at half pace")
        // After the drawing the film runs at its own pace again, before the name comes.
        let named = try #require(shown.first { $0.time >= Self.at(2.3 + 0.4) })
        let next = try #require(shown.first { $0.now > named.now + 1e-6 })
        #expect(abs((next.time - named.time) * 60 - 1) < 1e-6)
        // Every other film keeps the screen's pace there.
        var titled = FilmTimeline(TripFlight(stops: Self.tuscany, home: nil))
        _ = FilmTimelineTests.run(&titled, from: 10, seconds: 2) { _ in false }
        #expect(titled.pace == 1 && titled.slowWindow == nil)
    }

    /// How long the film took on the screen's clock to pass `window`.
    static func seconds(in window: ClosedRange<Double>, _ shown: [(now: Double, time: Double)]) -> Double {
        guard let from = shown.first(where: { $0.time >= window.lowerBound }),
              let to = shown.first(where: { $0.time >= window.upperBound }) else { return 0 }
        return to.now - from.now
    }

    @Test("The personal line's number: the most photos of one day, only on a trip of more than one day with ten that day")
    func busiestDay() {
        func facts(_ points: [(GeoCoordinate, Int)], extra: [Int: Int] = [:]) -> FilmFacts {
            let geometry = PlaybackFixture.geometry(points, extraPhotos: extra)
            let trip = MapTrip(geometry: geometry, title: "Toskana", stats: TripStats(metersOnSite: 0, metersTraveled: 0, metersFromHome: nil),
                               home: nil)
            return FilmFacts(trip: trip, film: TripFilm(geometry: geometry))
        }
        let three = [(TripFilmTests.florenz, 0), (TripFilmTests.siena, 1), (TripFilmTests.pisa, 2)]
        #expect(facts(three, extra: [1: 77]).busiestDay == 87)
        #expect(facts(three).busiestDay == 10)
        #expect(facts([(TripFilmTests.florenz, 0), (TripFilmTests.siena, 0)], extra: [0: 60]).busiestDay == nil, "one day")
        #expect(facts([(TripFilmTests.florenz, 0), (TripFilmTests.siena, 1)], extra: [0: -6, 1: -5]).busiestDay == nil, "4 and 5 photos")
        #expect(FilmFacts(days: 9, places: 6, photos: 312).busiestDay == nil)
    }
}

/// The blind check of beginning A („Sichtbares Rutschen auf dem Papier“) and Mac run 47227838491: placed on the map
/// while the paper still stands whole, the paper's line glides there slowly enough not to be seen moving.
@Suite("Trip flight: beginning A's line while the paper stands")
struct TripFlightPaperGlideTests {
    @Test("While the paper stands whole, the line glides in 1.5 s, at most a tenth of a point a frame, and keeps that pace")
    func paperLineGlidesSlowly() throws {
        let lens = try #require(TripFlightOpeningTests.film().paperRoute)
        let map = try #require(lens.placed(lens.points.map { FilmPaperRoute.Point(x: $0.x + 0.4, y: $0.y + 6.4) }))
        // While the paper stands whole, the same glide takes `standing` seconds: half way at half that time, there after it.
        var slow = FilmPaperGlide()
        _ = slow.route(to: lens, now: 0, slowly: true)
        _ = slow.route(to: map, now: 1, slowly: true)
        let slowMiddle = slow.route(to: map, now: 1 + FilmPaperGlide.standing / 2, slowly: true)
        #expect(abs(slowMiddle.farthest(from: lens) - map.farthest(from: lens) / 2) < 1e-9)
        #expect(slow.route(to: map, now: 1 + FilmPaperGlide.standing - 0.01) != map && slow.route(to: map, now: 1 + FilmPaperGlide.standing) == map)
        // At 60 frames a second, 6.4 points take more than a second: never more than a tenth of a point a frame.
        var crawl = FilmPaperGlide(), before = lens, step = 0.0
        _ = crawl.route(to: lens, now: 0, slowly: true)
        for frame in 0...Int(FilmPaperGlide.standing * 60) {
            let shown = crawl.route(to: map, now: 1 + Double(frame) / 60, slowly: true)
            step = max(step, shown.farthest(from: before))
            before = shown
        }
        #expect(before == map && step < 0.15)
        // A glide begun slowly stays slow as the paper begins to go: no jump when the paper starts to fade.
        var carried = FilmPaperGlide()
        _ = carried.route(to: lens, now: 0, slowly: true)
        _ = carried.route(to: map, now: 1, slowly: true)
        #expect(carried.route(to: map, now: 1 + FilmPaperGlide.standing / 2, slowly: false) == slowMiddle)
    }
}
