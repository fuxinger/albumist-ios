import Foundation
#if canImport(SQLite3)
import SQLite3
#else
import CSQLite
#endif

/// Value that can be bound to or read from a SQLite statement.
public enum SQLValue: Sendable, Hashable {
    case null
    case integer(Int64)
    case real(Double)
    case text(String)
    case blob(Data)

    public var int: Int? { if case .integer(let v) = self { Int(v) } else { nil } }
    public var double: Double? {
        switch self {
        case .real(let v): v
        case .integer(let v): Double(v)
        default: nil
        }
    }
    public var string: String? { if case .text(let v) = self { v } else { nil } }
    public var data: Data? {
        switch self {
        case .blob(let d): d
        case .text(let s): Data(s.utf8)
        default: nil
        }
    }
}

public typealias SQLRow = [String: SQLValue]

public struct SQLiteError: Error, CustomStringConvertible {
    public let code: Int32
    public let message: String
    public var description: String { "SQLite error \(code): \(message)" }
    /// The file itself is broken (`SQLITE_CORRUPT`, `SQLITE_NOTADB`), not only out of reach now (a full disk, a locked file).
    public var isDamaged: Bool { [SQLITE_CORRUPT, SQLITE_NOTADB].contains(code & 0xff) }

    /// Public for the app's tests of the words a full disk gets (AlbumistTests `StorageFullMessageTests`).
    public init(code: Int32, message: String) {
        self.code = code
        self.message = message
    }
}

private let SQLITE_TRANSIENT_DESTRUCTOR = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// Minimal, safe SQLite wrapper. Not thread-safe by itself – always used through the
/// `AlbumistStore` actor, which serializes access.
final class SQLiteDatabase {
    private var handle: OpaquePointer?
    private var statementCache: [String: OpaquePointer] = [:]

    private var isFile = false
    /// A transaction of `transaction` is open.
    private var inTransaction = false

    /// Rows of the `settings` table that could not be written when they were due (the marks of a
    /// restore that is not done, `AlbumistStore.setOpenRestore`, a full disk): every later write
    /// writes them first, in its own transaction, so nothing reaches the file without them, and
    /// they are paid once a write commits (second review of PRIV-14, S1). Empty: writes are as
    /// they were.
    var owedSettings: [String: Data] = [:]

    /// - Parameter readOnly: opens an existing file without changing it (`verifyIntegrity(ofFileAt:)`);
    ///   no settings are written then.
    init(path: String?, readOnly: Bool = false) throws {
        let target = path ?? ":memory:"
        let access = readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE
        let flags = access | SQLITE_OPEN_FULLMUTEX
        let rc = sqlite3_open_v2(target, &handle, flags, nil)
        guard rc == SQLITE_OK else {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "open failed"
            sqlite3_close(handle)
            throw SQLiteError(code: rc, message: message)
        }
        if readOnly { return }
        try execute("PRAGMA foreign_keys = ON")
        // Deleted content is overwritten with zeros, not only unlinked: text that must not be
        // stored (medical letters, ID cards, IBANs before a stricter mask) does not stay
        // readable in free pages of the file (second review of G2-03).
        try execute("PRAGMA secure_delete = ON")
        isFile = path != nil
        if path != nil {
            try execute("PRAGMA journal_mode = WAL")
            try execute("PRAGMA synchronous = NORMAL")
        }
    }

    deinit {
        for (_, statement) in statementCache { sqlite3_finalize(statement) }
        sqlite3_close(handle)
    }

