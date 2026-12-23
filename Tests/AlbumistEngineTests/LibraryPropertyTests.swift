import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// A148: properties every analysis has, checked on the random libraries of `RandomLibraryTests`.
/// Fuchs 16.12.2026: „Und reicht die Prüfung der sieben Regeln? Das kann man doch bestimmt auf Master Niveau
/// aufbauen“. The seven rules there catch what breaks; these say whether the result is right: no trip without a real
/// trip, the order in which the photos come does not matter, a pause anywhere and going on later gives what one run
/// gives, the photos up to a day first and the rest later give what all of them at once give, and the same photos
/// whole weeks earlier give the same trips. A red property makes its library smaller on its own (fewer trips, albums
/// and photos while it stays red) and names the small library in the report. The rules behind them: research
/// `kampagnen/referenz-v2/FORMAT.md` (R-M1 to R-M4). A suite of its own on purpose: the campaigns pick
/// `RandomLibraryTests` by name and count its cases.
@Suite("Library properties (A148)")
struct LibraryPropertyTests {
    typealias Library = RandomLibraryTests.Library

    /// 4 libraries per property in every run; campaigns check more
    /// (`ALBUMIST_PROPERTY_FIRST_SEED=2001 ALBUMIST_PROPERTY_SEEDS=500`).
    static let seeds: [Int] = {
        let environment = ProcessInfo.processInfo.environment
        let count = environment["ALBUMIST_PROPERTY_SEEDS"].flatMap(Int.init) ?? 4
        let first = environment["ALBUMIST_PROPERTY_FIRST_SEED"].flatMap(Int.init) ?? 1
        return Array(first..<(first + count))
    }()

    /// Runs one after the other while pauses interrupt the analysis; more is "never done".
    static let maximumRuns = 60

    /// The clock the runs read and the tests move on. A class, because on Apple platforms `Locked` is the standard
    /// library's `Mutex`, which cannot be copied and so cannot be a stored property of a struct such as `Analysis`.
    final class Clock: Sendable {
        let now: Locked<Date>

        init(_ date: Date) {
            now = Locked(date)
        }
    }

    /// One analysis of a library as the random libraries run it, with conditions that can pause it and a clock that
    /// can move on (the hour without lookups after a pause, `AnalysisPipeline.foregroundOnlineCooldown`).
    struct Analysis {
        let reader: InMemoryLibraryReader
        let store: AlbumistStore
        let conditions: FakeConditions
        let pipeline: AnalysisPipeline
        let time: ManualTime
        let clock: Clock

        /// The settings of every analysis here: German names, everything else as the app ships.
        static var settings: OrganizationSettings {
            var settings = OrganizationSettings()
            settings.titleLanguage = .german
            return settings
        }

        /// `calendar`: the iPhone's calendar and time zone. The outcome export of A148 moves it (F10): the app reads each
        /// photo on the clock of its place, its trip or home (`PhotoClocks`), so the iPhone's zone should not matter.
        /// `storeURL`: a database file instead of one in memory, for a start of the app on it again (`restarted`).
        init(_ assets: [AssetSnapshot], albums: [CollectionSnapshot], pauseAfterChecks: Int? = nil, days: Int = 0,
             calendar: Calendar = Fixture.calendar, storeURL: URL? = nil) throws {
            try self.init(reader: InMemoryLibraryReader(assets: assets, inventory: CollectionInventory(albums)),
                          store: AlbumistStore(url: storeURL), conditions: FakeConditions(pauseAfterChecks: pauseAfterChecks),
                          time: ManualTime(), clock: Clock(Date().addingTimeInterval(TimeInterval(days) * 86_400)), calendar: calendar)
        }

