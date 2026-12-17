import SwiftUI

/// The way back to photo access as a small picture, not as a path to learn by heart (A159 point 19, Fuchs 17.12.2026,
/// E30-90; E30-88 „Es muss viel mehr ohne Text funktionieren“): Albumist's row „Fotos“ in the Settings app, an arrow,
/// and the choice „Voller Zugriff“ with its check mark, in the grey and white of a Settings list. „Einstellungen öffnen“
/// opens Albumist's own page there, so the picture starts at that row. The symbols are the app's own (SF Symbols), no
/// icon of Apple's apps (App Review 4.1, 5.2.5); it is a picture of where to tap, not of the system's question
/// (Human Interface Guidelines, „Privacy“: no image of the alert). VoiceOver reads it as one sentence.
struct PhotoAccessSettingsPicture: View {
    @ScaledMetric(relativeTo: .body) private var tile: CGFloat = 28

    var body: some View {
        VStack(spacing: Theme.Spacing.xs) {
            row {
                Image(systemName: "photo.on.rectangle")
                    .font(.subheadline.weight(.semibold))
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .foregroundStyle(.white)
                    .frame(width: min(tile, 40), height: min(tile, 40))
                    .background(Color.orange.gradient, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                Text("Fotos")
                Spacer(minLength: Theme.Spacing.s)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            Image(systemName: "arrow.down")
                .font(.footnote.weight(.bold))
                .foregroundStyle(.secondary)
            row {
                Text("Voller Zugriff")
                Spacer(minLength: Theme.Spacing.s)
                Image(systemName: "checkmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.blue)
            }
        }
        .padding(Theme.Spacing.s)
        .background(Color(.systemGroupedBackground), in: RoundedRectangle(cornerRadius: Theme.Radius.card - 4, style: .continuous))
        .frame(maxWidth: 340)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("In den Einstellungen: Fotos, dann Voller Zugriff"))
        .accessibilityIdentifier("access.settingsPicture")
    }

    private func row<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: Theme.Spacing.m) { content() }
            .font(.body)
            .foregroundStyle(.primary)
            .padding(.horizontal, Theme.Spacing.m)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
    }
}
