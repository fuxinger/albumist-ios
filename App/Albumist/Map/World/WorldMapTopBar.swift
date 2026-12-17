import SwiftUI

/// The bar over the map: close on the left, "Alle Reisen" on the right while the map shows anything but all trips. The
/// map caps its text size.
///
/// Before, "Deine Welt" stood in the middle at all times, looked like the map's title, and at the overview did nothing
/// one could see (Fuchs' iPhone, 16.12.2026, Z246: "Was genau macht der Button deine Welt? Der führt zu nichts"). Now it
/// is named for what it shows and is there only when there is something to go back from.
struct WorldMapTopBar: View {
    /// Whether "Alle Reisen" has something to do: the map shows a trip, a country, a place or a zoom, or was moved by hand.
    let showsAll: Bool
    let onClose: () -> Void
    let onAll: () -> Void
    /// Round buttons grow with the text size (their size at the default text size), up to the map's cap.
    @ScaledMetric(relativeTo: .body) private var buttonSide: CGFloat = 44
    /// Both buttons' height: never under Apple's 44 points, also at the small text sizes, where the scaled side shrinks.
    private var side: CGFloat { max(44, buttonSide) }

    var body: some View {
        HStack {
            // The whole circle takes the tap, not only the xmark: a plain button reacts only where its label draws, and
            // the circle is put on outside it (Fuchs' iPhone, 2.12.2026, I-05: "das X muss einige Male geklickt
            // werden, bis es schließt"; `ButtonHitAreaSourceTests`).
            Button(action: onClose) {
                Image(systemName: "xmark").font(.body.weight(.semibold)).frame(width: side, height: side)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .background(.regularMaterial, in: Circle())
            .accessibilityLabel(Text("Schließen"))
            .accessibilityIdentifier("worldmap.close")
            .accessibilityShowsLargeContentViewer { Label("Schließen", systemImage: "xmark") }
            Spacer()
            if showsAll {
                // As tall as the close button, so the bar keeps its height when it comes and goes (the map frames what it
                // shows below the bar).
                Button(action: onAll) {
                    Label("Alle Reisen", systemImage: "globe.europe.africa").font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .padding(.horizontal, 14).frame(minHeight: side)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .background(.regularMaterial, in: Capsule())
                .accessibilityIdentifier("worldmap.all")
                .accessibilityShowsLargeContentViewer { Label("Alle Reisen", systemImage: "globe.europe.africa") }
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: showsAll)
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.top, Theme.Spacing.s)
    }
}