        /// A run from its parts: a start of the app again keeps the photos, the clock and the throttle's time and
        /// opens the database anew (`restarted`). `geocoder`: who names the places (`LibraryKindTests` knows more towns).
        init(reader: InMemoryLibraryReader, store: AlbumistStore, conditions: FakeConditions, time: ManualTime, clock: Clock,
             calendar: Calendar, geocoder: any ReverseGeocoding = FakeGeocoder()) {
            self.reader = reader
            self.store = store
            self.conditions = conditions
            self.time = time
            self.clock = clock
            pipeline = AnalysisPipeline(
                store: store, reader: reader,
                analyzer: FakeContentAnalyzer(labels: { _ in [] }, text: { _ in "" }),
                geocoder: geocoder, map: DecisionLifecycleTests.map, conditions: conditions,
                settings: Self.settings, calendar: calendar, time: time.source, batchSize: 200,
                now: { clock.now.withLock { $0 } }
            )
        }

        /// An analysis made elsewhere, for the rules (`WorldExportTests`).
        init(pipeline: AnalysisPipeline, reader: InMemoryLibraryReader, store: AlbumistStore, clock: Date) {
            self.pipeline = pipeline
            self.reader = reader
            self.store = store
            conditions = FakeConditions(pauseAfterChecks: nil)
            time = ManualTime()
            self.clock = Clock(clock)
        }

        /// The suggestions after the last run.
        func outcome() async throws -> Outcome? {
            try await pipeline.latestProposals().map(Outcome.init)
        }

        /// The checks for a pause one whole run made (`FakeConditions`).
        var checks: Int { conditions.state.withLock { $0.checks } }

        /// Time passes: the clock of the runs and the one of the geocoder's throttle.
        func later(by seconds: TimeInterval) {
            clock.now.withLock { $0 = $0.addingTimeInterval(seconds) }
            time.now.withLock { $0 += .seconds(seconds) }
        }
    }

    /// A random source of its own for each seed and property, the same in every run.
    static func random(_ seed: Int, _ property: UInt64) -> RandomLibraryTests.Seeded {
        RandomLibraryTests.Seeded(state: UInt64(seed) &* 0x9E37_79B9_7F4A_7C15 ^ property)
    }

    /// The result of one run without a pause; nil when the run did not finish. `days`: the clock of the run that much
    /// earlier or later.
    static func once(_ library: Library, days: Int = 0) async throws -> (outcome: Outcome, checks: Int)? {
        let analysis = try Analysis(library.assets, albums: library.albums, days: days)
        guard try await analysis.pipeline.run().isComplete, let outcome = try await analysis.outcome() else { return nil }
        return (outcome, analysis.checks)
    }

    // MARK: R-M1 no invented trips

    /// No trip without a real trip: at least half of the photos with a place in each trip suggestion were taken on
    /// one of the library's trips, not at home or anywhere else (R-M1, A148-SOLLWERTE/r1). Routine visits (E30-50)
    /// and recurring holidays (E30-53) make fewer trips, never more, so no exception is needed here.
    static func inventedTrip(_ library: Library) async throws -> String? {
        guard let outcome = try await once(library)?.outcome else { return "the analysis did not finish" }
        let located = Set(library.assets.filter { $0.location != nil }.map(\.id))
        let travelled = Set(library.trips.flatMap(\.photos))
        for trip in outcome.proposals.values.sorted(by: { $0.title < $1.title }) where trip.kind == .trip {
            let placed = trip.assetIDs.intersection(located)
            let real = placed.intersection(travelled).count
            if placed.isEmpty || real * 2 < placed.count {
                return "trip „\(trip.title)“ (\(trip.assetIDs.count) photos): only \(real) of its \(placed.count) photos "
                    + "with a place were taken on a trip"
            }
        }
        return nil
    }

    @Test(arguments: seeds)
    func noTripWithoutARealTrip(seed: Int) async throws {
        try await Self.expect(seed: seed, "No trip without a real trip (R-M1)") { try await Self.inventedTrip($0) }
    }

    // MARK: R-M2 the order does not matter

