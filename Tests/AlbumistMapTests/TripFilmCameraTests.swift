import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// The camera that travels with the film (Fuchs 30.11.2026, "Ja, alles für 1.0"): Fuchs' iPhone
/// showed a still camera, and at one trip the route went out of view. Test gap: nothing said
/// where the camera is while the line is drawn.
@Suite("Trip film camera")
struct TripFilmCameraTests {
    typealias Fixture = PlaybackFixture
    static let film = TripFilmTests.film([TripFilmTests.florenz, TripFilmTests.sanGimignano, TripFilmTests.siena,
                                          Fixture.at(41.9028, 12.4964)])

    @Test("It flies to the first station, then to each station on its leg, and ends on the overview")
    func movesInOrder() throws {
        let camera = TripFilmCamera(film: Self.film)
        let first = try #require(camera.moves.first)
        #expect(first.start == 0 && first.duration == TripFilm.flyInSeconds)
        #expect(first.target.center == Self.film.stations[0].coordinate)
        #expect(first.target.coveredShare == TripFilmCamera.Cover.photo.share)
        // One after another, never two at once.
        for (a, b) in zip(camera.moves, camera.moves.dropFirst()) { #expect(a.end <= b.start + 1e-9) }
        // Each station is the target of the move that ends when the dot arrives there.
        for (i, times) in Self.film.timeline.enumerated() {
            let arriving = camera.moves.last { abs($0.end - times.arrival) < 1e-9 }
            #expect(arriving?.target.center == Self.film.stations[i].coordinate, "station \(i)")
        }
        let last = try #require(camera.moves.last)
        #expect(last.start == Self.film.duration)
        #expect(last.target.center == Self.film.center && last.target.widthMeters == Self.film.viewWidthMeters)
        #expect(last.target.coveredShare == TripFilmCamera.Cover.endCard.share)
    }

    @Test("A long leg zooms out on the way so both ends show; a short one goes straight")
    func longLegsZoomOut() {
        let camera = TripFilmCamera(film: Self.film)
        // Siena to Rom (190 km) is wider than a station's view: out on the way.
        let toRome = Self.film.timeline[3]
        let wide = camera.camera(at: (toRome.legStart + toRome.arrival) / 2)
        let siena = Self.film.stations[2].coordinate, rome = Self.film.stations[3].coordinate
        #expect(wide.widthMeters >= GeoMath.distance(siena, rome))
        #expect(wide.coveredShare < TripFilmCamera.Cover.photo.share)
        // San Gimignano to Siena (30 km) fits a station's view: no zoom out.
        let short = Self.film.timeline[2]
        #expect(camera.moves.filter { $0.start >= short.legStart - 1e-9 && $0.end <= short.arrival + 1e-9 }.count == 1)
    }

    @Test("The camera never jumps: from frame to frame it moves a little")
    func noJumps() {
        let camera = TripFilmCamera(film: Self.film)
        let end = Self.film.duration + TripFilmCamera.finishSeconds
        var before = camera.camera(at: 0)
        #expect(before.center == Self.film.center)
        for step in 1...3_000 {
            let now = camera.camera(at: end * Double(step) / 3_000)
            #expect(GeoMath.distance(before.center, now.center) < 3_000)
            #expect(abs(now.widthMeters - before.widthMeters) < 3_000)
            before = now
        }
        #expect(before.center == Self.film.center)
    }

    @Test("A station is seen close, never closer than a town and its surroundings")
    func closeButNotTooClose() {
        for station in Self.film.stations {
            #expect(TripFilmCamera.view(of: station, film: Self.film).widthMeters >= TripFilmCamera.closestViewMeters)
        }
    }

    @Test("The station shows which day of the trip it is")
    func dayNumber() {
        let geometry = Fixture.geometry([(TripFilmTests.florenz, 0), (TripFilmTests.sanGimignano, 1), (TripFilmTests.siena, 1),
                                         (Fixture.at(41.9028, 12.4964), 2)])
        let film = TripFilm(geometry: geometry)
        #expect(film.stations.map { $0.dayNumber(in: geometry) } == [1, 2, 2, 3])
    }

    /// Second review 30.11.2026, S1: the film's clock stopped at the end card before the camera's
    /// last move, and the driver took that for a pause.
    @Test("The camera's steps: a move once, a pause holds, going on moves again, the end is after the last move")
    func steps() {
        let camera = TripFilmCamera(film: Self.film)
        guard case .animate(0, _, let seconds) = camera.step(at: 0, running: true, wasRunning: true, applied: nil) else {
            Issue.record("the first move starts at once")
            return
        }
        #expect(abs(seconds - TripFilm.flyInSeconds) < 1e-9)
        #expect(camera.step(at: 0.5, running: true, wasRunning: true, applied: 0) == .keep)
        #expect(camera.step(at: 0.5, running: false, wasRunning: true, applied: 0) == .hold(camera.camera(at: 0.5)))
        #expect(camera.step(at: 0.5, running: false, wasRunning: false, applied: nil) == .keep)
        if case .animate(0, _, let rest) = camera.step(at: 0.5, running: true, wasRunning: false, applied: nil) {
            #expect(abs(rest - (TripFilm.flyInSeconds - 0.5)) < 1e-9)
        } else {
            Issue.record("going on starts the move again for the time it has left")
        }
        #expect(camera.end == Self.film.duration + TripFilmCamera.finishSeconds)
        if case .animate(let index, let view, _) = camera.step(at: Self.film.duration + 0.3, running: true, wasRunning: true, applied: nil) {
            #expect(index == camera.moves.count - 1)
            #expect(view.center == Self.film.center)
        } else {
            Issue.record("the zoom out over the end card runs")
        }
        #expect(camera.step(at: camera.end, running: true, wasRunning: true, applied: camera.moves.count - 1) == .finished)
    }

    /// S2: a long trip kept its 60 s by 0.6 s legs; now stations merge and no leg or photo is hurried.
    @Test("A long road trip has at most 14 stations, and every leg and photo keeps its time")
    func calmOnLongTrips() {
        let start = Fixture.at(60, 5)
        for count in [30, 120] {
            let film = TripFilmTests.film((0..<count).map { TripFilmTests.east(of: start, km: Double($0) * 50) })
            #expect(film.stations.count <= TripFilm.maximumStations, "\(count) places")
            for (i, times) in film.timeline.enumerated() where i > 0 {
                #expect(times.arrival - times.legStart >= TripFilm.shortestScaledLegSeconds - 1e-9)
            }
            for times in film.timeline { #expect(times.end - times.arrival >= TripFilm.shortestScaledHoldSeconds - 1e-9) }
            for move in TripFilmCamera(film: film).moves { #expect(move.duration >= 0.7, "\(count) places") }
        }
    }

    /// M1: across the date line the camera went round half the Earth.
    @Test("Across the date line the camera takes the short way")
    func dateLine() {
        let fiji = Fixture.at(-17.7, 179.9), samoa = Fixture.at(-13.8, -172.0), tonga = Fixture.at(-21.1, -175.2)
        let film = TripFilmTests.film([fiji, samoa, tonga])
        let camera = TripFilmCamera(film: film)
        for move in camera.moves { #expect(abs(move.target.center.longitude) > 160, "\(move.target.center)") }
        let end = camera.end
        for step in 0...400 {
            let view = camera.camera(at: end * Double(step) / 400)
            #expect(abs(view.center.longitude) > 160, "\(view.center)")
        }
    }

    /// M2: a pause right after leaving a station jumped by a fifth of the screen.
    @Test("The covered share changes smoothly too")
    func coverSmooth() {
        let camera = TripFilmCamera(film: Self.film, startCoveredShare: 0.4)
        #expect(camera.camera(at: 0).coveredShare == 0.4)
        var before = camera.camera(at: 0).coveredShare
        for step in 1...3_000 {
            let now = camera.camera(at: camera.end * Double(step) / 3_000).coveredShare
            #expect(abs(now - before) < 0.02)
            before = now
        }
    }

    /// K1: a 40 km leg zoomed out by 4 km and stopped half way.
    @Test("A leg zooms out only when it is much longer than a station's view")
    func zoomOutOnlyWhenWorthIt() {
        let a = Fixture.at(47, 11)
        let film = TripFilmTests.film([a, TripFilmTests.east(of: a, km: 40), TripFilmTests.east(of: a, km: 300)])
        let camera = TripFilmCamera(film: film)
        let moves = { (leg: Int) in camera.moves.filter { $0.start >= film.timeline[leg].legStart - 1e-9 && $0.end <= film.timeline[leg].arrival + 1e-9 } }
        #expect(moves(1).count == 1)
        #expect(moves(2).count == 2)
    }

    /// M6: a city trip across districts named alike was "Berlin · Berlin · Berlin".
    @Test("Stations one after another with the same name are one")
    func sameNameIsOneStation() {
        let mitte = Fixture.at(52.52, 13.405), spandau = Fixture.at(52.535, 13.20), koepenick = Fixture.at(52.445, 13.575)
        var geometry = Fixture.geometry([(mitte, 0), (spandau, 1), (koepenick, 2)])
        for i in geometry.places.indices { geometry.places[i].name = "Berlin" }
        let film = TripFilm(geometry: geometry)
        #expect(film.stations.count == 1)
        #expect(film.kind == .photoStory)
        geometry.places[1].name = "Spandau"
        #expect(TripFilm(geometry: geometry).stations.count == 3)
    }
}

@Suite("Trip film stations named alike and the still overview")
struct TripFilmStationNameTests {
    typealias Fixture = PlaybackFixture

    @Test("Places named after their region stay apart when they are far apart")
    func regionNamesKeepStations() {
        let a = Fixture.at(66.6, 19.8), b = TripFilmTests.east(of: Fixture.at(66.6, 19.8), km: 60)
        var geometry = Fixture.geometry([(a, 0), (b, 1), (TripFilmTests.east(of: a, km: 400), 2)])
        geometry.places[0].name = "Norrbotten"
        geometry.places[1].name = "Norrbotten"
        #expect(TripFilm(geometry: geometry).stations.count == 3)
    }

    @Test("With Reduce Motion every station lies between the title bar and the photo card")
    func stillOverviewFits() {
        let film = TripFilmTests.film((0..<10).map { Fixture.at(70 - Double($0) * 1.2, 20) })
        let view = TripFilmCamera(film: film).stillOverview
        // The screen as `WorldMapCamera.region` lays it out: height = width × aspect, the centre
        // in the middle of the part above the covered share.
        let height = view.widthMeters * TripFilmCamera.screenAspect
        let centreFromTop = (1 - view.coveredShare) / 2
        for station in film.stations {
            let north = (station.coordinate.latitude - view.center.latitude) * GeoMath.metersPerDegreeLatitude
            let fromTop = centreFromTop - north / height
            #expect(fromTop >= TripFilmCamera.titleShare - 1e-9, "\(station.coordinate)")
            #expect(fromTop <= 1 - TripFilmCamera.Cover.photo.share + 1e-9, "\(station.coordinate)")
        }
    }
}
