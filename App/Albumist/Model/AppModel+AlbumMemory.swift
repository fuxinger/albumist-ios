import Foundation
import AlbumistCore
import AlbumistEngine
import AlbumistStore

/// The memory of Albumist's own albums outside the app (A173, E30-108; Fuchs 22.12.2026: „Es muss einfach 100% funktionieren
/// ohne Fragen“): deleted and installed again, Albumist finds its albums, the history and "Rückgängig" by itself, as soon as it
/// may read all photos. The rules are `AlbumMemoryKeeper` (tested on Linux: Reinstall*Tests, AlbumMemory*Tests).
extension AppModel {
    /// Takes back what the memory holds and this database lacks. Returns whether something came back; the caller reads the
    /// albums anew then. `visible`: the album list just read, to look again for albums that were missing before; without it only
    /// a database that has not met the memory yet asks.
    func bringBackAlbums(visible: CollectionInventory? = nil) async -> Bool {
        // The copy of the decisions comes first: what it brings is newer than the memory. While it waits, this waits too.
        guard mayBringBackAlbums, access == .full else { return false }
        let fromCopy = await bringBackAlbumsAside(visible: visible)
        var fromMemory = false
        if let albumMemory, await albumMemory.mayRecall(visible: visible ?? CollectionInventory()) {
            fromMemory = await albumMemory.recall(access: access)
        }
        guard fromCopy || fromMemory else { return false }
        if let records = try? await store?.managedAlbums() { managedAlbums = records }
        saveSafetyBackup()
        return true
    }

    /// The album records and history of a copy whose albums were not there when it was restored (PRIV-15): in, once they are.
    private func bringBackAlbumsAside(visible: CollectionInventory?) async -> Bool {
        guard UITestSupport.allowsSafetyBackup, let store, let url = try? Self.safetyBackupURL() else { return false }
        if albumsAside == nil { albumsAside = AlbumsAside(copy: url) }
        guard let albumsAside, await albumsAside.isKeeping else { return false }
        var list = visible
        if list == nil { list = try? await library.currentInventory() }
        guard let list else { return false }
        return await albumsAside.bringBack(into: store, visible: Set(list.albums.map(\.id)))
    }

    /// The access was granted or widened: what the memory holds comes back now, before the first analysis suggests albums.
    func bringBackAlbumsAfterAccessChange() async {
        if await bringBackAlbums() { await refreshDerived() }
    }

    /// Makes the memory hold what the database says now. Nobody waits for it; iOS is asked for the time it takes.
    func rememberAlbums() {
        guard let albumMemory else { return }
        let time = BackgroundAssertion(name: "Albumist album memory")
        Task {
            await albumMemory.sync()
            time.end()
        }
    }

    /// The journal of a change that is carried out: with the memory, also outside the app, step by step.
    func changeJournal(_ store: AlbumistStore) -> any ChangePlanStoring {
        albumMemory.map { RememberingPlanStore(store: store, keeper: $0) } ?? store
    }

    /// The last line of the diagnostic report: numbers only.
    func albumMemoryLine() async -> String {
        guard let report = await albumMemory?.report else { return "album memory none" }
        return "album memory entries \(report.entries), bytes \(report.bytes), written \(report.written), removed \(report.removed), "
            + "failed \(report.failed), unreachable \(report.isUnreachable), waiting \(report.waiting), "
            + "brought back changes \(report.recalledChanges), albums \(report.recalledAlbums), "
            + "not in Photos \((try? await store?.missingAlbums().count) ?? 0)"
    }
}
