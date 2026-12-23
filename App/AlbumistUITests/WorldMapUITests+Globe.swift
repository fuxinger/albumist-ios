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

        // A card opens its trip, and back.
        if tap(cards.firstMatch, "the trip's card") {
            UITestWait.disappears(page("world.close"), "the trip's page over the globe", timeout: 15)
            UITestWait.screenAtRest(app, "the trip's page")
            shot("g6-globe-trip", since: Date())
            app.navigationBars.buttons.firstMatch.tap()
        }
        XCTAssertTrue(UITestScreens.World.leave(app, timeout: 15), "The globe did not close")
        UITestWait.appears(page("startPage.map"), "start page after the globe", timeout: 15)
    }
}
