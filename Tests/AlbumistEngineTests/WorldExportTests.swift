import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// A148 (Fable test plan B3): the whole app over libraries written outside it, ChatGPT's controlled test worlds G1–G10
/// (Research `kampagnen/referenz-v2/generator_g*.py`) and real public photo timelines converted the same way (A140). Each
/// library is the exchange format `a137-library/1` (Research `kampagnen/linux/referenz-v1/FORMAT.md`). Runs only with
/// `ALBUMIST_WORLDS_IN` (a folder with `manifest.json` and `fixtures/<fixture>.json`), `ALBUMIST_WORLDS_OUT` and
/// `ALBUMIST_WORLDS_APP_COMMIT` set.
///
/// The app gets what a photo library shows it: the photos with their time and place, the albums, the user's own choices
/// in the library (`ignored` is "Ignorieren", `excluded` left out of the analysis) and the settings. The geocoder answers
/// with the library's own place names; a place without a name gets no answer (`WorldGeocoder`). Never the library's
/// `truth`. `offset_minutes` is not given to it either: like Photos, the app reads each photo's clock from its place;
/// the days it read are written (`local_days`) and the harness compares them with the library's. A case with
/// `confirmed_home` in the manifest is the same library after the user set "Dein Zuhause" there, since the day of the
/// first photo. For every case it writes `<case>.json` (`a148-world-observation/1`): what the app
/// suggests in the form of `a137-result/1` (`base`) and what it decided on the way. Which rules that keeps says the
/// harness (Research `kampagnen/referenz-v2-swift/welten.py`), not this test. Synthetic or public data only.
@Suite("World export (A148 B3)")
struct WorldExportTests {
    static let environment = ProcessInfo.processInfo.environment
    static let input = environment["ALBUMIST_WORLDS_IN"].map { URL(fileURLWithPath: $0) }
    static let output = environment["ALBUMIST_WORLDS_OUT"].map { URL(fileURLWithPath: $0) }
    /// The parts of the manifest that run side by side (`ALBUMIST_WORLDS_SHARDS`, at most 64): case `i` is in part
    /// `i % shards`. Swift Testing runs the parts in parallel up to `SWT_EXPERIMENTAL_MAXIMUM_PARALLELIZATION_WIDTH`.
    static let shards = Array(0..<min(64, max(1, Int(environment["ALBUMIST_WORLDS_SHARDS"] ?? "") ?? 1)))
    /// `ALBUMIST_WORLDS_NIGHT=1`: after the first analysis also the night's refinement as the iPhone runs it while it
    /// charges (`Mode.refinement`: it waits for Apple's limit of place lookups instead of leaving the rest for later), and
    /// what it left (`night`). Everything else in the file stays the first analysis, as the user sees it first.
    static let night = environment["ALBUMIST_WORLDS_NIGHT"] == "1"
    /// `ALBUMIST_WORLDS_REGULAR=1`: as in the owner's builds, which look for the places the user is regularly at (`RegularPlace`).
    static let findsRegularPlaces = environment["ALBUMIST_WORLDS_REGULAR"] == "1"

    enum WorldError: Error, CustomStringConvertible {
        case unsupported(String)
        var description: String {
            switch self {
            case .unsupported(let what): "not supported by this export: \(what)"
            }
        }
    }

    /// One case of the manifest. Several cases may read the same fixture (with and without a confirmed home).
    /// `bursts`: the fixture's bursts as Photos tells them (`fixtures/<bursts>.json`, `a141-burst-observations/1`, see
    /// `Bursts`); without it no photo belongs to a burst. `bursts_sha256` is the harness's hash of that file, written back
    /// into the observation.
    struct Row: Decodable {
        var `case`: String
        var fixture: String
        var fixtureSha256: String
        var confirmedHome: Location?
        var bursts: String?
        var burstsSha256: String?

        var name: String { `case` }
    }

    /// `clock`: the app's "now" for every case (an instant), so a run does not depend on the day it runs.
    /// `data_class`: `synthetic` (default) or `public_metadata_private` (real public timelines that stay on a private
    /// machine, A140).
    struct Manifest: Decodable {
        var schema: String
        var clock: String
        var cases: [Row]
        var dataClass: String?
    }

