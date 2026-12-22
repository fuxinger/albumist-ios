import Foundation
import Testing
@testable import AlbumistCore
import AlbumistWorldMap
import AlbumistTestSupport

/// Photos at sea and on islands with a country code of their own (BEFUNDE Z313, Z349; E30-92, E30-106 rule 4).
///
/// The thirty points and what is expected of them were written down before the change by another strand: research
/// `kampagnen/linux/meer-v1.json` version 2 (main 9958a28e), with `MEER.md`.
@Suite("Photos at sea and overseas")
struct SeaPlaceTests {
    static let map: OfflineWorldMap = {
        do { return try WorldMapResource.load() } catch { fatalError("the map of the app: \(error)") }
    }()

    /// What becomes of a photo when the search answers without a country: `done` without one, `country` of the map, `open`
    /// (asked for later), `disputed` (its area's name, no country).
    enum Expected: Equatable, Sendable { case done, country(String), open, disputed }

    struct Point: Sendable, CustomTestStringConvertible {
        var id: Int, name: String, lat: Double, lon: Double, expected: Expected
        var testDescription: String { "\(id) \(name)" }
        var place: GeoCoordinate { GeoCoordinate(latitude: lat, longitude: lon) }
    }

    static let points: [Point] = [
        Point(id: 1, name: "Atlantik", lat: 0, lon: -30, expected: .done),
        Point(id: 2, name: "Südpazifik", lat: -32, lon: -130, expected: .done),
        Point(id: 3, name: "Indischer Ozean", lat: -20, lon: 80, expected: .done),
        Point(id: 4, name: "Nordsee", lat: 57, lon: 3, expected: .done),
        Point(id: 5, name: "Ionisches Meer", lat: 36, lon: 18, expected: .done),
        Point(id: 6, name: "Karibik", lat: 15, lon: -70, expected: .done),
        Point(id: 7, name: "Nordatlantik, Flug", lat: 50, lon: -30, expected: .done),
        Point(id: 8, name: "Datumsgrenze West", lat: 32, lon: 179.99, expected: .done),
        Point(id: 9, name: "Datumsgrenze Ost", lat: 32, lon: -179.99, expected: .done),
        Point(id: 10, name: "Ekofisk", lat: 56.533, lon: 3.2167, expected: .done),
        Point(id: 11, name: "Dover, Hafenausfahrt", lat: 51.119, lon: 1.338, expected: .country("GB")),
        Point(id: 12, name: "Calais, vor der Hafeneinfahrt", lat: 50.997, lon: 1.847, expected: .open),
        Point(id: 13, name: "Konstanz vor Staad", lat: 47.668, lon: 9.205, expected: .open),
        Point(id: 14, name: "Hamburg, Landungsbrücken", lat: 53.544, lon: 9.97, expected: .country("DE")),
        Point(id: 15, name: "Marseille, Alter Hafen", lat: 43.295, lon: 5.374, expected: .country("FR")),
        Point(id: 16, name: "Warnemünde, Westmole", lat: 54.182, lon: 12.086, expected: .country("DE")),
        Point(id: 17, name: "Porto, Douromündung", lat: 41.141, lon: -8.678, expected: .country("PT")),
        Point(id: 18, name: "Rockall", lat: 57.596306, lon: -13.687306, expected: .open),
        Point(id: 19, name: "Düne bei Helgoland", lat: 54.185, lon: 7.885, expected: .open),
        Point(id: 20, name: "Bodensee", lat: 47.6, lon: 9.4, expected: .open),
        Point(id: 21, name: "Genfersee", lat: 46.45, lon: 6.5, expected: .open),
        Point(id: 22, name: "Ontariosee", lat: 43.6, lon: -78.5, expected: .country("US")),
        Point(id: 23, name: "Antarktis, Inland", lat: -89, lon: 0, expected: .country("AQ")),
        Point(id: 24, name: "Antarktis, Rossregion", lat: -79, lon: 160, expected: .country("AQ")),
        Point(id: 25, name: "Krim", lat: 44.495, lon: 34.166, expected: .disputed),
        Point(id: 26, name: "Westsahara", lat: 27.15, lon: -13.2, expected: .disputed),
        Point(id: 27, name: "Taiwan", lat: 25.04, lon: 121.56, expected: .disputed),
        Point(id: 28, name: "Kosovo", lat: 42.66, lon: 21.16, expected: .disputed),
        Point(id: 29, name: "Nordzypern", lat: 35.337, lon: 33.32, expected: .disputed),
        Point(id: 30, name: "vor Jalta", lat: 44.46, lon: 34.17, expected: .disputed),
    ]

    struct Result {
        var saved: [AssetID: ResolvedPlace] = [:]
        var outcome = PlaceResolutionService.Outcome()
        var asked = 0
    }

