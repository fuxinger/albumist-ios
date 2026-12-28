import Foundation
import Testing
import AlbumistCore
import AlbumistTestSupport
@testable import AlbumistMap

/// What the world map says under a trip without a film (Z699, found on 28.12.2026 with real libraries): „Alles an einem Ort“ stood
/// under every such trip, also under a round trip with two photos in each town.
@Suite("Why a trip has a story instead of a film")
struct TripStoryReasonTests {
    static let florenz = MapFixture.at(43.7696, 11.2558), fiesole = MapFixture.at(43.8066, 11.2936)
    /// Four days in Tuscany, two towns a day.
    static let towns: [(name: String, at: GeoCoordinate)] = [
        ("Florenz", florenz), ("Pisa", MapFixture.at(43.7228, 10.4017)), ("Lucca", MapFixture.at(43.8430, 10.5027)),
        ("Volterra", MapFixture.at(43.4016, 10.8610)), ("San Gimignano", MapFixture.at(43.4677, 11.0431)), ("Siena", MapFixture.at(43.3188, 11.3308)),
        ("Montepulciano", MapFixture.at(43.0990, 11.7870)), ("Arezzo", MapFixture.at(43.4633, 11.8796)),
    ]

    static func geometry(_ facts: [AssetFacts]) -> TripGeometry {
        let id = AlbumistID("reise"), members = MapFixture.members(facts, of: id)
        return TripGeometry.build(trip: MapFixture.trip(id, members), facts: members, airborne: [], timeZone: MapFixture.utc)
    }

    static func roundTrip(perTown count: Int) -> TripGeometry {
        geometry(towns.enumerated().flatMap { index, town in
            MapFixture.burst(town.name, count: count, at: town.at, day: "2024-05-1\(index / 2)", hour: index.isMultiple(of: 2) ? 9 : 15,
                             country: "IT", town: town.name)
        })
    }

    @Test func aRoundTripWithTwoPhotosInEachTownIsNotOnePlace() {
        let two = Self.roundTrip(perTown: 2)
        #expect(two.photoCount == 16 && two.places.isEmpty)
        #expect(TripFilm(geometry: two).kind == .photoStory)
        #expect(!TripFilm.isAllInOnePlace(two))
        // Pisa and Montepulciano lie about 131 km apart.
        #expect((120_000...140_000).contains(two.photoSpanMeters), "\(two.photoSpanMeters)")
        // One photo more in each town, and there is a film.
        #expect(TripFilm(geometry: Self.roundTrip(perTown: 3)).kind == .film)
    }

    /// One town with enough photos for a stop and two photos far away: no film, and not one place either.
    @Test func aDayOutWithTwoPhotosIsNotOnePlace() {
        let geometry = Self.geometry(MapFixture.burst("florenz", count: 40, at: Self.florenz, day: "2024-05-10", country: "IT", town: "Florenz")
            + MapFixture.burst("siena", count: 2, at: Self.towns[5].at, day: "2024-05-11", country: "IT", town: "Siena"))
        #expect(geometry.places.count == 1 && TripFilm(geometry: geometry).kind == .photoStory)
        #expect(!TripFilm.isAllInOnePlace(geometry))
    }

    @Test func aTownAndItsSurroundingsAreOnePlace() {
        let town = Self.geometry(MapFixture.burst("florenz", count: 12, at: Self.florenz, day: "2024-05-10", country: "IT", town: "Florenz")
            + MapFixture.burst("fiesole", count: 5, at: Self.fiesole, day: "2024-05-11", country: "IT", town: "Fiesole"))
        #expect(TripFilm(geometry: town).kind == .photoStory)
        #expect(TripFilm.isAllInOnePlace(town))
        // Just inside and just outside the largest station radius.
        for (km, together) in [(24.0, true), (26.0, false)] {
            let far = Self.geometry(MapFixture.burst("a", count: 5, at: Self.florenz, day: "2024-05-10", jitterMeters: 0)
                + [MapFixture.photo("b", at: MapFixture.date("2024-05-11"), TripFilmTests.east(of: Self.florenz, km: km))])
            #expect(TripFilm.isAllInOnePlace(far) == together, "\(km) km: \(far.photoSpanMeters)")
        }
    }

    /// Only photos the map draws count: none at home, none out of a plane window.
    @Test func photosAtHomeAndInFlightDoNotCount() {
        let town = MapFixture.burst("florenz", count: 12, at: Self.florenz, day: "2024-05-10", country: "IT", town: "Florenz")
        let home = MapFixture.photo("daheim", at: MapFixture.date("2024-05-09"), MapFixture.at(52.52, 13.40), atHome: true)
        let window = MapFixture.photo("fenster", at: MapFixture.date("2024-05-09").addingTimeInterval(7_200), MapFixture.at(47.4, 12.3))
        let id = AlbumistID("reise"), members = MapFixture.members(town + [home, window], of: id)
        let geometry = TripGeometry.build(trip: MapFixture.trip(id, members), facts: members, airborne: [window.id], timeZone: MapFixture.utc)
        #expect(TripFilm.isAllInOnePlace(geometry) && geometry.photoSpanMeters < 1_000, "\(geometry.photoSpanMeters)")
        #expect(Self.geometry([home]).photoSpanMeters == 0)
    }

    /// The sheet of the world map asks before it says so; the App does not build on Linux.
    @Test func theSheetSaysWhatIsTrue() throws {
        let sheet = AppSource.code(try AppSource.read("App/Albumist/Map/World/WorldMapSheet.swift"))
        #expect(sheet.contains("case .photoStory:\n            whyAStory(trip)"))
        let list = try #require(AppSource.body(of: "func whyAStory(_ trip: MapTrip) -> some View",
                                               in: try AppSource.read("App/Albumist/Map/World/WorldMapSheet+Play.swift")))
        let asks = try #require(list.range(of: "TripFilm.isAllInOnePlace(trip.geometry)")), says = try #require(list.range(of: "\"Alles an einem Ort"))
        #expect(asks.upperBound < says.lowerBound)
        #expect(list.contains(": \"Für einen Film gibt es zu wenige Orte mit genug Fotos"))
    }
}
