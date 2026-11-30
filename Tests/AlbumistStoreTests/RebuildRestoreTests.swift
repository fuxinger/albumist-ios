import Foundation
import Synchronization
import Testing
@testable import AlbumistStore
import AlbumistCore
import AlbumistTestSupport

/// AlbumistFlowUITests.test4_DecisionsComeBackAfterRebuild here instead of on the simulator
/// (rebuild stage S6, plan of 26.11.2026 section 4; about 8 simulator minutes). The UI test made
/// decisions and a plan, sent the app to the background (the copy is written:
/// `AppModel.writeSafetyBackupNow`), started it with `-AlbumistUITestRebuildDatabase` (the
/// database is set aside as by "Neu aufbauen": `AlbumistStore.quarantineDatabase`) and asserted
/// that the decisions came back ("Entscheidungen zurückgeholt"), with album records and history
/// ("Alben und den Verlauf aus der Sicherung"), that the history is not empty and that the card
/// goes. Here the same files go the same way, and the start restores through
/// `SafetyBackup.restoreAtLaunch`, the order `AppModel.restoreFromBackupIfNeeded` uses.
@Suite("Decisions come back after a rebuild")
struct RebuildRestoreTests {
    static let decisionsKey = "user.decisions"
    static let titlesKey = "user.titles"
    static let decisions: [AlbumistID: ProposalDecision] = [AlbumistID("trip-rom"): .createNew(title: nil, folderPath: nil),
                                                            AlbumistID("trip-paris"): .reject]
    static let titles: [AlbumistID: String] = [AlbumistID("trip-rom"): "Rom im Mai"]

    struct Files {
        let dir: URL
        var database: URL { dir.appendingPathComponent("albumist.sqlite") }
        var copy: URL { dir.appendingPathComponent("Albumist Backup/decisions.json") }
    }

