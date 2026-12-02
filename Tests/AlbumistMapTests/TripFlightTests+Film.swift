import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// The photos, the start and end, the calm version and the pieces of the film (`TripFlightTests` has the way).
extension TripFlightTests {
    // MARK: Photos

    @Test("No map shows without Apple's logo: the map is dark before the photo reaches the bottom (M5)")
    func mapDarkUnderThePhoto() throws {
        let flight = Self.film(30)
        var grown = 0
        for (t, frame) in Self.frames(flight) {
            guard let photo = frame.photo else { continue }
            if photo.growth >= TripFlight.growthAtLogo {
                grown += 1
                #expect(frame.mapDim >= 0.999, "map shows under a photo at its logo at \(t) s")
            }
        }
        #expect(grown > 3 * 60 * 4)
        // At 390 × 844 points the photo, growing from its place in the middle, reaches the logo band (60 points
        // above the bottom safe area) at 0.85 of its growth: 0.78 leaves room for smaller iPhones.
        let reaches = (844.0 / 2 - 34 - 28 - 6) / (844.0 / 2 - 6)
        #expect(TripFlight.growthAtLogo < reaches - 0.05)
    }

    @Test("The camera moves to another view only while the map is dark")
    func jumpsOnlyInTheDark() {
        let flight = Self.film(30)
        let frames = Self.frames(flight)
        for (a, b) in zip(frames, frames.dropFirst()) where Self.mapShows(a.frame) && Self.mapShows(b.frame) {
            let view = b.frame.camera.distance * FilmLens.extentPerDistance
            #expect(GeoMath.distance(a.frame.camera.center, b.frame.camera.center) < 0.05 * view, "jump at \(b.t) s")
            #expect(abs(FilmCamera.turn(from: a.frame.camera.heading, to: b.frame.camera.heading)) < 0.2, "turn at \(b.t) s")
        }
    }

    @Test("Each photo grows out of its place in 0.6 s, fills the screen 4.5 s while it comes 6 % closer, and goes back")
    func photoTiming() throws {
        let flight = Self.film(30)
        for (index, visit) in flight.visits.enumerated() {
            #expect(abs(visit.full - visit.open - 0.6) < 1e-9)
            #expect(abs(visit.shrink - visit.full - 4.5) < 1e-9)
            #expect(abs(visit.closed - visit.shrink - 0.8) < 1e-9)
            #expect(visit.open - visit.arrival < 0.2, "the photo opens right after the landing (no stop)")
            let middle = try #require(flight.frame(at: (visit.full + visit.shrink) / 2).photo)
            #expect(middle.stop == index && middle.growth == 1)
            #expect(abs(middle.scale - 1.03) < 0.005)
            #expect(try #require(flight.frame(at: visit.shrink - 0.01).photo).scale > 1.059)
            // The name comes with the photo and goes 0.3 s before it shrinks (K3).
            #expect(try #require(flight.frame(at: visit.full + 0.3).photo).caption > 0.9)
            #expect(try #require(flight.frame(at: visit.shrink).photo).caption == 0)
            #expect(flight.frame(at: visit.closed).photo == nil)
            // Its dot shows before, its round photo after.
            #expect(flight.frame(at: visit.open - 0.01).markers[index] == FilmMarker(kind: .dot, opacity: 1))
            #expect(flight.frame(at: visit.closed).markers[index] == FilmMarker(kind: .photo, opacity: 1))
        }
    }

    @Test("The camera lands without a stop: it still comes closer while the photo grows (M4)")
    func landsWithoutAStop() {
        let flight = Self.film(30)
        for visit in flight.visits {
            let a = flight.camera(at: visit.arrival), b = flight.camera(at: visit.arrival + 0.1), c = flight.camera(at: visit.arrival - 0.1)
            #expect(b.distance < a.distance && a.distance < c.distance)
            let before = log(c.distance / a.distance), after = log(a.distance / b.distance)
            #expect(after > before * 0.5 && after < before * 2, "the speed jumps at the landing")
        }
    }

    @Test("Before the map shows again the camera stands still for a second, so the app can wait until it is drawn")
    func revealsOnAStillMap() {
        let flight = Self.film(30)
        #expect(flight.reveals == [0] + flight.visits.map(\.shrink))
        for reveal in flight.reveals {
            #expect(flight.camera(at: reveal - 0.5) == flight.camera(at: reveal - 0.001))
            let frame = flight.frame(at: reveal)
            #expect(frame.cover >= 0.999 || frame.mapDim >= 0.999)
        }
    }

