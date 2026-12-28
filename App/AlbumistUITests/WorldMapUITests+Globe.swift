import XCTest

/// The globe "Weltkugel" (draft 1, „So bauen“, Fuchs 22.12.2026, E30-111). What it draws and how it moves are `EarthTests` and
/// `EarthContentTests` on Linux, its pictures `ScreenImageTests`; this opens it, turns it, plays its story and taps its ways out.
extension WorldMapUITests {
    /// From the start page's tile over the globe to Apple's map.
    @discardableResult
    func openMap(_ tile: XCUIElement, _ look: String) -> Bool {
        guard tap(tile, "open Deine Welt \(look)", timeout: 30), UITestWait.appears(page("world.map"), "globe \(look)", timeout: 30),
              tap(page("world.map"), "map button of the globe \(look)") else { return false }
        return UITestWait.appears(page("worldmap.close"), "map \(look)", timeout: 30)
    }

    func globe(countries card: Int?) {
        guard tap(page("startPage.map"), "open the globe", timeout: 30), UITestWait.appears(page("world.trip"), "globe with its trips", timeout: 30)
        else { return }
        // The first time every visited country gets its colour; "2011 bis heute" is there once the shapes are.
        guard UITestWait.appears(page("world.story"), "the globe's story", timeout: 30) else { return }
        UITestWait.screenAtRest(app, "globe")
        shot("g1-globe", since: Date())
        let words = "\\d+ (Land|Länder) · \\d+ (Reise|Reisen)"
        let line = app.descendants(matching: .any).matching(NSPredicate(format: "label MATCHES %@", words)).firstMatch // text: the number
        let shown = line.waitUntilExists(timeout: 10) ? Self.countries(inText: line.label) : nil
        print("UI_FACT globe countries card \(card.map(String.init) ?? "none") globe \(shown.map(String.init) ?? "none")")
        XCTAssertEqual(shown, card, "The globe says another number of countries than the start page")

        // The story, cut short: the cards come back.
        if tap(page("world.story"), "tell the story"), UITestWait.appears(page("world.skip"), "the story runs", timeout: 10) {
            shot("g2-globe-story", since: Date())
            // On a slow Mac the story may have ended by itself meanwhile.
            if page("world.skip").exists { page("world.skip").tap() }
            UITestWait.disappears(page("world.skip"), "the story is over", timeout: 15)
            UITestWait.appears(page("world.story"), "the globe after its story", timeout: 15)
        }

        // Pulling the row turns the earth to the next trip; pulling the earth itself lets go of it, the way back appears.
        let cards = app.descendants(matching: .any).matching(identifier: "world.trip")
        cards.firstMatch.swipeLeft()
        UITestWait.screenAtRest(app, "the next trip on the globe")
        shot("g3-globe-next", since: Date())
        let sky = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.42))
        sky.press(forDuration: 0.05, thenDragTo: app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.45)))
        UITestWait.screenAtRest(app, "the earth pulled by hand")
        XCTAssertTrue(page("world.close").exists, "Pulling the earth to the right left the globe")
        shot("g4-globe-pulled", since: Date())
        // Two fingers turn it (E30-133); the compass turns it back.
        app.rotate(1.2, withVelocity: 1.5)
        if UITestWait.appears(page("world.compass"), "the compass over the turned globe", timeout: 10) {
            UITestWait.screenAtRest(app, "the turned globe")
            shot("g4b-globe-turned", since: Date())
            tap(page("world.compass"), "turn north up")
            UITestWait.disappears(page("world.compass"), "north is up", timeout: 10)
        }
        app.pinch(withScale: 3, velocity: 3)
        if UITestWait.appears(page("world.whole"), "the way back to the whole earth", timeout: 10) {
            shot("g5-globe-near", since: Date())
            tap(page("world.whole"), "show the whole earth")
            UITestWait.disappears(page("world.whole"), "the whole earth", timeout: 10)
        }

        // After the earth was pulled the row stands at the trip next to its middle, not at the first one.
        if let card = UITestScreens.World.middleCard(app) { unfoldedCard(card) } else { XCTFail("The globe shows no trip's card") }
        XCTAssertTrue(UITestScreens.World.leave(app, timeout: 15), "The globe did not close")
        UITestWait.appears(page("startPage.map"), "start page after the globe", timeout: 15)
    }

    /// A tap on the card unfolds it upwards (E30-133): its places and photos, a photo and back, the way on to the trip's page, which leads
    /// back to the unfolded card, and a pull down folds it up.
    private func unfoldedCard(_ card: XCUIElement) {
        guard tap(card, "the trip's card") else { return }
        // A card at the side comes to the middle first.
        if !page("world.sheet.title").waitUntilExists(timeout: 4) { tap(card, "the trip's card, now in the middle") }
        guard UITestWait.appears(page("world.sheet.title"), "the unfolded card", timeout: 15) else { return }
        UITestWait.screenAtRest(app, "the unfolded card")
        shot("g6-globe-card", since: Date())
        let title = page("world.sheet.title"), window = app.windows.firstMatch.frame
        XCTAssertGreaterThan(title.frame.minY, window.height * 0.4, "The card covers the earth: \(title.frame) of \(window)")
        XCTAssertTrue(page("world.close").isHittable, "The globe's own close button is not in reach over the card")
        // The earth above the card still turns under a finger, and the card stays.
        let earth = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.25))
        earth.press(forDuration: 0.05, thenDragTo: app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.27)))
        UITestWait.screenAtRest(app, "the earth pulled over the card")
        XCTAssertTrue(title.exists, "Pulling the earth folded the card up")

        // Pulled up it fills the screen, then its photos scroll; one opens and goes back to the card.
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9))
            .press(forDuration: 0.05, thenDragTo: app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)))
        UITestWait.screenAtRest(app, "the card over the whole screen")
        shot("g7-globe-card-full", since: Date())
        let photo = app.descendants(matching: .any).matching(identifier: "world.sheet.photos").firstMatch.buttons.firstMatch
        if photo.exists, photo.isHittable {
            photo.tap()
            UITestWait.appears(page("viewer.close"), "a photo over the card", timeout: 10)
            tap(page("viewer.close"), "back from the photo")
            UITestWait.appears(page("world.sheet.title"), "the card after its photo", timeout: 15)
        }

        if page("world.sheet.page").waitUntilExists(timeout: 5), tap(page("world.sheet.page"), "the whole trip") {
            UITestWait.disappears(page("world.close"), "the trip's page over the globe", timeout: 15)
            UITestWait.screenAtRest(app, "the trip's page")
            shot("g8-globe-trip", since: Date())
            app.navigationBars.buttons.firstMatch.tap()
            UITestWait.appears(page("world.sheet.title"), "the card after the trip's page", timeout: 15)
            UITestWait.screenAtRest(app, "the card again")
        }
        let top = title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1))
        top.press(forDuration: 0.05, thenDragTo: app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
        UITestWait.disappears(page("world.sheet.title"), "the card folded up", timeout: 10)
        UITestWait.appears(page("world.trip"), "the row of cards", timeout: 10)
        UITestWait.screenAtRest(app, "the globe after its card")
    }
}