    /// The same photos and albums in another order give the same suggestions (R-M2). PhotoKit hands them over sorted
    /// by date, but photos taken in the same second and the albums come in no fixed order.
    static func orderMatters(_ library: Library, seed: Int) async throws -> String? {
        guard let straight = try await once(library)?.outcome else { return "the analysis did not finish" }
        var random = random(seed, 0xA148_0002)
        var shuffled = library
        shuffled.assets.shuffle(using: &random)
        shuffled.albums.shuffle(using: &random)
        guard let mixed = try await once(shuffled)?.outcome else { return "the analysis of the shuffled photos did not finish" }
        let differences = straight.differences(from: mixed)
        return differences.isEmpty ? nil : "in another order: " + differences.joined(separator: "; ")
    }

    @Test(arguments: seeds)
    func theOrderOfThePhotosDoesNotMatter(seed: Int) async throws {
        try await Self.expect(seed: seed, "The order does not matter (R-M2)") { try await Self.orderMatters($0, seed: seed) }
    }

    // MARK: a pause anywhere

    /// Paused again and again at random points and started again each time, the analysis ends, and one more run after
    /// the hour gives the suggestions of one run without a pause (Prüfliste: Pause, Neustart). Until that hour the
    /// towns a pause cut off may be missing on purpose: a run soon after a pause does not ask Apple again
    /// (`AnalysisPipeline.lastForegroundOnlineLookup`, device test 15.11.2026), so a trip may be named after its
    /// region ("Toskana") instead of its town ("Malcesine") until then.
    static func pauseMatters(_ library: Library, seed: Int) async throws -> String? {
        guard let first = try await once(library) else { return "the analysis did not finish" }
        let (straight, checks) = first
        var random = random(seed, 0xA148_0003)
        let paused = try Analysis(library.assets, albums: library.albums,
                                  pauseAfterChecks: Int.random(in: 0..<max(1, checks), using: &random))
        var runs = 1
        while !(try await paused.pipeline.run().isComplete) {
            guard runs < maximumRuns else {
                return "not complete after \(runs) runs with pauses (one run without a pause makes \(checks) checks)"
            }
            runs += 1
            paused.conditions.set(pauseAfterChecks: Int.random(in: max(1, checks / 8)...max(1, checks / 2), using: &random))
        }
        paused.later(by: AnalysisPipeline.foregroundOnlineCooldown + 60)
        paused.conditions.set(pauseAfterChecks: nil)
        guard try await paused.pipeline.run().isComplete, let resumed = try await paused.outcome() else {
            return "the run after the hour did not finish (after \(runs) runs with pauses)"
        }
        let differences = straight.differences(from: resumed)
        return differences.isEmpty ? nil : "after \(runs) runs with pauses and one after the hour: " + differences.joined(separator: "; ")
    }

    @Test(arguments: seeds)
    func aPauseAnywhereGivesTheSameResult(seed: Int) async throws {
        try await Self.expect(seed: seed, "A pause anywhere gives the same result") { try await Self.pauseMatters($0, seed: seed) }
    }

    // MARK: R-M3 two stages

    /// The day from which the photos come in the second stage, fixed for the seed so that a smaller library keeps it:
    /// a day inside one of the library's trips of two days or more, so that the second stage has to finish a trip the
    /// first one began (the mutation probe of A148 kept a trip without its new photos, M08, and a random day hardly
    /// ever fell into a trip). Without such a trip, a day between a fifth and four fifths of the library's span.
    static func cut(_ library: Library, seed: Int) -> Date? {
        var random = random(seed, 0xA148_0004)
        if let trip = library.trips.filter({ $0.days >= 2 }).randomElement(using: &random) {
            let day = Int.random(in: 1..<trip.days, using: &random)
            return Fixture.calendar.startOfDay(for: trip.start).addingTimeInterval(TimeInterval(day) * 86_400)
        }
        let dates = library.assets.compactMap(\.creationDate)
        guard let first = dates.min(), let last = dates.max(), first < last else { return nil }
        let share = Double.random(in: 0.2...0.8, using: &random)
        return Fixture.calendar.startOfDay(for: first.addingTimeInterval(last.timeIntervalSince(first) * share))
    }