    private func error(_ rc: Int32) -> SQLiteError {
        SQLiteError(code: rc, message: handle.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown")
    }

    private func prepare(_ sql: String) throws -> OpaquePointer {
        if let cached = statementCache[sql] {
            sqlite3_reset(cached)
            sqlite3_clear_bindings(cached)
            return cached
        }
        var statement: OpaquePointer?
        let rc = sqlite3_prepare_v2(handle, sql, -1, &statement, nil)
        guard rc == SQLITE_OK, let statement else { throw error(rc) }
        statementCache[sql] = statement
        return statement
    }

    private func bind(_ values: [SQLValue], to statement: OpaquePointer) throws {
        for (offset, value) in values.enumerated() {
            let index = Int32(offset + 1)
            let rc: Int32
            switch value {
            case .null: rc = sqlite3_bind_null(statement, index)
            case .integer(let v): rc = sqlite3_bind_int64(statement, index, v)
            case .real(let v): rc = sqlite3_bind_double(statement, index, v)
            case .text(let v): rc = sqlite3_bind_text(statement, index, v, -1, SQLITE_TRANSIENT_DESTRUCTOR)
            case .blob(let d):
                rc = d.withUnsafeBytes { buffer in
                    sqlite3_bind_blob(statement, index, buffer.baseAddress, Int32(buffer.count), SQLITE_TRANSIENT_DESTRUCTOR)
                }
            }
            guard rc == SQLITE_OK else { throw error(rc) }
        }
    }

    /// Executes one or more statements without results (multi-statement allowed when no bindings).
    /// A change outside a transaction while rows are owed (`owedSettings`) runs in one of its own.
    func execute(_ sql: String, _ values: [SQLValue] = []) throws {
        if !owedSettings.isEmpty, !inTransaction, Self.changesRows(sql) {
            try transaction { try executeNow(sql, values) }
            return
        }
        try executeNow(sql, values)
    }

    /// An INSERT, UPDATE, DELETE or REPLACE (no PRAGMA, no schema, no BEGIN or COMMIT).
    static func changesRows(_ sql: String) -> Bool {
        let head = sql.drop { $0.isWhitespace }.prefix(7).uppercased()
        return ["INSERT", "UPDATE", "DELETE", "REPLACE"].contains { head.hasPrefix($0) }
    }

    private func executeNow(_ sql: String, _ values: [SQLValue] = []) throws {
        if values.isEmpty && sql.contains(";") {
            let rc = sqlite3_exec(handle, sql, nil, nil, nil)
            guard rc == SQLITE_OK else { throw error(rc) }
            return
        }
        let statement = try prepare(sql)
        defer { sqlite3_reset(statement) }
        try bind(values, to: statement)
        var rc = sqlite3_step(statement)
        while rc == SQLITE_ROW { rc = sqlite3_step(statement) }
        guard rc == SQLITE_DONE else { throw error(rc) }
    }

    func query(_ sql: String, _ values: [SQLValue] = []) throws -> [SQLRow] {
        let statement = try prepare(sql)
        defer { sqlite3_reset(statement) }
        try bind(values, to: statement)
        var rows: [SQLRow] = []
        while true {
            let rc = sqlite3_step(statement)
            if rc == SQLITE_DONE { break }
            guard rc == SQLITE_ROW else { throw error(rc) }
            var row: SQLRow = [:]
            for i in 0..<sqlite3_column_count(statement) {
                let name = String(cString: sqlite3_column_name(statement, i))
                switch sqlite3_column_type(statement, i) {
                case SQLITE_INTEGER: row[name] = .integer(sqlite3_column_int64(statement, i))
                case SQLITE_FLOAT: row[name] = .real(sqlite3_column_double(statement, i))
                case SQLITE_TEXT: row[name] = .text(String(cString: sqlite3_column_text(statement, i)))
                case SQLITE_BLOB:
                    let count = Int(sqlite3_column_bytes(statement, i))
                    if let pointer = sqlite3_column_blob(statement, i), count > 0 {
                        row[name] = .blob(Data(bytes: pointer, count: count))
                    } else {
                        row[name] = .blob(Data())
                    }
                default: row[name] = .null
                }
            }
            rows.append(row)
        }
        return rows
    }

    /// Runs `body` with `synchronous = FULL`: the commit is on disk before this returns, even
    /// after a power loss. Used for what cannot be rebuilt from the photo library (the plan
    /// journal, Albumist's albums, the user's own decisions). Bulk analysis writes keep the
    /// faster `NORMAL`, they can always be redone.
    func durably<T>(_ body: () throws -> T) throws -> T {
        guard isFile else { return try body() }
        try execute("PRAGMA synchronous = FULL")
        defer { try? execute("PRAGMA synchronous = NORMAL") }
        return try body()
    }

    /// Writes the write-ahead log back into the file and empties it (`wal_checkpoint(TRUNCATE)`),
    /// so earlier versions of changed pages do not stay in the log. Nothing to do in memory.
    func checkpoint() throws {
        guard isFile else { return }
        try execute("PRAGMA wal_checkpoint(TRUNCATE)")
    }

    /// Whether freed content is overwritten (`PRAGMA secure_delete`).
    var securesDeletes: Bool { (try? query("PRAGMA secure_delete").first?["secure_delete"]?.int) == 1 }

    func transaction<T>(_ body: () throws -> T) throws -> T {
        try executeNow("BEGIN IMMEDIATE")
        inTransaction = true
        defer { inTransaction = false }
        do {
            // What is owed goes in first, with this transaction or not at all.
            let owed = owedSettings
            for (key, payload) in owed.sorted(by: { $0.key < $1.key }) {
                try executeNow("INSERT OR REPLACE INTO settings (key, payload) VALUES (?, ?)", [.text(key), .blob(payload)])
            }
            let result = try body()
            try executeNow("COMMIT")
            // Paid: what this transaction wrote (a row owed during it stays owed).
            for (key, payload) in owed where owedSettings[key] == payload { owedSettings[key] = nil }
            return result
        } catch {
            try? executeNow("ROLLBACK")
            throw error
        }
    }

    /// Throws when the file is damaged (`PRAGMA quick_check`: every page and index is read
    /// once, about 40 ms for 33 MB). A garbage, foreign or truncated file already fails to
    /// open; this finds a damaged page inside an otherwise valid file, which would otherwise
    /// only surface later, or not at all for an index that silently returns wrong rows.
    func verifyIntegrity() throws {
        let rows = try query("PRAGMA quick_check(1)")
        let result = rows.first?.values.first?.string
        guard result == "ok" else { throw SQLiteError(code: SQLITE_CORRUPT, message: result ?? "quick_check returned nothing") }
    }

    /// Checks the file at `path` before anything opens it for writing (finding S-12, 29.11.2026).
    /// The last writing connection to close writes the write-ahead log into the file and deletes
    /// the log (checkpoint on close): after a failed check that changed a damaged file and lost
    /// the log, so "Neu aufbauen" set aside something other than what was there. A read-only
    /// connection reads the log the same way but never checkpoints, so the file and its log stay
    /// byte for byte as they were (SQLite writes only the shared memory index, `-shm`). Same on
    /// iOS and Linux: plain `SQLITE_OPEN_READONLY`, no build options or URI parameters.
    ///
    /// No file yet: nothing to check (a new install). A read-only connection that cannot read
    /// the file without writing (a hot rollback journal of an earlier build, `SQLITE_READONLY_*`)
    /// leaves the check to the writing connection, as before, but only when no write-ahead log
    /// lies next to it: that log could be lost by the writing connection's close, so then the
    /// error is thrown and the start fails with both files as they were (second review of S-12).
    /// A file another connection holds locked fails with `SQLITE_BUSY`, never as damaged.
    /// - Returns: whether the check ran here.
    @discardableResult
    static func verifyIntegrity(ofFileAt path: String) throws -> Bool {
        let files = FileManager.default
        guard files.fileExists(atPath: path) else { return false }
        // A rollback journal next to the file is decided here, not by the read-only connection:
        // Linux's SQLite answers it with `SQLITE_READONLY_ROLLBACK`, Apple's read the file and
        // passed the check (CI 46340996852), so neither may depend on how SQLite treats it.
        let journal = (try? files.attributesOfItem(atPath: path + "-journal")[.size] as? Int) ?? 0
        if journal > 0 {
            guard !files.fileExists(atPath: path + "-wal") else {
                throw SQLiteError(code: SQLITE_READONLY | (3 << 8), message: "rollback journal next to a write-ahead log")
            }
            return false
        }
        do {
            try SQLiteDatabase(path: path, readOnly: true).verifyIntegrity()
            return true
        } catch let error as SQLiteError
                    where error.code & 0xff == SQLITE_READONLY && !files.fileExists(atPath: path + "-wal") {
            return false
        }
    }

    var userVersion: Int {
        get { (try? query("PRAGMA user_version").first?["user_version"]?.int) ?? 0 }
    }

    func setUserVersion(_ v: Int) throws { try execute("PRAGMA user_version = \(v)") }

    var changes: Int { Int(sqlite3_changes(handle)) }
}
