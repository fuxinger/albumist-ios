import XCTest
import UIKit

/// The locked path of the one-time purchase, end to end (on the demo library, created first
/// when the test runs alone). The app starts with `-AlbumistUITestLocked`.
///
/// - test8, no free album left: "Anlegen" on a card opens the purchase sheet instead of making
///   the album (design E6 "Freie Alben verbraucht"); closed, the suggestion is still open.
///
///   Then, on the same start, a plan of an area's list: the unlock card stands in reach
///   without scrolling, and "Freischalten …" opens the purchase sheet.
/// - test9, one free film left (E30-21, E30-28 (1)): a film closed at once takes nothing, one that
///   played ten seconds takes the last free film; then a trip that never played shows the lock
///   and opens the purchase sheet, the one that played plays again.
///
/// test7 (one free album left: the unlock card instead of "Jetzt anlegen", "Die ersten 1 jetzt
/// kostenlos anlegen" shrinks the plan, no free album left afterwards) ran here until 29.11.2026;
/// its logic is checked without a simulator now (rebuild stage S6): AlbumistTests
/// AppModelPurchaseTests and on Linux LockedPlanSourceTests and PurchaseRulesTests; what only
/// the screen shows went into test8.
///
/// The sheet is opened and closed, nothing is bought (no App Store account on the CI
/// simulator); buying, restoring, Ask to Buy, failures and refunds are tested with StoreKit in
/// PurchaseStoreKitTests.
@MainActor
final class AlbumistLockedUITests: XCTestCase {
    var app = XCUIApplication()

    func button(_ text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    func anything(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    @discardableResult
    func tap(_ element: XCUIElement, _ step: String, timeout: TimeInterval = 15) -> Bool {
        guard element.waitUntilExists(timeout: timeout) else {
            print("UI_STEP_MISSING \(step)")
            XCTFail("Missing: \(step)")
            return false
        }
        var swipes = 0
        while !element.isHittable && swipes < 8 {
            app.swipeUp()
            swipes += 1
        }
        element.tap()
        print("UI_STEP_OK \(step)")
        return true
    }

    /// What is on screen, as base64 chunks in the log (artifacts are not reachable everywhere).
    func shot(_ name: String) {
        let image = XCUIScreen.main.screenshot().image
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.5
        let small = UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
        guard let data = small.jpegData(compressionQuality: 0.55) else { return }
        let text = data.base64EncodedString()
        let size = 4000
        let total = (text.count + size - 1) / size
        var index = 0
        var start = text.startIndex
        while start < text.endIndex {
            let end = text.index(start, offsetBy: size, limitedBy: text.endIndex) ?? text.endIndex
            print("PREVIEW_JPEG ui-\(name) \(index + 1)/\(total) \(text[start..<end])")
            start = end
            index += 1
        }
    }

    /// The start page offers a preview of several suggestions: "Dein Startpaket" (while nothing
    /// is made and enough free albums are left) or "Alle N" of an area, whose list ticks.
    private func offersSeveral() -> Bool {
        UITestScreens.StartPage.starterSet(app).exists
            || app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "startPage.all.")).firstMatch.exists
    }

    /// The price the purchase sheet shows in these runs (`-AlbumistUITestPrice`, U-06), written as
    /// StoreKit writes a German price: a no-break space before the euro sign. An example, not
    /// the App Store's price (that one comes from App Store Connect; screenshots are no proof of it).
    static let price = "4,99\u{00A0}€"

