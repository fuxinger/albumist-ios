import XCTest

/// The page of the card "Angelegt" in test3 (BEFUNDE Z236; a file of its own for SwiftLint's type body length).
extension FrameUITests {
    /// `test3`, second round: a trip's card on the start page has no button for its album (Entwurf A „Plakat“, E30-100);
    /// a long press makes it at once, with the same banner. The trip's words once the banner shows. A trip that is looked
    /// at first opens its page or its preview, which is closed again, and the next one is tried (at most two); without one
    /// (nil) the list makes its album once more (`makeAgain`), which is said.
    func makeOnTheStartPage(banner: XCUIElement) -> String? {
        if UITestScreens.SuggestionList.cards(app).firstMatch.exists {
            app.navigationBars.firstMatch.buttons.element(boundBy: 0).tap()
        }
        let cards = UITestScreens.Cards.cards(app, action: "create")
        _ = cards.firstMatch.waitUntilExists(timeout: 10)
        let preview = app.buttons["plan.apply"]
        for attempt in 0..<2 {
            let body = cards.element(boundBy: attempt).buttons["photoCard.body"]
            guard body.exists else { break }
            UITestScreens.Cards.reach(body, in: app)
            let name = body.label
            pressLongOnScreen(body, frame: body.frame, "trip '\(name)' for Anlegen")
            let make = menuItem("suggestionMenu.action", "Anlegen")
            guard UITestWait.appears(make, "the trip's menu with \"Anlegen\"", timeout: 5) else { return nil }
            shot("trip-menu")
            guard tap(make, "Anlegen in the menu of '\(name)'", timeout: 5) else { return nil }
            _ = UITestWait.holds(timeout: 30) {
                banner.exists || UITestScreens.SuggestionPage.isShown(app) || preview.exists || app.alerts.firstMatch.exists
            }
            if banner.exists {
                print("UI_STEP_OK a trip of the start page made by its long press")
                return name
            }
            if app.alerts.firstMatch.exists {
                print("UI_FACT long press: a message instead of the banner: \(app.alerts.firstMatch.label)")
                app.alerts.firstMatch.buttons.firstMatch.tap()
            }
            if preview.exists || UITestScreens.SuggestionPage.isShown(app) {
                print("UI_FACT long press: '\(name)' opened \(preview.exists ? "its preview" : "its page") instead (it is looked at first)")
                app.navigationBars.firstMatch.buttons.element(boundBy: 0).tap()
                _ = UITestWait.holds(timeout: 5) { !preview.exists && !UITestScreens.SuggestionPage.isShown(app) }
            }
        }
        print("UI_FACT long press: no trip of the start page was made at once, the list makes its album once more")
        return nil
    }

    /// `test3`, while the banner shows: the trip's card "Angelegt" on the start page still opens its
    /// page, a trip to look at: its button "Album ansehen" leads to the album (Entwurf A, E30-100),
    /// it does not call itself "schon erledigt" (`proposal.notCurrent`), and "Nicht jetzt" in its
    /// menu waits. BEFUNDE Z236 (Fuchs 16.12.2026): the page asked "Nicht jetzt" / "Album so lassen"
    /// for the album just made. Test gap closed: no test opened that page after "Anlegen" on a card.
    /// The tap on the card is the next tap elsewhere, which ends the banner (A159 point 20). A card
    /// made in a list opens nothing, on purpose; the tap on it ends the banner there too (second
    /// review of A159 D1, C-M2: only the tab change to the history ended it).
    /// `trip`: the words of the trip just made (`makeOnTheStartPage`). Its own card is opened, not any card "Angelegt": a
    /// test before this one that stopped half way leaves its albums, and their cards say so too (full run 52313033906,
    /// 28.12.2026: test1c stopped after its plan, and this test failed over two cards of that name).
    func checkTheMadePage(of trip: String?, banner: XCUIElement) {
        guard let trip else {
            print("UI_FACT the card made at once is in a list, which opens nothing: a tap on it ends the banner")
            let inList = UITestScreens.SuggestionList.cards(app).containing(UITestScreens.Cards.saying("angelegt")).firstMatch
            guard tap(inList, "the card Angelegt in its list", timeout: 5) else { return }
            UITestWait.disappears(banner, "banner gone after the next tap elsewhere", timeout: 5)
            return
        }
        // "Kyoto, Oktober 2024" of "Kyoto, Oktober 2024, 6 Tage · 16 Fotos": its counts may change once its map is made.
        let title = trip.components(separatedBy: ", ").dropLast().joined(separator: ", ")
        let card = app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@", "suggestion.card.made"))
            .containing(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch // text: the trip's own name tells its card
        guard tap(card.buttons["photoCard.body"], "open the page of the card Angelegt", timeout: 5),
              UITestWait.until("page of the made suggestion", timeout: 5, { UITestScreens.SuggestionPage.isShown(app) })
        else { return }
        UITestWait.disappears(banner, "banner gone after the next tap elsewhere", timeout: 5)
        let album = app.buttons["proposal.create"]
        let opens = UITestWait.holds(timeout: 5) { album.exists && album.isEnabled && album.label.contains("Album ansehen") }
        let done = app.element(id: "proposal.notCurrent").exists
        print(opens && !done ? "UI_STEP_OK the made trip's page opens its album and asks nothing"
                             : "UI_STEP_MISSING the made trip's page opens its album and asks nothing")
        shot("made-page")
        XCTAssertTrue(opens, "The page of the trip \"Angelegt\" does not offer \"Album ansehen\" "
                      + "('\(album.exists ? album.label : "no button")', enabled \(album.exists && album.isEnabled))")
        XCTAssertFalse(done, "The page of the trip \"Angelegt\" calls it \"schon erledigt\" (proposal.notCurrent)")
        // Its album is its own: no button to say it does not fit, dead or alive (Z235).
        XCTAssertFalse(app.buttons["proposal.albumDoesNotFit"].exists, "The page of the trip \"Angelegt\" has a button \"passt nicht\"")
        let more = UITestScreens.SuggestionPage.moreActions(app)
        if tap(more, "the menu of the made trip", timeout: 5) {
            let notNow = menuItem("proposal.more.notNow", "Nicht jetzt")
            let waits = !UITestWait.holds(timeout: 2) { notNow.exists && notNow.isEnabled }
            print(waits ? "UI_STEP_OK Nicht jetzt waits for the made trip" : "UI_STEP_MISSING Nicht jetzt waits for the made trip")
            XCTAssertTrue(waits, "The menu of the trip \"Angelegt\" still offers \"Nicht jetzt\"")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5)).tap()
            _ = UITestWait.holds(timeout: 3) { !notNow.exists }
        }
        app.navigationBars.firstMatch.buttons.element(boundBy: 0).tap()
        _ = UITestWait.holds(timeout: 5) { !UITestScreens.SuggestionPage.isShown(app) }
    }
}
