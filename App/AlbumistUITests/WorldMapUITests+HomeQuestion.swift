import XCTest

/// The question after the first analysis (A154, Fuchs 16.12.2026: „gleich am Anfang bei der Analyse … das zu Hause
/// vorschlagen und abfragen ob das zuhause stimmt … Mit dem Hinweis das es in den Einstellungen eingetragen werden
/// kann.“) on the analysed demo library, whose home is München: the card at the top of the start page names the home
/// and since when, "Stimmt" sets the home in "Dein Zuhause". Only in this test's launches
/// (`-AlbumistUITestHomeQuestion`): every other test's start page stays as it was. Screenshots light, dark and at the
/// largest text (stage B). When it asks and what each answer stores: `HomeQuestionTests` (Linux).
///
/// "Stimmt" makes the home the user's own choice, and a UI run keeps it on its simulator. So the name sorts this test
/// after `testWorldMapFromTheStartPage`: WorldMapUITests is the last class of its group, and no test after it finds a
/// home it did not expect. A second try on the same simulator finds the home already answered and fails on the
/// missing card, never passes without it.
extension WorldMapUITests {
    static let asksHomeQuestion = ["-AlbumistUITestHomeQuestion"]

    func testWorldMapStartPageAsksForTheHome() {
        continueAfterFailure = true
        prepareLibrary(Self.asksHomeQuestion)
        guard homeQuestionCard("light") != nil else { return }
        shot("hq1-light")

        launch(looks: Self.asksHomeQuestion + ["-AlbumistUITestDark"])
        if homeQuestionCard("dark") != nil { shot("hq2-dark") }

        // At the largest text "Stimmt" and "Ändern" stand one above the other; "Stimmt" sets the home.
        launch(looks: Self.asksHomeQuestion + ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        guard let card = homeQuestionCard("largest") else { return }
        shot("hq3-largest")
        let confirm = page("homeQuestion.confirm")
        // "Stimmt" waits for the day the home holds from (worked out from the photos).
        guard UITestWait.until("home question Stimmt can be tapped", timeout: 30, { confirm.isEnabled }),
              tap(confirm, "home question Stimmt") else { return }
        // The suggestions are made anew for the home (the demo library: moments).
        guard UITestWait.disappears(card, "home question answered", timeout: 60) else { return }
        print("UI_FACT home question: a place question followed \(page("homeQuestion.placeQuestion").exists)")
        homeSetInTheSettings()
    }

    /// The card at the top of the start page with the home's name and the day it holds from (worked out from the
    /// photos), reached on the screen; nil (a failure) without it.
    private func homeQuestionCard(_ look: String) -> XCUIElement? {
        let trips = UITestScreens.Tabs.german.suggestions
        if app.tabBars.buttons[trips].exists { UITestScreens.tabButton(app, trips).tap() }
        let card = page("homeQuestion.home")
        // After the launch the demo library is checked against its fixed results first (`analysedLibrary`).
        guard UITestWait.appears(card, "home question (\(look))", timeout: 90) else { return nil }
        let place = page("homeQuestion.place")
        XCTAssertTrue(place.label.contains("München"), "The home question names \(place.label), not the demo library's home")
        let since = page("homeQuestion.since")
        if UITestWait.appears(since, "home question since when (\(look))", timeout: 30) {
            XCTAssertTrue(since.label.hasPrefix("Seit "), "The day on the home question reads \(since.label)")
        }
        UITestScreens.Cards.reach(card, in: app)
        return card
    }

    /// "Dein Zuhause" in the settings says the home is the user's own choice now, München.
    private func homeSetInTheSettings() {
        guard tap(page("overview.settings"), "settings after the home question") else { return }
        guard tap(page("settings.home"), "Dein Zuhause after the home question") else { return }
        let current = page("home.current")
        guard UITestWait.appears(current, "current home after the home question", timeout: 20) else { return }
        XCTAssertTrue(current.label.contains("Von dir festgelegt") && current.label.contains("München"),
                      "Dein Zuhause after Stimmt reads \(current.label)")
        shot("hq4-settings")
    }
}
