import SwiftUI
import AlbumistCore

extension StartSections {
    /// "Alle anzeigen" of one area: "startPage.all.<area>", each spelled out, so the Linux rule
    /// test_ui_identifiers.py sees every identifier a UI test may ask for (an interpolated one it
    /// cannot see). A new area without its line here does not build. The lines of the other areas
    /// carry the same identifiers (`StartAreaLines`).
    static func allIdentifier(_ area: OrganizationArea) -> String {
        switch area {
        case .places: identifier("startPage.all.places")
        case .trips: identifier("startPage.all.trips")
        case .frequentPlaces: identifier("startPage.all.frequentPlaces")
        case .peopleAndPets: identifier("startPage.all.peopleAndPets")
        case .messenger: identifier("startPage.all.messenger")
        case .screenshots: identifier("startPage.all.screenshots")
        case .imageCategories: identifier("startPage.all.imageCategories")
        case .documents: identifier("startPage.all.documents")
        case .chronology: identifier("startPage.all.chronology")
        case .mediaTypes: identifier("startPage.all.mediaTypes")
        }
    }

    private static func identifier(_ fixed: String) -> String { fixed }
}

/// Where "Ansehen" on "16 Vorschläge bereit" scrolls to (U-01): the suggestions under the ring card.
enum StartPageAnchor {
    static let suggestions = "overview.suggestions"
}

/// A section's title ("Deine Reisen", "Schon gefunden") with "Alle anzeigen" at the side, below it at
/// the accessibility text sizes. Without a number, as in Apple's own apps (Fuchs' iPhone finding
/// I-15, 2.12.2026): "Reisen · Alle N" counted the open suggestions only, yet read as all trips,
/// beside the map's number of trips, which counts every trip found.
struct StartSectionHeader: View {
    var title: Text
    /// "Alle anzeigen" opens the area's list (`StartPage.Row.showsAll`).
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
                // Every row has one: VoiceOver names the area, Voice Control knows the button by
                // the words it shows too (as the cards' buttons, `actionInputLabels`).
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