    /// `timezone`: the place's own zone (IANA), as the iPhone's online place lookup tells it; without it the app takes
    /// its country's zone, as offline. `accuracy`: in metres, as the camera wrote it. `since`: for a confirmed home, from when it holds.
    struct Location: Decodable, Hashable {
        var lat: Double
        var lon: Double
        var city: String?
        var country: String?
        var timezone: String?
        var accuracy: Double?
        var since: String?
    }

    struct Asset: Decodable {
        var id: String
        var kind: String
        var subtypes: [String]
        var capturedAt: String?
        var location: Location?
        var ignored: Bool
        var excluded: Bool
    }

    struct Album: Decodable {
        var id: String
        var owner: String
        var members: [String]
    }

    struct Settings: Decodable {
        var scopeYear: Int?
        var trips: Bool
        var cities: Bool
        var months: Bool
        var homeAlbum: Bool
        var mainAreas: [String]
    }

    /// What the user said to „Bist du oft hier?“.
    struct Answer: Decodable {
        var oftenHere: Bool
        var place: Location
    }

    /// The library as the app may see it: `truth` and `provenance` are never read.
    struct Library: Decodable {
        var schema: String
        var assets: [Asset]
        var albums: [Album]
        var settings: Settings
        var answers: [Answer]?
    }

