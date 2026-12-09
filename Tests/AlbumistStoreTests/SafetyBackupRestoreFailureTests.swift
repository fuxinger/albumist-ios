import Foundation
import Testing
@testable import AlbumistStore
import AlbumistCore
import AlbumistTestSupport

extension AlbumistStore {
    /// A database that refuses every write (`PRAGMA query_only`): SQLite fails each one, as on a
    /// read-only or failing disk.
    func refuseWrites(_ refuse: Bool) throws {
        try db.execute("PRAGMA query_only = \(refuse ? 1 : 0)")
    }

    /// A database that cannot be asked whether it holds album records (a table the start reads is
    /// gone, as when the file fails under it); `false` brings the table back.
    func hideAlbumRecords(_ hide: Bool) throws {
        try db.execute(hide ? "ALTER TABLE managed_albums RENAME TO managed_albums_hidden"
                            : "ALTER TABLE managed_albums_hidden RENAME TO managed_albums")
    }
}

/// A restore of the copy at a start that does not get through, or not yet (audit 9.12.2026,
/// PRIV-14, N-04, N-07, N-08, N-09): the copy stays byte for byte as it was until everything it
/// holds is back, also across starts, and the next start brings what is still missing. Real store
/// files, real copy file, real writer; a full disk as in `DataSafetyTests` (`limitFileGrowth`:
/// SQLite fails with SQLITE_FULL). Before the fix, a run after a failed restore stored its own
/// values, the next copy counted as not empty and replaced the full one, and the decisions were
/// gone for good; album records that did not come back were dropped by the next copy the same way.
@Suite("A restore of the copy that does not get through")
struct SafetyBackupRestoreFailureTests {
    struct Files {
        let dir: URL
        var database: URL { dir.appendingPathComponent("albumist.sqlite") }
        var copy: URL { dir.appendingPathComponent("Albumist Backup/decisions.json") }
        func copyBytes() throws -> Data { try Data(contentsOf: copy) }
    }

