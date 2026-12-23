import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistMap
import AlbumistStore
import AlbumistTestSupport

/// What makes two places one town is decided once, by `TownKeys` (Z375: one name, one country, photos near each other), and the language
/// towns are named in by the library (Z471). Both at once: the iPhone changes its language between two visits to a town that lies in two
/// regions, and to two towns of one name far apart. The albums, the passport and the map say the same.
@Suite("A town in two regions, across a change of the iPhone's language (Z375, Z471)")
struct TownNameAndKeyTests {
    typealias Language = TownLanguageTests
    typealias Run = AlbumNameLanguageTests.Run

    static let marina = TownKeysRunTests.marina, changi = TownKeysRunTests.changi
    static let onTheMain = GeoCoordinate(latitude: 50.1109, longitude: 8.6821), onTheOder = GeoCoordinate(latitude: 52.3471, longitude: 14.5506)

    /// Home in Munich. Before the change a week in one part of Singapur and two in Frankfurt am Main, after it one in the other part and
    /// two in Frankfurt (Oder), and a day outside of these trips in each.
    static let library: (before: [AssetSnapshot], after: [AssetSnapshot]) = {
        var lib = LibraryBuilder()
        func half(_ year: Int, _ singapore: GeoCoordinate, _ frankfurt: GeoCoordinate) {
            let week = ("\(year)-03-10", "\(year)-03-16"), later = [("\(year)-01-20", "\(year)-01-26"), ("\(year)-06-10", "\(year)-06-16")]
            let day = "\(year)-04-20", other = "\(year)-05-20"
            _ = lib.daily(from: "\(year)-01-01", to: "\(year)-06-30", at: Fixture.Places.munichHome, perDay: 1,
                          skipping: [week, (day, day), (other, other)] + later)
            _ = lib.daily(from: week.0, to: week.1, at: singapore, perDay: 6, hour: 10)
            for week in later { _ = lib.daily(from: week.0, to: week.1, at: frankfurt, perDay: 6, hour: 10) }
            TownKeysRunTests.passing([(day, singapore), (other, frankfurt)], &lib)
        }
        half(2025, marina, onTheMain)
        let before = lib.assets
        half(2026, changi, onTheOder)
        return (before, lib.assets)
    }()

    static func geocoder() -> FakeGeocoder {
        func answers(_ german: Bool) -> [(GeoCoordinate, PlaceComponents)] {
            let germany = german ? "Deutschland" : "Germany"
            let singapore = PlaceComponents(isoCountryCode: "SG", country: german ? "Singapur" : "Singapore", administrativeArea: "SG",
                                            locality: german ? "Singapur" : "Singapore")
            return [(marina, singapore), (changi, singapore),
                    (Fixture.Places.munichHome, .init(isoCountryCode: "DE", country: germany, administrativeArea: german ? "Bayern" : "Bavaria",
                                                      locality: german ? "München" : "Munich")),
                    (onTheMain, .init(isoCountryCode: "DE", country: germany, administrativeArea: german ? "Hessen" : "Hesse", locality: "Frankfurt")),
                    (onTheOder, .init(isoCountryCode: "DE", country: germany, administrativeArea: "Brandenburg", locality: "Frankfurt"))]
        }
        return FakeGeocoder(answers: answers(true), englishAnswers: answers(false))
    }

    static func start(_ assets: [AssetSnapshot], in language: TitleLanguage, over store: AlbumistStore? = nil) async throws -> Run {
        let run = try AlbumNameLanguageTests.run(assets, geocoder: geocoder(), levels: [.country, .locality], store: store, language: language)
        if await run.pipeline.suggestionsAreInAnotherLanguage() { _ = try await run.pipeline.resuggest(always: true) }
        #expect(try await run.pipeline.run().isComplete)
        return run
    }

    @Test(arguments: TitleLanguage.allCases) func theAlbumsThePassportAndTheMapAgree(first: TitleLanguage) async throws {
        let before = try await Self.start(Self.library.before, in: first)
        let run = try await Self.start(Self.library.after, in: Language.other(first), over: before.store)
        let singapore = first == .german ? "Singapur" : "Singapore"

        // One town in two regions with one name and one key; two of one name far apart, each with its own.
        #expect(try await Language.towns(run) == [singapore, "Frankfurt", first == .german ? "München" : "Munich"])
        #expect(try await TownKeysRunTests.towns(run, "SG").count == 1)
        #expect(try await TownKeysRunTests.towns(run, "DE").count == 3)

        let snapshot = try #require(try await run.pipeline.latestProposals())
        let albums = (snapshot.proposals + snapshot.dismissed).filter { $0.kind == .placeCollection(.locality) }
        let photos = { (places: [GeoCoordinate]) in
            Set(Self.library.after.filter { asset in
                asset.usableLocation.map { taken in places.contains { GeoMath.distance($0, taken) < 5_000 } } ?? false
            }.map(\.id))
        }
        #expect(albums.count == 3, "\(albums.map { "\($0.title) \($0.assetIDs.count)" })")
        #expect(albums.filter { $0.title.hasPrefix(singapore) }.map(\.assetIDs) == [photos([Self.marina, Self.changi])])
        #expect(Set(albums.filter { $0.title.hasPrefix("Frankfurt") }.map(\.assetIDs)) == [photos([Self.onTheMain]), photos([Self.onTheOder])])

        // The passport's count and the map's. Both count a name once per country, so the two far ones are one there (an open finding).
        let trips = try #require(try await run.store.value([Trip].self, forKey: AnalysisPipeline.Key.trips))
        let facts = try await run.pipeline.currentFacts(), home = try await run.pipeline.detectedHome(), now = Fixture.date("2026-11-18 06:00")
        let counted = TravelCount.make(TravelCountInput(facts: facts, trips: trips, detectedHome: home, now: now)).towns
        let map = MapSummary.make(MapInput(facts: facts, trips: trips, homeSettings: HomeSettings(), detectedHome: home, calendar: Fixture.calendar,
                                           now: now)).summary
        #expect(counted.filter { $0.country == "SG" }.map(\.name) == [singapore])
        #expect(map.numbers.cities == counted.count)
    }
}
