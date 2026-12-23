import Foundation
import Testing
@testable import AlbumistCore
import AlbumistEngine
import AlbumistStore
import AlbumistTestSupport

/// Audit N-02 (A114): Photos did not answer when Albumist asked for an album, the app ended, and "Alles rückgängig" took the
/// change back after the wait. If the album lands after all, it is Albumist's: the history names it, and "Rückgängig" deletes
/// it. Before, an empty album stood in Photos that Albumist did not know and never named.
@Suite("N-02: an album that lands after its change was taken back")
struct LateAfterUndoTests {
    /// Photos that never answers the first create of `stalls`: the id was heard inside the change, the album is not there.
    private actor StallingPhotos: PhotoLibraryWriting {
        let base: InMemoryPhotoLibrary
        let stalls: String
        private var used = false
        init(_ base: InMemoryPhotoLibrary, stalls: String) { (self.base, self.stalls) = (base, stalls) }

        private func stalled(_ title: String, _ noted: @Sendable (CollectionID) async -> Void) async throws {
            guard title == stalls, !used else { return }
            used = true
            await noted(LateAfterUndoTests.late)
            throw PhotosNotResponding(lane: .write, what: "create", notSent: false)
        }
        func canWrite() async -> Bool { await base.canWrite() }
        func currentInventory() async throws -> CollectionInventory { try await base.currentInventory() }
        func availableAssets(_ ids: [AssetID]) async throws -> Set<AssetID> { try await base.availableAssets(ids) }
        func collection(_ id: CollectionID) async throws -> CollectionSnapshot? { try await base.collection(id) }
        func createFolder(title: String, parent: CollectionID?) async throws -> CollectionID { try await createFolder(title: title, parent: parent) { _ in } }
        func createAlbum(title: String, parent: CollectionID?) async throws -> CollectionID { try await createAlbum(title: title, parent: parent) { _ in } }
        func createFolder(title: String, parent: CollectionID?, noted: @escaping @Sendable (CollectionID) async -> Void) async throws -> CollectionID {
            try await stalled(title, noted)
            return try await base.createFolder(title: title, parent: parent, noted: noted)
        }
        func createAlbum(title: String, parent: CollectionID?, noted: @escaping @Sendable (CollectionID) async -> Void) async throws -> CollectionID {
            try await stalled(title, noted)
            return try await base.createAlbum(title: title, parent: parent, noted: noted)
        }
        func addAssets(_ assets: [AssetID], to album: CollectionID) async throws { try await base.addAssets(assets, to: album) }
        func removeAssets(_ assets: [AssetID], from album: CollectionID) async throws { try await base.removeAssets(assets, from: album) }
        func renameCollection(_ id: CollectionID, to title: String) async throws { try await base.renameCollection(id, to: title) }
        func moveCollection(_ id: CollectionID, from old: CollectionID?, to new: CollectionID?) async throws {
            try await base.moveCollection(id, from: old, to: new)
        }
        func deleteCollection(_ id: CollectionID) async throws { try await base.deleteCollection(id) }
        func deleteCollections(_ ids: [CollectionID]) async throws { try await base.deleteCollections(ids) }
    }

    static let late = CollectionID("late-reise")
    private let store: AlbumistStore
    private let photos = InMemoryPhotoLibrary(assets: ["r1", "r2", "x", "y"])

    init() throws { store = try AlbumistStore(url: nil) }

    private struct NewAlbum {
        var title: String, folders: [String], photos: Set<AssetID>
    }

