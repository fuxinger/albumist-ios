import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// The film "Durch deine Augen" in the app (Fuchs 2.12.2026, 05:29: "Am besten dann gleich in die App"), checked
/// frame by frame at 60 frames a second with the camera model measured on Apple's 3D map (`FilmLens`).
///
/// Test gaps closed (blind check 6 of the second film, and Fuchs on his iPhone): no leg was ever seen from one end to
/// the other (S1); the orange line ran ahead of the camera out of view ("Der Orange Strich sollte nie schneller als
/// die Kammera sein"); long legs did not zoom out further; the map spun at 18° a second (M6); Apple's logo was
/// covered while the map showed (M5); the end card lay on the route, south up (M2); no calm version (K7). From the
/// first recording of the app's film (2.12.2026): the picture turned by 176° where Apple's globe begins, because no
/// test knew that Apple keeps the globe north up (`noTurnAtTheGlobe`); the map was grey on the way down, because no test
/// asked what the hidden map visits before a flight shows (`hiddenMapVisitsTheNextFlight`).
@Suite("Trip flight")
struct TripFlightTests {
    /// A demo home (Munich), never a tester's.
    static let home = GeoCoordinate(latitude: 48.137, longitude: 11.575)
    static let dolomites = GeoCoordinate(latitude: 46.6008, longitude: 11.7235)

    /// `count` stops `km` apart, east then north-north-east by turns, the first on a mountain (2,500 m).
    static func stops(_ km: Double, count: Int = 3, from start: GeoCoordinate = dolomites) -> [TripFlight.Stop] {
        var stops: [TripFlight.Stop] = []
        var here = start
        for index in 0..<count {
            stops.append(TripFlight.Stop(coordinate: here, height: index == 0 ? 2_500 : 300))
            let bearing = (index % 2 == 0 ? 80.0 : 20.0) * .pi / 180
            here = AzimuthalEquidistantProjection(center: here).unproject(x: km * 1_000 * sin(bearing), y: km * 1_000 * cos(bearing))
        }
        return stops
    }

    static let lengths: [Double] = [2, 30, 300, 3_000]
    /// Today's film (the standard, main's) and the new one behind the switch (E30-42).
    static let editions = FilmEdition.allCases

    /// The film with home for legs up to 300 km (home lies 200 km from the first stop), without for longer ones.
    static func film(_ km: Double, count: Int = 3, edition: FilmEdition = .today) -> TripFlight {
        TripFlight(stops: stops(km, count: count), home: km <= 300 ? home : nil, edition: edition)
    }

    /// Every frame, 60 a second, from the start under the cover to the end card.
    static func frames(_ flight: TripFlight) -> [(t: Double, frame: FilmFrame)] {
        stride(from: flight.start, through: flight.duration, by: 1.0 / 60).map { ($0, flight.frame(at: $0)) }
    }

    /// The map is on the screen: no cover over it, not dark under a photo.
    static func mapShows(_ frame: FilmFrame) -> Bool { frame.mapShows }

    /// The flights between stops (not the time jumps' departures and approaches, `TripFlightTests+Jump`).
    static func legs(_ flight: TripFlight) -> [FilmFlight] { flights(flight).filter { $0.role == .leg } }

    /// A film whose legs `km` apart fly: in the new film over `TripFlight.jumpShortest` five stops, of whose four legs the
    /// two longest jump (Fable's idea 3: „höchstens zweimal je Film“) and the others keep Build 58's arc; today's film
    /// never jumps.
    static func flownFilm(_ km: Double, edition: FilmEdition) -> TripFlight {
        edition == .today || km * 1_000 < TripFlight.jumpShortest ? film(km, edition: edition)
            : TripFlight(stops: stops(km, count: 5), home: nil, edition: edition)
    }

    /// Every flight of the film, in order: the first (from home, or gliding in), the legs, the rise to the whole trip.
    static func flights(_ flight: TripFlight) -> [FilmFlight] {
        flight.shots.compactMap { shot in
            if case .flight(let leg) = shot.shot { return leg }
            return nil
        }
    }

    static func topTime(_ leg: FilmFlight) -> Double {
        leg.start + leg.duration * (leg.path.apexShare.map { leg.pace.time(atShare: $0) } ?? 0.5)
    }

