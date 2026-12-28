import Foundation
import AlbumistCore

/// Albumist's albums that Photos did not show at an album check (`MissingAlbum`, Z678), each under a key of its own: which there are
/// is read at every check, what they held only of one that is there again. They stay for good, like their entries in the memory
/// outside the app, and the safety copy carries them beside the words "deleted by the user" they explain.
extension AlbumistStore {
    static let missingAlbumPrefix = "user.missingAlbum."

    private static func missingKey(_ id: CollectionID) -> String { missingAlbumPrefix + id.rawValue }

    /// The albums Photos did not show.
    public func missingAlbums() throws -> Set<CollectionID> {
        Set(try db.query("SELECT key FROM settings WHERE key >= ? AND key < ?", [.text(Self.missingAlbumPrefix), .text(Self.missingAlbumPrefix + "\u{10FFFF}")])
            .compactMap { $0["key"]?.string.map { CollectionID(String($0.dropFirst(Self.missingAlbumPrefix.count))) } })
    }

    /// What is known of those among `ids`, by id.
    public func missingAlbums(_ ids: Set<CollectionID>) throws -> [MissingAlbum] {
        try ids.sorted().compactMap { try value(MissingAlbum.self, forKey: Self.missingKey($0)) }
    }

    /// The finished changes, not taken back, that stand for each of `albums`.
    public func changesStanding(for albums: Set<CollectionID>) throws -> [CollectionID: Set<AlbumistID>] {
        guard !albums.isEmpty else { return [:] }
        let undone = try undoneTargets()
        return ChangePlan.standing(for: albums, in: try finishedPlans().filter { !undone.contains($0.id) })
    }

    /// Albums that are there again although a change that stood for them was taken back while they were missing: the album records with
    /// them, and what is left of those changes as one of its own (`AlbumMemoryRecall.openChange`). It stands in the history, "Rückgängig"
    /// takes the album back, and it costs no free album. Nil: there is none.
    public func leftOver(_ albums: [MissingAlbum], in inventory: CollectionInventory, records: [ManagedAlbumState]) throws -> AlbumMemoryRecall? {
        let undone = try undoneTargets()
        let takenBack = albums.reduce(into: [AlbumistID: Set<CollectionID>]()) { changes, album in
            for change in album.changes.intersection(undone) { changes[change, default: []].insert(album.state.albumID) }
        }
        guard !takenBack.isEmpty else { return nil }
        let plans = try finishedPlans()
        let memory = AlbumMemory(plans: plans, records: records, undone: undone.subtracting(takenBack.keys))
        let entries = plans.flatMap { plan in takenBack[plan.id].map { memory.part(of: plan, only: $0).entries } ?? [] }
        let open = Set(takenBack.keys.map { AlbumMemoryRecall.openChange($0, undone: undone) })
        return AlbumMemoryRecall(entries: entries, inventory: inventory, records: records, known: plans.filter { open.contains($0.id) }, undone: undone)
    }

    func note(missing: [MissingAlbum], found: Set<CollectionID>) throws {
        for id in found.sorted() { try removeValue(forKey: Self.missingKey(id)) }
        for album in missing { try setValue(album, forKey: Self.missingKey(album.state.albumID)) }
    }
}
