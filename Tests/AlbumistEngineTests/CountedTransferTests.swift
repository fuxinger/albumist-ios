import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistMap
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// A country one only changed planes in, counted by a tap in the passport (rule P4-R5, E30-109, finding Z310 a): the tap is kept
/// with the settings, the one count follows it at the next refresh, and nothing else does.
@Suite("A change of planes counted by a tap")
struct CountedTransferTests {
    /// Munich every day; a February week in Bangkok with three photos at Doha's airport on the way.
    private func analysed() async throws -> DerivedRefreshTests.Library {
        var lib = LibraryBuilder()
        _ = lib.daily(from: "2025-11-01", to: "2026-04-30", at: Fixture.Places.munichHome, perDay: 1, skipping: [("2026-02-10", "2026-02-18")])
        _ = lib.daily(from: "2026-02-10", to: "2026-02-10", at: GeoCoordinate(latitude: 25.2731, longitude: 51.6081), perDay: 3, hour: 18)
        _ = lib.daily(from: "2026-02-12", to: "2026-02-18", at: GeoCoordinate(latitude: 13.7563, longitude: 100.5018), perDay: 5, hour: 5)
        var settings = OrganizationSettings()
        settings.titleLanguage = .german
        let reader = InMemoryLibraryReader(assets: lib.assets, inventory: CollectionInventory([]))
        let library = DerivedRefreshTests.Library(store: try AlbumistStore(url: nil), reader: reader, settings: settings, rome: [])
        _ = try await library.launch().run()
        return library
    }

    private func derived(_ library: DerivedRefreshTests.Library, _ pipeline: AnalysisPipeline, tapped: Set<String>,
                         shown: [AssetFacts] = []) async throws -> DerivedLibrary {
        var settings = library.settings
        settings.countedTransfers = tapped
        return try await pipeline.derivedLibrary(snapshot: try await pipeline.latestProposals(), settings: settings, managed: [], scope: .all,
                                                 ownAlbums: [], shown: shown, probe: nil)
    }

    @Test func theCountFollowsTheTapAndItsUndo() async throws {
        let library = try await analysed(), pipeline = library.launch()
        let before = try await derived(library, pipeline, tapped: [])
        #expect(before.travelCount.countryCodes == ["TH"] && before.travelCount.transferCountries == ["QA"])
        // With the facts on screen, as the app asks: the count kept from before must not come back.
        let tapped = try await derived(library, pipeline, tapped: ["QA"], shown: before.facts)
        #expect(tapped.factsOnScreen && tapped.travelCount.countryCodes == ["QA", "TH"] && tapped.travelCount.transferCountries.isEmpty)
        #expect(tapped.travelCount.countryCodes == ["QA", "TH"])
        #expect(Passport(count: tapped.travelCount).country("QA")?.isStopover == true)
        #expect(tapped.travelCount.trips.count == before.travelCount.trips.count)
        let undone = try await derived(library, pipeline, tapped: [], shown: before.facts)
        #expect(undone.travelCount == before.travelCount)
    }

    /// The tap starts no analysis and makes no suggestion anew; a country never travelled to changes nothing.
    @Test func nothingButTheCountFollows() async throws {
        var tapped = OrganizationSettings()
        tapped.countedTransfers = ["QA"]
        #expect(!AnalysisPipeline.settingsChangeNeedsRun(from: OrganizationSettings(), to: tapped))
        #expect(!AnalysisPipeline.settingsChangeRemakesSuggestions(from: OrganizationSettings(), to: tapped))
        let library = try await analysed(), pipeline = library.launch()
        let before = try await derived(library, pipeline, tapped: []), other = try await derived(library, pipeline, tapped: ["AE"], shown: before.facts)
        #expect(other.travelCount == before.travelCount)
    }

    /// Three days with a few hours at Oslo's airport, no visits (E30-106 rule 5): the tap counts Norway, and the suggestions of the
    /// next analysis are those of before, each day its own trip. Judged as visits they would be an album of the airport's town
    /// and no trips, and Norway would not be counted after all (Z389, review H1).
    @Test func theNextAnalysisSuggestsTheSameAfterATap() async throws {
        var lib = LibraryBuilder()
        let days = ["2026-01-20", "2026-02-10", "2026-03-03"]
        _ = lib.daily(from: "2025-11-01", to: "2026-04-30", at: Fixture.Places.munichHome, perDay: 1, skipping: days.map { ($0, $0) })
        for day in days { _ = lib.daily(from: day, to: day, at: GeoCoordinate(latitude: 60.1939, longitude: 11.1004), perDay: 6, hour: 10) }
        var suggested: [[Set<AssetID>]] = []
        for tapped in [Set<String>(), ["NO"]] {
            var settings = OrganizationSettings()
            settings.titleLanguage = .german
            settings.countedTransfers = tapped
            let library = DerivedRefreshTests.Library(store: try AlbumistStore(url: nil),
                                                      reader: InMemoryLibraryReader(assets: lib.assets, inventory: CollectionInventory([])),
                                                      settings: settings, rome: [])
            _ = try await library.launch().run()
            let snapshot = try #require(try await library.launch().latestProposals())
            suggested.append(snapshot.proposals.map { Set($0.assetIDs) })
            #expect(snapshot.proposals.count { $0.kind == .trip } == 3, "\(tapped): \(snapshot.proposals.map(\.title))")
            let count = try await derived(library, library.launch(), tapped: tapped).travelCount
            #expect(count.countryCodes == tapped && count.transferCountries == (tapped.isEmpty ? ["NO"] : []))
        }
        #expect(suggested[0] == suggested[1])
    }

