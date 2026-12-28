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

    /// The photo story closed with its ✕, or by itself after its last photo when it has only a few: each stays 3.5 s, and a tap on a ✕ that
    /// goes at that moment is no finding. In the simulator Vision gives every picture the same print (Z543), so photos of one moment count as
    /// the same and only the best is shown: of the sixteen of Kyoto one was left when the prints came in time, all of them when they came late
    /// (Mac run 52184928583, Z627).
    func closeTheStory() {
        let photo = page("worldmap.story.photo"), close = page("worldmap.story.close")
        let value = photo.exists ? photo.value as? String ?? "" : ""
        shot("w3-story")
        let photos = value.split(separator: " ").last.flatMap { Int($0) }
        print("UI_FACT photo story: '\(value)'")
        if let photos, photos <= 4 {
            UITestWait.disappears(close, "the story of \(photos) photo(s) closed after its last one", timeout: Double(photos) * 3.5 + 15)
        } else {
            tap(close, "close photo story")
        }
    }
}