    /// The photos up to a day analysed first and the rest added afterwards give what all of them at once give
    /// (R-M3): the library as it grows on the iPhone.
    static func stagesMatter(_ library: Library, cut: Date) async throws -> String? {
        guard let whole = try await once(library)?.outcome else { return "the analysis did not finish" }
        let early = library.assets.filter { ($0.creationDate ?? .distantPast) < cut }
        let earlyIDs = Set(early.map(\.id))
        let earlyAlbums = library.albums.map { album in
            var album = album
            album.assetIDs.formIntersection(earlyIDs)
            return album
        }
        let analysis = try Analysis(early, albums: earlyAlbums)
        guard try await analysis.pipeline.run().isComplete else { return "the first stage did not finish" }
        await analysis.reader.set(assets: library.assets)
        await analysis.reader.set(inventory: CollectionInventory(library.albums))
        guard try await analysis.pipeline.run().isComplete, let staged = try await analysis.outcome() else {
            return "the second stage did not finish"
        }
        let differences = whole.differences(from: staged)
        let day = RandomLibraryTests.iso(cut)
        return differences.isEmpty ? nil : "photos until \(day) first, the rest later: " + differences.joined(separator: "; ")
    }

    /// The libraries where two stages once differed (Z273, A137 Linux runs 23 to 26: the cover the app draws by the id), in
    /// every run besides the seeds (Fable test plan B14). 940 017 is a frequent place, not a trip. 3 040 001: the region's key (Z329).
    static let stageSeeds = seeds + [690_164, 750_062, 750_275, 760_189, 770_399, 830_285, 860_363, 870_201, 870_361,
                                     900_199, 930_356, 940_017, 940_185, 950_078, 3_040_001].filter { !seeds.contains($0) }

    @Test(arguments: stageSeeds)
    func twoStagesGiveWhatOneGives(seed: Int) async throws {
        guard let cut = Self.cut(RandomLibraryTests.library(seed: seed), seed: seed) else { return }
        try await Self.expect(seed: seed, "Two stages give what one gives (R-M3)") { try await Self.stagesMatter($0, cut: cut) }
    }

    // MARK: R-M4 whole days earlier

    /// The same photos 364 or 728 days earlier, and the clock with them, give the same trips: each with the same photos
    /// (R-M4). Whole weeks keep the weekday and nearly the same daylight saving time, which the app takes from the place
    /// (`TimeZoneFinder`), so no photo moves to another local day. Names and months change with the dates; only the
    /// members count.
    static func shiftMatters(_ library: Library, seed: Int) async throws -> String? {
        guard let straight = try await once(library)?.outcome else { return "the analysis did not finish" }
        var random = random(seed, 0xA148_0005)
        let days = -364 * Int.random(in: 1...2, using: &random)
        var shifted = library
        shifted.assets = library.assets.map { asset in
            var asset = asset
            asset.creationDate = asset.creationDate?.addingTimeInterval(TimeInterval(days) * 86_400)
            return asset
        }
        guard let moved = try await once(shifted, days: days)?.outcome else { return "the analysis of the earlier photos did not finish" }
        let before = Set(straight.proposals.values.filter { $0.kind == .trip }.map(\.assetIDs))
        let after = Set(moved.proposals.values.filter { $0.kind == .trip }.map(\.assetIDs))
        guard before != after else { return nil }
        let only = before.subtracting(after).map(\.count).sorted(), new = after.subtracting(before).map(\.count).sorted()
        return "\(-days) days earlier: trips with \(only) photos only before, with \(new) photos only after"
    }

    @Test(arguments: seeds)
    func wholeDaysEarlierGiveTheSameTrips(seed: Int) async throws {
        try await Self.expect(seed: seed, "Whole days earlier give the same trips (R-M4)") { try await Self.shiftMatters($0, seed: seed) }
    }
}
