import Foundation
import Testing
#if canImport(SQLite3)
import SQLite3
#else
import CSQLite
#endif
@testable import AlbumistStore
import AlbumistCore

/// Second review of S-12 (29.11.2026): the read-only check at the start and the files it cannot
/// read alone. A hot rollback journal (an earlier build ended in the middle of a change) goes to
/// the writing connection, which rolls it back; with a write-ahead log next to it the start
/// fails instead and changes nothing. A database another connection holds locked is busy, never
/// damaged, and is left as it is.
@Suite("Database check: hot journal and locked file")
struct DatabaseLockAndJournalTests {
    static let rows = 2_000

    func folder() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("albumist-lock-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func files(_ url: URL, _ suffixes: [String] = ["", "-wal", "-journal"]) -> [Data?] {
        suffixes.map { try? Data(contentsOf: URL(fileURLWithPath: url.path + $0)) }
    }

    /// An Albumist database in rollback mode with one row in `probe`, copied while a change that
    /// spilled into the file is still open: the copy has a hot journal (`-journal`).
    func hotJournal(in dir: URL) throws -> URL {
        let live = dir.appendingPathComponent("live.sqlite"), url = dir.appendingPathComponent("albumist.sqlite")
        _ = try AlbumistStore(url: live)
        let db = try SQLiteDatabase(path: live.path)
        try db.execute("PRAGMA journal_mode = DELETE")
        try db.execute("CREATE TABLE probe(a INTEGER PRIMARY KEY, b TEXT)")
        try db.execute("INSERT INTO probe VALUES (1, 'kept')")
        try db.execute("PRAGMA cache_size = 5")
        try db.execute("BEGIN")
        try db.execute("""
            WITH RECURSIVE c(x) AS (SELECT 2 UNION ALL SELECT x + 1 FROM c WHERE x < \(Self.rows)) \
            INSERT INTO probe SELECT x, hex(randomblob(40)) FROM c
            """)
        for suffix in ["", "-journal"] {
            try FileManager.default.copyItem(atPath: live.path + suffix, toPath: url.path + suffix)
        }
        try db.execute("ROLLBACK")
        #expect(FileManager.default.fileExists(atPath: url.path + "-journal"), "the change spilled into the file")
        return url
    }

    @Test func aHotRollbackJournalGoesToTheWritingConnectionWhichRollsItBack() async throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = try hotJournal(in: dir)
        #expect(try SQLiteDatabase.verifyIntegrity(ofFileAt: url.path) == false)
        let store = try AlbumistStore(url: url)
        #expect(await store.schemaVersion == 7)
        #expect(try await store.probeTexts() == ["kept"])
        #expect(try await store.journalMode() == "wal")
        #expect(!FileManager.default.fileExists(atPath: url.path + "-journal"))
    }

    /// The read-only check cannot roll the journal back, and a log lies next to the file: the
    /// writing connection could lose that log on close, so the start fails and changes nothing.
    @Test func aHotRollbackJournalWithALogNextToItFailsAndChangesNothing() async throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = try hotJournal(in: dir)
        try Data(repeating: 0x37, count: 8_192).write(to: URL(fileURLWithPath: url.path + "-wal"))
        let before = files(url)
        let error = try #require(throws: SQLiteError.self) { try SQLiteDatabase.verifyIntegrity(ofFileAt: url.path) }
        #expect(error.code & 0xff == SQLITE_READONLY)
        #expect(throws: SQLiteError.self) { _ = try AlbumistStore(url: url) }
        #expect(files(url) == before)
    }

    /// Another connection holds the database (`locking_mode = EXCLUSIVE` in WAL mode, or a writer
    /// in rollback mode that spilled into the file): busy, not damaged, and nothing changes.
    @Test(arguments: [true, false])
    func aLockedDatabaseIsBusyNotDamagedAndStaysAsItIs(wal: Bool) async throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("albumist.sqlite")
        _ = try AlbumistStore(url: url)
        let other = try SQLiteDatabase(path: url.path)
        if wal {
            try other.execute("PRAGMA locking_mode = EXCLUSIVE")
            try other.execute("CREATE TABLE probe(a)")
        } else {
            try other.execute("PRAGMA journal_mode = DELETE")
            try other.execute("PRAGMA cache_size = 5")
            try other.execute("CREATE TABLE probe(a INTEGER PRIMARY KEY, b TEXT)")
            try other.execute("BEGIN")
            try other.execute("""
                WITH RECURSIVE c(x) AS (SELECT 1 UNION ALL SELECT x + 1 FROM c WHERE x < \(Self.rows)) \
                INSERT INTO probe SELECT x, hex(randomblob(40)) FROM c
                """)
        }
        let before = files(url)
        let error = try #require(throws: SQLiteError.self) { _ = try AlbumistStore(url: url) }
        #expect(error.code & 0xff == SQLITE_BUSY)
        #expect(error.code & 0xff != SQLITE_CORRUPT)
        #expect(files(url) == before)
        if !wal { try other.execute("ROLLBACK") }
        _ = other
    }
}

extension AlbumistStore {
    /// The rows of the test table `probe` (`DatabaseLockAndJournalTests`).
    func probeTexts() throws -> [String] { try db.query("SELECT b FROM probe ORDER BY a").compactMap { $0["b"]?.string } }
    func journalMode() throws -> String? { try db.query("PRAGMA journal_mode").first?["journal_mode"]?.string }
}
