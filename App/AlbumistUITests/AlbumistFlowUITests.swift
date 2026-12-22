import XCTest
import UIKit

/// End-to-end run on the simulator: onboarding, demo library, analysis, accepting
/// suggestions, creating albums, atlas, library, search, settings and undo.
/// Every step prints `UI_STEP_OK` / `UI_STEP_MISSING`, screenshots are printed as
/// `PREVIEW_JPEG ui-…` chunks and accessibility audit findings as `A11Y_ISSUE` lines,
/// so the CI log is the whole report (artifact downloads are not available to us).
/// CI runs groups of these tests on separate simulators, so each test sets itself up:
/// test1_FullFlow goes through the real onboarding and seeding, the others start with
/// `prepare()` (fast start, demo library) and make the state they need themselves.
@MainActor
final class AlbumistFlowUITests: XCTestCase {
    private var app = XCUIApplication()

    // MARK: Helpers

    private func launch(_ extra: [String] = []) {
        // UITestAppEnd.launch ends the app of the last launch first.
        app = XCUIApplication()
        // The stall file also gives the Mac the app's process id to end it by (`UITestAppEnd`);
        // the record says what the photo view saw of a swipe without effect (`explainSwipe`).
        try? FileManager.default.removeItem(atPath: Self.viewerRecord)
        // test1 and test1b keep the app's animations (`UITestMotion`: the sorting show, the video).
        app.launchArguments = ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE", "-AlbumistUITestUnlocked",
                               "-AlbumistUITestProgressLog", Self.viewerRecord]
            + UITestStalls.arguments(besides: extra) + extra + UITestMotion.markers(for: name)
        UITestAppEnd.launch(app)
    }

    /// The first card of a list of suggestions (`suggestion.row`, design wave 1: photo cards two
    /// in a row instead of list rows).
    private func suggestionRow() -> XCUIElement {
        UITestScreens.SuggestionList.cards(app).firstMatch
    }

    private func button(_ text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// The start page "Reisen" at the root of its tab: its gear "Einstellungen" is only there
    /// (a folder "Reisen" of the albums tab has the same title). Goes back from a list, a suggestion or
    /// a preview pushed on it, at most four steps.
    @discardableResult
    private func backToStartPage() -> Bool {
        let title = UITestScreens.StartPage.title
        let tab = app.tabBars.buttons[title]
        if tab.exists && !tab.isSelected { tabButton(title).tap() }
        let settings = app.buttons["Einstellungen"]
        var steps = 0
        while !UITestWait.holds(timeout: 2, { app.navigationBars[title].exists && settings.exists }) && steps < 4 {
            back()
            steps += 1
        }
        return app.navigationBars[title].exists && settings.exists
    }

    /// The search tab (`MainTabs.searchRole`): the round button at the bar's end
    /// (`UITestScreens.Search`), never another tab.
    private func searchTabButton() -> XCUIElement {
        UITestScreens.Search.button(app)
    }

    /// A tab bar button (`UITestScreens.tabButton`: leaves an active search first, brings a bar
    /// that scrolled away back).
    private func tabButton(_ name: String) -> XCUIElement {
        UITestScreens.tabButton(app, name)
    }

    /// The tab bar can be tapped (it is hidden while photos are selected, as in Photos).
    private func tabBarHittable() -> Bool {
        let bar = app.tabBars.firstMatch
        return bar.exists && bar.isHittable
    }

    /// The actions of a suggestion besides its two buttons ("Album anlegen", "Nicht jetzt"): in
    /// the "…" menu at the top right since review P3-06.
    private static let menuActions = ["Anpassen", "Reise aufteilen oder zusammenlegen", "Keine Reise, hier bin ich öfter"]

    /// The "…" button at the top right of a suggestion, by its identifier or, where the toolbar
    /// does not pass that on, by its name.
    private func moreActionsButton() -> XCUIElement {
        UITestScreens.SuggestionPage.moreActions(app)
    }

    /// An item of the open "…" menu, by its identifier or by the start of its name: an item with
    /// a second line ("Keine Reise, hier bin ich öfter" and why it waits) may be named with both.
    private func menuItem(_ identifier: String, _ title: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == %@ OR label BEGINSWITH %@", identifier, title)).firstMatch
    }

    /// Waits until `element` is there (and can be tapped, if `tappable`) and stays where it is from
    /// one check to the next (half a second apart): an opening menu or dialog has come to rest
    /// before its picture, without a fixed sleep.
    @discardableResult
    private func settled(_ element: XCUIElement, _ what: String, tappable: Bool = true, timeout: TimeInterval = 5) -> Bool {
        var last: CGRect?
        return UITestWait.until(what, timeout: timeout) {
            guard element.exists, !tappable || element.isHittable else { last = nil; return false }
            let frame = element.frame
            defer { last = frame }
            return frame == last
        }
    }

    /// Closes the dialog that shows `title` without an answer: its "Abbrechen", or where iOS shows
    /// none (a dialog as a popover), the region around the popover, or a tap on the half of the
    /// screen away from the dialog, which only closes it. Never the status bar: "Keine Reise?"
    /// hangs from the "…" at the top, and the old tap at 4 % of the height lands on the status
    /// bar, not around it (Z11, UI run 46187668736: still open 5 s later, which way was not
    /// logged). Which way it closed, and what was still there when it did not, goes to the log.
    /// A tap around the popover that the busy simulator lost is made once more, counted (`tapAroundPopover`).
    @discardableResult
    private func closeDialog(_ title: XCUIElement, _ what: String) -> Bool {
        let cancel = app.buttons["Abbrechen"]
        let around = aroundPopover
        let way: String
        if cancel.exists && cancel.isHittable {
            way = "Abbrechen"
            cancel.tap()
        } else if around.exists {
            way = "the region around the popover"
            tapAroundPopover(until: title)
        } else {
            let upper = title.exists && title.frame.midY < app.frame.midY
            way = upper ? "a tap low on the screen" : "a tap high on the screen"
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: upper ? 0.7 : 0.2)).tap()
        }
        print("UI_FACT \(what): closed by \(way)")
        let closed = UITestWait.disappears(title, what, timeout: 5)
        if !closed {
            print("UI_FACT \(what): still there: title \(title.exists), Abbrechen \(cancel.exists), region \(around.exists)")
            shot("x-dialog-stays")
        }
        return closed
    }

    /// The region around an open popover (UIKit's own identifier).
    private var aroundPopover: XCUIElement { app.otherElements["PopoverDismissRegion"] }

    /// A tap on the region around the open popover, which only closes it. Where popover and region still stand 5 s
    /// later, the tap never reached the app and is made once more, with a counted retry line (Z314, UI run 50136168250,
    /// job 154614431187, 17.12.2026, Mac load 360–625): the pictures 12 s before and 18 s after the tap were the same
    /// to the last pixel, while in the 24 other recorded runs the question went within 0.1 to 0.3 s. A popover that
    /// stays open after the second tap stays a failure (`closeDialog`).
    private func tapAroundPopover(until gone: XCUIElement) {
        let around = aroundPopover
        around.tap()
        guard !UITestWait.holds(timeout: 5, { !gone.exists }), around.exists else { return }
        print("UI_FLAKY_RETRY \(UITestWait.testID(self)) popover still open 5 s after the tap around it, tapped again")
        shot("x-popover-stays")
        // It may have gone while the picture was taken: late, counted, and nothing left to tap.
        guard around.exists else { return }
        around.tap()
        _ = UITestWait.holds(timeout: 5) { !gone.exists }
    }

    /// Taps an item of the open menu where it is: `tap(_:_:)` swipes to bring an element into
    /// view, and a swipe would close the menu. A missing item closes the menu again.
    @discardableResult
    private func tapMenuItem(_ item: XCUIElement, _ step: String) -> Bool {
        guard item.waitUntilExists(timeout: 5) else {
            print("UI_STEP_MISSING \(step)")
            shot("x-missing-" + step.replacingOccurrences(of: " ", with: "-"))
            XCTFail("Missing: \(step)")
            // A tap at the left edge closes the menu; if it reached the page, it hits no button.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5)).tap()
            return false
        }
        UITestOnboarding.clock("tap \(step)")
        item.tap()
        print("UI_STEP_OK \(step)")
        return true
    }

    /// Review P3-06 (screenshot ui-08c-trip-detail): a suggestion showed up to six actions in a
    /// column, the last half behind the tab bar. A trip's page now has its album's button (beside
    /// "Film abspielen" where it plays; Entwurf A, E30-100) and none of the other actions, and the
    /// "…" menu at the top right is there to tap, with "Nicht jetzt" in it.
    private func checkTwoActionsAndMenu(_ what: String) {
        let more = moreActionsButton()
        // Hittable once the pushed page has come to rest, not in the first look after the push.
        let menu = UITestWait.until("\(what) has the \"…\" menu to tap", timeout: 5) { more.exists && more.isHittable }
        let onPage = Self.menuActions.filter { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", $0)).firstMatch.exists }
        let album = app.buttons["proposal.create"].exists
        let inBar = app.buttons["proposal.notNow"].exists
        var notNow = false
        if menu, tap(more, "the \"…\" menu of the \(what)", timeout: 5) {
            notNow = menuItem("proposal.more.notNow", "Nicht jetzt").waitUntilExists(timeout: 5)
            shot("08-suggestion-menu")
            // A tap at the left edge closes the menu; if it reached the page, it hits no button.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5)).tap()
            _ = UITestWait.holds(timeout: 3) { !menuItem("proposal.more.notNow", "Nicht jetzt").exists }
        }
        let shown = onPage.isEmpty && menu && album && !inBar && notNow
        print(shown ? "UI_STEP_OK \(what) shows its album's button and the menu with Nicht jetzt"
                    : "UI_STEP_MISSING \(what) shows its album's button and the menu with Nicht jetzt (on the page \(onPage), menu \(menu), "
                    + "album \(album), Nicht jetzt in the bar \(inBar), in the menu \(notNow))")
        // A "…" not there in time has failed in the wait already.
        XCTAssertTrue(onPage.isEmpty, "The \(what) shows \(onPage) on the page instead of in the \"…\" menu")
        XCTAssertTrue(album, "The \(what) shows no button for its album (proposal.create)")
        XCTAssertFalse(inBar, "The \(what) shows \"Nicht jetzt\" in its bar, beside the trip's own buttons")
        XCTAssertTrue(notNow, "The \(what)'s \"…\" menu has no \"Nicht jetzt\"")
    }

    private func anything(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    @discardableResult
    private func tap(_ element: XCUIElement, _ step: String, timeout: TimeInterval = 15) -> Bool {
        guard element.waitUntilExists(timeout: timeout) else {
            print("UI_STEP_MISSING \(step)")
            shot("x-missing-" + step.replacingOccurrences(of: " ", with: "-")) // what was on screen instead
            XCTFail("Missing: \(step)")
            return false
        }
        // Scroll the element into view. Content above the screen or under the navigation bar
        // still counts as "hittable" for XCUITest, but a tap there lands on the bar, so it is
        // scrolled back down; content below the screen is scrolled up.
        let bar = app.navigationBars.firstMatch
        var swipes = 0
        while swipes < 8 {
            if UITestWait.underNavigationBar(element, bar) { app.swipeDown() } else if !element.isHittable { app.swipeUp() } else { break }
            swipes += 1
        }
        UITestOnboarding.clock("tap \(step)")
        element.tap()
        print("UI_STEP_OK \(step)")
        return true
    }

    private func waitGone(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        UITestWait.gone(element, timeout: timeout)
    }

    /// The preview's next step is in reach as it opens, without scrolling and clear of the tab
    /// bar: "Alben jetzt anlegen" in the bar at the bottom, or the unlock card at the top of the
    /// plan in its place (review P3-05 = G3-05: both stood at the end of the plan, below the
    /// fold). Content under the tab bar counts as hittable for XCUITest, so the frame is read too.
    @discardableResult
    private func expectPlanStartInReach(_ step: String) -> Bool {
        let tabs = app.tabBars.firstMatch
        func inReach(_ element: XCUIElement) -> Bool {
            guard element.exists, element.isHittable else { return false }
            let frame = element.frame
            return app.frame.contains(frame) && (!tabs.exists || frame.maxY <= tabs.frame.minY + 1)
        }
        let apply = app.buttons["plan.apply"]
        let unlock = app.staticTexts["Albumist freischalten"]
        let reached = UITestWait.until("\(step): start in reach without scrolling", timeout: 30) {
            inReach(apply) || inReach(unlock)
        }
        if !reached {
            print("UI_FACT \(step): button \(apply.exists ? "\(apply.frame)" : "missing"), tab bar \(tabs.exists ? "\(tabs.frame)" : "missing")")
        }
        return reached
    }

    private func back() {
        let bar = app.navigationBars.firstMatch
        if bar.buttons.firstMatch.exists { bar.buttons.element(boundBy: 0).tap() }
    }

    private func shot(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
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
        var index = 0
        var start = text.startIndex
        while start < text.endIndex {
            let end = text.index(start, offsetBy: size, limitedBy: text.endIndex) ?? text.endIndex
            print("PREVIEW_JPEG ui-\(name) \(index + 1)/\(total) \(text[start..<end])")
            start = end
            index += 1
        }
    }

    /// U-01 (decision Fuchs 29.11.2026) as Entwurf A shows it (E30-100; A159, point 1): before the first album no ring at
    /// "0 %" and no number of suggestions but the one of "Weitere Alben"; under the trips "Deine ersten Alben" offers the
    /// preview, and "Weitere Alben" opens the list of everything that is no trip. Then the page goes back up for the steps
    /// after it.
    private func expectAlbumsWithoutARing() {
        let starter = UITestScreens.StartPage.starterSet(app)
        let offered = starter.waitUntilExists(timeout: 10)
        print(offered ? "UI_STEP_OK first albums offered: \(starter.label)"
                      : "UI_STEP_MISSING first albums offered before the first album: \(UITestScreens.StartPage.facts(app))")
        XCTAssertTrue(offered, "Before the first album the start page does not offer \"Deine ersten Alben\" (starterSet.create)")
        XCTAssertFalse(app.descendants(matching: .any)["overview.sorted"].exists, "A ring at \"0 %\" before the first album (U-01)")
        let more = app.buttons["startPage.all.more"]
        guard more.waitUntilExists(timeout: 5) else {
            print("UI_STEP_MISSING Weitere Alben: \(UITestScreens.StartPage.facts(app))")
            XCTFail("The start page has no line \"Weitere Alben\" (startPage.all.more), though the demo library has suggestions besides its trips")
            return
        }
        print("UI_FACT \(more.label)")
        UITestScreens.Cards.reach(more, in: app)
        shot("06a-albums-in-photos")
        if tap(more, "Weitere Alben") {
            // text: the list's title repeats the line that opened it (UI run 44862187776)
            let opened = app.navigationBars["Weitere Alben"].waitUntilExists(timeout: 10)
            print(opened ? "UI_STEP_OK list of Weitere Alben" : "UI_STEP_MISSING list of Weitere Alben, bar '\(screenTitle)'")
            XCTAssertTrue(opened, "\"Weitere Alben\" did not open its list")
            shot("06a2-more-albums")
            if opened { back() }
            _ = UITestWait.holds(timeout: 5) { starter.exists }
        }
        app.swipeDown(); app.swipeDown(); app.swipeDown()
    }

    private func audit(_ screen: String) {
        UITestOnboarding.clock("audit start \(screen)")
        defer { UITestOnboarding.clock("audit end \(screen)") }
        // The screen first comes to rest (a ring or count still moving after an analysis):
        // an audit of a screen in motion ends the whole test (see `UITestOnboarding`).
        // One snapshot per check (labels and frames); element addresses differ every time.
        var last = ""
        for _ in 0..<6 {
            let tree = app.debugDescription.replacing(#/0x[0-9a-f]+/#, with: "")
            if tree == last { break }
            last = tree
            // pacing: kept, "the same tree a second apart" is the condition, and the six reads
            // (not a time) bound it: on a slow Mac one read of the tree takes seconds.
            sleep(1)
        }
        // An element that changes while the audit reads the screen (a progress bar finishing)
        // makes XCTest record "Failed to get matching snapshot". That says nothing about the app,
        // so only that internal error is expected; every other failure still counts.
        let options = XCTExpectedFailure.Options()
        options.isStrict = false
        options.issueMatcher = { $0.compactDescription.contains("Failed to get matching snapshot") }
        XCTExpectFailure("The screen changed during the accessibility audit", options: options) {
            do {
                try app.performAccessibilityAudit { issue in
                    let element = issue.element
                    let frame = element.map { f in "\(Int(f.frame.minX)),\(Int(f.frame.minY)) \(Int(f.frame.width))x\(Int(f.frame.height))" } ?? "-"
                    print("A11Y_ISSUE \(screen) | type \(issue.auditType.rawValue) | \(issue.compactDescription) | label '\(element?.label ?? "-")' | \(element?.elementType.rawValue ?? 0) | id '\(element?.identifier ?? "-")' | \(frame)")
                    return true // collect everything, the report decides
                }
                print("A11Y_AUDIT_DONE \(screen)")
            } catch {
                print("A11Y_AUDIT_ERROR \(screen) \(error)")
            }
        }
    }

    /// The system photo alert, if the simulator still asks (the CI grant does not always hold).
    /// It can take several seconds to appear while it renders its photo preview.
    private func allowPhotosIfAsked() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let labels = ["Zugriff auf alle Fotos erlauben", "Allow Full Access", "Allow Access to All Photos", "Alle Fotos erlauben", "Vollzugriff erlauben"]
        var answered = false
        let done = UITestWait.holds(timeout: 25) {
            for source in [springboard, app] {
                for label in labels where source.buttons[label].exists {
                    source.buttons[label].tap()
                    print("UI_STEP_OK system photo alert")
                    answered = true
                    return true
                }
            }
            // Access was granted already: the app went on (the tabs, or "Analyse starten").
            return app.tabBars.firstMatch.exists || app.buttons["onboarding.start"].exists
        }
        if done || answered { return }
        print("UI_STEP_MISSING system photo alert")
    }

    /// A10: the notification question is declined; the app must work just the same (it only
    /// uses notifications to say that a long analysis finished while it was away).
    private func declineNotificationsIfAsked() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        // The question may not come (asked before): no failure either way.
        let declined = UITestWait.holds(timeout: 8) {
            for label in ["Nicht erlauben", "Don’t Allow", "Don't Allow"] where springboard.buttons[label].exists {
                springboard.buttons[label].tap()
                print("UI_STEP_OK notification alert declined")
                return true
            }
            return false
        }
        if declined { return }
        print("UI_FACT no notification alert")
    }

    /// Polls until `condition` held on `stableChecks` checks in a row (2 s apart).
    @discardableResult
    private func waitStable(_ what: String, timeout: TimeInterval, stableChecks: Int = 3, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        var streak = 0
        while Date() < deadline {
            let asked = Date()
            streak = condition() ? streak + 1 : 0
            UITestOnboarding.reportSlowCheck(since: asked)
            if streak >= stableChecks { return true }
            // pacing: the poll's interval, kept: "`stableChecks` in a row" means the state held
            // over that many 2 s steps (the analysis idle for about four seconds, not only between
            // two batches).
            sleep(2)
        }
        print("UI_STEP_MISSING \(what) (timeout \(Int(timeout)) s)")
        return false
    }

    /// The start page says the analysis is done ("Alle 412 Fotos analysiert", or "Analyse
    /// fertig" right after a long run: its line `analysis.summary` or `analysis.finished`) and
    /// nothing runs (no "Pause"). The Pause button first: while the analysis runs it is there,
    /// and one query answers. Queries that read the whole screen held the app's main thread for
    /// 16 to 48 s during the analysis (UI run 43979263666: each long stall began within half a
    /// second of a check of this wait); these two ask for one element each.
    private var analysisIdle: Bool {
        UITestScreens.Analysis.isIdle(app)
    }

    /// The card's progress element (one element, B1): value "120 von 412 Fotos, fertig gegen
    /// 23:40, Schritt 4 von 6, …", as (step, done, total). Read from one snapshot: the element
    /// can go away between an `exists` and reading it, and that read failed test6 (run
    /// 43743310212).
    private func analysisCount() -> (step: Int, done: Int, total: Int)? {
        guard let snapshot = try? app.descendants(matching: .any)["analysis.progress"].firstMatch.snapshot() else { return nil }
        let text = ((snapshot.value as? String) ?? "") + " " + snapshot.label
        let digits = text.replacingOccurrences(of: ".", with: "")
        guard let s = digits.firstMatch(of: #/Schritt (\d+) von \d+/#), let step = Int(s.1),
              let m = digits.firstMatch(of: #/(\d+) von (\d+) /#), let done = Int(m.1), let total = Int(m.2) else { return nil }
        return (step, done, total)
    }

    /// The card's "Details" during the analysis, for one screenshot (review P3-08: the step, the
    /// photos just looked at, whether it runs in the background and the note on town names went
    /// there from the card), then closed again. Skipped with a note when the row is not on
    /// screen: nothing here checks the analysis.
    private func lookAtAnalysisDetails() {
        let details = app.buttons["analysis.details"]
        guard details.exists, details.isHittable else {
            print("UI_FACT analysis details not on screen")
            return
        }
        details.tap()
        let sheet = app.navigationBars["So läuft die Analyse"]
        if !sheet.waitUntilExists(timeout: 10) {
            // A sheet that opens late would cover the card for the rest of the test (it reads
            // analysis.progress): it gets 10 s more and is closed like one that opened in time.
            print("UI_FACT analysis details did not open within 10 s")
            guard sheet.waitUntilExists(timeout: 10) else { return }
            print("UI_FACT analysis details opened late")
        }
        shot("60a-analysis-details")
        let done = sheet.buttons["Fertig"]
        if done.exists { done.tap() } else { app.swipeDown() }
        if !waitGone(sheet, timeout: 10) {
            app.swipeDown()
            XCTAssertTrue(waitGone(sheet, timeout: 10), "The analysis details did not close")
        }
    }

    // MARK: Setup for tests that run alone

    /// Every test except test1 may be the first on a fresh simulator: the onboarding counts as
    /// done (`-AlbumistUITestFastStart`), the demo library is created and analysed. On a
    /// simulator where that already happened this only waits until nothing runs.
    ///
    /// `test`: the test's name when a cut-off test 1 may have left the app unfinished
    /// (`completeOnboardingIfCutOff`). `extra`: the test's own launch arguments when the app is
    /// to run with them afterwards; nil leaves it as the fast start. Once a `prepare` on this
    /// simulator found the library ready (`UITestOnboarding.preparedLibrary`, bundle C 27.11.),
    /// the test's own launch comes first and is only looked at (`preparedInOwnLaunch`): nothing
    /// is tapped or repaired in it, so no onboarding, demo library or "Neu prüfen" ever runs
    /// under a test's switches or in the launch the test then uses. When anything is missing,
    /// that launch is ended and everything goes as before: the cut-off check in a launch without
    /// switches, the fast start's repair and wait, then the test's own launch. Before (full UI
    /// run 45865545486, flow-other) each of tests 3-7 launched three times: for the cut-off
    /// check (about 12 s), for `prepare` (16-25 s) and with its own arguments.
    private func prepare(_ test: String? = nil, then extra: [String]? = nil) {
        let started = Date()
        // The analysed library (rebuild stage S4): fixed results for the demo library, so the
        // preparation waits seconds; no test after `prepare` tests the analysis of this launch
        // (test6 and test4 rebuild in launches of their own).
        let fastStart = ["-AlbumistUITestFastStart", UITestOnboarding.analysedLibrary]
        if UITestOnboarding.preparedLibrary.reachedItsEnd {
            let cutOffCheck = test != nil && !UITestOnboarding.fullFlowReachedItsEnd
            if preparedInOwnLaunch(extra ?? fastStart, checkingCutOff: cutOffCheck) {
                print("UI_STEP_OK prepared")
                print("UI_FACT prepared in the test's own launch (at rest at every check), no second launch")
                print("UI_TIMING prepare \(Int(Date().timeIntervalSince(started))) s")
                return
            }
            print("UI_FACT prepare: the test's own launch was not ready at rest, prepared without its switches first")
        }
        if let test { completeOnboardingIfCutOff(test) }
        launch(fastStart)
        let noAccess = app.buttons["access.continue"]
        let welcome = app.buttons["onboarding.letsGo"]
        // The first screen: the start page, "Kein Zugriff" or the welcome screen, within the 5 s
        // the wait for "Kein Zugriff" alone had. The app picks it once when it has loaded
        // (`AppModel.phase`), so the start page never turns into one of the others and the wait
        // ends when it shows: the 5 s for "Kein Zugriff" alone ran out in every test that found
        // the start page (all but the group's first).
        _ = UITestWait.holds(timeout: 5) {
            app.tabBars.firstMatch.exists || noAccess.exists || welcome.exists
        }
        if noAccess.exists {
            // Photo access is not granted (the CI grant did not hold, or a test took it away):
            // with the introduction done the app shows "Kein Zugriff auf deine Fotos" (W4).
            noAccess.tap()
            allowPhotosIfAsked()
            // Opened once more, so the fast start runs as with access (demo library, if missing).
            launch(fastStart)
        } else if welcome.exists {
            // A first start without the fast start's introduction: the real onboarding, the
            // welcome and the access page (design wave 1).
            tap(welcome, "welcome (prepare)")
            let passed = UITestOnboarding.passAccessPage(app)
            print(passed ? "UI_STEP_OK access page (prepare)" : "UI_STEP_MISSING access page (prepare)")
        }
        // "Beispiel-Mediathek anlegen" is tapped (once) when it shows in the first 3 s of the
        // wait below (its checks at about 0 and 2 s), the 3 s its own wait had, instead of that
        // wait, which a seeded library waited out in every test. Looked for only in those 3 s:
        // while the analysis runs every query slows the app down (see `analysisIdle`); the
        // condition still says when it is there.
        let demo = button("Beispiel-Mediathek anlegen")
        let demoUntil = Date().addingTimeInterval(3)
        var demoTapped = false
        let ready = waitStable("demo library analysed", timeout: 900) {
            if !demoTapped, Date() < demoUntil, demo.exists, !anything("Beispielfotos werden angelegt").exists {
                demoTapped = true
                // Not while the first analysis still grows the page above the button (Z119); the
                // fast start may seed the library meanwhile, then there is nothing to tap.
                if UITestOnboarding.demoAtRest(app, demo, in: "prepare"), !anything("Beispielfotos werden angelegt").exists {
                    tapDemoUnlessSeeded(demo)
                }
                return false
            }
            return preparedLibraryReady(demo)
        }
        print(ready ? "UI_STEP_OK prepared" : "UI_STEP_MISSING prepared")
        XCTAssertTrue(ready, "The demo library was not created and analysed")
        if ready { UITestOnboarding.preparedLibrary.ends() }
        // Every test starts with the whole library: a trial year left on by a test before (test6
        // takes its year back at its end; when that step failed, every later test of the group
        // found "Keine Fotos aus 2026" and nothing to sort, UI run 44852630315).
        let trialYear = UITestScreens.TrialYear.shown(app)
        if trialYear.exists, tap(UITestScreens.TrialYear.allYearsButton(app), "take in all years (prepare)", timeout: 5) {
            print("UI_FACT a trial year was still on: all years taken in")
            _ = waitGone(trialYear, timeout: 20)
            _ = waitStable("analysis idle after all years (prepare)", timeout: 300) { analysisIdle }
        }
        print("UI_TIMING prepare \(Int(Date().timeIntervalSince(started))) s")
        if let extra { launch(extra) }
    }

    /// The fast start seeds the demo library by itself once the model has loaded
    /// (`UITestSwitches.didLaunch`), so the button can go between its look and the tap: UI run
    /// 46081123330 (device, load 560-780) failed test1c with "Failed to tap Button ... No matches
    /// found ... Beispiel-Mediathek anlegen" while the seeding it would have started had started.
    /// Only that miss of this button is taken as expected (non-strict) and counted as a flaky
    /// retry; the wait in `prepare` still asserts that the library is created and analysed.
    private func tapDemoUnlessSeeded(_ demo: XCUIElement) {
        final class Seen: @unchecked Sendable { var gone = false }
        let seen = Seen()
        let options = XCTExpectedFailure.Options()
        options.isStrict = false
        options.issueMatcher = { issue in
            let text = issue.compactDescription
            let match = text.contains("Failed to tap") && text.contains("No matches found") && text.contains("Beispiel-Mediathek anlegen")
            if match { seen.gone = true }
            return match
        }
        XCTExpectFailure("The fast start's own seeding took the demo button away before the tap", options: options) {
            demo.tap()
        }
        if seen.gone { print("UI_FLAKY_RETRY \(UITestWait.testID(self)) the demo button went before its tap (the fast start seeds by itself)") }
    }

    /// What `prepare` waits for: the demo library is created and analysed and nothing runs.
    private func preparedLibraryReady(_ demo: XCUIElement) -> Bool {
        analysisIdle && !anything("Beispielfotos werden angelegt").exists && !demo.exists
    }

    /// The test's own launch (`arguments`), only looked at: the overview shows (no welcome, no
    /// "Kein Zugriff"), with `checkingCutOff` no partial count (a cut-off analysis or unreadable
    /// photos: `completeOnboardingIfCutOff` repairs or fails it in a launch without switches),
    /// and `preparedLibraryReady` holds at all three checks (a failed check ends the wait after
    /// three checks, about 4 s). Nothing is tapped. False: `prepare` goes the way of before.
    private func preparedInOwnLaunch(_ arguments: [String], checkingCutOff: Bool) -> Bool {
        launch(arguments)
        let noAccess = app.buttons["access.continue"]
        let welcome = app.buttons["onboarding.letsGo"]
        _ = UITestWait.holds(timeout: 10) {
            app.tabBars.firstMatch.exists || noAccess.exists || welcome.exists
        }
        guard app.tabBars.firstMatch.exists, !noAccess.exists, !welcome.exists else { return false }
        // A trial year a test before left on: `prepare` takes in all years in its own launch.
        if UITestScreens.TrialYear.shown(app).exists { return false }
        if checkingCutOff, UITestOnboarding.partialAnalysis(app) != nil { return false }
        let demo = button("Beispiel-Mediathek anlegen")
        var unmet = false
        _ = waitStable("demo library analysed in the test's own launch", timeout: 30) {
            // With `checkingCutOff` a partial count fails every check too: the headline can draw
            // after the 3 s look above, and "180 von 246 Fotos analysiert" still says "Fotos
            // analysiert" (blind review 27.11.).
            if !unmet, !preparedLibraryReady(demo)
                || (checkingCutOff && UITestOnboarding.partialAnalysis(app, wait: 0) != nil) { unmet = true }
            // A failed check ends the wait (three checks in a row "done") instead of its time.
            return true
        }
        return !unmet
    }

    /// Two photos from the tab "Unsortiert" into a new album: opens its plan ("Anlegen").
    private func openManualPlan(_ title: String) -> Bool {
        guard tap(tabButton("Unsortiert"), "unsorted photos for \(title)") else { return false }
        let photos = app.buttons.matching(NSPredicate(format: "label MATCHES %@", ".*20[0-9][0-9].*"))
        // The first pass over the library comes before the photos (`library.preparing`): up to
        // the two seconds the fixed pause gave it, then the five below, as before.
        _ = UITestWait.holds(timeout: 2) { photos.firstMatch.exists }
        if !photos.firstMatch.waitUntilExists(timeout: 5) {
            // Everything sorted: the uncertain photos (the tab has no "Alle" since wave 1).
            UITestScreens.Unsorted.show(app, "uncertain", named: "Unsicher", "uncertain photos for \(title)")
            // Not asserted: the count below is.
            _ = UITestWait.holds(timeout: 5) { photos.count >= 2 }
        }
        guard photos.count >= 2 else {
            // Everything sorted (the full flow before it, UI run 46063808963): a photo of an album.
            print("UI_FACT \(photos.count) photos left in Unsortiert and Unsicher for \(title): a photo of an album instead")
            return UITestScreens.Albums.planNewAlbumFromAnAlbum(app, titled: title, "plan for \(title)")
        }
        guard tap(app.buttons["Auswählen"], "select photos for \(title)") else { return false }
        photos.element(boundBy: 0).tap()
        photos.element(boundBy: 1).tap()
        guard tap(button("Zu Album hinzufügen"), "add to album for \(title)") else { return false }
        var field = app.textFields["Name des neuen Albums"]
        if !field.waitUntilExists(timeout: 5) { field = app.textFields.firstMatch }
        guard tap(field, "name for \(title)") else { return false }
        field.typeText(title)
        guard tap(UITestScreens.Unsorted.createAlbum(app), "create \(title)") else { return false }
        return app.navigationBars["Vorschau"].waitUntilExists(timeout: 20)
    }

    /// Opens the plan of several suggestions as the start page offers them ("Deine ersten Alben",
    /// or the ticks of a list: "Alle auswählen", "N Alben ansehen"); a new album of two
    /// photos when nothing is left to tick.
    private func openRecommendedPlan(_ what: String) -> Bool {
        backToStartPage()
        if UITestScreens.StartPage.openPlan(app, "plan for \(what)", timeout: 10) { return true }
        print("UI_FACT nothing to tick for \(what): a new album of two photos instead")
        // Out of a list that had nothing to tick, so the tab "Reisen" shows its start page later.
        backToStartPage()
        return openManualPlan("Testalbum \(what)")
    }

    /// The plan screen shows its content, not only its bar: the start button, the unlock card,
    /// the list of albums it makes, or "Nichts zu tun" when there is no plan ("Plan wird
    /// erstellt" comes before them).
    private func planContentShown() -> Bool {
        app.buttons["plan.apply"].exists || app.staticTexts["Albumist freischalten"].exists
            || app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Diese Alben werden")).firstMatch.exists
            || app.staticTexts["Nichts zu tun"].exists
    }

    /// Applies a plan, so the history holds one; the app is started again afterwards.
    @discardableResult
    private func applyRecommended(_ what: String, relaunchWith extra: [String] = [], reinstalled: Bool = false) -> Bool {
        guard openRecommendedPlan(what), tap(app.buttons["plan.apply"], "apply plan for \(what)", timeout: 30) else { return false }
        let done = button("Rückgängig machen").waitUntilExists(timeout: 900)
        print(done ? "UI_STEP_OK plan for \(what) finished" : "UI_STEP_MISSING plan for \(what) finished")
        XCTAssertTrue(done, "The plan for \(what) did not finish")
        // pacing: kept, the app stores the finished plan (history, free albums) after the result
        // shows; no element says it is written, and the launch below ends the app.
        sleep(2)
        launch(extra)
        if reinstalled { passOnboardingAfterReinstalling() } else { startsAfterPlan(what) }
        return done
    }

    /// Albumist was deleted and installed again (`UITestSupport.isReinstalled`): it knows nothing, not even the photo access,
    /// so the user goes through the welcome screen again, and the analysis starts from nothing.
    private func passOnboardingAfterReinstalling() {
        let started = Date()
        let welcome = app.buttons["onboarding.letsGo"]
        let fresh = tap(welcome, "welcome screen after reinstalling", timeout: 30)
        XCTAssertTrue(fresh, "Installed again, Albumist did not start with its welcome screen")
        let tabs = fresh && UITestOnboarding.passAccessPage(app)
        print(tabs ? "UI_STEP_OK onboarding after reinstalling" : "UI_STEP_MISSING onboarding after reinstalling")
        XCTAssertTrue(tabs, "Installed again, the onboarding did not reach the tabs")
        print("UI_TIMING onboarding after reinstalling \(Int(Date().timeIntervalSince(started))) s")
        _ = waitStable("analysis idle after reinstalling", timeout: 300) { analysisIdle }
    }

    /// The start right after a plan: the tabs within 15 s, as every other start. UI run
    /// 44862187776 still showed "Albumist wird geladen" 56 s after the start in test 1c, and the
    /// tests after it found the trips made that 1c takes back. The wait goes on up to 120 s, so a
    /// slow start is a finding of its own with its time and picture, and the test still takes
    /// back what it made.
    private func startsAfterPlan(_ what: String) {
        let started = Date()
        let ready = app.tabBars.firstMatch.waitUntilExists(timeout: 120)
        let seconds = Date().timeIntervalSince(started)
        print("UI_TIMING tabs after the start following the plan for \(what) \(String(format: "%.1f", seconds)) s")
        guard !ready || seconds > 15 else { return }
        let loading = app.activityIndicators["Albumist wird geladen"].exists
        print("UI_FACT start after the plan for \(what): tabs \(ready), still loading \(loading), state \(app.state.rawValue)")
        shot("x-slow-start-after-plan-for-" + what.replacingOccurrences(of: " ", with: "-"))
        XCTFail("Albumist needed \(Int(seconds)) s to start after the plan for \(what)\(ready ? "" : " and did not start")")
    }

    // MARK: Tests

    /// The demo library is fully readable: the start page says "Alle N Fotos analysiert" (or
    /// "Analyse fertig" with that count in the sheet "Analyse") and no photo counts as
    /// unreadable. UI runs reported "0 von 246 Fotos analysiert" and "246 Fotos konnten noch
    /// nicht gelesen werden" for weeks without failing.
    private func assertEveryPhotoAnalysed(_ when: String, file: StaticString = #filePath, line: UInt = #line) {
        let counts = UITestScreens.Analysis.counts(app, wait: 10)
        print("UI_FACT analysis \(when): \(counts.map { "'\($0.label)' | \($0.loads)" } ?? "no line on the start page")")
        if let counts, counts.unreadable > 0 { print("UI_FACT unreadable \(when): \(counts.unreadableText)") }
        let all = counts?.complete == true && (counts?.photos ?? 0) > 0
        print(all ? "UI_STEP_OK every photo analysed \(when)" : "UI_STEP_MISSING every photo analysed \(when)")
        guard let counts else {
            XCTFail("No analysis line on the start page \(when)", file: file, line: line)
            return
        }
        XCTAssertFalse(counts.readFailed, "The analysis count could not be read \(when): \(counts.label)", file: file, line: line)
        XCTAssertGreaterThan(counts.photos, 0, "No photo counted \(when): \(counts.label)", file: file, line: line)
        XCTAssertGreaterThanOrEqual(counts.analyzed, counts.photos, "Not every demo photo analysed \(when): \(counts.label)", file: file, line: line)
        XCTAssertEqual(counts.unreadable, 0, "Demo photos unreadable \(when): \(counts.unreadableText)", file: file, line: line)
    }

    /// Set by test 1 at its start and its end; the runner keeps them for the later tests.
    /// An audit that meets a screen in motion makes XCTest record "Failed to get matching
    /// snapshot" (expected in `audit`), and that issue ends the test method: test 1 then
    /// "passed" after the overview audit having done nothing more (runs 43773339053 and
    /// 43804947107: no "A11Y_AUDIT_DONE overview", no plan applied, so test 4's backup had
    /// no history to bring back). Test 2 reports such a cut-off test 1 as a failure. The
    /// markers are files (`UITestOnboarding`): run 43816787321 lost the test runner inside
    /// test 1, and the restarted runner began with fresh static flags.

    /// The first start as a user sees it: onboarding (notifications declined), demo library,
    /// analysis, overview, starter set, suggestions, the trip list, applying and the receipt.
    func test1_FullFlow() {
        continueAfterFailure = true
        UITestOnboarding.fullFlowStarts()
        // Test 1 runs first on a freshly erased simulator (its own group in ui.yml, and a repeat
        // after a simulator failure erases it again). An issue that ends the method early (an
        // audit meeting a screen in motion) would otherwise let it pass without its later checks;
        // this replaces the check test 2 made while both ran in one job.
        let end = UITestOnboarding.fullFlow.finished
        addTeardownBlock {
            if !FileManager.default.fileExists(atPath: end.path) {
                print("UI_STEP_MISSING full flow reached its end")
                XCTFail("test1_FullFlow stopped before its end (an accessibility audit cut it off, or the test runner restarted)")
            }
        }
        launch()

        // Onboarding: a fresh simulator always starts at the welcome screen. After "Los geht’s"
        // only the access page (design wave 1, 1A: no areas page, no trial step and no question
        // about notifications; with access the analysis starts by itself).
        let letsGo = app.buttons["onboarding.letsGo"]
        let welcome = letsGo.waitUntilExists(timeout: 20)
        let welcomeAt = Date()
        if !welcome {
            print("UI_STEP_MISSING welcome screen")
            XCTFail("test1_FullFlow must start on a fresh simulator: no welcome screen, so the onboarding checks did not run")
        }
        if welcome {
            // The button is there from the start, the icon, the headline and the promises come in
            // one after the other (`WelcomePage`, about 1.2 s; no frame shows the end): at least
            // 2 s for the screenshot (UI run 45567033486 showed an empty page above the button).
            UITestWait.atLeast(2, since: welcomeAt)
            shot("01-welcome"); audit("welcome")
            tap(letsGo, "welcome")
            shot("03-access")
            // Design review W13: the access page has the system way back to the welcome.
            if app.navigationBars.buttons.firstMatch.waitUntilExists(timeout: 5) {
                back()
                let welcomeAgain = letsGo.waitUntilExists(timeout: 5)
                print(welcomeAgain ? "UI_STEP_OK onboarding back to the welcome" : "UI_STEP_MISSING onboarding back to the welcome")
                XCTAssertTrue(welcomeAgain, "Back from the access page did not return to the welcome")
                tap(letsGo, "welcome again")
            } else {
                print("UI_STEP_MISSING onboarding back button")
                XCTFail("The access page has no back button")
            }
            audit("access")
            // E30-98: nothing to choose about places, the page says what goes to Apple, and its button is ready.
            let next = app.buttons["access.continue"].exists ? app.buttons["access.continue"] : app.buttons["onboarding.start"]
            let ready = app.element(id: "access.places").exists && next.exists && next.isEnabled
            print(ready ? "UI_STEP_OK access says what goes to Apple and asks nothing" : "UI_STEP_MISSING access says what goes to Apple and asks nothing")
            XCTAssertTrue(ready, "The access page does not say what goes to Apple (access.places), or its button waits")
            let started = UITestOnboarding.passAccessPage(app)
            print(started ? "UI_STEP_OK access granted" : "UI_STEP_MISSING access granted")
            XCTAssertTrue(started, "The onboarding did not reach the tabs after the access page")
        }

        // Demo library
        let demo = button("Beispiel-Mediathek anlegen")
        if demo.waitUntilExists(timeout: 30) {
            // A fresh simulator holds only its own handful of sample photos, like many App Review
            // devices (plugin review K6): once the first analysis is done, the overview explains
            // why there is nothing to suggest and offers Albumist's sample photos (not tapped:
            // the demo library below is the bigger one).
            let hint = app.descendants(matching: .any)["overview.libraryHint"]
            let explained = hint.waitUntilExists(timeout: 120)
            print(explained ? "UI_STEP_OK empty-library hint" : "UI_STEP_MISSING empty-library hint")
            XCTAssertTrue(explained, "A nearly empty library shows no explanation")
            let offer = app.buttons["samples.add"].exists
            print(offer ? "UI_STEP_OK sample photos offered" : "UI_STEP_MISSING sample photos offered")
            XCTAssertTrue(offer, "A nearly empty library does not offer the sample photos")
            shot("05-overview-empty")
            tap(demo, "seed demo library")
            let started = Date()
            // The demo card disappears from the start page once every photo is in the library.
            let seeded = UITestOnboarding.demoLibraryCreated(app)
            XCTAssertTrue(seeded, "Demo library not created")
            print("UI_TIMING seed \(Int(Date().timeIntervalSince(started))) s")
            // A10: iOS asks about notifications only after "Bescheid sagen, wenn fertig" (3B) on
            // a long analysis. The question is declined; the app must work just the same.
            let notify = app.buttons["analysis.notify"]
            if notify.waitUntilExists(timeout: 15), tap(notify, "Bescheid sagen, wenn fertig") {
                declineNotificationsIfAsked()
                shot("05b-notify-declined")
            } else {
                print("UI_FACT no \"Bescheid sagen, wenn fertig\" during the analysis of the demo library")
            }
        } else {
            print("UI_STEP_MISSING demo button")
            XCTFail("No \"Beispiel-Mediathek anlegen\" on a fresh simulator: the empty-library checks and the seeding did not run")
        }
        let analysed = Date()
        // Seeding starts a fresh analysis; wait until it ran and the overview stays idle.
        XCTAssertTrue(waitStable("analysis finished", timeout: 1200) { analysisIdle }, "Analysis did not finish")
        print("UI_TIMING analysis \(Int(Date().timeIntervalSince(analysed))) s")
        assertEveryPhotoAnalysed("after seeding")
        // With every photo readable the suggestions reach the start page a little after the
        // analysis line says done (run 43774578089: the page changed during its audit, which
        // ended test1 there). The audit waits for them: "Deine ersten Alben" or the cards.
        let offers = Date()
        let ready = waitStable("suggestions on the start page", timeout: 180) {
            UITestScreens.StartPage.starterSet(app).exists || UITestScreens.Cards.cards(app).firstMatch.exists
        }
        print("UI_FACT suggestions on the start page \(ready) after \(Int(Date().timeIntervalSince(offers))) s")
        // The demo library holds 12 trips; "1 Reisen" was a real detection bug.
        let teaser = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Deine Welt")).firstMatch
        if teaser.waitUntilExists(timeout: 10) {
            // The number may follow the button by a moment (the quick look of A100 1c finds the button at once): up
            // to 5 s for at least 8; a real detection bug ("1 Reisen") stays red (second review of 1a-1c, M2).
            var trips = 0
            _ = UITestWait.holds(timeout: 5) {
                trips = teaser.label.firstMatch(of: #/(\d+) Reise/#).flatMap { Int($0.1) } ?? 0
                return trips >= 8
            }
            print("UI_FACT atlas \(teaser.label)")
            XCTAssertGreaterThanOrEqual(trips, 8, "Too few trips detected in the demo library: \(teaser.label)")
        }
        shot("06-overview"); audit("overview")
        app.swipeUp()
        // pacing: kept, the scroll comes to rest before the screenshot (only the picture needs
        // it; a wait for a still screen would also fail on content that changes, review).
        sleep(1)
        shot("06b-overview-areas")
        app.swipeDown(); app.swipeDown()
        expectAlbumsWithoutARing()

        // Fuchs, 14.11.: looking at the starter set and going back must not make or select
        // anything. Since wave 1 a preview holds its own picks and Back gives them back; the
        // start page offers its starter set as long as nothing is made.
        let starter = UITestScreens.StartPage.starterSet(app)
        if starter.waitUntilExists(timeout: 5) {
            let offered = starter.label
            tap(starter, "open starter set")
            let preview = app.navigationBars["Vorschau"].waitUntilExists(timeout: 20)
            print(preview ? "UI_STEP_OK starter preview opened" : "UI_STEP_MISSING starter preview opened")
            // The plan's content, not only its bar: the start button, the unlock card or the album
            // list ("Plan wird erstellt" before it). Not asserted: only the screenshot needs it.
            _ = UITestWait.holds(timeout: 20) { planContentShown() }
            if preview { expectPlanStartInReach("starter preview") }
            shot("06c-starter-plan")
            back()
            // pacing: kept, the check below says nothing was made, and it looks after the old
            // two seconds (a wait for the start page would look sooner).
            sleep(2)
            let again = starter.waitUntilExists(timeout: 5)
            print(again ? "UI_STEP_OK starter set offered again after its preview ('\(offered)' → '\(starter.label)')"
                        : "UI_STEP_MISSING starter set offered again after its preview")
            XCTAssertTrue(again, "Going back from the starter preview took the starter set away (was something made?)")
            shot("06d-back-from-starter")
        } else {
            print("UI_STEP_MISSING starter set card")
        }

        // Suggestions: the trips behind "Alle anzeigen" (the start page's shelf shows a few of them), as
        // photo cards (`suggestion.row`). Reported before wave 1: rows not tappable, a warning
        // triangle on back.
        var planOpened = false
        if UITestScreens.StartPage.openList(app, area: "trips", "open suggestions") {
            let openedAt = Date()
            // The push moves no frame at its end: at least the old second for the screenshot.
            UITestWait.atLeast(1, since: openedAt)
            shot("07-suggestions"); audit("suggestions")
            let first = suggestionRow()
            if UITestScreens.Cards.open(first, in: app, "open first suggestion") {
                // Up to the second of the old pause, then the five below, as before.
                _ = UITestWait.holds(timeout: 1) { UITestScreens.SuggestionPage.isShown(app) }
                let opened = UITestWait.holds(timeout: 5) { UITestScreens.SuggestionPage.isShown(app) }
                print(opened ? "UI_STEP_OK suggestion detail opened" : "UI_STEP_MISSING suggestion detail opened")
                XCTAssertTrue(opened, "Tapping a suggestion did not open its detail")
                shot("08-suggestion-detail"); audit("suggestion detail")
                checkTwoActionsAndMenu("suggestion")
                // The page's one filled button ("Album anlegen", "N Fotos ergänzen", …). Not
                // tapped: for a new album it makes the album at once since wave 1 (7B).
                let main = app.buttons["proposal.create"]
                print(main.exists ? "UI_FACT suggestion's main button '\(main.label)'" : "UI_STEP_MISSING suggestion's main button")
                XCTAssertTrue(main.exists, "The suggestion's page has no main button (proposal.create)")
                // Design review D3: every photo of a suggestion is a named button (its date), so
                // VoiceOver and Voice Control can pick photos to take out. On the page itself by
                // day since wave 1, below the cover: built once they come near.
                let photo = UITestScreens.SuggestionPage.photoInReach(app)
                let named = photo.map { $0.label.range(of: "20[0-9][0-9]", options: .regularExpression) != nil } ?? false
                print(named ? "UI_STEP_OK suggestion photos are named buttons (\(photo?.label ?? ""))" : "UI_STEP_MISSING suggestion photos are named buttons")
                XCTAssertTrue(named, "The photos of a suggestion are not buttons named by their date")
                if let photo, named, tap(UITestScreens.SuggestionPage.selectPhotos(app), "select photos of the suggestion", timeout: 5) {
                    // The bottom bar with "N aus Vorschlag entfernen" took the place of the page's bar.
                    let picked = UITestScreens.SuggestionPage.photoInReach(app) ?? photo
                    picked.tap()
                    XCTAssertTrue(picked.isSelected, "A selected photo does not report the selected trait")
                    shot("08a-suggestion-photos"); audit("suggestion photos")
                    tap(UITestScreens.SuggestionPage.endSelection(app), "end photo selection")
                }
                back()
                let list = suggestionRow().waitUntilExists(timeout: 5)
                print(list ? "UI_STEP_OK back to suggestions" : "UI_STEP_MISSING back to suggestions")
                XCTAssertTrue(list, "Back from a suggestion did not return to the list")
                shot("08b-back-to-list")
            }
            // "Auswählen" as in Photos (decision 9 of 18.11., in place of the basket): ticks,
            // "Alle auswählen", then "N Alben ansehen" opens the preview of the ticked ones.
            let card = suggestionRow()
            let cardHeight = card.exists ? card.frame.height : 0
            let selecting = UITestScreens.SuggestionList.select(app, "select suggestions")
            print(selecting ? "UI_STEP_OK select suggestions" : "UI_STEP_MISSING select suggestions")
            XCTAssertTrue(selecting, "The list of trips offers no \"Auswählen\" with \"Alle auswählen\"")
            if selecting, tap(app.buttons["suggestions.selectAll"], "accept all trips") {
                let create = UITestScreens.SuggestionList.createSelected(app)
                UITestWait.until("\"N Alben ansehen\" offered for the ticked trips", timeout: 5) { create.exists && create.isEnabled }
                // Ticking, a card keeps its size: its button's place says "Ausgewählt" (Fuchs' iPhone, 16.12.2026, Z237:
                // an empty band stood there; the screenshot below shows it).
                if cardHeight > 0, card.exists {
                    print("UI_FACT card height \(Int(cardHeight)) before ticking, \(Int(card.frame.height)) ticked")
                    XCTAssertEqual(card.frame.height, cardHeight, accuracy: 4, "A card changed its size while the list ticks (Z237)")
                }
                shot("09-accepted")
                planOpened = tap(create, "open plan", timeout: 20)
            }
        } else {
            print("UI_STEP_MISSING open suggestions")
            XCTFail("Missing: open suggestions (\"Alle anzeigen\" of the trips on the start page)")
        }

        // Apply
        if planOpened {
            let shownAt = Date()
            // The plan names every album it will make, not only the counts.
            let list = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Diese Alben werden")).firstMatch
            // The plan's content before the audit, not only its bar (second review of C2): the
            // start button, the unlock card or the album list; and at least the old 3 s.
            UITestWait.until("plan screen shown", timeout: 30) {
                app.buttons["plan.apply"].exists || app.staticTexts["Albumist freischalten"].exists || list.exists
            }
            UITestWait.atLeast(3, since: shownAt)
            expectPlanStartInReach("plan")
            shot("10-plan"); audit("plan")
            print(list.waitUntilExists(timeout: 5) ? "UI_STEP_OK plan lists albums" : "UI_STEP_MISSING plan lists albums")
            if list.exists {
                app.swipeUp()
                // pacing: kept, the scroll comes to rest before the screenshot, and after the
                // swipe back before the tap on "Jetzt anlegen" measures its place.
                sleep(1)
                shot("10a-plan-albums")
                app.swipeDown()
                // pacing: kept (as above)
                sleep(1)
            }
            if tap(app.buttons["plan.apply"], "apply plan", timeout: 30) {
                let applied = Date()
                // Mid-show frames of "photos fly into albums".
                // pacing: kept, the screenshots are meant to fall 1.1 s and 2 s into the show
                usleep(1_100_000); shot("10b-show")
                // pacing: kept (as above)
                usleep(900_000); shot("10c-show")
                XCTAssertTrue(button("Rückgängig machen").waitUntilExists(timeout: 900), "Plan did not finish")
                print("UI_TIMING apply \(Int(Date().timeIntervalSince(applied))) s")
                // pacing: kept, the result card fades and scales in after the show (PlanReviewView);
                // a fade moves no frame and no element says it is done.
                sleep(1)
                shot("11-result"); audit("result")
                // The change receipt: what really changed, from the execution journal.
                let receipt = app.buttons["result.receipt"]
                if !receipt.isHittable {
                    app.swipeUp()
                    // pacing: kept, the scroll comes to rest before the tap measures the button's place
                    sleep(1)
                }
                if tap(receipt, "open change receipt", timeout: 10) {
                    // The receipt loads after the screen opens (an empty list until then); its share
                    // button comes with the loaded receipt. Not asserted: the check below is.
                    _ = UITestWait.holds(timeout: 20) { app.buttons["Liste teilen"].exists }
                    let checked = anything("Kein Original gelöscht").waitUntilExists(timeout: 5)
                    print(checked ? "UI_STEP_OK receipt shows originals untouched" : "UI_STEP_MISSING receipt shows originals untouched")
                    shot("11a-receipt"); audit("receipt")
                    app.swipeUp()
                    // pacing: kept, the scroll comes to rest before the screenshot
                    sleep(1)
                    shot("11b-receipt-albums")
                    back()
                    // Back on the result: its receipt button can be tapped (not asserted: the way
                    // back below does not need it).
                    _ = UITestWait.holds(timeout: 5) { receipt.exists && receipt.isHittable }
                }
            }
            // Back past the list of trips to the start page (not asserted: test 1 ends here).
            backToStartPage()
        }

        print("UI_FACT notifications declined, the app went on: \(app.state == .runningForeground)")
        // The end of test 1 itself: since the split into 1b-1d (which run in "other flows", on
        // another simulator) the marker was written at the end of 1d, so test 1's teardown
        // check failed every run of the full-flow group (UI run 43964816778).
        UITestOnboarding.fullFlowFinished()
        print("UI_STEP_OK full flow reached its end")
    }

    /// The swipes the photo viewer must follow (A12): XCTest's quick flick, a finger's swipe
    /// from the right edge to the left third at a finger's pace, drifting down a little as a
    /// thumb does, and a thumb that rests 0.2 s first, under the Live Photo press's 0.3 s
    /// (`LivePress`), then swipes quickly (Z9).
    private func viewerSwipes() -> [(String, () -> Void)] {
        let finger = {
            let from = self.app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
            let to = self.app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.53))
            from.press(forDuration: 0.02, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0)
        }
        let resting = {
            let from = self.app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
            let to = self.app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.5))
            from.press(forDuration: 0.2, thenDragTo: to, withVelocity: .fast, thenHoldForDuration: 0)
        }
        return [("flick", { self.app.swipeLeft() }), ("finger", finger), ("resting", resting)]
    }

    /// The app's record of this class's launches (`-AlbumistUITestProgressLog`): in the runner's
    /// temporary folder, which the simulator's app writes to, anew at each launch (`launch`).
    static var viewerRecord: String { NSTemporaryDirectory() + "viewer-gesture-record.txt" }

    /// What the photo view saw around a swipe without effect (Z9: the first flick of UI run
    /// 46179044148 left photo 1 on screen, the next ones went through): the app's marks of the
    /// last 10 s ("viewer gesture …": when the view appeared, the pull down and the Live Photo
    /// press beginning and ending, the pages held still, each page change; since Z179 also the
    /// touch down, the pages' own pan and where the pages came to rest, `PagerPanRecord`), each
    /// with its time from the swipe's start on the app's clock. No mark of a page change says the
    /// pages never followed the touch; a pull or a press that began says which gesture had it.
    /// XCTest waits for the app to be idle before it touches, so the touch lies between the start
    /// and the moment its call returned (`returnedAt`). Also for the first flick that went
    /// through, to set beside one that did not (Z179).
    private func explainSwipe(_ swipe: String, swipedAt: Date, returnedAt: Date) {
        guard let marks = UITestAppRecord.marks(at: Self.viewerRecord, since: swipedAt.addingTimeInterval(-10), prefix: "viewer gesture") else {
            print("UI_FACT viewer \(swipe): no record of the app's gestures at \(Self.viewerRecord)")
            return
        }
        print("UI_FACT viewer \(swipe): XCTest's swipe returned at " + String(format: "%+.2f", returnedAt.timeIntervalSince(swipedAt)) + " s")
        if marks.isEmpty { print("UI_FACT viewer \(swipe): the app marked no gesture in the last 10 s") }
        for mark in marks {
            let offset = String(format: "%+.2f", mark.time - swipedAt.timeIntervalSince1970)
            print("UI_FACT viewer \(swipe): the app saw '\(mark.text)' at \(offset) s")
        }
    }

    /// Atlas, library, albums and search on the analysed demo library.
    /// No audits of atlas, country, share card, library, photo, albums and search here: their
    /// audit here only printed findings, and `AccessibilityUITests` audits the same screens and
    /// fails on findings (docs/TEST_PLAN.md, "UI-Tests: Dauer und Verlagerung").
    /// Every swipe in the photo viewer goes to the next photo (iPhone, Build 41, 26.11.: "reagiert
    /// teilweise nicht auf Weiterwischen, erst beim 3.–4. Mal"). Four swipes, each must move the
    /// position ("viewer.position", its value "n von m") within 2 s; a swipe without effect is counted and
    /// fails the test, never repeated. Back to the first photo afterwards. Then the same with
    /// swipes as a finger makes them (A12): slower, a little downwards; XCTest's own `swipeLeft`
    /// is a quick flick, and those always went through in the simulator while the iPhone missed
    /// every second or third swipe.
    /// Then a thumb that rests a moment first (Z9). A swipe without effect prints what the app saw
    /// of it (`explainSwipe`).
    private func swipesGoToTheNextPhoto() {
        let position = app.descendants(matching: .any)["viewer.position"]
        guard position.waitUntilExists(timeout: 5) else {
            XCTFail("The photo viewer shows no position")
            return
        }
        func number() -> Int? {
            UITestScreens.viewerPosition(position).flatMap { Int($0.replacingOccurrences(of: ".", with: "").prefix { $0.isNumber }) }
        }
        let label = UITestScreens.viewerPosition(position) ?? ""
        let total = Int(label.components(separatedBy: " von ").last?.replacingOccurrences(of: ".", with: "") ?? "") ?? 0
        let began = Date()
        defer { print("UI_TIMING viewer swipes \(String(format: "%.1f", Date().timeIntervalSince(began))) s") }
        let swipes = min(4, max(total - (number() ?? 1), 0))
        XCTAssertGreaterThan(swipes, 0, "No photo to swipe to in the viewer ('\(label)')")
        // The position of a page whose photo shows; a page still loading carries none, so wait
        // for it instead of reading "no number" as photo 0.
        func shown() -> Int? {
            var value: Int?
            _ = UITestWait.holds(timeout: 3, interval: 0.1) { value = number(); return value != nil }
            return value
        }
        let start = shown() ?? 1
        for (kind, swipe) in viewerSwipes() {
            var missed: [Int] = []
            for index in stride(from: 1, through: swipes, by: 1) {
                guard let before = shown() else {
                    XCTFail("The photo viewer shows no position before \(kind) swipe \(index)")
                    return
                }
                let swipedAt = Date()
                swipe()
                let returnedAt = Date()
                let moved = UITestWait.holds(timeout: 2, interval: 0.1) { (number() ?? before) > before }
                print("UI_FACT viewer \(kind) swipe \(index): \(before) -> \(number() ?? -1) after \(Int(Date().timeIntervalSince(swipedAt) * 1000)) ms")
                if !moved {
                    missed.append(index)
                    explainSwipe("\(kind) swipe \(index)", swipedAt: swipedAt, returnedAt: returnedAt)
                } else if kind == "flick", index == 1 {
                    // Z179: what a flick that went through looks like in the app's record, beside one that did not.
                    explainSwipe("\(kind) swipe \(index)", swipedAt: swipedAt, returnedAt: returnedAt)
                }
            }
            print(missed.isEmpty ? "UI_STEP_OK every \(kind) swipe goes to the next photo" : "UI_STEP_MISSING \(kind) swipes without effect: \(missed)")
            XCTAssertTrue(missed.isEmpty, "\(missed.count) of \(swipes) \(kind) swipes in the photo viewer did not go to the next photo: \(missed)")
            // Back to where the swipes began, so the next kind has as many photos to go to. Not
            // what is tested: a back swipe may be tried again.
            for _ in 0..<(swipes * 2) {
                guard let now = shown(), now > start else { break }
                app.swipeRight()
                _ = UITestWait.holds(timeout: 2, interval: 0.1) { (number() ?? now) < now }
            }
            XCTAssertEqual(shown(), start, "The photo viewer did not come back to photo \(start) after the \(kind) swipes")
        }
    }

    func test1b_AtlasLibrarySearch() {
        continueAfterFailure = true
        prepare()
        // Travel atlas: since A43 the card "Deine Welt" opens the map, and its "Alle Länder als
        // Liste" the atlas with the list of countries (the map itself: WorldMapUITests).
        if tap(app.buttons["startPage.atlas"], "open Deine Welt", timeout: 30),
           tap(app.buttons["worldmap.countryList"], "open atlas", timeout: 30) {
            UITestWait.appears(app.navigationBars["Reise-Atlas"], "atlas screen", timeout: 30)
            // pacing: the map draws its tiles for the screenshot (the screen is there)
            sleep(3)
            shot("12-atlas")
            app.swipeUp()
            // pacing: kept, the scroll comes to rest before the screenshot
            sleep(1)
            shot("12b-atlas-list")
            // A country opens its photos (list row; the map does the same for sighted users).
            let italy = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Italien")).firstMatch
            if tap(italy, "open country", timeout: 10) {
                let opened = app.navigationBars["Italien"].waitUntilExists(timeout: 5)
                print(opened ? "UI_STEP_OK country photos opened" : "UI_STEP_MISSING country photos opened")
                XCTAssertTrue(opened, "Tapping a country did not open its photos")
                let photos = app.buttons.matching(NSPredicate(format: "label MATCHES %@", ".*20[0-9][0-9].*")).count
                print("UI_FACT country photos \(photos)")
                XCTAssertGreaterThan(photos, 5, "The country screen shows no photos")
                // pacing: kept, the photo colour behind the country's title loads and fades in
                // before the screenshot; no element and no frame shows it.
                sleep(1)
                shot("12c-country")
                back()
            }
            let shareAtlas = app.buttons["Reise-Atlas teilen"]
            // Back on the atlas: its share button in the bar can be tapped (not asserted: the
            // tap below says it).
            _ = UITestWait.holds(timeout: 10) { shareAtlas.exists && shareAtlas.isHittable }
            if tap(shareAtlas, "share atlas") {
                let shownAt = Date()
                // The card itself (its preview and the share button), and at least the old 3 s:
                // the outlines and the cover load after the sheet is shown (second review of C2).
                UITestWait.appears(button("Fertig"), "share card with its done button", timeout: 20)
                UITestWait.appears(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Vorschau des Teilen-Bilds")).firstMatch,
                                   "share card preview", timeout: 20)
                UITestWait.atLeast(3, since: shownAt)
                shot("13-share-card")
                tap(button("Fertig"), "close share")
                // pacing: kept, the sheet slides away before the navigation bar answers again
                sleep(2)
            }
            back()
            // Back on the start page: the tab "Unsortiert" can be tapped (not asserted: the tab
            // below is looked for either way).
            let libraryTab = app.tabBars.buttons["Unsortiert"]
            _ = UITestWait.holds(timeout: 10) { libraryTab.exists && libraryTab.isHittable }
        }

        // The tab "Unsortiert" (6B: the library's tab of before)
        if tap(tabButton("Unsortiert"), "library tab") {
            let photo = app.buttons.matching(NSPredicate(format: "label MATCHES %@", ".*20[0-9][0-9].*")).firstMatch
            // pacing: kept, the thumbnails draw into their places before the screenshot; the
            // first button is there before them (review).
            sleep(2)
            shot("14-library")
            // After the plan ran, "Unsortiert" can be empty: the uncertain photos instead (the tab
            // shows no sorted photos since wave 1, those are in Photos' albums).
            if !photo.waitUntilExists(timeout: 3), UITestScreens.Unsorted.show(app, "uncertain", named: "Unsicher", "uncertain photos") {
                let sortedAt = Date()
                // The uncertain photos (not asserted: the tap on one below is), and their
                // thumbnails drawn for the screenshot: at least the old two seconds.
                _ = UITestWait.holds(timeout: 5) { photo.exists }
                UITestWait.atLeast(2, since: sortedAt)
                shot("14b-library-sorted")
            }
            // Nothing left in "Offen" and "Unsicher" (A102): the photos of a country, as a user
            // gets them back (not asserted: the tap on one below is).
            if !photo.exists { _ = unsortedPhotosOfACountry(photo) }
            // Design review W11/W12: a tap opens the photo large, its details behind "i",
            // and a pull down closes it, as in Photos.
            if tap(photo, "open photo") {
                let openedAt = Date()
                let info = app.buttons["viewer.info"]
                // The viewer with its "i" free to tap, and the photo itself rather than its
                // spinner ("Foto wird geladen"; only one on screen counts, the pages beside it
                // load their own). Not asserted: the tap below is, and only the screenshot needs
                // the photo.
                let spinners = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Foto wird geladen"))
                _ = UITestWait.holds(timeout: 10) {
                    guard info.exists && info.isHittable else { return false }
                    let screen = app.frame
                    for spinner in spinners.allElementsBoundByIndex {
                        // A snapshot, not `frame`: a spinner that went away meanwhile is no failure.
                        if let seen = try? spinner.snapshot(), screen.contains(CGPoint(x: seen.frame.midX, y: seen.frame.midY)) {
                            return false
                        }
                    }
                    return true
                }
                // The photo zooms out of its thumbnail (no frame shows the end): at least the old 2 s.
                UITestWait.atLeast(2, since: openedAt)
                shot("15-photo-viewer")
                if tap(info, "photo info") {
                    let infoAt = Date()
                    let detailClose = app.buttons["detail.close"]
                    // The info sheet with its close button free to tap (not asserted: the tap is),
                    // and at least the old second for the sheet to slide up for the screenshot.
                    _ = UITestWait.holds(timeout: 10) { detailClose.exists && detailClose.isHittable }
                    UITestWait.atLeast(1, since: infoAt)
                    shot("15a-photo-detail")
                    tap(detailClose, "close photo info")
                    // The sheet has gone, so the pull below reaches the viewer (not asserted: the
                    // viewer's close is).
                    _ = UITestWait.holds(timeout: 10) { !detailClose.exists }
                }
                swipesGoToTheNextPhoto()
                let close = app.buttons["viewer.close"]
                // A short, calm pull of 115 pt, as a thumb closes a photo in Photos (Z9): UI run
                // 46245906671 pulled a video 140 pt and it sprang back, as the app lost the first
                // 23 pt and asked for more than 120. XCTest's swipeDown is far longer than that.
                // 115 pt closes only when the whole pull counts (100 pt), and never by the old rule.
                // The finger rests 0.3 s at the end before it lifts, as a thumb does: under load the app saw only
                // 96 of the 115 pt when it lifted at once (Z118, UI run 47361529544: "pull began at 0,4", "ended at
                // 0,96", XCTest stalled 32 s after the pull), so the last moves had not reached it.
                let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
                let pulledAt = Date()
                from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 115)),
                           withVelocity: .slow, thenHoldForDuration: 0.3)
                let closed = waitGone(close, timeout: 5)
                print(closed ? "UI_STEP_OK pull down closes the photo" : "UI_STEP_MISSING pull down closes the photo")
                XCTAssertTrue(closed, "Pulling the photo down 115 pt did not close it")
                if !closed { explainSwipe("photo pull", swipedAt: pulledAt, returnedAt: Date()) }
                if !closed { closeViewerIfOpen() }
            }
            if tap(button("Auswählen"), "select mode") {
                let photos = app.buttons.matching(NSPredicate(format: "label MATCHES %@", ".*20[0-9][0-9].*"))
                if photos.count >= 2 { photos.element(boundBy: 0).tap(); photos.element(boundBy: 1).tap() }
                // Review P3-01 = G3-04: while selecting, the tab bar is gone and the actions are in
                // the system bottom bar, free to tap (a bar of its own floated above the tab bar).
                let add = button("Zu Album hinzufügen")
                // Before the screenshot without failing, at most the old second (the same is
                // asserted right after it with its own 5 s).
                _ = UITestWait.holds(timeout: 1) { add.exists && add.isHittable && !tabBarHittable() }
                shot("16-selection")
                UITestWait.until("library actions free to tap while selecting", timeout: 5) {
                    add.exists && add.isHittable && !tabBarHittable()
                }
                if tap(button("Zu Album hinzufügen"), "add to album") {
                    let addAt = Date()
                    let closeAdd = button("Schließen")
                    // The sheet with its close button free to tap (the audit then waits for a
                    // still tree itself). Not asserted: the tap below is.
                    _ = UITestWait.holds(timeout: 10) { closeAdd.exists && closeAdd.isHittable }
                    // The sheet slides up (no frame shows the end): at least the old 2 s.
                    UITestWait.atLeast(2, since: addAt)
                    shot("17-add-to-album"); audit("add to album")
                    tap(button("Schließen"), "close add")
                }
                tap(button("Abbrechen"), "end selection")
            }
            ignoreAndUndo()
        }

        // Albums. Until 20.11. this used the albums DeviceConditionUITests 05, 07 and 08 left on
        // the simulator of the same group; since they run in "device-flows" (UI run 44777850189:
        // "Missing: open an album" on an empty tab), the test makes its own, as test3 does.
        ensureAlbum(for: "the album check")
        if tap(tabButton("Alben"), "albums tab") {
            // Design review W12: an album shows all its photos, and each opens large.
            // An album with photos: an empty one has none to open.
            let album = app.buttons.matching(NSPredicate(format: "label MATCHES %@", "(.*[^0-9.])?[1-9][0-9.]* Fotos?")).firstMatch
            // pacing: kept, the album covers draw before the screenshot; the first row is there
            // before them (review).
            sleep(2)
            shot("18-albums")
            if tap(album, "open an album", timeout: 5) {
                let photo = app.buttons["album.photo"].firstMatch
                if tap(photo, "open a photo of the album", timeout: 10) {
                    let viewer = app.buttons["viewer.close"].waitUntilExists(timeout: 5)
                    print(viewer ? "UI_STEP_OK album photo opens large" : "UI_STEP_MISSING album photo opens large")
                    XCTAssertTrue(viewer, "A photo of an album does not open")
                    shot("18a-album-photo")
                    closeViewerIfOpen()
                }
                back()
                // Back on the albums: the album's photos are gone (not asserted).
                _ = UITestWait.holds(timeout: 5) { !app.buttons["album.photo"].firstMatch.exists }
            }
        }

        // Search (DS-12a), as the owner chose it on 25.11.2026 ("Runder Knopf, Suche bleibt"):
        // the round button shows the page and its field, and the keyboard comes only when the
        // field is tapped. What the search understands is SearchUITests'.
        if tap(searchTabButton(), "search tab") {
            let field = app.searchFields.firstMatch
            UITestWait.appears(field, "search field shown", timeout: 10)
            UITestWait.never("no keyboard before the search field is tapped", for: 1) { app.keyboards.firstMatch.exists }
            shot("19-search-empty")
            if field.exists {
                field.tap()
                field.typeText("Rom")
                // The search's answer before the screenshot: its chips, results or empty state
                // (SearchView sets them together), then the screen at rest.
                let answer = app.descendants(matching: .any)
                    .matching(NSPredicate(format: "identifier IN %@", ["search.token", "search.ignored", "search.result", "search.empty"])).firstMatch
                UITestWait.appears(answer, "search answered 'Rom'", timeout: 10)
                UITestWait.screenAtRest(app, "search 'Rom' at rest")
                shot("20-search-rom")
                videoPlaysInThePhotoView(searchingIn: field)
            }
        }
    }

    /// Undo of a plan from "Verlauf und Rückgängig" (in the tab "Alben" since 5C, no longer in
    /// the settings): one question from iOS, everything gone. In between Albumist is deleted and installed again (A173,
    /// E30-108): the history and the undo are there by themselves, without a question. How that is played here, and what only
    /// the keychain proof shows: `UITestReinstall.swift`.
    func test1c_UndoFromHistory() {
        continueAfterFailure = true
        let remembers = [UITestOnboarding.analysedLibrary, "-AlbumistUITestAlbumMemory"]
        prepare(then: ["-AlbumistUITestFastStart"] + remembers)
        applyRecommended("undo", relaunchWith: remembers + ["-AlbumistUITestReinstalled"], reinstalled: true)
        // History and undo
        if tap(tabButton("Alben"), "albums tab") {
            let albumsAt = Date()
            let historyButton = UITestScreens.Albums.historyRow(app)
            // The tab with its row "Verlauf und Rückgängig" (not asserted: the tap is), and
            // at least the old second for the tab to draw for the screenshot.
            _ = UITestWait.holds(timeout: 10) { historyButton.exists }
            UITestWait.atLeast(1, since: albumsAt)
            shot("21-albums")
            // Design review W16: history and undo on their own screen.
            let history = tap(historyButton, "open history and undo", timeout: 5)
            let row = app.buttons["history.row"].firstMatch
            if history {
                let historyAt = Date()
                // The history with its newest row free to tap (not asserted: the tap is), and
                // at least the old second for the push to end for the screenshot.
                _ = UITestWait.holds(timeout: 10) { row.exists && row.isHittable }
                UITestWait.atLeast(1, since: historyAt)
                shot("21h-history")
                print(row.exists ? "UI_STEP_OK history after reinstalling" : "UI_STEP_MISSING history after reinstalling")
                XCTAssertTrue(row.exists, "Deleted and installed again, Albumist forgot its changes (A173)")
            }
            // U-12: the row's swipe offers "Rückgängig machen" with the receipt's question; cancelled,
            // nothing changes and the receipt below still offers the undo.
            if history && row.exists { expectRowSwipeAsksBeforeUndo(row) }
            // A history row opens the plan's change receipt; undo lives there.
            let opened = history && tap(row, "history row opens receipt", timeout: 10)
            let undo = app.buttons["receipt.undo"]
            if opened {
                let receiptAt = Date()
                // The receipt loads after the screen opens (an empty list until then): its
                // share button comes with it. Not asserted: the undo below is. At least the
                // old two seconds for the push to end for the screenshot.
                _ = UITestWait.holds(timeout: 20) { app.buttons["Liste teilen"].exists || undo.exists }
                UITestWait.atLeast(2, since: receiptAt)
                shot("21a-history-receipt")
            }
            if opened && !undo.exists {
                // Up to 10 swipes: since design wave 3 (DS-15) each album row has a 72 pt cover,
                // about 36 pt more per row, and the demo plan lists 12 albums.
                var more = 0
                while !undo.exists && more < 10 { app.swipeUp(); more += 1 }
            }
            if opened, tap(undo, "undo in receipt", timeout: 10) {
                // Another "Rückgängig machen" (the result card further back) can exist in
                // the hierarchy; tap the one in the dialog that is really on screen.
                let dialog = app.staticTexts["Diese Änderungen rückgängig machen?"].waitUntilExists(timeout: 5)
                print(dialog ? "UI_STEP_OK undo dialog" : "UI_STEP_MISSING undo dialog")
                shot("21b-undo-dialog")
                let confirms = app.buttons.matching(identifier: "Rückgängig machen").allElementsBoundByIndex
                print("UI_FACT undo confirm buttons \(confirms.count), hittable \(confirms.filter(\.isHittable).count)")
                if let confirm = confirms.first(where: \.isHittable) {
                    confirm.tap()
                    print("UI_STEP_OK confirm undo")
                } else {
                    print("UI_STEP_MISSING confirm undo")
                }
                // iOS asks before an app deletes albums. All albums go in one request, so
                // this must be one question, not one per album.
                let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
                var questions = 0
                let end = Date().addingTimeInterval(40)
                while Date() < end {
                    let alert = springboard.alerts.firstMatch
                    if alert.waitUntilExists(timeout: 3) {
                        if questions == 0 { shot("22-delete-question") }
                        let delete = alert.buttons.matching(NSPredicate(format: "label IN %@", ["Delete", "Löschen"])).firstMatch
                        if delete.exists {
                            delete.tap()
                            questions += 1
                            // pacing: kept, the count of questions looks for a second one
                            // after the old two seconds (the check is that there is none).
                            sleep(2)
                        } else { break }
                    } else if app.staticTexts["Rückgängig gemacht"].exists {
                        break
                    }
                }
                print("UI_FACT undo questions \(questions)")
                XCTAssertLessThanOrEqual(questions, 1, "Undo asked more than once before deleting albums")
                let undone = app.staticTexts["Rückgängig gemacht"].waitUntilExists(timeout: 30)
                print(undone ? "UI_STEP_OK undo finished" : "UI_STEP_MISSING undo finished")
                if !undone {
                    for alert in app.alerts.allElementsBoundByIndex { print("UI_FACT app alert \(alert.label)") }
                    shot("22-undo-not-finished")
                }
                XCTAssertTrue(undone, "Undo did not finish")
                // The receipt now ends with what the undo removed: swiped down to it, up to 6
                // times (the rows are taller since DS-15; two swipes were enough before).
                let removedSection = anything("Entfernte Alben und Ordner")
                var down = 0
                while !removedSection.exists && down < 6 { app.swipeUp(); down += 1 }
                // pacing: kept, the scroll comes to rest before the screenshot, and the reloaded
                // receipt's rows are read right after it (one of them must not be there).
                sleep(1)
                shot("22-after-undo")
                // "Rückgängig gemacht" is also the section title of a partial undo; on the
                // first real iPhone nothing was taken back and the test would not have
                // noticed (15.11.). Everything must be gone.
                let partial = anything("Nicht alles ließ sich rückgängig machen").exists || anything("teilweise rückgängig").exists
                let removedRow = anything("Entfernte Alben und Ordner").exists
                print(!partial && removedRow ? "UI_STEP_OK undo took back everything" : "UI_STEP_MISSING undo took back everything (partial \(partial), removed row \(removedRow))")
                XCTAssertFalse(partial, "Undo was only partial")
                XCTAssertTrue(removedRow, "Undo removed no albums or folders")
            }
            if opened {
                back()
                // Back on the history: its row can be tapped (not asserted: the way back goes on).
                _ = UITestWait.holds(timeout: 5) { row.exists && row.isHittable }
            }
            if history {
                back()
                // Back on the tab "Alben" (not asserted: the test ends here).
                _ = UITestWait.holds(timeout: 10) { !app.navigationBars["Verlauf und Rückgängig"].exists }
            }
        }
    }

    /// A history row swiped from the trailing edge shows `history.row.undo` (U-12). Its tap asks
    /// the receipt's question; closing it without an answer leaves the plan and the list as they
    /// are. The row is closed again so that its tap opens the receipt.
    private func expectRowSwipeAsksBeforeUndo(_ row: XCUIElement) {
        // The list before the swipe: a destructive role took the swiped row away, and the steps
        // after it went on with the next change (second check of U-12, M2).
        let rows = app.buttons.matching(identifier: "history.row")
        let count = rows.count
        let label = row.label
        row.swipeLeft()
        // text: "Rückgängig machen" finds the swipe action where the identifier does not reach it.
        let undo = app.buttons.matching(NSPredicate(format: "identifier == %@ OR label == %@",
                                                    "history.row.undo", "Rückgängig machen")).firstMatch
        let offered = undo.waitUntilExists(timeout: 5)
        print(offered ? "UI_STEP_OK history row swipe offers undo" : "UI_STEP_MISSING history row swipe offers undo")
        XCTAssertTrue(offered, "A history row's swipe offers no \"Rückgängig machen\" (U-12)")
        guard offered, tap(undo, "undo from the history row", timeout: 5) else {
            row.swipeRight()
            return
        }
        let question = app.staticTexts["Diese Änderungen rückgängig machen?"] // text: the receipt's question, word for word
        let asked = question.waitUntilExists(timeout: 15)
        print(asked ? "UI_STEP_OK history row asks before undo" : "UI_STEP_MISSING history row asks before undo")
        XCTAssertTrue(asked, "The history row's undo did not ask first")
        if asked { _ = settled(question, "history row undo question", tappable: false) }
        shot("21i-history-row-undo-question")
        // Its "Abbrechen", or on iOS 26 the popover's surroundings (smoke run 46552206215: no hittable "Abbrechen").
        let gone = closeDialog(question, "history row undo question")
        XCTAssertTrue(gone, "The undo question stayed after closing it without an answer")
        // The tap closed the swipe; should it still be open, close it.
        if undo.exists && undo.isHittable { row.swipeRight() }
        _ = UITestWait.holds(timeout: 5) { !undo.exists && row.isHittable }
        let kept = UITestWait.holds(timeout: 5) { rows.count == count && row.label == label }
        print(kept ? "UI_STEP_OK history row stays after its question" : "UI_STEP_MISSING history row stays after its question")
        XCTAssertTrue(kept, "The history changed after the row's undo question: \(rows.count) of \(count) rows, first \"\(row.label)\"")
    }

    /// Reise-Werkstatt: split a trip and merge it again, then take the changes back in the
    /// settings.
    func test1d_TripWorkshop() {
        continueAfterFailure = true
        prepare()
        let trips = app.navigationBars["Deine Reisen"]
        // The trips behind "Alle anzeigen" of their shelf on the start page.
        if UITestScreens.StartPage.openList(app, area: "trips", "open travel area for workshop", timeout: 10) {
            // The trips list with its cards, before the workshop scrolls it. Not asserted: the
            // workshop's taps are.
            _ = UITestWait.holds(timeout: 10) { trips.exists && suggestionRow().exists }
            tripWorkshop()
            // Back on the start page: its settings button can be tapped (not asserted: the tap is).
            backToStartPage()
            let settingsButton = app.buttons["Einstellungen"]
            _ = UITestWait.holds(timeout: 10) { settingsButton.exists && settingsButton.isHittable }
        } else {
            print("UI_STEP_MISSING open travel area for workshop")
            XCTFail("Missing: open travel area for workshop (\"Alle anzeigen\" of the trips on the start page)")
        }
        // The trip changes from the workshop can be taken back in the settings.
        if tap(app.buttons["Einstellungen"], "settings for trip reset") {
            let list = app.collectionViews.firstMatch
            // The settings list is there before it is scrolled (the overview has no list).
            _ = UITestWait.holds(timeout: 10) { app.navigationBars["Einstellungen"].exists && list.exists }
            let reset = app.buttons["settings.resetTrips"]
            var swipes = 0
            while !(reset.exists && reset.isHittable) && swipes < 8 {
                (list.exists ? list : app).swipeUp()
                swipes += 1
            }
            // Disabled while the analysis started by the last merge still runs (as in the workshop).
            let enabledAt = Date()
            let enabled = waitStable("trip reset enabled", timeout: 180, stableChecks: 1) { reset.exists && reset.isEnabled }
            print("UI_FACT trip reset enabled \(enabled) after \(String(format: "%.1f", Date().timeIntervalSince(enabledAt))) s")
            if tap(reset, "reset trip changes", timeout: 5) {
                shot("66-settings-trips")
                let confirm = app.buttons["Automatisch erkennen"]
                if tap(confirm, "confirm trip reset", timeout: 5) {
                    let gone = waitGone(reset, timeout: 20)
                    print(gone ? "UI_STEP_OK trip changes reset" : "UI_STEP_MISSING trip changes reset")
                    XCTAssertTrue(gone, "Resetting the trip changes did not clear them")
                }
            }
            tap(button("Fertig"), "close settings after trip reset")
            _ = waitStable("analysis after trip reset", timeout: 180) { analysisIdle }
        }
        // Second review of P3-06: "Keine Reise, hier bin ich öfter" from the "…" menu asks
        // before it changes anything; asked with nothing running, closed without an answer.
        noTripQuestion()
    }

    /// Fuchs' iPhone, 2.12.2026 (I-03): in "Anpassen" a tap on "Neues Album wählen" "bringt
    /// nichts", and the sheet was "unverständlich". It now opens on what the suggestion does,
    /// with a check mark that VoiceOver hears as selected; a tap on a choice moves the check mark
    /// and keeps the sheet open, the name field belongs to the new album, and "In ein anderes
    /// Album" comes back with the album picked and checked. It ends with "Abbrechen", which
    /// leaves the trip as it was, so the tests after it meet the same suggestions; that "Fertig"
    /// stores what changed is checked on Linux (AlbumChoiceTests, AdjustSheetSourceTests).
    /// Test gap closed: no UI test opened "Anpassen". It makes its own album of the user first
    /// (`ensureAlbum`), so the pick of an album is always checked, never skipped quietly (second
    /// check of A101: without an album it ended green before the pick).
    func test1e_AdjustShowsWhereThePhotosGo() {
        continueAfterFailure = true
        prepare()
        ensureAlbum(for: "Anpassen")
        guard UITestScreens.StartPage.openList(app, area: "trips", "open trips for Anpassen", timeout: 10) else {
            XCTFail("Missing: open trips for Anpassen (\"Alle anzeigen\" of the trips on the start page)")
            return
        }
        guard UITestScreens.Cards.open(suggestionRow(), in: app, "open a trip for Anpassen"),
              UITestWait.until("trip page", timeout: 5, { UITestScreens.SuggestionPage.isShown(app) }) else { return }
        let main = app.buttons["proposal.create"]
        let before = main.exists ? main.label : ""
        guard tap(moreActionsButton(), "more actions for Anpassen", timeout: 5),
              tapMenuItem(menuItem("proposal.adjust", "Anpassen"), "open Anpassen") else { return }
        let newAlbum = app.buttons["adjust.newAlbum"]
        let albums = app.buttons.matching(identifier: "adjust.album")
        let field = app.element(id: "adjust.titleField")
        let done = app.buttons["adjust.done"]
        defer { closeAdjust(main: main, before: before) }
        guard UITestWait.until("Anpassen shows where the photos go", timeout: 5, { newAlbum.exists && done.exists }) else { return }
        let checked = ([newAlbum] + albums.allElementsBoundByIndex).filter(\.isSelected).count
        print("UI_FACT Anpassen opens with \(checked) choice(s) checked, the new album \(newAlbum.isSelected), \(albums.count) album(s) of the user")
        XCTAssertLessThanOrEqual(checked, 1, "Anpassen checks \(checked) choices at once")
        if checked == 0 { XCTAssertFalse(done.isEnabled, "\"Fertig\" can be tapped with nothing chosen") }
        shot("68-adjust")
        // Fuchs' tap, also when the new album is the choice already: the sheet stays open with it
        // checked, its name below, and "Fertig" can be tapped (a trip has a name).
        newAlbum.tap()
        UITestWait.until("after a tap on the new album: the sheet open, the new album checked, its name below, Fertig to tap", timeout: 5) {
            newAlbum.isSelected && field.exists && done.exists && done.isEnabled
        }
        guard tap(app.buttons["adjust.otherAlbum"], "Anpassen: another album", timeout: 5) else { return }
        let picked = app.buttons["albumPicker.album"]
        if picked.waitUntilExists(timeout: 5) {
            picked.tap()
        } else {
            // Every album of the user is on the sheet already ("Keine weiteren Alben"): back, and
            // pick one there. The test made an album, so one of the two lists has it.
            print("UI_FACT Anpassen: no other album in the list, \(albums.count) on the sheet")
            // text: the list's bar has no identifier of ours; SwiftUI names it by its title
            let bar = app.navigationBars["Album wählen"]
            if bar.exists { bar.buttons.element(boundBy: 0).tap() }
            guard UITestWait.holds(timeout: 5, { albums.firstMatch.exists }) else {
                XCTFail("Anpassen offers no album of the user, in the list or on the sheet, though the test made one")
                return
            }
            albums.firstMatch.tap()
        }
        // Back on the sheet: the album picked has the check mark, the new album's name is gone.
        UITestWait.until("back on Anpassen with the album picked checked and no name field", timeout: 5) {
            newAlbum.exists && !newAlbum.isSelected && albums.allElementsBoundByIndex.contains(where: \.isSelected) && !field.exists
        }
        shot("68b-adjust-other-album")
        newAlbum.tap()
        UITestWait.until("the check mark back on the new album, its name below", timeout: 5) { newAlbum.isSelected && field.exists }
    }

    /// "Abbrechen" closes "Anpassen" and leaves the suggestion as it was: its button says what
    /// it said before (`before`). Back to the start page for the tests after it.
    private func closeAdjust(main: XCUIElement, before: String) {
        let cancel = app.buttons["adjust.cancel"]
        if cancel.exists {
            cancel.tap()
            UITestWait.disappears(cancel, "Anpassen closed by Abbrechen", timeout: 5)
            if !UITestWait.until("the suggestion's button as before Anpassen", timeout: 5, { main.exists && main.label == before }) {
                print("UI_FACT after Abbrechen the button says \"\(main.exists ? main.label : "-")\", before \"\(before)\"")
            }
        }
        backToStartPage()
    }

    /// Photos to open in "Unsortiert" once everything is sorted. Since A102 (Fuchs, E30-23) a
    /// country is a folder and its album only on request, so after the full flow made every trip
    /// neither "Offen" nor "Unsicher" has a photo left (UI runs 46951376078 and 46956724676:
    /// "Missing: open photo"). On main the open suggestion "Italien" (31 photos) kept them there;
    /// "Unsicher" was empty on both (Linux, the demo library through the pipeline). The user's
    /// way back is the switch "Länder als eigene Alben": "Italien" comes back as a suggestion,
    /// without a run, and its photos to "Offen". The switch stays on for the tests after this one,
    /// as it was the default before A102. True once a photo shows in "Offen".
    private func unsortedPhotosOfACountry(_ photo: XCUIElement) -> Bool {
        guard backToStartPage(), tap(app.buttons["Einstellungen"], "settings for country albums") else { return false }
        let list = app.collectionViews.firstMatch
        // The settings list is there before it is scrolled (not asserted: the switch below is).
        _ = UITestWait.holds(timeout: 10) { app.navigationBars["Einstellungen"].exists && list.exists }
        let countries = app.switches.matching(NSPredicate(format: "label CONTAINS %@", "Länder als eigene Alben")).firstMatch
        var swipes = 0
        while !(countries.exists && countries.isHittable) && swipes < 8 {
            (list.exists ? list : app).swipeUp()
            swipes += 1
        }
        let isOn = { (countries.value as? String) == "1" }
        if countries.exists && !isOn() {
            // The switch itself: a tap on the middle of a SwiftUI toggle's row lands on its words,
            // which do not turn it. Its end, where a finger turns it, only if that did nothing.
            let knob = countries.switches.firstMatch
            let end = countries.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5))
            if knob.exists { knob.tap() } else { end.tap() }
            if !UITestWait.holds(timeout: 10, isOn) { end.tap() }
        }
        let on = UITestWait.holds(timeout: 10, isOn)
        print(on ? "UI_STEP_OK country albums switched on" : "UI_STEP_MISSING country albums switched on")
        XCTAssertTrue(on, "The switch \"Länder als eigene Alben\" did not turn on")
        tap(button("Fertig"), "close settings after country albums")
        guard on, tap(tabButton("Unsortiert"), "library tab with country albums"),
              UITestScreens.Unsorted.show(app, "unorganized", named: "Offen", "photos of a country in Offen") else { return false }
        let askedAt = Date()
        let shown = photo.waitUntilExists(timeout: 60)
        print("UI_TIMING country photos in Offen \(Int(Date().timeIntervalSince(askedAt) * 1000)) ms, shown \(shown)")
        if shown { shot("14c-library-country") }
        return shown
    }

    /// Design review D4 (15.11.): "Ignorieren" can be taken back, right after the action
    /// ("Rückgängig") and later in "Ignoriert" ("Nicht mehr ignorieren"). The note stays until
    /// the next tap elsewhere (A159 point 20). Runs in the library.
    private func ignoreAndUndo() {
        let photos = app.buttons.matching(NSPredicate(format: "label MATCHES %@", ".*20[0-9][0-9].*"))
        // The filter the photos come from ("Unsortiert", or "Unsicher" once everything is
        // sorted): the way back from "Ignoriert" (the tab has no "Alle" since wave 1).
        let from = UITestScreens.Unsorted.filters.first { UITestScreens.Unsorted.filter(app, $0).isSelected } ?? "unorganized"
        let fromFilter = UITestScreens.Unsorted.filter(app, from)
        let ignoredFilter = UITestScreens.Unsorted.filter(app, "ignored")
        func ignoreTwo(_ step: String) -> Bool {
            guard tap(button("Auswählen"), "select mode for \(step)") else { return false }
            guard photos.count >= 2 else { print("UI_STEP_MISSING two photos for \(step)"); return false }
            photos.element(boundBy: 0).tap(); photos.element(boundBy: 1).tap()
            return tap(app.buttons["selection.ignore"], "ignore two photos (\(step))")
        }
        // 1. Ignore, then "Rückgängig" in the note right after. The note is tapped first and
        // audited in 2.
        let note = anything("2 Fotos ignoriert")
        if ignoreTwo("undo") {
            // The note comes once the app has counted again (`ignore` waits for
            // `refreshDerived`): UI run 44178558165 had none within 5 s, and it was there for
            // "Rückgängig" later. Up to 20 s, and the time it took is said; anything over a
            // second is a finding about the app, listed for after the build (owner rule 17.11.).
            let asked = Date()
            let shown = note.waitUntilExists(timeout: 20)
            print("UI_TIMING ignore note \(Int(Date().timeIntervalSince(asked) * 1000)) ms, shown \(shown)")
            print(shown ? "UI_STEP_OK ignore note" : "UI_STEP_MISSING ignore note")
            XCTAssertTrue(shown, "No \"2 Fotos ignoriert\" note after ignoring")
            // "Rückgängig" right away; the picture of the note is taken in 2.
            if tap(app.buttons["ignore.undo"], "undo ignore") {
                XCTAssertTrue(waitGone(note, timeout: 5), "The ignore note stayed after Rückgängig")
                tap(ignoredFilter, "ignored area after undo")
                // "Keine Fotos" shows only in an empty area other than "Unsortiert": up to the
                // two seconds of the old pause, then the five below, as before.
                let noPhotos = anything("Keine Fotos")
                _ = UITestWait.holds(timeout: 2) { noPhotos.exists }
                let empty = noPhotos.waitUntilExists(timeout: 5)
                print(empty ? "UI_STEP_OK undo restored the photos" : "UI_STEP_MISSING undo restored the photos")
                XCTAssertTrue(empty, "Rückgängig left photos in Ignoriert")
                tap(fromFilter, "photos of \(from) again")
                // The photos again ("Ignoriert" was empty), two of them selected next (not
                // asserted: `ignoreTwo` checks the count).
                _ = UITestWait.holds(timeout: 5) { photos.count >= 2 }
            }
        }
        // 2. Ignore again: the note is audited and is still there afterwards; it no longer goes
        // by itself (before: 20 s in UI runs). The tap on "Ignoriert" is the next tap elsewhere
        // and ends it. Then one photo is brought back from "Ignoriert".
        if ignoreTwo("unignore") {
            let asked = Date()
            let shown = note.waitUntilExists(timeout: 20)
            print("UI_TIMING ignore note again \(Int(Date().timeIntervalSince(asked) * 1000)) ms, shown \(shown)")
            print(shown ? "UI_STEP_OK ignore note again" : "UI_STEP_MISSING ignore note again")
            XCTAssertTrue(shown, "No \"2 Fotos ignoriert\" note after ignoring again")
            if shown {
                shot("16a-ignore-note")
                audit("ignore note")
                let stays = note.exists
                print(stays ? "UI_STEP_OK ignore note stays after the audit" : "UI_STEP_MISSING ignore note stays after the audit")
                XCTAssertTrue(stays, "The ignore note went away by itself")
            }
            // pacing: kept, the library counts again after the ignore
            sleep(2)
            tap(ignoredFilter, "ignored area")
            if shown {
                let ended = waitGone(note, timeout: 5)
                print(ended ? "UI_STEP_OK ignore note ends with the next tap" : "UI_STEP_MISSING ignore note ends with the next tap")
                XCTAssertTrue(ended, "The ignore note stayed after the next tap elsewhere")
            }
            // pacing: kept, the area's photos: the grid and its count show in every area, so no
            // element says it is "Ignoriert" that shows; the count below is asserted after the
            // old time.
            sleep(2)
            shot("16b-ignored")
            if tap(button("Auswählen"), "select in ignored") {
                let ignored = photos.count
                print("UI_FACT ignored photos \(ignored)")
                XCTAssertEqual(ignored, 2, "Ignoriert should hold the two photos")
                if ignored > 0 { photos.element(boundBy: 0).tap() }
                // No red, destructive look for a step that can be taken back.
                if tap(app.buttons["selection.unignore"], "unignore one photo") {
                    // The list follows once the app has counted again (`refreshDerived`), which
                    // took more than the 2 s waited here before on a busy simulator (UI run
                    // 44164854295: still 2 after 2 s). Up to 15 s, and the time it took is said.
                    let asked = Date()
                    var left = photos.count
                    // Looked at every second, as before.
                    _ = UITestWait.holds(timeout: 15, interval: 1) {
                        left = photos.count
                        return left == max(0, ignored - 1)
                    }
                    print("UI_TIMING unignore one photo \(Int(Date().timeIntervalSince(asked) * 1000)) ms, \(left) left")
                    XCTAssertEqual(left, max(0, ignored - 1), "Nicht mehr ignorieren did not bring the photo back")
                }
            }
            // The other one through the photo's own detail.
            if photos.count > 0, tap(photos.element(boundBy: 0), "open ignored photo") {
                let info = app.buttons["viewer.info"]
                // The viewer with its "i" free to tap (not asserted: openPhotoInfo waits too).
                _ = UITestWait.holds(timeout: 10) { info.exists && info.isHittable }
                openPhotoInfo()
                // The info sheet opens at half height and its List builds rows only on
                // screen: the action at the end is not in the tree until the sheet is pulled
                // up (UI run 43779950348).
                let unignore = app.buttons["detail.unignore"]
                var pulls = 0
                let sheet = app.collectionViews["detail.list"]
                while !(unignore.exists && unignore.isHittable) && pulls < 4 {
                    (sheet.exists ? sheet : app).swipeUp()
                    pulls += 1
                    // pacing: kept, the scroll comes to rest before the tap measures the element's place
                    sleep(1)
                }
                if tap(unignore, "unignore in detail") {
                    // "Nicht mehr ignorieren" closes the info sheet; the viewer is closed after it
                    // (not asserted: "Keine Fotos" below is).
                    _ = UITestWait.holds(timeout: 10) { !app.buttons["detail.close"].exists }
                    closeViewerIfOpen()
                    let empty = anything("Keine Fotos").waitUntilExists(timeout: 5)
                    print(empty ? "UI_STEP_OK ignored area empty again" : "UI_STEP_MISSING ignored area empty again")
                    XCTAssertTrue(empty, "Nicht mehr ignorieren in the detail did not bring the photo back")
                }
            }
            tap(fromFilter, "photos of \(from) after unignore")
        }
    }

    /// A photo opens large; its details sit behind the "i" button (design review W12).
    private func openPhotoInfo() {
        let info = app.buttons["viewer.info"]
        if info.waitUntilExists(timeout: 5) {
            info.tap()
            // The info sheet is up (its close button; not asserted: the callers' taps are).
            _ = UITestWait.holds(timeout: 10) { app.buttons["detail.close"].exists }
        }
    }

    /// Design wave 3 (DS-16): the demo library's one video (at home, 14 March 2021, 4 s, a day
    /// of its own) is found by the search's word "Videos": it lies outside the main areas, so
    /// "Unsortiert" and "Unsicher" never show it (UI run 45567033486 looked there in vain). It
    /// says its length to VoiceOver in its cell (the thumbnail's value), plays by itself in the
    /// photo view (Reduce Motion off here), and its controls answer: "Anhalten"/"Abspielen", the
    /// position slider, "Ton an"/"Ton aus". Audited while paused (the tree stands still), which
    /// covers the controls' tap areas; a pull down closes it as it closes a photo.
    /// - Parameter field: The search field, focused, with a query typed.
    private func videoPlaysInThePhotoView(searchingIn field: XCUIElement) {
        let typed = (field.value as? String) ?? ""
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: typed.count + 2) + "Videos")
        // The answer for "Videos", not the one for the query before: its chip, results and count
        // come in one update (SearchView).
        let chip = app.descendants(matching: .any).matching(identifier: "search.token")
            .matching(NSPredicate(format: "label CONTAINS %@", "Video")).firstMatch
        let results = app.descendants(matching: .any).matching(identifier: "search.result")
        let answered = UITestWait.until("the search's results for 'Videos'", timeout: 15) { chip.exists && results.firstMatch.exists }
        print("UI_FACT search 'Videos': \(results.count) results, "
              + "\(results.allElementsBoundByIndex.prefix(4).map { "\($0.label) | \(($0.value as? String) ?? "")" })")
        guard answered else {
            shot("x-no-video-in-the-search")
            return
        }
        // The cell VoiceOver hears as a video, else the first result (the library's one video),
        // so a cell without its length fails its own check below, not the playback's.
        let named = results.matching(NSPredicate(format: "value BEGINSWITH %@", "Video, ")).firstMatch
        let video = named.exists ? named : results.firstMatch
        // The keyboard away, so the cell is free to tap.
        field.typeText("\n")
        _ = UITestWait.holds(timeout: 5) { !app.keyboards.firstMatch.exists }
        let value = (video.value as? String) ?? ""
        print("UI_FACT video cell: label \(video.label), value \(value)")
        // Its own length, rounded to the second (the clip has 120 frames at 30 a second), as the
        // thumbnail's value: second review F, F5.
        XCTAssertTrue(value.hasPrefix("Video, 4 Sekunden"), "VoiceOver does not hear the video's length of 4 seconds in its cell: \"\(value)\"")
        shot("14v-search-video")
        // Clear of the navigation bar and its field, where a tap would land on the bar (one
        // video: its cell is among the first results).
        let free = UITestWait.until("the video's cell free to tap", timeout: 5) {
            video.isHittable && !UITestWait.underNavigationBar(video, app.navigationBars.firstMatch)
        }
        guard free else { return }
        video.tap()
        print("UI_STEP_OK open the video")
        // While the video comes, its page waits with the grid's thumbnail or black, never with
        // "Dieses Video ist gerade nicht verfügbar" (verification review of H11, V1: a small
        // still flashed the note before the player came). A smoke check only: the demo clip's
        // still is sharp on every iPhone, so the note could not show here even without that fix;
        // the rule's teeth are the core's `LoadingPlaceholderTests` (verification V, X8). Asked by
        // the video's own words, so a neighbour photo's note ("Dieses Foto …") does not count.
        let unavailable = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Dieses Video ist gerade nicht verfügbar"))
            .firstMatch
        UITestWait.never("the video's page never says it is not available while it comes", for: 2) { unavailable.exists }
        // The controls are the viewer's own; pressed in place (the scrolling taps of `tap`
        // would page or close the viewer).
        func press(_ element: XCUIElement, _ step: String) -> Bool {
            guard element.waitUntilExists(timeout: 5) else {
                print("UI_STEP_MISSING \(step)")
                XCTFail("Missing: \(step)")
                return false
            }
            element.tap()
            print("UI_STEP_OK \(step)")
            return true
        }
        let controls = app.descendants(matching: .any)["viewer.video"]
        guard UITestWait.appears(controls, "the video's controls", timeout: 15) else {
            shot("x-no-video-controls")
            closeViewerIfOpen()
            return
        }
        let play = app.buttons["viewer.video.play"]
        // It starts by itself 0.35 s after the page comes to rest.
        UITestWait.until("the video plays by itself", timeout: 10) { play.exists && play.label == "Anhalten" }
        XCTAssertFalse(unavailable.exists, "The playing video's page says \"Dieses Video ist gerade nicht verfügbar\"")
        if press(play, "pause the video") {
            UITestWait.until("the video pauses", timeout: 5) { play.label == "Abspielen" }
        }
        let position = app.sliders["viewer.video.position"]
        let spoken = #/^[0-9]+ Sekunden? von [0-9]+ Sekunden?$/#
        if UITestWait.appears(position, "the video's position", timeout: 5) {
            let before = (position.value as? String) ?? ""
            print("UI_FACT video position \(before)")
            XCTAssertNotNil(before.wholeMatch(of: spoken), "The position does not say where the video is: \"\(before)\"")
            position.adjust(toNormalizedSliderPosition: 0.5)
            let moved = UITestWait.holds(timeout: 5) {
                let now = (position.value as? String) ?? ""
                return now.wholeMatch(of: spoken) != nil && (now != before || now.hasPrefix("2 "))
            }
            print("UI_FACT video position after the slider \((position.value as? String) ?? "")")
            XCTAssertTrue(moved, "The slider did not move the video")
        }
        let sound = app.buttons["viewer.video.sound"]
        if press(sound, "turn the video's sound on") {
            UITestWait.until("the video's sound is on", timeout: 5) { sound.label == "Ton aus" }
            shot("15v-video")
            audit("video in the photo view")
            if press(sound, "turn the video's sound off") {
                UITestWait.until("the video's sound is off", timeout: 5) { sound.label == "Ton an" }
            }
        }
        if press(play, "play the video again") {
            UITestWait.until("the video plays again", timeout: 5) { play.label == "Anhalten" }
        }
        let close = app.buttons["viewer.close"]
        let pulledAt = Date()
        app.swipeDown(velocity: .slow)
        let returnedAt = Date()
        let closed = waitGone(close, timeout: 5)
        print(closed ? "UI_STEP_OK pull down closes the video" : "UI_STEP_MISSING pull down closes the video")
        XCTAssertTrue(closed, "Pulling the video down did not close it")
        if !closed {
            // What the app saw of the pull (Z9's record: began, how far, why it did not close).
            explainSwipe("video pull", swipedAt: pulledAt, returnedAt: returnedAt)
            explainVideoPull()
        }
    }

    /// Evidence for a pull that did not close the video (UI run 46012910058, passed in the two
    /// runs before): what was on screen, and whether a second, quicker pull closes it, which tells
    /// a pull the viewer missed once from one it never takes. The test stays red either way.
    private func explainVideoPull() {
        shot("x-video-pull")
        let play = app.buttons["viewer.video.play"]
        let frame = app.frame
        let controls = play.exists ? "\(Int(play.frame.minY))-\(Int(play.frame.maxY))" : "none"
        print("UI_FACT video pull: screen \(Int(frame.height)) pt, play button at y \(controls), swipe from the middle")
        app.swipeDown(velocity: .fast)
        let second = waitGone(app.buttons["viewer.close"], timeout: 5)
        print("UI_FACT video pull: a second, quick pull \(second ? "closed it" : "did not close it either")")
        if !second { closeViewerIfOpen() }
    }

    private func closeViewerIfOpen() {
        let close = app.buttons["viewer.close"]
        if close.waitUntilExists(timeout: 2) {
            close.tap()
            // The viewer has closed (not asserted: the callers go on either way).
            _ = UITestWait.holds(timeout: 5) { !close.exists }
        }
    }

    /// Reise-Werkstatt (I07), from the trip list. The demo library's Iceland trip is
    /// Reykjavík (1.–4. August) and Vík (5.–7. August) in one: split it at 5 August, then
    /// merge the two parts again, so the rest of the run sees the trips as before.
    /// Found by month and year, the one part of a title that does not depend on where the
    /// place names come from: with Apple's towns the trip is "Island, August 2023", with the
    /// offline map alone "Reykjavík, August 2023" (UI run 43779950348 looked for "Island" and
    /// scrolled past it); after the split the parts may carry two different places.
    private func tripWorkshop() {
        let iceland = "August 2023"
        // The trips' cards (`suggestion.row`) whose name says `text`.
        func tripRows(_ text: String) -> XCUIElementQuery {
            UITestScreens.SuggestionList.cards(app).containing(NSPredicate(format: "label CONTAINS %@", text))
        }
        func tripRow(_ text: String) -> XCUIElement { tripRows(text).element(boundBy: 0) }
        func openWorkshop(_ row: XCUIElement, _ step: String) -> Bool {
            var swipes = 0
            while !(row.exists && row.isHittable) && swipes < 4 {
                app.swipeUp()
                swipes += 1
                // pacing: kept, the scroll comes to rest before the tap measures the element's place
                sleep(1)
            }
            // The card's body opens it (its one action button would make or add instead).
            guard tap(row.buttons["photoCard.body"], "open trip for " + step, timeout: 10) else { return false }
            // Review P3-06: the workshop is in the "…" menu at the top right of the trip.
            guard tap(moreActionsButton(), "more actions of the trip for " + step, timeout: 5) else { return false }
            let reshape = menuItem("proposal.reshapeTrip", "Reise aufteilen oder zusammenlegen")
            if step == "split" {
                // The open menu holds the trip's other actions too: "Anpassen" is in every
                // suggestion's. Both can be tapped before the picture is taken.
                UITestWait.until("trip menu lists its actions", timeout: 5) {
                    reshape.exists && reshape.isHittable && menuItem("proposal.adjust", "Anpassen").isHittable
                }
                // pacing: the menu's opening animation, before the picture
                sleep(1)
                shot("59-trip-menu")
            } else if settled(reshape, "trip menu during the analysis", timeout: 15) {
                // Second review of P3-06: the same menu while the analysis the split started
                // still runs. "Keine Reise, hier bin ich öfter" waits then and says why as its
                // second line, which no picture showed before; what it showed is logged. Up to
                // 15 s: queries can be slow while the analysis runs (see `analysisIdle`).
                // One snapshot for all of it (each query is slow while the analysis runs).
                let noTrip = try? menuItem("proposal.oftenHere", "Keine Reise, hier bin ich öfter").snapshot()
                let state = noTrip.map { "\($0.isEnabled ? "can be tapped" : "waits"): \($0.label) | \($0.value as? String ?? "")" }
                print("UI_FACT trip menu during the analysis: Keine Reise \(state ?? "not offered")")
                shot("63b-trip-menu-analysis")
            }
            return tapMenuItem(reshape, "open trip workshop for " + step)
        }
        func finish(_ step: String, shotName: String) {
            let done = app.buttons["workshop.done"]
            let finished = done.waitUntilExists(timeout: 180)
            print(finished ? "UI_STEP_OK trip \(step)" : "UI_STEP_MISSING trip \(step)")
            XCTAssertTrue(finished, "The trip \(step) did not finish")
            // pacing: kept, the finished workshop's result fades in before the screenshot; a
            // fade moves no frame and no element says it is done.
            sleep(1)
            shot(shotName)
            if finished {
                let tapped = Date()
                done.tap()
                UITestWait.disappears(done, "trip workshop closed after \(step)", timeout: 20)
                // The old 3 s at least: the trips list takes the split or merge after the close.
                UITestWait.atLeast(3, since: tapped)
            }
        }

        guard openWorkshop(tripRow(iceland), "split") else { return }
        let workshopAt = Date()
        // The workshop with its days (its content; the audit then waits for a still tree
        // itself). Not asserted: the day is tapped below. At least the old two seconds for the
        // push to end for the screenshot.
        _ = UITestWait.holds(timeout: 10) { app.buttons.matching(identifier: "workshop.day").firstMatch.exists }
        UITestWait.atLeast(2, since: workshopAt)
        shot("60-trip-workshop"); audit("trip workshop")
        let day = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", "workshop.day", "5. August")).firstMatch
        var swipes = 0
        // Up to 8 swipes: since design wave 3 (DS-14) a day shows three photos, about 160 pt
        // instead of 60.
        while !(day.exists && day.isHittable) && swipes < 8 {
            app.swipeUp()
            swipes += 1
            // pacing: kept, the scroll comes to rest before the tap measures the element's place
            sleep(1)
        }
        guard tap(day, "choose split day", timeout: 5) else { back(); return }
        // The preview and the button sit above the home indicator, whatever is scrolled.
        let split = app.buttons["workshop.split"]
        // Up to the second of the old pause, then the five below, as before.
        _ = UITestWait.holds(timeout: 1) { split.exists && split.isHittable }
        let inReach = split.waitUntilExists(timeout: 5) && split.isHittable
        print(inReach ? "UI_STEP_OK split button in reach" : "UI_STEP_MISSING split button in reach")
        shot("61-split-preview"); audit("split preview")
        guard tap(split, "split trip") else { return }
        finish("split", shotName: "62-split-done")
        let list = app.navigationBars["Deine Reisen"].waitUntilExists(timeout: 5)
        print(list ? "UI_STEP_OK back to trips after split" : "UI_STEP_MISSING back to trips after split")
        let parts = waitStable("two trips in August 2023", timeout: 20, stableChecks: 1) { tripRows(iceland).count == 2 }
        print(parts ? "UI_STEP_OK second part is its own trip" : "UI_STEP_MISSING second part is its own trip")
        print("UI_FACT trips after split: \(tripRows(iceland).allElementsBoundByIndex.map(\.label))")
        XCTAssertTrue(parts, "After the split there are not two trips in August 2023")
        shot("63-trips-after-split")

        // The first part (listed below the newer one) lists the split and offers to merge with
        // the part after it; the other part offers the one before.
        guard openWorkshop(tripRows(iceland).element(boundBy: tripRows(iceland).count > 1 ? 1 : 0), "merge") else { return }
        let undoChange = app.buttons["workshop.undoChange"]
        // Up to the two seconds of the old pause (only a log line depends on it).
        _ = UITestWait.holds(timeout: 2) { undoChange.exists }
        let listed = undoChange.exists
        print(listed ? "UI_STEP_OK workshop lists the split" : "UI_STEP_MISSING workshop lists the split")
        shot("64-workshop-after-split")
        let after = app.buttons["workshop.merge.after"], before = app.buttons["workshop.merge.before"]
        swipes = 0
        // Rows of a List exist only once they are on screen. Since DS-14 the merge rows sit at
        // the ends of the timeline, under taller days: up to 8 swipes.
        while !((after.exists && after.isHittable) || (before.exists && before.isHittable)) && swipes < 8 {
            app.swipeUp()
            swipes += 1
            // pacing: kept, the scroll comes to rest before the tap measures the element's place
            sleep(1)
        }
        let mergeRow = after.exists ? after : before
        // The split starts an analysis, and while it runs the workshop's buttons are disabled
        // (UI run 44375768011: the tap landed on the disabled row, nothing happened). The row is
        // tapped once the analysis has ended; how long that took is logged.
        let enabledAt = Date()
        let enabled = waitStable("merge row enabled", timeout: 180, stableChecks: 1) { mergeRow.exists && mergeRow.isEnabled }
        print("UI_FACT merge row enabled \(enabled) after \(String(format: "%.1f", Date().timeIntervalSince(enabledAt))) s")
        guard tap(mergeRow, "merge with the other part", timeout: 5) else { return }
        // The question may take a moment on a busy Mac; it is awaited, not looked for once.
        var confirm: XCUIElement?
        let asked = Date()
        var tappedAgain = false
        // UI run 44592357899 (slow Mac, the same test green an hour earlier): no question within
        // 10 s. After 10 s the row is tapped once more if it is still there and enabled (a tap
        // the busy simulator lost), with a counted retry line; the question then gets 30 s in all.
        // Looked for every quarter second, as before.
        _ = UITestWait.holds(timeout: 30, interval: 0.25) {
            confirm = app.buttons.matching(identifier: "Zusammenlegen").allElementsBoundByIndex.first(where: \.isHittable)
            if confirm == nil, !tappedAgain, Date().timeIntervalSince(asked) >= 10,
               mergeRow.exists, mergeRow.isEnabled, mergeRow.isHittable {
                tappedAgain = true
                print("UI_FLAKY_RETRY \(UITestWait.testID(self)) no merge question 10 s after the tap, row tapped again")
                mergeRow.tap()
            }
            return confirm != nil
        }
        print("UI_FACT merge question shown \(confirm != nil) after \(String(format: "%.1f", Date().timeIntervalSince(asked))) s")
        shot("64b-merge-question")
        guard let confirm else {
            print("UI_STEP_MISSING confirm merge")
            XCTFail("Missing: confirm merge")
            return
        }
        confirm.tap()
        finish("merge", shotName: "65-merge-done")
        let whole = waitStable("one trip in August 2023 again", timeout: 20, stableChecks: 1) { tripRows(iceland).count == 1 }
        print(whole ? "UI_STEP_OK trip whole again" : "UI_STEP_MISSING trip whole again")
        XCTAssertTrue(whole, "After the merge the trip is not one again")
    }

    /// "Keine Reise?" from the "…" menu of the Iceland trip, with nothing running (second review
    /// of P3-06: no picture showed the question since the action moved behind "…"). It is closed
    /// without an answer: "Keine Reise" would turn the stays there into an album of the place and
    /// plan the trips anew.
    private func noTripQuestion() {
        backToStartPage()
        guard UITestScreens.StartPage.openList(app, area: "trips", "open travel area for Keine Reise", timeout: 10) else {
            print("UI_STEP_MISSING open travel area for Keine Reise")
            XCTFail("Missing: open travel area for Keine Reise (\"Alle anzeigen\" of the trips on the start page)")
            return
        }
        defer { back() }
        guard UITestWait.appears(app.navigationBars["Deine Reisen"], "trips for Keine Reise", timeout: 10) else { return }
        // The list builds its cards only once they come near: one swipe per look.
        let row = UITestScreens.SuggestionList.cards(app).containing(NSPredicate(format: "label CONTAINS %@", "August 2023")).element(boundBy: 0)
        UITestWait.until("Iceland trip in the list for Keine Reise", timeout: 20) {
            if row.exists && row.isHittable { return true }
            app.swipeUp()
            return false
        }
        guard tap(row.buttons["photoCard.body"], "open trip for Keine Reise", timeout: 5) else { return }
        defer { back() }
        guard tap(moreActionsButton(), "more actions of the trip for Keine Reise", timeout: 5) else { return }
        let noTrip = menuItem("proposal.oftenHere", "Keine Reise, hier bin ich öfter")
        let offered = settled(noTrip, "Keine Reise in the trip menu")
        let enabled = offered && noTrip.isEnabled
        if offered {
            print(enabled ? "UI_STEP_OK Keine Reise can be tapped with nothing running"
                          : "UI_STEP_MISSING Keine Reise can be tapped with nothing running (\(noTrip.label))")
            XCTAssertTrue(enabled, "\"Keine Reise, hier bin ich öfter\" waits with nothing running: \(noTrip.label)")
        }
        guard enabled else {
            // A tap at the left edge closes the menu; if it reached the page, it hits no button.
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5)).tap()
            return
        }
        guard tapMenuItem(noTrip, "ask Keine Reise") else { return }
        let title = app.staticTexts["Keine Reise?"]
        guard UITestWait.appears(title, "Keine Reise? asks", timeout: 5) else { return }
        // Its answer "Keine Reise, hier bin ich öfter" is never tapped here.
        settled(title, "Keine Reise? at rest", tappable: false)
        shot("66b-no-trip-question")
        if closeDialog(title, "Keine Reise? closed without an answer") {
            let kept = UITestScreens.SuggestionPage.isShown(app)
            print(kept ? "UI_STEP_OK the trip stays after Keine Reise? was closed" : "UI_STEP_MISSING the trip stays after Keine Reise? was closed")
            XCTAssertTrue(kept, "Closing \"Keine Reise?\" without an answer left the trip")
        }
    }

    /// Test 1 did not reach its end (or did not run): the app may still be at its welcome
    /// screen. One plain start finishes the onboarding and the demo library first, so a
    /// cut-off test 1 does not fail every later test (run 43816787321: 13 failures).
    private func completeOnboardingIfCutOff(_ test: String) {
        guard !UITestOnboarding.fullFlowReachedItsEnd else { return }
        launch([UITestOnboarding.analysedLibrary])
        if UITestOnboarding.completeIfNeeded(app, in: test) { shot("x-onboarded-again-\(test)") }
    }

    // MARK: Tap-through sweep

    /// Labels the sweep never taps: anything that changes the library or the analysis.
    private let sweepSkip = ["Pause", "Neu prüfen", "jetzt anlegen", "jetzt einsortieren", "jetzt ausführen", "zurücknehmen", "Rest anlegen",
                             "Erledigtes behalten", "ignorieren", "Rückgängig", "Fotos-App öffnen", "Alle Jahre", "Ganze Mediathek dazunehmen", "arbeitet mit", "Nur 20", "Löschen", "Entfernen", "Anlegen",
                             "Übernehmen", "Nicht jetzt", "ergänzen", "so lassen", "Fortsetzen", "Beispiel", "Ignorieren", "Auswählen",
                             "aufheben", "gleichen Fotos",
                             // Design wave 1: "Bescheid sagen, wenn fertig" asks iOS about
                             // notifications; "Jetzt ändern" applies a change of home.
                             "Bescheid", "Jetzt ändern"]

    private func isSafe(_ label: String) -> Bool {
        !label.isEmpty && !sweepSkip.contains { label.localizedCaseInsensitiveContains($0) }
    }

    private var screenTitle: String {
        let bar = app.navigationBars.firstMatch
        return bar.exists ? bar.identifier : "-"
    }

    /// Closes a sheet or popover if one is open; returns true if it did. A popover without a
    /// button of its own ("Was heißt sortiert?" at the ring) closes with a tap around it.
    @discardableResult
    private func closeSheet() -> Bool {
        for label in ["Fertig", "Abbrechen", "Schließen"] {
            let b = app.buttons[label]
            if b.exists && b.isHittable {
                b.tap()
                // The sheet has gone with its button (not asserted: the sweep goes on).
                _ = UITestWait.holds(timeout: 5) { !b.exists }
                return true
            }
        }
        let around = aroundPopover
        if around.exists {
            // The popover has gone (not asserted: the sweep goes on).
            tapAroundPopover(until: around)
            return true
        }
        return false
    }

    /// What a row says: its own label, or for a list cell (whose own label is usually empty,
    /// UI run 43842312131: no row of "Vorschläge" or "Alben" was ever tapped) its first text.
    private func rowLabel(_ element: XCUIElement) -> String {
        if !element.label.isEmpty { return element.label }
        let text = element.staticTexts.firstMatch
        return text.exists ? text.label : ""
    }

    /// A list cell without its own label is a row (a link to a screen) only when it shows more
    /// than one text or an image: a suggestion or album row has its title, "12 Fotos" and a
    /// thumbnail. A section header ("Länder und Orte") or footer is a cell with one text and
    /// nothing to open (UI run 43906501407: they were tapped as rows and reported as dead).
    /// Every cell skipped this way is printed as UI_SWEEP_SKIP, and ui_tests.py lists those in
    /// the job summary and the run's "UI summary", so a real row skipped here is seen.
    private func looksLikeRow(_ element: XCUIElement) -> Bool {
        element.staticTexts.count >= 2 || element.images.count > 0
    }

    /// A row is tapped only when its label is not on the skip list, and a cell found by its
    /// text only when nothing in it is: a tap on the middle of such a cell can land on a
    /// button inside it. (Rows with their own label are tapped as before.)
    private func rowIsSafe(_ element: XCUIElement, label: String) -> Bool {
        guard isSafe(label) else { return false }
        guard element.label.isEmpty else { return true }
        let inside = element.buttons.allElementsBoundByIndex.prefix(8).map(\.label)
            + element.staticTexts.allElementsBoundByIndex.prefix(8).map(\.label)
        return !inside.contains { !$0.isEmpty && !isSafe($0) }
    }

    /// Taps every row (and on top-level screens every button in the content) and checks
    /// that each tap leads somewhere and back works: no dead rows, no crash, no lost screen.
    /// Returns how many taps led somewhere (this screen and the screens below it). Rows it
    /// leaves out are printed (UI_SWEEP_SKIP), so a sweep that taps nothing says why.
    /// A row that does nothing fails the test in every list the sweep walks (G5-10 of the
    /// review of 18.11.2026; before, only in "Vorschläge", elsewhere it was only a log line):
    /// in 38 UI runs of 16.–19.11. no row on any of them did nothing.
    @discardableResult
    private func sweep(_ screen: String, depth: Int) -> Int {
        var reached = 0
        let start = screenTitle
        let useCells = app.collectionViews.cells.count > 0
        if depth > 0 && !useCells { return 0 } // detail screens hold actions, not navigation
        let query = useCells ? app.collectionViews.cells : app.scrollViews.firstMatch.buttons
        // Rows by what they say; a cell whose own label is empty is found again by its text.
        var rows: [(label: String, own: Bool)] = []
        for i in 0..<min(query.count, 8) {
            let element = query.element(boundBy: i)
            let label = rowLabel(element)
            if element.identifier.hasPrefix("library.filter.") {
                // The filters of "Unsortiert" change what the tab shows, not the screen.
                print("UI_SWEEP_SKIP \(screen) › \(label) (filter)")
            } else if label.isEmpty {
                print("UI_SWEEP_SKIP \(screen) row \(i) (no label, no text)")
            } else if element.label.isEmpty && !looksLikeRow(element) {
                print("UI_SWEEP_SKIP \(screen) › \(label) (section header or footer text)")
            } else if !rowIsSafe(element, label: label) {
                print("UI_SWEEP_SKIP \(screen) › \(label) (changes the library)")
            } else if !rows.contains(where: { $0.label == label }) {
                rows.append((label, !element.label.isEmpty))
            }
        }
        for (label, own) in rows.prefix(6) {
            let match = NSPredicate(format: "label == %@", label)
            let element = own ? query.matching(match).firstMatch : query.containing(match).firstMatch
            guard element.exists else { print("UI_SWEEP_SKIP \(screen) › \(label) (gone)"); continue }
            if !element.isHittable {
                app.swipeUp()
                // At most the old second; XCTest's own tap below waits for the scroll to end.
                _ = UITestWait.holds(timeout: 1) { element.isHittable }
            }
            guard element.isHittable else { print("UI_SWEEP_SKIP \(screen) › \(label) (not hittable)"); continue }
            element.tap()
            // pacing: kept, the time a tap has to lead somewhere: the screen it opens is read
            // right after (its title, its rows), and a screen that does not change is a finding.
            sleep(2)
            guard app.state == .runningForeground else {
                print("UI_SWEEP_CRASH \(screen) › \(label)")
                XCTFail("App crashed after tapping \(label) on \(screen)")
                launch()
                UITestWait.appears(app.tabBars.firstMatch, "app back after the crash on \(screen)", timeout: 60)
                return reached
            }
            let now = screenTitle
            if now != start {
                print("UI_SWEEP_OK \(screen) › \(label) → \(now)")
                reached += 1
                if depth == 0 && useCells { reached += sweep("\(screen) › \(label)", depth: 1) }
                back()
                // pacing: kept, the pop ends before the next row is looked for (the title swaps
                // when the pop starts, while the rows still move in).
                sleep(1)
                if screenTitle != start {
                    print("UI_SWEEP_BACK_FAILED \(screen) › \(label) (still \(screenTitle))")
                    XCTFail("Back did not return to \(screen) after \(label)")
                    back()
                    // pacing: kept (as above)
                    sleep(1)
                }
            } else if closeSheet() {
                print("UI_SWEEP_OK \(screen) › \(label) → sheet")
                reached += 1
            } else {
                print("UI_SWEEP_NOOP \(screen) › \(label)")
                XCTFail("Row '\(label)' on \(screen) did nothing")
            }
        }
        return reached
    }

    /// The search tab has no rows to open: a starting point must find photos, and a found
    /// photo must open large. Starting points from the library carry their photo count
    /// ("12 Fotos") and are taken first; before the analysis the fixed examples show, of which
    /// "Italien" matches the demo library.
    private func sweepSearch() -> Int {
        let chips = app.descendants(matching: .any).matching(identifier: "search.example")
        guard chips.firstMatch.waitUntilExists(timeout: 10) else {
            print("UI_SWEEP_NOOP Suchen › no example")
            return 0
        }
        let counted = chips.matching(NSPredicate(format: "value MATCHES %@", "[1-9][0-9]* Fotos?")).firstMatch
        let italy = chips.matching(NSPredicate(format: "label == %@", "Italien")).firstMatch
        let chip = counted.exists ? counted : italy.exists ? italy : chips.firstMatch
        let label = chip.label
        chip.tap()
        let result = app.descendants(matching: .any).matching(identifier: "search.result").firstMatch
        guard result.waitUntilExists(timeout: 20) else {
            print("UI_SWEEP_NOOP Suchen › \(label) (no results)")
            return 0
        }
        print("UI_SWEEP_OK Suchen › \(label) → results")
        var reached = 1
        // The keyboard can cover the grid; the first photo is above it.
        if !result.isHittable, app.keyboards.firstMatch.exists {
            app.swipeDown()
            // The keyboard has gone or the photo is free (at most the old second).
            _ = UITestWait.holds(timeout: 1) { result.isHittable || !app.keyboards.firstMatch.exists }
        }
        if result.isHittable {
            result.tap()
            let viewer = app.buttons["viewer.close"].waitUntilExists(timeout: 5)
            print(viewer ? "UI_SWEEP_OK Suchen › \(label) › photo → viewer" : "UI_SWEEP_NOOP Suchen › \(label) › photo")
            XCTAssertTrue(viewer, "A photo found by the search example '\(label)' did not open")
            if viewer { reached += 1 }
            closeViewerIfOpen()
        } else {
            print("UI_SWEEP_SKIP Suchen › \(label) › photo (not hittable)")
        }
        // Leave the search: the field's "Schließen" (or "Abbrechen"), so the other tabs are back
        // (UI run 43964816778: the search stayed open with its keyboard, and the tap on the tab
        // "Vorschläge" after the sweep left the app on "Suchen"; since DS-12a iOS folds the
        // other tabs into one button while the search is active). Not asserted here: the caller
        // checks the start page.
        UITestScreens.Search.leave(app, "sweep")
        return reached
    }

    /// The sweep's own album when the albums tab has none: two photos into "Testalbum Rundgang"
    /// (no sweep-skip word in it), kept for the sweep. Until 20.11. the sweep used the albums
    /// that DeviceConditionUITests 05, 07 and 08 left on the same simulator; those now run in
    /// their own group (device-flows), so the sweep makes its own.
    private func ensureAlbumForSweep() { ensureAlbum(for: "the sweep") }

    /// An album with photos on the Alben tab: makes "Testalbum Rundgang" through a manual plan
    /// when the tab has none with photos. The tests of a group share one simulator, and what an
    /// earlier test left there depends on the grouping, so a test that needs an album makes
    /// its own instead of relying on another test.
    private func ensureAlbum(for purpose: String) {
        guard tap(tabButton("Alben"), "albums tab before \(purpose)") else { return }
        let empty = app.staticTexts["Noch keine Alben"]
        let anyAlbum = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label MATCHES %@", "(.*, )?[0-9]+ Fotos?")).firstMatch
        // An album with photos (an empty Albumist album has happened, UI run 43949880264).
        let album = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label MATCHES %@", "(.*[^0-9.])?[1-9][0-9.]* Fotos?")).firstMatch
        // The tab shows its rows or says it has none.
        let shown = UITestWait.holds(timeout: 10) { empty.exists || anyAlbum.exists }
        if !shown {
            print("UI_STEP_MISSING albums tab before \(purpose)")
            XCTFail("The albums tab showed neither an album row nor \"Noch keine Alben\" before \(purpose)")
        }
        let made = empty.exists || !album.exists
        print("UI_FACT albums tab without an album with photos before \(purpose) \(made)")
        if made, openManualPlan("Testalbum Rundgang"),
           tap(app.buttons["plan.apply"], "apply the album for \(purpose)", timeout: 30) {
            let done = button("Rückgängig machen").waitUntilExists(timeout: 900)
            let doneAt = Date()
            print(done ? "UI_STEP_OK album for \(purpose)" : "UI_STEP_MISSING album for \(purpose)")
            XCTAssertTrue(done, "The album for \(purpose) was not created")
            // The plan ran from the "Zu Album hinzufügen" sheet: start the app again, as
            // applyRecommended does, so no sheet is left over the tab bar; with its pacing (the
            // app stores the finished plan after the result shows, no element says when), so the
            // restart does not cut the plan off.
            UITestWait.atLeast(2, since: doneAt)
            launch()
            UITestWait.appears(app.tabBars.firstMatch, "tab bar after the album for \(purpose)", timeout: 60)
            // Evidence that it was stored: no "wurde unterbrochen" card for it after the restart.
            let cut = anything("wurde unterbrochen").waitUntilExists(timeout: 5)
            print("UI_FACT album plan for \(purpose) interrupted by the restart \(cut)")
            XCTAssertFalse(cut, "The album plan for \(purpose) shows as interrupted after the restart")
        }
        tap(tabButton(UITestScreens.StartPage.title), "start page before \(purpose)")
        _ = app.navigationBars[UITestScreens.StartPage.title].waitUntilExists(timeout: 10)
        guard made else { return }
        // After a plan the analysis starts again on its own time: up to 2 s for its "Pause",
        // then the overview idle over three checks (as in ensureHistory, without a fixed pause).
        _ = UITestWait.holds(timeout: 2) { app.buttons["Pause"].exists }
        _ = waitStable("analysis before \(purpose)", timeout: 180) { analysisIdle }
    }

    /// Third run: every tab, every row, one level deep.
    func test3_TapThroughSweep() {
        continueAfterFailure = true
        let prepared = Date()
        prepare("test3")
        UITestWait.appears(app.tabBars.firstMatch, "tab bar before the sweep", timeout: 60)
        ensureAlbumForSweep()
        // The old 5 s at least (second review of C2): the start page settles before the sweep.
        UITestWait.atLeast(5, since: prepared)
        // A sweep that reaches nothing proves nothing: every tab and the suggestions list must
        // lead somewhere, the albums tab too (the test made an album above when it had none).
        func check(_ tab: String, _ reached: Int) {
            print("UI_SWEEP_TAB \(tab) \(reached)")
            if reached == 0 { XCTFail("The sweep reached no screen from \(tab)") }
        }
        check(UITestScreens.StartPage.title, sweep(UITestScreens.StartPage.title, depth: 0))
        for tab in ["Unsortiert", "Alben", "Suchen"] {
            let button = tab == "Suchen" ? searchTabButton() : tabButton(tab)
            guard button.waitUntilExists(timeout: 5) else {
                print("UI_STEP_MISSING sweep tab \(tab)")
                XCTFail("No tab \(tab) for the sweep")
                continue
            }
            button.tap()
            // pacing: kept, the sweep reads the tab's rows and title right after; no one element
            // says a tab's content is complete, and a title read mid-switch fails "back".
            sleep(2)
            if tab == "Suchen" {
                check(tab, sweepSearch())
            } else if tab == "Alben" && app.staticTexts["Noch keine Alben"].exists {
                print("UI_SWEEP_TAB Alben 0 (empty)")
                XCTFail("\"Noch keine Alben\": the sweep has no album to open (ensureAlbumForSweep)")
            } else {
                check(tab, sweep(tab, depth: 0))
            }
        }
        // A list of suggestions, the screen that had dead rows: the trips behind "Alle anzeigen".
        // Back on the start page before looking for it: a tab tap while the search is still
        // active can leave the app on "Suchen" (UI run 43964816778). The list of all suggestions
        // has the same title; only the start page has the gear "Einstellungen".
        let startPage = app.navigationBars[UITestScreens.StartPage.title]
        let gear = app.buttons["Einstellungen"]
        var tries = 0
        UITestScreens.Search.leave(app, "sweep, back to the start page")
        repeat {
            tabButton(UITestScreens.StartPage.title).tap()
            // Up to the second of the old pause, then the three of the loop's check, as before.
            _ = UITestWait.holds(timeout: 1) { startPage.exists && gear.exists }
            tries += 1
        } while !(startPage.waitUntilExists(timeout: 3) && gear.exists) && tries < 3
        if UITestScreens.StartPage.openList(app, area: "trips", "suggestions for the sweep", timeout: 5) {
            // pacing: kept, the sweep reads the list's title as its start right after; read
            // during the push it would take the start page's and fail "back".
            sleep(2)
            check("Deine Reisen", sweep("Deine Reisen", depth: 0))
            back()
        } else {
            print("UI_STEP_MISSING sweep suggestions")
            // What the start page showed instead (UI runs 43930271358, 43930277920, 43949880264
            // left no picture of it): screen title, buttons and the analysis line.
            let buttons = app.buttons.allElementsBoundByIndex.prefix(30).map(\.label).filter { !$0.isEmpty }
            print("UI_FACT sweep start page: \(screenTitle) | \(buttons.joined(separator: " | "))")
            shot("x-sweep-no-suggestions")
            XCTFail("No \"Alle anzeigen\" of the trips on the start page for the sweep")
        }
        print("UI_SWEEP_DONE")
    }

    // MARK: Safety backup, moved to a faster test (rebuild stage S6)

    // test4_DecisionsComeBackAfterRebuild ran here until 29.11.2026 (about 8 simulator minutes).
    // What it asserted is checked on Linux now: AlbumistStoreTests RebuildRestoreTests (the copy
    // written, the database set aside, decisions, album records and history back once, through
    // `SafetyBackup.restoreAtLaunch`, which `AppModel.restoreFromBackupIfNeeded` calls). The
    // switches `-AlbumistUITestBackup` and `-AlbumistUITestRebuildDatabase` stay for runs by hand.

    /// Fifth run: the app is closed while a plan runs. The next start offers to continue,
    /// undo or leave it; "Nur Erledigtes behalten" keeps what was done, the change list says so and
    /// "Fehlendes erneut versuchen" makes a plan with only the missing steps.
    /// (Fortsetzen and Rückgängig: DeviceConditionUITests.test07.)
    func test5_InterruptedPlanCanBeLeftAndRetried() {
        continueAfterFailure = true
        // The first change in Photos goes through at once, every later one waits until the app
        // is ended (`-AlbumistUITestHoldPlan`, 900 s), so the app is always closed half way. With
        // 30 s (`-AlbumistUITestSlowPlan`) the end came 43 s after the plan started on a Mac at
        // load 333–494, the plan was done and no card came (UI run 48398130511). The relaunch
        // below has no switch: "Fehlendes erneut versuchen" runs at full speed.
        prepare("test5", then: ["-AlbumistUITestHoldPlan"])
        _ = waitStable("analysis idle before interruption", timeout: 120) { analysisIdle }
        // Something to apply: the selection of earlier runs, else the recommended ones, else a
        // new album of two photos. Tests 1c and 4 apply the recommended suggestions on this
        // simulator first, so often only one that is not recommended is left (UI run
        // 43930271358: "1 Vorschlag prüfen", nothing to select, "Missing: open plan for
        // interruption"). Any plan of two or more changes is cut off by the slow plan.
        guard openRecommendedPlan("interruption") else {
            print("UI_STEP_MISSING plan for interruption")
            XCTFail("No plan to interrupt could be opened")
            return
        }
        guard tap(app.buttons["plan.apply"], "start plan for interruption", timeout: 30) else { return }
        // The app is closed only once the plan has left its preview (the sorting show or the
        // running card instead of the button): a fixed 5 s after the tap closed it before the
        // plan had started on a slow simulator, and no card came (UI run 44012530107).
        let tapped = Date()
        let left = waitGone(app.buttons["plan.apply"], timeout: 30)
        print("UI_FACT plan left its preview: \(left) after \(Int(Date().timeIntervalSince(tapped))) s")
        // pacing: the plan runs 5 s before the app is closed (the test's design); its start is checked above
        sleep(5)
        // Read by identifier: the running card's title ("Alben werden angelegt") is covered by
        // the sorting show, and a query over every element during the show took long on a slow
        // simulator (device test 07, UI run 44202318875).
        print("UI_FACT plan running when the app was closed: \(left && !app.buttons["result.receipt"].exists)")
        shot("49-plan-before-close")
        UITestAppEnd.end(app, "during the plan")
        // pacing: kept, a gap after the process has ended (awaited in UITestAppEnd.end) before
        // the next launch; no element shows what iOS still does with the ended app.
        sleep(2)
        launch()
        let card = anything("Anlegen wurde unterbrochen")
        guard card.waitUntilExists(timeout: 30) else {
            // Not silent any more: with the slow plan this means the interruption was lost.
            print("UI_STEP_MISSING interruption card")
            shot("x-no-interruption-card")
            XCTFail("No interruption card although the app was closed in the middle of a plan")
            return
        }
        print("UI_STEP_OK interruption card")
        let keep = app.buttons["interrupted.keep"]
        // The card with its buttons (the audit then waits for a still tree itself). Not
        // asserted: the tap on "keep" below is.
        _ = UITestWait.holds(timeout: 5) { keep.exists }
        shot("50-interrupted"); audit("interrupted card")
        if !keep.isHittable {
            app.swipeUp()
            // pacing: kept, the scroll comes to rest before the tap measures the element's place
            sleep(1)
        }
        guard tap(keep, "leave interrupted plan as it is") else { return }
        let gone = waitGone(card, timeout: 30)
        print(gone ? "UI_STEP_OK interruption card gone after keep" : "UI_STEP_MISSING interruption card gone after keep")
        XCTAssertTrue(gone, "The interruption card stayed after \"Nur Erledigtes behalten\"")
        // pacing: kept, the app stores the kept plan in the history after the card has gone; the
        // newest history row is opened next, and no element says it is written.
        sleep(2)
        shot("50b-after-keep")

        // The kept plan is the newest history row (in the tab "Alben" since 5C); its receipt
        // says what is missing.
        guard tap(tabButton("Alben"), "albums tab after keep"),
              UITestScreens.Albums.openHistory(app, "history after keep", timeout: 5) else { return }
        let row = app.buttons["history.row"].firstMatch
        // The history with its newest row free to tap (not asserted: the tap is).
        _ = UITestWait.holds(timeout: 10) { row.exists && row.isHittable }
        guard tap(row, "kept plan in history", timeout: 10) else { return }
        // The receipt loads after the screen opens (an empty list until then): its share button
        // comes with it. Not asserted: the check below is.
        _ = UITestWait.holds(timeout: 20) { app.buttons["Liste teilen"].exists }
        let partial = anything("Teilweise angelegt").waitUntilExists(timeout: 5)
        print(partial ? "UI_STEP_OK kept plan is partial" : "UI_STEP_MISSING kept plan is partial")
        XCTAssertTrue(partial, "The kept plan does not say it is partial")
        shot("51-kept-receipt"); audit("kept receipt")
        let retry = app.buttons["receipt.retry"]
        var more = 0
        while !(retry.exists && retry.isHittable) && more < 6 { app.swipeUp(); more += 1 }
        // pacing: kept, the scroll comes to rest before the tap measures the element's place
        // (and the screenshot)
        sleep(1)
        shot("52-receipt-repair")
        guard tap(retry, "retry missing steps", timeout: 10) else { return }
        let plan = app.navigationBars["Vorschau"].waitUntilExists(timeout: 20)
        print(plan ? "UI_STEP_OK retry plan opened" : "UI_STEP_MISSING retry plan opened")
        XCTAssertTrue(plan, "\"Fehlendes erneut versuchen\" did not open a plan")
        // The plan's content, not only its bar (the audit then waits for a still tree itself).
        // Not asserted: the tap on "Jetzt anlegen" below is.
        _ = UITestWait.holds(timeout: 30) { planContentShown() }
        shot("53-retry-plan"); audit("retry plan")
        if tap(app.buttons["plan.apply"], "apply retry plan", timeout: 30) {
            let done = button("Rückgängig machen").waitUntilExists(timeout: 300)
            print(done ? "UI_STEP_OK retry plan finished" : "UI_STEP_MISSING retry plan finished")
            XCTAssertTrue(done, "The retry plan did not finish")
            // pacing: kept, the result card fades and scales in before the screenshot (as in test 1)
            sleep(1)
            shot("54-retry-result")
        }
    }
    // MARK: Analysis keeps going

    /// Sixth run (first device test 15.11.: "bricht die Suche ab", "die Zahlen werden kleiner",
    /// "läuft es weiter, wenn man den Tab wechselt?"): a full analysis, made slow on purpose,
    /// survives leaving the app, coming back and switching tabs. Its count never goes down,
    /// it never starts at step 1 again, and it ends with every photo analysed. Then the trial
    /// year: choosing one shows it on the overview, "Alle Jahre" takes it back.
    func test6_AnalysisKeepsGoingThroughBackgroundAndTabs() {
        continueAfterFailure = true
        prepare("test6")
        // A launch of its own, not `prepare`'s: the slowed analysis must not be the one that
        // finishes a cut-off analysis there.
        launch(["-AlbumistUITestSlowAnalysis"])
        _ = waitStable("analysis idle before rebuild", timeout: 300) { analysisIdle }
        // A full run from scratch: "Analyse neu aufbauen" in the settings.
        guard tap(app.buttons["Einstellungen"], "settings for rebuild") else { return }
        let list = app.collectionViews.firstMatch
        let rebuild = app.buttons["Analyse neu aufbauen"]
        var swipes = 0
        while !(rebuild.exists && rebuild.isHittable) && swipes < 12 { (list.exists ? list : app).swipeUp(); swipes += 1 }
        tap(rebuild, "rebuild analysis")
        let confirmRebuild = app.buttons["Neu aufbauen"]
        tap(confirmRebuild, "confirm rebuild")
        // The dialog has closed, so "Fertig" of the settings is not behind it. On a Mac at load 714
        // (UI run 44880878362) it took longer than the 5 s this waited before, "Fertig" was not
        // tapped, and the rest of the test ran under the settings sheet: every later step missed.
        // Now the dialog has 20 s, and the settings must close, both said by name when they do not.
        UITestWait.disappears(confirmRebuild, "rebuild dialog closed", timeout: 20)
        // The rebuild is a run the user started, so the app asks for notifications now; that
        // system question took the "Fertig" tap in full UI run 45567316233 (flow-other): its
        // screenshot 60 shows the settings open under "“Albumist” Would Like to Send You
        // Notifications", still there 58 s after the rebuild (`system alert in front before the Home press`). As for the trial year (1c1f39d): answer it first,
        // and tap once more, with a screenshot, when the settings did not close within 10 s.
        UITestWait.clearSystemAlert("after the rebuild, before closing the settings")
        let settingsDone = app.buttons["Fertig"]
        let settingsBar = app.navigationBars["Einstellungen"]
        if settingsDone.exists { settingsDone.tap() }
        if !UITestWait.holds(timeout: 10, { !settingsBar.exists }) {
            print("UI_FLAKY_RETRY \(UITestWait.testID(self)) settings still open 10 s after \"Fertig\" after the rebuild, tapped again")
            UITestWait.clearSystemAlert("after a \"Fertig\" that closed nothing")
            shot("x-settings-not-closed-rebuild")
            if settingsDone.exists { settingsDone.tap() }
        }
        UITestWait.disappears(settingsBar, "settings closed after the rebuild", timeout: 20)

        var seen: [(step: Int, done: Int, total: Int)] = []
        func record(_ moment: String) {
            guard let count = analysisCount() else {
                print("UI_FACT analysis \(moment): no count (running \(app.buttons["Pause"].exists))")
                return
            }
            print("UI_FACT analysis \(moment): step \(count.step) \(count.done)/\(count.total)")
            if let last = seen.last {
                let back = count.step < last.step || (count.step == last.step && count.total == last.total && count.done < last.done)
                print(back ? "UI_STEP_MISSING count never goes back (\(moment))" : "UI_STEP_OK count never goes back (\(moment))")
                XCTAssertFalse(back, "The analysis went back at \(moment): \(last) -> \(count)")
            }
            seen.append(count)
        }

        // Wait for the image analysis (step 4), where most of the time goes.
        let inContent = waitStable("analysis reached the images", timeout: 300, stableChecks: 1) { (analysisCount()?.step ?? 0) >= 4 }
        XCTAssertTrue(inContent, "The analysis did not reach the image step")
        record("before leaving")
        shot("60-analysis-running"); audit("analysis running")
        lookAtAnalysisDetails()

        // In the foreground the count moves (run 43743310212 printed only "0/246" while the
        // app was away, which says nothing about the foreground).
        let start = analysisCount()
        let moved = waitStable("progress moves in the foreground", timeout: 60, stableChecks: 1) {
            guard let start else { return true }
            guard let now = analysisCount() else { return analysisIdle }
            return now.step > start.step || (now.step == start.step && now.done > start.done)
        }
        print(moved ? "UI_STEP_OK progress moves in the foreground" : "UI_STEP_MISSING progress moves in the foreground")
        XCTAssertTrue(moved, "The analysis progress did not move in the foreground for 60 s")
        record("in the foreground")

        // Leave the app (on the simulator iOS holds it right away) and come back: in the
        // background for at least the old 8 s, counted once iOS has it there.
        UITestWait.toBackground(app, "during the analysis", atLeast: 8, in: self)
        UITestWait.toForeground(app, "after the background during the analysis", in: self)
        // Running or done, polled (no 10 s extra when it is already done), and for at least the
        // old 3 s no "Fortsetzen": a pause that comes a moment after the return is seen too
        // (second review of C2).
        UITestWait.until("analysis still there after background", timeout: 10) { app.buttons["Pause"].exists || analysisIdle }
        UITestWait.never("analysis not paused by the background", for: 3) { app.buttons["analysis.resume"].exists }
        record("after background")
        shot("61-after-background")

        // Switch tabs while it runs, then back to the start page.
        for name in ["Unsortiert", "Alben"] {
            // pacing: a while on each tab during the analysis (the test's design); the tap is checked
            if tap(tabButton(name), "tab \(name) during analysis") { sleep(3) }
        }
        tap(tabButton(UITestScreens.StartPage.title), "back to the start page during analysis")
        // pacing: kept, the start page's card is read once after the old time: each look for it
        // reads the whole tree, which held the app's main thread during the analysis (UI run
        // 43979263666), so it is not polled here.
        sleep(2)
        record("after tabs")
        shot("62-after-tabs")

        // It goes on and ends with every photo analysed.
        var checks = 0
        while !analysisIdle && checks < 300 {
            // pacing: the poll's interval
            sleep(3)
            if checks % 5 == 0 { record("while running") }
            checks += 1
        }
        let done = waitStable("analysis finished after background and tabs", timeout: 60) { analysisIdle }
        XCTAssertTrue(done, "The analysis did not finish after background and tabs")
        assertEveryPhotoAnalysed("after background and tabs")
        shot("63-analysis-done"); audit("analysis done")

        // "Neu prüfen" (in the sheet "Analyse" since wave 1) finds nothing new, and the sheet
        // says so once the check has ended. Z172: before the tap on "Analyse fertig", a check of the app's own after the
        // run comes first and is waited out (`UITestScreens.Analysis.settleBeforeTap`, in `openSheet`).
        if UITestScreens.Analysis.checkAgain(app, "check again") {
            let idle = waitStable("check finished", timeout: 120) { analysisIdle }
            // Said as what it is: the check did not end, so no sheet was asked for (review T8 of
            // H14's round 2: the failure read "The sheet is not open").
            XCTAssertTrue(idle, "The check did not finish within 120 s after \"Neu prüfen\"")
            let opened = idle && UITestScreens.Analysis.openSheet(app)
            // Sheets in a fitting size (DS-12b): at the standard text size a short sheet like
            // "Analyse" opens half high, its "Fertig" in the lower part of the screen. Measured
            // as soon as the sheet is open, whatever its line says (review S6 of H14: waiting for
            // the line skipped the check without a word when the line came late).
            let sheetDone = app.buttons["analysis.summary.done"]
            if idle {
                XCTAssertTrue(sheetDone.exists, "The sheet \"Analyse\" is not open with its \"Fertig\" after \"Neu prüfen\" (opened: \(opened))")
            }
            if sheetDone.exists {
                // Once the sheet stands still: two equal reads half a second apart, so a sheet
                // still sliding up is not measured on its way (review T8).
                var last: CGFloat?
                let still = UITestWait.holds(timeout: 5) {
                    let now = sheetDone.frame.minY
                    defer { last = now }
                    return now == last
                }
                let top = last ?? sheetDone.frame.minY
                print("UI_FACT sheet Analyse: Fertig at y \(Int(top)) of \(Int(app.frame.height)) (still \(still))")
                XCTAssertTrue(still, "The sheet \"Analyse\" was still moving after 5 s")
                XCTAssertGreaterThan(top, app.frame.height * 0.4, "The sheet \"Analyse\" does not open half high at the standard text size")
            }
            let said = opened && anything("keine neuen Fotos").waitUntilExists(timeout: 5)
            print(said ? "UI_STEP_OK check says no new photos" : "UI_STEP_MISSING check says no new photos")
            shot("64-check-again")
            UITestScreens.Analysis.closeSheet(app)
        }

        // Trial year: chosen in the settings, shown on the overview, taken back there.
        let year = Calendar.current.component(.year, from: Date())
        // A system alert can be in front here: "Neu prüfen" is a run the user started, and that is
        // when the app asks for notifications. In UI runs 44886315629 and 44897908649 (flow-other)
        // the tap on "Einstellungen" opened nothing for 20 s while the Mac was not busy; the
        // notification question is answered here as everywhere ("Nicht erlauben"), any other
        // alert is named in the log, and a tap that opened nothing is tried once more.
        UITestWait.clearSystemAlert("before the trial-year settings")
        if tap(app.buttons["Einstellungen"], "settings for trial year") {
            let settingsBar = app.navigationBars["Einstellungen"]
            if !UITestWait.holds(timeout: 10, { settingsBar.exists }) {
                print("UI_FLAKY_RETRY \(UITestWait.testID(self)) settings did not open 10 s after the tap for the trial year, tapped again")
                UITestWait.clearSystemAlert("after a settings tap that opened nothing")
                shot("x-settings-not-open-trial-year")
                if app.buttons["Einstellungen"].exists { app.buttons["Einstellungen"].tap() }
            }
            UITestWait.appears(settingsBar, "settings open for the trial year", timeout: 20)
            let picker = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Albumist arbeitet mit")).firstMatch
            if tap(picker, "trial year picker", timeout: 30) {
                let onlyYear = app.buttons["Nur \(year)"]
                tap(onlyYear, "choose \(year)")
                // The menu has closed (not asserted: the overview's note below is).
                _ = UITestWait.holds(timeout: 5) { !onlyYear.exists }
            }
            shot("65-settings-trial-year")
            if app.buttons["Fertig"].exists { app.buttons["Fertig"].tap() }
            UITestWait.disappears(app.navigationBars["Einstellungen"], "settings closed after the trial year", timeout: 20)
            // Its note, or the card of a year without photos (the demo library has none of this year).
            let note = UITestScreens.TrialYear.shown(app)
            let shown = note.waitUntilExists(timeout: 20)
            print(shown ? "UI_STEP_OK trial year on overview" : "UI_STEP_MISSING trial year on overview")
            XCTAssertTrue(shown, "The chosen year is not shown on the overview")
            _ = waitStable("analysis idle with trial year", timeout: 300) { analysisIdle }
            shot("66-overview-trial-year")
            // "Alle Jahre" beside the note or "Ganze Mediathek dazunehmen" under it, as the line fits.
            if tap(UITestScreens.TrialYear.allYearsButton(app), "take in all years") {
                let gone = waitGone(note, timeout: 20)
                print(gone ? "UI_STEP_OK trial year taken back" : "UI_STEP_MISSING trial year taken back")
                // prepare() repairs a year left on for the tests after this one; here it fails.
                XCTAssertTrue(gone, "The trial year did not go after taking in all years")
                _ = waitStable("analysis idle after all years", timeout: 300) { analysisIdle }
                shot("67-overview-all-years")
            }
        }
    }

    // MARK: Personal places, moved to faster tests (rebuild stage S6)

    // test7_PersonalPlaceAsksForName ran here until 29.11.2026. What it asserted is checked
    // without a simulator now: AlbumistTests AppModelPersonalPlaceTests (what the card and the
    // main button offer with and without a typed name, nothing stored by typing) and on Linux
    // PersonalPlaceNameSourceTests (the field's label and examples, "Namen eingeben" puts the
    // keyboard there, Return only closes it, "Anpassen" edits the same name, the name is stored
    // only when the album is made) and ProposalCardTextTests. The field's look is for the
    // screenshot tests (plan of 26.11.2026 section 4).

    // MARK: Taking a photo out of a suggestion

    /// Review P3-01 = G3-04 (18.11.): "N aus Vorschlag entfernen" sat in the bottom bar behind
    /// the tab bar (screenshot ui-08a-suggestion-photos), and test1 only selected a photo and
    /// never tapped the button. Here a photo is selected, the button is tapped, and the
    /// suggestion has one photo less in the facts line under its name ("16 Fotos · 12. bis 16.
    /// Oktober"). Since A159 point 7 (Fuchs 17.12.2026, E30-90) nothing asks first: a note "1 Foto
    /// aus „…“ entfernt" with "Rückgängig" shows, and "Rückgängig" puts the photo back. Since
    /// wave 1 the photos are on the suggestion's page, whose tab bar is hidden for good: while
    /// selecting, the system's bottom bar holds the button; afterwards the page's own bar ("Nicht
    /// jetzt" and the filled button) is back, and still no tab bar.
    func testRemovePhotoFromSuggestion() {
        continueAfterFailure = true
        prepare("testRemovePhotoFromSuggestion")
        // The last test of its group in flow-other: the flows before it made nearly every
        // suggestion (every UI run of design waves 1 to 3, the last 44878163259; test7 found its
        // personal place alone on the page). Without a list to open, the newest plans are taken
        // back, as the locked tests do (four: the newest need not come from suggestions), and the
        // app starts again on the suggestions they gave back.
        var listed = UITestScreens.StartPage.openList(app, area: areaToRemoveAPhotoFrom(), "open suggestions to remove a photo", timeout: 10)
        if !listed {
            print("UI_FACT remove a photo: no list of suggestions on the start page, taking back the newest plans")
            if UITestScreens.Albums.takeBackNewestPlans(app, limit: 4, "remove a photo") > 0 {
                let offered = UITestWait.holds(timeout: 120) {
                    app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "startPage.all.")).firstMatch.exists
                }
                print("UI_FACT remove a photo: a list of suggestions after taking back: \(offered)")
                prepare()
                listed = UITestScreens.StartPage.openList(app, area: "trips", "open suggestions to remove a photo", timeout: 30)
            }
        }
        guard listed else {
            shot("x-no-list-to-remove-a-photo")
            XCTFail("Missing: a list of suggestions on the start page, not even after taking plans back")
            return
        }
        guard UITestScreens.Cards.open(suggestionRow(), in: app, "open a suggestion to remove a photo"),
              UITestWait.until("suggestion page", timeout: 5, { UITestScreens.SuggestionPage.isShown(app) }) else { return }

        var seen: Int?
        UITestWait.until("number of the suggestion's photos", timeout: 5) {
            seen = UITestScreens.SuggestionPage.photoCount(app)
            return seen != nil
        }
        guard let before = seen else { return }
        print("UI_FACT suggestion photos before \(before)")
        guard before >= 2 else {
            XCTFail("The first suggestion has \(before) photo(s): nothing to take out and keep")
            return
        }

        guard takeOnePhotoOut() else { return }
        let remove = app.buttons["proposalPhotos.remove"]

        var after: Int?
        let fewer = UITestWait.until("suggestion has one photo less", timeout: 15) {
            after = UITestScreens.SuggestionPage.photoCount(app)
            return after == before - 1
        }
        print("UI_FACT suggestion photos after \(after.map { String($0) } ?? "-")")
        XCTAssertEqual(after, before - 1, "Taking one photo out of the suggestion did not lower its count by one")
        guard fewer else { return }
        // Selecting ended: the page's own bar is back and in reach; the tab bar stays hidden.
        XCTAssertTrue(pageBarCameBack(after: remove), "After taking a photo out, the page's bar (\"Nicht jetzt\" and the filled button) did not come back")
        XCTAssertFalse(tabBarHittable(), "The tab bar shows on the suggestion's page after taking a photo out (it is hidden there for good)")
        shot("08f-photo-taken-out")
        // "Rückgängig" in its note puts the photo back: the count is as before (which photos come back: Linux
        // `TakenOutUndoTests`, through the model `AppModelUndoNoteTests`).
        if tap(app.buttons["changeNote.undo"], "Rückgängig after taking the photo out", timeout: 5) {
            let again = UITestWait.until("suggestion has its photos again", timeout: 15) {
                UITestScreens.SuggestionPage.photoCount(app) == before
            }
            XCTAssertTrue(again, "\"Rückgängig\" did not put the photo back into the suggestion")
            UITestWait.disappears(app.descendants(matching: .any)["changeNote.banner"], "note gone after Rückgängig", timeout: 5)
        }
        // In reach: a tap on "Nicht jetzt" sets the suggestion aside and leaves its page.
        guard tapNotNow() else { return }
        let left = UITestWait.until("the suggestion's page left by \"Nicht jetzt\"", timeout: 5) { !UITestScreens.SuggestionPage.isShown(app) }
        XCTAssertTrue(left, "After taking a photo out, a tap on \"Nicht jetzt\" did not leave the suggestion's page")
    }

    /// `testRemovePhotoFromSuggestion`: "Weitere Alben" while it has open ones, as their page has
    /// "Nicht jetzt" in its bar, which the last step taps; else the trips, whose page has it in its
    /// menu (a trip's photo is taken out in `FrameUITests.test4` too, by a long press).
    private func areaToRemoveAPhotoFrom() -> String {
        let more = app.buttons["startPage.all.more"]
        return more.waitUntilExists(timeout: 10) && more.label.contains("Vorschl") ? "more" : "trips"
    }

    /// `testRemovePhotoFromSuggestion`: "Nicht jetzt" where the page has it, in its bar or, on a
    /// trip's page, in its "…" menu.
    private func tapNotNow() -> Bool {
        let notNow = app.buttons["proposal.notNow"]
        if notNow.exists {
            notNow.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            return true
        }
        return tap(moreActionsButton(), "the trip's menu for Nicht jetzt", timeout: 5)
            && tapMenuItem(menuItem("proposal.more.notNow", "Nicht jetzt"), "Nicht jetzt in the trip's menu")
    }

    /// `testRemovePhotoFromSuggestion`: the selection ended and the page's own bar is back and in
    /// reach within 5 s. The selection ends as the photo leaves (UI run 45567033486: it waited for
    /// the suggestion to be matched again, over 5 s); when the bar is not back, what stood in the
    /// way is said.
    private func pageBarCameBack(after remove: XCUIElement) -> Bool {
        let notNow = app.buttons["proposal.notNow"]
        let create = app.buttons["proposal.create"]
        let back = UITestWait.until("the page's bar back after taking the photo out", timeout: 5) {
            // Shown on the screen; XCTest's `isHittable` says no for it before picking too (a
            // toolbar as large as the screen in front, UI run 45695824722): the test taps it.
            // A trip's bar has no "Nicht jetzt" (its menu has it): its album's button then.
            let main = notNow.exists ? notNow : create
            return !remove.exists && create.exists && main.isEnabled && app.windows.firstMatch.frame.contains(main.frame)
        }
        if !back {
            print("UI_FACT the page's bar after taking the photo out: remove \(remove.exists) (hittable \(remove.exists && remove.isHittable)), "
                  + "\"Nicht jetzt\" \(notNow.exists) (hittable \(notNow.exists && notNow.isHittable), enabled \(notNow.exists && notNow.isEnabled)), "
                  + "main button \(create.exists), \"Auswählen\" \(app.buttons["proposalPhotos.select"].exists); "
                  + "\"Nicht jetzt\" at \(notNow.exists ? "\(notNow.frame)" : "-"), bars \(barsForRecord())")
        }
        return back
    }

    /// The toolbars XCTest sees, for the record of `testRemovePhotoFromSuggestion`: frame,
    /// identifier, whether hittable, and the identifiers of their buttons (UI run 45640160193:
    /// one as large as the screen stood over "Nicht jetzt", none visible on its picture).
    private func barsForRecord() -> String {
        app.toolbars.allElementsBoundByIndex.map { bar in
            let buttons = bar.buttons.allElementsBoundByIndex.map { $0.identifier.isEmpty ? $0.label : $0.identifier }
            return "\(bar.frame) id '\(bar.identifier)' hittable \(bar.isHittable) buttons \(buttons)"
        }.description
    }

    /// `testRemovePhotoFromSuggestion`: selects one photo of the suggestion in reach, taps
    /// "1 aus Vorschlag entfernen" once it is free to tap, and its note with "Rückgängig" shows
    /// (no question before: A159 point 7). False when a step failed.
    private func takeOnePhotoOut() -> Bool {
        // Before anything was picked: whether "Nicht jetzt" is in reach already, and the bars
        // XCTest sees, to compare with after (UI run 45640160193).
        let notNow = app.buttons["proposal.notNow"]
        print("UI_FACT before picking: \"Nicht jetzt\" \(notNow.exists) (hittable \(notNow.exists && notNow.isHittable)), bars \(barsForRecord())")
        guard tap(UITestScreens.SuggestionPage.selectPhotos(app), "select a photo to take out", timeout: 5) else { return false }
        guard let photo = UITestScreens.SuggestionPage.photoInReach(app) else {
            print("UI_STEP_MISSING a photo of the suggestion in reach")
            XCTFail("No photo of the suggestion came clear of the bars to be picked")
            return false
        }
        photo.tap()
        let remove = app.buttons["proposalPhotos.remove"]
        // The button names one photo and is in reach: no tab bar over it (the page hides it).
        let free = UITestWait.until("remove button free to tap", timeout: 5) {
            remove.exists && remove.isEnabled && remove.label.hasPrefix("1 ") && remove.isHittable && !tabBarHittable()
        }
        shot("08e-remove-from-suggestion")
        guard free else { return false }
        remove.tap()
        let note = app.descendants(matching: .any)["changeNote.banner"]
        guard UITestWait.appears(note, "note with Rückgängig after taking the photo out", timeout: 10) else { return false }
        shot("08e2-taken-out-note")
        return true
    }
}
