import SwiftUI

/// Before Albumist deletes albums or folders in Photos, iOS asks ("delete 15 albums and 9
/// folders"), and no app can switch that off. The screen with the button says so first, so the
/// word "delete" in the iOS question does not scare (review 18.11., P3-07). Only when the change
/// really deletes one (`AppModel.undoDeletesCollections`, `ChangePlan.deletesCollections`): an
/// undo that only takes photos out of albums says nothing about deleting. Albumist itself asks
/// only before "Alles rückgängig machen" (E30-118); `DeleteQuestionNoteTests` finds every
/// confirmation, and every undo without one, by what its button calls.
enum DeleteQuestionNote {
    /// The note itself, the one place it is written: "Deine Fotos bleiben. iOS fragt nur, ob das
    /// Album weg darf." `albums`: how many albums iOS asks about (`ChangePlan.albumsThatMayGo`).
    static func text(albums: Int) -> Text {
        let photosStay = Text("Deine Fotos bleiben.")
        return Text("\(photosStay) \(question(albums: albums))")
    }

    /// The part about iOS, after a sentence that already says that the photos stay.
    static func question(albums: Int) -> Text {
        albums > 1 ? Text("iOS fragt nur, ob die Alben weg dürfen.") : Text("iOS fragt nur, ob das Album weg darf.")
    }

    /// With "Nur Erledigtes behalten" where the cut-off change made an album and nothing is in it yet: the album goes again (E30-92
    /// T2-F6, `ChangePlan.keepingLeavesAnEmptyAlbum`).
    static var emptyAlbum: Text {
        let photosStay = Text("Deine Fotos bleiben in jedem Fall unverändert.")
        let goes = Text("„Nur Erledigtes behalten“ entfernt das noch leere Album.")
        return Text("\(photosStay) \(goes) \(question(albums: 1))")
    }

    /// `sentence` says what the undo does and that the photos stay; the iOS question follows it
    /// when `deletes`, in the same paragraph. `olderFolders`: a folder of Albumist's from an earlier
    /// change is empty then and goes too (`ChangePlan.emptiesOlderFolder`, E30-23).
    static func after(_ sentence: String, deletes: Bool, albums: Int, olderFolders: Bool) -> Text {
        guard deletes else { return Text(verbatim: sentence) }
        let asks = question(albums: albums)
        guard olderFolders else { return Text("\(sentence) \(asks)") }
        let folders = Text("Leere Ordner von Albumist gehen mit.")
        return Text("\(sentence) \(folders) \(asks)")
    }

    /// A confirmation's message: `lead`, then the iOS question when `deletes`, otherwise that
    /// the photos stay (the note says that too, so it is never said twice).
    static func message(_ lead: Text, deletes: Bool, albums: Int) -> Text {
        let tail = deletes ? text(albums: albums) : Text("Deine Fotos bleiben unverändert.")
        return Text("\(lead) \(tail)")
    }
}

extension View {
    /// A button title with a small spinner beside it while Albumist checks whether the change
    /// deletes albums (a moment, at most `DeleteQuestion.limit`), as Apple's own buttons do
    /// while they work (third review of P3-07, SHOULD-2).
    func checkingBeside(_ checking: Bool) -> some View {
        HStack(spacing: Theme.Spacing.s) {
            if checking {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityHidden(true) // the value below says it
            }
            self
        }
        .accessibilityValue(checking ? Text("Wird vorbereitet") : Text(verbatim: ""))
    }
}
