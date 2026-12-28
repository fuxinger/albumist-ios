import Foundation
import Testing
@testable import AlbumistStore
import AlbumistCore
import AlbumistTestSupport

/// The rules around the copy file and the copies of a database (audit 9.12.2026, N-03, N-08, N-09,
/// PRIV-14): no copy, a copy that cannot be read now or never, values a run stores by itself, the
/// order of copies after "Neu aufbauen", a damaged rule version, and when the app may write.
@Suite("The copy file and the order of copies")
struct SafetyBackupCopyRulesTests {
    let base = SafetyBackupRestoreFailureTests()

    /// No copy any more (the user deleted it with the app's data, say): a mark that still waited for
    /// it ends, so the copy is written again from what the database holds.
    @Test func withoutACopyNothingWaits() async throws {
        let f = try base.files()
        defer { try? FileManager.default.removeItem(at: f.dir) }
        let store = try AlbumistStore(url: f.database)
        try await store.setOpenRestore(AlbumistStore.OpenRestore(decisions: true, library: true))
        #expect(await SafetyBackup.restoreAtLaunch(from: f.copy, into: store) { _ in true } == SafetyBackupRestore())
        #expect(try await store.openRestore().isNone)
        _ = try await store.safetyBackupSnapshot()
    }

    /// A copy that cannot be read just now (here: a folder where the file should be, which every
    /// read fails on): whether it is needed is unclear, so the database marks it as open and the
    /// outcome counts it as not done, with the day the file was last written for the card. Once it
    /// can be read, the next start brings everything.
    @Test func aCopyThatCannotBeReadJustNowCountsAsNotDone() async throws {
        let f = try base.files()
        defer { try? FileManager.default.removeItem(at: f.dir) }
        let (rebuilt, full) = try await base.backUpAndRebuild(f, overrides: 3, photos: 10)
        let bytes = try f.copyBytes()
        try FileManager.default.removeItem(at: f.copy)
        try FileManager.default.createDirectory(at: f.copy, withIntermediateDirectories: true)

        let outcome = await SafetyBackup.restoreAtLaunch(from: f.copy, into: rebuilt) { _ in true }
        // The card names the day the copy was last written (K3), not the day of the start.
        let written = try #require(try FileManager.default.attributesOfItem(atPath: f.copy.path)[.modificationDate] as? Date)
        #expect(outcome == SafetyBackupRestore(failed: .decisions, copyDate: written))
        #expect(try await rebuilt.openRestore() == AlbumistStore.OpenRestore(decisions: true, library: true))
        await #expect(throws: SafetyBackupError.restoreOpen) { _ = try await rebuilt.safetyBackupSnapshot() }

        try FileManager.default.removeItem(at: f.copy)
        try bytes.write(to: f.copy)
        let next = await SafetyBackup.restoreAtLaunch(from: f.copy, into: rebuilt) { _ in true }
        #expect(next == SafetyBackupRestore(restored: true, albums: .included, copyDate: full.createdAt))
        try await base.expectEverythingBack(in: rebuilt, from: full)
    }

