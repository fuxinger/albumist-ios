import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// BEFUNDE Z208: what an undo keeps on purpose for the user's photos (an album with a photo of their own and the folders
/// around it, Z204) is no failure on the receipt either. Before, `PlanReceipt` counted those skipped steps as "konnten
/// nicht ausgeführt werden", and the undo's receipt said "Teilweise rückgängig gemacht" with nothing left to do. Now it
/// counts them apart, names each album and folder, and never says "vollständig" (reference A128-H5-Z204-Z198/r1:
/// finished with a rest, the receipt names the rest and the reason). The app's words: Mac `UndoKeptMessageTests`.
extension UndoKeptFolderTests {
    static let keptAlbumReason = "kept: the album holds photos added meanwhile; only Albumist's photos were taken out"

    /// An album or folder as the receipt names it, with "(Ordner)" for a folder.
    func named(_ collection: UndoRemainder.Collection) -> String {
        (collection.folderPath + [collection.title]).joined(separator: " › ") + (collection.isFolder ? " (Ordner)" : "")
    }

    func undo(_ steps: [PlanStep], status: PlanStatus, at date: Date = Date()) -> ChangePlan {
        ChangePlan(id: AlbumistID("undo-\(date.timeIntervalSince1970)"), createdAt: date, confirmedAt: date, status: status,
                   baseline: [:], baselineCollectionIDs: [], steps: steps, conflicts: [], notes: [], resolvedKeys: [:],
                   reverts: AlbumistID("made"))
    }

    func deleting(_ id: CollectionID, _ title: String, _ state: StepState) -> PlanStep {
        PlanStep(id: "delete-\(id.rawValue)", operation: .deleteCollection(id, title: title), sourceID: nil, state: state)
    }

    /// The campaign's case (K6-2): "Rom" kept with the user's photo, "Reisen" and "Albumist" around it. Nothing failed,
    /// nothing is open, and the receipt names all three with their places.
    @Test func theReceiptCountsWhatWasKeptApartFromFailures() async throws {
        let library = InMemoryPhotoLibrary(assets: allAssets)
        let made = try await romAndItsUndo(library)
        let rom = made.rom
        let hooked = UndoHardeningTests.HookedLibrary(inner: library) { inv in
            guard var album = inv[rom] else { return }
            album.assetIDs.insert("a-299")
            inv.upsert(album)
        }
        let undone = try await ChangeExecutor(library: hooked, store: InMemoryPlanStore()).execute(made.undo)
        let receipt = PlanReceipt(plan: undone, inventory: try await library.currentInventory())

        #expect(receipt.failedSteps == 0 && receipt.leftSteps == 0 && receipt.problems.isEmpty)
        #expect(receipt.keptSteps == 3 && receipt.keptAlbums == 1)
        #expect(Set(receipt.keptCollections.map(named)) == ["Albumist › Reisen › Rom", "Albumist › Reisen (Ordner)", "Albumist (Ordner)"])
        #expect(Set(receipt.keptReasons) == [Self.keptAlbumReason, StepState.folderNotEmptyReason])
        #expect(receipt.isSettled && !receipt.isComplete)
        #expect(receipt.ending == .keptOnPurpose)
        #expect(receipt.containersDeleted == 0)
        let line = try #require(receipt.albums.first { $0.title == "Rom" })
        #expect(line.kept && !line.failed)
        // Nothing to try again either (`StepState.canBeRetried`).
        #expect(!undone.steps.contains { $0.state.canBeRetried })
    }

    /// A kept album beside a deletion the user declined: the declined one is open (partly done, "Rest rückgängig
    /// machen"), the kept one is still named as kept and not as a failure.
    @Test func keptAndDeclinedTogetherArePartlyDone() {
        let plan = undo([
            deleting("rom", "Rom", Self.keptAlbum),
            deleting("paris", "Paris", .failed(reason: StepState.deletionDeclinedReason)),
            deleting("reisen", "Reisen", Self.keptFolder),
        ], status: .completedWithErrors)
        let receipt = PlanReceipt(plan: plan, inventory: CollectionInventory([
            CollectionSnapshot(id: "reisen", title: "Reisen", kind: .folder),
            CollectionSnapshot(id: "rom", title: "Rom", parentID: "reisen", assetIDs: ["a-299"]),
            CollectionSnapshot(id: "paris", title: "Paris", parentID: "reisen", assetIDs: ["a-1"]),
        ]))
        #expect(receipt.failedSteps == 1 && receipt.problems == [StepState.deletionDeclinedReason])
        #expect(receipt.keptSteps == 2 && receipt.keptAlbums == 1)
        #expect(receipt.keptCollections.map(named) == ["Reisen › Rom", "Reisen (Ordner)"])
        #expect(receipt.ending == .partly && !receipt.isSettled && !receipt.isComplete)
        #expect(receipt.albums.first { $0.title == "Paris" }?.failed == true)
        #expect(receipt.albums.first { $0.title == "Rom" }?.kept == true)
        #expect(receipt.albums.first { $0.title == "Rom" }?.failed == false)
    }

    /// A deletion the user left undone ("So lassen") stays what it was: left, not kept.
    @Test func aDeletionLeftByTheUserIsLeftNotKept() {
        let receipt = PlanReceipt(plan: undo([deleting("rom", "Rom", .skipped(reason: StepState.leftByUserReason))],
                                             status: .completedWithErrors), inventory: CollectionInventory())
        #expect(receipt.leftSteps == 1 && receipt.keptSteps == 0 && receipt.failedSteps == 0)
        #expect(receipt.keptCollections.isEmpty)
        #expect(receipt.ending == .partly)
    }

    /// Names as when the undo ran: an album or folder the user deleted since is still named, a folder by its reason.
    @Test func whatWasKeptIsNamedAlsoOnceTheUserDeletedIt() {
        let receipt = PlanReceipt(plan: undo([deleting("rom", "Rom", Self.keptAlbum), deleting("reisen", "Reisen", Self.keptFolder)],
                                             status: .completed), inventory: CollectionInventory())
        #expect(receipt.keptCollections.map(named) == ["Rom", "Reisen (Ordner)"])
        #expect(receipt.ending == .keptOnPurpose && receipt.keptAlbums == 1)
    }

    /// Several undos of one change: each album and folder once, in the order of the undo that kept it first.
    @Test func whatUndosKeptIsNamedOnceInTheOrderTheyRan() {
        let earlier = Date(timeIntervalSince1970: 1_000)
        let inventory = CollectionInventory([
            CollectionSnapshot(id: "reisen", title: "Reisen", kind: .folder),
            CollectionSnapshot(id: "rom", title: "Rom", parentID: "reisen", assetIDs: ["a-299"]),
            CollectionSnapshot(id: "paris", title: "Paris", parentID: "reisen", assetIDs: ["a-298"]),
        ])
        let first = PlanReceipt(plan: undo([deleting("rom", "Rom", Self.keptAlbum), deleting("reisen", "Reisen", Self.keptFolder)],
                                           status: .completedWithErrors, at: earlier), inventory: inventory)
        let second = PlanReceipt(plan: undo([deleting("paris", "Paris", Self.keptAlbum), deleting("reisen", "Reisen", Self.keptFolder)],
                                            status: .completed, at: earlier.addingTimeInterval(60)), inventory: inventory)
        // As the app loads them: newest first.
        #expect(PlanReceipt.kept(by: [second, first]).map(named) == ["Reisen › Rom", "Reisen (Ordner)", "Reisen › Paris"])
        #expect(PlanReceipt.kept(by: []).isEmpty)
    }
}
