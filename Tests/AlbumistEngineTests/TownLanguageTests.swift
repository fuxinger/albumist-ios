import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistMap
import AlbumistStore
import AlbumistTestSupport

/// A town has one name, whatever language the iPhone was in when its photos were looked up (Z471; second check of the language of album
/// names, 23.12.2026): since Z430 a new start asked Apple in the new language, so a town the library knew got a second name where new
/// photos lay in another cell. „Rom“ and „Rome“ counted as two towns, and the home town was offered as an album under its other name.
@Suite("Language of album names: a town keeps its one name (Z471)")
struct TownLanguageTests {
    typealias Run = AlbumNameLanguageTests.Run

    /// Four towns of a trip through Tuscany, the first close to the border with Umbria.
    static let tuscany: [Stop] = [
        Stop(place: GeoCoordinate(latitude: 43.2200, longitude: 12.0000), town: "Cortona"),
        Stop(place: GeoCoordinate(latitude: 43.3188, longitude: 11.3308), town: "Siena"),
        Stop(place: GeoCoordinate(latitude: 43.7228, longitude: 10.4017), town: "Pisa"),
        Stop(place: GeoCoordinate(latitude: 43.4633, longitude: 11.8796), town: "Arezzo"),
    ]

    struct Stop { var place: GeoCoordinate, town: String }

    /// A day in each of them.
    static func tour() -> [AssetSnapshot] {
        tuscany.enumerated().flatMap { later("tour\($0)", from: "2026-11-0\($0 + 2)", to: "2026-11-0\($0 + 2)", at: $1.place) }
    }

    /// As Apple answers: country, region and town in the language asked for. `stops`: also for these towns.
    static func geocoder(stops: [Stop] = []) -> FakeGeocoder {
        typealias Places = Fixture.Places
        return FakeGeocoder(answers: stops.map {
            ($0.place, .init(isoCountryCode: "IT", country: "Italien", administrativeArea: "Toskana", locality: $0.town))
        } + [
            (Places.munichHome, .init(isoCountryCode: "DE", country: "Deutschland", administrativeArea: "Bayern", locality: "München")),
            (Places.rome, .init(isoCountryCode: "IT", country: "Italien", administrativeArea: "Latium", locality: "Rom")),
            (Places.naples, .init(isoCountryCode: "IT", country: "Italien", administrativeArea: "Kampanien", locality: "Neapel")),
        ], englishAnswers: stops.map {
            ($0.place, .init(isoCountryCode: "IT", country: "Italy", administrativeArea: "Tuscany", locality: $0.town))
        } + [
            (Places.munichHome, .init(isoCountryCode: "DE", country: "Germany", administrativeArea: "Bavaria", locality: "Munich")),
            (Places.rome, .init(isoCountryCode: "IT", country: "Italy", administrativeArea: "Lazio", locality: "Rome")),
            (Places.naples, .init(isoCountryCode: "IT", country: "Italy", administrativeArea: "Campania", locality: "Naples")),
        ])
    }

    /// Other cells of the towns the library knows.
    static let park = GeoCoordinate(latitude: 48.1642, longitude: 11.6056), southRome = GeoCoordinate(latitude: 41.8330, longitude: 12.4700)

    /// Daily life in Munich and a week in Rome; later a second week in another part of Rome and lunches in a park at home.
    static let library: (before: [AssetSnapshot], after: [AssetSnapshot]) = {
        var lib = LibraryBuilder()
        _ = lib.daily(from: "2025-01-01", to: "2026-08-09", at: Fixture.Places.munichHome, perDay: 1, skipping: [("2025-05-10", "2025-05-17")])
        _ = lib.daily(from: "2025-05-10", to: "2025-05-17", at: Fixture.Places.rome, perDay: 4, hour: 10)
        let before = lib.assets
        _ = lib.daily(from: "2026-08-10", to: "2026-08-17", at: southRome, perDay: 5, hour: 10)
        _ = lib.daily(from: "2026-08-19", to: "2026-10-31", at: Fixture.Places.munichHome, perDay: 1, hour: 19)
        _ = lib.daily(from: "2026-09-01", to: "2026-10-20", at: park, perDay: 1, hour: 12)
        return (before, lib.assets)
    }()

