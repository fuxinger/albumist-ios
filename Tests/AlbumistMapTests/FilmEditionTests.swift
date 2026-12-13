import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// The hidden switch between today's film and the new one (E30-42, `FilmEdition`, `FilmSwitch`): today's film is the
/// standard and stays main's (`FilmDefaultPathTests`); the new film only where the switch says so.
@Suite("Trip film: today's film and the new one")
struct FilmEditionTests {
    @Test("Nothing stored, or anything unknown: today's film; the new film's map stays as chosen")
    func storedSwitch() {
        #expect(FilmSwitch(storedEdition: nil, storedMap: nil) == .standard)
        #expect(FilmSwitch.standard.edition == .today && FilmSwitch.standard.mapLook == .satellite)
        #expect(FilmSwitch(storedEdition: "newest", storedMap: "paper") == .standard)
        let journey = FilmSwitch(storedEdition: "journey", storedMap: "satellite")
        #expect(journey.edition == .journey && journey.mapLook == .satellite)
        #expect(FilmSwitch(storedEdition: "journey", storedMap: nil).mapLook == .drawn)
        // Today's film always plays on the satellite map, whatever was chosen for the new one.
        #expect(FilmSwitch(storedEdition: "today", storedMap: "drawn").mapLook == .satellite)
    }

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
        #expect(["edition", "mapLook", "pairs", "pairsShown", "memoryPeak"].allSatisfy { stored[$0] == nil })
        #expect(!measured.lines.joined().contains("edition") && !measured.lines.joined().contains("memory"))
        var journey = measured
        journey.edition = .journey
        journey.mapLook = .drawn
        journey.pairs = 2
        journey.pairsShown = 1
        journey.memoryPeak = 412
        #expect(journey.lines.count == measured.lines.count + 1)
        #expect(journey.lines.last == "map film edition journey, map drawn; two photos at 2 of 3 stops, shown 1; memory at most 412 MB")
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
        #expect(calm.lines.count == measured.lines.count + 1)
        #expect(calm.lines.last == "map film edition today, map satellite; two photos at 0 of 3 stops, shown 0; memory at most 380 MB")
        let fields = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(calm)) as? [String: Any])
        let journeyFields = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(journey)) as? [String: Any])
        #expect(Set(fields.keys) == Set(journeyFields.keys))
    }
}
