import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// A148: rules every analysis keeps, checked on the random libraries of `RandomLibraryTests`.
/// Next to the properties of `LibraryPropertyTests`. They come from the Fable round on missing rules (Fuchs 16.12.2026 „Ja, Fable für A148“,
/// E30-68; report `sortly-review/a148-fable/regel-luecken-r1.md`, rules F1 to F13) and from the mutation probe of A148
/// (research `kampagnen/mutanten/LAUF-1.md`: a trip whose dates ran a day too long stayed green in every test).
/// Each rule names its finding: F1 every trip the analysis found has an album, F3 home is home, F4 a trip suggestion is
/// one trip and holds it whole, F5 a second analysis gives the same in full, F7 an album that stands for photos holds
/// them, F12 names, folders, dates and covers fit the photos; F2 and F13 ask the trip detection alone for the same
/// trips when midnight moves, the world turns or the photos come in another order; F14 and F15 add what no library has
/// on its own, five photos at the edge of a trip and a confirmed home (mutation probe on the Oracle server, 16.12.2026,
/// `LibraryRuleTests+Gaps.swift`). A red rule makes its library
/// smaller like a red property (`LibraryPropertyTests.expect`). Seeds as the properties (`ALBUMIST_PROPERTY_SEEDS`,
/// `ALBUMIST_PROPERTY_FIRST_SEED`).
@Suite("Library rules (A148)")
struct LibraryRuleTests {
    typealias Library = RandomLibraryTests.Library
    typealias Analysis = LibraryPropertyTests.Analysis
    typealias Outcome = LibraryPropertyTests.Outcome

    /// The seeds of `LibraryPropertyTests` and the libraries of earlier findings (`RandomLibraryTests.regressions`: Z229,
    /// Z231, Z255 and others), which the sharper rules here (F2, F3, F5) show more clearly (Fable test plan B14).
    static let seeds = LibraryPropertyTests.seeds + RandomLibraryTests.regressions.filter { !LibraryPropertyTests.seeds.contains($0) }

    /// A broken rule: its name (F1, F3 …) and what broke it.
    struct Violation {
        let rule: String
        let text: String

        var line: String { "\(rule): \(text)" }
    }

    /// What one analysis left that the rules look at, and the truth of the library next to it.
    struct Result {
        let library: Library
        let snapshot: ProposalSnapshot
        /// The trips of the analysis (stored under `analysis.trips`), before any album is made of them.
        let trips: [Trip]
        let derived: DerivedLibraryStatus
        let facts: [AssetFacts]
        let analysis: Analysis
        /// The photos with a place that are no screenshots, as the analysis uses them.
        let located: Set<AssetID>
        /// The photos taken on the library's trips.
        let travelled: Set<AssetID>
        /// When each photo was taken.
        let dates: [AssetID: Date]
        /// Where each photo was taken.
        let places: [AssetID: GeoCoordinate]
        /// The photos the library has a country for; one at sea has none. Never what the analysis found: a country the app
        /// lost would be no country to miss (second check of package 4, 22.12.2026, M5).
        let inACountry: Set<AssetID>
        /// Photos of which the library does not say whether they are everyday life or a trip (`LibraryKindTests`: photos
        /// of somebody else, a second home); none in the random libraries.
        let unsettled: Set<AssetID>

        static func of(_ library: Library) async throws -> Result? {
            let analysis = try Analysis(library.assets, albums: library.albums)
            guard try await analysis.pipeline.run().isComplete else { return nil }
            return try await left(by: analysis, in: library)
        }

        /// What the last run of `analysis` left; nil without suggestions.
        static func left(by analysis: Analysis, in library: Library, unsettled: Set<AssetID> = []) async throws -> Result? {
            guard let snapshot = try await analysis.pipeline.latestProposals() else { return nil }
            let store = analysis.store, facts = try await analysis.pipeline.currentFacts()
            let derived = DerivedLibraryStatus.derive(
                facts: facts, snapshot: snapshot, settings: Analysis.settings,
                overrides: OverrideSet(try await store.overrides()),
                contents: try await store.results(ContentAnalysis.self, kind: "content"), managed: [],
                inventory: CollectionInventory(library.albums), scope: .all, calendar: Fixture.calendar)
            let trips = try await store.value([Trip].self, forKey: "analysis.trips") ?? []
            let located = library.assets.filter { $0.usableLocation != nil && !$0.isScreenshotLike }
            return Result(
                library: library, snapshot: snapshot, trips: trips, derived: derived, facts: facts, analysis: analysis,
                located: Set(located.map(\.id)), travelled: Set(library.trips.flatMap(\.photos)),
                dates: Dictionary(library.assets.compactMap { asset in asset.creationDate.map { (asset.id, $0) } }) { first, _ in first },
                places: Dictionary(located.compactMap { asset in asset.usableLocation.map { (asset.id, $0) } }) { first, _ in first },
                inACountry: Set(located.map(\.id)).subtracting(library.withoutCountry),
                unsettled: unsettled)
        }

