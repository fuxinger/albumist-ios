import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Fable's idea 2 „Reiseflug: Strecke machen, dann näher“ (FABLE-IDEEN.md, Phase 2, Schritt 4; Fuchs 2.12.2026, 23:12:
/// „Kamera zu hoch“, „näher an den Ort“), with Fable's own changes (Schritt 7: „Blick höchstens 45 Grad, kein Horizont im
/// Bild, Tempo am Boden gedeckelt“) and his test: the same trip old against new, the widest view of each leg at most
/// half of Build 58's, landing at 2 km.
@Suite("Trip flight: cruise")
struct TripFlightCruiseTests {
    /// Six public places in Tuscany, about 120 km in all (the film demo's trip, Fuchs 3.12.2026: „keine Berge“).
    static let tuscany = [
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.0925, longitude: 11.7808), height: 605),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.0642, longitude: 11.6108), height: 410),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.0580, longitude: 11.4890), height: 564),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.3183, longitude: 11.3314), height: 322),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.4677, longitude: 11.0432), height: 324),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.7687, longitude: 11.2531), height: 50),
    ]
    /// The top of each leg of this trip in Build 58 (main 0007a20 with #92, measured on Linux 3.12.2026): the camera's
    /// distance in metres.
    static let build58Tops = [35_503.0, 25_015, 78_956, 71_403, 93_534]
    /// The fastest the ground may run over the screen, in screen heights a second: a point takes two seconds at least
    /// to cross it (Build 58: 0.4 at most; Fable, Schritt 7: „Tempo am Boden gedeckelt“).
    static let fastestGround = 0.5

    /// Fable, idea 2: „0 bis 1,5 s löst sich die Kamera und bleibt tief. 1,5 bis 5,5 s gleitet sie der Linie nach … 5,5 bis
    /// 8 s sinkt sie" (a leg of 40 km). Measured 3.12.2026 on this trip: up in about 2 to 2.6 s, gliding about 3.6 s,
    /// down in about 3.5 s, 7.9 to 9.7 s a leg.
    @Test("Each leg rises, glides level along the line for over a third of its time, and comes down")
    func risesGlidesComesDown() throws {
        let flight = TripFlight(stops: Self.tuscany, home: nil, edition: .journey)
        for (index, leg) in TripFlightTests.legs(flight).enumerated() {
            let glide = try #require(leg.path.glideShares, "leg \(index): no glide")
            let begin = leg.pace.time(atShare: glide.lowerBound), end = leg.pace.time(atShare: glide.upperBound)
            #expect(end - begin > 0.35 && begin < 0.3 && end < 0.7, "leg \(index): glides from \(begin) to \(end) of its time")
            let top = TripFlight.cruiseHeight * leg.path.length
            for share in stride(from: begin, through: end, by: 0.02) {
                let distance = leg.camera(at: leg.start + share * leg.duration).distance
                #expect(abs(distance / top - 1) < 0.01, "leg \(index): \(Int(distance)) m on the glide")
            }
            #expect(leg.duration >= 7 && leg.duration <= 10.5, "leg \(index): \(leg.duration) s")
        }
    }

    /// The path of a cruise (`FlightPath`, `cruise`): the halves of van Wijk and Nuij's arc up to the glide's width, the
    /// glide between at the arc's speed at its top, so the camera never jerks where it begins and ends to glide.
    @Test("A cruise path ends where asked, glides level, and keeps an even speed in van Wijk and Nuij's measure")
    func cruisePathIsSmooth() throws {
        let a = GeoCoordinate(latitude: 43.0, longitude: 11.0)
        let b = AzimuthalEquidistantProjection(center: a).unproject(x: 0, y: 40_000)
        let w = 2_000 * FilmLens.extentPerDistance, cruise = 0.8 * 40_000 * FilmLens.extentPerDistance
        let path = FlightPath(from: a, width: w, to: b, width: w * 1.3, rho: 2, cruise: cruise)
        let glide = try #require(path.glideShares)
        #expect(abs(path.at(0).width / w - 1) < 1e-9 && path.at(0).along == 0)
        #expect(abs(path.at(1).width / (w * 1.3) - 1) < 1e-9 && abs(path.at(1).along - 1) < 1e-9)
        #expect(abs(path.highestWidth / cruise - 1) < 1e-9 && abs(path.at(glide.lowerBound + 0.001).width / cruise - 1) < 1e-9)
        // ρ² (du / w)² + (d ln w)² / ρ² = dS² all the way, also across the glide's ends.
        let n = 4_000
        for i in 0..<n {
            let k0 = Double(i) / Double(n), k1 = Double(i + 1) / Double(n)
            let p0 = path.at(k0), p1 = path.at(k1)
            let width = (p0.width * p1.width).squareRoot()
            let du = (p1.along - p0.along) * path.length / width, dw = log(p1.width / p0.width)
            let measure = (path.rho * path.rho * du * du + dw * dw / (path.rho * path.rho)).squareRoot()
            #expect(abs(measure / (path.pathLength / Double(n)) - 1) < 0.01, "share \(k0): \(measure)")
        }
        // A cruise as high as the arc goes or higher, or too low to leave the ends, is the plain arc.
        #expect(FlightPath(from: a, width: w, to: b, width: w, rho: 2, cruise: 20 * cruise).glideShares == nil)
        #expect(FlightPath(from: a, width: w, to: b, width: w, rho: 2, cruise: w / 2).glideShares == nil)
    }

    @Test("Each leg's widest view is at most half of Build 58's on the same trip (Fable's test)")
    func halfAsHighAsBuild58() {
        let flight = TripFlight(stops: Self.tuscany, home: nil, edition: .journey)
        let legs = TripFlightTests.legs(flight)
        #expect(legs.count == Self.build58Tops.count)
        for (index, (leg, old)) in zip(legs, Self.build58Tops).enumerated() {
            let top = leg.path.highestWidth / FilmLens.extentPerDistance
            #expect(top <= old / 2, "leg \(index): top \(Int(top)) m, Build 58 \(Int(old)) m")
        }
    }

    @Test("The camera lands about 2 km from each stop (Fable: „bis der Ort rund 2 km entfernt liegt“)", arguments: [false, true])
    func landsAtTwoKilometres(withHome: Bool) {
        let flight = withHome ? TripFlightTests.film(30, edition: .journey) : TripFlight(stops: Self.tuscany, home: nil, edition: .journey)
        for (index, visit) in flight.visits.enumerated() {
            let distance = flight.camera(at: visit.arrival).distance
            #expect(abs(distance - 2_000) < 150, "stop \(index): lands at \(Int(distance)) m")
        }
    }

    /// Fable, Schritt 7: a tilt of at most 45°, never the horizon in the picture.
    @Test("While the map shows the camera looks at most 45° and never sees the horizon", arguments: TripFlightTests.lengths)
    func noHorizon(km: Double) {
        for flight in [TripFlightTests.film(km, edition: .journey), TripFlight(stops: Self.tuscany, home: nil, edition: .journey)] {
            // Over the landscape; from Apple's globe border on, the map shows the Earth as a globe (`FilmLens.headingLimit`).
            for (t, frame) in TripFlightTests.frames(flight) where frame.mapShows && frame.camera.distance < FilmLens.headingLimit {
                let camera = frame.camera
                #expect(camera.pitch <= 45, "\(km) km: tilt \(camera.pitch)° at \(t) s")
                #expect(camera.pitch <= FilmLens.maximumPitch(at: camera.distance) - TripFlight.pitchBelowApple + 1e-9)
                // The top edge of the picture still looks at the ground, at least 5° under the horizon.
                let height = camera.distance * cos(camera.pitch * .pi / 180) + camera.aim
                let horizon = asin(GeoMath.earthRadiusMeters / (GeoMath.earthRadiusMeters + max(height, 1))) * 180 / .pi
                #expect(camera.pitch + FilmLens.verticalFieldOfView / 2 < horizon - 5, "\(km) km: horizon in the picture at \(t) s")
            }
        }
    }

    /// Fable, idea 2: „das Ziel kommt von vorn ins Bild“. The next stop is not yet on the screen as the camera leaves,
    /// and comes in at the top.
    @Test("On a leg of 10 km and more the next stop comes into view ahead, at the top")
    func targetComesFromAhead() {
        let flight = TripFlight(stops: Self.tuscany, home: nil, edition: .journey)
        for (index, leg) in TripFlightTests.legs(flight).enumerated() {
            let target = leg.path.to
            let early = leg.camera(at: leg.start + 0.1 * leg.duration)
            #expect(!flight.lens.shows(target, height: leg.toHeight, camera: early, margin: 0), "leg \(index): target in view at the start")
            var first: (x: Double, y: Double)?
            for t in stride(from: leg.start, through: leg.end, by: 1.0 / 60) {
                let camera = leg.camera(at: t)
                if flight.lens.shows(target, height: leg.toHeight, camera: camera, margin: 0) {
                    first = flight.lens.project(target, height: leg.toHeight, camera: camera)
                    break
                }
            }
            guard let first else {
                Issue.record("leg \(index): the target never came into view")
                continue
            }
            #expect(first.y < 0.15 * flight.lens.height, "leg \(index): came in at y \(Int(first.y))")
        }
    }

    @Test("The ground never races across the screen (Fable: Tempo am Boden gedeckelt)", arguments: TripFlightTests.lengths)
    func groundSpeedCapped(km: Double) throws {
        for flight in [TripFlightTests.film(km, edition: .journey), TripFlight(stops: Self.tuscany, home: nil, edition: .journey)] {
            var fastest = 0.0
            for leg in TripFlightTests.legs(flight) {
                fastest = max(fastest, leg.fastestGround(lens: flight.lens, rate: 60))
            }
            // Build 58 ran at most 0.4 screen heights a second, at 2.5 times the height.
            #expect(fastest <= Self.fastestGround, "\(km) km: the ground crosses \(fastest) screen heights a second")
            print("CRUISE_GROUND km=\(km) stops=\(flight.stops.count) fastest=\(fastest)")
        }
    }

    /// With more than six stops the cruise's pace is faster (`TripFlight.cruisePace(stops:)`); 12.12.2026 its ground ran
    /// at up to 0.57 screen heights a second (`FilmBigTripTests`) and legs of 300 km zoomed at 2.34 a second: such a leg
    /// takes longer until it keeps the limits (`FilmPlanner.keepLimits`).
    @Test("With more than six stops the ground and the zoom run no faster either", arguments: [2.0, 30, 300])
    func limitsWithManyStops(km: Double) throws {
        let flight = TripFlightTests.film(km, count: 10, edition: .journey)
        for leg in TripFlightTests.legs(flight) {
            let fastest = leg.fastestGround(lens: flight.lens, rate: 60)
            #expect(fastest <= Self.fastestGround, "\(km) km, leg at \(leg.start) s: the ground crosses \(fastest) screen heights a second")
            #expect(leg.fastestZoom() <= TripFlight.flightZoom, "\(km) km, leg at \(leg.start) s: zooms \(leg.fastestZoom()) a second")
            #expect(leg.fastestBaseTurn <= TripFlight.fastestTurn, "\(km) km, leg at \(leg.start) s: turns \(leg.fastestBaseTurn)° a second")
        }
    }
}