    /// Photos of a trip after `library`, under ids of their own.
    static func later(_ name: String, from: String, to: String, at place: GeoCoordinate) -> [AssetSnapshot] {
        var lib = LibraryBuilder()
        _ = lib.daily(from: from, to: to, at: place, perDay: 4, hour: 10)
        return lib.assets.map { asset in
            var asset = asset
            asset.id = AssetID("\(name)-\(asset.id.rawValue)")
            return asset
        }
    }

    static func names(_ language: TitleLanguage) -> Set<String> { language == .german ? ["München", "Rom"] : ["Munich", "Rome"] }

    static func other(_ language: TitleLanguage) -> TitleLanguage { language == .german ? .english : .german }

    /// The app started in `language` over `store`, as it does: the suggestions named anew if need be, then a run.
    static func start(_ assets: [AssetSnapshot], in language: TitleLanguage, over store: AlbumistStore? = nil, stops: [Stop] = []) async throws -> Run {
        let run = try AlbumNameLanguageTests.run(assets, geocoder: geocoder(stops: stops), levels: [.country, .locality], store: store, language: language)
        if await run.pipeline.suggestionsAreInAnotherLanguage() { _ = try await run.pipeline.resuggest(always: true) }
        #expect(try await run.pipeline.run().isComplete)
        return run
    }

    static func towns(_ run: Run) async throws -> Set<String> { Set(try await run.store.places().values.compactMap(\.components.locality)) }

    static func countries(_ run: Run) async throws -> Set<String> { Set(try await run.store.places().values.compactMap(\.components.country)) }

    /// The one count of the passport and „Reisen“.
    static func counted(_ run: Run) async throws -> [String] {
        let trips = try await run.store.value([Trip].self, forKey: AnalysisPipeline.Key.trips) ?? []
        let input = TravelCountInput(facts: try await run.pipeline.currentFacts(), trips: trips, detectedHome: try await run.pipeline.detectedHome(),
                                     now: Fixture.date("2026-11-18 06:00"))
        return TravelCount.make(input).towns.map(\.name).sorted()
    }

