import XCTest

/// Drafts A „Plakat“ and B „Reisebuch“ behind Fuchs' hidden switch „Entwurf (Test)“ (E30-84, 17.12.2026: „Ja nur Reisen
/// und Reise seiten von beiden“) on the analysed demo library: the start page "Reisen" and a trip's page of each, light,
/// dark and at the largest text (stage B), the screenshots for the PR and beside Fuchs' own look on his iPhone. The draft
/// comes from the launch argument `-AlbumistUITestDesignDraft` (`UITestSupport.designDraft`) and is never stored: every
/// other test sees today's design. Which trips the book shows and how a day's photos are laid out: `DesignDraftTests`
/// (Linux). The name sorts it before `testWorldMapStartPageAsksForTheHome`, which changes the home.
extension WorldMapUITests {
    func testWorldMapDesignDraftsShowTheTrips() {
        continueAfterFailure = true
        for draft in ["a", "b"] {
            let looks = ["-AlbumistUITestDesignDraft", draft]
            if draft == "a" { prepareLibrary(looks) } else { launch(looks: looks) }
            if let start = draftStartPage(draft, "light") {
                shot("dd-\(draft)1-start")
                draftTripPage(draft, from: start, "light")
            }
            launch(looks: looks + ["-AlbumistUITestDark"])
            if let start = draftStartPage(draft, "dark") {
                shot("dd-\(draft)4-dark")
                draftTripPage(draft, from: start, "dark")
            }
            launch(looks: looks + ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
            if let start = draftStartPage(draft, "largest") {
                shot("dd-\(draft)6-largest")
                draftTripPage(draft, from: start, "largest")
            }
        }
    }

    /// The draft's start page "Reisen": draft A's big trip, draft B's first trip of its newest year; nil (a failure)
    /// without it. Draft A shows nothing of the book, draft B its year.
    private func draftStartPage(_ draft: String, _ look: String) -> XCUIElement? {
        let trips = UITestScreens.Tabs.german.suggestions
        if app.tabBars.buttons[trips].exists { UITestScreens.tabButton(app, trips).tap() }
        let mark = page(draft == "a" ? "startPage.hero.open" : "book.card")
        // After the launch the demo library is checked against its fixed results first (`analysedLibrary`).
        guard UITestWait.appears(mark, "draft \(draft) start page (\(look))", timeout: 90) else {
            shot("x-missing-dd-\(draft)-start-\(look)")
            return nil
        }
        if draft == "a" {
            XCTAssertFalse(page("book.year").exists, "Draft A's start page shows draft B's book (\(look))")
        } else {
            XCTAssertTrue(page("book.year").exists, "Draft B's start page has no year (\(look))")
            print("UI_FACT design draft b: film bookmark \(page("book.bookmark.trip").exists), world \(page("book.world").exists)")
        }
        return mark
    }

    /// A trip's page of the draft, opened from the start page: draft A's bar with the film first, draft B's collage with
    /// its days as chapters and its end.
    private func draftTripPage(_ draft: String, from start: XCUIElement, _ look: String) {
        guard tap(start, "open a trip in draft \(draft) (\(look))", timeout: 30) else { return }
        let album = page(draft == "a" ? "proposal.create" : "book.trip.album")
        guard UITestWait.appears(album, "draft \(draft) trip page (\(look))", timeout: 30) else {
            shot("x-missing-dd-\(draft)-trip-\(look)")
            return
        }
        if draft == "a" {
            XCTAssertFalse(page("proposal.notNow").exists, "Draft A's bar still has „Nicht jetzt“ (\(look))")
            print("UI_FACT design draft a: film \(page("proposal.play").exists), album state \(page("proposal.albumState").exists)")
        } else {
            XCTAssertFalse(page("proposal.bar").exists, "Draft B's trip page has today's bar (\(look))")
            print("UI_FACT design draft b: film \(page("book.trip.play").exists)")
        }
        shot("dd-\(draft)\(look == "light" ? 2 : look == "dark" ? 5 : 7)-trip-\(look)")
        guard look != "dark" else { return }
        // Further down: draft A's photos, draft B's first day and the trip's end.
        let day = page(draft == "a" ? "proposalPhotos.photo" : "book.day")
        var swipes = 0
        while swipes < 3 && !(day.exists && day.isHittable) {
            app.swipeUp()
            swipes += 1
        }
        shot("dd-\(draft)3-trip-down-\(look)")
        if draft == "b" {
            let end = page("book.trip.create")
            swipes = 0
            while swipes < 25 && !(end.exists && end.isHittable) {
                app.swipeUp()
                swipes += 1
            }
            XCTAssertTrue(end.exists, "Draft B's trip page has no end with the album (\(look))")
            shot("dd-b3-trip-end-\(look)")
        }
    }
}
