import Foundation
import AlbumistCore
import AlbumistStore

/// The album check: what the user changed in Photos on Albumist's albums (renamed, moved,
/// photos taken out, deleted) becomes overrides, so Albumist never undoes a manual decision
/// (Scenarios E and F). The app runs it before every plan and when the overview refreshes.
///
/// What may not be the user's doing is left alone: the albums of every plan that is still
/// unfinished or whose results are not stored yet (plugin review W2; the check then gives the
/// same answer before and after those results are stored, so the order at launch does not
/// matter, review of 6c6ef79), and an album only the album list lacks (looked up on its own
/// first, W3). An album that was missing for a while is Albumist's again once Photos shows it (`MissingAlbum`, Z678).
public struct ManagedAlbumCheck: Sendable {
    public struct Outcome: Sendable {
        /// Albumist's albums as they are recorded now.
        public var managedAlbums: [ManagedAlbumState]
        /// The album list planning works with: exactly what was compared (audit 2, 1.5), with
        /// the albums found on their own.
        public var inventory: CollectionInventory
        /// Something was stored: what the user changed, or an album that landed late or is there again.
        public var foundChanges: Bool
        /// Words "deleted by the user" went because their album is there again: the suggestions were made with them.
        public var tookWordsBack = false
    }

    let store: AlbumistStore
    let library: any PhotoLibraryWriting
    let pause: Duration

    public init(store: AlbumistStore, library: any PhotoLibraryWriting, pause: Duration = .milliseconds(300)) {
        self.store = store
        self.library = library
        self.pause = pause
    }

    /// - Parameter access: the photo access now. Only full access is compared: a limited
    ///   library would look like deleted albums and photos. Without any, Photos is not touched.
    /// - Throws: when the albums or the records cannot be read or stored. Nothing is recorded
    ///   then, and planning waits (fails closed, audit 2, 1.5).
    public func run(access: LibraryAccess, now: Date = Date()) async throws -> Outcome {
        // The comparison can take a while (albums looked up one by one, a second read). A plan
        // that finished meanwhile stored its own records, and the list this comparison started
        // from is old (plugin review N7): it is never written over them. Then everything is
        // compared once more from the fresh state; if that is overtaken too, planning waits.
        if let outcome = try await attempt(access: access, now: now) { return outcome }
        if let outcome = try await attempt(access: access, now: now) { return outcome }
        throw Overtaken()
    }

    /// Albumist's records changed while the check ran, twice in a row.
    public struct Overtaken: Error {}

    /// What looks like the user's doing on an album and is none.
    private struct Doubt {
        /// Photos does not show the photos at all right now, although nothing says yet that they are gone: Albumist still has them stored
        /// (`AnalysisPipeline.removeMissing` removes them once that is certain). An album all of whose photos are like that is not
        /// taken for deleted: the suggestion would never come back, and "Rückgängig" would leave the album there (BEFUNDE Z632).
        var albums: Set<CollectionID> = [], unseen: Set<AssetID> = []
        /// Deleted from the library, not taken out of the album, and such photos that are there again (Z644).
        var gone: Set<AssetID> = [], broughtBack: Set<AssetID> = []
        var isEmpty: Bool { albums.isEmpty && unseen.isEmpty && gone.isEmpty && broughtBack.isEmpty }
    }

    private func doubt(about changes: [ExternalAlbumChange], of stored: [ManagedAlbumState]) async throws -> Doubt {
        var members: [CollectionID: Set<AssetID>] = [:], removed = Set<AssetID>()
        for change in changes {
            switch change {
            case .deleted(let album, _): members[album] = stored.first { $0.albumID == album }?.lastKnownMembers ?? []
            case .assetsRemovedByUser(_, let assets): removed.formUnion(assets)
            case .renamed, .moved, .assetsAddedByUser, .assetsDeletedByUser, .assetsBroughtBack: break
            }
        }
        let deleted = stored.reduce(into: Set<AssetID>()) { $0.formUnion($1.deletedPhotos ?? []) }
        let known = try await store.storedAssets(among: members.values.reduce(removed) { $0.union($1) })
        let asked = known.union(removed).union(deleted)
        guard !asked.isEmpty else { return Doubt() }
        let there = try await library.availableAssets(asked.sorted()), unseen = known.subtracting(there)
        return Doubt(albums: Set(members.filter { !$0.value.isDisjoint(with: known) && $0.value.intersection(known).isSubset(of: unseen) }.keys),
                     unseen: removed.intersection(unseen), gone: removed.subtracting(known).subtracting(there),
                     broughtBack: deleted.intersection(there))
    }

