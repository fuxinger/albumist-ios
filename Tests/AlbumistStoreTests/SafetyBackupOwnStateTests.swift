import Foundation
import Testing
@testable import AlbumistStore
import AlbumistCore
import AlbumistTestSupport

/// A try of a restore that cannot ask the database (second review of PRIV-14, round 2): what the
/// database was seen to hold of its own (`AlbumistStore.ownDecisionsSeen`, `ownLibrarySeen`) is never
/// owed as open, so an older copy never comes over newer decisions (N1); what it was not seen to hold
/// is owed (S1, `SafetyBackupRestoreFailureTests.aDatabaseThatCannotBeAskedOwesTheMarks`), and the
/// outcome names exactly that (k2).
@Suite("A try that cannot ask the database: what it holds of its own")
struct SafetyBackupOwnStateTests {
    let base = SafetyBackupRestoreFailureTests()

    /// N1: the user renamed a trip after the copy was written (the app ended before the next copy).
    /// At the next start the database cannot be asked: nothing is owed, nothing comes back, also not
    /// at the next try, and the newer name stays.
    @Test func anOlderCopyNeverComesOverDecisionsOfTheDatabasesOwn() async throws {
        let f = try base.files()
        defer { try? FileManager.default.removeItem(at: f.dir) }
        let written: Date
        do {
            let store = try AlbumistStore(url: f.database)
            try await base.decide(in: store, overrides: 3, photos: 10)
            let snapshot = try await store.safetyBackupSnapshot()
            #expect(try await SafetyBackupWriter(url: f.copy).write(snapshot.backup, sequence: snapshot.sequence))
            written = snapshot.backup.createdAt
            try await store.setValue([AlbumistID("trip-a"): "Neu"], forKey: "user.titles")
        }
        let started = try AlbumistStore(url: f.database)
        let ownDecisions = await started.ownDecisionsSeen
        let ownLibrary = await started.ownLibrarySeen
        #expect(ownDecisions && ownLibrary)
        try await started.hideAlbumRecords(true)
        let outcome = await SafetyBackup.restoreAtLaunch(from: f.copy, into: started) { _ in true }
        try await started.hideAlbumRecords(false)
        #expect(outcome == SafetyBackupRestore(copyDate: written))
        #expect(try await started.openRestore().isNone)
        try await started.setValue(["language": "de"], forKey: "user.settings")
        let next = await SafetyBackup.restoreAtLaunch(from: f.copy, into: started) { _ in true }
        #expect(next == SafetyBackupRestore(copyDate: written))
        #expect(try await started.value([AlbumistID: String].self, forKey: "user.titles") == [AlbumistID("trip-a"): "Neu"])
    }

    /// k2: a copy with album records only and a database that cannot be asked: only they are owed,
    /// and the outcome names them, not the decisions.
    @Test func aCopyWithAlbumRecordsOnlyOwesOnlyThem() async throws {
        let f = try base.files()
        defer { try? FileManager.default.removeItem(at: f.dir) }
        do {
            let original = try AlbumistStore(url: f.database)
            try await original.saveManagedAlbums([ManagedAlbumState(albumID: "album-a", sourceID: AlbumistID("trip-a"), lastKnownTitle: "Sommer am See",
                                                                    lastKnownParentID: nil, lastKnownMembers: ["photo-0"], addedByAlbumist: ["photo-0"],
                                                                    createdByAlbumist: true)])
            let snapshot = try await original.safetyBackupSnapshot()
            #expect(!snapshot.backup.hasDecisions && snapshot.backup.hasLibraryState)
            #expect(try await SafetyBackupWriter(url: f.copy).write(snapshot.backup, sequence: snapshot.sequence))
        }
        #expect(AlbumistStore.quarantineDatabase(at: f.database) != nil)
        let rebuilt = try AlbumistStore(url: f.database)
        try await rebuilt.hideAlbumRecords(true)
        let outcome = await SafetyBackup.restoreAtLaunch(from: f.copy, into: rebuilt) { _ in true }
        try await rebuilt.hideAlbumRecords(false)
        #expect(outcome.failed == .albums && !outcome.restored)
        #expect(try await rebuilt.openRestore() == AlbumistStore.OpenRestore(library: true))
        #expect(await SafetyBackup.restoreAtLaunch(from: f.copy, into: rebuilt) { _ in true }.albums == .included)
        #expect(try await rebuilt.managedAlbums().count == 1)
    }

    /// When the database counts as seen holding a part of its own: at its opening with no restore of
    /// that part open, after a snapshot for the copy, after a restore brought the part in; a value
    /// alone while a restore is open does not count, and a reset of the decisions forgets it.
    @Test func whatTheDatabaseHoldsOfItsOwnIsSeen() async throws {
        func seen(_ store: AlbumistStore) async -> [Bool] { [await store.ownDecisionsSeen, await store.ownLibrarySeen] }
        let f = try base.files()
        defer { try? FileManager.default.removeItem(at: f.dir) }
        let (rebuilt, _) = try await base.backUpAndRebuild(f, overrides: 3, photos: 10)
        #expect(await seen(rebuilt) == [false, false])
        try await rebuilt.setOpenRestore(AlbumistStore.OpenRestore(decisions: true, library: true))
        try await rebuilt.setValue(["language": "de"], forKey: "user.settings")
        #expect(await seen(try AlbumistStore(url: f.database)) == [false, false], "a value while the restore is open counted")
        #expect(await SafetyBackup.restoreAtLaunch(from: f.copy, into: rebuilt) { _ in nil }.albums == .waiting)
        #expect(await seen(rebuilt) == [true, false])
        #expect(await SafetyBackup.restoreAtLaunch(from: f.copy, into: rebuilt) { _ in true }.albums == .included)
        #expect(await seen(rebuilt) == [true, true])
        #expect(await seen(try AlbumistStore(url: f.database)) == [true, true])

        let fresh = try AlbumistStore(url: nil)
        try await fresh.setValue([AlbumistID("trip-a"): "Sommer am See"], forKey: "user.titles")
        #expect(await seen(fresh) == [false, false])
        _ = try await fresh.safetyBackupSnapshot()
        #expect(await seen(fresh) == [true, false])
        try await fresh.resetAnalysis(includingDecisions: true)
        #expect(await seen(fresh) == [false, false])
    }
}
