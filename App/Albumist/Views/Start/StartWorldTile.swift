import SwiftUI
import AlbumistCore
import AlbumistMap

/// "Deine Welt" under the trips (E30-71): the tile of the map with the user's countries and its numbers, opening
/// Apple's map (A43); with "Orte online genauer bestimmen" off it is the travel atlas, as before. The passport's tile
/// beside it comes with A93 (paused). Before the first trip a calm line says what will come here; trips in the home country
/// alone are trips too, with their towns and no country (P4-R4; second check 22.12.2026, M11).
struct StartWorldTile: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var outlines: [AtlasOutlines.Country] = []
    var onOpen: () -> Void

    var body: some View {
        let atlas = model.travelAtlas()
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            StartSectionHeader(title: Text("Deine Welt"))
            if atlas.isEmpty {
                Label {
                    Text("Die Karte füllt sich mit deiner ersten Reise.")
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "globe")
                }
                .font(.subheadline)
                .foregroundStyle(.noteText)
                .padding(Theme.Spacing.l)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("startPage.world.empty")
            } else {
                tile(atlas)
            }
        }
        .task { outlines = await AtlasOutlines.shared.load(from: model.worldMap) }
    }

    private func tile(_ atlas: TravelAtlas) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.largeCard, style: .continuous)
        let countries = atlas.countryCodes.count
        let numbers = Counted.join([String(localized: "\(atlas.tripCount) Reisen"),
                                    countries > 0 ? String(localized: "\(countries) Länder") : nil,
                                    atlas.cityCount > 0 ? String(localized: "\(atlas.cityCount) Städte") : nil].compactMap { $0 })
        return Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 0) {
                AtlasMap(outlines: outlines, highlighted: atlas.countryCodes)
                    .padding(Theme.Spacing.m)
                    .frame(maxWidth: .infinity)
                    .background(Theme.accent.opacity(0.06))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: Theme.Spacing.xs) {
                        (opensMap ? Text("Karte") : Text("Reise-Atlas"))
                            .font(.headline)
                            .foregroundStyle(Color.primary)
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                    Text(verbatim: numbers)
                        .font(.subheadline)
                        .foregroundStyle(.noteText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(Theme.Spacing.l)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Theme.card)
            .clipShape(shape)
            .contentShape(shape)
            .overlay {
                if contrast == .increased {
                    shape.strokeBorder(Color(uiColor: .separator), lineWidth: 1)
                        .allowsHitTesting(false)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(opensMap ? Text("Karte, \(numbers)") : Text("Reise-Atlas, \(numbers)"))
        .accessibilityHint(opensMap ? Text("Öffnet die Karte") : Text("Öffnet den Reise-Atlas"))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("startPage.atlas")
    }

    /// With "Orte online genauer bestimmen" off the tile opens the travel atlas instead (`OverviewView.openMap`).
    private var opensMap: Bool { model.settings.privacy.allowOnlineGeocoding }
}
