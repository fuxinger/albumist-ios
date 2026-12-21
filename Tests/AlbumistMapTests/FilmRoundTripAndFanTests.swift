import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

@Suite("Trip film: round-trip day separation, global deduplication, 3D near-flight and photo fan")
struct FilmRoundTripAndFanTests {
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

    @Test("3D-capable stop dives to ~260m at ~60 degrees while non-3D stop stays high above blurry tiles")
    func detailed3DStopDivesCloseAndOrbits() {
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
        let cam3D = flight.camera(at: flight.visits[0].arrival)
        let cam2D = flight.camera(at: flight.visits[1].arrival)
        #expect(cam3D.distance > 200 && cam3D.distance < 330)
        #expect(cam3D.pitch >= 56 && cam3D.pitch <= FilmLens.maximumPitch(at: cam3D.distance))
        #expect(GeoMath.distance(cam3D.center, munichLead) < 10)
        #expect(cam2D.distance > 1_800)
        #expect(flight.lens.isAheadOfNearPlane(munichLead, height: 520, camera: cam3D))
    }

    @Test("Two-stage fan shows 1 anchored lead photo first, then fans out to 3 prints; Catmull-Rom curves smoothly")
    func twoStageFanAndCatmullRomAndCountryFilter() {
        let visit = TripFlight.Visit(
            dot: 0, arrival: 4.0, open: 4.3, standing: 4.8, growing: 5.2, full: 6.1,
            shrink: 10.2, closed: 11.0, dark: 5.9, light: 10.4, pair: nil,
            slide: 10.2, slid: 10.2, fall: 10.2, filling: nil
        )
        let stage1 = FilmStopFanLayout.evaluateStop(
            stop: 0, time: 4.9, visit: visit, availableCount: 3,
            aspects: [1.33, 0.75, 1.33], anchor: (195, 420), screen: (390, 844)
        )
        let stage2 = FilmStopFanLayout.evaluateStop(
            stop: 0, time: 6.8, visit: visit, availableCount: 3,
            aspects: [1.33, 0.75, 1.33], anchor: (195, 420), screen: (390, 844)
        )
        #expect(stage1?.cards.count == 1)
        #expect(stage2?.cards.count == 3)

        let start = GeoCoordinate(latitude: 30.50, longitude: -9.60)
        let bend = GeoCoordinate(latitude: 30.10, longitude: -9.85)
        let end = GeoCoordinate(latitude: 29.58, longitude: -10.03)
        let smoothed = FilmRoundTrip.smoothedLegWaypoints(from: start, to: end, rawWaypoints: [bend])
        #expect(smoothed.count >= 3 && smoothed.count <= FilmRoundTrip.maxSplineWaypointsPerLeg)

        var geo = PlaybackFixture.geometry([(start, 0), (end, 1)])
        geo.places[0].countryKey = "MA"
        geo.places[1].countryKey = "MA"
        geo.countryPhotos = ["MA": 355, "ES": 1]
        geo.mainCountryKey = "MA"
        #expect(FilmRoundTrip.sustainedCountryCount(geometry: geo) == 1)
    }
}