    /// „Warst du hier?“ (E30-173, E30-174) through the whole refresh: two photos in Malmö during a week in Copenhagen, and one from a ship off
    /// Monaco on no trip. A yes and a no change the count alone, are kept with the settings, and are taken back.
    @Test func aCountryWithFewPhotosIsAskedAbout() async throws {
        var lib = LibraryBuilder()
        _ = lib.daily(from: "2025-11-01", to: "2026-04-30", at: Fixture.Places.munichHome, perDay: 1, skipping: [("2026-02-10", "2026-02-18")])
        _ = lib.daily(from: "2026-02-10", to: "2026-02-18", at: GeoCoordinate(latitude: 55.6761, longitude: 12.5683), perDay: 5, hour: 10)
        _ = lib.daily(from: "2026-02-14", to: "2026-02-14", at: GeoCoordinate(latitude: 55.6050, longitude: 13.0038), perDay: 2, hour: 17)
        _ = lib.daily(from: "2026-03-20", to: "2026-03-20", at: GeoCoordinate(latitude: 43.67, longitude: 7.47), perDay: 1, hour: 12)
        var settings = OrganizationSettings()
        settings.titleLanguage = .german
        let library = DerivedRefreshTests.Library(store: try AlbumistStore(url: nil),
                                                  reader: InMemoryLibraryReader(assets: lib.assets, inventory: CollectionInventory([])),
                                                  settings: settings, rome: [])
        _ = try await library.launch().run()
        let pipeline = library.launch(), snapshot = try await pipeline.latestProposals()
        func count(_ settings: OrganizationSettings) async throws -> TravelCount {
            let derived = try await pipeline.derivedLibrary(snapshot: snapshot, settings: settings, managed: [], scope: .all, ownAlbums: [], shown: [],
                                                            probe: nil)
            // The maps and films of the app are made anew when it changes (Z789).
            #expect(derived.answered == settings.countedTransfers)
            return derived.travelCount
        }
        let before = try await count(settings), codes = Set(before.openCountries.map(\.code))
        #expect(before.countryCodes == ["DK"] && codes.contains("SE"), "\(before.openCountries)")
        #expect(before.openCountries.first { $0.code == "SE" }?.first.photos == 2)
        var asked = settings
        asked.answer("se", wasThere: true)
        #expect(asked.countedTransfers == ["SE"] && !AnalysisPipeline.settingsChangeNeedsRun(from: settings, to: asked))
        let yes = try await count(asked)
        #expect(yes.countryCodes == ["DK", "SE"] && yes.trips.count == before.trips.count)
        asked.answer("SE", wasThere: false)
        #expect(asked.countedTransfers.isEmpty && asked.declinedCountries == ["SE"])
        #expect(!AnalysisPipeline.settingsChangeNeedsRun(from: settings, to: asked))
        #expect(!AnalysisPipeline.settingsChangeRemakesSuggestions(from: settings, to: asked))
        let no = try await count(asked)
        #expect(no.countryCodes == ["DK"] && Passport(count: no).asked.map(\.code) == before.openCountries.map(\.code).filter { $0 != "SE" })
        asked.answer("SE", wasThere: nil)
        #expect(asked == settings)
        let again = try await count(asked)
        #expect(again == before)
    }

    /// Kept over a restart; settings stored before it read as none counted, with every other choice as it was.
    @Test func theTapIsKept() async throws {
        let store = try AlbumistStore(url: nil), key = "user.settings"
        var settings = OrganizationSettings()
        settings.countedTransfers = ["QA", "AE"]
        settings.declinedCountries = ["SE"]
        settings.privacy.allowOnlineGeocoding = false
        try await store.setValue(settings, forKey: key)
        let read = try await store.value(OrganizationSettings.self, forKey: key, defaults: OrganizationSettings())
        #expect(read == settings)
        let encoder = JSONEncoder()
        var json = try #require(try JSONSerialization.jsonObject(with: encoder.encode(settings)) as? [String: Any])
        json.removeValue(forKey: "countedTransfers")
        json.removeValue(forKey: "declinedCountries")
        let old = try StoredDefaults.decode(OrganizationSettings.self, from: JSONSerialization.data(withJSONObject: json), defaults: OrganizationSettings(),
                                            encoder: encoder, decoder: JSONDecoder())
        #expect(old.countedTransfers.isEmpty && old.declinedCountries.isEmpty && !old.privacy.allowOnlineGeocoding)
    }
}