    /// Two runs over five photos at `place` with one cache, as an analysis and the night after it.
    static func twoRuns(at place: GeoCoordinate, _ answer: PlaceComponents) async throws -> [Result] {
        let cache = MemoryPlaceCache()
        let ids = (0..<5).map { AssetID("s-\($0)") }
        var results: [Result] = []
        var known: [AssetID: ResolvedPlace] = [:]
        for _ in 1...2 {
            let geocoder = FakeGeocoder(answers: [(place, answer)])
            let saved = LockedPlaces()
            let service = PlaceResolutionService(
                map: map, geocoder: geocoder, cache: cache,
                policy: PlaceResolutionPolicy(deepestLevel: .locality, onlineAllowed: true, language: .german),
                throttle: .apple, time: ManualTime().source
            )
            let requests = ids.filter { known[$0]?.components.locality == nil }.map {
                PlaceResolutionService.Request(assetID: $0, coordinate: place, priority: 0, hasCountry: known[$0]?.components.isoCountryCode != nil)
            }
            let outcome = try await service.resolve(requests) { await saved.add($0) }
            known.merge(await saved.places) { $1 }
            results.append(Result(saved: await saved.places, outcome: outcome, asked: geocoder.calls.count))
        }
        return results
    }

    actor LockedPlaces {
        var places: [AssetID: ResolvedPlace] = [:]
        func add(_ batch: [AssetID: ResolvedPlace]) { places.merge(batch) { $1 } }
    }