    // MARK: Start and end

    @Test("It starts high over home and the first stop, the line grows between them, then the camera goes down")
    func opening() throws {
        let flight = Self.film(30)
        #expect(flight.home == Self.home)
        let start = flight.frame(at: 0)
        #expect(start.cover == 1 && start.title == 0)
        #expect(flight.frame(at: 1).title == 1)
        #expect(flight.frame(at: 3.3).title == 0, "the title goes before the line is drawn through it (K2)")
        let opening = flight.camera(at: 1)
        #expect(opening.distance >= 1_400_000 && opening.pitch <= 10)
        #expect(flight.lens.shows(Self.home, camera: opening, margin: 0.1))
        #expect(flight.lens.shows(Self.dolomites, camera: opening, margin: 0.1))
        // The title stays clear of both: they lie below the top quarter of the screen.
        for point in [Self.home, Self.dolomites] { #expect(try #require(flight.lens.project(point, camera: opening)).y > 0.2 * flight.lens.height) }
        #expect(flight.frame(at: 1.3).lineTips[0] == 0)
        #expect(flight.frame(at: 3.3).lineTips[0] == 1)
        #expect(flight.camera(at: 3.5) == opening, "the camera waits until the line is there")
        #expect(start.house == 1)
    }

    @Test("It ends north up, the whole trip and home in the upper part, the end card below after the camera stood still (M2)")
    func ending() throws {
        for km in [2.0, 30, 300, 3_000] {
            let flight = Self.film(km)
            let end = flight.camera(at: flight.duration)
            #expect(end.heading == 0 && end.pitch <= 10)
            var points = flight.stops.map(\.coordinate)
            if let home = flight.home { points.append(home) }
            for point in points {
                let spot = try #require(flight.lens.project(point, camera: end))
                #expect(spot.y >= 0.09 * flight.lens.height && spot.y <= 0.59 * flight.lens.height, "\(km) km")
                #expect(spot.x >= 0.07 * flight.lens.width && spot.x <= 0.93 * flight.lens.width, "\(km) km")
            }
            let stopped = flight.duration - TripFlight.endCardFade - TripFlight.endCardDelay
            #expect(flight.camera(at: stopped) == end)
            #expect(flight.frame(at: stopped + 0.29).endCard == 0)
            #expect(flight.frame(at: flight.duration).endCard == 1)
            if flight.home != nil { #expect(flight.frame(at: flight.duration).house == 1, "home shows at the end") }
        }
    }

    @Test("The house shows only in views 300 to 3,000 km wide, also in the film (privacy)", arguments: lengths)
    func houseOnlyFarAway(km: Double) {
        let flight = TripFlight(stops: Self.stops(km), home: Self.home)
        for (t, frame) in Self.frames(flight) where frame.house > 0 {
            #expect(MapHome.showsHouse(atWidth: flight.viewWidth(frame.camera)), "\(km) km: house at \(t) s")
        }
    }

    @Test("Home starts and ends the film when it lies 60 to 3,000 km from the trip")
    func homeRule() {
        let stops = Self.stops(30)
        #expect(TripFlight(stops: stops, home: Self.home).route.legs.count == 4)
        let near = AzimuthalEquidistantProjection(center: Self.dolomites).unproject(x: 0, y: -40_000)
        #expect(TripFlight(stops: stops, home: near).home == nil)
        #expect(TripFlight(stops: stops, home: GeoCoordinate(latitude: 40.7, longitude: -74)).home == nil)
        let without = TripFlight(stops: stops, home: nil)
        #expect(without.route.legs.count == 2 && without.frame(at: 1).house == 0)
    }

    @Test("Fourteen stops: shorter photos and flights, about three minutes at most")
    func manyStops() {
        let flight = TripFlight(stops: Self.stops(40, count: 14), home: Self.home)
        #expect(flight.visits.count == 14)
        #expect(flight.visits.allSatisfy { abs($0.shrink - $0.full - 3.6) < 1e-9 })
        #expect(Self.legs(flight).allSatisfy { $0.duration <= 10 })
        #expect(flight.duration < 200)
    }

    // MARK: Calm version

    @Test("With Reduce Motion the camera stays on the whole trip; legs and photos fade in one after another (K7)")
    func calmVersion() throws {
        let flight = TripFlight(stops: Self.stops(30), home: Self.home, calm: true)
        let still = flight.camera(at: flight.start)
        var lastPhoto: Int?
        for (t, frame) in Self.frames(flight) {
            #expect(frame.camera == still, "the camera moves at \(t) s")
            #expect(frame.pen == nil)
            if let photo = frame.photo {
                #expect(photo.growth == 1 && photo.scale == 1)
                #expect(abs(frame.mapDim - photo.opacity) < 1e-9, "map and logo fade together")
                #expect(photo.stop >= (lastPhoto ?? 0))
                lastPhoto = photo.stop
            }
            // A leg shows only after the one before it.
            for (a, b) in zip(frame.lineOpacities, frame.lineOpacities.dropFirst()) where b > 0 { #expect(a == 1) }
        }
        #expect(lastPhoto == 2)
        #expect(still.heading == 0 && still.pitch <= 10)
        #expect(flight.frame(at: flight.duration).lineOpacities.allSatisfy { $0 == 1 })
        #expect(flight.frame(at: flight.duration).endCard == 1)
    }

    // MARK: Pieces

    @Test("The stops are the stations' main places at their photos' altitude")
    func stopsOfAFilm() {
        var geometry = PlaybackFixture.geometry([(TripFilmTests.florenz, 0), (TripFilmTests.siena, 1), (TripFilmTests.pisa, 2)])
        geometry.places[1].altitude = 322
        let film = TripFilm(geometry: geometry)
        let stops = TripFlight.stops(of: film, geometry: geometry)
        #expect(stops.count == film.stations.count)
        #expect(stops.map(\.coordinate) == film.stations.map { geometry.places[$0.mainPlaceIndex].coordinate })
        #expect(stops.contains { $0.height == 322 })
    }

    @Test("The path ends where it should, at the great circle's length, and its top is about ρ²/2 times the leg")
    func pathBasics() {
        let a = Self.dolomites, b = TripFilmTests.wien
        let path = FlightPath(from: a, width: 2_000, to: b, width: 3_000, rho: 1.6)
        #expect(GeoMath.distance(path.at(0).center, a) < 1 && GeoMath.distance(path.at(1).center, b) < 1)
        #expect(abs(path.at(0).width - 2_000) < 1e-6 && abs(path.at(1).width - 3_000) < 1e-3)
        #expect(abs(path.length / GeoMath.distance(a, b) - 1) < 0.001)
        #expect(abs(path.highestWidth / (1.6 * 1.6 / 2 * path.length) - 1) < 0.05)
        var along = 0.0
        for share in stride(from: 0.0, through: 1, by: 0.01) {
            #expect(path.at(share).along >= along - 1e-12)
            along = path.at(share).along
        }
    }

    @Test("The drawn share of a leg rises from 0 to 1; its points follow the great circle")
    func routeShares() {
        let leg = FilmRoute([Self.dolomites, TripFilmTests.wien]).legs[0]
        #expect(leg.drawnShare(along: 0) == 0 && leg.drawnShare(along: 1) == 1)
        var share = 0.0
        for along in stride(from: 0.0, through: 1, by: 0.01) {
            #expect(leg.drawnShare(along: along) >= share)
            share = leg.drawnShare(along: along)
        }
        let path = FlightPath(from: Self.dolomites, width: 1, to: TripFilmTests.wien, width: 1, rho: 1)
        #expect(GeoMath.distance(leg.point(along: 0.5), path.point(along: 0.5)) < 10)
    }

    @Test("The lens puts the camera's point in the middle and nothing behind the camera")
    func lens() throws {
        let camera = FilmCamera(center: Self.dolomites, distance: 10_000, pitch: 30, heading: 45)
        let middle = try #require(FilmLens.phone.project(Self.dolomites, camera: camera))
        #expect(abs(middle.x - 195) < 0.01 && abs(middle.y - 405) < 0.01)
        let behind = AzimuthalEquidistantProjection(center: Self.dolomites).unproject(x: -50_000, y: -50_000)
        #expect(FilmLens.phone.project(behind, camera: camera) == nil)
        #expect(FilmLens.maximumPitch(at: 3_000) == 35 && FilmLens.maximumPitch(at: 2_000) == 60 && FilmLens.maximumPitch(at: 300) == 75)
    }
}
