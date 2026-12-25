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
    /// The user's settings (`OrganizationSettings`, read by the app; `StartValues` in the engine).
    public static let userSettingsKey = "user.settings"

    /// What is open: marked in the database, or owed to it (`setOpenRestore`).
    public func openRestore() throws -> OpenRestore { try Self.openRestore(in: db) }

    static func openRestore(in db: SQLiteDatabase) throws -> OpenRestore {
        let marked = Set(try db.query("SELECT key FROM settings WHERE key IN (?, ?)", [.text(Self.openDecisionsKey), .text(Self.openLibraryKey)])
            .compactMap { $0["key"]?.string })
        let keys = marked.union(db.owedSettings.keys)
        return OpenRestore(decisions: keys.contains(Self.openDecisionsKey), library: keys.contains(Self.openLibraryKey))
    }

    /// What a try of a restore or a snapshot found this database to hold of its own while the parts
    /// in `open` waited for the copy (`ownDecisionsSeen`, `ownLibrarySeen`): a part of its own with no
    /// restore of it open is its own for good.
    public func noteOwnState(open: OpenRestore, decisions: Bool, library: Bool) {
        if decisions && !open.decisions { ownDecisionsSeen = true }
        if library && !open.library { ownLibrarySeen = true }
    }

    /// Marks exactly `open` (durably, before anything of the copy is written). When that cannot be
    /// written (a full disk), the marks of `open` are owed to the database: `openRestore` counts them
    /// at once, and the next write of anything writes them first, in its transaction
    /// (`SQLiteDatabase.owedSettings`). A value the user stores meanwhile (a setting, the end of the
    /// introduction) therefore never makes the database count as one with decisions of its own while
    /// the copy's are not in, in this process or after a relaunch (second review of PRIV-14, S1).
    public func setOpenRestore(_ open: OpenRestore) throws {
        do {
            try db.durably {
                try db.transaction { try writeOpenRestore(open) }
            }
        } catch {
            // What is owed of the marks is `open` now.
            db.owedSettings[Self.openDecisionsKey] = nil
            db.owedSettings[Self.openLibraryKey] = nil
            oweOpenRestore(open)
            throw error
        }
    }

    /// Owes the marks of `open` to the database without writing them now (`SQLiteDatabase.owedSettings`;
    /// added to what is owed already): `openRestore` counts them at once, and the next write of anything
    /// writes them first. For a try that could not tell whether the copy is still needed (the database
    /// or the copy could not be read): it counts as needed, and a value the user stores meanwhile never
    /// makes the database look like one with decisions of its own (second review of PRIV-14, S1). When
    /// nothing is written before the app ends, the next start decides from what the database holds.
    public func oweOpenRestore(_ open: OpenRestore) {
        for (key, isOpen) in [(Self.openDecisionsKey, open.decisions), (Self.openLibraryKey, open.library)] where isOpen {
            db.owedSettings[key] = Self.openMark
        }
    }

    /// What a mark holds (only its presence counts).
    private static let openMark = Data("true".utf8)

    private func writeOpenRestore(_ open: OpenRestore) throws {
        for (key, isOpen) in [(Self.openDecisionsKey, open.decisions), (Self.openLibraryKey, open.library)] {
            if isOpen {
                try db.execute("INSERT OR REPLACE INTO settings (key, payload) VALUES (?, ?)", [.text(key), .blob(Self.openMark)])
            } else {
                try db.execute("DELETE FROM settings WHERE key = ?", [.text(key)])
            }
        }
    }

    /// The decisions of a copy whose restore is open (`OpenRestore.decisions`), in one transaction
    /// that also ends that mark (`SafetyBackup.restoreAtLaunch`). Unlike `restore` it does not ask
    /// whether the database holds decisions: once the restore is open, a value the user set since
    /// (a setting changed while the analysis waited) does not keep the copy out; the copy's rows
    /// replace the database's of the same key, as they would have at the start, and the card says
    /// that the settings came back. Only a more private choice made meanwhile stays
    /// (`keepingStricterPrivacy`).
    func bringBackDecisions(_ backup: SafetyBackup) throws {
        try db.durably {
            try db.transaction {
                try insertDecisions(try keepingStricterPrivacy(backup))
                try db.execute("DELETE FROM settings WHERE key = ?", [.text(Self.openDecisionsKey)])
            }
        }
        ownDecisionsSeen = true
    }

    /// The copy, with a more private choice the user made in the settings the database holds now kept
    /// (`PrivacySettings.keepingStricterChoices`): settings stored while the restore was open hold what
    /// the user chose meanwhile, and the copy never makes such a choice less private, so nothing goes to
    /// Apple that the user said no to last (second review of PRIV-14, S4). Settings of the copy this build
    /// cannot read never replace readable ones of the database, they are kept aside unchanged, only a more
    /// private choice they still show comes in (`PrivacySettings.readable`); readable ones of the copy
    /// replace unreadable ones (the start sets an unreadable value aside, `StartValues`).
    func keepingStricterPrivacy(_ backup: SafetyBackup) throws -> SafetyBackup {
        guard let index = backup.values.firstIndex(where: { $0.key == Self.userSettingsKey }),
              let stored = try db.query("SELECT payload FROM settings WHERE key = ?", [.text(Self.userSettingsKey)]).first?["payload"]?.data,
              let current = Self.settings(stored, encoder: encoder, decoder: decoder) else { return backup }
        var merged = backup
        guard var settings = Self.settings(backup.values[index].payload, encoder: encoder, decoder: decoder) else {
            // Kept aside unchanged, as a start keeps a value it cannot read (`setAsideIfUnreadable`):
            // in the database and the next copy, read by no one (round 2, N6).
            merged.values[index].key = Self.setAsideKey(for: Self.userSettingsKey, now: Date())
            if let choices = PrivacySettings.readable(in: backup.values[index].payload) {
                var kept = current
                kept.privacy = current.privacy.keepingStricterChoices(of: choices)
                kept.reminders = OrganizationSettings.afterUnreadable(backup.values[index].payload).reminders.keepingQuieterChoices(of: current.reminders)
                merged.values.append(SafetyBackup.Row(key: Self.userSettingsKey, payload: try encoder.encode(kept)))
            }
            return merged
        }
        let privacy = settings.privacy.keepingStricterChoices(of: current.privacy)
        let reminders = settings.reminders.keepingQuieterChoices(of: current.reminders)
        guard privacy != settings.privacy || reminders != settings.reminders else { return backup }
        (settings.privacy, settings.reminders) = (privacy, reminders)
        merged.values[index].payload = try encoder.encode(settings)
        return merged
    }

    /// The settings of a start whose copy cannot be read (`OrganizationSettings.afterUnreadable`); the
    /// ones the database holds stay. Not written: this start goes by them all the same (`AppModel`).
    func startWithMostPrivateChoices() {
        do {
            guard try db.query("SELECT 1 AS x FROM settings WHERE key = ?", [.text(Self.userSettingsKey)]).isEmpty else { return }
            try setValue(OrganizationSettings.afterUnreadable(nil), forKey: Self.userSettingsKey)
        } catch {}
    }

    /// Settings read the way the app reads them (the fields added since from the defaults); nil when
    /// this build cannot read them.
    private static func settings(_ data: Data, encoder: JSONEncoder, decoder: JSONDecoder) -> OrganizationSettings? {
        do {
            return try StoredDefaults.decode(OrganizationSettings.self, from: data, defaults: OrganizationSettings(), encoder: encoder, decoder: decoder)
        } catch {
            return nil
        }
    }

    /// The album records and history of a copy whose restore waits for them (`OpenRestore.library`),
    /// in one transaction that also ends that mark. A database with album records or plans of its
    /// own never gets the copy's (I12): then the mark ends and false comes back.
    func bringBackLibraryState(_ backup: SafetyBackup) throws -> Bool {
        let added = try db.durably {
            try db.transaction {
                let added = try !hasLibraryState()
                if added { try insertLibraryState(backup) }
                try db.execute("DELETE FROM settings WHERE key = ?", [.text(Self.openLibraryKey)])
                return added
            }
        }
        ownLibrarySeen = true
        return added
    }
}