    /// Starts the locked app with `free` free albums left, and `films` free films (all three without).
    private func launchLocked(freeAlbumsLeft free: Int, freeFilmsLeft films: Int? = nil) {
        app.launchArguments = ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE", "-AlbumistUITestUnlocked",
                               "-AlbumistUITestLocked", "-AlbumistUITestFreeAlbumsLeft", "\(free)",
                               "-AlbumistUITestPrice", Self.price] + (films.map { ["-AlbumistUITestFreeFilmsLeft", "\($0)"] } ?? [])
            + UITestStalls.arguments(besides: [])
        UITestAppEnd.launch(app)
    }

    /// Takes back the newest plans in "Verlauf und Rückgängig" (in the tab "Alben" since 5C, at
    /// most `limit`), so their suggestions are open again. Returns how many were taken back; the
    /// start page shows again afterwards.
    private func takeBackNewestPlans(limit: Int) -> Int {
        UITestScreens.Albums.takeBackNewestPlans(app, limit: limit, "locked")
    }

    /// Ends the app and starts it again with the same arguments, then waits for the start page.
    private func relaunch() {
        UITestAppEnd.launch(app)  // ends it first
        waitForIdleStartPage("locked start page after relaunch")
    }

    /// The start page with nothing running (its line about the analysis, no "Pause").
    @discardableResult
    private func waitForIdleStartPage(_ step: String) -> Bool {
        let idle = UITestWait.holds(timeout: 120) { UITestScreens.Analysis.isIdle(app) }
        print(idle ? "UI_STEP_OK \(step)" : "UI_STEP_MISSING \(step)")
        return idle
    }

    private func back() {
        let bar = app.navigationBars.firstMatch
        if bar.buttons.firstMatch.exists { bar.buttons.element(boundBy: 0).tap() }
    }

    /// CI runs groups of UI tests on separate simulators: when this test runs without the flow
    /// before it, the demo library is created and analysed first (fast start, no onboarding).
    private func prepareLibrary() {
        // The stall file also gives the Mac the app's process id to end it by (`UITestAppEnd`).
        // The analysed library (rebuild stage S4): the locked path does not test the analysis.
        app.launchArguments = ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE", "-AlbumistUITestUnlocked", "-AlbumistUITestFastStart",
                               UITestOnboarding.analysedLibrary] + UITestStalls.arguments(besides: [])
        // Through the helper: the app of the test before is ended by its process id first.
        UITestAppEnd.launch(app)
        let deadline = Date().addingTimeInterval(900)
        var streak = 0
        while Date() < deadline && streak < 3 {
            let ready = UITestScreens.Analysis.isIdle(app)
                && !anything("Beispielfotos werden angelegt").exists && !button("Beispiel-Mediathek anlegen").exists
            streak = ready ? streak + 1 : 0
            // pacing: the poll's interval, kept: "three checks in a row" means the library stayed
            // ready for about four seconds (not only between two batches of the analysis).
            sleep(2)
        }
        print(streak >= 3 ? "UI_STEP_OK prepared (locked)" : "UI_STEP_MISSING prepared (locked)")
        // The next launch (UITestAppEnd.launch) ends this app first.
        app = XCUIApplication()
    }

    /// The card after `skipped` others whose action is "Anlegen": on the start page
    /// (`suggestion.card.create`), else in an area's list (`suggestion.row` whose button says
    /// „Name“ anlegen; once open, the next tries stay in it, as in `FrameUITests`). Nil when
    /// neither has one.
    private func cardThatCreates(skipping skipped: Int) -> XCUIElement? {
        let inList = UITestScreens.SuggestionList.cards(app).containing(UITestScreens.Cards.saying("anlegen"))
        if !UITestScreens.SuggestionList.cards(app).firstMatch.exists {
            let onPage = UITestScreens.Cards.cards(app, action: "create")
            if onPage.firstMatch.waitUntilExists(timeout: 5)
                || UITestScreens.Cards.first(app, action: "create", swipes: 4, timeout: 1) != nil {
                let card = onPage.element(boundBy: skipped)
                if card.exists { return card }
            }
            guard UITestScreens.StartPage.openList(app, "a list for a card with Anlegen (locked)", timeout: 5) else { return nil }
        }
        var swipes = 0
        while !inList.element(boundBy: skipped).waitUntilExists(timeout: 2) && swipes < 6 {
            app.swipeUp()
            swipes += 1
        }
        let card = inList.element(boundBy: skipped)
        return card.exists ? card : nil
    }

    /// No free album left: "Anlegen" on a card opens the purchase sheet instead of making the
    /// album (design E6 "Freie Alben verbraucht": its own sheet, also when "Anlegen" reaches the
    /// limit), and the sheet says that the suggestion stays open. Closed with "Schließen",
    /// nothing was made: no banner, and the card still offers "Anlegen".
    func test8_CardWithoutFreeAlbumsOpensThePurchaseSheet() {
        continueAfterFailure = true
        prepareLibrary()
        launchLocked(freeAlbumsLeft: 0)
        if !UITestOnboarding.fullFlowReachedItsEnd { UITestOnboarding.completeIfNeeded(app, in: "test8") }
        waitForIdleStartPage("locked start page without free albums")

        takeBackPlansWithoutACardThatCreates()
        // "Anlegen" makes at once only what needs no look first: a suggestion whose plan has
        // something to point out opens its page before the free albums are counted
        // (`AppModel.createNow`; UI run 44878163259 tapped „København V, Mai 2023“, whose page
        // opened, as in UI run 44862187776). Then the next card, at most three, as
        // `FrameUITests.test3` does.
        let sheet = UITestScreens.Purchase.sheet(app)
        let preview = app.navigationBars["Vorschau"]
        var tapped: TappedCard?
        var cardsFound = 0
        for attempt in 0..<3 {
            guard let card = cardThatCreates(skipping: attempt) else { break }
            cardsFound += 1
            let identifier = card.identifier
            let name = card.buttons["photoCard.body"].label
            // The album's name as its button says it; the card is found by it afterwards.
            let title = UITestScreens.Cards.albumName(of: card) ?? name
            print("UI_FACT locked: card '\(name)' (\(identifier))")
            shot(attempt == 0 ? "76-locked-card" : "76-locked-card-\(attempt + 1)")
            guard UITestScreens.Cards.tapAction(of: card, in: app, "Anlegen without free albums (locked)") else { return }
            _ = UITestWait.holds(timeout: 15) {
                sheet.exists || UITestScreens.SuggestionPage.isShown(app) || preview.exists || app.alerts.firstMatch.exists
            }
            if sheet.exists {
                tapped = TappedCard(identifier: identifier, name: name, title: title)
                break
            }
            if preview.exists || UITestScreens.SuggestionPage.isShown(app) {
                print("UI_FACT locked: '\(name)' opened \(preview.exists ? "its preview" : "its page") instead (it is looked at first)")
                back()
                _ = UITestWait.holds(timeout: 5) { !preview.exists && !UITestScreens.SuggestionPage.isShown(app) }
                continue
            }
            // What came instead (UI run 44862187776 left no picture of it): a message, or the
            // start page as it was.
            let alert = app.alerts.firstMatch
            let came = alert.exists ? "the message '\(alert.label)'" : "no message"
            print("UI_FACT locked: after Anlegen \(came), screen '\(app.navigationBars.firstMatch.identifier)'")
            break
        }
        guard cardsFound > 0 else {
            print("UI_STEP_MISSING a card with Anlegen (locked)")
            XCTFail("No card with \"Anlegen\" on the start page or in a list, not even after taking plans back")
            return
        }
        // The sheet instead of the album, saying why and that the suggestion stays.
        guard let tapped else {
            print("UI_STEP_MISSING purchase sheet after Anlegen (locked)")
            shot("x-no-purchase-sheet-after-anlegen")
            XCTFail("No card's \"Anlegen\" opened the purchase sheet without free albums (\(cardsFound) tried)")
            return
        }
        print("UI_STEP_OK purchase sheet after Anlegen (locked)")
        expectTheSheetSaysWhyAndNothingIsMade(tapped)
        expectTheLockedPlanShowsTheUnlockCardInReach()
    }

    /// `test8`, on the same start: with no free album left every plan needs more albums than
    /// are free, so the preview of an area's list shows the unlock card instead of "Alben jetzt
    /// anlegen". What only the screen shows (the logic: LockedPlanSourceTests,
    /// AppModelPurchaseTests): the card in reach without scrolling, above the tab bar, and its
    /// "Freischalten …" opens the purchase sheet; closed, the plan still has its card. Moved
    /// here from test7 (rebuild stage S6) without a launch or analysis of its own.
    private func expectTheLockedPlanShowsTheUnlockCardInReach() {
        let what = "locked plan without free albums"
        let opened = UITestScreens.SuggestionList.cards(app).firstMatch.exists
            ? UITestScreens.SuggestionList.createAll(app, what)
            : UITestScreens.StartPage.openPlan(app, what)
        print(opened ? "UI_STEP_OK \(what)" : "UI_STEP_MISSING \(what)")
        XCTAssertTrue(opened, "No preview of an area's suggestions opened without free albums")
        guard opened else { return }
        let unlock = app.staticTexts["Albumist freischalten"]
        let shown = unlock.waitUntilExists(timeout: 10)
        print(shown ? "UI_STEP_OK unlock card (locked)" : "UI_STEP_MISSING unlock card (locked)")
        XCTAssertTrue(shown, "A plan without free albums shows no unlock card")
        guard shown else { return }
        // At the top of the plan, where "Alben jetzt anlegen" would be otherwise (fails the test itself).
        expectInReach(unlock, "unlock card (locked)")
        shot("74-locked-plan-unlock")
        XCTAssertFalse(app.buttons["plan.apply"].exists, "A plan over the free albums offered \"Alben jetzt anlegen\"")
        // "Freischalten · 4,99 €" (A56; "Freischalten …" while the price loads) opens the purchase
        // sheet (design E6): the price, "Kauf wiederherstellen", "Code einlösen", "Schließen" back to the plan.
        let open = app.buttons["unlock.open"]
        XCTAssertTrue(open.exists, "The unlock card has no \"Freischalten …\" (unlock.open)")
        let says = "Freischalten · \(Self.price)", spaced = UITestScreens.Purchase.spaced
        let priced = UITestWait.holds(timeout: 5) { open.exists && spaced(open.label) == spaced(says) } // text: A56 checks the price
        print(priced ? "UI_STEP_OK unlock card says \(says)" : "UI_STEP_MISSING unlock card says \(says), shown '\(open.exists ? open.label : "-")'")
        XCTAssertTrue(priced, "The unlock card's button does not say \"\(says)\"")
        guard tap(open, "open the purchase sheet from the plan (locked)", timeout: 5) else { return }
        shot("74b-locked-purchase-sheet")
        UITestScreens.Purchase.expectOffersAndClose(app, "purchase sheet of the plan (locked)", price: Self.price)
        XCTAssertTrue(unlock.waitUntilExists(timeout: 5), "The plan lost its unlock card after the purchase sheet was closed")
        back()
    }

    /// True once `element` is on screen and tappable without scrolling, above the tab bar.
    @discardableResult
    private func expectInReach(_ element: XCUIElement, _ what: String) -> Bool {
        let tabs = app.tabBars.firstMatch
        let reached = UITestWait.until("\(what) in reach without scrolling", timeout: 10) {
            element.exists && element.isHittable && app.frame.contains(element.frame)
                && (!tabs.exists || element.frame.maxY <= tabs.frame.minY + 1)
        }
        if !reached {
            print("UI_FACT \(what): \(element.exists ? "\(element.frame)" : "missing"), tab bar \(tabs.exists ? "\(tabs.frame)" : "missing")")
        }
        return reached
    }

    /// `test8`: after a complete flow most suggestions are made, so without a card that offers
    /// "Anlegen" the newest plans are taken back and the app starts again.
    private func takeBackPlansWithoutACardThatCreates() {
        if cardThatCreates(skipping: 0) == nil {
            print("UI_FACT locked: no card with \"Anlegen\", taking back the newest plans")
            if takeBackNewestPlans(limit: 2) > 0 {
                _ = UITestWait.holds(timeout: 120) {
                    offersSeveral() || UITestScreens.Cards.cards(app, action: "create").firstMatch.exists
                }
                relaunch()
            }
        }
    }

    /// The card `test8` tapped: its identifier, its name and the album's name its button says.
    private struct TappedCard {
        let identifier: String
        let name: String
        let title: String
    }

    /// `test8`, after the purchase sheet came for `tapped`: the sheet says why and that the
    /// suggestion stays; closed, nothing was made and the card still offers "Anlegen".
    private func expectTheSheetSaysWhyAndNothingIsMade(_ tapped: TappedCard) {
        shot("77-locked-card-purchase-sheet")
        let why = anything("kostenlosen Alben sind angelegt").waitUntilExists(timeout: 3)
        print(why ? "UI_STEP_OK the sheet says the free albums are used up" : "UI_STEP_MISSING the sheet says the free albums are used up")
        XCTAssertTrue(why, "The purchase sheet after \"Anlegen\" does not say that the free albums are used up")
        let stays = anything("Der Vorschlag bleibt offen").exists
        print(stays ? "UI_STEP_OK the sheet says the suggestion stays open" : "UI_STEP_MISSING the sheet says the suggestion stays open")
        XCTAssertTrue(stays, "The purchase sheet after \"Anlegen\" does not say \"Der Vorschlag bleibt offen und läuft dir nicht weg.\"")
        guard UITestScreens.Purchase.expectOffersAndClose(app, "purchase sheet after Anlegen (locked)", price: Self.price) else { return }

        // Nothing was made: no banner "angelegt", and the suggestion still offers "Anlegen".
        UITestWait.never("an album is made without free albums (banner)", for: 3) { UITestScreens.QuickCreate.banner(app).exists }
        let again = UITestScreens.Cards.card(app, identifier: tapped.identifier, titled: tapped.title)
        let stayed = again.waitUntilExists(timeout: 10)
        print(stayed ? "UI_STEP_OK the suggestion stayed open (locked)" : "UI_STEP_MISSING the suggestion stayed open (locked)")
        XCTAssertTrue(stayed, "The suggestion '\(tapped.name)' is gone after the purchase sheet was closed")
        if stayed {
            let cardButton = UITestScreens.Cards.action(of: again)
            XCTAssertTrue(UITestScreens.Cards.button(cardButton, says: "anlegen"),
                          "The suggestion '\(tapped.name)' no longer offers \"Anlegen\" after the purchase sheet was closed ('\(cardButton.label)')")
        }
        shot("78-locked-card-after-sheet")
    }

    /// One free film left (E30-21): closed at once a film takes nothing; after about ten seconds of playing it takes the last free film (E30-28 (1)), and
    /// that trip plays again for good. Started with none left, the big trip shows the lock and opens the purchase sheet for films. The film ends the offer,
    /// so the big trip may change after the first film (`StartVisit`). The demo library's trips are no sample trips: they count. The rules:
    /// `FilmBadgeTests`, `FreeFilmsTests`, `FilmWatchClockTests` (Linux); the app's count `PurchasesFilmsTests`; the calls `FilmGateSourceTests`.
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
        // Closed at once: nothing taken (when the close came before the ten seconds on this Mac).
        let tapped = Date()
        guard tap(play, "play the big trip's film (locked)"), UITestWait.appears(close, "film (locked)", timeout: 15) else { return }
        tap(close, "close the film at once (locked)")
        let early = Date().timeIntervalSince(tapped) < 8
        print("UI_FACT locked: film closed after \(String(format: "%.1f", Date().timeIntervalSince(tapped))) s")
        if early && UITestWait.appears(foot, "the big trip after a film closed at once (locked)", timeout: 15) {
            XCTAssertTrue(foot.label.contains("noch 1"), "A film closed at once took the free film: '\(foot.label)'")
        }
        // Ten seconds of playing take the last free film; a slow first close took it already (another big trip: the lock). Read anew after the film.
        let hero = app.element(id: "startPage.hero.play")
        if UITestWait.appears(hero, "the big trip after the first film (locked)", timeout: 15), !hero.label.contains("Vollversion") {
            guard tap(play, "play the big trip's film again (locked)"), UITestWait.appears(close, "film again (locked)", timeout: 15) else { return }
            UITestWait.never("the film ends or the purchase sheet comes before its ten seconds", for: 12) { !close.exists || sheet.exists }
            tap(close, "close the film after its ten seconds (locked)")
            UITestWait.until("the last free film counted after its ten seconds (locked)", timeout: 15) {
                play.exists && (!foot.exists || !foot.label.contains("noch 1"))
            }
            // The trip that took it plays again for good, without the purchase sheet.
            XCTAssertFalse(foot.exists, "The trip that played says something under its button: '\(foot.label)'")
            if tap(play, "play the trip that took the free film again (locked)"),
               UITestWait.appears(close, "the trip that took the free film plays again (locked)", timeout: 15) {
                UITestWait.never("the purchase sheet for a trip that played free", for: 3) { sheet.exists }
                tap(close, "close the film played again (locked)")
            }
        } else {
            print("UI_FACT locked: the first film took the last free one already")
        }
        expectNoFreeFilmLeftOpensThePurchaseSheet(play: play, foot: foot, close: close, sheet: sheet)
    }

    /// `test9` started again with no free film left: the big trip shows the lock and its line; a tap opens the purchase sheet, never the film.
    private func expectNoFreeFilmLeftOpensThePurchaseSheet(play: XCUIElement, foot: XCUIElement, close: XCUIElement, sheet: XCUIElement) {
        launchLocked(freeAlbumsLeft: 10, freeFilmsLeft: 0)
        waitForIdleStartPage("locked start page with no free film")
        guard UITestWait.appears(play, "the big trip's film with none left (locked)", timeout: 30) else { return }
        shot("79b-locked-film-none-left")
        XCTAssertTrue(play.label.contains("Vollversion"), "The big trip shows no lock with no free film left: '\(play.label)'")
        XCTAssertTrue(foot.label.contains("Vollversion"), "The locked trip does not say films need the full version: '\(foot.label)'")
        guard tap(play, "play a locked trip's film (locked)") else { return }
        UITestWait.appears(sheet, "purchase sheet for a film (locked)", timeout: 15)
        shot("79c-locked-film-purchase-sheet")
        XCTAssertTrue(anything("Reise-Filme sind abgespielt").exists, "The purchase sheet does not say the free films are played")
        UITestScreens.Purchase.expectOffersAndClose(app, "purchase sheet of a film (locked)", price: Self.price)
        UITestWait.never("a film plays after the purchase sheet was closed", for: 3) { close.exists }
    }
}
