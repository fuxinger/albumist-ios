import SwiftUI
import AlbumistCore

/// The film offer begins the first time the user sees the start page show it (`FilmOffer.saw`; second check 4.12.2026,
/// K2; BEFUNDE Z130): the page's own big trip is the offer, Albumist is on screen (`AppModel.isOnScreen`: not in the
/// background, where the first analysis may end and the trips' facts come), the page's tab is the chosen one and the
/// page is on top of its stack. Nothing else begins it: not the trips' facts (`StartTravel`), which began it for any
/// trip that played, also one the page did not show, and not a page drawn while the user looks elsewhere.
struct FilmOfferSeen: ViewModifier {
    /// What the page shows now (`StartSections`).
    var page: StartPage
    /// Its big trip is on screen: draft B's bookmark waits beside an interrupted plan (`BookSections`, E30-84).
    var shown = true
    @Environment(AppModel.self) private var model
    @Environment(Navigator.self) private var navigator: Navigator?

    func body(content: Content) -> some View {
        content
            .onAppear { seen() }
            // The big trip changed (the trips' facts came, the offer may show or is over), the page is back on top or
            // its tab chosen again, or Albumist is back on screen. That comes after `AlbumistApp` counted the opening
            // (`FilmOfferStore.appOpened`, in the same step that sets `isOnScreen`), so the opening in which the user
            // sees the offer is its first, never its second.
            .onChange(of: page.hero) { seen() }
            .onChange(of: onTop) { seen() }
            .onChange(of: model.isOnScreen) { seen() }
            .onChange(of: shown) { seen() }
    }

    /// The page is on top of its stack and the stack on screen: its tab chosen (`Navigator.showing`, which the stack
    /// sets itself; the page's own appear events stay unpaired after a swipe back that was called off).
    private var onTop: Bool { navigator.map { $0.showing && $0.path.isEmpty } ?? true }

    private func seen() {
        guard model.isOnScreen, onTop, shown else { return }
        FilmOfferStore.shared.saw(page)
    }
}
