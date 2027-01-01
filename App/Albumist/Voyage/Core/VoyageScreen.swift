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

/// The room a photo's page has on the screen, in points: the whole screen, and between which heights the thread may lie, under the round buttons
/// and over the place's name.
struct VoyageRoom: Hashable, Sendable {
    /// The black between two photos while they pass.
    static let gap = 12.0

    var width: Double
    var height: Double
    var top: Double
    var foot: Double

    /// From one photo to the next.
    var step: Double { width + Self.gap }
    var isSound: Bool { [width, height, top, foot].allSatisfy(\.isFinite) && width > 0 && height > 0 && top >= 0 && foot > top + 40 && foot <= height }
}
#endif
