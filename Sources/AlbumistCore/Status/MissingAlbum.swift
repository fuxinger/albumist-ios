import Foundation

/// An album of Albumist's that Photos did not show at an album check (Z678). It counts as deleted by the user, for which it cannot be
/// told apart from one that is only missing for a while (iCloud Photos switched off and on again). Should Photos show it again under
/// its id, it is Albumist's as if it had never been missing, however long that took (Fuchs 22.12.2026, E30-108: „Es muss einfach 100%
/// funktionieren ohne Fragen“).
public struct MissingAlbum: Hashable, Sendable, Codable {
    /// The record as it was. Compared with the album that is there again, it tells what the user changed in it meanwhile.
    public var state: ManagedAlbumState
    /// The words "deleted by the user" noted because of it (`UserOverride.id`): only these go again, never one of the user's own.
    public var notes: Set<AlbumistID>
    /// The changes that stood for it (`ChangePlan.standing`): one that is taken back while the album is missing cannot take the album
    /// back with it.
    public var changes: Set<AlbumistID>

    public init(state: ManagedAlbumState, notes: Set<AlbumistID> = [], changes: Set<AlbumistID> = []) {
        (self.state, self.notes, self.changes) = (state, notes, changes)
    }
}

extension UserOverride {
    /// The words `ids` with all that followed from them (`partOf`).
    public static func withWhatFollowed(from ids: Set<AlbumistID>, in overrides: [UserOverride]) -> Set<AlbumistID> {
        var all = ids
        while case let more = overrides.filter({ word in !all.contains(word.id) && word.partOf.map(all.contains) == true }), !more.isEmpty {
            all.formUnion(more.map(\.id))
        }
        return all
    }
}

extension ChangePlan {
    /// Which of the finished changes `plans` stand for each of `albums`: made it, or put photos into it.
    public static func standing(for albums: Set<CollectionID>, in plans: [ChangePlan]) -> [CollectionID: Set<AlbumistID>] {
        var standing: [CollectionID: Set<AlbumistID>] = [:]
        guard !albums.isEmpty else { return standing }
        for plan in plans where plan.reverts == nil {
            for touched in Touched.all(of: plan, only: albums) { standing[touched.id, default: []].insert(plan.id) }
        }
        return standing
    }
}
