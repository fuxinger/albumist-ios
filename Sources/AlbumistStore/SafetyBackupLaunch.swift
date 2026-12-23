import Foundation
import AlbumistCore

/// What a start of the app brought back from the copy of the user's decisions
/// (`SafetyBackup.restoreAtLaunch`, called by `AppModel.restoreFromBackupIfNeeded`): into a
/// database without decisions (rebuilt after damage, "Neu aufbauen", or a new install from an
/// iPhone backup) the decisions come back at once; album records and history only when the copy
/// belongs to this library. The overview's card "Entscheidungen zurückgeholt" says it, and also
/// what did not come back yet and why the copy stays as it is (audit 9.12.2026, PRIV-14).
public struct SafetyBackupRestore: Sendable, Equatable {
    /// What became of the copy's album records and history.
    public enum Albums: Sendable, Equatable {
        /// They came back ("Alben und den Verlauf aus der Sicherung").
        case included
        /// The copy comes from another library (a new iPhone with new album identifiers): only
        /// the decisions came back, the copy is renewed without them.
        case otherLibrary
        /// Not known yet (no photo access, or limited access that may hide the albums): they wait,
        /// and the copy is not overwritten meanwhile.
        case waiting
    }

    /// What is due but did not come back, for example because the disk is full: the database marks it
    /// as open (`AlbumistStore.OpenRestore`), so the copy keeps it unchanged, and the next try brings
    /// it (each start, and "Erneut versuchen" on the card). Never a silent outcome: whether a step
    /// worked is unclear, so it counts as not done.
    public enum Failure: Sendable, Equatable {
        /// The decisions are not in yet (nor album records and history, when the copy has them).
        case decisions
        /// The decisions are in or were not due; the album records and history are not.
        case albums
    }

    /// Something came back: the decisions, or album records and history.
    public var restored = false
    /// Nil: nothing was decided about album records and history (the copy has none, the
    /// database has its own, or writing them failed, see `failed`).
    public var albums: Albums?
    /// Nil when everything due came back.
    public var failed: Failure?
    /// Where a copy this version cannot read was put, unchanged (`SafetyBackup.setAside`): its
    /// decisions do not come back, the app starts without them.
    public var setAside: URL?
    /// When the copy was made, for the card (`restoreAtLaunch(from:into:now:belongs:)`); nil without a
    /// readable copy.
    public var copyDate: Date?

    public init(restored: Bool = false, albums: Albums? = nil, failed: Failure? = nil, setAside: URL? = nil, copyDate: Date? = nil) {
        self.restored = restored
        self.albums = albums
        self.failed = failed
        self.setAside = setAside
        self.copyDate = copyDate
    }
}

extension SafetyBackup {
    /// What is at `url` for a restore (`restoreAtLaunch(from:into:belongs:)`).
    public enum Found: Sendable, Equatable {
        /// No copy.
        case none
        case copy(SafetyBackup)
        /// The file could not be read just now (an error of the file system): a later try may.
        case unavailable
        /// The file was read, but this version can never understand it (damaged, or a copy of a
        /// newer version).
        case unreadable
    }

    public static func find(at url: URL) -> Found {
        guard FileManager.default.fileExists(atPath: url.path) else { return .none }
        let bytes: Data
        do { bytes = try Data(contentsOf: url) } catch { return .unavailable }
        do {
            guard let backup = try decode(bytes) else { return .unreadable }
            return .copy(backup)
        } catch {
            return .unreadable
        }
    }

