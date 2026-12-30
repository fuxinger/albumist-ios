import XCTest

/// "„Album“ passt nicht" on a suggestion's page (BEFUNDE Z235; a file of its own for SwiftLint's type body length).
extension FrameUITests {
    /// Fuchs' iPhone, 16.12.2026: "passt nicht lässt sich nicht klicken". Test gap closed: no test tapped the button.
    /// An album of the user's with six of Kyoto's sixteen photos makes the trip say "10 Fotos ergänzen" and offer
    /// "„…“ passt nicht". A finger's tap asks, the answer takes the album away from the trip, and the trip offers an album
    /// of its own. The page of a trip that is made has no such button: `checkTheMadePage` (test3).
    func test5_AnAlbumThatDoesNotFitIsTakenAway() {
        continueAfterFailure = true
        prepare("FrameUITests.test5")
        guard makeAnAlbumOfKyoto() else {
            XCTFail("No album with six photos of the trip to Kyoto")
            return
        }
        defer {
            leaveKyoto()
            let back = UITestScreens.Albums.takeBackNewestPlans(app, limit: 1, "test5")
            XCTAssertEqual(back, 1, "The history did not take back the test's album")
        }
        guard openKyoto() else { return }
        // The new album is matched right after it was made: the open page shows it as soon as that is done.
        let button = app.buttons["proposal.albumDoesNotFit"]
        guard UITestWait.appears(button, "the button passt nicht", timeout: 30) else {
            shot("x-no-does-not-fit")
            return
        }
        // Above the page's own bar at the bottom, where a finger reaches it.
        let bar = UITestScreens.SuggestionPage.bar(app)
        var swipes = 0
        while bar.exists, button.frame.maxY > bar.frame.minY, swipes < 3 {
            app.swipeUp(velocity: .slow)
            swipes += 1
        }
        shot("does-not-fit")
        print("UI_FACT passt nicht: '\(button.label)' at \(button.frame), enabled \(button.isEnabled), hittable \(button.isHittable)")
        let main = app.buttons["proposal.create"]
        let before = main.exists ? main.label : ""
        button.tap()
        let answer = app.buttons["Nicht mehr für diesen Vorschlag anbieten"] // text: a system dialog's button
        let asked = UITestWait.holds(timeout: 5) { answer.exists }
        print(asked ? "UI_STEP_OK passt nicht asks" : "UI_STEP_MISSING passt nicht asks")
        shot("does-not-fit-question")
        XCTAssertTrue(asked, "A tap on \"passt nicht\" asks nothing (BEFUNDE Z235)")
        guard asked else { return }
        answer.tap()
        // The suggestion is matched again: no album of the user's fits it any more.
        guard UITestWait.disappears(button, "passt nicht gone after its answer", timeout: 20) else { return }
        let after = main.exists ? main.label : ""
        print("UI_FACT the main button before '\(before)', after '\(after)'")
        XCTAssertNotEqual(before, after, "The trip still goes to the album that does not fit")
        shot("does-not-fit-gone")
    }

    private static let kyotoAlbum = "Herbstlaub"

    /// The user's album: six photos of October 2024, which are all of Kyoto's (`DemoLibraryPlan`). Where the trip was made
    /// by a test before, its photos are sorted: that plan is taken back first.
    private func makeAnAlbumOfKyoto() -> Bool {
        let title = Self.kyotoAlbum
        func planned() -> Bool {
            guard tap(tabButton("Unsortiert"), "unsorted photos for \(title)") else { return false }
            return UITestScreens.Unsorted.planNewAlbum(app, titled: title, month: ["Okt", "2024"], count: 6, "album of Kyoto")
        }
        if !planned() {
            prepare("FrameUITests.test5 again")
            UITestScreens.Albums.takeBackNewestPlans(app, limit: 3, "test5 before")
            guard planned() else { return false }
        }
        // Made: the result page with its way to all changes, as every other test waits for it. "receipt.undo" is on the page behind that
        // way: the album was there after 5 s and the test looked for that button for 300 s (night run 52043578495, Z592).
        guard tap(app.buttons["plan.apply"], "apply \(title)", timeout: 30),
              UITestWait.appears(app.buttons["result.receipt"], "\(title) made", timeout: 300) else { return false }
        return leaveTheSheetOfTheNewAlbum() && tap(tabButton("Reisen"), "the trips after \(title)")
    }

    /// The result of an album named by hand is a page of the sheet "Fotos hinzufügen" (`AddToAlbumSheet`), which lies over the tabs: back to
    /// the sheet's first page, then its ✕. The test tapped the tab under the sheet, which said nothing, and looked for Kyoto on the result
    /// (Mac run 52184928583, Z592).
    private func leaveTheSheetOfTheNewAlbum() -> Bool {
        UITestScreens.back(app)
        let close = app.navigationBars.buttons["Schließen"].firstMatch // text: the sheet's round ✕ has no identifier
        return tap(close, "close the sheet of the new album") && UITestWait.disappears(close, "the sheet of the new album closed", timeout: 10)
    }

    /// Back from the trip's page: it hides the tabs (`ProposalViews`), and the way to the history starts at one. Every step of the test was
    /// green on the Mac, only its album stayed behind because the tab "Alben" was not there (Mac run 52215827790, Z592).
    private func leaveKyoto() {
        guard UITestScreens.SuggestionPage.isShown(app) else { return }
        UITestScreens.back(app)
        UITestWait.until("back from Kyoto", timeout: 10) { !UITestScreens.SuggestionPage.isShown(app) }
    }

    /// The page of the trip to Kyoto, from "Deine Reisen": its card is called like the album that holds six of its photos and nothing else
    /// (`TripName`, E30-167), so the test found no "Kyoto" (UI run 52461335295, Z761).
    private func openKyoto() -> Bool {
        guard UITestScreens.StartPage.openList(app, area: "trips", "open trips for passt nicht", timeout: 10),
              let card = UITestScreens.SuggestionList.card(app, containing: Self.kyotoAlbum) else {
            print("UI_STEP_MISSING the trip to Kyoto in the list")
            shot("x-no-kyoto")
            XCTFail("\"Deine Reisen\" has no trip called like its album \(Self.kyotoAlbum)")
            return false
        }
        return UITestScreens.Cards.open(card, in: app, "open Kyoto")
            && UITestWait.until("page of Kyoto", timeout: 10, { UITestScreens.SuggestionPage.isShown(app) })
    }
}
