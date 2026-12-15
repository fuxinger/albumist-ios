import Foundation
import Testing
import AlbumistCore
@testable import Albumist

/// What the app says after "Alles rückgängig machen" when the undo kept an album for the user's own photos and the folders
/// around it (Z204, Fable round 1, B1). Before, the plan left the history without a word, although the question before
/// promised: "Albumist entfernt, was sicher von Albumist ist, und sagt dir, falls etwas bleibt." Which undo keeps what, and
/// that the plan then stays in the history: Linux `InterruptedPlanUndoTests.rueckgaengigOnAnInterruptedPlan(ending:)`.
/// Compared with the catalog's own entries, so the test holds in every language of the simulator.
@Suite("Undo: what stays in Photos is named")
@MainActor
struct UndoKeptMessageTests {
    static let paris = InterruptedPlanUndo.Kept(
        collection: UndoRemainder.Collection(id: CollectionID("paris"), title: "Paris", folderPath: ["Reisen"], isFolder: false),
        reason: "kept: the album holds photos added meanwhile; only Albumist's photos were taken out")
    static let reisen = InterruptedPlanUndo.Kept(
        collection: UndoRemainder.Collection(id: CollectionID("reisen"), title: "Reisen", folderPath: [], isFolder: true),
        reason: "folder is not empty")
    static let rom = UndoRemainder.Collection(id: CollectionID("rom"), title: "Rom", folderPath: ["Reisen"], isFolder: false)

    /// The message's lines, nil when there is none.
    func lines(_ remainder: UndoRemainder, kept: [InterruptedPlanUndo.Kept], inHistory: Bool) -> [String]? {
        AppModel.remainderMessage(remainder, kept: kept, inHistory: inHistory)?.text.components(separatedBy: "\n")
    }

    /// "Rom" found by its name after an interruption: Albumist cannot prove it made it (review P2-01).
    func unproven() -> UndoRemainder {
        var remainder = UndoRemainder()
        remainder.collections = [Self.rom]
        return remainder
    }

    /// The album with the user's photo and its folder: each named, then the receipt's sentence why, then where the plan is.
    /// Not the sentence for what Albumist cannot prove: these hold the user's own photos.
    @Test func keptAlbumAndFolderAreNamedWithTheReason() {
        let message = AppModel.remainderMessage(UndoRemainder(), kept: [Self.paris, Self.reisen], inHistory: true)
        #expect(message?.title == String(localized: "Etwas bleibt in Fotos"))
        let album = "Reisen › Paris"
        let folder = "Reisen"
        let expected = [
            String(localized: "Albumist hat rückgängig gemacht, was sicher von Albumist war."),
            String(localized: "Das Album „\(album)“ bleibt in Fotos."),
            String(localized: "Der Ordner „\(folder)“ bleibt in Fotos."),
            StepProblemText.text(Self.paris.reason),
            StepProblemText.text(Self.reisen.reason),
            String(localized: "Der Vorgang bleibt unter Alben › Verlauf und Rückgängig."),
        ]
        let said = lines(UndoRemainder(), kept: [Self.paris, Self.reisen], inHistory: true)
        #expect(said == expected)
    }

    /// Something unproven and something kept: the unproven part as before (its line, then the sentence that Albumist
    /// cannot tell whose it is), then what was kept and why.
    @Test func unprovenAndKeptAreSaidApart() {
        let before = lines(unproven(), kept: [], inHistory: false)
        #expect(before?.count == 3)
        let rom = "Reisen › Rom"
        #expect(before?.dropFirst().first == String(localized: "Das Album „\(rom)“ bleibt in Fotos."))
        let paris = "Reisen › Paris"
        let added = [String(localized: "Das Album „\(paris)“ bleibt in Fotos."), StepProblemText.text(Self.paris.reason)]
        let after = lines(unproven(), kept: [Self.paris], inHistory: false)
        #expect(after == before.map { $0 + added })
    }

    /// Nothing kept and nothing unproven: no message, as before.
    @Test func nothingThatStaysSaysNothing() {
        #expect(AppModel.remainderMessage(UndoRemainder(), kept: [], inHistory: true) == nil)
    }

    // MARK: After the ordinary "Rückgängig machen" (BEFUNDE Z208)

    /// A change, its undo as it ended, and the albums afterwards.
    struct KeptUndo {
        var executed: ChangePlan
        var finished: ChangePlan
        var inventory: CollectionInventory
    }