    static func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(type, from: data)
    }

    @Test(.enabled(if: input != nil && output != nil), arguments: shards)
    func exportWorlds(shard: Int) async throws {
        let root = try #require(Self.input), out = try #require(Self.output)
        let commit = try #require(Self.environment["ALBUMIST_WORLDS_APP_COMMIT"])
        try #require(commit.count == 40 && commit.allSatisfy(\.isHexDigit), "ALBUMIST_WORLDS_APP_COMMIT: a full commit")
        let manifest = try Self.decode(Manifest.self, Data(contentsOf: root.appendingPathComponent("manifest.json")))
        try #require(manifest.schema == "a148-world-manifest/1")
        let dataClass = manifest.dataClass ?? "synthetic"
        try #require(["synthetic", "public_metadata_private"].contains(dataClass), "data_class: \(dataClass)")
        let clock = try #require(ISO8601DateFormatter().date(from: manifest.clock), "clock: an instant like 2026-12-17T00:00:00Z")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        // A case the export cannot give the app gets no file (the harness counts it as missing); the others still do.
        var refused: [String] = []
        for (index, row) in manifest.cases.enumerated() where index % Self.shards.count == shard {
            let data = try Data(contentsOf: root.appendingPathComponent("fixtures/\(row.fixture).json"))
            do {
                let library = try Self.decode(Library.self, data)
                let bursts = try row.bursts.map { name in
                    try Self.bursts(Data(contentsOf: root.appendingPathComponent("fixtures/\(name).json")), row: row, library: library)
                } ?? [:]
                guard (row.bursts == nil) == (row.burstsSha256 == nil) else { throw WorldError.unsupported("bursts without their hash") }
                let seed = Int(row.name.filter(\.isNumber).suffix(9)) ?? index
                var observed = try await Self.observe(library, home: row.confirmedHome, bursts: bursts, clock: clock, night: Self.night,
                                                      rules: Self.rules, seed: seed, selfChecked: Self.isSelfChecked(seed), films: Self.films)
                observed.dataClass = dataClass
                let file = out.appendingPathComponent("\(row.name).json")
                try observed.json(row: row, commit: commit).write(to: file, options: .withoutOverwriting)
            } catch let error as WorldError {
                refused.append("\(row.name): \(error)")
            }
        }
        #expect(refused.isEmpty, "cases without an export: \(refused.joined(separator: "; "))")
    }

    /// One full analysis in a fresh store, as the app runs it the first time, and what it left; with `night` then the
    /// night's refinement too (`Observed.night`).
    /// `rules`: the sharp rules on it too (`Observed.rules`), `seed` choosing their variant; `selfChecked`: the self-check with them;
    /// `films`: every trip's film after the first analysis (`Observed.films`).
    static func observe(_ library: Library, home: Location?, bursts: [String: String] = [:], clock: Date = Self.defaultClock,
                        night: Bool = false, rules: Bool = false, seed: Int = 1, selfChecked: Bool = true, films: Bool = false) async throws -> Observed {
        guard library.schema == "a137-library/1" else { throw WorldError.unsupported("library \(library.schema)") }
        let assets = try assets(library, bursts: bursts)
        let settings = try settings(library.settings)
        let store = try AlbumistStore(url: nil)
        for override in overrides(library) { try await store.addOverride(override) }
        let geocoder = try WorldGeocoder(library)
        let reader = InMemoryLibraryReader(assets: assets, inventory: CollectionInventory(try albums(library)))
        let pipeline = AnalysisPipeline(
            store: store, reader: reader, analyzer: FakeContentAnalyzer(labels: { _ in [] }, text: { _ in "" }),
            geocoder: geocoder, map: DecisionLifecycleTests.map, conditions: FakeConditions(pauseAfterChecks: nil),
            settings: settings, calendar: Fixture.calendar, time: ManualTime().source, batchSize: 200, now: { clock },
            findsRegularPlaces: Self.findsRegularPlaces
        )
        let homeSettings = Self.home(home, assets: assets)
        if let homeSettings { try await pipeline.setHomeSettings(homeSettings) }
        if let answers = answers(library, clock) { try await pipeline.setRecurringPlaceAnswers(answers) }
        let scope = library.settings.scopeYear.map(OrganizationScope.year)
        let report = try await pipeline.run(scope: scope)
        var observed = Observed(
            settings: settings, report: report, snapshot: try await pipeline.latestProposals(),
            facts: try await pipeline.currentFacts(), recurring: try await pipeline.recurringPlaceReport(),
            overrides: try await store.overrides(), detectedHome: try await pipeline.detectedHome(),
            home: try await pipeline.homeSettings(), lookups: geocoder.calls,
            inventory: await reader.assets.map(\.id), library: library, clock: clock
        )
        if films {
            observed.films = filmReport(of: observed, trips: try await AnalysisPipeline.storedTrips(in: store))
        }
        let analysis = LibraryRuleTests.Analysis(pipeline: pipeline, reader: reader, store: store, clock: clock)
        var kept = RuleReport()
        if rules {
            try await noteSuggestions(analysis, ruleLibrary(assets, in: library), night: false, in: &kept)
            try noteDetection(ruleLibrary(assets, in: library), seed: seed, in: &kept)
        }
        if night {
            let refined = try await pipeline.run(mode: .refinement, scope: scope)
            observed.night = Night(report: refined, facts: try await pipeline.currentFacts())
            if rules { try await noteSuggestions(analysis, ruleLibrary(assets, in: library), night: true, in: &kept) }
        }
        if rules {
            try await noteSecondRun(analysis, ruleLibrary(assets, in: library), pending: (observed.night?.report ?? report).placesPendingOnline, in: &kept)
            if selfChecked { kept.selfCheck = try await selfCheck(library, assets: assets, home: homeSettings, clock: clock, seed: seed) }
            observed.rules = kept
        }
        return observed
    }

    /// The clock of the cases written here: the day ChatGPT's worlds were planned for.
    static let defaultClock = ISO8601DateFormatter().date(from: "2026-12-17T00:00:00Z")!

    static func answers(_ library: Library, _ clock: Date) -> RecurringPlaceAnswers? {
        library.answers?.reduce(RecurringPlaceAnswers()) { all, one in
            all.answering(one.oftenHere, at: GeoCoordinate(latitude: one.place.lat, longitude: one.place.lon), name: nil, date: clock)
        }
    }

    /// "Dein Zuhause" set to the place the manifest names, held since `since`, else since the day of the first photo
    /// ("Seit wann wohnst du dort?"), so it decides for every photo.
    static func home(_ place: Location?, assets: [AssetSnapshot]) -> HomeSettings? {
        guard let place else { return nil }
        let first = assets.compactMap(\.creationDate).min().map { Fixture.calendar.startOfDay(for: $0) }
        let confirmed = HomePlace(id: AlbumistID("s-confirmed-home"), center: GeoCoordinate(latitude: place.lat, longitude: place.lon),
                                  components: WorldGeocoder.components(place))
        return HomeSettings(mode: .confirmed, confirmed: confirmed, confirmedFrom: place.since.flatMap { ISO8601DateFormatter().date(from: $0) } ?? first)
    }
}