    /// A copy this version can never read (damaged, or written by a newer version) into a database
    /// that would need it: set aside unchanged next to where it was, the start goes on without it
    /// and says so, and a new copy can be written without ever replacing it. A database with
    /// decisions of its own does not need it (I12): it is set aside as well, without a word.
    @Test func aCopyThisVersionCannotReadIsSetAsideUnchanged() async throws {
        let newer = Data(#"{"formatVersion":99,"createdAt":0,"schemaVersion":1,"overrides":[],"rules":[],"managedAlbums":[],"plans":[],"values":[]}"#.utf8)
        for bytes in [Data("not a copy".utf8), newer] {
            let f = try base.files()
            defer { try? FileManager.default.removeItem(at: f.dir) }
            try FileManager.default.createDirectory(at: f.copy.deletingLastPathComponent(), withIntermediateDirectories: true)
            try bytes.write(to: f.copy)
            let fresh = try AlbumistStore(url: f.database)
            let outcome = await SafetyBackup.restoreAtLaunch(from: f.copy, into: fresh, now: Date(timeIntervalSince1970: 1_790_000_000)) { _ in true }
            let aside = try #require(outcome.setAside)
            #expect(outcome == SafetyBackupRestore(setAside: aside))
            #expect(aside.lastPathComponent.hasPrefix("decisions-unreadable-"))
            #expect(aside.deletingLastPathComponent().standardizedFileURL == f.copy.deletingLastPathComponent().standardizedFileURL)
            #expect(try Data(contentsOf: aside) == bytes)
            #expect(!FileManager.default.fileExists(atPath: f.copy.path))
            #expect(try await fresh.openRestore().isNone)
            // What was chosen in there nobody can say any more: nothing goes to Apple on a guess (22.12.2026, M5).
            #expect(try await fresh.value(OrganizationSettings.self, forKey: "user.settings")?.privacy == .mostPrivate)

            // A database with decisions of its own does not need it (I12): the start says nothing, but
            // the copy is set aside all the same, so the next copy does not replace it (K1).
            try bytes.write(to: f.copy)
            try await fresh.setValue(["language": "de"], forKey: "user.settings")
            #expect(await SafetyBackup.restoreAtLaunch(from: f.copy, into: fresh, now: Date(timeIntervalSince1970: 1_790_000_100)) { _ in true }
                    == SafetyBackupRestore())
            #expect(!FileManager.default.fileExists(atPath: f.copy.path))
            let kept = try FileManager.default.contentsOfDirectory(at: f.copy.deletingLastPathComponent(), includingPropertiesForKeys: nil)
                .filter { $0.lastPathComponent.hasPrefix("decisions-unreadable-") }
            #expect(kept.count == 2)
            #expect(try kept.allSatisfy { try Data(contentsOf: $0) == bytes })
            let snapshot = try await fresh.safetyBackupSnapshot()
            #expect(try await SafetyBackupWriter(url: f.copy).write(snapshot.backup, sequence: snapshot.sequence))
            #expect(try kept.allSatisfy { try Data(contentsOf: $0) == bytes })
        }
    }

    /// Only the values a run stores by itself: no decisions. Such a database restores the copy, and
    /// its snapshot never replaces a copy with decisions; a copy holding only them is empty.
    @Test func valuesARunStoresByItselfAreNoDecisions() async throws {
        let f = try base.files()
        defer { try? FileManager.default.removeItem(at: f.dir) }
        let (rebuilt, _) = try await base.backUpAndRebuild(f, overrides: 3, photos: 10)
        let before = try f.copyBytes()
        try await base.storeWhatARunStores(in: rebuilt)
        #expect(try await !rebuilt.hasSafetyData())
        let snapshot = try await rebuilt.safetyBackupSnapshot()
        #expect(snapshot.backup.isEmpty && !snapshot.backup.hasDecisions)
        #expect(try await SafetyBackupWriter(url: f.copy).write(snapshot.backup, sequence: snapshot.sequence) == false)
        #expect(try f.copyBytes() == before)
        for key in AlbumistStore.automaticValues {
            #expect(AlbumistStore.isSafetyValue(key) && !AlbumistStore.isDecisionValue(key), "\(key)")
        }
        #expect(AlbumistStore.isDecisionValue("user.decisions") && AlbumistStore.isDecisionValue("user.settings"))
        #expect(!AlbumistStore.isDecisionValue(AlbumistStore.openDecisionsKey) && !AlbumistStore.isDecisionValue("identity.database"))
    }

    /// An album Photos did not show (BEFUNDE Z678): the copy carries what is known of it, so it is Albumist's again also after a rebuild.
    /// Noted by the album check, not by the user: alone it is no reason to keep or to restore a copy.
    @Test func theCopyCarriesTheAlbumsPhotosDidNotShow() async throws {
        let f = try base.files()
        defer { try? FileManager.default.removeItem(at: f.dir) }
        let state = ManagedAlbumState(albumID: "Rom", sourceID: AlbumistID("trip"), lastKnownTitle: "Rom", lastKnownParentID: nil,
                                      lastKnownMembers: ["a", "b"], addedByAlbumist: ["a", "b"], createdByAlbumist: true)
        let missing = MissingAlbum(state: state, notes: [AlbumistID("word")], changes: [AlbumistID("change")])
        let store = try AlbumistStore(url: f.database)
        try await store.note(missing: [missing], found: [])
        #expect(try await !store.hasSafetyData())
        #expect(try await store.safetyBackupSnapshot().backup.isEmpty)

        try await store.setValue(["language": "de"], forKey: "user.settings")
        let copy = try await store.safetyBackup(), fresh = try AlbumistStore(url: nil)
        #expect(try await fresh.restore(copy, includingLibraryState: true))
        #expect(try await fresh.missingAlbums() == ["Rom"])
        #expect(try await fresh.missingAlbums(["Rom", "Paris"]) == [missing])
        try await fresh.note(missing: [], found: ["Rom"])
        #expect(try await fresh.missingAlbums().isEmpty)
    }

