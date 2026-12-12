import SwiftUI
import AlbumistMap

/// The settings' hidden section „Reisefilm (Test)“ (Fuchs 4.12.2026, E30-42: „gemessen wird mit einem Build nur für
/// Fuchs, in dem der neue Film hinter einem versteckten Schalter steckt, der bisherige Film bleibt Standard“; testers
/// never see it). It shows once the version row was held for `holdSeconds` (`FilmSwitchHold`), and while the new film is on, so it can be
/// switched off again; otherwise it is no row at all, and no other text of the app hints at it. „Neuer Film“ plays the
/// new film for every trip, „Karte“ chooses its map. Kept on this iPhone only (`FilmSwitchStore`).
struct FilmSwitchSection: View {
    /// How long the version row is held before the section shows.
    static let holdSeconds = 3.0
    @State private var store = FilmSwitchStore.shared

    var body: some View {
        @Bindable var store = store
        if store.revealed || store.newFilm {
            Section("Reisefilm (Test)") {
                Toggle("Neuer Film", isOn: $store.newFilm)
                    .accessibilityIdentifier("settings.filmSwitch.newFilm")
                Picker("Karte", selection: $store.map) {
                    Text("Gezeichnet").tag(FilmMapLook.drawn)
                    Text("Satellit").tag(FilmMapLook.satellite)
                }
                // Today's film always plays on the satellite map.
                .disabled(!store.newFilm)
                .accessibilityIdentifier("settings.filmSwitch.map")
            }
        }
    }
}

/// The settings' version row: held for `FilmSwitchSection.holdSeconds`, it shows the hidden section (E30-42). A tap
/// does nothing, and nothing on the row hints at it.
struct FilmSwitchHold: ViewModifier {
    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .onLongPressGesture(minimumDuration: FilmSwitchSection.holdSeconds) { FilmSwitchStore.shared.revealed = true }
    }
}
