import XCTest

/// The big trip on the start page "Reisen" (draft 1 of A95 with the film offer A92, Fuchs 4.12.2026): "Film abspielen"
/// plays the trip over the whole screen as the map does, and closing the film brings the start page back. Which trip
/// it is and when the offer ends are `TravelHero` and `FilmOffer` on Linux (`FilmOfferTests`), the app's calls
/// `StartPageSourceTests`; this taps the button and looks at the screen it opens.
extension WorldMapUITests {
    func startPageFilm() {
        let hero = page("startPage.hero")
        guard hero.waitUntilExists(timeout: 30) else {
            shot("x-missing-start-hero")
            XCTFail("The start page shows no big trip, though the analysed demo library has trips")
            return
        }
        // Whether a trip plays is worked out after the page shows (`StartTravel.facts`): the button may come later.
        let play = page("startPage.hero.play")
        guard play.waitUntilExists(timeout: 15) else {
            shot("s1-start-hero")
            print("UI_STEP_MISSING start page film (no trip plays as a film)")
            return
        }
        shot("s1-start-hero")
        guard tap(play, "play the big trip's film") else { return }
        // The film's close button comes with the film over the whole screen; its first photo is the map tests' part.
        guard UITestWait.appears(page("worldmap.film.close"), "film from the start page", timeout: 15) else { return }
        shot("s2-start-film")
        tap(page("worldmap.film.close"), "close the film from the start page")
        UITestWait.appears(hero, "start page after the film", timeout: 15)
        tripPageFilm()
    }

    /// The same trip's own page: its "Film abspielen" plays too (`TripPageFilm`, second check 22.12.2026, M10), and closing
    /// the film leaves the page as it was.
    private func tripPageFilm() {
        guard tap(page("startPage.hero.open"), "open the big trip's page") else { return }
        let play = page("proposal.play")
        guard UITestWait.appears(play, "the trip page's film", timeout: 15), tap(play, "play the film from the trip's page"),
              UITestWait.appears(page("worldmap.film.close"), "film from the trip's page", timeout: 15) else { return }
        shot("s3-trip-page-film")
        tap(page("worldmap.film.close"), "close the film from the trip's page")
        UITestWait.appears(play, "the trip's page after the film", timeout: 15)
        app.navigationBars.firstMatch.buttons.element(boundBy: 0).tap()
        UITestWait.appears(page("startPage.hero"), "start page after the trip's page", timeout: 15)
    }
}
