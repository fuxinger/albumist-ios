import XCTest

/// The question after the first analysis (A154, Fuchs 16.12.2026: „gleich am Anfang bei der Analyse … das zu Hause
/// vorschlagen und abfragen ob das zuhause stimmt … Mit dem Hinweis das es in den Einstellungen eingetragen werden
/// kann.“) on the analysed demo library, whose home is München: the card at the top of the start page names the home
/// and since when, "Später" hides it, "Stimmt" sets the home in "Dein Zuhause". Only in this test's launches
/// (`-AlbumistUITestHomeQuestion`): every other test's start page stays as it was. Screenshots light, dark and at the
/// largest text (stage B). When it asks and what each answer stores: `HomeQuestionTests` (Linux).
extension WorldMapUITests {
    static let asksHomeQuestion = ["-AlbumistUITestHomeQuestion"]

    func testHomeQuestionAfterTheFirstAnalysis() {
        continueAfterFailure = true
        prepareLibrary(Self.asksHomeQuestion)
        guard homeQuestionCard("light") != nil else { return }
        shot("hq1-light")

        // Dark: "Später" hides it (in UI runs it comes back at the next launch, `HomeQuestionStore.forgetForUITests`).
        launch(looks: Self.asksHomeQuestion + ["-AlbumistUITestDark"])
        if let card = homeQuestionCard("dark") {
            shot("hq2-dark")
            if tap(page("homeQuestion.later"), "home question later") {
                UITestWait.disappears(card, "home question hidden by Später", timeout: 10)
            }
        }

        // At the largest text "Stimmt" and "Ändern" stand one above the other; "Stimmt" sets the home.
        launch(looks: Self.asksHomeQuestion + ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        guard let card = homeQuestionCard("largest") else { return }
        shot("hq3-largest")
        guard tap(page("homeQuestion.confirm"), "home question Stimmt") else { return }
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
