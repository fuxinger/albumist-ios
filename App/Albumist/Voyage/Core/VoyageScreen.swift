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

    /// Back from another page: what was measured meanwhile counts, but for its bar. A note that came or went there is there or gone here too.
    func back(with last: VoyageScreen) -> VoyageScreen {
        guard last.isMeasured else { return self }
        guard isMeasured, last.size == size else { return measured(last) }
        return measured(VoyageScreen(size: last.size, top: top, foot: last.foot))
    }
}
#endif