    func files() throws -> Files {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("albumist-rebuild-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return Files(dir: dir)
    }

    /// The decisions and the plan of the UI test's first part: a suggestion decided and named,
    /// one rejected, an album Albumist made and the plan that made it, in the history.
    func decide(in store: AlbumistStore) async throws -> ChangePlan {
        try await store.setValue(Self.decisions, forKey: Self.decisionsKey)
        try await store.setValue(Self.titles, forKey: Self.titlesKey)
        try await store.addOverride(UserOverride(scope: .asset("a"), decision: .ignoreAsset))
        try await store.saveManagedAlbums([ManagedAlbumState(albumID: "album-rom", sourceID: AlbumistID("trip-rom"), lastKnownTitle: "Rom im Mai",
                                                             lastKnownParentID: nil, lastKnownMembers: ["1"], addedByAlbumist: ["1"],
                                                             createdByAlbumist: true)])
        var plan = OrganizationPlanner().makePlan(from: [], inventory: CollectionInventory())
        plan.status = .completed
        try await store.save(plan)
        return plan
    }

    /// Going to the background writes the copy (`AppModel.writeSafetyBackup`), then the next
    /// start sets the database aside and opens a new one.
    func backUpAndRebuild(_ f: Files, at time: Date) async throws -> (store: AlbumistStore, copy: SafetyBackup) {
        do {
            let original = try AlbumistStore(url: f.database)
            _ = try await decide(in: original)
            let snapshot = try await original.safetyBackupSnapshot(now: time)
            #expect(try await SafetyBackupWriter(url: f.copy).write(snapshot.backup, sequence: snapshot.sequence))
        }
        #expect(AlbumistStore.quarantineDatabase(at: f.database) != nil)
        let rebuilt = try AlbumistStore(url: f.database)
        #expect(try await !rebuilt.hasSafetyData())
        return (rebuilt, try #require(try SafetyBackup.read(from: f.copy)))
    }

    @Test func theDecisionsAndTheHistoryComeBackOnceAfterARebuild() async throws {
        let f = try files()
        defer { try? FileManager.default.removeItem(at: f.dir) }
        let time = Date(timeIntervalSince1970: 1_800_000_000)
        let (store, copy) = try await backUpAndRebuild(f, at: time)
        let asked = Locked(0)
        let outcome = await copy.restoreAtLaunch(into: store) {
            asked.withLock { $0 += 1 }
            return copy.belongsToLibrary(access: .full, visibleAlbums: ["album-rom", "user-album"])
        }
        // "Entscheidungen zurückgeholt", with "Alben und den Verlauf aus der Sicherung".
        #expect(outcome == SafetyBackupRestore(restored: true, albums: .included), "The decisions did not come back after the rebuild")
        #expect(asked.withLock { $0 } == 1)
        #expect(try await store.value([AlbumistID: ProposalDecision].self, forKey: Self.decisionsKey)
                == Self.decisions)
        #expect(try await store.value([AlbumistID: String].self, forKey: Self.titlesKey) == Self.titles)
        #expect(try await store.overrides().count == 1)
        #expect(try await store.managedAlbums().map(\.albumID) == ["album-rom"])
        // "The history is empty after the restore": it holds the plan, and the card's date is
        // the copy's ("Zuletzt gesichert").
        #expect(try await store.planHistory().count == 1, "The history is empty after the restore")
        #expect(copy.createdAt == time)
        // The next start restores nothing again: the card does not come back, nothing doubles.
        let again = await copy.restoreAtLaunch(into: store) { true }
        #expect(again == SafetyBackupRestore(restored: false, albums: nil))
        #expect(try await store.planHistory().count == 1)
        #expect(try await store.overrides().count == 1)
    }

    /// Without photo access the decisions come back at once and the album records wait; once
    /// the access confirms the library they follow (`AppModel.restoreWaitingLibraryState`).
    @Test func withoutPhotoAccessTheAlbumRecordsWaitAndFollowLater() async throws {
        let f = try files()
        defer { try? FileManager.default.removeItem(at: f.dir) }
        let (store, copy) = try await backUpAndRebuild(f, at: Date(timeIntervalSince1970: 1_800_000_000))
        let first = await copy.restoreAtLaunch(into: store) { copy.belongsToLibrary(access: .notDetermined, visibleAlbums: nil) }
        #expect(first == SafetyBackupRestore(restored: true, albums: .waiting))
        #expect(try await store.value([AlbumistID: String].self, forKey: Self.titlesKey) == Self.titles)
        #expect(try await store.planHistory().isEmpty)
        let later = await copy.restoreAtLaunch(into: store) { copy.belongsToLibrary(access: .full, visibleAlbums: ["album-rom"]) }
        #expect(later == SafetyBackupRestore(restored: true, albums: .included))
        #expect(try await store.planHistory().count == 1)
    }

    /// A copy from another library (a new iPhone): only the decisions, no album records that
    /// would read as "deleted by you"; a copy without albums never asks for the photo access.
    @Test func aCopyOfAnotherLibraryBringsBackOnlyTheDecisions() async throws {
        let f = try files()
        defer { try? FileManager.default.removeItem(at: f.dir) }
        let (store, copy) = try await backUpAndRebuild(f, at: Date(timeIntervalSince1970: 1_800_000_000))
        let outcome = await copy.restoreAtLaunch(into: store) { copy.belongsToLibrary(access: .full, visibleAlbums: ["other"]) }
        #expect(outcome == SafetyBackupRestore(restored: true, albums: .otherLibrary))
        #expect(try await store.managedAlbums().isEmpty)
        #expect(try await store.planHistory().isEmpty)
        #expect(try await store.overrides().count == 1)

        let empty = try AlbumistStore(url: nil)
        var decisionsOnly = copy
        decisionsOnly.managedAlbums = []
        decisionsOnly.plans = []
        let asked = Locked(0)
        let quiet = await decisionsOnly.restoreAtLaunch(into: empty) {
            asked.withLock { $0 += 1 }
            return nil
        }
        #expect(quiet == SafetyBackupRestore(restored: true, albums: nil))
        #expect(asked.withLock { $0 } == 0)
    }
}
