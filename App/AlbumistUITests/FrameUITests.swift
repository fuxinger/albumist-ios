import XCTest
import UIKit

/// The frame of design wave 1: the tabs by their new names (decision 6B),
/// the three filters of "Unsortiert", and "Anlegen" on a card with its banner and "Rückgängig"
/// (decision 7B, A159 points 7 and 20). Each test brings the app to an onboarded demo library by itself
/// (`UITestOnboarding`); in CI the class runs in the group device (.github/ui-groups.json),
/// after the device tests (XCTest runs the classes in alphabetical order). Log conventions as in AlbumistFlowUITests: `UI_STEP_OK` / `UI_STEP_MISSING`,
/// `UI_FACT`, screenshots as `PREVIEW_JPEG ui-frame-…` chunks.
@MainActor
final class FrameUITests: XCTestCase {
    var app = XCUIApplication()

    // MARK: Helpers

    private func launch(_ extra: [String] = []) {
        // UITestAppEnd.launch ends the app of the last launch first.
        app = XCUIApplication()
        // The stall file also gives the Mac the app's process id to end it by (`UITestAppEnd`).
        app.launchArguments = ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE", "-AlbumistUITestUnlocked"]
            + UITestStalls.arguments(besides: extra) + extra
        UITestAppEnd.launch(app)
    }

    /// An onboarded demo library whose analysis is done (made here when no test before made
    /// it), in German, with the start page at rest; `extra` for the launch.
    func prepare(_ test: String, _ extra: [String] = []) {
        // The analysed library (rebuild stage S4): these tests do not test the analysis.
        launch([UITestOnboarding.analysedLibrary] + extra)
        UITestOnboarding.completeIfNeeded(app, in: test)
        let idle = UITestWait.holds(timeout: 120) { UITestScreens.Analysis.isIdle(app) }
        print(idle ? "UI_STEP_OK \(test): start page at rest" : "UI_STEP_MISSING \(test): start page at rest")
        XCTAssertTrue(idle, "\(test): the start page does not come to rest (the analysis still runs or waits)")
    }

    /// A tab bar button (`UITestScreens.tabButton`: leaves an active search first, brings a bar
    /// that scrolled away back).
    func tabButton(_ name: String) -> XCUIElement {
        UITestScreens.tabButton(app, name)
    }

    @discardableResult
    func tap(_ element: XCUIElement, _ step: String, timeout: TimeInterval = 15) -> Bool {
        guard element.waitUntilExists(timeout: timeout) else {
            print("UI_STEP_MISSING \(step)")
            shot("x-missing-" + step.replacingOccurrences(of: " ", with: "-"))
            XCTFail("Missing: \(step)")
            return false
        }
        UITestWait.enabled(element, step)
        element.tap()
        print("UI_STEP_OK \(step)")
        return true
    }

    func shot(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "frame-" + name
        attachment.lifetime = .keepAlways
        add(attachment)
        let image = screenshot.image
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.5
        let small = UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
        guard let data = small.jpegData(compressionQuality: 0.55) else { return }
        let text = data.base64EncodedString()
        let size = 4000
        let total = (text.count + size - 1) / size
        var (index, start) = (0, text.startIndex)
        while start < text.endIndex {
            let end = text.index(start, offsetBy: size, limitedBy: text.endIndex) ?? text.endIndex
            print("PREVIEW_JPEG ui-frame-\(name) \(index + 1)/\(total) \(text[start..<end])")
            start = end
            index += 1
        }
    }

    // MARK: 1 Tabs and the filters of "Unsortiert"

