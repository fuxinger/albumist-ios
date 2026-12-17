import XCTest

/// The page of the card "✓ Angelegt" in test3 (BEFUNDE Z236; a file of its own for SwiftLint's type body length).
extension FrameUITests {
    /// `test3`, while the banner shows: the card "✓ Angelegt" on the start page still opens its
    /// suggestion's page, which says it is done (`proposal.notCurrent`) and whose "Nicht jetzt"
    /// and main button wait. BEFUNDE Z236 (Fuchs 16.12.2026): it asked "Nicht jetzt" / "Album so
    /// lassen" for the album just made. Test gap closed: no test opened that page after "Anlegen"
    /// on a card. The tap on the card is the next tap elsewhere, which ends the banner (A159
    /// point 20). A card made in a list opens nothing, on purpose; the tap on it ends the banner
    /// there too (second review of A159 D1, C-M2: only the tab change to the history ended it).
    func checkTheMadePage(banner: XCUIElement) {
        let card = app.descendants(matching: .any)["suggestion.card.made"]
        guard card.exists else {
            print("UI_FACT the card made at once is in a list, which opens nothing: a tap on it ends the banner")
            let inList = UITestScreens.SuggestionList.cards(app).containing(UITestScreens.Cards.saying("angelegt")).firstMatch
            guard tap(inList, "the card Angelegt in its list", timeout: 5) else { return }
            UITestWait.disappears(banner, "banner gone after the next tap elsewhere", timeout: 5)
            return
        }
        guard tap(card.buttons["photoCard.body"], "open the page of the card Angelegt", timeout: 5),
              UITestWait.until("page of the made suggestion", timeout: 5, { UITestScreens.SuggestionPage.isShown(app) })
        else { return }
        UITestWait.disappears(banner, "banner gone after the next tap elsewhere", timeout: 5)
        let done = app.element(id: "proposal.notCurrent").waitUntilExists(timeout: 5)
        let create = app.buttons["proposal.create"], notNow = app.buttons["proposal.notNow"]
        let waits = !(create.exists && create.isEnabled) && !(notNow.exists && notNow.isEnabled)
        print(done && waits ? "UI_STEP_OK the made suggestion's page says it is done and asks nothing"
                            : "UI_STEP_MISSING the made suggestion's page says it is done and asks nothing")
        shot("made-page")
        XCTAssertTrue(done, "The page of the card \"Angelegt\" does not say \"schon erledigt\" (proposal.notCurrent)")
        XCTAssertTrue(waits, "The page of the card \"Angelegt\" still asks: main button enabled \(create.exists && create.isEnabled), "
                      + "\"Nicht jetzt\" enabled \(notNow.exists && notNow.isEnabled)")
        app.navigationBars.firstMatch.buttons.element(boundBy: 0).tap()
        _ = UITestWait.holds(timeout: 5) { !UITestScreens.SuggestionPage.isShown(app) }
    }
}
