import Foundation

/// How far a page is scrolled, as far as the light under its bar goes (`PageLight`, E30-148): it stays there while the photo
/// passes under the bar and leaves over the last part of it, so the bar never stands in a colour whose photo is gone. In
/// steps, so scrolling changes it a few dozen times and not with every frame.
public struct PageLightWay: Hashable, Sendable {
    /// The photo moved under the bar. At its place, or pulled down, the light above it scrolls with it.
    public var isUnderBar: Bool
    /// How much of the light is gone, 0…1.
    public var gone: Double

    /// The last part of the photo's height, over which the light leaves.
    public static let leaving = 0.45
    static let steps = 24.0

    /// The photo is past the bar: the page's calm ground again, and the system's own edge under the bar.
    public var isOver: Bool { gone >= 1 }

    /// At the top of the page.
    public init() { (isUnderBar, gone) = (false, 0) }

    /// `scrolled`: how far the page is up, in points; `photo`: the photo's height.
    public init(scrolled: Double, photo: Double) {
        isUnderBar = scrolled > 0.5
        guard photo > 0 else {
            gone = isUnderBar ? 1 : 0
            return
        }
        let share = (scrolled / photo - (1 - Self.leaving)) / Self.leaving
        gone = (min(max(share, 0), 1) * Self.steps).rounded() / Self.steps
    }
}
