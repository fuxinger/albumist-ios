import Foundation

/// The start page's stage (A204, Fuchs 23.12.2026: „So bauen“, E30-142): the big trip's photo from edge to edge under the clock,
/// its words and one button on it, and the rest of the page as a sheet with round corners over its foot. Its measures and how it
/// goes along when the page is scrolled, in points; decided here and tested on Linux, the app only draws it.
public enum TravelStage {
    /// The page's sheet lies so far over the photo's foot; its corners are as round.
    public static let overlap = 32.0
    /// The words' distance from the screen's sides, the page's own margin: the name stands over "Deine Reisen" and the cards under it
    /// (Fuchs 24.12.2026; it was 20). And their foot from the sheet's edge.
    public static let side = 16.0
    public static let foot = 24.0
    /// Under the clock and the gear: the bar's height with the status bar on an iPhone with the island.
    public static let bar = 116.0

    /// A length as the page measures it, to a sixth of a point: every pixel of both kinds of screen, two or three to a point. A layout pass
    /// that differs in the last digit (402.00000000000006 for 402, UI run 51527758400) is the same screen: no photo is looked for anew.
    public static func measured(_ length: Double) -> Double { (length * 6).rounded() / 6 }

    /// How high the photo stands on a screen of this height: 502 on an iPhone 18 Pro (874), 412 on an iPhone SE (667), so the
    /// names under "Deine Reisen" stand clear above the tab bar on both; the others between and beyond by their height.
    /// Never higher than the `photo` itself, which is as wide as the screen in the shape of the album's cover (`TravelBookCover.Stage`):
    /// on some iPhones that is a little less. `largest`: at the accessibility sizes it is lower, and the words stand under it with the
    /// button above the tab bar: with two lines for the date, two for the name and two in "Film abspielen" under its symbol they are 555
    /// points high at the largest text, tab bar and all (Mac run 51497090570, where a photo of 200 pushed the button under the bar).
    public static func height(screen: Double, photo: Double, largest: Bool = false) -> Double {
        guard screen.isFinite, screen > 0, photo.isFinite, photo > 0 else { return 0 }
        let most = (photo + 0.01).rounded(.down)
        guard !largest else { return min(max(min(screen - 555, 300), 112).rounded(), most) }
        let wanted = 412 + (502.0 - 412) * (screen - 667) / (874 - 667)
        return min(max(wanted, screen * 0.3).rounded(), most)
    }

    /// What the page's scrolling does to the stage. `scrolled`: how far the page went up; under 0 it is pulled down.
    public struct Scrolled: Hashable, Sendable {
        /// The photo goes along more slowly than the page: so far it is moved up on the screen.
        public var photoUp: Double
        /// Pulled down it grows from its upper edge, so nothing opens over it.
        public var photoGrows: Double
        /// The words go before they meet the clock.
        public var words: Double
        /// Words and photos pass under the clock: it stands on the dark veil then, whatever the photo is like.
        public var isMoving: Bool
        /// The sheet has reached the bar: from here on the page has its title and the system's bar again.
        public var showsBar: Bool
    }

    /// The share of the page's way the photo goes along.
    static let photoShare = 0.42

    /// `bar`: the height of the status bar and the bar under it.
    public static func scrolled(_ way: Double, stage height: Double, bar: Double = bar) -> Scrolled {
        let way = way.isFinite ? way : 0, height = max(height, 1)
        return Scrolled(photoUp: max(way, 0) * photoShare, photoGrows: 1 + max(-way, 0) / height,
                        words: min(max(1 - (way - 130) / 190, 0), 1), isMoving: way > 24, showsBar: way > height - overlap - bar)
    }

    /// The size of the trip's name: `largest` on one line where it fits, smaller where it does not, down to `smallest`; from there
    /// on it takes two lines. A smaller iPhone begins smaller.
    public static func nameSize(screen width: Double) -> (largest: Double, smallest: Double) { (width < 390 ? 54 : 60, 44) }

    /// The arrow of a trip without a film: its distance from the screen's side, as the gear over it, and from the name beside it.
    public static let arrowSide = 20.0
    public static let arrowGap = 12.0

    /// How wide the words are beside the arrow.
    public static func roomBesideArrow(screen width: Double, arrow: Double) -> Double { max(width - side - arrowGap - arrow - arrowSide, 0) }

    /// So far under the arrow's foot the name's own frame ends when the arrow's middle is at the middle of the name's capitals. The arrow then
    /// stands `foot` over the sheet, as "Film abspielen" does.
    public static func drop(arrow: Double, capitals: Double, descender: Double) -> Double { max(descender - (arrow - capitals) / 2, 0) }

    /// The photo moves only when Albumist is opened for the first time on a day (`today`, `last`: the day it moved last,
    /// `LocalTime.day`), never when the page only comes back.
    public static func moves(last: Int?, today: Int) -> Bool { last != today }
}
