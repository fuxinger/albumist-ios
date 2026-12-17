import XCTest

/// The question after the first analysis (A154, Fuchs 16.12.2026: „gleich am Anfang bei der Analyse … das zu Hause
/// vorschlagen und abfragen ob das zuhause stimmt … Mit dem Hinweis das es in den Einstellungen eingetragen werden
/// kann.“) on the analysed demo library, whose home is München: the card at the top of the start page names the home
/// and since when, the year turns on the card (Fuchs 17.12.2026: „Seit September 2023 aber man kann die Jahre direkt dort
/// scrollen“), "Stimmt" sets the home in "Dein Zuhause". Only in this test's launches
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
        guard let light = homeQuestionCard("light") else { return }
        intoViewBesideTheWheel(light)
        shot("hq1-light")
        turnTheYear()

        launch(looks: Self.asksHomeQuestion + ["-AlbumistUITestDark"])
        if let dark = homeQuestionCard("dark") {
            intoViewBesideTheWheel(dark)
            shot("hq2-dark")
        }

        // At the largest text the card is taller than the screen: its start, then its end, where "Stimmt" and "Ändern"
        // stand one above the other (UI run 49920496536 showed only the end); "Stimmt" sets the home.
        launch(looks: Self.asksHomeQuestion + ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        guard let card = homeQuestionCard("largest") else { return }
        shot("hq3-largest")
        let confirm = page("homeQuestion.confirm")
        intoViewBesideTheWheel(confirm)
        shot("hq3-largest-end")
        // "Stimmt" waits for the day the home holds from (worked out from the photos).
        guard UITestWait.until("home question Stimmt can be tapped", timeout: 30, { confirm.isEnabled }),
              tap(confirm, "home question Stimmt") else { return }
        // The suggestions are made anew for the home (the demo library: moments).
        guard UITestWait.disappears(card, "home question answered", timeout: 60) else { return }
        print("UI_FACT home question: a place question followed \(page("homeQuestion.placeQuestion").exists)")
        homeSetInTheSettings()
    }

    /// The card at the top of the start page with the home's name and the year on its wheel (worked out from the
    /// photos); nil (a failure) without it.
    private func homeQuestionCard(_ look: String) -> XCUIElement? {
        let trips = UITestScreens.Tabs.german.suggestions
        if app.tabBars.buttons[trips].exists { UITestScreens.tabButton(app, trips).tap() }
        let card = page("homeQuestion.home")
        // After the launch the demo library is checked against its fixed results first (`analysedLibrary`).
        guard UITestWait.appears(card, "home question (\(look))", timeout: 90) else { return nil }
        let place = page("homeQuestion.place")
        // The town alone (Fuchs 17.12.2026: „Nur München obwohl es München und Umgebung ist“).
        XCTAssertEqual(place.label, "München", "The home question names \(place.label), not the demo library's home")
        let since = page("homeQuestion.since")
        if UITestWait.appears(since, "home question since when (\(look))", timeout: 30) {
            let year = since.pickerWheels.firstMatch.value as? String ?? ""
            XCTAssertTrue(year.count == 4 && Int(year) != nil, "The year on the home question's wheel reads \(year)")
        }
        return card
    }

    /// `element` between the bars by drags beside the card, not by swipes through the screen's middle: a swipe that
    /// starts on the wheel turns the year instead of moving the page. At most four drags.
    private func intoViewBesideTheWheel(_ element: XCUIElement) {
        for drag in 0..<4 {
            guard let frame = UITestScreens.Cards.frameIfThere(element) else { return }
            let band = UITestScreens.Cards.visibleBand(app)
            if frame.minY >= band.top && frame.maxY <= band.bottom {
                if drag > 0 { print("UI_FACT home question: \(element.identifier) in view after \(drag) drags beside the card") }
                return
            }
            let (from, to): (CGFloat, CGFloat) = frame.maxY > band.bottom ? (0.72, 0.32) : (0.32, 0.72)
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: from))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: to)))
        }
    }

    /// The year turns on the card itself (Fuchs 17.12.2026: „man kann die Jahre direkt dort scrollen“): one year back,
    /// once the answers can be given, and the wheel says it. Not answered: the next launch begins the question afresh.
    private func turnTheYear() {
        let confirm = page("homeQuestion.confirm")
        guard UITestWait.until("home question answers can be given", timeout: 30, { confirm.isEnabled }) else { return }
        let wheel = page("homeQuestion.since").pickerWheels.firstMatch
        guard let shown = wheel.value as? String, let year = Int(shown) else {
            XCTFail("The home question's wheel shows no year: \(String(describing: wheel.value))")
            return
        }
        wheel.adjust(toPickerWheelValue: String(year - 1))
        XCTAssertEqual(wheel.value as? String, String(year - 1), "The home question's year did not turn")
        print("UI_FACT home question: the year turned from \(year) to \(year - 1)")
    }

    /// "Dein Zuhause" in the settings says the home is the user's own choice now, München. At the largest text the row
    /// lies below the screen and the list has not made it yet (UI run 49920496536: only "Mediathek" showed, "Missing:
    /// Dein Zuhause after the home question"): the list is swiped up until the row is there, as for the free films
    /// (`AlbumistLockedUITests+Films`); `tap` then brings it where a tap lands.
    private func homeSetInTheSettings() {
        guard tap(page("overview.settings"), "settings after the home question") else { return }
        let list = app.collectionViews.firstMatch
        _ = UITestWait.holds(timeout: 10) { list.exists }
        let row = page("settings.home")
        var swipes = 0
        while !row.waitUntilExists(timeout: swipes == 0 ? 5 : 1) && swipes < 8 {
            (list.exists ? list : app).swipeUp(velocity: .slow)
            swipes += 1
        }
        print("UI_FACT home question: Dein Zuhause after \(swipes) swipes in the settings")
        guard tap(row, "Dein Zuhause after the home question") else { return }
        let current = page("home.current")
        guard UITestWait.appears(current, "current home after the home question", timeout: 20) else { return }
        XCTAssertTrue(current.label.contains("Von dir festgelegt") && current.label.contains("München"),
                      "Dein Zuhause after Stimmt reads \(current.label)")
        shot("hq4-settings")
    }
}
