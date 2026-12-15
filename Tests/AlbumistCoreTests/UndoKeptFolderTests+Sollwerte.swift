import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Reference cases of A128-H5-Z204-Z198/r1 that had no test of their own (BEFUNDE Z208, comparison
/// `sollwert-abgleich-z204-z198.md`): case 2 with an empty branch of the change beside the kept album, case 3 "first kept,
/// then another rest", case 4 with an album of another change beside it. Each also checks what the receipt says.
extension UndoKeptFolderTests {
    func proposal(_ id: String, _ title: String, _ folders: [String], _ photos: Range<Int>) -> ConfirmedProposal {
        ConfirmedProposal(proposal: AlbumProposal(id: AlbumistID(id), kind: .trip, title: title, folderPath: folders,
                                                  assetIDs: ids("a", photos)),
                          decision: .createNew(title: nil, folderPath: nil))
    }

    /// A change that makes `proposals`, run on `library`.
    func made(_ proposals: [ConfirmedProposal], on library: InMemoryPhotoLibrary) async throws -> ChangePlan {
        let plan = confirmed(planner.makePlan(from: proposals, inventory: try await library.currentInventory()))
        return try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(plan)
    }

    func album(_ title: String, in library: InMemoryPhotoLibrary) async throws -> CollectionID {
        try #require(try await library.currentInventory().albums.first { $0.title == title }?.id)
    }

    /// Whether `step` changes the album or folder `id`.
    func touches(_ step: PlanStep, _ id: CollectionID) -> Bool {
        switch step.operation {
        case .deleteCollection(let c, _), .removeAssets(let c, _): c == id
        case .addAssets(.existing(let c), _): c == id
        default: false
        }
    }

    /// Case 2: "Rom" deep in "Reisen › Italien › Latium", "Paris" in "Reisen › Frankreich", both made by the change. While
    /// iOS asks, a photo of the user's comes into "Rom": the whole chain above "Rom" stays on purpose, the empty branch
    /// "Frankreich" goes with "Paris". Nothing failed, the undo is complete, and the receipt names the album and its four
    /// folders.
    @Test func theChainAboveAKeptAlbumStaysAndAnEmptyBranchBesideItGoes() async throws {
        let library = InMemoryPhotoLibrary(assets: allAssets)
        let executed = try await made([proposal("r", "Rom", ["Reisen", "Italien", "Latium"], 0..<10),
                                       proposal("p", "Paris", ["Reisen", "Frankreich"], 10..<20)], on: library)
        let rom = try await album("Rom", in: library)
        let undo = confirmed(UndoPlanner().undoPlan(for: executed, current: try await library.currentInventory()))
        let hooked = UndoHardeningTests.HookedLibrary(inner: library) { inv in
            guard var album = inv[rom] else { return }
            album.assetIDs.insert("a-299")
            inv.upsert(album)
        }
        let undone = try await ChangeExecutor(library: hooked, store: InMemoryPlanStore()).execute(undo)

        #expect(undone.status == .completed, "\(undone.steps.map(\.state))")
        #expect(state("Rom", in: undone) == Self.keptAlbum)
        for title in ["Latium", "Italien", "Reisen", "Albumist"] {
            #expect(state(title, in: undone) == Self.keptFolder, "\(title)")
        }
        #expect(succeeded(state("Paris", in: undone)) && succeeded(state("Frankreich", in: undone)))
        let inv = try await library.currentInventory()
        #expect(inv.path(of: rom) == ["Albumist", "Reisen", "Italien", "Latium"])
        #expect(inv[rom]?.assetIDs == ["a-299"])
        #expect(inv.albums.map(\.title) == ["Rom"])
        #expect(Set(inv.folders.map(\.title)) == ["Albumist", "Reisen", "Italien", "Latium"])
        #expect(await library.assets == allAssets)

        let receipt = PlanReceipt(plan: undone, inventory: inv)
        #expect(receipt.ending == .keptOnPurpose && receipt.failedSteps == 0)
        #expect(receipt.keptSteps == 5 && receipt.keptAlbums == 1)
        #expect(receipt.containersDeleted == 2)
    }

    /// Case 3: "Rom" kept in the first undo (a photo of the user's came in after it was planned and before it ran), while
    /// the user declined the deletion of "Paris" beside it in the iOS question. The first undo is partly done, "Rom" named
    /// as kept and not as a failure. "Rest rückgängig machen" plans only what is still open, "Paris", and nothing of
    /// "Rom": it ends complete, "Rom" and its folders stay, and the receipts name "Rom" once.
    @Test func aRestAfterAKeptAlbumTakesOnlyWhatIsStillOpen() async throws {
        let library = InMemoryPhotoLibrary(assets: allAssets)
        let executed = try await made([proposal("r", "Rom", ["Reisen"], 0..<10), proposal("p", "Paris", ["Reisen"], 10..<20)],
                                      on: library)
        let rom = try await album("Rom", in: library)
        let undo = confirmed(UndoPlanner().undoPlan(for: executed, current: try await library.currentInventory()))
        await library.userEdit { inv in
            guard var album = inv[rom] else { return }
            album.assetIDs.insert("a-299")
            inv.upsert(album)
        }
        let executor = ChangeExecutor(library: library, store: InMemoryPlanStore())
        await library.setDeletionBehavior(.declined, times: 1)
        let first = try await executor.execute(undo)
        #expect(state("Rom", in: first) == Self.keptAlbum, "\(first.steps.map { "\($0.operation) \($0.state)" })")
        #expect(state("Paris", in: first) == .failed(reason: StepState.deletionDeclinedReason))
        #expect(first.status == .completedWithErrors)
        let firstReceipt = PlanReceipt(plan: first, inventory: try await library.currentInventory())
        #expect(firstReceipt.ending == .partly)
        #expect(!firstReceipt.problems.contains(Self.keptAlbumReason))
        #expect(firstReceipt.keptCollections.contains { $0.id == rom })

        let rest = confirmed(UndoPlanner().undoPlan(for: executed, current: try await library.currentInventory(), earlierUndos: [first]))
        #expect(!rest.steps.contains { touches($0, rom) }, "\(rest.steps.map(\.operation))")
        let second = try await executor.execute(rest)
        #expect(second.status == .completed, "\(second.steps.map(\.state))")
        let inv = try await library.currentInventory()
        #expect(inv.albums.map(\.title) == ["Rom"])
        #expect(inv[rom]?.assetIDs == ["a-299"])
        #expect(inv.path(of: rom) == ["Albumist", "Reisen"])
        let receipts = [PlanReceipt(plan: second, inventory: inv), firstReceipt]
        #expect(receipts[0].failedSteps == 0)
        #expect(PlanReceipt.kept(by: receipts).filter { !$0.isFolder }.map(\.id) == [rom])
    }

    /// Case 4: "Paris" of another change lies beside "Rom" in "Reisen". Undoing the change that made "Rom" while a photo of
    /// the user's comes into "Rom": "Rom" stays on purpose, "Paris" of the other change is not touched, and nothing counts
    /// as a failure of this undo.
    @Test func anAlbumOfAnotherChangeBesideAKeptAlbumIsNoFailure() async throws {
        let library = InMemoryPhotoLibrary(assets: allAssets)
        let executed = try await made([proposal("r", "Rom", ["Reisen"], 0..<10)], on: library)
        _ = try await made([proposal("p", "Paris", ["Reisen"], 10..<20)], on: library)
        let rom = try await album("Rom", in: library)
        let paris = try await album("Paris", in: library)
        let undo = confirmed(UndoPlanner().undoPlan(for: executed, current: try await library.currentInventory()))
        #expect(!undo.steps.contains { touches($0, paris) })
        let hooked = UndoHardeningTests.HookedLibrary(inner: library) { inv in
            guard var album = inv[rom] else { return }
            album.assetIDs.insert("a-299")
            inv.upsert(album)
        }
        let undone = try await ChangeExecutor(library: hooked, store: InMemoryPlanStore()).execute(undo)

        #expect(undone.status == .completed, "\(undone.steps.map(\.state))")
        #expect(state("Rom", in: undone) == Self.keptAlbum)
        let inv = try await library.currentInventory()
        #expect(inv[paris]?.assetIDs == ids("a", 10..<20))
        #expect(inv.path(of: paris) == ["Albumist", "Reisen"])
        #expect(inv[rom]?.assetIDs == ["a-299"])
        let receipt = PlanReceipt(plan: undone, inventory: inv)
        #expect(receipt.failedSteps == 0 && receipt.problems.isEmpty)
        #expect(receipt.ending == .keptOnPurpose)
        #expect(!receipt.keptCollections.contains { $0.id == paris })
    }
}
