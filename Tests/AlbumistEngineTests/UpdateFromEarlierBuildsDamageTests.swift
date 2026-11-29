import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistStore
import AlbumistCore
import AlbumistTestSupport

/// The damaged and the new cases of the update test (split from `UpdateFromEarlierBuildsTests` for the length limits).
@Suite("Update from builds 41 and 48: damaged and new files")
struct UpdateFromEarlierBuildsDamageTests {
    typealias Update = UpdateFromEarlierBuildsTests
    static let builds = Update.builds

    /// A new install: no files at all. The database starts empty at the current schema.
    @Test func aNewInstallOpensAnEmptyDatabase() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("albumist-new-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let s = try Update.open(dir)
        #expect(await s.schemaVersion == 7)
        #expect(try await s.hasSafetyData() == false)
        #expect(try await s.planHistory().isEmpty)
        #expect(try await s.openInterruptedPlan() == nil)
        #expect(try await Update.settings(s) == nil)
        #expect(try await Update.pipeline(s).homeSettings() == HomeSettings())
        #expect(try await s.identity().isNew)
        // No backup copy yet: nothing to restore, nothing fails.
        #expect(try SafetyBackup.read(from: dir.appendingPathComponent("decisions.json")) == nil)
    }

    /// A database file of the build cut off (a broken copy, a full disk while it was copied):
    /// it does not open, it is not changed, and nothing new is opened over it. "Neu aufbauen"
    /// sets it aside, and the build's backup copy brings the decisions and the history back.
    @Test(arguments: builds)
    func aCutOffDatabaseOfTheBuildIsNeverOpenedOverAndTheBackupBringsItBack(_ build: String) async throws {
        let m = try Update.manifest(build)
        let dir = try Update.installed(build)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent(DatabaseFile.name)
        let whole = try Data(contentsOf: url)
        try whole.prefix(whole.count / 2).write(to: url)
        let cut = try Data(contentsOf: url)
        #expect(throws: SQLiteError.self) { _ = try Update.open(dir) }
        #expect(try Data(contentsOf: url) == cut)
        let aside = try #require(AlbumistStore.quarantineDatabase(at: url))
        #expect(try Data(contentsOf: aside.appendingPathComponent(DatabaseFile.name)) == cut)
        let rebuilt = try Update.open(dir)
        #expect(try await rebuilt.hasSafetyData() == false)
        let backup = try #require(try SafetyBackup.read(from: dir.appendingPathComponent("decisions.json")))
        #expect(try await rebuilt.restore(backup, includingLibraryState: true))
        #expect(try await rebuilt.overrides().count == m.overrides)
        #expect(try await rebuilt.openInterruptedPlan()?.id.rawValue == m.planC)
        #expect(try await rebuilt.planHistory().count == m.statuses.count)
    }

    /// As above, but as an iPhone keeps the files of an app that was ended: the last changes
    /// are in the write-ahead log next to the database (`albumist.sqlite-wal`). The open that
    /// fails must leave both as they were, so "Neu aufbauen" sets both aside (`Quarantine`).
    ///
    /// Finding of the update test (29.11.2026): it does not. The connection the failed check
    /// opened is closed, and SQLite's close writes the log into the damaged file and deletes
    /// the log (checkpoint on close); "Neu aufbauen" then finds the database without its log.
    /// The decisions still come back from the backup copy; changes after the last copy are only
    /// in the damaged file. Kept as a known issue until the open checks the file read-only first
    /// (or turns the checkpoint on close off); it fails as soon as that is fixed.
    @Test func aDamagedDatabaseWithItsLogIsLeftAsItWasWhenItDoesNotOpen() async throws {
        let dir = try Update.installed("UpdateFromBuild48")
        let ended = FileManager.default.temporaryDirectory.appendingPathComponent("albumist-ended-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: ended, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: dir)
            try? FileManager.default.removeItem(at: ended)
        }
        let s = try Update.open(dir)
        _ = try await s.ignoreAssets(["asset-000010"])
        // The files while the app still has the database open (ended right after a change).
        for file in [DatabaseFile.name, DatabaseFile.name + "-wal", DatabaseFile.name + "-shm"] {
            try FileManager.default.copyItem(at: dir.appendingPathComponent(file), to: ended.appendingPathComponent(file))
        }
        let url = ended.appendingPathComponent(DatabaseFile.name), log = ended.appendingPathComponent(DatabaseFile.name + "-wal")
        let whole = try Data(contentsOf: url)
        try whole.prefix(whole.count / 2).write(to: url)
        let cut = try Data(contentsOf: url), logged = try Data(contentsOf: log)
        #expect(!logged.isEmpty)
        #expect(throws: SQLiteError.self) { _ = try AlbumistStore(url: url) }
        withKnownIssue("A failed open writes the log into the damaged file and deletes it (checkpoint on close)") {
            #expect((try? Data(contentsOf: url)) == cut)
            #expect(FileManager.default.fileExists(atPath: log.path))
            #expect((try? Data(contentsOf: log)) == logged)
        }
    }

    /// The build's backup copy cut off: reading it fails out loud (never an empty copy that
    /// would pass for "nothing saved"), and an empty database never writes over it.
    @Test(arguments: builds)
    func aCutOffBackupCopyOfTheBuildIsNotTakenForEmptyNorOverwritten(_ build: String) async throws {
        let dir = try Update.installed(build)
        defer { try? FileManager.default.removeItem(at: dir) }
        let copy = dir.appendingPathComponent("decisions.json")
        let whole = try Data(contentsOf: copy)
        try whole.prefix(whole.count / 2).write(to: copy)
        let cut = try Data(contentsOf: copy)
        #expect(throws: (any Error).self) { _ = try SafetyBackup.read(from: copy) }
        let empty = try AlbumistStore(url: nil)
        let snapshot = try await empty.safetyBackupSnapshot()
        #expect(try await SafetyBackupWriter(url: copy).write(snapshot.backup, sequence: snapshot.sequence) == false)
        #expect(try Data(contentsOf: copy) == cut)
    }
}
