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

/// Where the words stand on a trip's page, as the draft has them on its screen of 402 by 874 points: the button at the foot, the small line over it, and
/// on that the place's name. The thread has all the rest, and the photo is as dark as the words need it there.
struct VoyagePlan: Hashable, Sendable {
    static let button = 48.0
    static let line = 44.0
    /// Between the line and the button, and between the line and the foot of the name's letters.
    static let air = 10.0
    static let under = 9.0

    /// The screen's height, and where the button ends.
    let height: Double
    let end: Double
    /// The largest size of the name's letters, and how high its place is.
    let letters: Double
    let name: Double
    let room: VoyageRoom

    /// `letters`: in points; `isLarge`: one of the largest text sizes, the name may need more lines.
    init(_ screen: VoyageScreen, letters: Double, isLarge: Bool = false) {
        height = screen.size.height
        // On an iPhone without a bar at its foot the words keep clear of the edge too.
        end = height - max(screen.foot, 11) - 26
        self.letters = letters
        name = letters * (isLarge ? 1.5 : 0.755)
        let top = end - Self.button - Self.air - Self.line - Self.under - name
        room = VoyageRoom(width: screen.size.width, height: height, top: screen.top - 4, foot: top - 25)
    }

    /// The line's upper edge, and the name's: that of its capitals, nearly.
    var row: Double { end - Self.button - Self.air - Self.line }
    var top: Double { row - Self.under - name }
    var words: VoyageShade.Words {
        VoyageShade.Words(top: top / max(height, 1), line: (row + 10) / max(height, 1)...(row + 34) / max(height, 1), foot: end / max(height, 1))
    }
}
#endif
