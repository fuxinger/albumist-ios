import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// "Rückgängig machen" on one album while the results of an earlier plan still wait (Photos did not
/// answer, or the disk was full, when they were to be stored): second check of E30-118, S1. The
/// removal goes by Albumist's records, so the waiting results are stored first (`AppModel.undoAlbum`,
/// whose order `AlbumUndoSourceTests` reads). With the real store and the real check of the albums.
@Suite("Undo of one album while results wait")
struct AlbumUndoWaitingResultsTests {
    let base = ManagedAlbumCheckTests()
    let own: CollectionID = "own"

    /// The removal as `AppModel.undoAlbum` makes it: waiting results, the check, then the plan.
    private func undoAlbum(_ album: CollectionID, storedFirst: Bool, _ store: AlbumistStore, _ library: InMemoryPhotoLibrary) async throws -> ChangePlan? {
        if storedFirst {
            for waiting in try await store.plansAwaitingFinalization() { try await base.finalize(waiting, in: store, library: library) }
        }
        let checked = try await ManagedAlbumCheck(store: store, library: library, pause: .zero).run(access: .full)
        guard let fresh = checked.managedAlbums.first(where: { $0.albumID == album }) else { return nil }
        let removal = ManagedAlbumTracker().removalPlan(for: fresh, current: checked.inventory)
        guard !removal.steps.isEmpty else { return nil }
        return try await base.run(base.confirmed(removal), in: store, library: library)
    }

    private func extended(by photos: Range<Int>, _ store: AlbumistStore, _ library: InMemoryPhotoLibrary) async throws -> ChangePlan {
        let proposal = AlbumProposal(id: AlbumistID("s\(photos.lowerBound)"), kind: .trip, title: "x", folderPath: [], assetIDs: base.photos(photos))
        let confirmed = ConfirmedProposal(proposal: proposal, decision: .extendExisting(own))
        let plan = base.planner.makePlan(from: [confirmed], inventory: try await library.currentInventory())
        return try await base.run(base.confirmed(plan), in: store, library: library)
    }

    /// Albumist added photos to the user's album, the user took that back, and its result still
    /// waits. Then they put one of the photos back themselves: it is theirs and stays. Planned
    /// before the results were stored, the undo took it out and called that done.
    @Test func aPhotoTheUserPutBackStays() async throws {
        let store = try AlbumistStore(url: nil)
        let library = InMemoryPhotoLibrary(assets: base.photos(0..<50),
                                           collections: [CollectionSnapshot(id: own, title: "Familie", assetIDs: base.photos(40..<45))])
        let executed = try await extended(by: 0..<10, store, library)
        try await base.finalize(executed, in: store, library: library)
        let undo = UndoPlanner().undoPlan(for: executed, albums: try await store.managedAlbums(), current: try await library.currentInventory(),
                                          earlierUndos: [])
        let undone = try await base.run(base.confirmed(undo), in: store, library: library)
        #expect(try await store.awaitsFinalization(undone.id))
        let theirs = base.photos(3..<4)
        await library.userEdit { inventory in
            guard var album = inventory[own] else { return }
            album.assetIDs.formUnion(theirs)
            inventory.upsert(album)
        }
        #expect(try await undoAlbum(own, storedFirst: true, store, library) == nil, "nothing of Albumist's is left to take out")
        #expect(try await library.currentInventory()[own]?.assetIDs == base.photos(40..<45).union(theirs))
    }

    /// The other way round: the result of a second change that added photos waits. The undo takes
    /// out all of Albumist's photos, not only those the records knew.
    @Test func photosOfAChangeStillWaitingGoToo() async throws {
        let store = try AlbumistStore(url: nil)
        let library = InMemoryPhotoLibrary(assets: base.photos(0..<50),
                                           collections: [CollectionSnapshot(id: own, title: "Familie", assetIDs: base.photos(40..<45))])
        try await base.finalize(try await extended(by: 0..<10, store, library), in: store, library: library)
        let second = try await extended(by: 10..<20, store, library)
        #expect(try await store.awaitsFinalization(second.id))
        let removal = try #require(try await undoAlbum(own, storedFirst: true, store, library))
        #expect(removal.status == .completed)
        #expect(try await library.currentInventory()[own]?.assetIDs == base.photos(40..<45))
    }

    /// What the order is for: without it both go wrong. Turns red if storing first stops mattering,
    /// and then the order in `AppModel.undoAlbum` may go.
    @Test func withoutStoringFirstAPhotoOfAlbumistsStays() async throws {
        let store = try AlbumistStore(url: nil)
        let library = InMemoryPhotoLibrary(assets: base.photos(0..<50),
                                           collections: [CollectionSnapshot(id: own, title: "Familie", assetIDs: base.photos(40..<45))])
        try await base.finalize(try await extended(by: 0..<10, store, library), in: store, library: library)
        _ = try await extended(by: 10..<20, store, library)
        _ = try await undoAlbum(own, storedFirst: false, store, library)
        #expect(try await library.currentInventory()[own]?.assetIDs == base.photos(10..<20).union(base.photos(40..<45)))
    }
}
