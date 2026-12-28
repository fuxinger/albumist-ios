import XCTest

/// The free films of a locked run (E30-21, E30-28): `test9` in a file of its own (SwiftLint's file length).
///
/// The first film ends the start page's film offer (`FilmOffer`), and without a free film there is none
/// (`FilmGate.mayOffer`). Its trip stays the big trip for the rest of this visit: closing the film leads back to the photo it
/// began from (A204, 24.12.2026, `TravelHero.choose`), and the big trip is never on the shelf "Deine Reisen" as well. In the next
/// visit the big trip is the newest, or one that began on this day of a year, and the trip with the film is on the shelf. So the test
/// plays the trip where it stands (`tripPlay`) and reads the count in Settings › Vollversion. Until A204 the big trip changed at
/// once; the test looked for the trip on the shelf alone and missed it there in the nights from 26.12.2026 on (run 52043578495, Z592).
/// Its helpers stay private: a member of an extension that other files could name would join their UI groups (`ui_groups.py`, uses
/// by name).
extension AlbumistLockedUITests {
    /// One free film left (E30-21): closed at once a film takes nothing; after about ten seconds of playing it takes the
    /// last free film (E30-28 (1)), and that trip plays again for good. Started with none left, its film button shows the lock and
    /// opens the purchase sheet for films. The demo library's trips are no sample trips: they count. The rules:
    /// `FilmBadgeTests`, `FreeFilmsTests`, `FilmWatchClockTests` (Linux); the app's count `PurchasesFilmsTests`; the calls
    /// `FilmGateSourceTests`; the line under the big trip in every state `ScreenImageTests.purchaseScreens`.
    func test9_TheLastFreeFilmCountsAfterTenSecondsOfPlaying() {
        continueAfterFailure = true
        prepareLibrary()
        launchLocked(freeAlbumsLeft: 10, freeFilmsLeft: 1)
        if !UITestOnboarding.fullFlowReachedItsEnd { UITestOnboarding.completeIfNeeded(app, in: "test9") }
        waitForIdleStartPage("locked start page with one free film")
        let play = app.element(id: "startPage.hero.play"), foot = app.element(id: "startPage.hero.freeFilms")
        let close = app.element(id: "worldmap.film.close"), sheet = UITestScreens.Purchase.sheet(app)
        // Whether a trip plays is worked out after the page shows (`StartTravel.facts`): the button may come later.
        guard UITestWait.appears(play, "the big trip's film (locked)", timeout: 30) else { return }
        shot("79-locked-film-one-left")
        XCTAssertTrue(foot.exists && foot.label.contains("noch 1"), "The big trip does not say one free film is left: '\(foot.label)'")
        let title = Self.trip(of: play.label)
        print("UI_FACT locked: the big trip that plays is '\(title)'")
        // Closed at once: nothing taken (when the close came before the ten seconds on this Mac).
        let tapped = Date()
        guard tap(play, "play the big trip's film (locked)"), UITestWait.appears(close, "film (locked)", timeout: 15) else { return }
        tap(close, "close the film at once (locked)")
        let early = Date().timeIntervalSince(tapped) < 8
        print("UI_FACT locked: film closed after \(String(format: "%.1f", Date().timeIntervalSince(tapped))) s")
        if early { expectFreeFilms("noch 1 von 3", "a film closed at once took nothing (locked)") }
        XCTAssertTrue(UITestWait.holds(timeout: 10) { isBigTrip(title) }, "The big trip is another one after its film was closed (A204)")
        // Ten seconds of playing take the last free film (a slow first close took it already: then this film plays free).
        guard let again = tripPlay(title, "the trip's film button after its film (locked)") else { return }
        guard tap(again, "play the trip's film again (locked)"), UITestWait.appears(close, "film again (locked)", timeout: 15) else { return }
        UITestWait.never("the film ends or the purchase sheet comes before its ten seconds", for: 12) { !close.exists || sheet.exists }
        tap(close, "close the film after its ten seconds (locked)")
        expectFreeFilms("noch 0 von 3", "the last free film counted after its ten seconds (locked)")
        // The trip that took it plays again for good, without the purchase sheet.
        if let replay = tripPlay(title, "the film button of the trip that took the free film (locked)") {
            XCTAssertFalse(replay.label.contains("Vollversion"), "The trip that took the free film shows the lock: '\(replay.label)'")
            if tap(replay, "play the trip that took the free film again (locked)"),
               UITestWait.appears(close, "the trip that took the free film plays again (locked)", timeout: 15) {
                UITestWait.never("the purchase sheet for a trip that played free", for: 3) { sheet.exists }
                tap(close, "close the film played again (locked)")
                expectTheTripPagePlaysToo(title: title, close: close, sheet: sheet)
            }
        }
        expectNoFreeFilmLeftOpensThePurchaseSheet(title: title, close: close, sheet: sheet)
    }