    func files() throws -> Files {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("albumist-restorefail-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return Files(dir: dir)
    }

    /// The user's state: decisions on suggestions with a name, `overrides` photos taken out of a
    /// suggestion, an album Albumist made and the plan that made it with `photos` photos.
    func decide(in store: AlbumistStore, overrides: Int, photos: Int) async throws {
        try await store.setValue([AlbumistID("trip-a"): ProposalDecision.createNew(title: nil, folderPath: nil),
                                  AlbumistID("trip-b"): .reject], forKey: "user.decisions")
        try await store.setValue([AlbumistID("trip-a"): "Sommer am See"], forKey: "user.titles")
        for i in 0..<overrides {
            try await store.addOverride(UserOverride(id: AlbumistID("o\(i)"), scope: .assetInSource(AssetID("photo-\(i)"), AlbumistID("trip-b")),
                                                     decision: .neverAdd, createdAt: Date(timeIntervalSince1970: Double(i))))
        }
        try await store.saveManagedAlbums([ManagedAlbumState(albumID: "album-a", sourceID: AlbumistID("trip-a"), lastKnownTitle: "Sommer am See",
                                                             lastKnownParentID: nil, lastKnownMembers: ["photo-0"], addedByAlbumist: ["photo-0"],
                                                             createdByAlbumist: true)])
        let ids = Set((0..<photos).map { AssetID("photo-\($0)") })
        let proposal = AlbumProposal(id: AlbumistID("trip-a"), kind: .trip, title: "Sommer am See", assetIDs: ids)
        var plan = OrganizationPlanner().makePlan(from: [ConfirmedProposal(proposal: proposal, decision: .createNew(title: nil, folderPath: nil))],
                                                  inventory: CollectionInventory())
        plan.status = .completed
        try await store.save(plan)
    }

    /// The copy is written (the app went to the background), then "Neu aufbauen" sets the database
    /// aside and a new, empty one opens.
    func backUpAndRebuild(_ f: Files, overrides: Int, photos: Int) async throws -> (store: AlbumistStore, copy: SafetyBackup) {
        do {
            let original = try AlbumistStore(url: f.database)
            try await decide(in: original, overrides: overrides, photos: photos)
            let snapshot = try await original.safetyBackupSnapshot()
            #expect(try await SafetyBackupWriter(url: f.copy).write(snapshot.backup, sequence: snapshot.sequence))
        }
        #expect(AlbumistStore.quarantineDatabase(at: f.database) != nil)
        let rebuilt = try AlbumistStore(url: f.database)
        #expect(try await !rebuilt.hasSafetyData())
        let copy = try #require(try SafetyBackup.read(from: f.copy))
        #expect(copy.overrides.count == overrides && copy.managedAlbums.count == 1 && copy.plans.count == 1)
        return (rebuilt, copy)
    }

    /// What a run stores by itself in a database without a decision (`AlbumistStore.automaticValues`).
    func storeWhatARunStores(in store: AlbumistStore) async throws {
        try await store.setValue("Europe/Berlin", forKey: "user.homeTimeZone")
        try await store.setValue(["trip": "id"], forKey: "user.tripIdentities")
        try await store.setValue(["FR-IDF": "idf"], forKey: "user.regionKeys")
        try await store.setValue([String](), forKey: "user.heldSuggestions")
    }

    /// Everything of the copy is in the database.
    func expectEverythingBack(in store: AlbumistStore, from copy: SafetyBackup) async throws {
        #expect(try await store.overrides().count == copy.overrides.count)
        #expect(try await store.managedAlbums().count == 1)
        #expect(try await store.planHistory().count == 1)
        #expect(try await store.value([AlbumistID: String].self, forKey: "user.titles") == [AlbumistID("trip-a"): "Sommer am See"])
        #expect(try await store.openRestore().isNone)
    }

    /// PRIV-14, the decisions: the disk is full at the start after "Neu aufbauen", nothing comes
    /// back. The database marks the restore as open, the outcome says it, a run then stores its own
    /// values (they are no decisions), and the copy is never written meanwhile: byte for byte as it
    /// was. The next start, with room again, brings everything back.
    @Test func decisionsThatDidNotComeBackStayInTheCopyUntilTheNextStart() async throws {
        let f = try files()
        defer { try? FileManager.default.removeItem(at: f.dir) }
        let (rebuilt, full) = try await backUpAndRebuild(f, overrides: 2_000, photos: 2_000)
        let before = try f.copyBytes()

        try await rebuilt.limitFileGrowth()
        let outcome = await SafetyBackup.restoreAtLaunch(from: f.copy, into: rebuilt) { _ in true }
        #expect(outcome == SafetyBackupRestore(failed: .decisions, copyDate: full.createdAt))
        #expect(try await rebuilt.openRestore() == AlbumistStore.OpenRestore(decisions: true, library: true))
        try await rebuilt.liftFileGrowthLimit()

        try await storeWhatARunStores(in: rebuilt)
        #expect(try await !rebuilt.hasSafetyData(), "a run's own values made the database count as holding decisions")
        await #expect(throws: SafetyBackupError.restoreOpen) { _ = try await rebuilt.safetyBackupSnapshot() }
        #expect(try f.copyBytes() == before)

        let next = await SafetyBackup.restoreAtLaunch(from: f.copy, into: rebuilt) { _ in true }
        #expect(next == SafetyBackupRestore(restored: true, albums: .included, copyDate: full.createdAt))
        try await expectEverythingBack(in: rebuilt, from: full)
        // From now on the copy follows the database again, with everything in it.
        let snapshot = try await rebuilt.safetyBackupSnapshot()
        #expect(snapshot.backup.overrides == full.overrides && snapshot.backup.managedAlbums == full.managedAlbums)
        #expect(try await SafetyBackupWriter(url: f.copy).write(snapshot.backup, sequence: snapshot.sequence))
        // A third start brings nothing again.
        #expect(await SafetyBackup.restoreAtLaunch(from: f.copy, into: rebuilt) { _ in true }.restored == false)
    }

    /// PRIV-14, the album records: the decisions come back, then the disk is full while album
    /// records and history are written (between the two steps, where the start asks whether the
    /// copy is this library's). The outcome says what is missing, the copy keeps it, and the next
    /// start brings it.
    @Test func albumRecordsThatDidNotComeBackStayInTheCopyUntilTheNextStart() async throws {
        let f = try files()
        defer { try? FileManager.default.removeItem(at: f.dir) }
        let (rebuilt, full) = try await backUpAndRebuild(f, overrides: 3, photos: 3_000)
        let before = try f.copyBytes()

        let outcome = await SafetyBackup.restoreAtLaunch(from: f.copy, into: rebuilt) { _ in
            try? await rebuilt.limitFileGrowth()
            return true
        }
        #expect(outcome == SafetyBackupRestore(restored: true, failed: .albums, copyDate: full.createdAt))
        #expect(try await rebuilt.overrides().count == 3)
        #expect(try await rebuilt.managedAlbums().isEmpty)
        #expect(try await rebuilt.openRestore() == AlbumistStore.OpenRestore(library: true))
        try await rebuilt.liftFileGrowthLimit()
        await #expect(throws: SafetyBackupError.restoreOpen) { _ = try await rebuilt.safetyBackupSnapshot() }
        #expect(try f.copyBytes() == before)

        // The next start, the same database opened again.
        let next = try AlbumistStore(url: f.database)
        let later = await SafetyBackup.restoreAtLaunch(from: f.copy, into: next) { _ in true }
        #expect(later == SafetyBackupRestore(restored: true, albums: .included, copyDate: full.createdAt))
        try await expectEverythingBack(in: next, from: full)
    }

    /// N-04: the album records wait for photo access (none at the first start). The app ends; in
    /// the next process the database is open before its start checks the copy, and the app goes to
    /// the background at once: the snapshot is refused, the copy keeps the album records. That
    /// start then brings them once the access is there.
    @Test func albumRecordsThatWaitForAccessStayInTheCopyAcrossStarts() async throws {
        let f = try files()
        defer { try? FileManager.default.removeItem(at: f.dir) }
        let (rebuilt, full) = try await backUpAndRebuild(f, overrides: 3, photos: 50)
        let first = await SafetyBackup.restoreAtLaunch(from: f.copy, into: rebuilt) { _ in nil }
        #expect(first == SafetyBackupRestore(restored: true, albums: .waiting, copyDate: full.createdAt))
        let before = try f.copyBytes()

        let second = try AlbumistStore(url: f.database)
        await #expect(throws: SafetyBackupError.restoreOpen) { _ = try await second.safetyBackupSnapshot() }
        #expect(try f.copyBytes() == before)
        let stillWaiting = await SafetyBackup.restoreAtLaunch(from: f.copy, into: second) { _ in nil }
        #expect(stillWaiting == SafetyBackupRestore(albums: .waiting, copyDate: full.createdAt))
        let later = await SafetyBackup.restoreAtLaunch(from: f.copy, into: second) { _ in true }
        #expect(later == SafetyBackupRestore(restored: true, albums: .included, copyDate: full.createdAt))
        try await expectEverythingBack(in: second, from: full)
    }

    /// While the restore is open, a change of the user's (a setting changed while the analysis
    /// waits) does not keep the decisions out: the next start still brings them (each part of the
    /// copy is due as long as its mark stands, not only into a database without decisions).
    @Test func aChangeMadeWhileTheRestoreIsOpenDoesNotKeepTheCopyOut() async throws {
        let f = try files()
        defer { try? FileManager.default.removeItem(at: f.dir) }
        let (rebuilt, full) = try await backUpAndRebuild(f, overrides: 2_000, photos: 10)
        try await rebuilt.limitFileGrowth()
        #expect(await SafetyBackup.restoreAtLaunch(from: f.copy, into: rebuilt) { _ in true }.failed == .decisions)
        try await rebuilt.liftFileGrowthLimit()
        try await rebuilt.setValue(["language": "de"], forKey: "user.settings")
        #expect(try await rebuilt.hasSafetyData())

        let next = await SafetyBackup.restoreAtLaunch(from: f.copy, into: rebuilt) { _ in true }
        #expect(next == SafetyBackupRestore(restored: true, albums: .included, copyDate: full.createdAt))
        try await expectEverythingBack(in: rebuilt, from: full)
    }

    /// The mark cannot be written (the database refuses writes): nothing of the copy is written
    /// either, the outcome says so, and the marks are owed to the database. A value the user stores
    /// then (a setting) goes in with the marks, never without them (second review of PRIV-14, S1):
    /// before, the database then counted as one with decisions of its own, the next try brought
    /// nothing and the next copy, with only that setting, replaced the full one. Now the copy stays
    /// as it was, also for a new process, and the next start brings everything.
    @Test func withoutTheMarkNothingOfTheCopyIsWritten() async throws {
        let f = try files()
        defer { try? FileManager.default.removeItem(at: f.dir) }
        let (rebuilt, full) = try await backUpAndRebuild(f, overrides: 3, photos: 10)
        let before = try f.copyBytes()
        try await rebuilt.refuseWrites(true)
        let outcome = await SafetyBackup.restoreAtLaunch(from: f.copy, into: rebuilt) { _ in true }
        try await rebuilt.refuseWrites(false)
        #expect(outcome == SafetyBackupRestore(failed: .decisions, copyDate: full.createdAt))
        #expect(try await rebuilt.overrides().isEmpty)
        #expect(try await rebuilt.rawPayload(forKey: AlbumistStore.openDecisionsKey) == nil, "not written, only owed")
        #expect(try await rebuilt.openRestore() == AlbumistStore.OpenRestore(decisions: true, library: true))
        await #expect(throws: SafetyBackupError.restoreOpen) { _ = try await rebuilt.safetyBackupSnapshot() }

        try await rebuilt.setValue(["language": "de"], forKey: "user.settings")
        #expect(try await rebuilt.rawPayload(forKey: AlbumistStore.openDecisionsKey) != nil)
        let relaunched = try AlbumistStore(url: f.database)
        #expect(try await relaunched.openRestore() == AlbumistStore.OpenRestore(decisions: true, library: true))
        await #expect(throws: SafetyBackupError.restoreOpen) { _ = try await relaunched.safetyBackupSnapshot() }
        #expect(try f.copyBytes() == before)

        let next = await SafetyBackup.restoreAtLaunch(from: f.copy, into: relaunched) { _ in true }
        #expect(next == SafetyBackupRestore(restored: true, albums: .included, copyDate: full.createdAt))
        try await expectEverythingBack(in: relaunched, from: full)
    }

    /// S1, a database that cannot be asked at the start: whether the copy is still needed is unclear,
    /// so it counts as needed, what the copy holds is owed as open, and a value the user stores
    /// before the next try goes in with the marks. The same when the copy could not be read just now
    /// either (then everything counts as needed). The next start brings everything.
    @Test func aDatabaseThatCannotBeAskedOwesTheMarks() async throws {
        for copyReadable in [true, false] {
            let f = try files()
            defer { try? FileManager.default.removeItem(at: f.dir) }
            let (rebuilt, full) = try await backUpAndRebuild(f, overrides: 3, photos: 10)
            let bytes = try f.copyBytes()
            if !copyReadable {
                try FileManager.default.removeItem(at: f.copy)
                try FileManager.default.createDirectory(at: f.copy, withIntermediateDirectories: true)
            }
            try await rebuilt.hideAlbumRecords(true)
            let outcome = await SafetyBackup.restoreAtLaunch(from: f.copy, into: rebuilt) { _ in true }
            try await rebuilt.hideAlbumRecords(false)
            #expect(outcome.failed == .decisions && !outcome.restored, "\(copyReadable)")
            #expect(try await rebuilt.openRestore() == AlbumistStore.OpenRestore(decisions: true, library: true))

            try await rebuilt.setValue(["language": "de"], forKey: "user.settings")
            let relaunched = try AlbumistStore(url: f.database)
            #expect(try await relaunched.openRestore() == AlbumistStore.OpenRestore(decisions: true, library: true))
            await #expect(throws: SafetyBackupError.restoreOpen) { _ = try await relaunched.safetyBackupSnapshot() }
            if !copyReadable {
                try FileManager.default.removeItem(at: f.copy)
                try bytes.write(to: f.copy)
            }
            #expect(try f.copyBytes() == bytes)
            let next = await SafetyBackup.restoreAtLaunch(from: f.copy, into: relaunched) { _ in true }
            #expect(next == SafetyBackupRestore(restored: true, albums: .included, copyDate: full.createdAt))
            try await expectEverythingBack(in: relaunched, from: full)
        }
    }

    /// "Neu aufbauen" while a restore is open: the database with the mark is set aside, the new one
    /// starts from what the copy holds, which is still all of it.
    @Test func aRebuildWhileTheRestoreIsOpenStartsFromTheWholeCopy() async throws {
        let f = try files()
        defer { try? FileManager.default.removeItem(at: f.dir) }
        let (rebuilt, full) = try await backUpAndRebuild(f, overrides: 2_000, photos: 10)
        try await rebuilt.limitFileGrowth()
        #expect(await SafetyBackup.restoreAtLaunch(from: f.copy, into: rebuilt) { _ in true }.failed == .decisions)
        #expect(AlbumistStore.quarantineDatabase(at: f.database) != nil)

        let again = try AlbumistStore(url: f.database)
        #expect(try await again.openRestore().isNone)
        let next = await SafetyBackup.restoreAtLaunch(from: f.copy, into: again) { _ in true }
        #expect(next == SafetyBackupRestore(restored: true, albums: .included, copyDate: full.createdAt))
        try await expectEverythingBack(in: again, from: full)
    }

    /// A copy from another library (a new iPhone): only the decisions come back, the mark ends, and
    /// the copy may follow the database again, without the album records.
    @Test func aCopyOfAnotherLibraryEndsTheMark() async throws {
        let f = try files()
        defer { try? FileManager.default.removeItem(at: f.dir) }
        let (rebuilt, full) = try await backUpAndRebuild(f, overrides: 3, photos: 10)
        let outcome = await SafetyBackup.restoreAtLaunch(from: f.copy, into: rebuilt) { _ in false }
        #expect(outcome == SafetyBackupRestore(restored: true, albums: .otherLibrary, copyDate: full.createdAt))
        #expect(try await rebuilt.openRestore().isNone)
        let snapshot = try await rebuilt.safetyBackupSnapshot()
        #expect(snapshot.backup.managedAlbums.isEmpty && snapshot.backup.overrides.count == 3)
    }
}