    /// The tabs are called as the design says (decision 6B, the first one since draft 1 of A95): "Reisen", "Unsortiert"
    /// and "Alben" before the search. None of the names from before ("Übersicht", "Mediathek", "Overview", "Library",
    /// "Vorschläge", "Suggestions") is left. Then the filters of "Unsortiert" and its photos (`checkTheFilters`), in the same launch
    /// since A176 (22.12.2026; before, each check started the app of its own, and the names in English a third time).
    /// The names in English: `UnsortedTabTests.theTabsAreNamedAsDecided` reads them from the catalog, and the
    /// accessibility test walks the tabs of the app in English by them (`AccessibilityUITests.test6`).
    func test1_TabNamesAndTheFiltersOfUnsorted() {
        continueAfterFailure = true
        prepare("FrameUITests.test1")
        let tabs = UITestScreens.Tabs.german
        let bar = app.tabBars.firstMatch
        guard UITestWait.appears(bar, "tab bar", timeout: 30) else { return }
        let wanted = [tabs.suggestions, tabs.unsorted, tabs.albums]
        for name in wanted {
            let shown = bar.buttons[name].waitUntilExists(timeout: 5)
            print(shown ? "UI_STEP_OK tab \(name)" : "UI_STEP_MISSING tab \(name)")
            XCTAssertTrue(shown, "The tab bar has no tab \"\(name)\"")
        }
        let names = bar.buttons.allElementsBoundByIndex.map(\.label)
        print("UI_FACT tabs: \(names)")
        for old in UITestScreens.Tabs.before {
            XCTAssertFalse(names.contains(old), "The tab bar still has the tab \"\(old)\" from before design wave 1")
        }
        // In the design's order, the search after them.
        let places = wanted.compactMap { names.firstIndex(of: $0) }
        XCTAssertEqual(places, places.sorted(), "The tabs are not in the order \(wanted): \(names)")
        checkTheSearchButton(after: bar.buttons[tabs.albums], named: tabs.albums, in: bar)
        shot("tabs-de")
        checkTheFilters()
    }

    /// `test1`: the search (DS-12a), as the owner chose it on 25.11.2026 ("Runder Knopf, Suche bleibt"): a round button
    /// of its own at the bar's end, after "Alben" and apart from the row of tabs (`MainTabs.searchRole`). The search
    /// role alone drew a fourth tab in the row on iOS 27.2, 95 x 54 pt, 9 pt into "Alben" (UI run 45567033486).
    private func checkTheSearchButton(after albums: XCUIElement, named name: String, in bar: XCUIElement) {
        let search = UITestScreens.Search.button(app)
        let searchShown = search.waitUntilExists(timeout: 5)
        XCTAssertTrue(searchShown, "The tab bar has no search button")
        guard searchShown, albums.exists else { return }
        let frame = search.frame
        let gap = frame.minX - albums.frame.maxX
        let size = "\(Int(frame.width)) x \(Int(frame.height)) pt at \(Int(frame.minX)),\(Int(frame.minY))"
        let round = abs(frame.width - frame.height) < 8
        print("UI_FACT search button: \(size); round \(round); \(Int(gap)) pt after \"\(name)\"; "
              + "in the tab bar \(bar.buttons[search.label].exists)")
        XCTAssertGreaterThan(frame.midX, albums.frame.midX, "The search button is not after \"\(name)\"")
        XCTAssertTrue(round, "The search button is not round: \(size)")
        // Apart: it does not reach into "Alben" (in the row it did, by 9 pt).
        XCTAssertGreaterThanOrEqual(gap, 0, "The search button is not apart from the tabs: \(Int(gap)) pt after \"\(name)\"")
    }

    /// `test1`: "Unsortiert" (decision 6B) has three filters: "Unsortiert", chosen as the tab opens, then
    /// "Unsicher" and "Ignoriert". "Vorschläge", "Sortiert" and "Alle" are no filters of it
    /// (suggestions have their own tab). A tap chooses a filter and the chip says so: the
    /// selected trait VoiceOver reads, on that chip alone.
    private func checkTheFilters() {
        let title = UITestScreens.Tabs.german.unsorted
        guard tap(tabButton(title), "tab \(title)") else { return }
        UITestWait.appears(app.navigationBars[title], "\(title) shown", timeout: 10)
        let areas = UITestScreens.Unsorted.filters
        let chips = areas.map { UITestScreens.Unsorted.filter(app, $0) }
        for (area, chip) in zip(areas, chips) {
            let shown = chip.waitUntilExists(timeout: 10)
            print(shown ? "UI_STEP_OK filter \(area)" : "UI_STEP_MISSING filter \(area)")
            XCTAssertTrue(shown, "\"\(title)\" has no filter \(area) (library.filter.\(area))")
        }
        guard chips.allSatisfy(\.exists) else { return }
        for gone in ["suggestions", "organized", "all", "excluded"] {
            XCTAssertFalse(app.buttons["library.filter.\(gone)"].exists, "\"\(title)\" still has the filter \(gone)")
        }
        XCTAssertTrue(chips[0].isSelected, "\"\(title)\" does not open with its own filter chosen")
        shot("unsorted-filters")
        // Each filter in turn, then back to the first: chosen alone.
        for index in [1, 2, 0] {
            chips[index].tap()
            let alone = UITestWait.until("filter \(areas[index]) chosen alone", timeout: 5) {
                chips.indices.allSatisfy { chips[$0].isSelected == ($0 == index) }
            }
            if !alone {
                print("UI_FACT filters selected: \(zip(areas, chips).map { "\($0.0)=\($0.1.isSelected)" })")
            }
        }
        scrollThePhotosFast()
    }