    /// Moves a copy this version cannot understand out of the way, unchanged, next to where it was
    /// (`decisions-unreadable-<time>.json`, still part of the device backup), so a new copy can be
    /// written without ever replacing it. Nil when it could not be moved (then it stays).
    public static func setAside(_ url: URL, now: Date = Date()) -> URL? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let stamp = formatter.string(from: now).replacingOccurrences(of: ":", with: "-")
        let name = url.deletingPathExtension().lastPathComponent
        let target = url.deletingLastPathComponent().appendingPathComponent("\(name)-unreadable-\(stamp).\(url.pathExtension)")
        do {
            try FileManager.default.moveItem(at: url, to: target)
            return target
        } catch {
            return nil
        }
    }

    /// Whether the copy holds decisions of the user's: exceptions, rules or a value the user set (not
    /// only values a run stores by itself, `AlbumistStore.automaticValues`).
    public var hasDecisions: Bool {
        !overrides.isEmpty || !rules.isEmpty || values.contains { AlbumistStore.isDecisionValue($0.key) }
    }

    /// Whether the copy holds album records or history.
    public var hasLibraryState: Bool { !managedAlbums.isEmpty || !plans.isEmpty }

    /// Restores this copy into `store` at a start of the app. The decisions come back into a database
    /// that has none of the user's (`hasSafetyData`), album records and history into one without
    /// them (`hasLibraryState`) and only when `belongs` says the copy is this library's
    /// (`belongsToLibrary`; asked only then, as it reads the albums in Photos). Nothing in a database
    /// that has its own is overwritten (I12), and a second start restores nothing again.
    ///
    /// What is due is marked in the database first (`AlbumistStore.OpenRestore`) and each part ends
    /// its mark in the transaction that brings it in. While a mark stands, the copy is never written
    /// (`safetyBackupSnapshot`), also not by a later start, and each start brings what is still
    /// missing, even when the user changed something since (audit 9.12.2026, PRIV-14, N-07). A part
    /// that fails is the outcome's `failed`: nothing is swallowed.
    ///
    /// `keepAlbums` puts the album records and history of a copy that is not this library's in a place of their own, before the
    /// copy may be renewed without them (`AlbumsAside`, audit 9.12.2026, PRIV-15). False: that failed, and the copy stays.
    public func restoreAtLaunch(into store: AlbumistStore, belongs: @Sendable () async -> Bool?,
                                keepAlbums: @Sendable () async -> Bool = { true }) async -> SafetyBackupRestore {
        var result = SafetyBackupRestore()
        guard let (open, due) = await dueParts(in: store) else {
            // The database could not be asked: what of the copy it may still need counts as not done
            // (and nothing of it is written), and is owed as open to the database: a value the user
            // stores meanwhile goes in with the marks, never without them, so a later try still sees
            // the copy as needed (second review of PRIV-14, S1). Not owed is a part the database was
            // seen to hold of its own: an older copy never comes over it (round 2, N1).
            let owed = await Self.owedWhenNotAsked(store, decisions: hasDecisions, library: hasLibraryState)
            if !owed.isNone {
                await store.oweOpenRestore(owed)
                result.failed = owed.decisions ? .decisions : .albums
            }
            return result
        }
        if let failure = await mark(due, over: open, in: store) {
            result.failed = failure
            return result
        }
        if due.decisions {
            do {
                try await store.bringBackDecisions(self)
                result.restored = true
            } catch {
                result.failed = .decisions
                return result
            }
        }
        if due.library { await bringBackAlbums(into: store, belongs: belongs, keepAlbums: keepAlbums, result: &result) }
        return result
    }

    /// What the database has marked as open, and what of this copy is due: the decisions while their
    /// restore is open, or, with nothing open, into a database without decisions of the user's; album
    /// records and history likewise, and only into a database without its own (I12). Nil when the
    /// database could not be asked.
    private func dueParts(in store: AlbumistStore) async -> (open: AlbumistStore.OpenRestore, due: AlbumistStore.OpenRestore)? {
        do {
            let open = try await store.openRestore()
            let hasOwnDecisions = try await store.hasSafetyData()
            let hasOwnLibrary = try await store.hasLibraryState()
            await store.noteOwnState(open: open, decisions: hasOwnDecisions, library: hasOwnLibrary)
            let due = AlbumistStore.OpenRestore(
                decisions: hasDecisions && (open.decisions || (open.isNone && !hasOwnDecisions)),
                library: hasLibraryState && (open.library || open.isNone) && !hasOwnLibrary)
            return (open, due)
        } catch {
            return nil
        }
    }

    /// What a try that could not ask the database owes as open: each part the copy holds (`decisions`,
    /// `library`; both when the copy could not be read either) that the database was not seen to hold
    /// of its own (`AlbumistStore.ownDecisionsSeen`, `ownLibrarySeen`).
    static func owedWhenNotAsked(_ store: AlbumistStore, decisions: Bool, library: Bool) async -> AlbumistStore.OpenRestore {
        let ownDecisions = await store.ownDecisionsSeen
        let ownLibrary = await store.ownLibrarySeen
        return AlbumistStore.OpenRestore(decisions: decisions && !ownDecisions, library: library && !ownLibrary)
    }

    /// Marks exactly what is due before anything of it is written: without its mark, a later start
    /// would not know that the copy is still needed, so a part that cannot be marked is not written
    /// and counts as failed; its mark is owed to the database and goes in with the next write of
    /// anything (`AlbumistStore.setOpenRestore`). Only ending marks that are no longer needed may
    /// fail and wait for the next start (until then the copy stays as it is, nothing is lost).
    private func mark(_ due: AlbumistStore.OpenRestore, over open: AlbumistStore.OpenRestore,
                      in store: AlbumistStore) async -> SafetyBackupRestore.Failure? {
        guard due != open else { return nil }
        do {
            try await store.setOpenRestore(due)
            return nil
        } catch {
            if due.decisions && !open.decisions { return .decisions }
            if due.library && !open.library { return .albums }
            return nil
        }
    }

    /// The album records and history, once `belongs` says the copy is this library's.
    private func bringBackAlbums(into store: AlbumistStore, belongs: @Sendable () async -> Bool?, keepAlbums: @Sendable () async -> Bool,
                                 result: inout SafetyBackupRestore) async {
        switch await belongs() {
        case true?:
            do {
                if try await store.bringBackLibraryState(self) {
                    result.restored = true
                    result.albums = .included
                }
            } catch {
                result.failed = .albums
            }
        case false?:
            // Another library: only the decisions come back; the album records and the history are put aside, in case their
            // albums turn up after all, the mark ends, and the copy is renewed without them.
            guard await keepAlbums() else {
                result.failed = .albums
                return
            }
            await Self.endOpenRestore(in: store)
            result.albums = .otherLibrary
        case nil:
            result.albums = .waiting
        }
    }

    /// Restores the copy at `url` into `store` at a start of the app (`AppModel.restoreFromBackupIfNeeded`):
    /// - a readable copy as `restoreAtLaunch(into:belongs:)` says, with its date for the card;
    /// - no copy: nothing comes back, and a mark that still waited for one ends;
    /// - a copy that cannot be read just now (an error of the file system): when the database may
    ///   still need it, that is marked and counts as not done, the copy stays for the next try (the
    ///   card names the day it was last written);
    /// - a copy this version can never read (damaged, or made by a newer version): it is set aside
    ///   unchanged (`setAside`, still in the device backup), so no new copy ever replaces it, and the
    ///   app starts without it, rather than failing at every start (audit 9.12.2026, N-03). The card
    ///   says so only when the database would have needed it; a database with decisions of its own
    ///   never needs it (I12), but its copy is kept all the same (second review of PRIV-14, K1).
    public static func restoreAtLaunch(from url: URL, into store: AlbumistStore, now: Date = Date(),
                                       belongs: @Sendable (SafetyBackup) async -> Bool?) async -> SafetyBackupRestore {
        switch find(at: url) {
        case .copy(let backup):
            var result = await backup.restoreAtLaunch(into: store) {
                await belongs(backup)
            } keepAlbums: {
                await AlbumsAside(copy: url).keep(backup, now: now)
            }
            result.copyDate = backup.createdAt
            return result
        case .none:
            await endOpenRestore(in: store)
            return SafetyBackupRestore()
        case .unavailable:
            var result = await holdForUnreadCopy(in: store)
            if result.failed != nil { result.copyDate = lastWritten(url) }
            return result
        case .unreadable:
            let needed = await needsCopy(store)
            guard let moved = setAside(url, now: now) else {
                // It stays where it is; while the database needs it, nothing replaces it.
                return needed ? SafetyBackupRestore(failed: .decisions) : SafetyBackupRestore()
            }
            await endOpenRestore(in: store)
            // Nobody can say any more what was chosen in there: nothing goes to Apple on a guess (second review
            // of 22.12.2026, M5). Only once the copy is moved: settings of its own would end the need for it.
            if needed { await store.startWithMostPrivateChoices() }
            return SafetyBackupRestore(setAside: needed ? moved : nil)
        }
    }

    /// Whether the database needs a copy: a restore of one is open, or it has no decisions of its own.
    /// True when it cannot be asked (unclear counts as needed).
    private static func needsCopy(_ store: AlbumistStore) async -> Bool {
        do {
            guard try await store.openRestore().isNone else { return true }
            return try await !store.hasSafetyData()
        } catch {
            return true
        }
    }

    /// When the file at `url` was last written; nil when that cannot be read either.
    static func lastWritten(_ url: URL) -> Date? {
        do {
            return try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
        } catch {
            return nil
        }
    }

    /// A copy that is there but could not be read just now: what it holds is unknown, so a database that
    /// may still need it marks the parts it may need and counts them as not done (the next try reads the
    /// copy and ends the marks that turn out not to be needed).
    private static func holdForUnreadCopy(in store: AlbumistStore) async -> SafetyBackupRestore {
        do {
            let open = try await store.openRestore()
            let hasOwnDecisions = try await store.hasSafetyData()
            let hasOwnLibrary = try await store.hasLibraryState()
            await store.noteOwnState(open: open, decisions: hasOwnDecisions, library: hasOwnLibrary)
            let decisions = open.decisions || (open.isNone && !hasOwnDecisions)
            let marks = AlbumistStore.OpenRestore(decisions: decisions, library: open.library || (decisions && open.isNone && !hasOwnLibrary))
            guard !marks.isNone else { return SafetyBackupRestore() }
            if marks != open {
                // Failing to mark leaves the marks owed to the database (`setOpenRestore`): they go in
                // with its next write, and the hold of this process (`failed`) stands meanwhile.
                do { try await store.setOpenRestore(marks) } catch {}
            }
            return SafetyBackupRestore(failed: marks.decisions ? .decisions : .albums)
        } catch {
            // What the copy holds and what the database needs are both unknown: every part the
            // database was not seen to hold of its own counts as still needed, owed as open (S1, N1).
            let owed = await owedWhenNotAsked(store, decisions: true, library: true)
            guard !owed.isNone else { return SafetyBackupRestore() }
            await store.oweOpenRestore(owed)
            return SafetyBackupRestore(failed: owed.decisions ? .decisions : .albums)
        }
    }

    /// Ends every open mark when nothing of a copy is left to bring in. A failure leaves the marks:
    /// the copy then stays as it is until a later start ends them, which loses nothing.
    static func endOpenRestore(in store: AlbumistStore) async {
        do {
            guard try await !store.openRestore().isNone else { return }
            try await store.setOpenRestore(AlbumistStore.OpenRestore())
        } catch {
            return
        }
    }
}
