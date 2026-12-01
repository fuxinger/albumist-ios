import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// The change receipt (I01) shows what really happened, read from the journal.
@Suite("Change receipt")
struct PlanReceiptTests {
    let planner = OrganizationPlanner(rootFolderTitle: "Albumist")

    func confirmed(_ plan: ChangePlan) -> ChangePlan {
        var p = plan
        p.confirmedAt = Date()
        p.status = .confirmed
        return p
    }

    @Test func receiptCountsWhatReallyArrivedAlbumByAlbum() async throws {
        let lib = InMemoryPhotoLibrary(assets: ["a", "b", "c", "s1"], collections: [CollectionSnapshot(id: "sommer", title: "Sommer", assetIDs: ["s1"])])
        let italy = AlbumProposal(id: AlbumistID("italien"), kind: .trip, title: "Italien", folderPath: ["Reisen"], assetIDs: ["a", "b", "gone"])
        let summer = AlbumProposal(id: AlbumistID("sommer"), kind: .trip, title: "Sommer", folderPath: [], assetIDs: ["c"])
        let plan = confirmed(planner.makePlan(from: [
            ConfirmedProposal(proposal: italy, decision: .createNew(title: nil, folderPath: nil)),
            ConfirmedProposal(proposal: summer, decision: .extendExisting("sommer")),
        ], inventory: try await lib.currentInventory()))
        let result = try await ChangeExecutor(library: lib, store: InMemoryPlanStore()).execute(plan)
        let receipt = PlanReceipt(plan: result, inventory: try await lib.currentInventory())

        #expect(!receipt.isUndo)
        #expect(receipt.createdFolders.contains("Reisen"))
        let created = try #require(receipt.albums.first { $0.title == "Italien" })
        #expect(created.change == .created)
        #expect(created.added == 2)          // "gone" was no longer in the library
        #expect(created.unavailable == 1)
        #expect(created.folderPath.last == "Reisen")
        let extended = try #require(receipt.albums.first { $0.title == "Sommer" })
        #expect(extended.change == .extended)
        #expect(extended.added == 1)
        #expect(receipt.photosAdded == 3)
        #expect(receipt.albumsCreated == 1 && receipt.albumsExtended == 1)
        #expect(receipt.unavailablePhotos == 1)
        #expect(receipt.originalsDeleted == 0 && receipt.originalsEdited == 0 && receipt.originalCopiesCreated == 0)
        // One photo was not sorted in, so the plan is not complete (audit 2, 7.1).
        #expect(!receipt.isComplete)
        #expect(receipt.failedSteps == 0)
        #expect(receipt.unconfirmedSteps == 0)
    }

    @Test func undoReceiptListsRemovedAlbumsAndPhotos() async throws {
        let lib = InMemoryPhotoLibrary(assets: ["a", "b", "s1", "c"], collections: [CollectionSnapshot(id: "sommer", title: "Sommer", assetIDs: ["s1"])])
        let italy = AlbumProposal(id: AlbumistID("italien"), kind: .trip, title: "Italien", folderPath: [], assetIDs: ["a", "b"])
        let summer = AlbumProposal(id: AlbumistID("sommer"), kind: .trip, title: "Sommer", folderPath: [], assetIDs: ["c"])
        let executor = ChangeExecutor(library: lib, store: InMemoryPlanStore())
        let result = try await executor.execute(confirmed(planner.makePlan(from: [
            ConfirmedProposal(proposal: italy, decision: .createNew(title: nil, folderPath: nil)),
            ConfirmedProposal(proposal: summer, decision: .extendExisting("sommer")),
        ], inventory: try await lib.currentInventory())))
        let undo = try await executor.execute(confirmed(UndoPlanner().undoPlan(for: result, current: try await lib.currentInventory())))
        let receipt = PlanReceipt(plan: undo, inventory: try await lib.currentInventory())

        #expect(receipt.isUndo)
        #expect(receipt.albums.first { $0.title == "Italien" }?.change == .deleted)
        let summerLine = try #require(receipt.albums.first { $0.title == "Sommer" })
        #expect(summerLine.change == .reduced)
        #expect(summerLine.removed == 1)
        // The new album and the new "Albumist" folder go; the existing album only loses Albumist's photo.
        #expect(receipt.containersDeleted == 2)
        #expect(receipt.membershipsRemoved == 1)
        // The user's own photo stays in the user's album.
        #expect(try await lib.currentInventory()["sommer"]?.assetIDs == ["s1"])
    }

