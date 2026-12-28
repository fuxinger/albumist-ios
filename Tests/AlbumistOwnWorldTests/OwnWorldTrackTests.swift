import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap
@testable import AlbumistOwnWorld

/// The camera the page of the own world gets, and its clock (A244).
struct OwnWorldTrackTests {
    static let lens = FilmLens(width: 402, height: 874, below: 14)

    static func flight(_ lens: FilmLens = lens) -> TripFlight {
        let direction = OwnWorldTrip.sample.direction
        return TripFlight(stops: OwnWorldTrip.sample.stops, home: nil, lens: lens, bloom: FilmDirection.bloom, opening: .album, ending: .album,
                          legLines: true, highlight: direction.highlight, lineupPhotos: true, ride: true, passing: direction.passing, combined: true,
                          beginning: FilmDirection.beginning, edition: .journey)
    }

    /// The film's own camera in every picture, as `FilmPlayback` gives it while the photos fan out over the map.
    static func played(_ flight: TripFlight, fans: Set<Int>) -> [(time: Double, camera: FilmCamera)] {
        var playback = FilmPlayback(flight), now = 0.0, shown: [(Double, FilmCamera)] = []
        while !playback.isFinished, now < 300 {
            let photo = flight.frame(at: playback.time).photo?.stop, open = photo.flatMap { fans.contains($0) ? $0 : nil }
            let frame = playback.frame(at: now, drawn: false, openAt: open, ownGround: .shows)
            if playback.time > flight.start { shown.append((playback.time, frame.camera)) }
            now += 1.0 / 60
        }
        return shown
    }

    @Test(arguments: [Set<Int>(), [0, 1, 2, 3], [1], [0, 3]])
    func thePageHasTheFilmsCameraInEveryPicture(_ fans: Set<Int>) {
        let flight = Self.flight(), track = OwnWorldTrack(flight, fans: fans), played = Self.played(flight, fans: fans), lens = Self.lens.apple
        #expect(played.count > 1_500)
        #expect(track.start == flight.start && abs(track.end - flight.duration) < 1.0 / 60)
        var worst = 0.0, cuts = 0
        for (time, camera) in played {
            let page = track.view(at: time).camera
            for corner in [(40.0, 700.0), (360.0, 700.0), (201.0, 420.0)] {
                guard let place = lens.ground(x: corner.0, y: corner.1, camera: camera), let at = lens.project(place, height: camera.aim, camera: page)
                else { continue }
                let off = hypot(at.x - corner.0, at.y - corner.1)
                // Between two rows with a cut the page would show neither side; the film cuts only where nothing shows of the map.
                if off > 20, !flight.frame(at: time).mapShows { cuts += 1 } else { worst = max(worst, off) }
            }
        }
        #expect(worst < 0.6 && cuts < 12, "\(worst) points, \(cuts) in cuts")
    }

    /// The landscape brings its trip with its roads (its third edition, 28.12.2026): the light runs along them, once round a bay that only
    /// the point it passes makes plausible, and that point is no place of the trip.
    @Test func theLightRunsOnTheLandscapesRoads() throws {
        func way(_ from: [Double], _ to: [Double], aside: Double) -> [[Double]] {
            (0...200).map { step in
                let along = Double(step) / 200, off = aside * sin(along * .pi)
                return [from[0] + (to[0] - from[0]) * along + off, from[1] + (to[1] - from[1]) * along + off / 3]
            }
        }
        var trip = OwnWorldTrip.sample
        trip.places[3].at = [-16.553, -151.736]
        let places = trip.places.map(\.at)
        trip.ways = [way(places[0], places[1], aside: 0.032), way(places[1], places[2], aside: 0.004), way(places[2], places[3], aside: 0.001)]
        trip.past = [[[-16.472, -151.732]], [], []]
        #expect(trip.isRight)
        let direction = trip.direction, roads = try #require(trip.roads)
        let flight = TripFlight(stops: trip.stops, home: nil, lens: Self.lens, bloom: FilmDirection.bloom, opening: .album, ending: .album,
                                legLines: true, highlight: direction.highlight, lineupPhotos: true, ride: true, passing: direction.passing,
                                combined: true, beginning: FilmDirection.beginning, vias: trip.vias, places: trip.vias.map { _ in [] }, roads: roads,
                                edition: .journey)
        #expect(flight.route.legs.allSatisfy { $0.road != nil && $0.placeShares.isEmpty })
        for (leg, road) in zip(flight.route.legs, roads) {
            #expect(road.allSatisfy { point in (0...400).contains { GeoMath.distance(leg.point(along: Double($0) / 400), point) < 30 } })
        }
        let heights = FilmWorldGround.places(flight).map { 100 + $0.latitude }
        #expect(heights.count < 6_500 && FilmWorldGround(flight, heights: heights) != nil)
        #expect(trip.facts.kilometers == Int((flight.route.legs.reduce(0) { $0 + $1.length } / 1_000).rounded()) && trip.facts.places == 4)
        // Without the point it passes the way round the bay is too long to be believed.
        let doubted = FilmRoute(trip.stops.map(\.coordinate), roads: roads)
        #expect(doubted.legs[0].road == nil && doubted.legs[1].road != nil)
    }