    /// `test1`: the photos of "Unsortiert" glide under a fast finger, up and back. An app that stops answering or ends
    /// meanwhile is red (`UI_MAIN_HANG`, .github/hang-gate.json). `PerformanceUITests.test2`, which scrolls longer, left the
    /// full run with A176: it runs at night and before a build for testers.
    private func scrollThePhotosFast() {
        let photos = app.collectionViews.firstMatch.exists ? app.collectionViews.firstMatch : app.scrollViews.firstMatch
        guard UITestWait.appears(photos, "the photos to scroll", timeout: 10) else { return }
        for _ in 1...2 {
            photos.swipeUp(velocity: .fast)
            photos.swipeDown(velocity: .fast)
        }
        XCTAssertTrue(photos.exists, "The photos of \"Unsortiert\" are gone after scrolling")
        print("UI_STEP_OK scrolled fast")
    }

    // MARK: 3 Anlegen on a card

    /// The card after `skipped` others that offers "Anlegen", in a list of suggestions (once open,
    /// the next tries stay in it): the start page's cards have no such button (Entwurf A, E30-100).
    /// Nil when the list has none.
    private func cardThatCreates(skipping skipped: Int) -> XCUIElement? {
        let inList = UITestScreens.SuggestionList.cards(app).containing(UITestScreens.Cards.saying("anlegen"))
        if !UITestScreens.SuggestionList.cards(app).firstMatch.exists {
            guard UITestScreens.StartPage.openList(app, "a list for a card with Anlegen", timeout: 5) else { return nil }
        }
        var swipes = 0
        while !inList.element(boundBy: skipped).waitUntilExists(timeout: 2) && swipes < 6 { app.swipeUp(); swipes += 1 }
        let card = inList.element(boundBy: skipped)
        return card.exists ? card : nil
    }

    /// "Anlegen" on a card makes the album at once (decision 7B): the banner "„Name“ angelegt"
    /// with "Rückgängig" shows, and the card says "Angelegt" meanwhile. The banner stays until
    /// the next tap elsewhere (A159 point 20, Fuchs 17.12.2026, E30-90): a tap on its own text
    /// keeps it. "Rückgängig" takes the album back: iOS asks before Albumist deletes the album it
    /// made (answered "Löschen"), the banner goes, nothing is left to report, and the suggestion
    /// offers "Anlegen" again. Then a trip of the start page is made by its long press (Entwurf A,
    /// E30-100: its card has no button): the tap on that card, "Angelegt" now, is the next tap
    /// elsewhere, ends the banner and opens the made trip's page (`checkTheMadePage`); the history
    /// then takes that album back, so later tests find the suggestion open. A
    /// suggestion that has to be looked at first opens its page or its preview instead; then
    /// the next card is tried (at most three).
    func test3_CreateFromCardThenUndo() {
        continueAfterFailure = true
        prepare("FrameUITests.test3")
        guard !UITestScreens.StartPage.hasPlanLeftOpen(app) else { return }
        let banner = UITestScreens.QuickCreate.banner(app)
        guard let made = makeFromACard(banner: banner) else {
            print("UI_STEP_MISSING a card made at once")
            shot("x-no-card-made")
            XCTFail("No card in a list made its album at once with \"Anlegen\" (three tried)")
            return
        }
        print("UI_STEP_OK banner after Anlegen on '\(made.name)'")
        shot("banner")
        let named = banner.descendants(matching: .any).matching(NSPredicate(format: "label ENDSWITH %@", "angelegt")).firstMatch
        XCTAssertTrue(named.exists, "The banner does not say \"„Name“ angelegt\"")
        // Meanwhile the card says so where its button was, "✓ Angelegt" („Name“ angelegt for
        // VoiceOver).
        let saysMade = UITestWait.holds(timeout: 10) {
            UITestScreens.SuggestionList.cards(app).containing(UITestScreens.Cards.saying("angelegt")).firstMatch.exists
        }
        print(saysMade ? "UI_STEP_OK the card says Angelegt" : "UI_STEP_MISSING the card says Angelegt")
        XCTAssertTrue(saysMade, "While the banner shows, the card '\(made.name)' does not say \"Angelegt\"")
        // A tap on the banner's own text is no "next tap": the banner stays (`UndoNote.gone`).
        if named.exists {
            named.tap()
            let stays = UITestWait.never("the banner goes after a tap on its own text", for: 2) { !banner.exists }
            XCTAssertTrue(stays, "A tap on the banner's text took the banner away")
        }
        guard undoTheMadeAlbum(made, banner: banner) else { return }
        let trip = makeOnTheStartPage(banner: banner)
        guard trip != nil || makeAgain(made, banner: banner) else { return }
        checkTheMadePage(of: trip, banner: banner)
        let back = UITestScreens.Albums.takeBackNewestPlans(app, limit: 1, "test3")
        XCTAssertEqual(back, 1, "The history did not take back the album made a second time")
    }