    /// The change stops where Photos does not answer for `stalls`, the app ends, and "Alles rückgängig machen" follows once the
    /// wait for a late album is over (`AppModel.undoInterruptedPlan`).
    private func takenBackAfterTheWait(_ albums: [NewAlbum],
                                       stalls: String = "Reise") async throws -> (ChangePlan, InterruptedPlanUndo.Outcome) {
        let items = albums.map { album in
            ConfirmedProposal(proposal: AlbumProposal(id: AlbumistID(album.title), kind: .trip, title: album.title, folderPath: album.folders,
                                                      assetIDs: album.photos), decision: .createNew(title: nil, folderPath: nil))
        }
        var plan = OrganizationPlanner(rootFolderTitle: "").makePlan(from: items, inventory: try await photos.currentInventory())
        plan.status = .confirmed
        plan.confirmedAt = Date()
        let confirmed = plan
        await #expect(throws: PhotosNotResponding.self) {
            try await ChangeExecutor(library: StallingPhotos(photos, stalls: stalls), store: store).execute(confirmed)
        }
        let journal = try #require(try await store.plan(plan.id))
        let since = try #require(journal.record?.maybeCreatedAt.values.first)
        let later: @Sendable () -> Date = { since.addingTimeInterval(ChangeExecutor.lateCreateWait + 60) }
        let settled = try await ChangeExecutor(library: photos, store: store, clock: later).reconcileInterrupted(journal)
        let way = InterruptedPlanUndo(settled: settled, current: try await photos.currentInventory())
        let outcome = try await way.carryOut(journal: store, finalize: { await finalize($0) }, run: { undo in
            if let done = try? await ChangeExecutor(library: photos, store: store).execute(undo) { _ = await finalize(done) }
        })
        return (journal, outcome)
    }

    @discardableResult
    private func finalize(_ plan: ChangePlan) async -> Bool {
        do {
            let states = ManagedAlbumTracker().record(plan, into: try await store.managedAlbums(), inventory: try await photos.currentInventory())
            try await store.finalize(plan, managedAlbums: states, values: [:])
            return true
        } catch { return false }
    }

    private func lands(_ title: String = "Reise", _ kind: CollectionKind = .userAlbum, in parent: CollectionID? = nil) async {
        await photos.userEdit { $0.upsert(CollectionSnapshot(id: Self.late, title: title, kind: kind, parentID: parent)) }
    }

    private func check() async throws -> ManagedAlbumCheck.Outcome {
        try await ManagedAlbumCheck(store: store, library: photos, pause: .zero).run(access: .full)
    }

    /// The history as the app shows it, without what was taken back.
    private func history() async throws -> [ChangePlan] {
        let undone = try await store.undoneTargets()
        return try await store.planHistory().filter { $0.reverts == nil && !undone.contains($0.id) }
    }

    private func undo(_ plan: ChangePlan) async throws {
        let checked = try await check()
        var undo = UndoPlanner().undoPlan(for: plan, albums: checked.managedAlbums, current: checked.inventory,
                                          foldersByAlbumist: try await store.collectionsMadeByAlbumist(),
                                          keptForOthers: try await store.keptForOthers(undoing: plan), earlierUndos: try await store.reverts(of: plan.id))
        undo.status = .confirmed
        undo.confirmedAt = Date()
        await finalize(try await ChangeExecutor(library: photos, store: store).execute(undo))
    }

    @Test func theOnlyAlbumOfTheChangeLandsAndCanBeTakenBack() async throws {
        let (_, outcome) = try await takenBackAfterTheWait([NewAlbum(title: "Reise", folders: [], photos: ["x", "y"])])
        #expect(outcome == .nothingToTakeBack)
        #expect(try await !check().foundChanges)
        #expect(try await history().isEmpty, "nothing is there, so nothing is shown")

        await lands()
        let found = try await check()
        #expect(found.foundChanges)
        #expect(found.managedAlbums.map(\.albumID) == [Self.late] && found.managedAlbums.allSatisfy(\.createdByAlbumist))
        let row = try #require(try await history().first)
        #expect(PlanReceipt(plan: row, inventory: found.inventory).albums.map(\.title) == ["Reise"])
        // Every further start finds the same.
        for _ in 0..<2 { #expect(try await !check().foundChanges) }
        #expect(try await history().map(\.id) == [row.id])

        try await undo(row)
        #expect(try await photos.currentInventory().collections.isEmpty)
        #expect(try await !check().foundChanges)
        #expect(try await history().isEmpty)
        #expect(try await store.managedAlbums().isEmpty)
    }

    @Test func anAlbumLandsNextToOnesThatWereTakenBack() async throws {
        let (journal, outcome) = try await takenBackAfterTheWait([
            NewAlbum(title: "Alpen", folders: ["Berge"], photos: ["r1", "r2"]),
            NewAlbum(title: "Reise", folders: [], photos: ["x", "y"])
        ])
        #expect(outcome == .undone)
        #expect(try await photos.currentInventory().collections.isEmpty)
        await lands()
        _ = try await check()
        let row = try #require(try await history().first)
        #expect(row.id != journal.id)
        try await undo(row)
        #expect(try await photos.currentInventory().collections.isEmpty)
        #expect(try await history().isEmpty)
    }

    /// The user put photos of their own in before they take it back: the album stays, as after every undo (Z204).
    @Test func aLateAlbumTheUserFilledStays() async throws {
        _ = try await takenBackAfterTheWait([NewAlbum(title: "Reise", folders: [], photos: ["x", "y"])])
        await lands()
        _ = try await check()
        await photos.userEdit { inventory in
            guard var album = inventory[Self.late] else { return }
            album.assetIDs = ["r1"]
            inventory.upsert(album)
        }
        let row = try #require(try await history().first)
        try await undo(row)
        #expect(try await photos.currentInventory()[Self.late]?.assetIDs == ["r1"])
        for _ in 0..<2 { _ = try await check() }
        #expect(try await history().isEmpty, "taken back once: it is not offered again and again")
    }

    /// Filled before Albumist saw it: no photo in it is Albumist's, so it is the user's, also once it is empty again.
    @Test func aLateAlbumTheUserFilledFirstIsTheirs() async throws {
        _ = try await takenBackAfterTheWait([NewAlbum(title: "Reise", folders: [], photos: ["x", "y"])])
        await photos.userEdit { $0.upsert(CollectionSnapshot(id: Self.late, title: "Reise", kind: .userAlbum, assetIDs: ["r1"])) }
        for isEmpty in [false, true] {
            if isEmpty { await lands() }
            _ = try await check()
            #expect(try await history().isEmpty)
            #expect(try await store.managedAlbums().isEmpty)
        }
        #expect(try await photos.currentInventory()[Self.late] != nil)
    }

    /// A folder whose create got no answer, alone and empty.
    @Test func aLateFolderCanBeTakenBack() async throws {
        let (_, outcome) = try await takenBackAfterTheWait([NewAlbum(title: "Rom", folders: ["Italien"], photos: ["x", "y"])], stalls: "Italien")
        #expect(outcome == .nothingToTakeBack)
        await lands("Italien", .folder)
        _ = try await check()
        let row = try #require(try await history().first)
        try await undo(row)
        #expect(try await photos.currentInventory().collections.isEmpty)
        #expect(try await !check().foundChanges)
        #expect(try await history().isEmpty)
    }

    /// Finished ("So lassen"), taken back from the history, and only then it lands.
    @Test func itLandsAfterAnOrdinaryUndo() async throws {
        let (journal, _) = try await takenBackAfterTheWait([
            NewAlbum(title: "Alpen", folders: [], photos: ["r1", "r2"]),
            NewAlbum(title: "Reise", folders: [], photos: ["x", "y"])
        ])
        #expect(try await store.plan(journal.id)?.status == .cancelled)
        var kept = try #require(try await store.plan(journal.id))
        kept.status = .completedWithErrors
        try await store.save(kept)
        #expect(try await store.undoneTargets().contains(kept.id))
        await lands()
        _ = try await check()
        let row = try #require(try await history().first)
        #expect(row.id != kept.id)
        try await undo(row)
        #expect(try await photos.currentInventory().collections.isEmpty)
    }

    /// Both at once: the change is taken back, Albumist is deleted and installed again, and only then the album lands (A173).
    @Test func itLandsAfterAlbumistWasInstalledAgain() async throws {
        let memory = InMemoryAlbumMemory()
        _ = try await takenBackAfterTheWait([NewAlbum(title: "Reise", folders: [], photos: ["x", "y"])])
        await AlbumMemoryKeeper(store: store, library: photos, memory: memory, pause: .zero).sync()
        #expect(await memory.items.count == 1)

        let fresh = try AlbumistStore(url: nil)
        let keeper = AlbumMemoryKeeper(store: fresh, library: photos, memory: memory, pause: .zero)
        #expect(await !keeper.recall(access: .full))
        #expect(try await fresh.planHistory().isEmpty)
        await lands()
        #expect(await keeper.mayRecall(visible: try await photos.currentInventory()))
        #expect(await keeper.recall(access: .full))
        let row = try #require(try await fresh.planHistory().first)
        #expect(PlanReceipt(plan: row, inventory: try await photos.currentInventory()).albums.map(\.title) == ["Reise"])
        #expect(try await fresh.managedAlbums().map(\.albumID) == [Self.late])
    }
}