    @Test func theRowsAreTheFilms() {
        let flight = Self.flight(), track = OwnWorldTrack(flight, fans: []), values = track.values
        #expect(values.count == Int(((flight.duration - flight.start) * 60).rounded(.up)) + 1 && values.allSatisfy { $0.count == 6 })
        let camera = flight.camera(at: flight.start + 10)
        #expect(abs(values[600][0] - camera.center.latitude) < 1e-7 && abs(values[600][3] - camera.distance) < 0.01)
        // The heading runs on instead of jumping from 359 to 1: the page goes straight between two rows.
        #expect(zip(values, values.dropFirst()).allSatisfy { abs($0[5] - $1[5]) <= 180 })
    }

    @Test func theWideViewIsThePagesOwn() throws {
        let flight = Self.flight()
        var track = OwnWorldTrack(flight, fans: [])
        let wide = track.values.map { [$0[0], $0[1], $0[2], $0[3] * 0.6, min($0[4] + 5, 89), $0[5], 52] }, untouched = track
        var broken = wide, narrow = wide
        broken[7][3] = .nan
        narrow[7][6] = 0
        for wrong in [[], Array(wide.dropLast()), track.values, broken, narrow] {
            let isTaken = track.take(wrong)
            #expect(!isTaken && track == untouched && track.view(at: 3).field == nil)
        }
        let isTaken = track.take(wide)
        #expect(isTaken)
        let view = track.view(at: 10)
        #expect(view.field == 52 && abs(view.camera.distance - flight.camera(at: 10).distance * 0.6) < 1)
    }

    @Test func beforeAndAfterItStands() {
        let flight = Self.flight(), track = OwnWorldTrack(flight, fans: [])
        #expect(track.view(at: -1_000).camera == track.view(at: flight.start).camera)
        #expect(track.view(at: 1_000).camera == track.view(at: track.end).camera)
    }

    // MARK: The clock

    /// What the page shows after `orders`, `now` seconds of the screen's clock.
    static func page(_ order: OwnWorldClock.Order?, at now: Double) -> Double? {
        switch order {
        case .halt(let time): time
        case .play(let time, let since, let pace): time + (now - since) * pace
        case nil: nil
        }
    }

    @Test func aSmoothFilmNeedsOneOrder() {
        var clock = OwnWorldClock(), orders: [OwnWorldClock.Order] = []
        for frame in 0..<600 {
            let now = 100 + Double(frame) / 60
            if let order = clock.order(time: Double(frame) / 60, now: now, isRunning: true, pace: 1) { orders.append(order) }
        }
        #expect(orders == [.play(time: 0, now: 100, pace: 1)] && clock.corrections == 0)
        #expect(clock.time(at: 105) == 5)
    }

    /// Paused, held at a title, hurried on, after a hitch: whatever the film does, the page is never off by more than half a picture.
    @Test func thePageStaysWithTheFilm() {
        var clock = OwnWorldClock(), timeline = FilmTimeline(start: 0, end: 60, reveals: [8]), last: OwnWorldClock.Order?
        var now = 50.0, worst = 0.0, sent = 0
        for frame in 0..<3_000 {
            now += frame % 211 == 0 ? 0.13 : 1.0 / 60
            if frame == 400 { timeline.pause() }
            if frame == 520 { timeline.resume() }
            let time = timeline.advance(to: now, mapDrawn: frame > 900)
            if let order = clock.order(time: time, now: now, isRunning: timeline.isRunning, pace: timeline.rate) {
                last = order
                sent += 1
            }
            if let shown = Self.page(last, at: now) { worst = max(worst, abs(shown - time)) }
            #expect(clock.time(at: now) == Self.page(last, at: now))
        }
        #expect(worst <= OwnWorldClock.tolerance + 1e-9, "\(worst)")
        #expect(sent < 40, "\(sent)")
        #expect(clock.corrections > 5 && clock.farthest > 0.05)
    }

    @Test func aNewPageIsToldAgain() {
        var clock = OwnWorldClock()
        let orders = [1.0, 2].map { clock.order(time: 3, now: $0, isRunning: false, pace: 1) }
        #expect(orders == [.halt(3), nil])
        clock.forget()
        #expect(clock.time(at: 2) == nil)
        let again = clock.order(time: 3, now: 3, isRunning: false, pace: 1)
        #expect(again == .halt(3))
        #expect(OwnWorldWord.order(.halt(3.5), clock: 0) == "window.welt.halt(3.5)")
        #expect(OwnWorldWord.order(.play(time: 1, now: 2, pace: 1), clock: 1_000) == "window.welt.spiele({t:1.0,uhr:3000.0,tempo:1.0})")
    }
}
