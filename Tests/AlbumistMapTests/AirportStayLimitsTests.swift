import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap
import AlbumistTestSupport

/// E30-106 rule 5 at its limits, 1.5 km and six hours: the suggestions (`AirportStay.isAll`: no album of the town) and the
/// count (`TripReading.isTransfer`: the country is not visited) draw the same line. From the second check of 22.12.2026
/// (round 2, K3): no test lay between 5.5 and 7 hours or between 25 m and 2 km, so a limit moved by accident stayed green.
@Suite("A few hours at an airport: the limits")
struct AirportStayLimitsTests {
    struct Stay: Sendable, CustomTestStringConvertible {
        /// How far from the airport's reference point its six photos are, and the last one alone.
        var meters = 300.0, lastMeters: Double?
        var seconds = 9_000.0
        /// Only the airport: no visit and no album of the town.
        let onlyAirport: Bool

        var testDescription: String { "\(meters) m, the last \(lastMeters ?? meters) m, \(seconds) s" }
    }

    @Test(arguments: [
        Stay(onlyAirport: true), Stay(meters: 1_499.9, onlyAirport: true), Stay(meters: 1_500.5, onlyAirport: false),
        Stay(lastMeters: 1_501, onlyAirport: false), Stay(seconds: 21_599, onlyAirport: true),
        Stay(seconds: 21_600, onlyAirport: true), Stay(seconds: 21_601, onlyAirport: false),
    ])
    func suggestionsAndCountDrawTheSameLine(stay: Stay) throws {
        let airport = Airports.all[try #require(Airports.airport(at: GeoCoordinate(latitude: 60.1939, longitude: 11.1004)))]
        let munich = GeoCoordinate(latitude: 48.137, longitude: 11.575)
        let start = Fixture.date("2025-03-10 08:00"), id = AlbumistID("t1")
        let facts = (0..<6).map { photo in
            MapFixture.photo("p\(photo)", at: start.addingTimeInterval(stay.seconds * Double(photo) / 5),
                             Self.north(of: airport, meters: photo == 5 ? stay.lastMeters ?? stay.meters : stay.meters),
                             country: "NO", town: "Gardermoen", timeZone: "Europe/Oslo", trip: id)
        }
        var trip = MapFixture.trip(id, facts)
        trip.maxDistanceFromHomeMeters = GeoMath.distance(munich, airport)
        let home = HomePlace(center: munich, components: PlaceComponents(isoCountryCode: "DE", country: "DE", locality: "München",
                                                                         timeZoneIdentifier: "Europe/Berlin"))
        let count = TravelCount.make(TravelCountInput(
            facts: facts, trips: [trip], homeSettings: HomeSettings().choosing(home, from: nil, date: start), altitudes: [:],
            deviceTimeZone: MapFixture.utc, now: Fixture.date("2026-12-22")))
        #expect(ProposalEngine.airportStays([trip], facts: facts).isEmpty == !stay.onlyAirport)
        #expect(count.countryCodes == (stay.onlyAirport ? [] : ["NO"]))
    }

    /// The point this far north of `place`, measured with `GeoMath.distance` itself.
    static func north(of place: GeoCoordinate, meters: Double) -> GeoCoordinate {
        var low = 0.0, high = 1.0
        for _ in 0..<60 {
            let middle = (low + high) / 2
            let point = GeoCoordinate(latitude: place.latitude + middle, longitude: place.longitude)
            if GeoMath.distance(place, point) < meters { low = middle } else { high = middle }
        }
        return GeoCoordinate(latitude: place.latitude + high, longitude: place.longitude)
    }
}
