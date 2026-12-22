import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Where an element stands against the band of the screen where a tap lands on the page (below the navigation bar,
/// above the tab bar and a bar at the bottom), and what brings it there: the decisions of `UITestScreens.Cards.reach`
/// and `UITestScreens.Cards.tapVisible`, without XCTest, so Linux tests them (`AlbumistUITestLogicTests`).
///
/// UI night 47968584243 (8.12.2026, test11): `reach` swiped only up, while XCTest said the atlas card near the page's
/// top "could not be tapped"; the card went to y -1059, the tap after it to y -944 (off the screen, iOS took it as a
/// tap on the status bar), and map, map sheet and atlas each ran out their 30 s. The same app opened the map in 4.3 s
/// the night after (48210837545), the card at y 238 and the tap at y 353.
enum ReachPlan {
    enum Swipe: Equatable {
        case up, down
    }

    /// How much of an element must lie in the band for a tap at its middle (a finger's width).
    static let minimumVisible: CGFloat = 22

    /// The swipe that brings `frame` into the band from `top` to `bottom`: up while its lower edge is below the band
    /// (under the tab bar or a bar at the bottom), down while its upper edge is above the band (under the navigation bar
    /// or off the top of the screen) and its middle less than `minimumVisible` into it, so that a tap at its middle
    /// lands on the element (what `tapPoint` needs). An element whose upper edge is in the band is never swiped down:
    /// at the page's top that pulls to refresh ("Reisen", "Unsortiert" and "Alben" can be refreshed). Nil when it is in
    /// the band, when it is below and above at once (an element taller than the band), or when the swipe would go back
    /// the way of `last`: at a turn it is as near as swipes bring it. A frame without size (not laid out yet) asks for
    /// up, as a lazy page builds what comes next below.
    static func swipe(for frame: CGRect, top: CGFloat, bottom: CGFloat, after last: Swipe?) -> Swipe? {
        let below = frame.isEmpty || frame.maxY > bottom
        let above = !frame.isEmpty && frame.minY < top && frame.midY < top + minimumVisible
        guard below != above else { return nil }
        let way: Swipe = below ? .up : .down
        if let last, last != way { return nil }
        return way
    }

    /// How near is near enough for `drag`: a drag moves the page by a few points less than the finger goes (it begins to
    /// scroll once the finger went about 10 pt).
    static let near: CGFloat = 12

    /// How far a finger goes, held still at its end, to bring `frame` wholly between `top` and `bottom`: negative up,
    /// positive down, never so far that the other edge leaves the band, at most `reach` of the band at once. Nil when it is
    /// there (within `near`), when it is too tall to come in further, or without a size. For what a swipe flings past the
    /// band (`swipe` does not turn back): UI run 50941872334 (22.12.2026), the shelf "Deine Reisen" stood under the tab
    /// bar, one swipe took it up under the navigation bar, and ten drags along it at y 121 moved nothing.
    static func drag(for frame: CGRect, top: CGFloat, bottom: CGFloat, reach: CGFloat = 0.7) -> CGFloat? {
        guard !frame.isEmpty, bottom > top else { return nil }
        let furthest = (bottom - top) * reach
        if frame.maxY > bottom + near, frame.minY > top + near {
            return max(bottom - frame.maxY, top - frame.minY, -furthest)
        }
        if frame.minY < top - near, frame.maxY < bottom - near {
            return min(top - frame.minY, bottom - frame.maxY, furthest)
        }
        return nil
    }

    /// The middle of the part of `frame` that lies in the band from `top` to `bottom` and on the screen from `left` to
    /// `right`: where a tap lands on the element. Nil when the element has no size or too little of it is there (less
    /// than `minimumVisible`, or less than its own height when it is thinner): never a point off the screen.
    static func tapPoint(for frame: CGRect, top: CGFloat, bottom: CGFloat, left: CGFloat, right: CGFloat) -> CGPoint? {
        guard !frame.isEmpty else { return nil }
        let visibleTop = max(frame.minY, top), visibleBottom = min(frame.maxY, bottom)
        let visibleLeft = max(frame.minX, left), visibleRight = min(frame.maxX, right)
        guard visibleBottom - visibleTop >= min(minimumVisible, frame.height), visibleRight > visibleLeft else { return nil }
        return CGPoint(x: (visibleLeft + visibleRight) / 2, y: (visibleTop + visibleBottom) / 2)
    }
}
