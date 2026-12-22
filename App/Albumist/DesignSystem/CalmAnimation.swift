import SwiftUI

extension Animation {
    /// The short movement of a small change on a page (a note that comes, a list that starts to select), and with "Bewegung
    /// reduzieren" only a short fade in place of the movement (Z342: these moved whatever the setting said). Read when the
    /// change is drawn; views with a movement of their own read `accessibilityReduceMotion` themselves.
    @MainActor static var calmSnappy: Animation {
        UIAccessibility.isReduceMotionEnabled ? .easeInOut(duration: 0.2) : .snappy
    }
}
