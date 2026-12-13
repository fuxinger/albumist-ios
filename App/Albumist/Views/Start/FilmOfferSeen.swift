import SwiftUI
import AlbumistCore

/// The film offer begins the first time the user sees the start page show it (`FilmOffer.saw`; second check 4.12.2026,
/// K2; BEFUNDE Z130): the page's own big trip is the offer, and the page is on screen (another tab or a screen pushed
/// over it hides it) and on top of its stack. Nothing else begins it: not the trips' facts (`StartTravel`), which began
/// it for any trip that played, also one the page did not show, and not a page drawn while the user looks elsewhere.
struct FilmOfferSeen: ViewModifier {
    /// What the page shows now (`StartSections`).
    var page: StartPage
    @Environment(Navigator.self) private var navigator: Navigator?
    /// Between the page's appearing and its disappearing.
    @State private var onScreen = false

    func body(content: Content) -> some View {
        content
            .onAppear {
                onScreen = true
                seen()
            }
            .onDisappear { onScreen = false }
            // The big trip changed (the trips' facts came, the offer may show or is over), or the page is back on top.
            .onChange(of: page.hero) { seen() }
            .onChange(of: navigator?.path.isEmpty ?? true) { seen() }
    }

    private func seen() {
        guard onScreen, navigator?.path.isEmpty != false else { return }
        FilmOfferStore.shared.saw(page)
    }
}