    @Test("The iPhone changes its language between two trips to one town: one town, no album for the home town, the albums in the new language",
          arguments: TitleLanguage.allCases)
    func oneTownAcrossTheSwitch(first: TitleLanguage) async throws {
        let before = try await Self.start(Self.library.before, in: first)
        #expect(try await Self.towns(before) == Self.names(first))
        let after = try await Self.start(Self.library.after, in: Self.other(first), over: before.store)
        #expect(try await Self.towns(after) == Self.names(first))
        #expect(try await Self.counted(after) == (first == .german ? ["Rom"] : ["Rome"]))
        // Countries, folders and months follow the iPhone (Z430); the park is all that is offered of the home town, as ever.
        #expect(try await Self.countries(after) == (first == .german ? ["Germany", "Italy"] : ["Deutschland", "Italien"]))
        #expect(try await AlbumNameLanguageTests.titles(after) == (first == .german
                ? ["Places/Frequent Place in München", "Trips/Italy/Rom, August 2026", "Trips/Italy/Rom, May 2025"]
                : ["Orte/Häufiger Ort in Munich", "Reisen/Italien/Rome, August 2026", "Reisen/Italien/Rome, Mai 2025"]))
        // And back again.
        let back = try await Self.start(Self.library.after, in: first, over: before.store)
        #expect(try await Self.towns(back) == Self.names(first))
    }

    @Test("„Analyse neu aufbauen“ asks for all towns in the language of album names", arguments: TitleLanguage.allCases)
    func rebuiltInTheNewLanguage(first: TitleLanguage) async throws {
        let store = try await Self.start(Self.library.before, in: first).store
        let run = try await Self.start(Self.library.after, in: Self.other(first), over: store)
        try await run.pipeline.resetAnalysis()
        #expect(try await run.pipeline.run().isComplete)
        #expect(try await Self.towns(run) == Self.names(Self.other(first)))
        #expect(try await Self.counted(run) == (first == .german ? ["Rome"] : ["Rom"]))
    }

    /// Every library analysed up to Build 109: nothing says in which language it asked. Its answers tell, also when the names of its
    /// countries were given in the new language already (`resuggest` at the start).
    @Test("A library from before keeps the language its towns are in", arguments: TitleLanguage.allCases)
    func aLibraryFromBefore(first: TitleLanguage) async throws {
        let store = try await Self.start(Self.library.before, in: first).store
        try await store.removeValue(forKey: AnalysisPipeline.Key.townLanguage)
        let run = try await Self.start(Self.library.after, in: Self.other(first), over: store)
        #expect(try await Self.towns(run) == Self.names(first))
        #expect(try await run.store.value(TitleLanguage.self, forKey: AnalysisPipeline.Key.townLanguage) == first)
    }

    /// A library that got both since Build 108: no town gets one more name, new towns come in the language most of it is in, and
    /// built anew it is in one.
    @Test("A library with towns in both languages gets no worse, and „Analyse neu aufbauen“ heals it")
    func aMixedLibrary() async throws {
        let store = try await Self.start(Self.library.before, in: .german).store
        // Build 108 asked for the second week in Rome and for the park in English.
        try await store.setValue(TitleLanguage.english, forKey: AnalysisPipeline.Key.townLanguage)
        let mixed = try await Self.start(Self.library.after, in: .english, over: store)
        #expect(try await Self.towns(mixed) == ["München", "Munich", "Rom", "Rome"])
        #expect(try await Self.counted(mixed) == ["Rom", "Rome"])
        // The finding: „Munich“ stood there as an album, although it is home. Since Z731 what was mostly taken at home is none.
        #expect(try await !AlbumNameLanguageTests.titles(mixed).contains { $0.hasPrefix("Trips/Germany") })
        try await store.removeValue(forKey: AnalysisPipeline.Key.townLanguage)

        let naples = Self.later("naples", from: "2026-11-02", to: "2026-11-08", at: Fixture.Places.naples)
        let run = try await Self.start(Self.library.after + naples, in: .english, over: store)
        let towns = try await Self.towns(run)
        #expect(towns.count == 5 && towns.isSuperset(of: ["München", "Munich", "Rom", "Rome"]), "\(towns)")
        try await run.pipeline.resetAnalysis()
        #expect(try await run.pipeline.run().isComplete)
        #expect(try await Self.towns(run) == ["Munich", "Rome", "Naples"])
        #expect(try await Self.counted(run) == ["Naples", "Rome"])
        #expect(try await !AlbumNameLanguageTests.titles(run).contains { $0.hasPrefix("Trips/Germany") })
    }

    /// The same library back in German: new photos where Build 108 asked in English get that answer, with the names of country and
    /// region the rest of the library has.
    @Test func anAnswerInTheOtherLanguageGetsTheCountryOfTheLibrary() async throws {
        let store = try await Self.start(Self.library.before, in: .german).store
        try await store.setValue(TitleLanguage.english, forKey: AnalysisPipeline.Key.townLanguage)
        #expect(try await Self.towns(Self.start(Self.library.after, in: .english, over: store)).count == 4)
        try await store.removeValue(forKey: AnalysisPipeline.Key.townLanguage)
        let again = Self.later("again", from: "2026-11-01", to: "2026-11-05", at: Self.southRome)
        let run = try await Self.start(Self.library.after + again, in: .german, over: store)
        #expect(try await Self.countries(run) == ["Deutschland", "Italien"])
        let places = try await run.store.places()
        #expect(again.allSatisfy { places[$0.id]?.components.administrativeArea == "Latium" })
    }

    /// Which language a mixed library stays in: the one of its home town, where most days with photos are, although a trip through many
    /// towns was asked for in the other (second check of Z471, M2: by cells, new photos at home came as „Munich“, an album of its own).
    @Test func theHomeTownDecidesInAMixedLibrary() async throws {
        let store = try await Self.start(Self.library.before, in: .german, stops: Self.tuscany).store
        try await store.setValue(TitleLanguage.english, forKey: AnalysisPipeline.Key.townLanguage)
        let assets = Self.library.before + Self.tour()
        _ = try await Self.start(assets, in: .english, over: store, stops: Self.tuscany)
        try await store.removeValue(forKey: AnalysisPipeline.Key.townLanguage)
        let park = Self.later("park", from: "2026-11-08", to: "2026-11-15", at: Self.park)
        let run = try await Self.start(assets + park, in: .german, over: store, stops: Self.tuscany)
        #expect(try await run.store.value(TitleLanguage.self, forKey: AnalysisPipeline.Key.townLanguage) == .german)
        #expect(try await !Self.towns(run).contains("Munich"))
        #expect(try await !AlbumNameLanguageTests.titles(run).contains { $0.contains("Deutschland") })
    }

    /// Close to the border of a region the map is not sure of it, so its name is Apple's, in the language of the towns: it is named as
    /// the albums are all the same (second check of Z471, M1: „Reisen/Italien/Tuscany, November 2026“).
    @Test(arguments: TitleLanguage.allCases)
    func aRegionAtItsBorderIsNamedAsTheAlbums(first: TitleLanguage) async throws {
        let border = PipelineTests.map.lookup(Self.tuscany[0].place)
        #expect(border.countryIsCertain && !border.regionIsCertain)
        let store = try await Self.start(Self.library.before, in: first).store
        let run = try await Self.start(Self.library.before + Self.tour(), in: Self.other(first), over: store, stops: Self.tuscany)
        let regions = Set(try await run.store.places().values.compactMap(\.components.administrativeArea))
        #expect(regions == (first == .german ? ["Bavaria", "Lazio", "Tuscany"] : ["Bayern", "Latium", "Toskana"]))
    }

    /// „Orte online genauer bestimmen“ off: no town yet, so none to stay with. The first lookup is in the language of album names then.
    @Test func theFirstLookupIsInTheLanguageOfThen() async throws {
        let store = try AlbumistStore(url: nil)
        let run = try AlbumNameLanguageTests.run(Self.library.before, geocoder: Self.geocoder(), levels: [.country, .locality], store: store)
        var settings = run.settings
        settings.privacy.allowOnlineGeocoding = false
        await run.pipeline.update(settings: settings)
        #expect(try await run.pipeline.run().isComplete)
        #expect(try await Self.towns(run).isEmpty)
        #expect(try await Self.towns(Self.start(Self.library.before, in: .english, over: store)) == ["Munich", "Rome"])
    }

    /// Which language the answers are in shows in the names of their countries, where the two languages differ.
    @Test func theAnswersTellTheirLanguage() {
        func answer(_ code: String, _ country: String?) -> PlaceComponents { PlaceComponents(isoCountryCode: code, country: country, locality: "Rom") }
        let map = PipelineTests.map
        #expect(map.language(ofMost: [answer("IT", "Italien"): 1, answer("DE", "Germany"): 1, answer("AT", "Österreich"): 1]) == .german)
        #expect(map.language(ofMost: [answer("it", "Italy"): 1, answer("PT", "Portugal"): 9]) == .english)
        #expect(map.language(ofMost: [answer("IT", "Italien"): 2, answer("DE", "Germany"): 3]) == .english)
        #expect(map.language(ofMost: [answer("IT", "Italien"): 2, answer("DE", "Germany"): 2]) == nil)
        #expect(map.language(ofMost: [answer("PT", "Portugal"): 1, answer("IT", nil): 1, answer("XX", "Nirgendwo"): 1, answer("DE", "Allemagne"): 1]) == nil)
        #expect(map.language(ofMost: [:]) == nil)
    }
}