    // MARK: The way

    /// Build 58's arc: on every leg of today's film; in the new film kept for legs of `TripFlight.cruiseLongest` and more
    /// and for the flight from home: both ends show at its top. A shorter leg of the new film cruises (Fable 2.12.2026,
    /// idea 2, `TripFlightTests+Cruise`), and a leg too short to glide only zooms.
    @Test("At the top of each arc both ends of the leg are in view (S1)", arguments: lengths, editions)
    func bothEndsAtTheTop(km: Double, edition: FilmEdition) throws {
        let flight = Self.flownFilm(km, edition: edition)
        let legs = Self.legs(flight)
        #expect(legs.count == 2)
        for leg in legs where leg.path.glideShares == nil {
            let camera = leg.camera(at: Self.topTime(leg))
            #expect(flight.lens.shows(leg.path.from, height: leg.fromHeight, camera: camera, margin: TripFlight.topMargin - 0.01),
                    "\(km) km: start not in view at the top")
            #expect(flight.lens.shows(leg.path.to, height: leg.toHeight, camera: camera, margin: TripFlight.topMargin - 0.01),
                    "\(km) km: end not in view at the top")
        }
        let arcs = edition == .today || km < 30 || km * 1_000 >= TripFlight.cruiseLongest
        #expect(legs.allSatisfy { ($0.path.glideShares == nil) == arcs })
    }

    @Test("A longer leg rises higher, but takes only a little longer (Fuchs: weiter raus bei langen Strecken)", arguments: editions)
    func longerLegsRiseHigher(edition: FilmEdition) throws {
        let tops = try Self.lengths.map { km in try #require(Self.legs(Self.flownFilm(km, edition: edition)).first).path.highestWidth }
        let times = try Self.lengths.map { km in try #require(Self.legs(Self.flownFilm(km, edition: edition)).first).duration }
        for (low, high) in zip(tops, tops.dropFirst()) { #expect(high > low * (edition == .today ? 5 : 2)) }
        for (short, long) in zip(times, times.dropFirst()) { #expect(long >= short) }
        #expect(times[0] >= 5 && times[3] <= 13 + (edition == .today ? 0 : TripFlight.closerLanding))
        if edition == .today {
            // About 2.5 times the leg's length above it at the top: both ends show, no more.
            let top = try #require(Self.legs(Self.film(300)).first)
            let distance = top.camera(at: Self.topTime(top)).distance
            #expect(distance > 2 * 300_000 && distance < 3 * 300_000)
        } else {
            // A cruise's top lies `cruiseHeight` times the leg away (Fable 2.12.2026, idea 2): Build 58 rose to 2.5 times it.
            let leg = try #require(Self.legs(Self.film(30, edition: .journey)).first)
            let distance = leg.camera(at: Self.topTime(leg)).distance
            #expect(abs(distance / (TripFlight.cruiseHeight * 30_000) - 1) < 0.01, "30 km: top \(Int(distance)) m")
        }
    }

    @Test("The line's end never leaves the screen and never races over it (Fuchs: nie schneller als die Kamera)",
          arguments: lengths, editions)
    func lineNeverOutrunsTheCamera(km: Double, edition: FilmEdition) throws {
        let flight = Self.film(km, edition: edition)
        // The way home may leave the last picture towards home, when home is not in it: just beyond the edge.
        let homeLeg = flight.home == nil ? nil : flight.route.legs.count - 1
        let homeOutside = homeLeg != nil && !TripFlight.finaleView(stops: flight.stops, home: flight.home, lens: flight.lens).showsHome
        var drawn = 0
        var previous: (x: Double, y: Double)?
        for (t, frame) in Self.frames(flight) {
            guard Self.mapShows(frame), let pen = frame.pen else { previous = nil; continue }
            drawn += 1
            let leavesForHome = homeOutside && frame.lineTips[homeLeg ?? 0] > 0
            // The new film: the line lies on Apple's ground, near the point the camera looks at: at about that height (at
            // sea level the end of a line onto a stop 2,500 m high left the picture of a camera 2 km away; Fable's idea 2,
            // 3.12.2026). Today's film lands at 3.8 km and reckons it at sea level, as main.
            let ground = edition == .journey ? frame.camera.aim : 0
            #expect(flight.lens.shows(pen, height: ground, camera: frame.camera, margin: leavesForHome ? -0.02 : 0.02),
                    "\(km) km: the line's end is out of view at \(t) s")
            let spot = try #require(flight.lens.project(pen, height: ground, camera: frame.camera))
            if let previous {
                let speed = ((spot.x - previous.x) * (spot.x - previous.x) + (spot.y - previous.y) * (spot.y - previous.y)).squareRoot() * 60
                // Measured 2.12.2026: at most 493 points a second (0.6 screen heights), on the way home.
                #expect(speed < 0.7 * flight.lens.height, "\(km) km: the line's end races at \(Int(speed)) points a second at \(t) s")
            }
            previous = spot
        }
        #expect(drawn > 300)
    }

    @Test("Each leg's line is whole when the camera lands, and it only grows", arguments: lengths, editions)
    func lineGrowsToEachStop(km: Double, edition: FilmEdition) {
        let flight = Self.film(km, edition: edition)
        var previous = [Double](repeating: 0, count: flight.route.legs.count)
        for (t, frame) in Self.frames(flight) {
            for (index, tip) in frame.lineTips.enumerated() {
                #expect(tip >= previous[index] - 1e-9, "\(km) km: leg \(index) shrinks at \(t) s")
                previous[index] = tip
            }
        }
        // With home, the first line runs from home into the first stop.
        for (index, visit) in flight.visits.enumerated() where flight.home != nil || index > 0 {
            let line = flight.home == nil ? index - 1 : index
            #expect(flight.frame(at: visit.arrival).lineTips[line] == 1, "\(km) km: leg into stop \(index) unfinished")
        }
        #expect(previous.allSatisfy { $0 == 1 })
    }

    /// Fuchs 2.12.2026: "Der Orange Strich sollte nie schneller als die Kamera sein". In the fourth recording the line
    /// ran on to the next stop from the top of each flight, ahead of the point the camera looked at; no test asked.
    @Test("On every flight to a stop the line's end is never ahead of the point the camera looks at", arguments: lengths, editions)
    func lineNeverAheadOfTheCamera(km: Double, edition: FilmEdition) {
        for flight in [Self.film(km, edition: edition), TripFlight(stops: Self.stops(km), home: nil, edition: edition)] {
            // A time jump's departure and approach draw one line (`TripFlightTests+Jump`).
            let toStops = Self.flights(flight).filter { $0.role == .leg || $0.role == .departure || ($0.role == .first && flight.home != nil) }
            for (line, leg) in toStops.enumerated() where leg.role != .departure {
                for t in stride(from: leg.start, through: leg.end, by: 1.0 / 60) {
                    // Between two of its 120 points a second the line may lie a ten-thousandth of the way ahead: unseen.
                    let tip = flight.lines[line].state(at: t).tip
                    #expect(tip <= leg.spot(at: t).along + 1e-4, "\(km) km: line \(line) ahead of the camera at \(t) s")
                }
            }
        }
    }

    /// On an arc from its top on; on a cruise from the moment the next stop comes into view ahead (Fable 2.12.2026,
    /// idea 2: „das Ziel kommt von vorn ins Bild“), at the latest as the camera ends its glide and comes down.
    @Test("From the top of an arc, or from coming into view on a cruise, the next stop stays in view until the camera lands there",
          arguments: lengths, editions)
    func nextStopStaysInView(km: Double, edition: FilmEdition) {
        let flight = Self.film(km, edition: edition)
        for leg in Self.legs(flight) {
            let seen = { (t: Double) in flight.lens.shows(leg.path.to, height: leg.toHeight, camera: leg.camera(at: t), margin: 0.02) }
            var from = Self.topTime(leg)
            if let glide = leg.path.glideShares {
                let down = leg.start + leg.duration * leg.pace.time(atShare: glide.upperBound)
                from = stride(from: leg.start, through: leg.end, by: 1.0 / 30).first(where: seen) ?? leg.end
                #expect(from <= down, "\(km) km: the next stop comes into view only at \(from) s, the camera comes down from \(down) s")
            }
            for t in stride(from: from, through: leg.end, by: 1.0 / 30) {
                #expect(seen(t), "\(km) km: the next stop is out of view at \(t) s")
            }
        }
    }

    @Test("While the map shows, the camera never jumps, turns at most 8° a second (M6) and zooms calmly", arguments: lengths, editions)
    func calmCamera(km: Double, edition: FilmEdition) {
        let flight = Self.film(km, edition: edition)
        var previous: FilmCamera?
        var fastestZoom = 0.0, fastestTurn = 0.0
        for (t, frame) in Self.frames(flight) {
            let camera = frame.camera
            guard Self.mapShows(frame) else { previous = nil; continue }
            if let before = previous {
                let view = camera.distance * FilmLens.extentPerDistance
                #expect(GeoMath.distance(before.center, camera.center) < 0.05 * view, "\(km) km: the picture jumps at \(t) s")
                fastestZoom = max(fastestZoom, abs(log(camera.distance / before.distance)) * 60)
                fastestTurn = max(fastestTurn, abs(FilmCamera.turn(from: before.heading, to: camera.heading)) * 60)
            }
            previous = camera
        }
        #expect(fastestTurn <= 8, "\(km) km: turns \(fastestTurn)° a second")
        // ln per second: ×5.2 a second for legs up to 300 km, ×11 for 3,000 km (measured 2.12.2026: 1.66 and 2.23; 2.40
        // since flights beyond Apple's globe border look north: an east-west leg across the narrow screen rises higher).
        // The new film's cruise rises and comes down in less of its time (Fable 2.12.2026, idea 2: 1.5 s up, 2.5 s down
        // for 40 km): measured 3.12.2026 1.95 (30 km) and 2.13 (300 km), under Build 58's 2.4 for 3,000 km.
        let cruises = edition == .journey && km >= 30
        #expect(fastestZoom <= (km <= 300 ? (cruises ? 2.15 : 1.65) : 2.4) + 0.05, "\(km) km: zooms \(fastestZoom) a second")
    }

    @Test("The tilt always stays under Apple's cap for the distance (the picture jumps over it)", arguments: lengths, editions)
    func underApplesTilt(km: Double, edition: FilmEdition) {
        let flight = Self.film(km, edition: edition)
        for (t, frame) in Self.frames(flight) {
            #expect(frame.camera.pitch <= FilmLens.maximumPitch(at: frame.camera.distance) - 1, "\(km) km: tilt over the cap at \(t) s")
            #expect(frame.camera.pitch >= 0)
        }
    }

    @Test("Across the date line the camera flies the short way, both ends in view at the top", arguments: editions)
    func acrossTheDateLine(edition: FilmEdition) throws {
        let fiji = TripFlight.Stop(coordinate: GeoCoordinate(latitude: -17.71, longitude: 178.06))
        let samoa = TripFlight.Stop(coordinate: GeoCoordinate(latitude: -13.83, longitude: -171.76))
        // In the new film the legs before and after it are longer and jump (Fable's idea 3): this one keeps Build 58's arc.
        let tokyo = TripFlight.Stop(coordinate: GeoCoordinate(latitude: 35.68, longitude: 139.69))
        let losAngeles = TripFlight.Stop(coordinate: GeoCoordinate(latitude: 34.05, longitude: -118.24))
        let flight = edition == .today ? TripFlight(stops: [fiji, samoa], home: nil)
            : TripFlight(stops: [tokyo, fiji, samoa, losAngeles], home: nil, edition: edition)
        #expect(flight.jumps.map(\.leg) == (edition == .today ? [] : [0, 2]))
        let leg = try #require(Self.legs(flight).first)
        let middle = leg.path.point(along: 0.5)
        #expect(abs(middle.longitude) > 170)
        for t in stride(from: leg.start, through: leg.end, by: 0.25) {
            #expect(GeoMath.distance(leg.camera(at: t).center, middle) <= leg.path.length * 0.6)
        }
        let top = leg.camera(at: Self.topTime(leg))
        #expect(flight.lens.shows(fiji.coordinate, camera: top, margin: 0.09) && flight.lens.shows(samoa.coordinate, camera: top, margin: 0.09))
        let line = flight.route.legs[edition == .today ? 0 : 1]
        for (a, b) in zip(line.points, line.points.dropFirst()) { #expect(abs(b.longitude - a.longitude) < 1) }
    }
}
