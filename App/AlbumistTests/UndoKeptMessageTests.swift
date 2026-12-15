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
}