    /// N-08: after "Neu aufbauen" in the same process, the new database's copies come after the old
    /// one's: the app's one writer takes them at once, not only once their count passed the old one.
    @Test func copiesOfARebuiltDatabaseComeAfterTheOldOnes() async throws {
        let f = try base.files()
        defer { try? FileManager.default.removeItem(at: f.dir) }
        let writer = SafetyBackupWriter(url: f.copy)
        let old = try AlbumistStore(url: f.database)
        try await base.decide(in: old, overrides: 3, photos: 10)
        for _ in 0..<5 {
            let snapshot = try await old.safetyBackupSnapshot()
            #expect(try await writer.write(snapshot.backup, sequence: snapshot.sequence))
        }
        #expect(AlbumistStore.quarantineDatabase(at: f.database) != nil)
        let rebuilt = try AlbumistStore(url: f.database)
        #expect(await SafetyBackup.restoreAtLaunch(from: f.copy, into: rebuilt) { _ in true }.restored)
        try await rebuilt.setValue([AlbumistID("trip-c"): ProposalDecision.reject], forKey: "user.decisions")
        let first = try await rebuilt.safetyBackupSnapshot()
        #expect(try await writer.write(first.backup, sequence: first.sequence), "the first copy of the new database was refused as older")
        let written = try #require(try SafetyBackup.read(from: f.copy))
        #expect(written.values.contains { $0.key == "user.decisions" && $0.payload == first.backup.values.first { $0.key == "user.decisions" }?.payload })
    }

    /// N-09: a rule version the column cannot hold (a damaged copy) counts as the first version
    /// instead of ending every start; the restore goes through.
    @Test func aRuleVersionTheColumnCannotHoldCountsAsTheFirst() async throws {
        let c = try await DataSafetyTests().contents()
        let source = try AlbumistStore(url: nil)
        try await source.saveRule(c.rule)
        let copy = try await source.safetyBackup()
        for number in [1e300, -1e300, Double.nan, Double.infinity, 2.5] {
            var damaged = copy
            damaged.rules[0].number = number
            let fresh = try AlbumistStore(url: nil)
            #expect(try await fresh.restore(damaged, includingLibraryState: true))
            #expect(try await fresh.rowCount("rules", where: "version = 1") == 1, "\(number)")
        }
    }

    /// Which statements carry the marks owed to the database (`SQLiteDatabase.owedSettings`, S1):
    /// every change of rows, nothing else.
    @Test func onlyChangesOfRowsCarryOwedMarks() {
        for sql in ["INSERT INTO x VALUES (1)", "  insert or replace into settings", "UPDATE x SET a = 1", "DELETE FROM x",
                    "REPLACE INTO x VALUES (1)", "\n\tDELETE FROM x"] {
            #expect(SQLiteDatabase.changesRows(sql), "\(sql)")
        }
        for sql in ["PRAGMA query_only = 1", "SELECT 1", "BEGIN IMMEDIATE", "COMMIT", "ROLLBACK", "CREATE TABLE x (a)",
                    "ALTER TABLE x RENAME TO y"] {
            #expect(!SQLiteDatabase.changesRows(sql), "\(sql)")
        }
    }

    /// When the app may write the copy (`AppModel.writeSafetyBackup`): only once its start checked
    /// the copy, never from a start that failed, not while a restore did not get through.
    @Test func theAppWritesTheCopyOnlyAfterACheckedStart() {
        for checked in [false, true] {
            for failed in [false, true] {
                for restoreFailed in [false, true] {
                    #expect(SafetyBackupWriter.mayWrite(startChecked: checked, startFailed: failed, restoreFailed: restoreFailed)
                            == (checked && !failed && !restoreFailed))
                }
            }
        }
    }
}
