import SwiftUI

/// The bar over the map: close on the left, "Deine Welt" (all trips) in the middle. The map caps its text size.
struct WorldMapTopBar: View {
    let onClose: () -> Void
    let onAll: () -> Void
    /// Round buttons grow with the text size (their size at the default text size), up to the map's cap.
    @ScaledMetric(relativeTo: .body) private var buttonSide: CGFloat = 44

    var body: some View {
        HStack {
            // The whole circle takes the tap, not only the xmark: a plain button reacts only where its label draws, and
            // the circle is put on outside it (Fuchs' iPhone, 2.12.2026, I-05: "das X muss einige Male geklickt
            // werden, bis es schließt"; `ButtonHitAreaSourceTests`).
            Button(action: onClose) {
                Image(systemName: "xmark").font(.body.weight(.semibold)).frame(width: buttonSide, height: buttonSide)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .background(.regularMaterial, in: Circle())
            .accessibilityLabel(Text("Schließen"))
            .accessibilityIdentifier("worldmap.close")
            .accessibilityShowsLargeContentViewer { Label("Schließen", systemImage: "xmark") }
            Spacer()
            Button(action: onAll) {
                Label("Deine Welt", systemImage: "globe.europe.africa").font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .padding(.horizontal, 14).frame(minHeight: 44)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .background(.regularMaterial, in: Capsule())
            .accessibilityIdentifier("worldmap.all")
            .accessibilityShowsLargeContentViewer { Label("Deine Welt", systemImage: "globe.europe.africa") }
            Spacer()
            // Keeps "Deine Welt" in the middle, as wide as the close button.
            Color.clear.frame(width: buttonSide, height: buttonSide).accessibilityHidden(true)
        }
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.top, Theme.Spacing.s)
    }
}
