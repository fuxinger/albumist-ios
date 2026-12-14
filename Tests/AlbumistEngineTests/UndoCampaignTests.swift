import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// K6: "Rückgängig" over many random libraries. Each seed builds a library of its own (own albums, smart albums, folders,
/// some named like the folders Albumist uses), random decisions (new album, extend, rename, move, merge, keep, reject),
/// runs them the way the app does (plan, executor, records), lets the user change things in Photos (photos in and out,
/// rename, move, delete, own albums, also inside Albumist's folders, with and without the album check in between) and
/// takes the change back the way `AppModel.undo` plans it. Some seeds end the app in the middle of the change ("Alles
/// rückgängig machen" of the interrupted plan) or of the undo (it goes on at the next launch), or the user declines the
/// iOS question once ("Rest rückgängig machen" follows). Rules for every seed:
/// 1. no photo is created or deleted;
/// 2. every album and folder the user has is still there (none of the user's is deleted), with the title, folder and
///    photos as the user left them: Albumist's photos leave the user's albums, the user's own changes stay;
/// 3. an album Albumist made goes, unless the user put own photos in: then it stays with exactly those;
///    a folder Albumist made goes, unless something that stays is inside;
/// 4. what stays although it is not the user's is exactly what the app names afterwards (`UndoRemainder`);
/// 5. an undo is "completed" only when nothing of the change is left, and it is once nothing is left (K6-2, Z204);
/// 6. "Alles rückgängig machen" takes an interrupted change out of the history only when its undo completed and nothing
///    of it stays in Photos, neither unproven nor kept for the user's photos (Fable round 1 on Z204, B1).
/// `ALBUMIST_UNDO_SEEDS` (default 50) and `ALBUMIST_UNDO_FIRST_SEED` (default 1) choose the seeds;
/// `ALBUMIST_UNDO_LOG=1` prints one line per seed, `ALBUMIST_UNDO_DEBUG=<seed>` (`two<seed>` for two changes) what one
/// seed did. In several files for SwiftLint's limits (Befund Z206): the library and the decisions (`+Library`), the user
/// in Photos (`+User`), the expected end (`+Expected`), the steps of one change (`+OneChange`), two changes
/// (`+TwoChanges`) and the findings in their smallest form (`+Findings`).
@Suite("Undo over random libraries (K6)")
struct UndoCampaignTests {
    static let seeds: [Int] = {
        let env = ProcessInfo.processInfo.environment
        let count = env["ALBUMIST_UNDO_SEEDS"].flatMap(Int.init) ?? 50
        let first = env["ALBUMIST_UNDO_FIRST_SEED"].flatMap(Int.init) ?? 1
        return Array(first..<(first + count))
    }()
    static let log = ProcessInfo.processInfo.environment["ALBUMIST_UNDO_LOG"] == "1"
    /// `ALBUMIST_UNDO_DEBUG`: the seed whose libraries and steps are printed.
    static let debugSeed = ProcessInfo.processInfo.environment["ALBUMIST_UNDO_DEBUG"]

    struct Random: RandomNumberGenerator {
        var state: UInt64
        init(seed: Int) { state = UInt64(seed) &* 0x9E3779B97F4A7C15 &+ 0x2545F4914F6CDD1D }
        mutating func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
        mutating func chance(_ percent: Int) -> Bool { Int.random(in: 0..<100, using: &self) < percent }
        mutating func pick<T>(_ items: [T]) -> T? { items.isEmpty ? nil : items[Int.random(in: 0..<items.count, using: &self)] }
    }

    /// The write `EndingJournal` no longer takes: the app ended there.
    struct JournalEnded: Error {}

    /// The journal stops taking writes after `saves` of them, as if the app ended there (`noteCreated` counts too).
    actor EndingJournal: ChangePlanStoring {
        let inner: AlbumistStore
        private var left: Int
        init(_ inner: AlbumistStore, saves: Int) { self.inner = inner; left = saves }
        private func tick() throws {
            guard left > 0 else { throw JournalEnded() }
            left -= 1
        }
        func save(_ plan: ChangePlan) async throws { try tick(); try await inner.save(plan) }
        func noteCreated(_ id: CollectionID, key: String, in plan: ChangePlan) async throws {
            try tick()
            try await inner.noteCreated(id, key: key, in: plan)
        }
        func withNotedIDs(_ plan: ChangePlan) async throws -> ChangePlan { try await inner.withNotedIDs(plan) }
    }

    enum Mode: String { case plain, interruptedApply, interruptedUndo }

    /// What the user did in Photos after the change, as far as the expected end state needs it.
    struct UserModel {
        var titles: [CollectionID: String] = [:]
        var parents: [CollectionID: CollectionID?] = [:]
        var deleted: Set<CollectionID> = []
        var made: Set<CollectionID> = []
        /// The user's last word per album and photo: true put in, false taken out.
        var choice: [CollectionID: [AssetID: Bool]] = [:]
        /// Albumist's photos the user took out and put back before the album check saw them gone: nobody can tell them
        /// from Albumist's, so they are not judged.
        var unclear: [CollectionID: Set<AssetID>] = [:]
        /// Albumist's photos taken out that the album check has not seen yet.
        var takenOutUnseen: [CollectionID: Set<AssetID>] = [:]
        var edits: [String] = []
    }

    /// One seed of `undoGivesTheUserTheirLibraryBack`: what was drawn for it (in the order the campaign draws it) and
    /// what the run has seen so far.
    struct Scenario {
        let seed: Int
        var rng: Random
        let assets: [AssetID]
        let before: CollectionInventory
        let mode: Mode
        /// The user declines the iOS question once, Photos does nothing once, the user puts a photo in while iOS asks.
        let declines: Bool
        let ignores: Bool
        let lateEdit: Bool
        let editCount: Int
        /// After how many journal writes the app ends (`EndingJournal`), in the modes that cut something off.
        let endAt: Int
        let store: AlbumistStore
        let library: InMemoryPhotoLibrary
        let plan: ChangePlan
        var note: String
        /// The change as it ran, or as its journal has it after the app ended.
        var executed: ChangePlan?
        /// The library right after the change (`after`) and right before the undo (`edited`), and what the user did.
        var after = CollectionInventory()
        var edited = CollectionInventory()
        var model = UserModel()
    }

    /// How the undo of one change went.
    struct UndoOutcome {
        var steps = 0
        var remainder = UndoRemainder()
        var status: PlanStatus?
        var lines: [String] = []
        /// Folder deletions that failed with "folder is not empty" (printed per seed).
        var failedFolders: [CollectionID] = []
    }

    // MARK: The test

    @Test(arguments: seeds)
    func undoGivesTheUserTheirLibraryBack(seed: Int) async throws {
        let clock = ContinuousClock()
        let started = clock.now
        var run = try await Self.scenario(seed: seed)
        try await Self.change(&run)
        #expect(await run.library.assets == Set(run.assets), "rule 1 after the change. \(run.note)")
        try await Self.userInPhotos(&run)
        var outcome = UndoOutcome()
        if run.mode == .interruptedApply {
            outcome = try await Self.undoInterrupted(run)
        } else if let executed = run.executed {
            outcome = try await Self.undoApplied(&run, executed)
        }
        let found = try await Self.checkRules(run, outcome)
        if Self.log {
            let ms = (clock.now - started).components
            Self.printLine(run, outcome, found, millis: ms.seconds * 1000 + ms.attoseconds / 1_000_000_000_000_000)
        }
    }
}
