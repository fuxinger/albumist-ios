import Foundation
import Testing
import AlbumistCore
@testable import AlbumistMap
import AlbumistTestSupport

/// A move in the middle of a trip, and another one since (second check of Z469, 23.12.2026, S1): no question goes to Apple about a way that
/// begins or ends at the flat that became the home on the trip, though it is neither the home the trip began from nor today's.
@Suite("Film: the homes of a move during the trip")
struct FilmMoveTests {
    static let hamburg = MapFixture.at(53.5511, 9.9937), berlin = MapFixture.at(52.5200, 13.4050), munich = MapFixture.at(48.1371, 11.5754)

    static let settings = HomeSettings(
        mode: .confirmed, confirmed: HomePlace(center: munich, components: nil), confirmedFrom: MapFixture.date("2024-01-01"),
        former: [FormerHome(place: HomePlace(center: hamburg, components: nil), until: MapFixture.date("2022-06-15")),
                 FormerHome(place: HomePlace(center: berlin, components: nil), until: MapFixture.date("2024-01-01"))]
    )

    /// Two days near the flat in Berlin, then Dresden and Prague. The user moved in on the 15th: in the middle of the trip, or
    /// (`leavingLater`) the day it went on from there.
    @Test(arguments: [false, true]) func theFlatMovedIntoOnTheTripStaysPrivate(leavingLater: Bool) throws {
        var home = MapFixture.everyday("hh", from: "2022-01-01", to: "2022-06-09", at: Self.hamburg, country: "DE", everyNthDay: 2)
        home += MapFixture.everyday("b", from: "2022-06-21", to: "2023-12-30", at: Self.berlin, country: "DE", everyNthDay: 3)
        home += MapFixture.everyday("m", from: "2024-01-02", to: "2026-11-20", at: Self.munich, country: "DE", everyNthDay: 3)
        for index in home.indices { home[index].atHome = true }
        let nearTheFlat = AzimuthalEquidistantProjection(center: Self.berlin).unproject(x: 2_500, y: 1_500)
        func stay(_ town: String, _ place: GeoCoordinate, _ times: [(Int, Int)], country: String = "DE") -> [AssetFacts] {
            times.flatMap { MapFixture.burst("\(town)-\($0)-\($1)", count: 6, at: place, day: "2022-06-\($0)", hour: $1, country: country, town: town) }
        }
        let inBerlin = [(12, 9), (12, 18), (13, 9), (13, 18)], inDresden = [(15, 19), (16, 9)]
        var away = stay("Schwerin", MapFixture.at(53.6355, 11.4012), [(11, 12)])
            + stay("Berlin", nearTheFlat, leavingLater ? inBerlin + [(14, 9), (14, 18)] : inBerlin)
            + stay("Dresden", MapFixture.at(51.0504, 13.7373), leavingLater ? [(15, 13)] + inDresden : [(14, 11), (14, 19)] + inDresden)
            + stay("Prag", MapFixture.at(50.0755, 14.4378), [(17, 13), (17, 19), (18, 9), (18, 18)], country: "CZ")
        // What belongs to the trip is for the trip detection to say.
        let trip = try #require(TripDetector().detect(in: (home + away).map(\.asset), home: Self.settings)
            .first { $0.start >= MapFixture.date("2022-06-10") && $0.start < MapFixture.date("2022-06-20") })
        let members = Set(trip.geotaggedAssetIDs)
        #expect(members.contains { $0.rawValue.hasPrefix("Berlin") })
        for index in away.indices {
            if members.contains(away[index].id) { away[index].tripID = trip.id } else { away[index].atHome = true }
        }
        let input = MapInput(facts: home + away, trips: [trip], homeSettings: Self.settings, detectedHome: nil,
                             calendar: MapFixture.calendar, now: MapFixture.date("2026-12-23"))
        let summary = MapSummary.make(input).summary
        let shown = try #require(summary.trip(trip.id))
        let homes = try #require(summary.homes(of: shown))
        let film = try FilmExactPlaceTests.Film(trip.id, of: input)
        func nearest(_ homes: [GeoCoordinate]) -> Double {
            film.asks(homes: homes).flatMap { [$0.from, $0.to] }.map { GeoMath.distance($0, Self.berlin) }.min() ?? .infinity
        }
        #expect(nearest(homes) > MapHome.maximumRoundingMeters)
        // Only with the homes of its first day and of today it asked, 3 km beside the flat.
        #expect(nearest([Self.hamburg, Self.munich].map(MapHome.rounded)) < MapHome.maximumRoundingMeters)
    }

    /// The homes that held from a month before a trip to a month after it; "bis" without "von" reads from the first photo on.
    @Test func theHomesAroundATrip() {
        func around(_ start: String, _ end: String) -> Set<GeoCoordinate> {
            Set(MapHome.chosen(from: MapFixture.date(start), to: MapFixture.date(end), settings: Self.settings))
        }
        let (hamburg, berlin, munich) = (MapHome.rounded(Self.hamburg), MapHome.rounded(Self.berlin), MapHome.rounded(Self.munich))
        #expect(around("2022-06-11", "2022-06-18") == [hamburg, berlin])
        #expect(around("2022-07-10", "2022-07-12") == [hamburg, berlin])
        #expect(around("2022-08-10", "2022-08-12") == [berlin])
        #expect(around("2023-12-10", "2023-12-12") == [berlin, munich])
        #expect(around("2025-05-01", "2025-05-08") == [munich])
        #expect(MapHome.chosen(from: .distantPast, to: .distantFuture, settings: HomeSettings()).isEmpty)
        #expect(MapHome.chosen(from: .distantPast, to: .distantFuture, settings: HomeSettings(mode: .none)).isEmpty)
    }
}
