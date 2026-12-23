import Foundation
import AlbumistCore

extension SafetyBackup {
    /// `belongsToLibrary` for the albums Photos has now. One list is not enough to call it another library (audit 9.12.2026,
    /// PRIV-15): it can lack albums for a while (iCloud still syncing after a restore from a backup), so with full access each
    /// album it lacks is asked for on its own, and the list is read once more after `pause`, as the album check does (W3).
    /// Nil also when Photos gave no answer to any of that: what is unclear waits.
    public func belongs(to library: any PhotoLibraryWriting, access: LibraryAccess, pause: Duration = .milliseconds(300)) async -> Bool? {
        guard !managedAlbums.isEmpty, access.canRead else { return belongsToLibrary(access: access, visibleAlbums: nil) }
        let albums = managedAlbumStates().map(\.albumID)
        do {
            for isLast in [false, true] {
                let listed = try await library.currentInventory()
                let first = belongsToLibrary(access: access, visibleAlbums: Set(listed.albums.map(\.id)))
                if first == true || access != .full { return first }
                let all = try await ManagedAlbumTracker.completed(listed, with: albums, in: library)
                if belongsToLibrary(access: access, visibleAlbums: Set(all.albums.map(\.id))) == true { return true }
                if !isLast { try await Task.sleep(for: pause) }
            }
            return false
        } catch {
            return nil
        }
    }
}

/// Album records and history of a safety copy whose albums were not in the library when it was restored (PRIV-15). They stand
/// in a file of their own beside the copy, which starts anew without them, and come in as soon as their albums are there: an
/// iPhone that is still loading its library from iCloud, or an album list that was not complete. On an iPhone whose albums have
/// other identifiers they stay where they are, and nothing shows them.
public actor AlbumsAside {
    private let copy: URL
    /// The albums each file is about, read once.
    private var albums: [URL: [CollectionID]] = [:]

    /// - Parameter copy: the safety copy (`AppModel.safetyBackupURL`).
    public init(copy: URL) { self.copy = copy }

    private var prefix: String { copy.deletingPathExtension().lastPathComponent + "-albums-" }

    private var files: [URL] {
        let all = (try? FileManager.default.contentsOfDirectory(at: copy.deletingLastPathComponent(), includingPropertiesForKeys: nil)) ?? []
        return all.filter { $0.lastPathComponent.hasPrefix(prefix) }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// Whether there is anything to look for.
    public var isKeeping: Bool { !files.isEmpty }

    /// Puts the album records and the history of `backup` aside. False when that failed: then nothing may replace the copy.
    public func keep(_ backup: SafetyBackup, now: Date = Date()) -> Bool {
        var part = backup
        (part.overrides, part.rules, part.values) = ([], [], [])
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let stamp = formatter.string(from: now).replacingOccurrences(of: ":", with: "-")
        let file = copy.deletingLastPathComponent().appendingPathComponent("\(prefix)\(stamp).\(copy.pathExtension)")
        do {
            try part.write(to: file)
            return try SafetyBackup.read(from: file) == part
        } catch {
            return false
        }
    }

    /// Brings in what was put aside and whose albums are among `visible` now, by the rule of the copy itself (at least half of
    /// them). Nothing of the database's own is replaced. Returns whether something came in.
    public func bringBack(into store: AlbumistStore, visible: Set<CollectionID>) async -> Bool {
        var isBack = false
        for file in files {
            if let known = albums[file], !SafetyBackup.areThere(known, in: visible) { continue }
            // A file that cannot be read now stays for the next time.
            guard let part = try? SafetyBackup.read(from: file) else { continue }
            let its = part.managedAlbumStates().map(\.albumID)
            albums[file] = its
            guard !its.isEmpty, SafetyBackup.areThere(its, in: visible), (try? await store.joinLibraryState(part)) != nil else { continue }
            try? FileManager.default.removeItem(at: file)
            albums[file] = nil
            isBack = true
        }
        return isBack
    }
}

extension AlbumistStore {
    /// The album records and history of a copy, beside this database's own, in one transaction. A change it holds already stays as
    /// it is here; an album both know keeps this record, and what the copy says is Albumist's in it counts again.
    func joinLibraryState(_ backup: SafetyBackup) throws {
        try db.durably {
            try db.transaction {
                var part = backup
                part.plans = try backup.plans.filter { try db.query("SELECT 1 AS x FROM plans WHERE id = ? LIMIT 1", [.text($0.key)]).isEmpty }
                var records = try managedAlbums()
                for state in backup.managedAlbumStates() {
                    guard let index = records.firstIndex(where: { $0.albumID == state.albumID }) else {
                        records.append(state)
                        continue
                    }
                    records[index].addedByAlbumist.formUnion(state.addedByAlbumist.intersection(records[index].lastKnownMembers))
                    if state.createdByAlbumist { records[index].createdByAlbumist = true }
                    records[index].otherSourceIDs.formUnion(state.otherSourceIDs.union([state.sourceID]).subtracting([records[index].sourceID]))
                }
                // Those of its changes whose results were not stored yet, beside this database's own.
                let own = try value([AlbumistID].self, forKey: Self.pendingFinalizationKey) ?? []
                let brought = Set(part.plans.map(\.key))
                let pending = own + (backup.pendingFinalization ?? []).filter(brought.contains).map(AlbumistID.init)
                (part.managedAlbums, part.pendingFinalization) = ([], nil)
                try insertLibraryState(part)
                try replaceManagedAlbums(records)
                if pending != own { try setValue(pending, forKey: Self.pendingFinalizationKey) }
            }
        }
    }
}
