import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// A148 G5 (Fable test plan B3): what the user answers about their home, carried out the way the app does, over a library
/// written outside it (ChatGPT's worlds, Research `kampagnen/referenz-v2/test_generator_g5_move.py`). Runs only with
/// `ALBUMIST_HOMEWORLDS_IN` (a folder with `manifest.json`, schema `a148-home-manifest/1`, and `fixtures/<fixture>.json`
/// in `a137-library/1`), `ALBUMIST_HOMEWORLDS_OUT` and `ALBUMIST_HOMEWORLDS_APP_COMMIT` set.
///
/// The library reaches the app as in `WorldExportTests` (never its `truth`), without a home set. Each case is a list of
/// steps, each one action:
/// - `offer`: the first analysis, then what the question after it (A154, `HomeQuestion`) proposes: the home Albumist
///   found with its name (`DerivedLibrary.namedHome`) and its proposed month ("Seit wann wohnst du dort?",
///   `HomeCandidates.stayStart`), as `AppModel.homeStayStart`.
/// - `confirm`: the user's answer on that card, the town `city` since the day `from` (they may change the month there),
///   picked from the places of the library like under "Ändern" (`HomeCandidates.make`), carried out as
///   `AppModel.chooseHome` and `changeHome` (home change, new suggestions, the analysis after it).
/// - `settle`: what the app holds now: the trips, the photos at home, the home and the month it holds from.
/// - `reanalyze`: one more analysis; `restart`: the app started again on the same store, and its analysis.
///
/// For every case it writes `<case>.json` (`a148-home-trace/1`) with one entry per step. Which rules that keeps says the
/// harness (Research `kampagnen/referenz-v2-swift/zuhause.py`). Synthetic data only.
@Suite("Home world export (A148 G5)")
struct HomeWorldExportTests {
    static let environment = ProcessInfo.processInfo.environment
    static let input = environment["ALBUMIST_HOMEWORLDS_IN"].map { URL(fileURLWithPath: $0) }
    static let output = environment["ALBUMIST_HOMEWORLDS_OUT"].map { URL(fileURLWithPath: $0) }

    struct Step: Decodable {
        var step: String
        var action: String
        var city: String?
        var from: String?
    }

    struct Row: Decodable {
        var `case`: String
        var fixture: String
        var fixtureSha256: String
        var steps: [Step]
    }

    struct Manifest: Decodable {
        var schema: String
        var clock: String
        var cases: [Row]
    }

    /// A case the app cannot be asked: written as `error`, the harness counts it as not measured.
    struct Refused: Error {
        var reason: String
    }

    /// The app on one store; `restart` makes a new pipeline on the same store, reader and geocoder.
    final class Session {
        let library: WorldExportTests.Library
        let settings: OrganizationSettings
        let store: AlbumistStore
        let reader: InMemoryLibraryReader
        let geocoder: WorldGeocoder
        let clock: Date
        var pipeline: AnalysisPipeline

        init(_ library: WorldExportTests.Library, clock: Date) async throws {
            guard library.schema == "a137-library/1" else { throw Refused(reason: "library \(library.schema)") }
            let assets: [AssetSnapshot]
            do {
                assets = try WorldExportTests.assets(library)
                settings = try WorldExportTests.settings(library.settings)
                geocoder = try WorldGeocoder(library)
            } catch let error as WorldExportTests.WorldError {
                throw Refused(reason: error.description)
            }
            self.library = library
            self.clock = clock
            store = try AlbumistStore(url: nil)
            for override in WorldExportTests.overrides(library) { try await store.addOverride(override) }
            reader = InMemoryLibraryReader(assets: assets, inventory: CollectionInventory(try WorldExportTests.albums(library)))
            pipeline = Self.pipeline(store: store, reader: reader, geocoder: geocoder, settings: settings, clock: clock)
        }

        static func pipeline(store: AlbumistStore, reader: InMemoryLibraryReader, geocoder: WorldGeocoder,
                             settings: OrganizationSettings, clock: Date) -> AnalysisPipeline {
            AnalysisPipeline(
                store: store, reader: reader, analyzer: FakeContentAnalyzer(labels: { _ in [] }, text: { _ in "" }),
                geocoder: geocoder, map: DecisionLifecycleTests.map, conditions: FakeConditions(pauseAfterChecks: nil),
                settings: settings, calendar: Fixture.calendar, time: ManualTime().source, batchSize: 200, now: { [clock] in clock }
            )
        }

        func analyze() async throws -> Bool {
            try await pipeline.run(scope: library.settings.scopeYear.map(OrganizationScope.year)).isComplete
        }

        func restart() {
            pipeline = Self.pipeline(store: store, reader: reader, geocoder: geocoder, settings: settings, clock: clock)
        }
    }

