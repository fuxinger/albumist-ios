import SwiftUI
import AlbumistCore

/// A small point of light, brighter than white on an iPhone whose screen can show it (HDR; Fuchs 23.12.2026, E30-140: „Warum nicht
/// alles?“): the head of the line of the years in „Deine Zeitreise“. It lies over the same point drawn in ordinary colours, and there is
/// nothing of it on a screen without HDR, in the low power mode, in the heat and with inverted colours.
struct BrightPoint: View {
    var color: Color
    var size: CGFloat
    /// Four times as bright as white, as far as the screen goes at this moment: iOS turns it down to what there is.
    static let stops = 2.0
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityInvertColors) private var isInverted

    var body: some View {
        if !isInverted, PhotoLightNow.shared.light(at: .journey, contrast: contrast) == .full {
            Circle()
                .fill(color.exposureAdjust(Self.stops))
                .frame(width: size, height: size)
                .allowedDynamicRange(.high)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}
