import Foundation
import Testing
import AlbumistTestSupport
@testable import AlbumistCore

/// Drafts A and B behind Fuchs' hidden switch „Entwurf (Test)“ (E30-84) where only their source shows it (second check of
/// 97ee23f): their films go through the gate of the free films and show its lock, draft B begins its visits and the film
/// offer as today's page does, and without full access no album button waits on a trip's page.
@Suite("Design drafts in the source")
struct DesignDraftSourceTests {
    /// Draft B's start page, its year's page and a trip's page in either draft play a film only through the gate
    /// (`FilmStarter.start` and `.filmGate`), never by setting it themselves (M5): a fourth film never plays without the
    /// purchase sheet.
    @Test func theDraftsFilmsAskTheGate() throws {
        let book = try AppSource.read("App/Albumist/Views/Drafts/BookSections.swift")
        let sections = AppSource.code(try #require(AppSource.body(of: "struct BookSections: View", in: book)))
        let play = AppSource.code(try #require(AppSource.body(of: "private func play(_ id: AlbumistID)", in: book)))
        #expect(play.contains("guard let request = travel.film(id) else { return }"))
        #expect(play.contains("travel.films.start(request, purchases: purchases, play: playFilm)"))
        #expect(sections.contains(".filmGate(travel.films, play: playFilm)"))
        // `playFilm` is handed only to the gates, never called on its own; the film is set only by it and cleared on close.
        #expect(AppSource.calls(of: "playFilm(", in: sections).isEmpty)
        #expect(try FilmGateSourceTests.assignments(to: "film", in: sections).sorted() == ["nil", "request"])
        let set = AppSource.code(try #require(AppSource.body(of: "private func playFilm(_ request: FilmRequest)", in: book)))
        #expect(set.contains("film = request"))

        let trips = try AppSource.read("App/Albumist/Views/Drafts/DraftTrips.swift")
        let film = AppSource.code(try #require(AppSource.body(of: "struct DraftTripFilm: ViewModifier", in: trips)))
        #expect(film.contains("films.start(request, purchases: purchases) { film = $0 }"))
        #expect(film.contains(".filmGate(films) { film = $0 }"))
        #expect(try FilmGateSourceTests.assignments(to: "film", in: film) == ["$0", "$0", "nil"])
        #expect(film.components(separatedBy: "$film").count == 2, "the film set from elsewhere")

        // The year's page and a trip's page play only through it: they set which trip, never a film.
        let year = AppSource.code(try #require(AppSource.body(of: "struct BookYearView: View", in: book)))
        #expect(year.contains(".modifier(DraftTripFilm(playing: $playing))"))
        #expect(!year.contains("FilmRequest") && !year.contains("fullScreenCover"))
        let page = AppSource.code(try AppSource.read("App/Albumist/Views/ProposalViews.swift"))
        #expect(page.contains(".modifier(DraftTripFilm(playing: $playing))"))
        #expect(Set(try FilmGateSourceTests.assignments(to: "playing", in: page)) == ["proposal.id"])
    }

    /// Draft A's "Film abspielen" on a trip's page and its "▶" on the photo show the lock where a tap shows the purchase
    /// sheet, from the core's badge, and VoiceOver says it (BEFUNDE Z150; M6); so does every other film button of the
    /// drafts.
    @Test func theDraftsFilmButtonsShowTheLock() throws {
        let bar = try AppSource.read("App/Albumist/Views/Drafts/PosterTripBar.swift")
        #expect(AppSource.code(bar).contains("film(locked: purchases.filmBadge(free).isLocked)"))
        let film = try #require(AppSource.body(of: "private func film(locked: Bool) -> some View", in: bar))
        #expect(film.contains("icon: { FilmPlayGlyph(locked: locked) }"))
        #expect(film.contains("locked ? Text(\"\\(title) als Film abspielen, mit der Vollversion\") : Text(\"\\(title) als Film abspielen\")"))
        let cover = try #require(AppSource.body(of: "struct PosterCoverPlay: View", in: bar))
        // The lock at the play symbol's edge, not in its place (A159 point 10).
        #expect(cover.contains(".overlay(alignment: .bottomTrailing) { if purchases.filmBadge(free).isLocked { FilmLockBadge() } }"))
        let page = AppSource.code(try AppSource.read("App/Albumist/Views/ProposalViews.swift"))
        #expect(page.contains("free: StartTravel.freeFilm(proposal.id), title: card.title"))
        #expect(page.contains("PosterCoverPlay(free: StartTravel.freeFilm(proposal.id)) { playing = proposal.id }"))
        let others = [("BookCards.swift", "let locked = purchases.filmBadge(trip.free).isLocked"),
                      ("BookCards.swift", "let badge = purchases.filmBadge(trip.free, offer: true)"),
                      ("BookTrip.swift", "buttons(colors, locked: purchases.filmBadge(free).isLocked, large: large)"),
                      ("PosterHeroCard.swift", "let badge = purchases.filmBadge(card.free, offer: card.hero.reason.isOffer)")]
        for (file, line) in others {
            #expect(AppSource.code(try AppSource.read("App/Albumist/Views/Drafts/\(file)")).contains(line), "\(file): \(line)")
        }
    }

    /// Draft B's start page begins a new visit as today's does (`StartSections`): with a page made for the new visit, and
    /// again when Albumist comes back from the background (M2), so "Deine ersten Alben" never stays from an old visit. Its
    /// film offer begins only where its bookmark shows, never behind an interrupted plan (BEFUNDE Z130, M3).
    @Test func draftBBeginsItsVisitsAndTheOfferAsTodaysPage() throws {
        let book = try AppSource.read("App/Albumist/Views/Drafts/BookSections.swift")
        let code = AppSource.code(try #require(AppSource.body(of: "struct BookSections: View", in: book)))
        let begin = try #require(AppSource.body(of: "private func beginVisit()", in: code))
        #expect(begin.contains("fresh.saw(makePage(for: fresh))"))
        #expect(code.contains("let page = makePage(for: visit)"))
        #expect(!code.contains("makePage()"), "a page made with the old visit")
        #expect(code.contains("case .active where wasInBackground:"))
        #expect(code.contains("let bookmarked = !libraryHint && model.interruptedPlan == nil"))
        #expect(code.contains("if bookmarked {"))
        #expect(code.contains(".modifier(FilmOfferSeen(page: page, shown: bookmarked))"))
        let seen = AppSource.code(try AppSource.read("App/Albumist/Views/Start/FilmOfferSeen.swift"))
        #expect(seen.contains("var shown = true"), "today's page tells what it shows")
        #expect(seen.contains("guard model.isOnScreen, onTop, shown else { return }"))
    }

    /// Without full access a trip's page in draft B offers no album (nothing is made then; the page's one filled button is
    /// "Einstellungen öffnen" of `FullAccessCard`), as no film, and "Nicht jetzt" stays in its menu (M4); draft A's bar has
    /// "Nicht jetzt" then as today's, and its photo no "▶".
    @Test func withoutFullAccessDraftBOffersNoAlbum() throws {
        let page = try AppSource.read("App/Albumist/Views/ProposalViews.swift")
        let album = AppSource.code(try #require(AppSource.body(of: "private func bookAlbum(_ card: ProposalCardText) -> BookAlbumButton?",
                                                                in: page)))
        #expect(album.contains("guard !needsFullAccess else { return nil }"))
        let code = AppSource.code(page)
        #expect(code.contains("plays: StartTravel.plays(proposal.id) && !needsFullAccess"))
        #expect(code.contains("if draft == .b || (draft == .a && !needsFullAccess) {"))
        #expect(code.contains("if draft == .a && StartTravel.plays(proposal.id) && !needsFullAccess {"))
        let trip = AppSource.code(try AppSource.read("App/Albumist/Views/Drafts/BookTrip.swift"))
        #expect(trip.components(separatedBy: "var album: BookAlbumButton?").count == 3)
        #expect(!trip.contains("album.button("), "an album button that is always there")
    }
}