    @Test func unconfirmedAndFailedStepsAreNotCountedAsDone() {
        var record = ExecutionRecord()
        record.media["s1"] = ["x", "y"]          // intent written, library never confirmed
        record.unverified = ["s1"]
        let plan = ChangePlan(id: AlbumistID("p"), createdAt: Date(), confirmedAt: Date(), status: .completedWithErrors, baseline: [:],
                              baselineCollectionIDs: [],
                              steps: [
                                  PlanStep(id: "s0", operation: .addAssets(album: .existing("a"), assets: ["x"]), sourceID: nil,
                                           state: .failed(reason: "Album nicht bearbeitbar")),
                                  PlanStep(id: "s1", operation: .addAssets(album: .existing("b"), assets: ["x", "y"]), sourceID: nil,
                                           state: .running(startedAt: Date())),
                              ],
                              conflicts: [], notes: [], resolvedKeys: [:], record: record)
        let receipt = PlanReceipt(plan: plan, inventory: CollectionInventory([
            CollectionSnapshot(id: "a", title: "Familie"), CollectionSnapshot(id: "b", title: "Urlaub"),
        ]))
        #expect(!receipt.isComplete)
        #expect(receipt.problems == ["Album nicht bearbeitbar"])
        #expect(receipt.unconfirmedSteps == 1)
        #expect(receipt.albums.first { $0.title == "Familie" }?.failed == true)
        #expect(receipt.albums.first { $0.title == "Familie" }?.added == 0)
        #expect(receipt.albums.first { $0.title == "Urlaub" }?.unconfirmed == true)
        // The intent of the unconfirmed step is not reported as done.
        #expect(receipt.albums.first { $0.title == "Urlaub" }?.added == 0)
        #expect(receipt.photosAdded == 0 && receipt.failedSteps == 1)
    }

    @Test func stepsLeftByTheUserAreNotFailures() {
        let plan = ChangePlan(id: AlbumistID("p"), createdAt: Date(), confirmedAt: Date(), status: .completedWithErrors, baseline: [:],
                              baselineCollectionIDs: [],
                              steps: [
                                  PlanStep(id: "s0", operation: .createAlbum(key: "A", title: "Rom", parent: .topLevel), sourceID: nil,
                                           state: .succeeded(createdID: "a", verifiedAt: Date())),
                                  PlanStep(id: "s1", operation: .createAlbum(key: "B", title: "Paris", parent: .topLevel), sourceID: nil,
                                           state: .skipped(reason: StepState.leftByUserReason)),
                              ],
                              conflicts: [], notes: [], resolvedKeys: ["A": "a"])
        let receipt = PlanReceipt(plan: plan, inventory: CollectionInventory([CollectionSnapshot(id: "a", title: "Rom")]))
        #expect(receipt.failedSteps == 0 && receipt.leftSteps == 1)
        #expect(receipt.problems.isEmpty)
        #expect(!receipt.isComplete)
        #expect(receipt.albumsCreated == 1)
    }

    /// Second review of P3-09: the receipt of an undo plan said „Vollständig angelegt“, because
    /// only a removal had its own word and an undo takes photos out too. The kind of work
    /// decides the word: „angelegt“, „entfernt“, „rückgängig gemacht“.
    @Test func theKindOfWorkNamesTheReceipt() {
        func plan(_ steps: [PlanStep], reverts: AlbumistID? = nil) -> ChangePlan {
            ChangePlan(id: AlbumistID("p"), createdAt: Date(), confirmedAt: Date(), status: .completed, baseline: [:],
                       baselineCollectionIDs: [], steps: steps, conflicts: [], notes: [], resolvedKeys: [:], reverts: reverts)
        }
        let create = PlanStep(id: "c", operation: .createAlbum(key: "A", title: "Rom", parent: .topLevel), sourceID: AlbumistID("rom"))
        let takeOut = PlanStep(id: "r", operation: .removeAssets(album: "rom", assets: ["x"]), sourceID: AlbumistID("rom"))
        let delete = PlanStep(id: "d", operation: .deleteCollection("rom", title: "Rom"), sourceID: AlbumistID("rom"))
        #expect(PlanReceipt.Kind(plan([create])) == .created)
        #expect(PlanReceipt.Kind(plan([takeOut, delete])) == .removed)
        // An undo takes photos out and deletes albums, and is still an undo.
        #expect(PlanReceipt.Kind(plan([takeOut, delete], reverts: AlbumistID("earlier"))) == .undone)
        #expect(PlanReceipt.Kind(plan([], reverts: AlbumistID("earlier"))) == .undone)
    }

    /// U-12: the receipt's button and the history row's swipe and long press offer
    /// "Rückgängig machen" by one rule: a change that went through, not an undo itself, not
    /// taken back yet.
    @Test func undoIsOfferedOnlyForAChangeThatCanBeTakenBack() {
        func plan(_ status: PlanStatus, reverts: AlbumistID? = nil) -> ChangePlan {
            ChangePlan(id: AlbumistID("p"), createdAt: Date(), confirmedAt: Date(), status: status, baseline: [:],
                       baselineCollectionIDs: [], steps: [], conflicts: [], notes: [], resolvedKeys: [:], reverts: reverts)
        }
        #expect(PlanReceipt.offersUndo(plan(.completed), undone: false))
        #expect(PlanReceipt.offersUndo(plan(.completedWithErrors), undone: false))
        #expect(!PlanReceipt.offersUndo(plan(.completed), undone: true))
        #expect(!PlanReceipt.offersUndo(plan(.completed, reverts: AlbumistID("earlier")), undone: false))
        for status in [PlanStatus.draft, .confirmed, .running, .cancelled] {
            #expect(!PlanReceipt.offersUndo(plan(status), undone: false), "\(status)")
        }
    }
}
