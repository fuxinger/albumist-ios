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

    @Test("It opens on the title card, then low over home, tilted, looking to the first stop, and rises at once (Fuchs)")
    func opening() throws {
        let flight = Self.film(30)
        #expect(flight.home == Self.home)
        let first = flight.frame(at: flight.start)
        #expect(first.cover == 1 && first.title == 1)
        #expect(flight.frame(at: 0).cover == 1 && flight.frame(at: 0).title == 1)
        #expect(flight.frame(at: TripFlight.titleFade).title == 0 && flight.frame(at: TripFlight.coverFade).cover == 0)
        // At the reveal: home in the middle, about 15 km across (never closer than its 10 km rounding), tilted, no house.
        let start = flight.camera(at: 0)
        #expect(GeoMath.distance(start.center, Self.home) < 500)
        let width = flight.viewWidth(start)
        #expect(width >= 1.4 * MapHome.gridMeters && width <= 1.6 * MapHome.gridMeters)
        #expect(start.pitch >= 30)
        #expect(abs(FilmCamera.turn(from: start.heading, to: FlightPath.bearing(from: Self.home, to: Self.dolomites))) < 5)
        #expect(flight.frame(at: 0).house == 0)
        #expect(flight.camera(at: 0.4) == start)
        // It rises at once, the line growing from home.
        let rising = flight.camera(at: TripFlight.firstFlightStart + 1.5)
        #expect(rising.distance > start.distance * 1.1)
        #expect(flight.frame(at: TripFlight.firstFlightStart + 1.5).lineTips[0] > 0)
        #expect(flight.frame(at: TripFlight.firstFlightStart + 1.5).pen != nil)
    }

    @Test("Without home it opens on the first stop from a little farther, gliding in, and its photo comes")
    func openingWithoutHome() throws {
        let flight = TripFlight(stops: Self.stops(30), home: nil)
        let start = flight.camera(at: 0)
        let approach = try #require(Self.flights(flight).first)
        #expect(approach.role == .first && abs(approach.path.fromWidth / approach.path.toWidth - TripFlight.approachFactor) < 1e-9)
        #expect(start.distance > flight.camera(at: flight.visits[0].arrival).distance * 1.4)
        #expect(flight.lens.shows(Self.dolomites, height: 2_500, camera: start, margin: 0.3))
        #expect(flight.visits[0].arrival - 0 < 5)
        #expect(flight.frame(at: 0).house == 0)
    }

    @Test("It ends on the whole trip, big, tilted and north up above the closing titles; the camera glides on (Fuchs)")
    func ending() throws {
        for km in [2.0, 30, 300, 3_000] {
            let flight = Self.film(km)
            let finale = TripFlight.finaleView(stops: flight.stops, home: flight.home, lens: flight.lens)
            let arrival = flight.endCardTime + TripFlight.endCardLead
            let arrived = flight.camera(at: arrival)
            #expect(arrived.heading == 0)
            // Tilted in 3D as far as Apple's map allows: far out it shows the Earth flat (`FilmLens.tiltShare(at:)`, Mac proof
            // 2.12.2026); the trip of 3,000 km legs ends 21,800 km away.
            #expect(arrived.pitch >= (finale.distance <= 150_000 ? 28 : 7) * FilmLens.tiltShare(at: arrived.distance), "\(km) km: flat at the end")
            var points = flight.stops.map(\.coordinate)
            if finale.showsHome, let home = flight.home { points.append(home) }
            var box = (left: Double.infinity, right: -Double.infinity, top: Double.infinity, bottom: -Double.infinity)
            for point in points {
                let spot = try #require(flight.lens.project(point, camera: arrived))
                #expect(spot.y >= 0.13 * flight.lens.height && spot.y <= 0.56 * flight.lens.height, "\(km) km: \(spot.y)")
                #expect(spot.x >= 0.09 * flight.lens.width && spot.x <= 0.91 * flight.lens.width, "\(km) km: \(spot.x)")
                box = (min(box.left, spot.x), max(box.right, spot.x), min(box.top, spot.y), max(box.bottom, spot.y))
            }
            // Big: the trip fills most of the band's width or height, unless it is smaller than the nearest last picture.
            if finale.distance > TripFlight.smallestFinaleDistance * 1.01 {
                let wide = (box.right - box.left) / (0.8 * flight.lens.width), high = (box.bottom - box.top) / (0.41 * flight.lens.height)
                #expect(max(wide, high) >= 0.75, "\(km) km: the trip is small at the end (\(wide), \(high))")
            }
            // The titles come while the camera glides in, the buttons after them; the camera never stops hard.
            #expect(flight.frame(at: flight.endCardTime - 0.01).endCard == 0)
            #expect(flight.frame(at: flight.endButtonsTime - 0.01).endButtons == 0)
            #expect(flight.frame(at: flight.duration).endCard == 1 && flight.frame(at: flight.duration).endButtons == 1)
            #expect(flight.endButtonsTime > flight.endCardTime + 1)
            let late = flight.camera(at: flight.duration - 1)
            #expect(late != flight.camera(at: flight.duration - 2), "\(km) km: the camera stands still under the titles")
            #expect(abs(log(late.distance / arrived.distance)) < 0.1)
            #expect(abs(FilmCamera.turn(from: 0, to: flight.camera(at: flight.duration).heading)) <= TripFlight.endGlideTurn + 0.01)
            #expect(flight.frame(at: flight.duration).lineTips.allSatisfy { $0 == 1 })
        }
    }

    @Test("Home is in the last picture when it lies near the trip; far from it, the way home leaves the picture")
    func homeInTheLastPicture() {
        let far = TripFlight.finaleView(stops: Self.stops(30), home: Self.home, lens: .phone)
        #expect(!far.showsHome, "home 200 km from a 60 km trip")
        // Home amid the trip (a round trip from home): in the last picture.
        let stops = Self.stops(30)
        let amid = GeoMath.centroid(stops.map(\.coordinate)) ?? Self.dolomites
        #expect(TripFlight.finaleView(stops: stops, home: amid, lens: .phone).showsHome)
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
        // Cruising (Fable's idea 2) within the camera limits of every film (`FilmPlanner.keepLimits`) the film takes
        // 203 s (12.12.2026): main's film 193 s, the film demo's 193 s too, its cruises faster than the limits allow.
        #expect(flight.duration < 210)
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
        #expect(still.heading == 0 && still.pitch <= TripFlight.finalePitchNear)
        #expect(flight.frame(at: flight.duration).lineOpacities.allSatisfy { $0 == 1 })
        #expect(flight.frame(at: flight.duration).endCard == 1 && flight.frame(at: flight.duration).endButtons == 1)
        #expect(flight.preloads.count == 1 && flight.preloads[0].views == [still])
        // The title card stands as long as in the film: its numbers stand still (second check 2.12.2026, K8: 1.0 s).
        #expect(-flight.start >= TripFlight.coverSeconds)
        #expect(flight.frame(at: -0.01).title == 1 && flight.frame(at: flight.start).title == 1)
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

    /// Second check 2.12.2026, M2: a leg over the date line is drawn with longitudes beyond 180° (`FilmRoute.leg`). The
    /// part of the map drawn again as it grew (`FilmMap.grown`) had its ends brought back to -180 ... 180: it lay a
    /// world's width beside the line, which fell behind the pen. Nadi (Fiji) to Faleolo (Samoa) and back, and a leg
    /// in the Alps.
    @Test("The line grows where it is drawn, also over the date line")
    func lineStretchOverTheDateLine() throws {
        let nadi = GeoCoordinate(latitude: -17.7553, longitude: 177.4431), faleolo = GeoCoordinate(latitude: -13.83, longitude: -172.0083)
        for stops in [[nadi, faleolo], [faleolo, nadi], [Self.dolomites, TripFilmTests.wien]] {
            let leg = try #require(FilmRoute(stops).legs.first)
            let longitudes = leg.points.map(\.longitude)
            let west = try #require(longitudes.min()), east = try #require(longitudes.max())
            #expect(zip(longitudes, longitudes.dropFirst()).allSatisfy { abs($1 - $0) < 1 } && east - west < 15, "\(west) ... \(east)")
            for step in 0..<360 {
                let from = Double(step) / 360, to = Double(step + 1) / 360
                let stretch = leg.stretch(from: from, to: to)
                // On the line as drawn, between its two ends, which are the pen's points on the line's side.
                #expect(stretch.allSatisfy { $0.longitude >= west - 1e-9 && $0.longitude <= east + 1e-9 }, "\(stops[0]) at \(from)")
                let ends = [stretch[0], stretch[stretch.count - 1]]
                for (end, share) in zip(ends, [from, to]) {
                    let pen = leg.point(along: share)
                    #expect(abs(MapHome.normalizedLongitude(end.longitude) - pen.longitude) < 1e-9 && abs(end.latitude - pen.latitude) < 1e-9)
                }
            }
        }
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
