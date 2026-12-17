import SwiftUI

/// The settings' section „Kauf (Test)“ of Fuchs' own builds (Fuchs 17.12.2026, E30-86; testers never get a build with it):
/// its switch „Vollversion (Test)“ unlocks all films and albums without a purchase (`TestUnlockStore`, on from the start).
/// `FilmSwitchSection` places it below „Reisefilm (Test)“. It shows from the moment the switch is on until the app ends
/// (`TestUnlockStore.shown`), so it can be switched off and on again, and with „Reisefilm (Test)“ once the version row was
/// tapped five times in a row or held (`FilmSwitchHold`); otherwise it is no row at all, and no other text of the app
/// hints at it.
struct TestUnlockSection: View {
    @State private var store = TestUnlockStore.shared
    @State private var film = FilmSwitchStore.shared

    var body: some View {
        @Bindable var store = store
        if film.revealed || store.shown {
            Section {
                Toggle("Vollversion (Test)", isOn: $store.isOn)
                    .accessibilityIdentifier("settings.testUnlock")
            } header: {
                Text("Kauf (Test)")
            } footer: {
                Text("Alle Filme und Alben ohne Kauf, nur zum Testen in deinen eigenen Builds.")
            }
        }
    }
}
