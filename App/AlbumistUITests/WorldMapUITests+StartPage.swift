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
        // The first film ends the offer: the big trip is the newest from here on and may play none. The film from a trip's
        // own page is `AlbumistLockedUITests.test9`'s part, on the page of the trip that plays (UI run 50941872334).
        guard UITestWait.appears(hero, "start page after the film", timeout: 15) else { return }
        tapOnTheBigTripsName(filmButton: play)
    }

    /// A tap on the big trip's name opens the trip: the words lie over the photo, which is its button, and let the touch
    /// through (E30-137: a trip without a film has no other). XCTest's own tap would go to the middle of the photo.
    private func tapOnTheBigTripsName(filmButton: XCUIElement) {
        let photo = page("startPage.hero.open")
        guard photo.exists else {
            XCTFail("The big trip's photo is no button (startPage.hero.open)")
            return
        }
        // The name stands right over the film's button, or over the arrow at the same height: 14 pt between them, and half of the
        // name's line (A204). Without a film the photo's lower edge tells it: the sheet lies 32 pt over it, the arrow 24 pt over the
        // sheet and is 50 pt high.
        let name: CGFloat = 14 + 32
        let top = filmButton.exists ? photo.frame.maxY - filmButton.frame.minY : 32 + 24 + 50
        photo.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 1)).withOffset(CGVector(dx: 60, dy: -(top + name))).tap()
        guard UITestWait.appears(page("proposal.tripLine"), "the trip's page after a tap on its name on the photo", timeout: 15) else { return }
        shot("s3-start-hero-opened")
        app.navigationBars.firstMatch.buttons.element(boundBy: 0).tap()
        UITestWait.appears(page("startPage.hero"), "start page after the big trip's page", timeout: 15)
    }
}