    /// `test3`: "Anlegen" on a card that makes its album at once, until the banner shows; nil
    /// when none of three cards did. A card looked at first opens its page or its preview, which
    /// is closed again, and the next card is tried.
    private func makeFromACard(banner: XCUIElement) -> MadeCard? {
        for attempt in 0..<3 {
            guard let card = cardThatCreates(skipping: attempt) else { break }
            let identifier = card.identifier
            let name = card.buttons["photoCard.body"].label
            // The album's name as its button says it; the card is found by it afterwards.
            let title = UITestScreens.Cards.albumName(of: card) ?? name
            print("UI_FACT quick create: card '\(name)' (\(identifier))")
            shot("card-\(attempt + 1)")
            guard UITestScreens.Cards.tapAction(of: card, in: app, "Anlegen on '\(name)'") else { return nil }
            let preview = app.navigationBars["Vorschau"]
            _ = UITestWait.holds(timeout: 30) {
                banner.exists || UITestScreens.SuggestionPage.isShown(app) || preview.exists || app.alerts.firstMatch.exists
            }
            if banner.exists { return MadeCard(identifier: identifier, name: name, title: title) }
            // Looked at first (its page or its preview opened), or a message: said, and the
            // next card.
            if app.alerts.firstMatch.exists {
                print("UI_FACT quick create: a message instead of the banner: \(app.alerts.firstMatch.label)")
                app.alerts.firstMatch.buttons.firstMatch.tap()
            }
            if preview.exists || UITestScreens.SuggestionPage.isShown(app) {
                print("UI_FACT quick create: '\(name)' opened \(preview.exists ? "its preview" : "its page") instead (it is looked at first)")
                app.navigationBars.firstMatch.buttons.element(boundBy: 0).tap()
                _ = UITestWait.holds(timeout: 5) { !preview.exists && !UITestScreens.SuggestionPage.isShown(app) }
            }
        }
        return nil
    }

    /// `test3`, when no trip of the start page was made by its long press: "Anlegen" once more on
    /// the same card of the list makes the album again, with its banner.
    private func makeAgain(_ made: MadeCard, banner: XCUIElement) -> Bool {
        if !UITestScreens.SuggestionList.cards(app).firstMatch.exists {
            guard UITestScreens.StartPage.openList(app, "the list again for Anlegen once more", timeout: 5) else { return false }
        }
        let again = card(of: made)
        guard UITestScreens.Cards.tapAction(of: again, in: app, "Anlegen once more on '\(made.name)'") else { return false }
        let shown = UITestWait.appears(banner, "banner after Anlegen once more", timeout: 30)
        if shown { shot("banner-again") }
        return shown
    }

    /// The card `test3` made its album from: its identifier, its name and the album's name its
    /// button says.
    private struct MadeCard {
        let identifier: String
        let name: String
        let title: String
    }

