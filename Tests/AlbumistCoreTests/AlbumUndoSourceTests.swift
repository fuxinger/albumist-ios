import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// "Rückgängig machen" on one album (`AppModel.undoAlbum`, `AlbumUndo`): at the tap, without a question
/// or a preview (Fuchs 22.12.2026, E30-118). The app does not build on Linux, so its order is read from
/// the code; what the order is for runs with the real store in `AlbumUndoWaitingResultsTests`.
@Suite("Undo of one album without a question")
struct AlbumUndoSourceTests {
    /// One album's undo without the preview (E30-118) says what its result page said before: what
    /// stays and why. "Nicht erlauben" in the iOS question does not count as taken back, so the
    /// album keeps its suggestion; an album that stays only for the user's own photos does.
    @Test func theUndoOfOneAlbumSaysWhatStaysAndCountsOnlyWhatWasDone() throws {
        let code = AppSource.code(try AppSource.read("App/Albumist/Model/AppModel+QuickCreate.swift"))
        let end = try #require(AppSource.body(of: "func albumUndoEnd(", in: code))
        #expect(end.contains("let isDone = finished.status == .completed && receipt.isSettled"), "\(end)")
        #expect(end.contains("if isDone && receipt.isComplete {") && end.contains("return isDone ? .done(sources: album.allSourceIDs) : .notDone"), "\(end)")
        #expect(end.contains("StepProblemText.texts(receipt.problems + receipt.keptReasons)"), "\(end)")
        let view = AppSource.code(try AppSource.read("App/Albumist/Views/ManagedAlbumsView.swift"))
        let start = try #require(AppSource.body(of: "func start(", in: view))
        #expect(start.contains("case .done(let sources): for source in sources { await model.forgetProposal(source) }"), "\(start)")
        #expect(AppSource.calls(of: "model.forgetProposal(", in: start).count == 1, "\(start)")

        let inventory = CollectionInventory([CollectionSnapshot(id: "a", title: "Rom", assetIDs: ["x"])])
        func receipt(_ state: StepState) -> PlanReceipt {
            var plan = ManagedAlbumTracker().removalPlan(
                for: ManagedAlbumState(albumID: "a", sourceID: AlbumistID("s"), lastKnownTitle: "Rom", lastKnownParentID: nil, lastKnownMembers: ["x"],
                                       addedByAlbumist: ["x"], createdByAlbumist: true),
                current: inventory)
            plan.steps[0].state = state
            return PlanReceipt(plan: plan, inventory: inventory)
        }
        let gone = receipt(.succeeded(createdID: nil, verifiedAt: Date()))
        #expect(gone.isComplete)
        let declined = receipt(.failed(reason: StepState.deletionDeclinedReason))
        #expect(!declined.isSettled && declined.problems == [StepState.deletionDeclinedReason])
        let kept = receipt(.skipped(reason: "kept: the album holds photos added meanwhile; only Albumist's photos were taken out"))
        #expect(kept.isSettled && !kept.isComplete && kept.keptReasons.count == 1)
    }

    /// One album's undo in the order of `undo` (second check of E30-118, S1): the turn is taken and
    /// the waiting results are stored before the album is read and the removal is made. Otherwise it
    /// went by old records and took out a photo the user had put back (`AlbumUndoWaitingResultsTests`).
    @Test func theUndoOfOneAlbumPlansOnlyFromStoredResults() throws {
        let model = AppSource.code(try AppSource.read("App/Albumist/Model/AppModel.swift"))
        for (signature, plans) in [("func undoAlbum(", "removalPlan("), ("func undo(_ executed: ChangePlan)", "undoPlan(")] {
            let body = try #require(AppSource.body(of: signature, in: model), "\(signature)")
            let order = ["changesHaveFullAccess(", "claimExecution(", "defer { releaseExecution() }", "storeWaitingResults(", "reconcileManagedAlbums(",
                         plans, "PlanGate.refusal(", "await run("].map { body.range(of: $0)?.lowerBound }
            #expect(!order.contains(nil), "\(signature): \(order.map { $0 != nil })")
            let found = order.compactMap { $0 }
            #expect(found == found.sorted(), "\(signature): the order is wrong")
        }
        let undo = try #require(AppSource.body(of: "func undoAlbum(", in: model))
        let says = try #require(undo.range(of: "if removal.deletesCollections { willDelete() }")), runs = try #require(undo.range(of: "await run("))
        #expect(says.lowerBound < runs.lowerBound, "the screen says that iOS asks before the removal runs")
        // The only way to such a removal in the app.
        for file in AppSource.swiftFiles(under: "App/Albumist") {
            let calls = AppSource.calls(of: ".removalPlan(", in: AppSource.code(try AppSource.read(file))).count
            #expect(calls == (file.hasSuffix("Model/AppModel.swift") ? 1 : 0), "\(file)")
        }
    }
}