    /// `test9` started again with no free film left: the trip's film button shows the lock; a tap opens the purchase sheet, never
    /// the film. The start page offers no film then (`FilmGate.mayOffer`), so the trip is on the shelf.
    private func expectNoFreeFilmLeftOpensThePurchaseSheet(title: String, close: XCUIElement, sheet: XCUIElement) {
        launchLocked(freeAlbumsLeft: 10, freeFilmsLeft: 0)
        waitForIdleStartPage("locked start page with no free film")
        guard let locked = tripPlay(title, "the trip's film button with none left (locked)") else { return }
        shot("79b-locked-film-none-left")
        XCTAssertTrue(locked.label.contains("Vollversion"), "The trip's film button shows no lock with no free film left: '\(locked.label)'")
        guard tap(locked, "play a locked trip's film (locked)") else { return }
        UITestWait.appears(sheet, "purchase sheet for a film (locked)", timeout: 15)
        shot("79c-locked-film-purchase-sheet")
        XCTAssertTrue(anything("Reise-Filme sind abgespielt").exists, "The purchase sheet does not say the free films are played")
        // The sheet opens as high as its content: its last line, that nothing is lost, is on the screen (A162, point 6).
        let last = app.element(id: "unlock.reassurance"), screen = app.windows.firstMatch.frame
        XCTAssertTrue(last.exists && last.frame.maxY < screen.maxY - 8, "The purchase sheet cuts its last line: \(last.frame) on \(screen)")
        UITestScreens.Purchase.expectOffersAndClose(app, "purchase sheet of a film (locked)", price: Self.price)
        UITestWait.never("a film plays after the purchase sheet was closed", for: 3) { close.exists }
        expectTheTripPageAsksToo(title: title, close: close, sheet: sheet)
    }

    /// The own page of the trip that played free: its "Film abspielen" shows no lock and plays (`TripPageFilm`, second check
    /// 22.12.2026, M10); closing the film leaves the page as it was. Back on the start page at the end.
    private func expectTheTripPagePlaysToo(title: String, close: XCUIElement, sheet: XCUIElement) {
        guard let play = openTripPage(title, "the trip that played free") else { return }
        XCTAssertFalse(play.label.contains("Vollversion"), "The page of a trip that played free shows the lock: '\(play.label)'")
        guard tap(play, "play the film from the trip's page (locked)"),
              UITestWait.appears(close, "the film from the trip's page (locked)", timeout: 15) else { return }
        XCTAssertFalse(sheet.exists, "The page of a trip that played free opens the purchase sheet")
        tap(close, "close the film from the trip's page (locked)")
        UITestWait.appears(play, "the trip's page after its film (locked)", timeout: 15)
        app.navigationBars.firstMatch.buttons.element(boundBy: 0).tap()
        let hero = app.element(id: "startPage.hero"), shelf = app.element(id: "startPage.trips")
        UITestWait.until("the start page after the trip's page (locked)", timeout: 15) { hero.exists || shelf.exists }
    }

