#if ALBUMIST_OWNER
import Foundation

/// The screen as the new start page has it (A299): its size, and what the bars take of it above and below.
struct VoyageScreen: Equatable, Sendable {
    var size = CGSize.zero
    var top = 0.0
    var foot = 0.0
    /// So much more the note at the bottom takes while it is there („Rückgängig“): the words make room, the photo and the thread stay.
    var note = 0.0

    var isMeasured: Bool { size.width > 0 && size.height > 0 }

    /// Measured anew. The bar's own foot is the lowest one seen on this screen; what comes on top of it is a note.
    func measured(_ now: VoyageScreen) -> VoyageScreen {
        guard now.isMeasured else { return self }
        let least = isMeasured && size == now.size ? min(foot, now.foot) : now.foot
        return VoyageScreen(size: now.size, top: now.top, foot: least, note: now.foot - least)
    }

    /// With the note on it. `foot` is all that is taken below, as it is measured outside the stack: the stack does not tell its pages of a note.
    func under(foot whole: Double) -> VoyageScreen {
        var noted = self
        if isMeasured { noted.note = max(note, whole - foot) }
        return noted
    }
}
#endif
