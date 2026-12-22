import SwiftUI
import AlbumistCore
import AlbumistMap

/// Shows a moment of the passport over the start page when one is due and nothing else asks for the user: the page in front, no
/// sheet, no question about the home, no analysis at work. Only then is it looked at what is new, so a country found while the user
/// was elsewhere is celebrated once they are back here.
struct PassportMomentGate: ViewModifier {
    /// No sheet, map or film is over the page.
    var isFree: Bool
    var playFilm: @MainActor (FilmRequest) -> Void
    @Environment(AppModel.self) private var model
    @Environment(Purchases.self) private var purchases
    @Environment(Navigator.self) private var navigator: Navigator?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var speaks
    @State private var show: PassportMomentShow?
    /// The film the user asked for at the end: it starts once the moment is gone.
    @State private var film: AlbumistID?

    /// Never in UI runs, whose steps, screenshots and audits it would cover, but where one asks for it.
    private static var isAllowed: Bool { UITestSupport.isRunning ? UITestSupport.showsPassportMoment : !Purchases.hostsUnitTests }

    func body(content: Content) -> some View {
        // Around the page's scroll view: under the dark stage it brings the passport's tile on screen.
        ScrollViewReader { page in
            content
                .task(id: Wanted(isCalm: isCalm, countries: isCalm ? model.travelCount.countryCodes : [])) { await look() }
                .task(id: show?.id) {
                    guard let show else { return }
                    try? await Task.sleep(for: .milliseconds(900))
                    guard !Task.isCancelled else { return }
                    page.scrollTo(StartWorldTile.place, anchor: .center)
                    PassportMomentStore.shared.waits(for: show.moment, passport: show.passport)
                }
        }
        .fullScreenCover(item: $show, onDismiss: gone) { show in
            PassportMomentView(show: show, filmIsLocked: newTrip(show).map { purchases.filmBadge(model.travel.freeFilm($0)).isLocked },
                               tile: { PassportMomentStore.shared.tile }, onClose: { close(show, $0) })
                .environment(\.colorScheme, scheme)
                // White clock over the dark stage; the passport keeps the colours of the iPhone's own look.
                .preferredColorScheme(show.isDark ? .dark : scheme)
                .presentationBackground(.clear)
        }
    }

    private struct Wanted: Equatable {
        var isCalm: Bool
        var countries: Set<String>
    }

    private var isCalm: Bool {
        guard Self.isAllowed, isFree, show == nil, model.isOnScreen, navigator.map({ $0.showing && $0.path.isEmpty }) ?? true else { return false }
        return model.analysedOnce && !model.analysisRunsOrSettles && !model.suggestionsRebuilding && model.homeQuestionStep == nil
    }

    private func look() async {
        guard isCalm else { return }
        let passport = Passport(count: model.travelCount)
        guard PassportMomentStore.shared.due(passport) != nil else { return }
        // The page is there first, then the moment comes over it.
        try? await Task.sleep(for: .milliseconds(1100))
        await PassportGeography.shared.load(from: model.worldMap, countries: passport.countries.map(\.code))
        // A question, "Anpassen" or a purchase over the page, of one of its cards or of the tabs: the moment waits for its end.
        while Self.isCovered {
            guard !Task.isCancelled else { return }
            try? await Task.sleep(for: .seconds(1))
        }
        guard !Task.isCancelled, isCalm, let moment = PassportMomentStore.shared.due(passport) else { return }
        PassportMomentStore.shared.began(passport)
        withoutMotion { show = PassportMomentShow(moment, passport: passport, fades: reduceMotion, speaks: speaks) }
    }

    /// Anything presented over the app, whoever did it (`isFree` knows the page's own sheets alone).
    private static var isCovered: Bool {
        UIApplication.shared.connectedScenes.contains { ($0 as? UIWindowScene)?.keyWindow?.rootViewController?.presentedViewController != nil }
    }

    /// The trip that brought the new country, when it plays as a film.
    private func newTrip(_ show: PassportMomentShow) -> AlbumistID? {
        show.country?.firstTrip.flatMap { model.travel.plays($0) ? $0 : nil }
    }

    private func close(_ show: PassportMomentShow, _ answer: PassportMomentShow.Answer) {
        film = answer == .film ? newTrip(show) : nil
        withAnimation(.smooth(duration: 0.4)) { PassportMomentStore.shared.ended() }
        withoutMotion { self.show = nil }
    }

    private func gone() {
        PassportMomentStore.shared.ended()
        guard let film else { return }
        self.film = nil
        if let request = model.travel.film(film) { model.travel.films.start(request, purchases: purchases, play: playFilm) }
    }

    private func withoutMotion(_ change: () -> Void) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction, change)
    }
}
