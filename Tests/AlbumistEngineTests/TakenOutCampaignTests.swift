import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistEngine
import AlbumistStore
import AlbumistTestSupport

/// Someone takes photos out of trips, puts some back, splits and merges the trips, takes that back, names them, sets them aside, starts
/// the app again: in any order, as the dice fall (Z594). After every act the rule of `TakenOutCheck` holds: a photo taken out is in no
/// trip's page, album, count, map or film until its user puts it back, and no other photo is missing there.
///
/// No test of the campaigns before asked this: they take photos out and change trips, and compare two analyses of the same decisions
/// (`SelfCheckDecisionTests`), never what the screens show with what the user said.
///
/// `ALBUMIST_TAKENOUT_SEEDS` (default 6), `ALBUMIST_TAKENOUT_FIRST_SEED` (default 1) and `ALBUMIST_TAKENOUT_ACTS` (default 14) choose
/// more: `ALBUMIST_TAKENOUT_SEEDS=500 ALBUMIST_TAKENOUT_FIRST_SEED=1000 swift test --filter TakenOutCampaignTests`. A red run names its
/// seed and the acts left once each one that is not needed for it is dropped.
@Suite("Photos taken out, and whatever happens to their trips (Z594)", .linuxOnEveryPush)
struct TakenOutCampaignTests {
    typealias Seeded = RandomLibraryTests.Seeded

    static func number(_ name: String, _ usual: Int) -> Int {
        ProcessInfo.processInfo.environment["ALBUMIST_TAKENOUT_\(name)"].flatMap(Int.init) ?? usual
    }

    static let seeds = Array(number("FIRST_SEED", 1)..<number("FIRST_SEED", 1) + number("SEEDS", 6))

    @Test(arguments: seeds)
    func staysOut(seed: Int) async throws {
        var chance = Seeded(state: UInt64(seed)), acts = TakenOutAct.some(Self.number("ACTS", 14), &chance)
        let library = Self.library(&chance)
        guard var wrong = try await Self.play(acts, in: library) else { return }
        // Smaller while it stays red: first what came after, then act by act.
        acts = Array(acts.prefix(wrong.after))
        for index in acts.indices.reversed() where acts.count > 1 {
            var fewer = acts
            fewer.remove(at: index)
            if let still = try await Self.play(fewer, in: library) { (acts, wrong) = (Array(fewer.prefix(still.after)), still) }
        }
        Issue.record("seed \(seed): \(wrong.story.joined(separator: "; ")): \(wrong.differences.map(\.description).joined(separator: ", "))")
    }

    struct Wrong {
        /// How many acts it took, what they were, and what the app shows wrongly after them.
        var after: Int, story: [String], differences: [TakenOutCheck.Difference]
    }

    /// Plays `acts` from the first analysis on; nil when the app shows what the user left at every step.
    static func play(_ acts: [TakenOutAct], in library: [AssetSnapshot]) async throws -> Wrong? {
        let folder = try LibraryPropertyTests.DatabaseFolder()
        var player = try TakenOutPlayer(user: TripUser(library, storeURL: folder.url), url: folder.url), story: [String] = []
        try await player.user.analyse()
        for (index, act) in acts.enumerated() {
            story.append(try await player.play(act))
            let differences = try await player.whereCutOff + player.user.differences()
            if !differences.isEmpty { return Wrong(after: index + 1, story: story, differences: differences) }
        }
        return nil
    }

    /// Two towns for each stay: with one for all, a trip split twice would be three visits to a place, and no trip (Z271).
    static let towns: [(Double, Double)] = [
        (41.8986, 12.4769), (43.7696, 11.2558), (40.8518, 14.2681), (45.4384, 12.3270), (44.4949, 11.3426),
        (45.0703, 7.6869), (43.3188, 11.3308), (38.1157, 13.3615), (45.4642, 9.1900), (41.1171, 16.8719),
    ]

    /// Three to five stays days apart, with some photos that have no place, and home before, between and after.
    static func library(_ chance: inout Seeded) -> [AssetSnapshot] {
        var library = LibraryBuilder(), day = Fixture.date("2025-03-01"), stays: [ClosedRange<Date>] = []
        let calendar = Fixture.calendar
        func later(_ days: Int, _ date: Date, hour: Int = 0) -> Date { calendar.date(byAdding: DateComponents(day: days, hour: hour), to: date)! }
        let places = towns.map { GeoCoordinate(latitude: $0.0, longitude: $0.1) }.shuffled(using: &chance)
        for index in 0..<Int.random(in: 3...5, using: &chance) {
            let first = later(Int.random(in: 4...12, using: &chance), day), days = Int.random(in: 2...6, using: &chance)
            for offset in 0..<days {
                for shot in 0..<Int.random(in: 2...6, using: &chance) {
                    let hasPlace = Int.random(in: 0..<8, using: &chance) > 0
                    _ = library.photo(at: later(offset, first, hour: 9 + shot), hasPlace ? places[index * 2 + offset * 2 / days] : nil)
                }
            }
            day = later(days, first)
            stays.append(first...day)
        }
        var home = Fixture.date("2025-01-01")
        while home < later(40, day) {
            if !stays.contains(where: { $0.contains(home) }) {
                _ = library.photo(at: later(0, home, hour: 8), Fixture.Places.munichHome)
                _ = library.photo(at: later(0, home, hour: 19), Bool.random(using: &chance) ? Fixture.Places.munichHome : nil)
            }
            home = later(1, home)
        }
        return library.assets
    }
}
