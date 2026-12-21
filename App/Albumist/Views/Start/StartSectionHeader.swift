import SwiftUI
import AlbumistCore

/// A section's title ("Deine Reisen", "Schon gefunden") with "Alle anzeigen" at the side, below it at
/// the accessibility text sizes. Without a number, as in Apple's own apps (Fuchs' iPhone finding
/// I-15, 2.12.2026): "Reisen · Alle N" counted the open suggestions only, yet read as all trips,
/// beside the map's number of trips, which counts every trip found.
struct StartSectionHeader: View {
    var title: Text
    /// "Alle anzeigen" opens every trip (`StartPage.Shelf.showsAll`).
    var showsAll = false
    /// The identifier of "Alle anzeigen" (UI tests); on the button only, not on the title too.
    var allIdentifier = ""
    var onAll: () -> Void = {}

    var body: some View {
        AdaptiveStack(verticalAlignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
            title
                .font(.title2.weight(.bold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if showsAll {
                Spacer(minLength: Theme.Spacing.s)
                Button(action: onAll) {
                    HStack(spacing: Theme.Spacing.xs) {
                        Text("Alle anzeigen")
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .accessibilityHidden(true)
                    }
                    .font(.body)
                    .foregroundStyle(Theme.accent)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                // VoiceOver names what all of them are, Voice Control knows the button by the words
                // it shows too (as the cards' buttons, `actionInputLabels`).
                .accessibilityLabel(spokenAll)
                .accessibilityInputLabels([Text("Alle anzeigen"), spokenAll])
                .accessibilityIdentifier(allIdentifier)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "Reisen, alle anzeigen".
    private var spokenAll: Text { Text("\(title), alle anzeigen") }
}