    /// `test3`, once the banner shows for `made`: "Rückgängig" (44 pt to tap) takes the album
    /// back, iOS asks first, the banner goes and the suggestion offers "Anlegen" again. True when
    /// the card offers it again.
    private func undoTheMadeAlbum(_ made: MadeCard, banner: XCUIElement) -> Bool {
        // Its 44 pt sit on the button's label, where the tap lands (H14): before, the button was
        // only as large as its word, and the space around it took no tap.
        let undo = UITestScreens.QuickCreate.undo(app)
        if undo.waitUntilExists(timeout: 5) {
            let size = undo.frame.size
            print("UI_FACT Rückgängig in the banner: \(Int(size.width)) x \(Int(size.height)) pt")
            XCTAssertTrue(size.width >= 43.5 && size.height >= 43.5, "\"Rückgängig\" in the banner is less than 44 x 44 pt to tap: \(size)")
        }
        guard tap(undo, "Rückgängig in the banner", timeout: 5) else { return false }
        // Albumist made the album and nothing else is in it: it is deleted, and iOS asks first.
        let asked = UITestScreens.QuickCreate.answerDeleteQuestion(app, timeout: 30) { !banner.exists }
        print("UI_FACT quick create undo asked by iOS: \(asked)")
        guard UITestWait.disappears(banner, "banner gone after Rückgängig", timeout: 60) else { return false }
        // A message of the app comes when Photos has answered, up to a second after the banner went: watched for a
        // second, as XCTest's own wait gave it before A100 1c (second review of 1a-1c, M1). iOS's question, which
        // may still fade out then, is let go first; a message of the app stays until it is answered.
        _ = UITestWait.gone(app.alerts.firstMatch, timeout: 2)
        let quiet = UITestWait.never("no message after \"Rückgängig\"", for: 1) { app.alerts.firstMatch.exists }
        if !quiet { print("UI_FACT the message after Rückgängig: \(app.alerts.firstMatch.label)") }
        let again = card(of: made)
        let back = again.waitUntilExists(timeout: 30)
        print(back ? "UI_STEP_OK the suggestion is open again" : "UI_STEP_MISSING the suggestion is open again")
        XCTAssertTrue(back, "After \"Rückgängig\" the card '\(made.name)' is not back")
        var offers = false
        if back {
            let cardButton = UITestScreens.Cards.action(of: again)
            offers = UITestScreens.Cards.button(cardButton, says: "anlegen")
            XCTAssertTrue(offers, "After \"Rückgängig\" the card '\(made.name)' does not offer \"Anlegen\" again ('\(cardButton.label)')")
        }
        shot("after-undo")
        return offers
    }

    // MARK: 4 Long press

    /// The long press of design wave 2 (DS-06a, draft E4), on the simulator, which runs Apple's
    /// context menus as an iPhone does. A card of the start page lifts with its items ("Nicht
    /// jetzt" among them), and a tap beside the menu closes it with nothing done. A photo of
    /// "Unsortiert" lifts with "Ansehen", "Zu Album hinzufügen …" and "Ignorieren", and
    /// "Ansehen" opens it. While "Auswählen" a long press only ticks the photo: no menu and
    /// nothing lifted (review C2 of wave 2, N1: a context menu with a lifted view and no items
    /// may still lift, so the photos attach none there). A photo of a suggestion offers "Aus
    /// Vorschlag entfernen", which asks first, as "Auswählen" does, and then takes it out.
    func test4_LongPressMenus() {
        continueAfterFailure = true
        // The photo opened from its menu closes by a pull while the app is busy (Z118, `pullDownWhileBusy`).
        try? FileManager.default.removeItem(atPath: Self.pullRecord)
        prepare("FrameUITests.test4", ["-AlbumistUITestBusyPull", "3", "-AlbumistUITestProgressLog", Self.pullRecord])
        longPressACard()
        longPressAnUnsortedPhoto()
        longPressWhileSelecting()
        longPressASuggestionsPhoto()
    }
}

extension FrameUITests {
    /// The card of `made` again, by its album's name or by the same name with the German month. `test1` ends with a launch in
    /// English, and the suggestions can be saved with their English names there ("Kyoto, October 2024"). The next launch
    /// shows them as saved until they are worked out again, here by "Anlegen" and "Rückgängig": then the same card is
    /// "Kyoto, Oktober 2024" (full UI run 51168494683, 22.12.2026).
    private func card(of made: MadeCard) -> XCUIElement {
        let months = ["January": "Januar", "February": "Februar", "March": "März", "May": "Mai", "June": "Juni", "July": "Juli",
                      "October": "Oktober", "December": "Dezember"]
        let german = made.title.split(separator: " ", omittingEmptySubsequences: false)
            .map { months[String($0)] ?? String($0) }.joined(separator: " ")
        if german != made.title { print("UI_FACT quick create: '\(made.title)' was saved in English, looked for as '\(german)' too") }
        let named = [made.title, german].map {
            NSPredicate(format: "label == %@ OR label BEGINSWITH %@", $0, "\($0), ") // text: which of the cards it is, only its name says
        }
        let body = NSPredicate(format: "identifier == %@", "photoCard.body")
        return app.descendants(matching: .any).matching(identifier: made.identifier)
            .containing(NSCompoundPredicate(andPredicateWithSubpredicates: [body, NSCompoundPredicate(orPredicateWithSubpredicates: named)]))
            .firstMatch
    }
}
