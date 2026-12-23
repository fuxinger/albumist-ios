import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

@Suite("Trip film: round-trip separation, B1/M1 keptStops safety, Boomerang clearance, and 2-stage 3D fan")
struct FilmRoundTripAndFanTests {
    @Test("keptStops never traps on 0, 1, 2 or N stops, open last stop, or post-end, and preserves Sprint A parity (B1, M1)")
    func keptStopsHandlesAllEdgeCasesWithoutRangeTrap() {
        // Empty and single-stop trips (`B1` edge cases)
        #expect(FilmRoundTrip.keptStops(closedTimes: [], passing: [], at: 0, edition: .journey, lineupPhotos: true) == [])
        #expect(FilmRoundTrip.keptStops(closedTimes: [12.0], passing: [], at: 0.0, edition: .journey, lineupPhotos: true) == [0])
        #expect(FilmRoundTrip.keptStops(closedTimes: [12.0], passing: [], at: 15.0, edition: .journey,
                                        lineupPhotos: true, keepsMapInFinale: true) == [])
        #expect(FilmRoundTrip.keptStops(closedTimes: [12.0], passing: [], at: 15.0, edition: .journey,
                                        lineupPhotos: true, keepsMapInFinale: false) == [0])

        // 5-stop Sprint A parity (`M1`) + open penultimate & open last stop (`B1` crash repro at t = 70.0!)
        let closedTimes = [15.1, 34.8, 44.5, 60.1, 81.2]
        let passing: Set<Int> = [2]
        #expect(FilmRoundTrip.keptStops(closedTimes: closedTimes, passing: passing, at: 10.0,
                                        edition: .journey, lineupPhotos: true) == [0, 1])
        #expect(FilmRoundTrip.keptStops(closedTimes: closedTimes, passing: passing, at: 28.0,
                                        edition: .journey, lineupPhotos: true) == [1, 2, 3])
        #expect(FilmRoundTrip.keptStops(closedTimes: closedTimes, passing: passing, at: 50.0,
                                        edition: .journey, lineupPhotos: true) == [3, 4])
        #expect(FilmRoundTrip.keptStops(closedTimes: closedTimes, passing: passing, at: 70.0,
                                        edition: .journey, lineupPhotos: true) == [4])
        #expect(FilmRoundTrip.keptStops(closedTimes: closedTimes, passing: passing, at: 28.0,
                                        edition: .today, lineupPhotos: false) == [1, 2])
        #expect(FilmRoundTrip.keptStops(closedTimes: closedTimes, passing: [], at: 90.0,
                                        edition: .today, lineupPhotos: false) == [])
        #expect(FilmRoundTrip.keptStops(closedTimes: closedTimes, passing: passing, at: 90.0,
                                        edition: .journey, lineupPhotos: true, keepsMapInFinale: false) == [4])
    }

    @Test("Round trip returning to start city on day 9 separates visit days and deduplicates all photos")
    func roundTripSeparatesDay1AndDay9AndDeduplicatesFinale() {
        let marrakech = GeoCoordinate(latitude: 31.6295, longitude: -7.9811)
        let tiout = GeoCoordinate(latitude: 30.3950, longitude: -8.6950)
        let mirleft = GeoCoordinate(latitude: 29.5792, longitude: -10.0339)

        var geometry = PlaybackFixture.geometry([(marrakech, 0), (tiout, 2), (mirleft, 5)])
        let day9 = LocalDay(dayNumber: PlaybackFixture.firstDay.dayNumber + 8)
        let retArrival = Date(timeIntervalSince1970: Double(day9.dayNumber) * 86_400 + 10 * 3_600)
        geometry.route.append(RoutePoint(placeIndex: 0, arrival: retArrival, departure: retArrival.addingTimeInterval(7_200), day: day9))
        geometry.places[0].days.append(day9)
        geometry.lastDay = day9

        func makeFacts(prefix: String, count: Int, coord: GeoCoordinate, dayOffset: Int) -> [AssetFacts] {
            let dayStart = Date(timeIntervalSince1970: Double(PlaybackFixture.firstDay.dayNumber + dayOffset) * 86_400 + 11 * 3_600)
            return (0..<count).map { idx in
                let snap = AssetSnapshot(
                    id: AssetID("\(prefix)-\(idx)"),
                    creationDate: dayStart.addingTimeInterval(Double(idx) * 900),
                    location: coord,
                    pixelWidth: 4_032,
                    pixelHeight: 3_024
                )
                var fact = AssetFacts(asset: snap, tripID: geometry.id, keywords: ["scene\(idx % 4)"], contentKnown: true)
                fact.aestheticsScore = 0.55 - Double(idx) * 0.02
                return fact
            }
        }

        let facts = makeFacts(prefix: "marr-d1", count: 10, coord: marrakech, dayOffset: 0)
            + makeFacts(prefix: "tiout-d3", count: 10, coord: tiout, dayOffset: 2)
            + makeFacts(prefix: "mirleft-d6", count: 14, coord: mirleft, dayOffset: 5)
            + makeFacts(prefix: "marr-d9", count: 10, coord: marrakech, dayOffset: 8)

        let visits = FilmRoundTrip.visitStations(of: geometry)
        #expect(visits.count == 4)
        #expect(visits[0].station.dayNumber(in: geometry) == 1)
        #expect(visits[3].station.dayNumber(in: geometry) == 9)

        let photos = TripPhotos.collect(geometry: geometry, facts: facts, looks: true)
        let journey = FilmJourney(geometry: geometry, photos: photos, choices: 3)
        #expect(journey.stations.first?.dayNumber(in: geometry) == 1)
        #expect(journey.stations.last?.dayNumber(in: geometry) == 9)
        #expect(journey.best[0].allSatisfy { $0.rawValue.hasPrefix("marr-d1-") })
        #expect(journey.best[3].allSatisfy { $0.rawValue.hasPrefix("marr-d9-") })

        let allPicked = journey.fanPhotos.flatMap { $0 } + journey.coldOpenPhotos + Array(journey.finalePhotos.values)
        #expect(Set(allPicked).count == allPicked.count)
        #expect(journey.coldOpenPhotos.count == 3)
    }

    @Test("Boomerang trajectory stays strictly on the convex free side of the route point across all phases")
    func boomerangClearsRouteOriginAcrossSwingHoverAndSideLanding() {
        let origin = (x: 195.0, y: 420.0)
        // Route comes from bottom-left (130, 560) and bends toward top-left (145, 250) -> convex free side is to the RIGHT (+x)!
        let normal = FilmStopFanLayout.convexFreeNormal(
            origin: origin,
            incomingFrom: (130.0, 560.0),
            outgoingTo: (145.0, 250.0),
            preferLeft: true,
            screen: (390.0, 844.0)
        )
        #expect(normal.dx > 0.7, "Convex outside of left-bending route must point right: \(normal)")

        for step in 5...20 {
            let u = Double(step) / 20.0
            let pose = FilmStopFanLayout.boomerangPose(
                progress: u,
                origin: origin,
                freeNormal: normal,
                screen: (390.0, 844.0),
                clear: (top: 112.0, bottom: 88.0)
            )
            // As long as it hovers, `origin` lies outside `pose.rect` (it comes out of it and goes back into it: `FilmBoomerangTests`).
            let insideX = origin.x >= pose.rect.x - 10.0 && origin.x <= pose.rect.maxX + 10.0
            let insideY = origin.y >= pose.rect.y - 10.0 && origin.y <= pose.rect.maxY + 10.0
            #expect(!(insideX && insideY), "Boomerang overlapped route point at u=\(u): \(pose.rect)")
        }
    }

    @Test("At a stop in 3D the camera goes down to 1,000 m at 67 degrees; zero finale glide drift; country count normalizes ISO codes")
    func detailed3DShowcaseAndNormalizedSustainedCountryCount() {
        let munichLead = GeoCoordinate(latitude: 48.1374, longitude: 11.5756)
        let stops = [
            TripFlight.Stop(coordinate: GeoCoordinate(latitude: 48.1372, longitude: 11.5755),
                            height: 520, leadCoordinate: munichLead, hasDetailed3D: true),
            TripFlight.Stop(coordinate: GeoCoordinate(latitude: 31.6295, longitude: -7.9811),
                            height: 450, hasDetailed3D: false),
        ]
        let flight = TripFlight(
            stops: stops, home: nil, lens: .phone, calm: false, bloom: .tightBeats,
            opening: .signature, ending: .lightRun, lineupPhotos: true, ride: true,
            combined: true, edition: .journey
        )
        let landed = flight.camera(at: flight.visits[0].arrival), cam3D = flight.openCamera(after: 0, at: flight.visits[0].fanStart) ?? landed
        let cam2D = flight.camera(at: flight.visits[1].arrival)
        #expect(abs(landed.distance - TripFlight.highlightLandingDistance) < 20 && abs(landed.pitch - TripFlight.highlightLandingPitch) < 0.5)
        #expect(abs(cam3D.distance - 1_000) < 1 && abs(cam3D.pitch - 67) < 0.01 && cam3D.pitch <= FilmLens.maximumPitch(at: cam3D.distance))
        #expect(GeoMath.distance(cam3D.center, munichLead) < 10)
        #expect(cam2D.distance > 1_800)

        // Finale camera stands completely still after rise (`glideRate == 0`, eliminating the 87.0 s edge grey flash).
        let endRiseCam = flight.camera(at: flight.endCardTime)
        let endFilmCam = flight.camera(at: flight.duration)
        #expect(abs(endFilmCam.distance - endRiseCam.distance) < 0.01)

        // Country count normalizes lower/upper ISO codes (`K2`) and filters 1-photo transit outliers (`K3`).
        let start = GeoCoordinate(latitude: 30.50, longitude: -9.60)
        let end = GeoCoordinate(latitude: 29.58, longitude: -10.03)
        var geo = PlaybackFixture.geometry([(start, 0), (end, 1)])
        geo.places[0].countryKey = "ma"
        geo.places[1].countryKey = "MA"
        geo.countryPhotos = ["ma": 200, "MA": 155, "es": 1]
        geo.mainCountryKey = "MA"
        #expect(FilmRoundTrip.sustainedCountryCount(geometry: geo) == 1)
    }
}