    @Test(.enabled(if: input != nil && output != nil))
    func exportHomeWorlds() async throws {
        let root = try #require(Self.input), out = try #require(Self.output)
        let commit = try #require(Self.environment["ALBUMIST_HOMEWORLDS_APP_COMMIT"])
        try #require(commit.count == 40 && commit.allSatisfy(\.isHexDigit), "ALBUMIST_HOMEWORLDS_APP_COMMIT: a full commit")
        let manifest = try WorldExportTests.decode(Manifest.self, Data(contentsOf: root.appendingPathComponent("manifest.json")))
        try #require(manifest.schema == "a148-home-manifest/1")
        let clock = try #require(ISO8601DateFormatter().date(from: manifest.clock), "clock: an instant like 2026-12-17T00:00:00Z")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        for row in manifest.cases {
            let data = try Data(contentsOf: root.appendingPathComponent("fixtures/\(row.fixture).json"))
            var object: [String: Any]
            do {
                object = ["trace": try await Self.trace(try WorldExportTests.decode(WorldExportTests.Library.self, data), row: row, clock: clock)]
            } catch let refused as Refused {
                object = ["error": refused.reason]
            }
            object["schema"] = "a148-home-trace/1"
            object["data_class"] = "synthetic"
            object["case"] = row.`case`
            object["app_commit"] = commit
            object["fixture_sha256"] = row.fixtureSha256
            let file = out.appendingPathComponent("\(row.`case`).json")
            try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]).write(to: file, options: .withoutOverwriting)
        }
    }

    static func trace(_ library: WorldExportTests.Library, row: Row, clock: Date) async throws -> [[String: Any]] {
        let session = try await Session(library, clock: clock)
        var entries: [[String: Any]] = []
        for step in row.steps {
            var entry: [String: Any] = ["step": step.step, "action": step.action, "fixture_sha256": row.fixtureSha256]
            switch step.action {
            case "offer":
                entry["analysis_complete"] = try await session.analyze()
                entry["offer"] = try await offer(session)
            case "confirm":
                entry["confirmed"] = try await confirm(step, in: session)
                entry["executed"] = true
            case "settle":
                entry.merge(try await state(session)) { _, new in new }
            case "reanalyze":
                entry["executed"] = try await session.analyze()
            case "restart":
                session.restart()
                entry["executed"] = try await session.analyze()
            default:
                throw Refused(reason: "action \(step.action)")
            }
            entries.append(entry)
        }
        return entries
    }

    static func month(_ date: Date) -> String {
        let parts = Fixture.calendar.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", parts.year ?? 0, parts.month ?? 0)
    }

    static func name(_ place: HomePlace) -> String? {
        place.components.flatMap { $0.locality ?? $0.administrativeArea }
    }

    /// The card after the first analysis: the home Albumist found, named from the user's photos, and the month it
    /// proposes; `null` without a detected or named home (the card does not ask then).
    static func offer(_ session: Session) async throws -> Any {
        guard let detected = try await session.pipeline.detectedHome() else { return NSNull() }
        let facts = try await session.pipeline.currentFacts()
        guard let named = DerivedLibrary.namedHome(at: detected.center, facts: facts), let title = name(named) else { return NSNull() }
        let since = HomeCandidates.stayStart(near: detected.center, assets: facts.lazy.map { $0.asset }) ?? session.clock
        return [title, month(since)]
    }

    /// "Stimmt" or "Ändern" on the card: the town `city` since `from`, as `AppModel.chooseHome`; then `changeHome` (the
    /// change, new suggestions) and the analysis the app starts after it.
    static func confirm(_ step: Step, in session: Session) async throws -> [String] {
        let facts = try await session.pipeline.currentFacts()
        guard let city = step.city, let fromText = step.from,
              let from = ISO8601DateFormatter().date(from: fromText + "T00:00:00Z") else {
            throw Refused(reason: "confirm: a town and a day (yyyy-MM-dd)")
        }
        let candidates = HomeCandidates.make(facts: facts).filter { $0.components.locality == city }
        guard candidates.count == 1, let candidate = candidates.first else {
            throw Refused(reason: "confirm: \(candidates.count) places of the library are named \(city)")
        }
        let home = try await session.pipeline.homeSettings()
            .choosing(candidate.homePlace, from: Fixture.calendar.startOfDay(for: from), date: session.clock)
        try await session.pipeline.setHomeChange(home: home, places: try await session.pipeline.recurringPlaceAnswers())
        _ = try await session.pipeline.resuggest()
        guard try await session.analyze() else { throw Refused(reason: "the analysis after the home change did not finish") }
        return [city, month(from)]
    }

    /// What the app holds now.
    static func state(_ session: Session) async throws -> [String: Any] {
        let facts = try await session.pipeline.currentFacts()
        let groups = Dictionary(grouping: facts.filter { $0.tripID != nil }, by: { $0.tripID! })
        let trips = groups.values.map { $0.map(\.id.rawValue).sorted() }.sorted { $0.lexicographicallyPrecedes($1) }
        let home = try await session.pipeline.homeSettings()
        var effective: Any = NSNull()
        if let place = home.confirmed, let title = name(place) {
            effective = [title, home.confirmedFrom.map(month) ?? "always"]
        }
        let all = await session.reader.assets.map(\.id.rawValue).sorted()
        return ["settled": true, "trips": trips, "home_ids": facts.filter(\.atHome).map(\.id.rawValue).sorted(),
                "all_ids": all, "effective_from": effective, "home_mode": String(describing: home.mode)]
    }
}