    /// The albums as Photos shows them against `known`: those recorded, and those that are there again.
    private func compared(_ known: [ManagedAlbumState], recorded: Set<CollectionID>, listed: CollectionInventory, changing: Set<CollectionID>,
                          now: Date) async throws -> (reconciliation: ManagedAlbumTracker.Reconciliation, inventory: CollectionInventory) {
        var checked = try await ManagedAlbumTracker().reconcile(known, listed: listed, in: library, changing: changing, pause: pause, now: now)
        let doubt = try await doubt(about: checked.reconciliation.changes, of: known)
        // One that is gone again already, before it was recorded, stays noted as it is.
        let goneAgain = Set(checked.reconciliation.missing.map(\.state.albumID)).subtracting(recorded)
        if !doubt.isEmpty || !goneAgain.isEmpty {
            checked.reconciliation = ManagedAlbumTracker().reconcile(known.filter { !goneAgain.contains($0.albumID) }, with: checked.inventory,
                                                                     changing: changing.union(doubt.albums), unseen: doubt.unseen,
                                                                     gone: doubt.gone, broughtBack: doubt.broughtBack, now: now)
        }
        return checked
    }

    /// Nil when the records changed while it ran.
    private func attempt(access: LibraryAccess, now: Date) async throws -> Outcome? {
        let stored = try await store.managedAlbums()
        // Without photo access the album list is not even asked for: iOS answers the very first read with its own question, on
        // the welcome page, before Albumist has said what it is for (Z584). Denied, Photos would list nothing anyway.
        guard access.canRead else {
            return Outcome(managedAlbums: stored, inventory: CollectionInventory(), foundChanges: false)
        }
        let listed = try await library.currentInventory()
        // Albums of a create Photos did not answer that may have landed since (L3).
        let late = try await store.lateCreates()
        let missing = try await store.missingAlbums()
        guard !stored.isEmpty || !late.plans.isEmpty || !late.takenBack.isEmpty || !missing.isEmpty, access == .full else {
            return Outcome(managedAlbums: stored, inventory: listed, foundChanges: false)
        }
        let changing = try await store.collectionsInFlight()
        // Those that are there again are compared like all others, with what they were when Photos last showed them.
        let back = try await store.missingAlbums(missing.filter { listed[$0]?.kind == .userAlbum && !changing.contains($0) })
        let recorded = Set(stored.map(\.albumID))
        let known = stored + back.map(\.state).filter { !recorded.contains($0.albumID) }
        let checked = try await compared(known, recorded: recorded, listed: listed, changing: changing, now: now)
        var result = checked.reconciliation
        if result.newOverrides.contains(where: { $0.decision == .doNotRecreateAlbum }) {
            result.notePhotos(ofDeleted: known, trips: try await store.tripsEver(), before: OverrideSet(try await store.overrides()))
        }
        var withLate = ManagedAlbumTracker().recordingLateAlbums(result.updatedStates, lateCreates: late.plans, inventory: checked.inventory,
                                                                 changing: changing)
        // One whose change was taken back or dropped meanwhile gets a change of its own (audit N-02).
        var landed: [ChangePlan] = []
        if late.takenBack.contains(where: { checked.inventory[$0] != nil && !changing.contains($0) }) {
            let found = try await store.landedLate(in: checked.inventory, records: withLate)
            (withLate, landed) = (found.records, found.plans)
        }
        let lateFound = withLate.count != result.updatedStates.count
        result.updatedStates = withLate
        // The change of one that is there again may have been taken back meanwhile; the album then stands in one of its own.
        let there = back.filter { album in result.updatedStates.contains { $0.albumID == album.state.albumID } }
        if let left = try await store.leftOver(there, in: checked.inventory, records: result.updatedStates) {
            result.updatedStates = left.records
            landed += left.plans
        }
        if !result.missing.isEmpty {
            let changes = try await store.changesStanding(for: Set(result.missing.map(\.state.albumID)))
            for index in result.missing.indices { result.missing[index].changes = changes[result.missing[index].state.albumID] ?? [] }
        }
        let foundChanges = !result.changes.isEmpty || lateFound || !landed.isEmpty || !there.isEmpty
        if foundChanges {
            // Overrides and the new last-known state in one transaction: a manual change is
            // never marked as seen without its override. Refused when the records changed since.
            guard try await store.applyReconciliation(overrides: result.newOverrides, managedAlbums: result.updatedStates, plans: landed,
                                                      missing: result.missing, found: Set(there.map(\.state.albumID)),
                                                      lifting: there.reduce(into: []) { $0.formUnion($1.notes) }, expected: stored) else {
                return nil
            }
        } else if try await store.managedAlbums() != stored {
            // Nothing to write, but a plan changed the albums meanwhile: the album list for
            // planning would be from before it.
            return nil
        }
        return Outcome(managedAlbums: result.updatedStates, inventory: checked.inventory, foundChanges: foundChanges,
                       tookWordsBack: there.contains { !$0.notes.isEmpty })
    }
}
