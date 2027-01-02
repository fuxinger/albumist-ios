#if ALBUMIST_OWNER
import SwiftUI
import AlbumistCore

/// Today's settings with the new start page's head (A299, shown to Fuchs 31.12.2026 by day and by night): the title in its letters, the thread
/// under it and red switches. Grounds, rows and words are the ones the iPhone and today's page have, light or dark as the person set it.
struct VoyageSettings: View {
    var body: some View {
        SettingsView()
            .environment(\.settingsHead, AnyView(VoyageSettingsHead()))
            .toggleStyle(VoyageToggle())
            // The thread's red is the page's only colour: words alone, values in grey, links in the letters' colour.
            .environment(\.quietRows, true)
            .tint(Color.primary)
            // The page has its title in large letters; the bar keeps it for VoiceOver and the way back only.
            .toolbar { ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) } }
    }
}

private struct VoyageSettingsHead: View {
    @Environment(\.colorScheme) private var scheme
    @ScaledMetric(relativeTo: .largeTitle) private var letters: CGFloat = 50

    var body: some View {
        let size = min(letters, 72), isDark = scheme == .dark
        Text(verbatim: "Einstellungen")
            .font(VoyageType.font(size))
            .tracking(VoyageType.close * size)
            .foregroundStyle(Color.primary)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("voyage.settings.title")
            .frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading)
            .background(alignment: .bottom) {
                VoyageStillSilk { Self.silk($0, isDark: isDark) }
                    .frame(height: 84)
                    // To beyond the screen's edge: the rows' margin ends before it.
                    .padding(.trailing, -44)
                    .accessibilityHidden(true)
            }
            .textCase(nil)
    }

    /// It comes in over the right edge, runs under the title and ends at its first letter: the draft's places, as far from the screen's right edge.
    private static func silk(_ size: CGSize, isDark: Bool) -> VoyagePicture {
        let share = size.width / 374, knots: [SIMD3<Double>] = [SIMD3(394, 4, 6.4), SIMD3(348, 44, 5.6), SIMD3(276, 72, 4.6), SIMD3(178, 76, 3.9),
                                                                SIMD3(84, 68, 3.4), SIMD3(8, 72, 3.0)]
        let way = SilkWay(through: knots.map { SilkPoint(x: $0.x * share, y: $0.y, width: $0.z) }).tapered(over: 30).spun().shimmering()
        let light = SilkLight(around: isDark ? 0.7 : 0.78, lamp: 0.9, place: SIMD2(214 * share, 74), reach: 110)
        // It shines in the dark; on white there is nothing for it to light.
        return VoyagePicture(threads: [.init(way: way, light: light, shadow: SilkShadow(beside: SIMD2(1, 3), spread: 1.5, dark: isDark ? 0.5 : 0.22),
                                             glow: SilkGlow(much: isDark ? 1 : 0))])
    }
}

/// The system's switch in the thread's red.
private struct VoyageToggle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Toggle(configuration)
            .toggleStyle(.switch)
            .tint(Color(.sRGB, red: 194 / 255, green: 36 / 255, blue: 64 / 255))
    }
}
#endif
