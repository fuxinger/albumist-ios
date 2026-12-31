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
            // The page has its title in large letters; the bar keeps it for VoiceOver and the way back only.
            .toolbar { ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) } }
    }
}

private struct VoyageSettingsHead: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .largeTitle) private var letters: CGFloat = 46

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "Einstellungen")
                .font(.system(size: min(letters, 72), weight: .regular, design: .serif))
                .foregroundStyle(Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("voyage.settings.title")
            VoyageStillThread(knots: Self.thread, isFree: true)
                .frame(height: 58)
                // From beyond the screen's edge: the rows' margin ends before it.
                .padding(.trailing, -44)
                .padding(.top, -10)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textCase(nil)
    }

    /// It comes in over the right edge, runs under the title and ends at its first letter.
    private static let thread: @Sendable (CGSize) -> [SilkPoint] = { size in
        [(1.08, -0.16, 6.2), (0.96, 0.24, 5.4), (0.78, 0.60, 4.6), (0.54, 0.70, 3.9), (0.31, 0.56, 3.4), (0.12, 0.50, 3.0), (0.02, 0.58, 2.8)].map {
            SilkPoint(x: $0.0 * size.width, y: $0.1 * size.height, width: $0.2, blur: 0)
        }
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