        /// The everyday photos: with a place, not on a trip (the libraries take them at home).
        var everyday: Set<AssetID> { located.subtracting(travelled).subtracting(unsettled) }

        /// How many shots these photos are: a burst counts once (E30-58, R2).
        func shots(in ids: some Sequence<AssetID>) -> Int { Self.shots(in: ids, of: library) }

        static func shots(in ids: some Sequence<AssetID>, of library: Library) -> Int {
            let wanted = Set(ids), photos = library.assets.filter { wanted.contains($0.id) }
            return photos.filter { $0.burstIdentifier == nil }.count + Set(photos.compactMap(\.burstIdentifier)).count
        }

        var tripSuggestions: [AlbumProposal] { snapshot.proposals.filter { $0.kind == .trip }.sorted { $0.title < $1.title } }
    }

    /// Checks the rules on one library; `only`: just this rule (a library made smaller must break the same one).
    static func suggestionRules(_ library: Library, only rule: String? = nil) async throws -> Violation? {
        guard let result = try await Result.of(library) else { return Violation(rule: "F0", text: "the analysis did not finish") }
        let checks: [(String, (Result) -> String?)] = [
            ("F1", everyTripHasAnAlbum), ("F3", homeIsHome), ("F4", oneTripWhole), ("F7", standInsHoldTheirPhotos),
            ("F12", namesAndDatesFit),
        ]
        for (name, check) in checks where rule == nil || rule == name {
            if let text = check(result) { return Violation(rule: name, text: text) }
        }
        if rule == nil || rule == "A157", let text = try await SelfCheckProbe.faults(result.analysis.pipeline, settings: Analysis.settings) {
            return Violation(rule: "A157", text: text)
        }
        guard rule == nil || rule == "F5" else { return nil }
        return try await secondRunInFull(result).map { Violation(rule: "F5", text: $0) }
    }

    /// Checks a rule and, when one breaks, makes the library smaller while the same rule stays broken.
    static func expect(seed: Int, _ name: String, _ check: @escaping (Library, String?) async throws -> Violation?) async throws {
        guard let found = try await check(RandomLibraryTests.library(seed: seed), nil) else { return }
        try await LibraryPropertyTests.expect(seed: seed, "\(name), rule \(found.rule)", suite: "LibraryRuleTests") { smaller in
            guard let again = try await check(smaller, found.rule), again.rule == found.rule else { return nil }
            return again.line
        }
    }

    @Test(arguments: seeds)
    func theSuggestionsKeepTheirRules(seed: Int) async throws {
        try await Self.expect(seed: seed, "The suggestions keep their rules") { try await Self.suggestionRules($0, only: $1) }
    }

    @Test(arguments: seeds)
    func theTripsStayWhenMidnightMoves(seed: Int) async throws {
        try await Self.expect(seed: seed, "The trips stay when midnight moves") { library, _ in
            try Self.hoursLater(library, seed: seed).map { Violation(rule: "F2", text: $0) }
        }
    }

    @Test(arguments: seeds)
    func theTripsStayInAnotherWorld(seed: Int) async throws {
        try await Self.expect(seed: seed, "The trips stay in another world") { library, rule in
            if rule == nil || rule == "F13a", let text = try Self.turnedWorld(library, seed: seed) { return Violation(rule: "F13a", text: text) }
            if rule == nil || rule == "F13b", let text = try Self.otherLibrary(library, seed: seed) { return Violation(rule: "F13b", text: text) }
            if rule == nil || rule == "F13c", let text = try Self.anyOrder(library, seed: seed) { return Violation(rule: "F13c", text: text) }
            return nil
        }
    }

    @Test(arguments: seeds)
    func fivePhotosFarAwayMakeATripFourDoNot(seed: Int) async throws {
        try await Self.expect(seed: seed, "Five photos far away make a trip, four do not") { library, _ in
            Self.fiveShots(library, seed: seed).map { Violation(rule: "F14", text: $0) }
        }
    }

    @Test(arguments: seeds)
    func aConfirmedHomeIsHome(seed: Int) async throws {
        try await Self.expect(seed: seed, "A confirmed home is home") { library, _ in
            Self.confirmedHome(library, seed: seed).map { Violation(rule: "F15", text: $0) }
        }
    }
}
