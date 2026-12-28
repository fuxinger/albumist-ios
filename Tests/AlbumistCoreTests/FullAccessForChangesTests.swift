import Foundation
import Testing
import AlbumistTestSupport

/// Second review of P1-07 (S2): with "Ausgewählte Fotos" the album list shows only the shared
/// photos of each album. An album the user also filled with photos that are not shared then
/// looks like Albumist's alone (`ManagedAlbumTracker.removalPlan`: delete when its photos are a
/// subset of what Albumist added), and an undo would delete it. The plan review shows
/// `FullAccessCard` instead of its button; the ways that change Photos without a review (undo,
/// "Rest rückgängig machen", taking back or finishing an interrupted plan) ask for full access
/// first, before anything is read or planned.
@Suite("Changes without a review need full access")
struct FullAccessForChangesTests {
    static let gated = ["func undo(_ executed: ChangePlan)", "func undoInterruptedPlan()", "func resumeInterruptedPlan()",
                         // A plan run from the review: the review shows `FullAccessCard`, the model asks too
                         // (second look: the review goes by `access` as last seen).
                         "func execute(_ plan: ChangePlan)",
                         // One album's undo, without a review since E30-118.
                         "func undoAlbum(",
                         // "So lassen" and "Nur Erledigtes behalten" read from the albums what happened (Z644).
                         "func keepInterruptedPlanAsIs()"]

    @Test func everyChangeWithoutAReviewAsksForFullAccessFirst() throws {
        let model = try AppSource.read("App/Albumist/Model/AppModel.swift")
        for signature in Self.gated {
            let body = try #require(AppSource.body(of: signature, in: model), "\(signature) not found")
            let code = AppSource.code(body)
            // A guard that ends the way out, not a call whose answer is dropped.
            let gate = try #require(code.range(of: #"guard\s+await\s+changesHaveFullAccess\(\)\s+else"#, options: .regularExpression),
                                    "\(signature) does not stop without full access")
            for later in ["claimExecution(", "reconcileManagedAlbums(", "UndoPlanner(", "run(", "ChangeExecutor(", "storeWaitingResults("] {
                if let use = code.range(of: later) {
                    #expect(gate.lowerBound < use.lowerBound, "\(signature) uses \(later) before it asks for full access")
                }
            }
        }
    }

    /// The buttons that ask before an undo ask for full access before their dialog, not after
    /// the user confirmed it (second look at S2).
    @Test func theUndoDialogsAskForFullAccessFirst() throws {
        for path in ["App/Albumist/Views/OverviewView.swift", "App/Albumist/Views/SettingsView.swift"] {
            let code = AppSource.code(try AppSource.read(path))
            var searchFrom = code.startIndex
            var asks = 0
            while let ask = code.range(of: "DeletesCollections(", range: searchFrom..<code.endIndex) {
                let from = code.index(ask.lowerBound, offsetBy: -400, limitedBy: code.startIndex) ?? code.startIndex
                let before = code[from..<ask.lowerBound]
                #expect(before.contains("changesHaveFullAccess()"), "\(path): the dialog opens before full access was asked for")
                asks += 1
                searchFrom = ask.upperBound
            }
            #expect(asks > 0, "\(path): no undo dialog found")
        }
    }

    /// The receipt and the result ask nothing of their own any more (E30-118): they work out the
    /// note about iOS while they show, and the tap goes straight to `AppModel.undo`, which asks for
    /// full access before anything else (above). So does one album's undo (`undoAlbum`).
    @Test func theUndosWithoutADialogLeaveTheAccessToTheModel() throws {
        for path in ["App/Albumist/Views/PlanReceiptView.swift", "App/Albumist/Views/PlanReviewView.swift"] {
            let code = AppSource.code(try AppSource.read(path))
            let worksOut = AppSource.calls(of: "undoDeletesCollections(", in: code).count
            let shown = code.matches(of: /\.task(?:\(id: [a-z.]+\))? \{ undoDeletes = await model\.undoDeletesCollections\(plan\) \}/).count
            #expect(worksOut > 0 && worksOut == shown, "\(path): \(worksOut) worked out, \(shown) while the view shows")
            #expect(AppSource.calls(of: "model.undo(", in: code).count == 1, "\(path)")
        }
        let view = AppSource.code(try AppSource.read("App/Albumist/Views/ManagedAlbumsView.swift"))
        #expect(AppSource.calls(of: "model.undoAlbum(", in: view).count == 1)
    }
}