    /// Opens the page of the trip `title` where it stands: from the big trip's photo, else from its card on the shelf, which lies on
    /// the screen (its "▶" was just tapped). Its "Film abspielen". Nil, and a failure, when the card or the button does not show.
    private func openTripPage(_ title: String, _ what: String) -> XCUIElement? {
        if isBigTrip(title) {
            // The film's photo is back in its place first: while it is on its way a tap opens nothing (`TravelStageFlight.isBusy`).
            UITestWait.disappears(app.element(id: "worldmap.film.close"), "the film before the page of \(what) (locked)", timeout: 15)
            UITestWait.screenAtRest(app, "the start page before the page of \(what) (locked)")
            // The photo is the button, under the words: a point of it above them.
            app.element(id: "startPage.hero.open").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).tap()
            print("UI_STEP_OK open the page of \(what) from the big trip's photo (locked)")
        } else {
            let named = NSPredicate(format: "label BEGINSWITH %@", title) // text: the trip's name picks its card
            let card = app.element(id: "startPage.trips").buttons.matching(identifier: "photoCard.body").matching(named).firstMatch
            guard tap(card, "open the page of \(what) (locked)") else { return nil }
        }
        let play = app.element(id: "proposal.play")
        return UITestWait.appears(play, "the page's film of \(what) (locked)", timeout: 15) ? play : nil
    }

    /// The trip's own page with no free film left: its "Film abspielen" shows the lock and opens the purchase sheet too
    /// (`TripPageFilm`, second check 22.12.2026, M10).
    private func expectTheTripPageAsksToo(title: String, close: XCUIElement, sheet: XCUIElement) {
        guard let play = openTripPage(title, "the trip with none left") else { return }
        shot("79d-locked-trip-page")
        XCTAssertTrue(play.label.contains("Vollversion"), "The trip's page shows no lock with no free film left: '\(play.label)'")
        guard tap(play, "play the locked film from the trip's page (locked)") else { return }
        UITestWait.appears(sheet, "purchase sheet from the trip's page (locked)", timeout: 15)
        UITestScreens.Purchase.expectOffersAndClose(app, "purchase sheet of the trip's page (locked)", price: Self.price)
        UITestWait.never("a film plays from the trip's page after the purchase sheet was closed", for: 3) { close.exists }
    }

    /// The trip's name in the label of its "Film abspielen" or "▶" ("Island, August 2023 als Film abspielen", with the
    /// lock "…, mit der Vollversion").
    private static func trip(of label: String) -> String {
        label.components(separatedBy: " als Film abspielen").first ?? label
    }

    /// The big trip on the start page is `title`, and its photo and its film button are there.
    private func isBigTrip(_ title: String) -> Bool {
        let play = app.element(id: "startPage.hero.play")
        return play.exists && Self.trip(of: play.label) == title && app.element(id: "startPage.hero.open").exists
    }

    /// The film button of the trip `title` where the trip stands: "Film abspielen" of the big trip, else its "▶" on the shelf.
    private func tripPlay(_ title: String, _ what: String) -> XCUIElement? {
        guard isBigTrip(title) else { return shelfPlay(title, what) }
        print("UI_STEP_OK \(what): on the big trip")
        return app.element(id: "startPage.hero.play")
    }

    /// The "▶" of the trip `title` on the shelf "Deine Reisen", on the screen: the page and the shelf make their cards only
    /// once they come near (lazy stacks), and the shelf shows the newest trip first, so the trip may lie a few cards to the
    /// right: the shelf moves one card at a time (`shelfStep`), back again when it went past. Nil, and a failure, when it
    /// does not show within ten steps.
    private func shelfPlay(_ title: String, _ what: String) -> XCUIElement? {
        let shelf = app.element(id: "startPage.trips")
        // Every "▶" has the same identifier; the trip's name in its VoiceOver name picks the one.
        let named = NSPredicate(format: "label BEGINSWITH %@", "\(title) als Film abspielen") // text: the trip's name picks its "▶"
        let button = app.buttons.matching(identifier: "startPage.trip.play").matching(named).firstMatch
        var swipes = 0
        while !shelf.exists && swipes < 6 {
            app.swipeUp(velocity: .slow)
            swipes += 1
        }
        guard shelf.exists else {
            print("UI_STEP_MISSING \(what): no shelf: \(UITestScreens.StartPage.facts(app))")
            XCTFail("Missing: \(what) (no shelf \"Deine Reisen\")")
            return nil
        }
        UITestScreens.Cards.bring(shelf, in: app)
        let screen = app.frame
        for _ in 0..<10 {
            let frame = UITestScreens.Cards.frameIfThere(button)
            if let frame, frame.minX >= screen.minX, frame.maxX <= screen.maxX {
                if button.isHittable {
                    print("UI_STEP_OK \(what)")
                    return button
                }
                UITestScreens.Cards.bring(button, in: app) // across the screen, but under a bar: up or down into reach
                continue
            }
            // Out at the left: one card back; out at the right, or not made yet: one card on.
            shelfStep(shelf, on: !(frame.map { $0.minX < screen.minX } ?? false))
        }
        print("UI_STEP_MISSING \(what): \(UITestScreens.StartPage.facts(app))")
        XCTFail("Missing: \(what)")
        return nil
    }

    /// One card along the shelf: a slow drag over 60 % of the screen's width, held at its end, so the shelf (it snaps to
    /// its cards, each about 72 % wide) comes to rest one card on; a quick swipe may fling it past several. In the middle
    /// of what the bars leave of the shelf: a finger on the navigation bar moves nothing (UI run 50941872334, y 121).
    private func shelfStep(_ shelf: XCUIElement, on: Bool) {
        let screen = app.frame, band = UITestScreens.Cards.visibleBand(app)
        guard let frame = UITestScreens.Cards.frameIfThere(shelf),
              let y = ReachPlan.tapPoint(for: frame, top: band.top, bottom: band.bottom, left: screen.minX, right: screen.maxX)?.y
        else { return }
        let origin = app.coordinate(withNormalizedOffset: .zero), width = screen.width
        let start = origin.withOffset(CGVector(dx: width * (on ? 0.75 : 0.15), dy: y))
        start.press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: width * (on ? 0.15 : 0.75), dy: y)),
                    withVelocity: .slow, thenHoldForDuration: 0.3)
    }

    /// Settings › Vollversion says `text` about the films ("noch 1 von 3"), within ten seconds; then back to the start page.
    private func expectFreeFilms(_ text: String, _ what: String) {
        // The gear has only its VoiceOver name: an identifier would change the app and run every UI group again.
        guard tap(app.buttons["Einstellungen"], "settings for the free films (locked)") else { return } // text: the gear's only name
        let list = app.collectionViews.firstMatch
        _ = UITestWait.holds(timeout: 10) { app.navigationBars["Einstellungen"].exists && list.exists } // text: the sheet's title
        let row = app.element(id: "settings.freeFilms")
        var swipes = 0
        while !(row.exists && row.isHittable) && swipes < 8 {
            (list.exists ? list : app).swipeUp()
            swipes += 1
        }
        var said = ""
        let says = UITestWait.holds(timeout: 10) {
            said = row.exists ? "\(row.label) \(row.value as? String ?? "")" : "no row"
            return said.contains(text) || (row.exists && anything(text).exists)
        }
        print(says ? "UI_STEP_OK \(what)" : "UI_STEP_MISSING \(what): '\(said)'")
        XCTAssertTrue(says, "Settings › Vollversion does not say '\(text)' for the films: '\(said)'")
        tap(button("Fertig"), "close settings after the free films (locked)")
    }
}
