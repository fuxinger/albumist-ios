import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore
@testable import AlbumistStore
import AlbumistTestSupport

/// Reference values for A195 („Deine Zeitreise“), written before the change (E30-51): what an analysis stores today, as one
/// number per case. The journey changes only which photos are looked at first; „Danach alles wie heute; das Ergebnis bleibt
/// gleich“ (BAUREGELN 23.12.2026). So these numbers stay, with a journey and without.
///
/// A number changes on purpose only when the analysis itself changes (a new rule, a new stored value). What it is made of:
/// `ALBUMIST_JOURNEY_OUT=<folder>` writes the rows, one file per case, to compare with those of the commit before.
@Suite("A195: what the analysis stores, before and after the journey")
struct JourneyReferenceTests {
    enum Case: String, CaseIterable, Sendable {
        /// The library of eleven holidays: one run; with a pause in the middle; with subjects switched off, then on; only one year.
        case whole, paused, labelsLater, oneYear
        /// Photos come in after the first run.
        case later
        /// Two travel years; none; an empty library.
        case young, atHome, empty

        var assets: [AssetSnapshot] {
            switch self {
            case .young: JourneyLibrary.assets(years: 2024...2025)
            case .atHome: JourneyLibrary.assets(years: 2018...2018)
            case .empty: []
            default: JourneyLibrary.assets()
            }
        }
    }

    /// Made with the analysis of 2bdcd7b9 (main 9ad5191 with the start page of #245), 24.12.2026; on the same day once more with the
    /// learned album rule (E30-149). Row by row only the motif suggestions differ from before (of the bare labels `JourneyAnalyzer`
    /// makes up, "Berge" and "Gerichte" in the place of "Meer"); every photo, result, text and place is stored as it was. And a third
    /// time for `TextResult.nothingOnIt`: with that one line of `recognizeText` left out, all eight numbers were those of before. On
    /// 25.12.2026 the comparison went from all digits to six decimals (`number`), for the Mac: all 28,390 rows of before, rounded, are these.
    /// On 28.12.2026 the masks of the stored texts went up (`TextMinimizer.maskVersion` 8, Z596): of all rows only "analysis.textMaskVersion" differs.
    /// The same day the places at a border got cells of their own (Z630): "analysis.borderCells" is new, and the 72 photos beside the Vatican
    /// have their town from two cells of 100 m instead of one of 5 km, with one lookup more. Every other row is as it was.
    /// And "analysis.suggestedCorrections" is new (Z642): the splits and merges the suggestions were made with. That is the only row more.
    /// The masks went up once more on 28.12.2026 (`TextMinimizer.maskVersion` 9, E30-177): again only "analysis.textMaskVersion" differs.
    /// "analysis.townLookups" counts the open cells at a border too (`bordersOpen`, Z713, 28.12.2026): without that number all eight are those
    /// of before.
    /// "analysis.borderCells" became "analysis.borderCells.2" on 28.12.2026 (Z737): with the old name in the rows all eight are those of before.
    /// On 30.12.2026 the masks went up to 10 (Z786): with 9 in the code all eight are those of before.
    /// The same day the suggestions and the places asked about got `homeRule` (A249): without it all eight are those of before.
    /// On 31.12.2026 "analysis.lostTownsGivenBack" is new (Z812): without that row all eight are those of before.
    static let expected: [Case: String] = [
        .whole: "fd600405714d08d7", .paused: "fd600405714d08d7", .labelsLater: "a0417ad0d8921907", .oneYear: "b197790db9c31520",
        .later: "708c77330d350444", .young: "c61a09015585f396", .atHome: "1793e34609c49567", .empty: "47b1021bc8ae3e3c",
    ]

    @Test(arguments: Case.allCases)
    func whatIsStoredStays(_ which: Case) async throws {
        let stored = try await Self.reference(which)
        if let folder = ProcessInfo.processInfo.environment["ALBUMIST_JOURNEY_OUT"] {
            // The rows themselves, to see what a changed number is made of.
            let text = stored.sorted { $0.key < $1.key }.map { "\($0.key)\t\($0.value)" }.joined(separator: "\n")
            try text.write(toFile: "\(folder)/\(which.rawValue).txt", atomically: true, encoding: .utf8)
        }
        #expect(stored.fingerprint == Self.expected[which], "\(which): \(stored.count) rows\n\(stored.parts)")
    }

    /// One analysis with everything held still: its clock, the iPhone's state, the town lookup.
    struct World {
        let store: AlbumistStore
        let reader: InMemoryLibraryReader
        let analyzer = JourneyAnalyzer()
        let conditions = FakeConditions(pauseAfterChecks: nil)
        let clock = HeldClock(Fixture.date("2026-03-01 08:00"))
        let pipeline: AnalysisPipeline

        init(_ assets: [AssetSnapshot], settings: OrganizationSettings = World.settings) throws {
            let store = try AlbumistStore(url: nil)
            let clock = clock
            self.store = store
            reader = InMemoryLibraryReader(assets: assets)
            pipeline = AnalysisPipeline(store: store, reader: reader, analyzer: analyzer, geocoder: FakeGeocoder(), map: DecisionLifecycleTests.map,
                                        conditions: conditions, settings: settings, calendar: Fixture.calendar, time: ManualTime().source,
                                        now: { clock.now.withLock { $0 } })
        }

        static var settings: OrganizationSettings {
            var settings = OrganizationSettings()
            settings.titleLanguage = .german
            return settings
        }
    }

    /// What is stored without a journey, made once for all tests.
    static func reference(_ which: Case) async throws -> [String: String] {
        try await references.withLock { made in
            if let known = made[which] { return known }
            let task = Task { try await stored(which) }
            made[which] = task
            return task
        }.value
    }
    private static let references = Locked<[Case: Task<[String: String], any Error>]>([:])

    static func stored(_ which: Case, journey: JourneyRequest? = nil) async throws -> [String: String] {
        var settings = World.settings
        if which == .labelsLater { settings.enabledAreas.subtract([.imageCategories, .documents]) }
        let world = try World(which.assets, settings: settings)
        switch which {
        case .paused:
            // Stopped in the image step, a few hundred photos in.
            let control = AnalysisRunControl()
            world.analyzer.onLook = { [unowned analyzer = world.analyzer] _ in if analyzer.looks.withLock({ $0.count }) >= 300 { control.pause() } }
            let first = try await world.pipeline.run(control: control, journey: journey)
            #expect(first.pausedBecause == .userPaused)
            _ = try await world.pipeline.run(journey: journey)
        case .labelsLater:
            _ = try await world.pipeline.run(journey: journey)
            await world.pipeline.update(settings: World.settings)
            _ = try await world.pipeline.run(journey: journey)
        case .oneYear:
            _ = try await world.pipeline.run(scope: .year(2022), journey: journey)
        case .later:
            _ = try await world.pipeline.run(journey: journey)
            var more = LibraryBuilder()
            more.daily(from: "2026-02-21", to: "2026-02-25", at: JourneyLibrary.holidays[1].place, perDay: 9)
            let added = more.assets.map { asset in
                var asset = asset
                asset.id = AssetID("later-" + asset.id.rawValue)
                return asset
            }
            await world.reader.set(assets: which.assets + added)
            _ = try await world.pipeline.run(journey: journey)
        default:
            _ = try await world.pipeline.run(journey: journey)
        }
        return try await world.store.everything()
    }
}
