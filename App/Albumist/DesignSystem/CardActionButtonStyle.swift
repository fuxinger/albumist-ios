import SwiftUI

/// Tinted (not filled) word button for cards, ≥ 44 pt; its word is never broken: one line up to the largest
/// standard size (shrinking to 85 % before it would be cut), wrapping at the accessibility sizes.
///
/// Design rule 3: one filled main button per page at most; actions on cards are tinted: the
/// colour of the filled button (`Theme.fill`) as text on a light wash of itself, a capsule at least 44 pt high ("Anlegen",
/// "Ergänzen …", "Benennen …", "Ansehen …", "✓ Angelegt"). In light mode that is the accent, in dark mode white: the teal
/// is for links, small signs and the chosen tab there (E30-148). Not glass: it sits in the content.
/// Under a compact `PhotoCard` it spans the card's width (`cardActionFillsWidth`), elsewhere it is
/// as wide as its words; the room beside the word is `cardActionInset` (18 pt, 10 in a card side
/// by side). Up to the largest standard text size the word keeps to one line and shrinks a little
/// (to 85 %) rather than break, so buttons side by side stay equally high; `CardShelf` and
/// `PhotoCard` give it the width it needs. At the accessibility sizes the words wrap and the
/// capsule grows; its corners grow with the text, so a one-line button stays a capsule.
///
/// WCAG 2 contrast of the text on its fill (sRGB, alpha composited), on a card:
/// light 5.09:1 (11 % fill on white), Increase Contrast 6.92:1 (deeper teal);
/// dark 9.96:1 (14 % white on #1f1f20), 8.58:1 on a card in a sheet (#2a2a2c), Increase Contrast 11.05:1 and 8.91:1.
/// Pressed, the fill fades to half, so the text only gains contrast. Disabled: `Theme.noteText` on the grey fill
/// (5.13:1 light, 5.47:1 dark, 4.82:1 in a sheet), never the button's own colour. Increase Contrast adds an edge in that
/// colour (8.27:1 on the card light, 17:1 dark, far above the 3:1 for a control's outline). Off a card, on the grouped
/// background: light 4.59:1, so keep it on cards.
struct CardActionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        CardActionButtonBody(configuration: configuration)
    }
}

private struct CardActionButtonBody: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.cardActionFillsWidth) private var fillsWidth
    @Environment(\.cardActionInset) private var inset
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Half the height of a one-line button, growing with the text.
    @ScaledMetric(relativeTo: .body) private var radius: CGFloat = 22

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        configuration.label
            .font(.body.weight(.semibold))
            .multilineTextAlignment(.center)
            .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
            .minimumScaleFactor(0.85)
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(isEnabled ? Theme.fill : Theme.noteText)
            .padding(.horizontal, inset)
            .padding(.vertical, 10)
            .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: 44)
            // A frame with a smallest height alone takes a smaller height it is offered, and the words stood over its edges
            // ("Play Movie" at the largest size, screen pictures 22.12.2026): the button is always as tall as its words.
            .fixedSize(horizontal: false, vertical: true)
            .background(fill, in: shape)
            .overlay {
                if contrast == .increased && isEnabled {
                    shape.strokeBorder(Theme.fill, lineWidth: 1)
                }
            }
            .contentShape(shape)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .hoverEffect(.highlight)
    }

    /// 11 % of the accent in light mode, 14 % white in dark mode, half of it while pressed; the system's grey fill when
    /// disabled.
    private var fill: Color {
        guard isEnabled else { return Color(uiColor: .tertiarySystemFill) }
        let share = colorScheme == .dark ? 0.14 : 0.11
        return Theme.fill.opacity(configuration.isPressed ? share / 2 : share)
    }
}

private struct CardActionFillsWidthKey: EnvironmentKey {
    static let defaultValue = false
}

private struct CardActionInsetKey: EnvironmentKey {
    static let defaultValue: CGFloat = 18
}

extension EnvironmentValues {
    /// Whether a `CardActionButtonStyle` button spans the width it is offered (`PhotoCard` sets
    /// it for the actions of its cards; a large card offers the word's own width beside the text).
    var cardActionFillsWidth: Bool {
        get { self[CardActionFillsWidthKey.self] }
        set { self[CardActionFillsWidthKey.self] = newValue }
    }

    /// The room left and right of the word inside a `CardActionButtonStyle` capsule: 18 pt as in
    /// the drafts, 10 in a card side by side, where the word needs the width (`PhotoCard`).
    var cardActionInset: CGFloat {
        get { self[CardActionInsetKey.self] }
        set { self[CardActionInsetKey.self] = newValue }
    }
}
