import XCTest

/// The album that opens and closes a trip's film (A185, Fuchs 23.12.2026: „Top! Mach“, „Passt!“), in a launch of its own: the other tests
/// play the film without it (`UITestSupport.playsTravelBook`), it takes half a minute. "Abspielen" in the trip list opens the album, a tap
/// on it goes through the clouds to the film, and the buttons stay in reach the whole time. What it shows when is `TravelBook…Tests` on Linux.
extension WorldMapUITests {
    func albumFilm() {
        launch(looks: ["-AlbumistUITestTravelBook"])
        if app.tabBars.buttons[UITestScreens.Tabs.german.suggestions].exists { UITestScreens.tabButton(app, UITestScreens.Tabs.german.suggestions).tap() }
        let card = page("startPage.map")
        guard card.waitUntilExists(timeout: 60) else {
            XCTFail("No card Deine Welt (album)")
            return
        }
        UITestScreens.Cards.reach(card, in: app)
        guard openMap(card, "(album)"), UITestWait.appears(page("worldmap.trip"), "trip list (album)", timeout: 15),
              tap(page("worldmap.trip.play"), "play a film with the album") else { return }
        let film = Date(), book = page("worldmap.film.book")
        guard UITestWait.appears(book, "the album", timeout: 15) else { return }
        XCTAssertTrue(page("worldmap.film.close").exists, "The film cannot be closed while the album plays")
        // The cover opens and the first pages turn.
        _ = UITestWait.holds(timeout: 6, interval: 0.5) { false }
        shot("w11-album", since: film)
        guard book.exists, tap(book, "skip the album") else { return }
        // The clouds wait until the map is there, however long this Mac takes for it.
        guard UITestWait.disappears(book, "the album gone after the tap", timeout: 45) else { return }
        shot("w12-film-after-album", since: film)
        tapOffTheSymbol(page("worldmap.film.close"), "close the film after the album")
        UITestWait.appears(page("worldmap.trip"), "trip list after the album", timeout: 15)
    }
}
