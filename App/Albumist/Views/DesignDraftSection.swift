import SwiftUI
import AlbumistCore

/// The settings' hidden section „Entwurf (Test)“ (Fuchs 17.12.2026: „Ja nur Reisen und Reise seiten von beiden“; testers
/// never see it): which design the start page "Reisen" and a trip's page show, today's, draft A „Plakat“ or draft B
/// „Reisebuch“, so Fuchs compares both with his own trips. It shows with „Reisefilm (Test)“, once the version row was
/// tapped five times or held (`FilmSwitchHold`), and while a draft is on, so it can be switched back; otherwise it is no
/// row at all. Kept on this iPhone only (`DesignDraftStore`).
struct DesignDraftSection: View {
    @State private var store = DesignDraftStore.shared
    @State private var films = FilmSwitchStore.shared

    var body: some View {
        @Bindable var store = store
        if films.revealed || store.draft != .today {
            Section {
                Picker("Design", selection: $store.draft) {
                    Text("Heute").tag(DesignDraft.today)
                    Text("Entwurf A").tag(DesignDraft.a)
                    Text("Entwurf B").tag(DesignDraft.b)
                }
                .accessibilityIdentifier("settings.designDraft")
            } header: {
                Text("Entwurf (Test)")
            } footer: {
                Text("Nur für die Startseite „Reisen“ und die Seite einer Reise.")
            }
        }
    }
}