    /// Apple's answer at sea has the sea's name and a time zone but no country (as assumed since 17.12.2026, not seen on a
    /// device yet). Asked again it would say the same, and nobody asks again: the answer is in the cache.
    @Test(arguments: points)
    func anAnswerWithoutACountry(point: Point) async throws {
        let answer = PlaceComponents(ocean: "Meer", timeZoneIdentifier: "Etc/UTC")
        let runs = try await Self.twoRuns(at: point.place, answer)
        let codes = Set(runs[0].saved.values.map(\.components.isoCountryCode))
        switch point.expected {
        case .done:
            for run in runs { #expect(run.outcome.pendingOnline.isEmpty && run.outcome.withoutCountry.count == 5) }
            #expect(runs[0].asked == 1 && runs[1].asked == 0 && codes.isEmpty)
        case .open:
            // Two islands are on no map of the app (Rockall, 400 km out, and Helgoland): a search that names only the sea
            // there is believed. Any name on land keeps the photo open (`anAnswerWithANameOnLandStaysOpen`).
            let unknown = point.id == 18 || point.id == 19
            #expect(runs[1].outcome.pendingOnline.count == (unknown ? 0 : 5) && runs[1].outcome.withoutCountry.count == (unknown ? 5 : 0))
        case .country(let code): #expect(codes == [code])
        case .disputed: #expect(codes == [nil] && runs[1].outcome.pendingOnline.isEmpty)
        }
    }

    /// The two islands the map does not know: with a name on land and no country the search is asked again.
    @Test(arguments: [17, 18]) func anAnswerWithANameOnLandStaysOpen(index: Int) async throws {
        let runs = try await Self.twoRuns(at: Self.points[index].place, PlaceComponents(locality: "Insel", ocean: "Meer"))
        #expect(runs[1].outcome.pendingOnline.count == 5 && runs[1].saved.isEmpty)
    }

    /// Any country the search names at sea is taken, as before.
    @Test func anAnswerWithACountryAtSeaIsTaken() async throws {
        let runs = try await Self.twoRuns(at: Self.points[3].place, PlaceComponents(isoCountryCode: "NO", country: "Norwegen", locality: "Ekofisk"))
        #expect(Set(runs[0].saved.values.map(\.components.isoCountryCode)) == ["NO"])
        #expect(runs[0].outcome.pendingOnline.isEmpty && runs[0].outcome.withoutCountry.isEmpty)
    }

    @Test func openWaterBeginsThreeKilometresFromTheCoast() {
        // West of Sylt: 64 km per degree.
        for (km, open) in [(1.0, false), (2.5, false), (3.5, true), (10.0, true)] {
            let shore = 8.2912 // The map's own coast at 54.9° north.
            #expect(Self.map.isOpenWater(GeoCoordinate(latitude: 54.9, longitude: shore - km / 64.0)) == open, "\(km) km")
        }
        #expect(!Self.map.isOpenWater(GeoCoordinate(latitude: 48.137, longitude: 11.575)))
        #expect(!Self.map.isOpenWater(GeoCoordinate(latitude: 44.46, longitude: 34.17)), "disputed waters")
    }

    // MARK: Overseas

    /// An island with a code of its own, its town and the country it belongs to.
    struct Island: Sendable, CustomTestStringConvertible {
        var code: String, town: String, lat: Double, lon: Double, mother: String
        var testDescription: String { "\(code) \(town)" }
    }

    static let overseas: [Island] = [
        Island(code: "GP", town: "Pointe-à-Pitre", lat: 16.2411, lon: -61.5331, mother: "FR"),
        Island(code: "MQ", town: "Fort-de-France", lat: 14.6089, lon: -61.0733, mother: "FR"),
        Island(code: "RE", town: "Saint-Denis", lat: -20.8823, lon: 55.4504, mother: "FR"),
        Island(code: "YT", town: "Mamoudzou", lat: -12.7794, lon: 45.2272, mother: "FR"),
        Island(code: "GF", town: "Cayenne", lat: 4.9333, lon: -52.3333, mother: "FR"),
        Island(code: "BQ", town: "Kralendijk", lat: 12.15, lon: -68.2667, mother: "NL"),
        Island(code: "BQ", town: "Oranjestad", lat: 17.4811, lon: -62.9861, mother: "NL"),
        Island(code: "BQ", town: "The Bottom", lat: 17.626, lon: -63.249, mother: "NL"),
        Island(code: "SJ", town: "Longyearbyen", lat: 78.2186, lon: 15.6401, mother: "NO"),
        Island(code: "SJ", town: "Olonkinbyen", lat: 70.9221, lon: -8.7187, mother: "NO"),
        Island(code: "CC", town: "West Island", lat: -12.1568, lon: 96.8225, mother: "AU"),
        Island(code: "CX", town: "Weihnachtsinsel", lat: -10.47, lon: 105.63, mother: "AU"),
        Island(code: "TK", town: "Atafu", lat: -8.565, lon: -172.49, mother: "NZ"),
    ]

    @Test(arguments: overseas)
    func anIslandWithItsOwnCodeIsACountryOfItsOwn(island: Island) async throws {
        let place = GeoCoordinate(latitude: island.lat, longitude: island.lon)
        let match = Self.map.lookup(place)
        #expect(match.country?.isoCode == island.code)
        // Whichever code Apple gives there, its own or the mother country's: one country, and the town stays.
        for code in [island.code, island.mother] {
            let runs = try await Self.twoRuns(at: place, PlaceComponents(isoCountryCode: code, country: code, locality: island.town))
            let places = runs[0].saved.values.map(\.components)
            #expect(Set(places.map(\.isoCountryCode)) == [island.code] && Set(places.map(\.locality)) == [island.town], "\(code)")
            #expect(Set(places.map(\.country)) == [match.country?.nameDE])
            #expect(runs[0].outcome.pendingOnline.isEmpty && runs[1].outcome.pendingOnline.isEmpty)
        }
    }

    /// The mother countries keep all else: their own overseas regions without a code (the Canaries, Hawaii, the Azores) and
    /// their main land.
    @Test(arguments: [(43.2965, 5.3698, "FR"), (41.9192, 8.7386, "FR"), (52.3676, 4.9041, "NL"), (59.9139, 10.7522, "NO"), (68.1, 13.6, "NO"),
                      (28.1235, -15.4363, "ES"), (21.3069, -157.8583, "US"), (37.7412, -25.6756, "PT"), (-36.8485, 174.7633, "NZ")])
    func theMotherCountriesKeepTheRest(lat: Double, lon: Double, code: String) {
        #expect(Self.map.lookup(GeoCoordinate(latitude: lat, longitude: lon)).country?.isoCode == code)
    }

    /// At a coast or a border the map leaves the country to the search, but names it: by the country itself, not by a speck
    /// of the same code (Clipperton Island for France, Ashmore and Cartier Islands for Australia, Baikonur for Kazakhstan).
    @Test(arguments: [("FR", "Frankreich", 43.6942, 7.2655, "Nizza"), ("AU", "Australien", -33.8908, 151.2790, "Sydney"),
                      ("KZ", "Kasachstan", 42.955, 71.30, "Taras"), ("SO", "Somalia", 2.0330, 45.3480, "Mogadischu"),
                      ("BR", "Brasilien", -22.9868, -43.1890, "Rio de Janeiro"), ("CY", "Republik Zypern", 34.6700, 33.0440, "Limassol")])
    func aCountryIsNamedAfterItselfWhereTheMapIsUnsure(code: String, name: String, lat: Double, lon: Double, town: String) async throws {
        #expect(Self.map.country(code: code)?.nameDE == name)
        let runs = try await Self.twoRuns(at: GeoCoordinate(latitude: lat, longitude: lon), PlaceComponents(isoCountryCode: code, country: "x", locality: town))
        #expect(Set(runs[0].saved.values.map(\.components.country)) == [name] && Set(runs[0].saved.values.map(\.components.locality)) == [town])
    }

    /// Across a real border an answer stays borrowed: a photo in Hong Kong never gets a town of Shenzhen.
    @Test func aTownFromAcrossABorderIsStillDropped() async throws {
        let hongKong = GeoCoordinate(latitude: 22.3193, longitude: 114.1694)
        let runs = try await Self.twoRuns(at: hongKong, PlaceComponents(isoCountryCode: "CN", country: "China", locality: "Shenzhen"))
        #expect(Set(runs[0].saved.values.map(\.components.isoCountryCode)) == ["HK"])
        #expect(runs[0].saved.values.allSatisfy { $0.components.locality == nil } && runs[0].outcome.pendingOnline.count == 5)
        for (area, mother) in OfflineWorldMap.motherCountry { #expect(area != "HK" && area != "MO" && area != mother) }
    }
}