    /// A change, and its undo as the executor leaves it when it kept "Paris" for the user's photo and "Reisen" around it
    /// (Linux `UndoKeptFolderTests` runs the real one), with the albums as they are afterwards.
    func undoThatKeptParis() -> KeptUndo {
        let executed = OrganizationPlanner(rootFolderTitle: "").makePlan(from: [], inventory: CollectionInventory())
        var finished = OrganizationPlanner(rootFolderTitle: "").makePlan(from: [], inventory: CollectionInventory())
        finished.reverts = executed.id
        finished.status = .completed
        finished.steps = [
            PlanStep(id: "d0", operation: .deleteCollection(Self.paris.collection.id, title: "Paris"), sourceID: nil,
                     state: .skipped(reason: Self.paris.reason)),
            PlanStep(id: "d1", operation: .deleteCollection(Self.reisen.collection.id, title: "Reisen"), sourceID: nil,
                     state: .skipped(reason: Self.reisen.reason)),
        ]
        let inventory = CollectionInventory([
            CollectionSnapshot(id: Self.reisen.collection.id, title: "Reisen", kind: .folder),
            CollectionSnapshot(id: Self.paris.collection.id, title: "Paris", parentID: Self.reisen.collection.id, assetIDs: ["user-1"]),
        ])
        return KeptUndo(executed: executed, finished: finished, inventory: inventory)
    }

    /// The ordinary undo kept "Paris" and "Reisen": the message after it names both with the reason, as after "Alles
    /// rückgängig machen". Before, it said nothing about them (sollwert comparison of Z204, cases 1 to 5). No line about
    /// the history: the change is listed there anyway, marked as taken back.
    @Test func theOrdinaryUndoNamesWhatItKept() {
        let undo = undoThatKeptParis()
        let message = AppModel.undoEndMessage(executed: undo.executed, finished: undo.finished, inventory: undo.inventory)
        #expect(message?.title == String(localized: "Etwas bleibt in Fotos"))
        let album = "Reisen › Paris"
        let folder = "Reisen"
        let expected = [
            String(localized: "Albumist hat rückgängig gemacht, was sicher von Albumist war."),
            String(localized: "Das Album „\(album)“ bleibt in Fotos."),
            String(localized: "Der Ordner „\(folder)“ bleibt in Fotos."),
            StepProblemText.text(Self.paris.reason),
            StepProblemText.text(Self.reisen.reason),
        ]
        #expect(message?.text.components(separatedBy: "\n") == expected)
    }

    /// An ordinary undo that kept nothing and left nothing: no message, as before.
    @Test func anOrdinaryUndoThatKeptNothingSaysNothing() {
        var undo = undoThatKeptParis()
        undo.finished.steps = []
        #expect(AppModel.undoEndMessage(executed: undo.executed, finished: undo.finished, inventory: undo.inventory) == nil)
    }

    /// The receipt never says "vollständig" when an album stays for the user's photos, and not "teilweise" either when
    /// nothing is left to do: "Rückgängig gemacht, 1 Album bleibt", the same for a removal. It names the album and the
    /// folder with the reason, on screen and in the shared text; the result of a removal says it too.
    @Test func theReceiptNamesWhatStaysWithoutVollstaendig() {
        let undo = undoThatKeptParis()
        let receipt = PlanReceipt(plan: undo.finished, inventory: undo.inventory)
        #expect(receipt.ending == .keptOnPurpose)
        for kind in [PlanReceipt.Kind.undone, .removed] {
            let state = ReceiptText.state(kind, of: receipt)
            #expect(state != String(localized: "Vollständig rückgängig gemacht") && state != String(localized: "Teilweise rückgängig gemacht"))
            #expect(state != String(localized: "Vollständig entfernt") && state != String(localized: "Teilweise entfernt"))
        }
        #expect(ReceiptText.state(.undone, of: receipt) == ReceiptText.undone(keptAlbums: 1))
        #expect(ReceiptText.undone(keptAlbums: 0) == String(localized: "Rückgängig gemacht"))
        #expect(ReceiptText.undone(keptAlbums: 1) == String(localized: "Rückgängig gemacht, \(1) \(1.formatted()) Alben bleiben"))
        #expect(ReceiptText.removed(keptAlbums: 2) == String(localized: "Entfernt, \(2) \(2.formatted()) Alben bleiben"))

        let album = "Reisen › Paris"
        let folder = "Reisen"
        let lines = [
            String(localized: "Das Album „\(album)“ bleibt in Fotos."),
            String(localized: "Der Ordner „\(folder)“ bleibt in Fotos."),
            StepProblemText.text(Self.paris.reason),
            StepProblemText.text(Self.reisen.reason),
        ]
        #expect(ReceiptText.keptLines(receipt.keptCollections, reasons: receipt.keptReasons) == lines)
        #expect(ResultText.kept(receipt) == lines.joined(separator: " "))
        let made = PlanReceipt(plan: undo.executed, inventory: undo.inventory)
        let shared = ReceiptText.text(made, undos: [receipt], inventory: undo.inventory).components(separatedBy: "\n")
        #expect(Array(shared.suffix(lines.count)) == lines)
        #expect(ReceiptText.text(made, undos: [], inventory: undo.inventory).components(separatedBy: "\n").allSatisfy { !lines.contains($0) })
    }
}
