import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Today's film and the new one (`FilmEdition`): since E30-94 the new film plays for every trip, today's only as the calm
/// version with Reduce Motion (`FilmDefaultPathTests`).
@Suite("Trip film: today's film and the new one")
struct FilmEditionTests {
    @Test("Today's film keeps Build 58's spring everywhere; the new film's settles faster near the ground")
    func followSpring() {
        let stops = TripFlightTests.stops(30)
        let today = FilmPlayback(TripFlight(stops: stops, home: nil))
        let journey = FilmPlayback(TripFlight(stops: stops, home: nil, edition: .journey))
        #expect(!today.follow.scalesResponse && journey.follow.scalesResponse)
        let low = FilmCamera(center: TripFlightTests.dolomites, distance: 2_000, pitch: 33, heading: 0, aim: 0)
        #expect(FilmFollow.responseTime(low) < FilmFollow.response)
    }

    @Test("Today's film lands at 3.8 km, the new one at 2 km; fourteen stops: today's under 200 s, the new one's under 210 s")
    func landingAndLength() throws {
        #expect(TripFlight.landingDistance(in: .today) == 3_800 && TripFlight.landingDistance(in: .journey) == TripFlight.landingDistance)
        let today = TripFlightTests.film(30), journey = TripFlightTests.film(30, edition: .journey)
        let todayLanding = try #require(TripFlightTests.legs(today).first), journeyLanding = try #require(TripFlightTests.legs(journey).first)
        #expect(abs(todayLanding.camera(at: todayLanding.end).distance - 3_800) < 1)
        #expect(journeyLanding.camera(at: journeyLanding.end).distance < 2_500)
        let stops = TripFlightTests.stops(40, count: 14)
        #expect(TripFlight(stops: stops, home: TripFlightTests.home).duration < 200)
        // Cruising (Fable's idea 2) within the camera limits of every film (`FilmPlanner.keepLimits`) the new film takes
        // 203 s (12.12.2026): its cruises faster than the limits allow.
        #expect(TripFlight(stops: stops, home: TripFlightTests.home, edition: .journey).duration < 210)
    }

    @Test("Today's report stays main's, also in what it stores; the new film's switch names the film that played, with counts only")
    func report() throws {
        let measured = FilmMeasurement(stops: 3, calm: false, length: 48.46)
        let stored = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(measured)) as? [String: Any])
        #expect(["edition", "mapLook", "pairs", "pairsShown", "memoryPeak", "openingPhotos", "fans", "bridged", "grounds", "groundsReady",
                 "groundSeconds", "lensOff"].allSatisfy { stored[$0] == nil })
        #expect(!measured.lines.joined().contains("edition") && !measured.lines.joined().contains("memory"))
        var journey = measured
        journey.edition = .journey
        journey.mapLook = .drawn
        journey.pairs = 2
        journey.pairsShown = 1
        journey.memoryPeak = 412
        journey.openingPhotos = 3
        journey.fans = 2
        (journey.swings, journey.swingSeconds) = (1, 1.4)
        journey.grounds = 58
        journey.groundsReady = 51
        journey.groundSeconds = 0.34
        journey.lensOff = 0.42
        for (time, shows) in [(70.0, false), (77.0, true), (77.5, true), (78.25, false), (80.0, false)] {
            journey.bridge(at: time, shows: shows)
        }
        #expect(journey.lines.count == measured.lines.count + 1)
        #expect(journey.lines.last == "map film edition journey, map drawn; two photos at 2 of 3 stops, shown 1; memory at most 412 MB; "
            + "opening photos 3, fans 2, photos swung 1, 1.4 s each; map bridged 1.3 s; "
            + "ground pictures 58, there at the start 51, 0.3 s each, 0.4 pt beside the map")
        let back = try JSONDecoder().decode(FilmMeasurement.self, from: JSONEncoder().encode(journey))
        #expect(back.lines == journey.lines && back.edition == .journey && back.mapLook == .drawn)
        // The switch on, but Reduce Motion plays today's calm version on the satellite map: the report names it, never
        // „journey“ (second check of #120, K4), with the same fields.
        var calm = measured
        calm.edition = .today
        calm.mapLook = .satellite
        calm.pairs = 0
        calm.pairsShown = 0
        calm.memoryPeak = 380
        calm.openingPhotos = 1
        calm.fans = 0
        calm.swings = 0
        calm.swingSeconds = 0
        calm.grounds = 0
        calm.groundsReady = 0
        calm.groundSeconds = 0
        calm.lensOff = 0
        calm.bridge(at: 1, shows: true)
        calm.bridge(at: 1, shows: false)
        #expect(calm.lines.count == measured.lines.count + 1)
        #expect(calm.lines.last == "map film edition today, map satellite; two photos at 0 of 3 stops, shown 0; memory at most 380 MB; "
            + "opening photos 1, fans 0, photos swung 0, 0.0 s each; map bridged 0.0 s; "
            + "ground pictures 0, there at the start 0, 0.0 s each, 0.0 pt beside the map")
        let fields = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(calm)) as? [String: Any])
        let journeyFields = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(journey)) as? [String: Any])
        #expect(Set(fields.keys) == Set(journeyFields.keys))
    }
}
