import SwiftUI
import AlbumistMap

/// The settings' hidden section „Reisefilm (Test)“ (Fuchs 4.12.2026, E30-42: „gemessen wird mit einem Build nur für
/// Fuchs, in dem der neue Film hinter einem versteckten Schalter steckt, der bisherige Film bleibt Standard“; testers
/// never see it). It shows once the version row was tapped five times in a row or held for `holdSeconds`
/// (`FilmSwitchHold`), and while the new film is on, so it can be switched off again; otherwise it is no row at all, and
/// no other text of the app hints at it. „Neuer Film“ plays the new film for every trip, „Karte“ chooses its map. Kept on
/// this iPhone only (`FilmSwitchStore`).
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
        // E30-86: the test unlock's own section follows here, below the film's (the settings' body is at its length limit).
        TestUnlockSection()
    }
}

/// The settings' version row opens the hidden section (E30-42) two ways: five taps in a row, each within `tapPause` of
/// the one before, or holding it for `FilmSwitchSection.holdSeconds`. On Fuchs' iPhone (build 72, Z233) the hold alone did
/// not open it; taps need neither a still finger nor a count of seconds. The iPhone taps back once (haptic) when the
/// section opens. One tap does nothing, and nothing on the row hints at it. The name stays from the hold alone: the marks
/// of `.github/hidden-switches.json` and their script tests name it.
struct FilmSwitchHold: ViewModifier {
    /// Taps in a row that open the section.
    static let taps = 5
    /// The longest pause between two of them.
    static let tapPause: Duration = .seconds(1)
    @State private var row = TapsInARow()

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .onLongPressGesture(minimumDuration: FilmSwitchSection.holdSeconds) { FilmSwitchStore.shared.revealed = true }
            .simultaneousGesture(TapGesture().onEnded {
                if row.tap(at: .now, within: Self.tapPause) >= Self.taps { FilmSwitchStore.shared.revealed = true }
            })
            .sensoryFeedback(.success, trigger: FilmSwitchStore.shared.revealed) { _, shown in shown }
    }
}

/// Taps in a row (`FilmSwitchHold`): a tap within the pause after the one before counts on, a later one starts again
/// at one.
struct TapsInARow {
    private var count = 0
    private var last: ContinuousClock.Instant?

    /// The taps in a row, this one included.
    mutating func tap(at now: ContinuousClock.Instant, within pause: Duration) -> Int {
        count = last.map { now - $0 <= pause } == true ? count + 1 : 1
        last = now
        return count
    }
}
