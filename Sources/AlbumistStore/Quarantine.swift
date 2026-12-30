import Foundation

extension AlbumistStore {
    /// How long a database set aside is kept: 30 days.
    public static let quarantineStays: TimeInterval = 30 * 24 * 3600

    /// Deletes the databases and logs set aside next to `url`, those `olderThan` so many seconds, or all of them ("Analyse neu aufbauen"
    /// deletes everything the analysis found, finding Z602: places and recognised texts stayed readable in there). A folder's name begins
    /// with its time, so the names are compared; one that is not Albumist's own stays.
    public static func forgetQuarantined(at url: URL, olderThan age: TimeInterval = 0, now: Date = Date()) {
        let folder = url.deletingLastPathComponent().appendingPathComponent("Quarantine", isDirectory: true)
        guard let aside = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil), !aside.isEmpty else { return }
        let limit = quarantineStamp(now.addingTimeInterval(-age))
        for old in aside
        where age <= 0 || (old.lastPathComponent.first?.isNumber == true && old.lastPathComponent < limit) {
            try? FileManager.default.removeItem(at: old)
        }
    }

    /// "2026-12-28T01-30-00.000Z": milliseconds, and no colon in a file's name.
    ///
    /// Not with a formatter (`ISO8601DateFormatter`): its first one in a process sets up the system's time zones, under a lock without
    /// priority. The start tidies up in the background, and the main thread waited 11.6 s for that lock with the start page's date
    /// (finding Z797). This style counts for itself.
    static func quarantineStamp(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)).replacingOccurrences(of: ":", with: "-")
    }

    /// "Neu aufbauen" after a start error: moves the database together with its write-ahead
    /// log and shared memory file into a dated folder `Quarantine/<time>` next to it. The log
    /// can hold the last saved changes, so it is never just deleted; the two newest
    /// quarantined databases are kept for support, and an older one that is larger than both; the others go. With a start that
    /// fails again and again each further tap set an empty database aside, and the third one pushed out the only good one
    /// (BEFUNDE Z792). Stray logs the database move
    /// set aside (`Quarantine/<time>-stray`, `DatabaseFile`) are counted on their own: they
    /// never push out a quarantined database; their two newest folders stay as well. Photos
    /// and albums are not involved.
    ///
    /// Returns the folder the files went to, or nil when nothing was moved: no database
    /// there, or a file could not be moved. Then the caller starts with what is there (and
    /// shows the error again) instead of losing data.
    ///
    /// A log or shared memory file of the database's other name (`DatabaseFile.otherName`)
    /// goes along when no database file of that name exists: a stale log there must never be
    /// replayed into the database that is built next.
    @discardableResult
    public static func quarantineDatabase(at url: URL, now: Date = Date(), keep: Int = 2,
                                          otherName: String? = nil) -> URL? {
        let fm = FileManager.default
        var files = ["", "-wal", "-shm"].map { url.path + $0 }.filter { fm.fileExists(atPath: $0) }
        if let other = (otherName ?? DatabaseFile.otherName(for: url.lastPathComponent)).map({ url.deletingLastPathComponent().appendingPathComponent($0).path }),
           other != url.path, !fm.fileExists(atPath: other) {
            files += ["-wal", "-shm"].map { other + $0 }.filter { fm.fileExists(atPath: $0) }
        }
        guard !files.isEmpty else { return nil }
        let folder = url.deletingLastPathComponent().appendingPathComponent("Quarantine", isDirectory: true)
        // Milliseconds and a running number: two rebuilds within a second never meet in one
        // folder (a file already there would stop the move).
        let stamp = quarantineStamp(now)
        var target = folder.appendingPathComponent(stamp, isDirectory: true)
        var attempt = 1
        while fm.fileExists(atPath: target.path) {
            attempt += 1
            target = folder.appendingPathComponent("\(stamp)-\(attempt)", isDirectory: true)
        }
        // Files already moved, so a failure half way can put them back: a database left behind
        // without its log would open silently without the last saved changes.
        var moved: [(from: String, to: String)] = []
        do {
            try fm.createDirectory(at: target, withIntermediateDirectories: true)
            // The database file last: if the log cannot be moved, the database stays usable
            // together with its log.
            for path in files.reversed() {
                let destination = target.appendingPathComponent(URL(fileURLWithPath: path).lastPathComponent).path
                try fm.moveItem(atPath: path, toPath: destination)
                moved.append((from: path, to: destination))
            }
        } catch {
            for file in moved.reversed() { try? fm.moveItem(atPath: file.to, toPath: file.from) }
            if (try? fm.contentsOfDirectory(atPath: target.path).isEmpty) == true { try? fm.removeItem(at: target) }
            return nil
        }
        let old = ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        let isStray = { (folder: URL) in folder.lastPathComponent.contains(DatabaseFile.straySuffix) }
        let databases = old.filter { !isStray($0) }.map { folder in
            (folder: folder, size: ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])) ?? [])
                .reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) })
        }
        let newest = databases.prefix(max(1, keep)).map(\.size).max() ?? 0, older = databases.dropFirst(max(1, keep))
        let best = older.map(\.size).max().flatMap { size in size > newest ? older.first { $0.size == size }?.folder : nil }
        for stale in older.map(\.folder) where stale != best { try? fm.removeItem(at: stale) }
        for stale in old.filter(isStray).dropFirst(max(1, keep)) { try? fm.removeItem(at: stale) }
        return target
    }
}
