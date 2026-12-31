import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Taking back while the app ends in the middle of it, or while the album list lacks something for a moment: nothing may be called taken back
/// that still stands in Photos (BEFUNDE Z830). Each was red before its fix.
@Suite("Undo cut off, or with a list that lacks an album (Z830)")
struct UndoCutOffTests {
    let base = AlbumEverydayTests()
    let tracker = ManagedAlbumTracker()

    private func putIn(_ photo: AssetID, _ album: CollectionID, of library: InMemoryPhotoLibrary) async {
        await library.userEdit { inventory in
            var changed = inventory[album]!
            changed.assetIDs.insert(photo)
            inventory.upsert(changed)
        }
    }

    /// „Rom“ is being removed, a private photo comes in, so only Albumist's ten leave it, and the app ends before that is written down.
    /// „Alles rückgängig machen“ knows of the ten: they come back, or the change stays in the history. (`inside`: the photo comes while iOS
    /// asks, else just before.)
    @Test(arguments: [true, false]) func aRemovalCutOffAfterItKeptTheAlbumIsNotForgotten(inside: Bool) async throws {
        let library = InMemoryPhotoLibrary(assets: base.all)
        let done = try await base.run(await base.plan([base.newAlbum("r", "Rom", ids("a", 0..<10))], library), library)
        let rom = try #require(tracker.record(done, into: [], inventory: await library.inventory).first)
        let removal = base.confirmed(tracker.removalPlan(for: rom, current: await library.inventory))
        let life = AppLife(), store = EndingStore(life)
        let stepped = SteppedLibrary(inner: library, life: life, afterInventory: { if !inside, $0 == 1 { await putIn("Z", rom.albumID, of: library) } },
                                     beforeDelete: { if inside { await putIn("Z", rom.albumID, of: library) } }, afterRemove: { await life.end() })
        _ = try? await ChangeExecutor(library: stepped, store: store).execute(removal)
        #expect(await library.inventory[rom.albumID]?.assetIDs == ["Z"])
        let settled = try await ChangeExecutor(library: library, store: store).reconcileInterrupted(try #require(await store.saved.last))
        #expect(settled.takenOut == [rom.albumID: ids("a", 0..<10)])
        let way = InterruptedPlanUndo(settled: settled, current: await library.inventory)
        if let undo = way.undo { _ = try await base.run(undo, library) }
        let now = await library.inventory[rom.albumID]?.assetIDs.count
        #expect(now == 11 || way.kept.status != .cancelled)
    }

    /// The undo of „Rom“ and „Paris“ keeps „Rom“ for such a photo, and the app ends before the ten were taken out of it. After „So lassen“,
    /// „Rest rückgängig machen“ takes them.
    @Test func whatACutOffUndoLeftIsTakenByTheRest() async throws {
        let library = InMemoryPhotoLibrary(assets: base.all)
        let done = try await base.run(await base.plan([base.newAlbum("r", "Rom", ids("a", 0..<10)), base.newAlbum("p", "Paris", ids("a", 10..<20))],
                                                      library), library)
        var states = tracker.record(done, into: [], inventory: await library.inventory)
        let rom = try #require(states.first { $0.lastKnownTitle == "Rom" }).albumID
        let undo = base.confirmed(UndoPlanner().undoPlan(for: done, albums: states, current: await library.inventory, earlierUndos: []))
        await putIn("Z", rom, of: library)
        let life = AppLife(), store = EndingStore(life)
        _ = try? await ChangeExecutor(library: SteppedLibrary(inner: library, life: life, afterDelete: { await life.end() }), store: store).execute(undo)
        #expect(await library.inventory.albums.map(\.title) == ["Rom"])
        let settled = try await ChangeExecutor(library: library, store: store).reconcileInterrupted(try #require(await store.saved.last), keeping: true)
        let kept = settled.keptAsIs(current: await library.inventory)
        states = tracker.record(kept, into: states, inventory: await library.inventory)
        let rest = UndoPlanner().undoPlan(for: done, albums: states, current: await library.inventory, earlierUndos: [kept])
        _ = try await base.run(rest, library)
        #expect(await library.inventory[rom]?.assetIDs == ["Z"])
    }

    /// The list lacks an album while Photos asked for it on its own finds it: the undo of a change that was cut off takes it all the same.
    @Test func anAlbumTheListLacksIsStillTakenBack() async throws {
        let library = InMemoryPhotoLibrary(assets: base.all)
        let life = AppLife(), store = EndingStore(life) { _, plan in
            let filled = plan.steps.contains { if case .addAssets = $0.operation, case .succeeded = $0.state { true } else { false } }
            if filled { await life.end() }
        }
        let open = base.confirmed(await base.plan([base.newAlbum("r", "Rom", ids("a", 0..<10)), base.newAlbum("p", "Paris", ids("a", 10..<20))], library))
        _ = try? await ChangeExecutor(library: SteppedLibrary(inner: library, life: life), store: store).execute(open)
        let made = try #require(await library.inventory.albums.first { !$0.assetIDs.isEmpty })
        let stepped = SteppedLibrary(inner: library, listLacks: [made.id])
        let settled = try await ChangeExecutor(library: stepped, store: InMemoryPlanStore()).reconcileInterrupted(try #require(await store.saved.last))
        let current = try await ManagedAlbumTracker.completed(stepped.currentInventory(), with: settled.touchedCollections.sorted(), in: stepped)
        let way = InterruptedPlanUndo(settled: settled, current: current)
        _ = try await base.run(try #require(way.undo), stepped)
        #expect(await library.inventory[made.id] == nil)
    }

    /// Two empty lists in a row, or „Nicht erlauben“ and an empty list: the undo is not done while the album is there. (`other`: with another
    /// album in Photos.)
    @Test(arguments: [false, true], [false, true]) func anEmptyListProvesNothingGone(declined: Bool, other: Bool) async throws {
        let own = other ? [CollectionSnapshot(id: "familie", title: "Familie", assetIDs: ids("a", 30..<40))] : []
        let library = InMemoryPhotoLibrary(assets: base.all, collections: own)
        let done = try await base.run(await base.plan([base.newAlbum("r", "Rom", ids("a", 0..<10))], library), library)
        let undo = UndoPlanner().undoPlan(for: done, current: await library.inventory)
        if declined { await library.setDeletionBehavior(.declined, times: 1) }
        await library.setBlankInventoryReads(declined ? 1 : 2, skipping: declined ? 2 : 1)
        let undone = try await base.run(undo, library)
        let rom = await base.album("Rom", library)
        #expect(rom == nil || undone.status != .completed)
        #expect(!declined || rom != nil)
    }

    /// The deletion went through, Photos answered with an error all the same, and its list was no proof twice: what the album held stays
    /// written down, so „Rückgängig machen“ brings it back (Z809).
    @Test(arguments: [false, true]) func anAlbumDeletedWithAnErrorCanComeBack(silent: Bool) async throws {
        let own = CollectionSnapshot(id: "familie", title: "Familie", assetIDs: ids("a", 30..<40))
        let library = InMemoryPhotoLibrary(assets: base.all, collections: [own])
        let done = try await base.run(await base.plan([base.newAlbum("r", "Rom", ids("a", 0..<10))], library), library)
        let rom = try #require(tracker.record(done, into: [], inventory: await library.inventory).first)
        let removal = base.confirmed(tracker.removalPlan(for: rom, current: await library.inventory))
        await library.setBlankInventoryReads(2, skipping: 2)
        let stepped = SteppedLibrary(inner: library, errorAfterDelete: true, isSilentAboutOne: silent)
        let removed = try await ChangeExecutor(library: stepped, store: InMemoryPlanStore()).execute(removal)
        try #require(await library.inventory[rom.albumID] == nil)
        #expect(Set(removed.record?.deletedAlbums[rom.albumID]?.members ?? []) == ids("a", 0..<10))
        #expect(removed.status == (silent ? .completedWithErrors : .completed))
        _ = try await base.run(UndoPlanner().undoPlan(for: removed, current: await library.inventory), library)
        #expect(await base.album("Rom", library)?.assetIDs.count == 10)
    }

    /// The undo while the list lacks „Rom“: the iPhone finds nothing to delete, and nothing says so. „Rom“ is not called taken back, and
    /// „Rest rückgängig machen“ with the whole list takes it. (`silent`: Photos says nothing about it on its own either.)
    @Test(arguments: [false, true]) func anAlbumThePhoneDidNotFindIsNotCalledDeleted(silent: Bool) async throws {
        let library = InMemoryPhotoLibrary(assets: base.all)
        // Another change made „Paris“ in the same folder, so the undo deletes „Rom“ alone.
        let paris = try await base.run(await base.plan([base.newAlbum("p", "Paris", ids("a", 10..<20))], library), library)
        let done = try await base.run(await base.plan([base.newAlbum("r", "Rom", ids("a", 0..<10))], library), library)
        var states = tracker.record(done, into: tracker.record(paris, into: [], inventory: await library.inventory), inventory: await library.inventory)
        let rom = try #require(states.first { $0.lastKnownTitle == "Rom" }).albumID
        let undo = UndoPlanner().undoPlan(for: done, albums: states, current: await library.inventory, earlierUndos: [])
        let stepped = SteppedLibrary(inner: library, listLacks: [rom], isSilentAboutOne: silent, deletesOnlyListed: true)
        // The plan is made with the album, as the app does it; silent only from the deletion on.
        let undone = try await base.run(undo, stepped)
        #expect(await library.inventory[rom] != nil)
        #expect(undone.status != .completed)
        states = tracker.record(undone, into: states, inventory: await library.inventory)
        let rest = UndoPlanner().undoPlan(for: done, albums: states, current: await library.inventory, earlierUndos: [undone])
        #expect(try await base.run(rest, library).status == .completed)
        #expect(await library.inventory.albums.map(\.title) == ["Paris"])
    }

    /// Albumist's folder „Reisen“ holds an album of the user's, and the list lacks both: the change keeps the folder, and its step says so.
    @Test func aFolderHeldBackIsNotCalledDeleted() async throws {
        let library = InMemoryPhotoLibrary(assets: base.all)
        let done = try await base.run(await base.plan([base.newAlbum("r", "Rom", ids("a", 0..<10), in: ["Reisen"])], library), library)
        let states = tracker.record(done, into: [], inventory: await library.inventory)
        let folder = try #require(await library.inventory.collections.values.first { $0.title == "Reisen" }).id
        let undo = UndoPlanner().undoPlan(for: done, albums: states, current: await library.inventory, foldersByAlbumist: done.collectionsMade,
                                          earlierUndos: [])
        try #require(undo.steps.contains { $0.operation == .deleteCollection(folder, title: "Reisen") })
        await library.userEdit { $0.upsert(CollectionSnapshot(id: "own", title: "Mein Album", parentID: folder, assetIDs: ["own"])) }
        let undone = try await base.run(undo, SteppedLibrary(inner: library, listLacks: [folder, "own"]))
        #expect(await library.inventory[folder] != nil)
        #expect(await library.inventory["own"]?.assetIDs == ["own"])
        let step = try #require(undone.steps.first { $0.operation == .deleteCollection(folder, title: "Reisen") })
        if case .succeeded = step.state { Issue.record("the folder is still there") }
        #expect(undone.status != .completed)
    }

    /// Photos takes the deletion without an error, does nothing, and its next list is empty.
    @Test func aDeletionNotCarriedOutAndAnEmptyListAreNotDone() async throws {
        let library = InMemoryPhotoLibrary(assets: base.all)
        let done = try await base.run(await base.plan([base.newAlbum("r", "Rom", ids("a", 0..<10))], library), library)
        let undo = UndoPlanner().undoPlan(for: done, current: await library.inventory)
        await library.setDeletionBehavior(.silentlyIgnored, times: 1)
        await library.setBlankInventoryReads(1, skipping: 2)
        let undone = try await base.run(undo, library)
        #expect(await base.album("Rom", library) != nil)
        #expect(undone.status != .completed)
    }

    /// „Rom“ went, and Photos asked for it on its own says nothing the first time: asked once more, it is known to be gone. Silent both times,
    /// it is not called done.
    @Test(arguments: [1, 2]) func aDeletedAlbumIsAskedForTwice(silent: Int) async throws {
        let library = InMemoryPhotoLibrary(assets: base.all)
        let done = try await base.run(await base.plan([base.newAlbum("r", "Rom", ids("a", 0..<10))], library), library)
        let undo = UndoPlanner().undoPlan(for: done, current: await library.inventory)
        let undone = try await base.run(undo, SteppedLibrary(inner: library, silentTimes: silent))
        #expect(await base.album("Rom", library) == nil)
        #expect(undone.status == (silent == 1 ? .completed : .completedWithErrors))
    }
}
