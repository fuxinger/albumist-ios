import SwiftUI

/// How the map's sheet stands and how far up it reaches (Fuchs' iPhone, 4.12.2026: "Deine Reisen sollte sich auch ganz
/// runterziehen lassen, so dass man nur noch den oberen Rand zum hochziehen hat und die Welt fast ganz sieht"). The map
/// keeps the stand: it frames what it shows above the sheet, and a pin it shows brings the sheet up from its edge.
extension WorldMapSheet {
    /// At its edge only the grabber and the title show; low it shows the head and the first trips (42 %, as Apple Maps'
    /// sheet); full it fills the screen and its list scrolls.
    enum Stand: Hashable {
        case edge, low, full
    }

    /// The sheet's top in the window's points, as last measured: read by the map only when it frames what it shows, so
    /// the map does not draw anew while the sheet is dragged.
    final class Top {
        var y: CGFloat?
    }

    /// The share of the height a sheet can have that the low sheet takes: 42 %, 55 % at the accessibility text sizes
    /// (S-38).
    static func lowShare(accessibility: Bool) -> Double { accessibility ? 0.55 : 0.42 }

    /// The sheet at its edge: the grabber and the title's line above and below it.
    static func edgeHeight(titleLine: CGFloat) -> CGFloat { Theme.Spacing.xl + titleLine + Theme.Spacing.m }

    /// How far the sheet reaches up from the screen's bottom where it stands, before the sheet has measured it: its
    /// heights stand on the home indicator's strip, and the low one is a share of what a sheet can have (the screen
    /// under the status bar and a gap). Full counts as low: the map is framed for when it comes back down.
    static func cover(_ stand: Stand, screenHeight: CGFloat, insets: EdgeInsets, accessibility: Bool, titleLine: CGFloat) -> CGFloat {
        let low = CGFloat(lowShare(accessibility: accessibility)) * max(screenHeight - insets.top - insets.bottom - 10, 0)
        return switch stand {
        case .edge: edgeHeight(titleLine: titleLine) + insets.bottom
        case .low, .full: low + insets.bottom
        }
    }
}
