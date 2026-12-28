import SwiftUI
import AlbumistMap

/// The sheet's main button and the buttons that play a trip, in a file of their own for the length of
/// `WorldMapSheet.swift`. While a trip's film waits for the full version they show the lock at the play symbol (`FilmPlayGlyph`,
/// A159 point 10), as the start page does
/// (`Purchases.filmBadge`, BEFUNDE Z150); a tap then shows the purchase sheet "Film" (`FilmStarter`, `WorldMapView`).
extension WorldMapSheet {
    /// The one main button of a part of the sheet. Its words in `Theme.onFill`: the system's white read 2.1:1 on the
    /// teal of dark mode (A144, D-64); at the accessibility sizes the symbol above the words (D-68).
    func mainButton(_ title: LocalizedStringKey, systemImage: String, identifier: String, action: @escaping () -> Void) -> some View {
        mainButton(title, identifier: identifier, action: action) { Image(systemName: systemImage) }
    }

    /// The same with a symbol of its own (`FilmPlayGlyph`).
    func mainButton<Icon: View>(_ title: LocalizedStringKey, identifier: String, action: @escaping () -> Void,
                                @ViewBuilder icon: () -> Icon) -> some View {
        Button(action: action) {
            Label { Text(title) } icon: { icon() }.font(.headline).labelStyle(WholeWordsLabelStyle()).onFillLabel()
                .frame(maxWidth: .infinity, minHeight: 34)
        }
        .buttonStyle(.borderedProminent)
        .tint(Theme.fill)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .accessibilityIdentifier(identifier)
    }

    /// "Reise abspielen" of a chosen trip; `locked`: its film waits for the full version.
    func playButton(_ trip: MapTrip, locked: Bool) -> some View {
        mainButton("Reise abspielen", identifier: "worldmap.play") { onPlay(trip) } icon: { FilmPlayGlyph(locked: locked) }
            .accessibilityLabel(locked ? Text("Reise abspielen, mit der Vollversion") : Text("Reise abspielen"))
            // Voice Control knows it by its visible words, also while the label says more (A144, D-67).
            .accessibilityInputLabels([Text("Reise abspielen")])
    }

    /// "Abspielen" next to a trip of the list (A69, Fuchs 30.11.2026); `locked`: its film waits for the full version.
    func rowPlayButton(_ trip: MapTrip, locked: Bool) -> some View {
        Button {
            onPlay(trip)
        } label: {
            Label { Text("Abspielen") } icon: { FilmPlayGlyph(locked: locked) }.font(.subheadline.weight(.semibold)).frame(minHeight: 30)
        }
        // Bordered: one filled button per screen (the trip's own "Reise abspielen").
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .accessibilityLabel(locked ? Text("\(trip.title) abspielen, mit der Vollversion") : Text("\(trip.title) abspielen"))
        // "Tippe auf Abspielen" as the start page's shelf has it (`TripPlayButton`; A144, D-67).
        .accessibilityInputLabels([Text("Abspielen"), Text("\(trip.title) abspielen")])
        .accessibilityIdentifier("worldmap.trip.play")
    }
    /// Under a trip without a film, the true reason (Z699): „Alles an einem Ort“ stood under round trips too.
    func whyAStory(_ trip: MapTrip) -> some View {
        Text(TripFilm.isAllInOnePlace(trip.geometry)
             ? "Alles an einem Ort, deshalb siehst du die Fotos als Geschichte statt als Film."
             : "Für einen Film gibt es zu wenige Orte mit genug Fotos, deshalb siehst du sie als Geschichte.")
            .font(.subheadline).foregroundStyle(.noteText)
    }
}
