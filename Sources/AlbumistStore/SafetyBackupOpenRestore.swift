import Foundation
import AlbumistCore

// MARK: A restore that is not done yet

extension AlbumistStore {
    /// What of the copy a restore still has to bring into this database (audit 9.12.2026, PRIV-14,
    /// N-04, N-07): marked in the database before anything of the copy is written, and each mark
    /// ends in the same transaction that brings its part in, so the mark and the rows never
    /// disagree, whatever stops the app. While a part is open, no snapshot is taken
    /// (`safetyBackupSnapshot`), so the copy keeps it, also for a later process; each start tries
    /// again (`SafetyBackup.restoreAtLaunch`). A database set aside ("Neu aufbauen") takes its marks
    /// along; the next one starts from what it holds. Only presence counts, so a mark can never be
    /// unreadable.
    public struct OpenRestore: Sendable, Equatable {
        /// The decisions (exceptions, rules, the user's values) are not in yet.
        public var decisions: Bool
        /// The album records and history are not in yet (waiting for photo access, or writing failed).
        public var library: Bool

        public init(decisions: Bool = false, library: Bool = false) {
            self.decisions = decisions
            self.library = library
        }

        /// Nothing open.
        public var isNone: Bool { !decisions && !library }
    }

    static let openDecisionsKey = "identity.restoreOpen.decisions"
    static let openLibraryKey = "identity.restoreOpen.library"

    public func openRestore() throws -> OpenRestore {
        let keys = Set(try db.query("SELECT key FROM settings WHERE key IN (?, ?)", [.text(Self.openDecisionsKey), .text(Self.openLibraryKey)])
            .compactMap { $0["key"]?.string })
        return OpenRestore(decisions: keys.contains(Self.openDecisionsKey), library: keys.contains(Self.openLibraryKey))
    }

    /// Marks exactly `open` (durably, before anything of the copy is written).
    public func setOpenRestore(_ open: OpenRestore) throws {
        try db.durably {
            try db.transaction { try writeOpenRestore(open) }
        }
    }

    private func writeOpenRestore(_ open: OpenRestore) throws {
        for (key, isOpen) in [(Self.openDecisionsKey, open.decisions), (Self.openLibraryKey, open.library)] {
            if isOpen {
                try db.execute("INSERT OR REPLACE INTO settings (key, payload) VALUES (?, ?)", [.text(key), .blob(Data("true".utf8))])
            } else {
                try db.execute("DELETE FROM settings WHERE key = ?", [.text(key)])
            }
        }
    }

    /// The decisions of a copy whose restore is open (`OpenRestore.decisions`), in one transaction
    /// that also ends that mark (`SafetyBackup.restoreAtLaunch`). Unlike `restore` it does not ask
    /// whether the database holds decisions: once the restore is open, a value the user set since
    /// (a setting changed while the analysis waited) does not keep the copy out; the copy's rows
    /// replace the database's of the same key, as they would have at the start.
    func bringBackDecisions(_ backup: SafetyBackup) throws {
        try db.durably {
            try db.transaction {
                try insertDecisions(backup)
                try db.execute("DELETE FROM settings WHERE key = ?", [.text(Self.openDecisionsKey)])
            }
        }
    }

    /// The album records and history of a copy whose restore waits for them (`OpenRestore.library`),
    /// in one transaction that also ends that mark. A database with album records or plans of its
    /// own never gets the copy's (I12): then the mark ends and false comes back.
    func bringBackLibraryState(_ backup: SafetyBackup) throws -> Bool {
        try db.durably {
            try db.transaction {
                let added = try !hasLibraryState()
                if added { try insertLibraryState(backup) }
                try db.execute("DELETE FROM settings WHERE key = ?", [.text(Self.openLibraryKey)])
                return added
            }
        }
    }
}
