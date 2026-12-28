import XCTest
import UIKit
import Vision

/// Accessibility run on its own small iPhone (UI group "contrast", iPhone SE size, Reduce
/// Motion on; see `.github/ui-groups.json`). Unlike the UI flow, which only prints what the
/// audit finds, this test FAILS on real findings.
///
/// Since rebuild stage S5 (29.11.2026) it is one pass, `test6_MainScreensAuditedOnce`: Apple's
/// audit once over each main screen where it opens. The five walks before (test1-5: onboarding,
/// English, largest text in dark mode with the sorting show, landscape, Increase Contrast; 25-45
/// Mac minutes in two groups, and the contrast audit hung at the scrolled "lower" positions on
/// busy Macs, A28) are image tests in the app's unit tests (`App/AlbumistTests/ScreenImageTests`):
/// the checks of our own below run there on every screen and variant in seconds, and only the
/// audit and the tree check of the screens this pass opens run here (docs/TEST_PLAN.md, "S5").
///
/// Failing audit types (`performAccessibilityAudit`):
/// - `.contrast` "Contrast failed" (clearly below WCAG AA)
/// - `.textClipped` at the accessibility text sizes, for text on one line ("Gan…thek")
/// - `.hitRegion` (target too small to tap)
/// - `.sufficientElementDescription` (missing or useless VoiceOver label)
///
/// Failing checks of our own (from one snapshot of the accessibility tree per screen):
/// - a button or link without a label, and a button, link or switch labelled "-" or with an
///   SF Symbol name ("chevron.right"), which VoiceOver would read out. Images and the inner
///   knob of a toggle are left to the audit: the tree also lists elements VoiceOver never
///   visits (`accessibilityHidden` thumbnails, the switch inside a labelled toggle), the
///   audit only real accessibility elements.
/// - a visible format placeholder ("%lld", "%@") and, in the English run, German words
///   left in the interface (untranslated strings)
/// - text that runs off the side of the screen, except in a card that peeks in from the side
///   of a shelf (`SideShelfCheck`)
/// - a country row of the passport's list at the largest text size taller than its words need (a name
///   broken mid-word, review P3-11, `checkCountryRows`), and the folder label in the
///   settings cut on one line at any size (P3-17, `checkFullyShown`)
/// - "Zum Ergebnis" off screen or behind the tab bar while the sorting show runs
///   (P3-18, `expectSkipInReach`))
///
/// Also failing: an audit that does not complete in two attempts ("Audit failed to complete in
/// time", each attempt printed as `A11Y_AUDIT_ERROR`): the screen would otherwise pass unchecked.
///
/// Reported, not failing (`A11Y_WARN`), each with its reason:
/// - "Contrast nearly passed": the system `secondaryLabel` colour Apple uses for secondary
///   text is 3.3–3.4:1 on light backgrounds (5.9–6.4:1 in dark mode); the app keeps the
///   system colour, see the report in the commit
/// - findings on disabled controls (WCAG 1.4.3 exempts inactive components)
/// - findings on or under the system's Liquid Glass bars (navigation bar, tab bar, toolbar,
///   bottom search field): XCTest cannot measure text on glass (Apple's own "Fertig" button
///   fails there), and content scrolling under a bar is cut by design; so is content passing
///   under the preview's own opaque bar with "Jetzt anlegen" ("plan.bar", review P3-05) and
///   under the suggestion's bar with "Nicht jetzt" ("proposal.bar", design wave 1).
///   The elements inside that bar (its promise, button and notes) are not exempt: they are
///   audited like any content and fail the test (`ownBarElements`)
/// - contrast findings without an element on screens with such a bar: XCTest found text it
///   cannot attribute (text inside a combined row), which in the UI flow was always a row
///   passing under the tab bar
/// - text cut at the top or bottom edge of the screen (scrolled, not clipped)
/// - text in a card that peeks in from the side of a shelf (design wave 1: two cards and the
///   edge of the third, `CardShelf`), and the audit's findings on it, which it measures on the
///   few points on screen (`SideShelfCheck`, UI run 44852630315)
/// - `.textClipped` at standard text sizes and on text that already wraps: the audit also
///   reports text that only clips once it grows, and wrapped text whose every line is shown
///   (checked in the screenshots); the run at the largest size is the real test. There a text on
///   one line passes only when the picture of the screen shows all its letters (`PictureWords`, Z592)
/// - findings on emoji only (country flags are pictures, not text) and inside a labelled
///   picture (the scaled-down share image preview, read out as one image)
/// - "Contrast failed" that does not repeat in a second contrast audit two seconds later
///   (measured while the screen moved; see `confirmContrast`)
/// - positions: XCTest can scroll while it audits, so an element counts as under a bar when
///   it was there in the snapshot taken just before the audit or is there afterwards. Bars
///   reach 12 pt into the content (the scroll edge effect), the keyboard 48 pt (its word
///   suggestions, three unlabelled system buttons)
/// - `.dynamicType`, `.elementDetection` and `.trait` are not audited here: the tests run at
///   the largest text size anyway, which is the stronger check, and the Dynamic Type audit
///   flags the intentional caps (progress ring, share image, the bars fixed at the bottom with
///   their filled buttons: `pinnedBar()`, U-02)
///
/// Every screen also prints a screenshot (`PREVIEW_JPEG ui-a11y-…`), like the UI flow.
@MainActor
final class AccessibilityUITests: XCTestCase {
    private var app = XCUIApplication()
    private var auditFailures: [String] = []
    private var screenFailures: [String] = []
    /// The current launch runs at an accessibility text size.
    private var accessibilitySize = false
    /// Frames by label from the snapshot just before the audit (see the class comment).
    private var framesBeforeAudit: [String: [CGRect]] = [:]
    /// Labelled pictures that contain text (share image preview).
    private var pictureFrames: [CGRect] = []
    /// The open page of the passport's book on screen (`passport.page`): a drawing 345 points wide, made as wide as the iPhone allows.
    private var passportPages: [CGRect] = []
    /// Cards that peek in from the side of a shelf, from the tree check, for the audit.
    private var peekingCards: [CGRect] = []
    /// Rows of cards on screen, from the tree check, for the audit (`SideShelfCheck.isRow`).
    private var rows: [CGRect] = []
    /// The elements inside the preview's own bar ("plan.bar": promise, "Jetzt anlegen",
    /// notes) and the suggestion's ("proposal.bar") by label and frame, noted with the chrome
    /// frames: audited like any content, a finding on them fails as before; only what passes
    /// under a bar counts as under a bar.
    private var ownBarElements: [(label: String, frame: CGRect)] = []
    /// "Contrast failed" findings waiting for the second contrast audit.
    private var pendingContrast: [PendingContrast] = []
    /// A "contrast failed" finding: the element's label, the report line and the audit's detail.
    private struct PendingContrast {
        let label: String
        let line: String
        let detail: String
        let frame: CGRect?

        init(_ issue: XCUIAccessibilityAuditIssue, label: String, line: String) {
            self.label = label
            self.line = line
            detail = String(issue.detailedDescription.prefix(400))
            frame = issue.element?.frame
        }
    }

    private static let largestText = "UICTContentSizeCategoryAccessibilityXXXL"
    private static let failingAuditTypes: XCUIAccessibilityAuditType = [.contrast, .textClipped, .hitRegion, .sufficientElementDescription]

    /// Labels the walk taps, per language (from Localizable.xcstrings). Since design wave 1 the
    /// walk finds the start page's lists, "Deine ersten Alben", the suggestion cards and the
    /// preview's button by their identifiers (`UITestScreens`), the same in both languages.
    private struct Words {
        /// The tabs (decision 6B): the first one, "Reisen" since draft 1 of A95, is also the start page's title.
        var startTab: String
        var unsortedTab: String
        var albumsTab: String
        /// The start page's gear, and the settings' title.
        var settings: String
        var done: String
        var planTitle: String
        var undo: String
        /// The preview of the picture to share (`PassportShareView`).
        var sharePreview: String
        var searchQuery: String
        var country: String
        /// Titles of screens the walk opens and goes back from: it waits for their bar.
        var receiptTitle: String
        var historyTitle: String
        /// The label of the folder field in the settings (review P3-17: cut at the default size).
        var folderLabel: String
        /// What the screens show while they load (their spinners' labels): the walk waits until
        /// they are gone instead of a fixed time.
        var planLoading: String
        var photoLoading: String
        /// The sorting show's one VoiceOver element (SortingShow).
        var sortingShow: String
        /// The receipt's share button, there once the receipt is loaded (PlanReceiptView).
        var shareReceipt: String

        static let german = Words(startTab: UITestScreens.Tabs.german.suggestions, unsortedTab: "Unsortiert", albumsTab: "Alben",
                                  settings: "Einstellungen", done: "Fertig", planTitle: "Vorschau",
                                  undo: "Rückgängig machen", sharePreview: "Vorschau des Teilen-Bilds", searchQuery: "Rom", country: "Italien",
                                  receiptTitle: "Änderungen", historyTitle: "Verlauf und Rückgängig",
                                  folderLabel: "Ordner für neue Alben", planLoading: "Plan wird erstellt",
                                  photoLoading: "Foto wird geladen", sortingShow: "Fotos werden einsortiert",
                                  shareReceipt: "Liste teilen")
        static let english = Words(startTab: UITestScreens.Tabs.english.suggestions, unsortedTab: "Unsorted", albumsTab: "Albums",
                                   settings: "Settings", done: "Done", planTitle: "Preview",
                                   undo: "Undo", sharePreview: "Preview of the share image", searchQuery: "Rome", country: "Italy",
                                   receiptTitle: "Changes", historyTitle: "History and Undo",
                                   folderLabel: "Folder for New Albums", planLoading: "Creating plan",
                                   photoLoading: "Loading photo", sortingShow: "Sorting photos",
                                   shareReceipt: "Share List")
    }

    // MARK: Tests

    /// Apple's audit of the calm main screens (rebuild stage S5, 29.11.2026), in two launches on
    /// the small iPhone with Reduce Motion: German, light, default text size, and English, dark,
    /// the largest accessibility size (as test1-3 audited them before S5). Each time the start
    /// page after the analysis, an area's suggestions and one suggestion, the starter plan, the
    /// map "Deine Welt" with a trip and its film or photo story (`auditMap`, 1.12.2026), the
    /// passport, "Unsortiert", "Alben", the settings and the search; the welcome once, on a fresh
    /// simulator (`walk` with `short`: no "lower" position, where the contrast audit hung, A28).
    /// The audit's retry rule is the one of CLAUDE.md (`afterTwoHangs`, `contrastHangRetry`).
    /// Increase Contrast, the largest iPhone and the screens the short walk does not open are
    /// image tests (`ScreenImageTests`), with the checks of our own listed above.
    func test6_MainScreensAuditedOnce() {
        continueAfterFailure = true
        launch()
        // The welcome only on a fresh simulator (the group's own); a repeat finds the start page.
        if app.buttons["onboarding.letsGo"].waitUntilExists(timeout: 20) {
            check("audit onboarding welcome")
        } else {
            print("UI_FACT audit onboarding welcome not shown: the app was past it (a repeat), not audited here")
        }
        onboardAndSeed(checking: false)
        walk("audit", .german, short: true)
        auditSearch("audit")
        // The check of the demo library against the table of the fixed results, once per run (A100 1a): in this
        // launch, where it runs beside the audits, and read at the end. In the launch that wrote the photos
        // everything waited for it: iOS gave the first file name only 4 to 9 minutes after the writing (six full
        // runs, 20. to 22.12.2026; the names after it came within 2 s, A176).
        launch(english: true, textSize: Self.largestText, dark: true, checkingDemoLibrary: true)
        walk("audit en xxxl dark", .english, english: true, short: true)
        auditSearch("audit en xxxl dark", english: true)
        UITestOnboarding.expectDemoLibraryChecked(in: "audit")
        finish("main screens audited once")
    }

    // PROOF Z626 begin (short Mac proof, removed before the merge)
    /// Which parts of the map with an open trip have no name: the descriptions' audit alone on the same sheet over another piece of the map,
    /// with every node of the tree without a name beside it.
    func test9_ProofNamelessPartsOfTheMap() {
        continueAfterFailure = true
        launch()
        onboardAndSeed(checking: false)
        guard proofOpensTheMap() else { return }
        let sheetClose = app.buttons["worldmap.sheet.close"].firstMatch
        if !sheetClose.waitUntilExists(timeout: 10) {
            tapOverMap(app.descendants(matching: .any)["worldmap.trip"].firstMatch, "proof trip", timeout: 15)
        }
        guard UITestWait.appears(sheetClose, "proof trip sheet", timeout: 15) else { return }
        UITestWait.screenAtRest(app, "proof trip at rest")
        for round in 1...3 { proofNameless("trip \(round)") }
        print("PROOF_TREE \(app.debugDescription)")
        // The same sheet over another piece of the map: only the map changes.
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
        for (step, move) in [CGVector(dx: 0.3, dy: 0), CGVector(dx: 0.3, dy: 0), CGVector(dx: 0, dy: 0.2), CGVector(dx: 0, dy: 0.2)].enumerated() {
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: move.dx * app.frame.width, dy: move.dy * app.frame.height)))
            UITestWait.screenAtRest(app, "proof moved \(step + 1)")
            proofNameless("trip moved \(step + 1)")
        }
        proofOtherTrips(sheetClose)
    }

    private func proofOpensTheMap() -> Bool {
        let startTab = tabButton(Words.german.startTab)
        if startTab.waitUntilExists(timeout: 20) { startTab.tap() }
        let card = app.descendants(matching: .any)["startPage.map"].firstMatch
        guard card.waitUntilExists(timeout: 60) else {
            XCTFail("no card of the globe")
            return false
        }
        UITestScreens.Cards.reach(card, in: app)
        guard tap(card, "proof globe", timeout: 10), opened(app.descendants(matching: .any)["world.trip"].firstMatch, "proof globe") else { return false }
        UITestWait.screenAtRest(app, "proof globe at rest")
        return tap(UITestScreens.World.map(app), "proof map", timeout: 10)
    }

    private func proofOtherTrips(_ sheetClose: XCUIElement) {
        let countryList = app.descendants(matching: .any)["worldmap.countryList"].firstMatch
        guard tapOverMap(sheetClose, "proof all trips", timeout: 10), UITestWait.appears(countryList, "proof all trips", timeout: 10) else { return }
        UITestWait.screenAtRest(app, "proof all trips at rest")
        proofNameless("all trips")
        let trips = app.descendants(matching: .any).matching(identifier: "worldmap.trip")
        for index in 1...2 where trips.element(boundBy: index).exists {
            tapOverMap(trips.element(boundBy: index), "proof trip number \(index + 1)", timeout: 10)
            guard UITestWait.appears(sheetClose, "proof sheet of trip number \(index + 1)", timeout: 15) else { return }
            UITestWait.screenAtRest(app, "proof trip number \(index + 1) at rest")
            proofNameless("trip number \(index + 1)")
            tapOverMap(sheetClose, "proof back", timeout: 10)
            UITestWait.appears(countryList, "proof back to the trips", timeout: 10)
        }
    }

    private func proofNameless(_ step: String) {
        shot("proof-" + slug(step))
        var found = 0
        do {
            try app.performAccessibilityAudit(for: .sufficientElementDescription) { issue in
                found += 1
                print("PROOF_FINDING \(step) | element \(issue.element.map { "\($0.elementType.rawValue) '\($0.identifier)' \($0.frame)" } ?? "nil")")
                return true
            }
        } catch {
            print("PROOF_ERROR \(step) \(error.localizedDescription)")
        }
        guard let root = try? app.snapshot() else { return print("PROOF_NO_TREE \(step)") }
        var stack: [(node: any XCUIElementSnapshot, map: Bool)] = [(root, false)]
        var lines: [String] = [], count = 0
        while let (node, map) = stack.popLast() {
            count += 1
            let inMap = map || node.elementType == .map
            if node.label.isEmpty, node.children.isEmpty || node.elementType == .map {
                lines.append("PROOF_NAMELESS \(step) | type \(node.elementType.rawValue) id '\(node.identifier)' \(node.frame) in map \(inMap)")
            }
            stack.append(contentsOf: node.children.map { ($0, inMap) })
        }
        print("PROOF_RESULT \(step): \(found) findings, \(count) nodes, \(lines.count) without a name")
        lines.forEach { print($0) }
    }
    // PROOF Z626 end

    private func auditSearch(_ tag: String, english: Bool = false) {
        guard tap(searchTabButton(), "\(tag) search tab") else { return }
        UITestWait.appears(app.searchFields.firstMatch, "\(tag) search field shown", timeout: 10)
        UITestWait.never("\(tag) no keyboard before the search field is tapped", for: 1) { app.keyboards.firstMatch.exists }
        check("\(tag) search", english: english)
    }

    /// Onboarding, demo library and its analysis, when the app is at its first start. Test 1
    /// does this with an audit of every step; a later test that finds the app new does it
    /// without (run 43796844064: the simulator service dropped the first pass before any test
    /// ran, and the contrast pass met the welcome screen instead of the start page).
    /// Since decision 1A (17.11.) the onboarding is the welcome and the photo access, no areas
    /// page and no trial step: with the access the analysis starts at once (2A), and iOS asks
    /// about notifications only after "Bescheid sagen, wenn fertig" (3B).
    /// False when the app was past the onboarding already.
    @discardableResult
    private func onboardAndSeed(checking: Bool) -> Bool {
        let letsGo = app.buttons["onboarding.letsGo"]
        let welcome = letsGo.waitUntilExists(timeout: checking ? 30 : 10)
        if welcome {
            if !checking { print("UI_FACT app at its first start: onboarding and demo library first") }
            if checking { check("onboarding welcome") }
            tap(letsGo, "welcome")
            // The access page, pushed: its "Weiter" (or "Analyse starten" when the photos could
            // be read before). Not asserted: passing it is, below.
            _ = UITestWait.holds(timeout: 5) { app.buttons["access.continue"].exists || app.buttons["onboarding.start"].exists }
            if checking { check("onboarding access") }
            let reached = UITestOnboarding.passAccessPage(app)
            XCTAssertTrue(reached, "Onboarding did not reach the main screen")
        }
        let demo = button("Beispiel-Mediathek anlegen")
        let seeds = demo.waitUntilExists(timeout: welcome ? 30 : 5)
        if seeds {
            if seedDemoLibrary(demo) {
                // 900 s, not the 600 of the other groups: the contrast group's Mac is the busiest of
                // the run (it starts last, after the others): 460 s at load 332 (run 46393720937), over
                // 600 s at load 308 (run 46456160253, red); 43 s at load 63 in flow-full (BEFUNDE Z27).
                XCTAssertTrue(UITestOnboarding.demoLibraryCreated(app, timeout: 900), "Demo library not created")
            }
        } else if checking {
            print("UI_STEP_MISSING demo button")
            XCTFail("No \"Beispiel-Mediathek anlegen\" after the onboarding on a fresh simulator")
        }
        XCTAssertTrue(waitStable("analysis finished", timeout: 1200) { analysisIdle }, "Analysis did not finish")
        let test = checking ? "accessibility test 1" : "accessibility"
        if welcome || seeds {
            // This test watched the analysis run to its end: a partial count now is an early stop.
            UITestOnboarding.expectCompleteAnalysis(app, in: test)
        } else {
            // A relaunch into a library seeded earlier, whose analysis a restarted runner may have cut off.
            UITestOnboarding.finishInterruptedAnalysis(app, in: test)
        }
        return welcome
    }

    // MARK: Walk

    /// The start page "Reisen", an area's suggestions and one suggestion, the starter plan,
    /// map and passport, "Unsortiert", "Alben" with the history, search and settings;
    /// `short` leaves out the lower halves and the side screens.
    private func walk(_ tag: String, _ w: Words, english: Bool = false, applyStarter: Bool = false, short: Bool = false) {
        let startTab = tabButton(w.startTab)
        if startTab.waitUntilExists(timeout: 20) { startTab.tap() }
        UITestWait.appears(startPageGear(w), "\(tag) start page shown", timeout: 20)
        let allSuggestions = UITestScreens.StartPage.allSuggestions(app)
        // Its content, not only its bar: the way to a list the walk taps next. Not asserted here, the
        // tap below says when it is missing.
        _ = allSuggestions.waitUntilExists(timeout: 20)
        // check() waits for the screen to come to rest after every swipe before it.
        check("\(tag) start page", english: english)
        if !short {
            scrollUp("\(tag) start page lower", swipes: 2)
            check("\(tag) start page lower", english: english)
            app.swipeDown(); app.swipeDown(); app.swipeDown(); app.swipeDown()
            UITestWait.screenAtRest(app, "\(tag) start page back at the top")
        }
        // Sheets in a fitting size (DS-12b): at the largest text size every sheet opens full
        // height (half a screen would show two lines); "Analyse" through the settings.
        // test6 walks the largest text as "audit en xxxl dark" (second review of S5: "xxxl" alone never matched).
        if tag.contains("xxxl") {
            if UITestScreens.Analysis.openSheet(app) {
                let done = app.buttons["analysis.summary.done"]
                let top = done.exists ? done.frame.minY : -1
                print("UI_FACT \(tag) sheet Analyse: its done button at y \(Int(top)) of \(Int(app.frame.height))")
                XCTAssertTrue(done.exists && top < app.frame.height * 0.2, "At the largest text size the sheet \"Analyse\" does not open full height")
                shot("\(tag)-sheet-analysis")
                UITestScreens.Analysis.closeSheet(app)
                app.swipeDown(); app.swipeDown()
                UITestWait.screenAtRest(app, "\(tag) start page back at the top after the sheet")
            } else {
                XCTFail("\(tag): the sheet \"Analyse\" did not open from the settings")
                // An open sheet would cover the start page for the rest of the walk.
                UITestScreens.Analysis.closeSheet(app)
            }
        }

        // A list of suggestions (photo cards since wave 1) and one suggestion
        // A tap that landed elsewhere (on a bar) fails here by its name, not steps later.
        let cards = UITestScreens.SuggestionList.cards(app)
        if tap(UITestScreens.StartPage.allSuggestions(app), "\(tag) open suggestions", timeout: 20),
           opened(cards.firstMatch, "\(tag) suggestions") {
            check("\(tag) suggestions", english: english)
            // The grid builds its cards as they come near; at the largest text size one card
            // fills the screen. After each swipe the card has up to the old second to show.
            let card = cards.firstMatch
            var swipes = 0
            while !card.exists && swipes < 6 { app.swipeUp(); swipes += 1; _ = card.waitUntilExists(timeout: 1) }
            // The card opens by its body (its photo and name, `photoCard.body`); its one action
            // button beside would create or add instead.
            let body = card.buttons["photoCard.body"]
            if tap(body.exists ? body : card, "\(tag) open suggestion", timeout: 10) {
                let detailShown = UITestWait.holds(timeout: 5) { UITestScreens.SuggestionPage.isShown(app) }
                print(detailShown ? "UI_STEP_OK \(tag) suggestion opened" : "UI_STEP_MISSING \(tag) suggestion opened")
                XCTAssertTrue(detailShown, "Not opened: \(tag) suggestion (the tap landed elsewhere)")
                check("\(tag) suggestion detail", english: english)
                if !short {
                    scrollUp("\(tag) suggestion detail lower", swipes: 1)
                    check("\(tag) suggestion detail lower", english: english)
                }
                back("\(tag) suggestion detail", confirmed: detailShown)
                // Gone, not "the list is there": a page that never opened is already gone.
                UITestWait.until("\(tag) suggestion detail closed", timeout: 10) { !UITestScreens.SuggestionPage.isShown(app) }
            }
            back("\(tag) suggestions", confirmed: false)
            backOnStartPage(w, "\(tag) suggestions")
        }

        // "Deine ersten Alben" opens the plan; going back gives its picks back. Nothing is applied
        // any more before (test 3 went to the image tests, S5), so a start page without it means
        // the plan's preview goes unaudited: red (second review of S5).
        let starter = UITestScreens.StartPage.starterSet(app)
        if !starter.waitUntilExists(timeout: 8) {
            print("UI_STEP_MISSING \(tag) starter plan (no starter set on the start page)")
            XCTFail("\(tag): no starter set on the start page, the plan's preview was not audited")
        } else if tap(starter, "\(tag) open starter plan", timeout: 10) {
            let planShown = app.navigationBars[w.planTitle].waitUntilExists(timeout: 20)
            // A tap on the clear part of a row (largest text) that missed would otherwise pass
            // silently: the plan has to be open.
            print(planShown ? "UI_STEP_OK \(tag) starter plan opened" : "UI_STEP_MISSING \(tag) starter plan opened")
            XCTAssertTrue(planShown, "Not opened: \(tag) starter plan (the tap landed elsewhere)")
            if planShown {
                // The plan itself, not its spinner: the screen opens with "Plan wird erstellt".
                UITestWait.disappears(anything(exactly: w.planLoading), "\(tag) starter plan made", timeout: 30)
                check("\(tag) plan", english: english)
                expectApplyInReach("\(tag) plan", required: applyStarter)
                if !short {
                    scrollUp("\(tag) plan lower", swipes: 2)
                    check("\(tag) plan lower", english: english)
                    if english { contrastUnderLoad("\(tag) plan lower") }
                }
                if applyStarter, tap(app.buttons["plan.apply"], "\(tag) apply plan", timeout: 30) {
                    // The sorting show; with Reduce Motion one album at a time, cross-faded. The
                    // first picture once the show is on screen (not asserted: a short plan may
                    // be past it already), the second a set time later to catch a later album.
                    let showOn = anything(exactly: w.sortingShow).waitUntilExists(timeout: 5)
                    shot("a11y-\(slug(tag))-sorting-show-1")
                    // Its button: on screen without scrolling (review P3-18). After the first
                    // picture, so the picture still catches the show's first album.
                    if showOn { expectSkipInReach("\(tag) sorting show", w) }
                    // pacing: the second picture of the show, 1.5 s after the first; the time
                    // between them is the point (another album on screen), there is no state.
                    usleep(1_500_000); shot("a11y-\(slug(tag))-sorting-show-2")
                    if button(w.undo).waitUntilExists(timeout: 600) {
                        // The result replaces the show, which fades out over it first.
                        UITestWait.disappears(anything(exactly: w.sortingShow), "\(tag) sorting show ended", timeout: 10)
                        check("\(tag) result", english: english)
                        let receipt = app.buttons["result.receipt"]
                        if tap(receipt, "\(tag) open receipt", timeout: 10),
                           opened(app.navigationBars[w.receiptTitle], "\(tag) receipt") {
                            // The receipt loads after the screen opens (an empty list until then):
                            // its rows, or the share button that comes with the loaded receipt.
                            UITestWait.until("\(tag) receipt loaded", timeout: 20) {
                                app.collectionViews.cells.firstMatch.exists || app.buttons[w.shareReceipt].exists
                            }
                            check("\(tag) receipt", english: english)
                            back("\(tag) receipt", confirmed: true)
                            UITestWait.disappears(app.navigationBars[w.receiptTitle], "\(tag) receipt closed", timeout: 10)
                        }
                    } else {
                        XCTFail("The starter plan did not finish")
                    }
                }
            }
            back("\(tag) starter plan", confirmed: planShown)
            backOnStartPage(w, "\(tag) starter plan")
        }

        // Globe, map and passport (E30-109, E30-111): the tile "Weltkugel" opens the globe, its map button Apple's map, whose "Alle
        // Länder als Liste" the passport with that list.
        if tap(app.buttons["startPage.map"], "\(tag) open Deine Welt", timeout: 20),
           auditGlobe(tag, english: english),
           auditMap(tag, english: english),
           tapOverMap(app.buttons["worldmap.countryList"], "\(tag) open the list of countries", timeout: 30),
           opened(app.buttons["passport.sheet.close"], "\(tag) countries") {
            UITestWait.screenAtRest(app, "\(tag) countries at rest")
            check("\(tag) countries", english: english)
            if accessibilitySize { checkCountryRows(tag) }
            auditPassport(tag, w, english: english, short: short)
            tap(app.buttons["passport.close"], "\(tag) close the passport", timeout: 5)
            XCTAssertTrue(UITestScreens.World.leave(app), "\(tag): the globe under the passport did not close")
            backOnStartPage(w, "\(tag) passport")
        } else {
            leaveTheWorld(tag)
        }

        // Tabs
        if tap(tabButton(w.unsortedTab), "\(tag) unsorted tab") {
            UITestWait.appears(app.navigationBars[w.unsortedTab], "\(tag) unsorted shown", timeout: 10)
            // The first pass over the photos shows "Fotos werden zusammengestellt …" instead of them.
            UITestWait.disappears(app.descendants(matching: .any).matching(identifier: "library.preparing").firstMatch,
                                  "\(tag) library photos listed", timeout: 30)
            check("\(tag) library", english: english)
            // Design review W11/W12: the photo viewer (system toolbar) and its info sheet.
            let photo = app.buttons.matching(NSPredicate(format: "label MATCHES %@", ".*20[0-9][0-9].*")).firstMatch
            if !short, photo.waitUntilExists(timeout: 5), tap(photo, "\(tag) open photo", timeout: 5) {
                UITestWait.appears(app.buttons["viewer.close"], "\(tag) photo viewer shown", timeout: 10)
                // The photo itself, not its spinner ("Foto wird geladen" until Photos delivers it).
                // Only a spinner on screen counts: the pages beside it load their own.
                let spinners = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", w.photoLoading))
                UITestWait.until("\(tag) photo loaded", timeout: 20) {
                    let screen = app.frame
                    for spinner in spinners.allElementsBoundByIndex {
                        // A snapshot, not `frame`: a spinner that went away meanwhile is no failure.
                        if let seen = try? spinner.snapshot(), screen.contains(CGPoint(x: seen.frame.midX, y: seen.frame.midY)) {
                            return false
                        }
                    }
                    return true
                }
                check("\(tag) photo viewer", english: english)
                if tap(app.buttons["viewer.info"], "\(tag) photo info", timeout: 5) {
                    UITestWait.appears(app.buttons["detail.close"], "\(tag) photo info shown", timeout: 10)
                    check("\(tag) photo info", english: english)
                    tap(app.buttons["detail.close"], "\(tag) close photo info")
                    UITestWait.disappears(app.buttons["detail.close"], "\(tag) photo info closed", timeout: 10)
                }
                tap(app.buttons["viewer.close"], "\(tag) close photo", timeout: 5)
                UITestWait.disappears(app.buttons["viewer.close"], "\(tag) photo viewer closed", timeout: 10)
            }
        }
        if tap(tabButton(w.albumsTab), "\(tag) albums tab") {
            UITestWait.appears(app.navigationBars[w.albumsTab], "\(tag) albums shown", timeout: 10)
            check("\(tag) albums", english: english)
            if !short {
                // Design review W16: history and undo on their own screen, in the tab "Alben"
                // since 5C (it left the settings).
                if UITestScreens.Albums.openHistory(app, title: w.historyTitle, "\(tag) history", timeout: 5) {
                    check("\(tag) history", english: english)
                    back("\(tag) history", confirmed: true)
                    UITestWait.disappears(app.navigationBars[w.historyTitle], "\(tag) history closed", timeout: 10)
                }
            }
        }
        // Settings
        if tap(tabButton(w.startTab), "\(tag) back to the start page"), tap(app.buttons[w.settings], "\(tag) settings") {
            UITestWait.appears(app.navigationBars[w.settings], "\(tag) settings shown", timeout: 10)
            check("\(tag) settings", english: english)
            if !short {
                let list = app.collectionViews.firstMatch
                (list.exists ? list : app).swipeUp(); (list.exists ? list : app).swipeUp()
                check("\(tag) settings lower", english: english)
                checkFullyShown(w.folderLabel, identifier: "settings.rootFolder.label", "\(tag) settings", in: list.exists ? list : app)
            }
            tap(button(w.done), "\(tag) close settings")
            UITestWait.disappears(app.navigationBars[w.settings], "\(tag) settings closed", timeout: 10)
        }

        // Search last: once the keyboard is up it covers the tab bar. Leaving the search for a
        // step after it is `tabButton`'s (`UITestScreens.tabButton`).
        if !short, tap(searchTabButton(), "\(tag) search tab") {
            UITestWait.appears(app.searchFields.firstMatch, "\(tag) search field shown", timeout: 10)
            // No keyboard before the field is tapped (the owner's choice of 25.11.2026, "Runder
            // Knopf, Suche bleibt"), watched for a second, as flow test 1 does (review T6 of
            // H14): the check below sees the page as the round button shows it.
            UITestWait.never("\(tag) no keyboard before the search field is tapped", for: 1) { app.keyboards.firstMatch.exists }
            check("\(tag) search", english: english)
            let field = app.searchFields.firstMatch
            if field.waitUntilExists(timeout: 5) {
                field.tap()
                field.typeText(w.searchQuery)
                UITestKeyboardTip.dismissIfShown(app, step: "\(tag) search typed", timeout: 1)
                // The search's answer before the audit: its chips, results or empty state
                // (SearchView sets them together). What they say is checked in SearchUITests.
                let answer = app.descendants(matching: .any)
                    .matching(NSPredicate(format: "identifier IN %@", ["search.token", "search.ignored", "search.result", "search.empty"])).firstMatch
                UITestWait.appears(answer, "\(tag) search answered '\(w.searchQuery)'", timeout: 10)
                // The keyboard covers the lower half; the results and chips above it count.
                check("\(tag) search results", english: english)
                // The walk ends here; nothing waits for what the return does.
                field.typeText("\n")
            }
        }
    }

    /// Back on the start page after leaving a screen opened from it: its gear is there again
    /// (the list of all suggestions can carry the same title). A screen that closed by itself
    /// (see `back`) finds it at once.
    private func backOnStartPage(_ w: Words, _ step: String) {
        UITestWait.appears(startPageGear(w), "back on the start page from \(step)", timeout: 10)
    }

    /// The gear of the start page ("Einstellungen") in its bar "Reisen": no other screen has
    /// both.
    private func startPageGear(_ w: Words) -> XCUIElement {
        app.navigationBars[w.startTab].buttons[w.settings]
    }

    // MARK: Checks

    /// Screenshot, audit and tree checks for what is on screen now.
    private func check(_ screen: String, english: Bool = false) {
        // Let a scroll come to rest, so screenshot, tree and audit see the same positions. Push,
        // sheet and fade transitions move no frame and are not seen here: the callers wait for
        // the screen's own elements, and `confirmContrast` measures a contrast failure again.
        // The snapshot that showed the screen still is the one the tree checks read.
        pullSliverIntoView(screen)
        var still = rested(screen, "at rest")
        // At rest the page may show a sliver the pull did not leave while it still moved (A28
        // third time, Z25, UI run 46358257049): looked for again on every screen, after the rest.
        if let sliver = sliverAtTop() {
            print("A11Y_CONTRAST_SLIVER \(screen) at rest: \(sliver)")
            pullSliverIntoView(screen)
            still = rested(screen, "at rest after the sliver")
        }
        answerLateNotificationAlert(before: screen)
        shot("a11y-" + slug(screen))
        let chrome = chromeFrames()
        UITestOnboarding.clock("check start \(screen)")
        inspectTree(screen, root: still, chrome: chrome, english: english)
        audit(screen, chrome: chrome)
        UITestOnboarding.clock("check end \(screen)")
        let failures = auditFailures + screenFailures
        if failures.isEmpty {
            print("A11Y_SCREEN_OK \(screen)")
        } else {
            print("A11Y_SCREEN_FAILED \(screen) \(failures.count)")
            XCTFail("\(screen): \(failures.count) accessibility finding(s): " + failures.prefix(8).joined(separator: " · "))
        }
        auditFailures = []
        screenFailures = []
    }

    /// The screen's snapshot once it stands still (`UITestWait.screenAtRest`), nil when it moved
    /// on (failed in the wait) or could not be read.
    private func rested(_ screen: String, _ what: String) -> (any XCUIElementSnapshot)? {
        switch UITestWait.screenAtRest(app, "\(screen) \(what)") {
        case .still(let root): return root
        case .moving: return nil // failed in the wait
        case .unread:
            print("A11Y_WARN \(screen) | not checked at rest: no snapshot")
            return nil
        }
    }

    /// Frames of the system's Liquid Glass chrome: navigation bars, tab bar, toolbars and
    /// search fields (in iOS 26 a sheet's search field floats at the bottom like a toolbar),
    /// and the preview's own bar at the bottom ("plan.bar"), whose own elements are noted in
    /// `ownBarElements` and stay audited.
    private func chromeFrames() -> [CGRect] {
        var frames: [CGRect] = []
        // The keyboard covers content like a bar does.
        for query in [app.navigationBars, app.tabBars, app.toolbars] {
            for element in query.allElementsBoundByIndex where element.exists {
                // The scroll edge effect softens content for a few points beyond the bar.
                frames.append(element.frame.insetBy(dx: 0, dy: -12))
            }
        }
        // The status bar: content scrolling under it (onboarding) shares its pixels with the clock.
        let top = app.frame
        frames.append(CGRect(x: top.minX, y: top.minY, width: top.width, height: top.height > 800 ? 54 : 20))
        for keyboard in app.keyboards.allElementsBoundByIndex where keyboard.exists {
            // The word suggestions sit in a 44 pt strip above the keyboard's frame.
            let frame = keyboard.frame
            frames.append(CGRect(x: frame.minX, y: frame.minY - 48, width: frame.width, height: frame.height + 48))
        }
        for field in app.searchFields.allElementsBoundByIndex where field.exists {
            frames.append(field.frame.insetBy(dx: -8, dy: -8))
        }
        // The preview's own bar with "Jetzt anlegen" (`PlanReviewView.applyBar`, review P3-05)
        // and the suggestion's with "Nicht jetzt" and its filled button ("proposal.bar", design
        // wave 1, decision 6B): opaque, so a row passing under them is cut by design, as under
        // the tab bar. The elements inside are noted (`ownBarElements`) and audited like any
        // content: the screen's main action fails the test as before. Without them (no snapshot
        // of the bar) the bar is not counted at all, so its button never passes as under it.
        ownBarElements = []
        let ownBars = app.descendants(matching: .any).matching(NSPredicate(format: "identifier IN %@", ["plan.bar", "proposal.bar"]))
        for bar in ownBars.allElementsBoundByIndex where bar.exists {
            guard let snapshot = try? bar.snapshot() else { continue }
            frames.append(snapshot.frame)
            // The bar itself and everything inside it.
            var inside: [any XCUIElementSnapshot] = [snapshot]
            while let element = inside.popLast() {
                ownBarElements.append((element.label.trimmingCharacters(in: .whitespacesAndNewlines), element.frame))
                inside += element.children
            }
        }
        // Only real bars count: at the top or bottom edge and not taller than the keyboard
        // (45 % of the screen). Anything else would exempt the middle of the screen.
        let screen = app.frame
        let bars = frames.filter { frame in
            !frame.isEmpty && frame.height < screen.height * 0.45
                && (frame.minY <= screen.minY + screen.height * 0.3 || frame.maxY >= screen.maxY - screen.height * 0.3)
        }
        let described = frames.map { "\(Int($0.minX)),\(Int($0.minY)) \(Int($0.width))x\(Int($0.height))" }.joined(separator: "; ")
        print("A11Y_CHROME \(frames.count) frames, \(bars.count) used: \(described)")
        return bars
    }

    /// One of the elements inside the preview's own bar (`ownBarElements`): the same label and
    /// frame. The bar does not scroll, so its elements stand where they were noted.
    private func isOwnBarElement(label: String, frame: CGRect) -> Bool {
        let label = label.trimmingCharacters(in: .whitespacesAndNewlines)
        return ownBarElements.contains { own in
            own.label == label && abs(own.frame.minX - frame.minX) < 1 && abs(own.frame.minY - frame.minY) < 1
                && abs(own.frame.width - frame.width) < 1 && abs(own.frame.height - frame.height) < 1
        }
    }

    private func audit(_ screen: String, chrome: [CGRect]) {
        let bounds = app.frame
        // A screen with a bar over scrolling content (see the class comment).
        let barOverContent = app.tabBars.firstMatch.exists || app.toolbars.firstMatch.exists || app.searchFields.firstMatch.exists
        // An element that changes while the audit reads the screen makes XCTest record
        // "Failed to get matching snapshot"; that says nothing about the app.
        let options = XCTExpectedFailure.Options()
        options.isStrict = false
        options.issueMatcher = { $0.compactDescription.contains("Failed to get matching snapshot") }
        for attempt in 1...2 {
            var finished = false
            let started = Date()
            XCTExpectFailure("The screen changed during the accessibility audit", options: options) {
                do {
                    try app.performAccessibilityAudit(for: Self.failingAuditTypes) { issue in
                        self.record(issue, screen: screen, chrome: chrome, bounds: bounds, barOverContent: barOverContent)
                        return true // handled here: failures are collected and reported per screen
                    }
                    finished = true
                } catch {
                    print("A11Y_AUDIT_ERROR \(screen) attempt \(attempt) \(error.localizedDescription)")
                }
            }
            // How long each screen's audit takes (A28): a screen that is slow on a calm Mac
            // shows here before it times out on a busy one; a slow one gets the pixel probe.
            let took = Date().timeIntervalSince(started)
            print("A11Y_AUDIT_TIME \(screen) attempt \(attempt) \(String(format: "%.1f", took)) s \(finished ? "completed" : "timed out")")
            if attempt == 1 { logTextsUnderBars(screen, chrome: chrome) }
            if finished {
                if took > 5 { UITestScreenProbe.logPixels(app, screen: screen) }
                confirmContrast(screen)
                return
            }
            auditFailures = []
            pendingContrast = []
            // What keeps changing right after the timeout, and later after the second one
            // (`UITestScreenProbe`): evidence, not a retry.
            UITestScreenProbe.logChanges(app, screen: "\(screen) after attempt \(attempt)")
            UITestScreenProbe.logPixels(app, screen: "\(screen) after attempt \(attempt)")
            if attempt == 1 { waitForResponsiveApp(before: screen) }
        }
        afterTwoHangs(screen, chrome: chrome, bounds: bounds, barOverContent: barOverContent, options: options)
    }

    /// The whole audit did not complete twice: the one contrast retry (`contrastHangRetry`), or,
    /// when the other types hung too, the screen goes unaudited and red.
    private func afterTwoHangs(_ screen: String, chrome: [CGRect], bounds: CGRect, barOverContent: Bool,
                               options: XCTExpectedFailure.Options) {
        var retry = ContrastRetry.otherTypesHung
        XCTExpectFailure("The screen changed during the accessibility audit", options: options) {
            retry = contrastHangRetry(screen, chrome: chrome, bounds: bounds, barOverContent: barOverContent)
        }
        switch retry {
        case .completed:
            confirmContrast(screen)
            return
        case .hungAgain, .screenChanged:
            // The other three types were audited (their findings stand); the contrast was not.
            let why = retry == .hungAgain ? "contrast audit hung after its one retry"
                : "contrast audit hung twice and the screen changed in the background, no retry"
            print("A11Y_FAIL \(screen) | audit | \(why)")
            auditFailures.append(why)
            // What the retry recorded before it hung is no finding of the next screen (review round 2).
            pendingContrast = []
            if retry == .hungAgain { contrastBisect(screen, options: options) }
            return
        case .otherTypesHung:
            break
        }
        XCTExpectFailure("The screen changed during the accessibility audit", options: options) {
            UITestScreenProbe.auditTypesAlone(app, screen: screen)
        }
        // "Audit failed to complete in time" twice: the screen went unaudited, and a screen nobody
        // checked must not pass (Prüfer B G5-06). The tree checks still ran; check() fails the test.
        print("A11Y_FAIL \(screen) | audit | did not complete in 2 attempts, screen not audited")
        auditFailures.append("audit did not complete in 2 attempts, screen not audited")
    }

    /// A text or image cut by the screen's top so far that less than this shows (A28).
    static let sliver: CGFloat = 12

    /// A28, the contrast audit that never completes. UI run 46279077039 (PR #42): on "en plan
    /// lower" it hung where a row's text and cover showed 7 pt at the screen's top (-64 to 7), in
    /// all three tries, and completed in 1.2 to 1.7 s after each held pull of 15 pt, the first
    /// with 22 pt of the row showing (14 pt of its own texts). A sliver that thin under the status
    /// bar is nothing a person reads; the audit hangs on it. So before a screen is checked, such a
    /// sliver is pulled into view with a held pull (15 pt, no fling, as in `contrastBisect`), at
    /// most three times, and logged (`A11Y_CONTRAST_SLIVER`). Not a retry: it runs before the first
    /// audit, on every screen, whatever the audit would find. Every other text stays audited.
    ///
    /// After each pull the texts must stand still before the next look: UI run 46358257049 (PR #49,
    /// 30.11.) looked while the page still moved, found no sliver, and the page came to rest with
    /// the row above (-64 to 7) as the new sliver; the contrast audit hung on it (A28 again).
    private func pullSliverIntoView(_ screen: String) {
        for pull in 1...3 {
            guard let sliver = sliverAtTop() else { return }
            print("A11Y_CONTRAST_SLIVER \(screen) pull \(pull): \(sliver)")
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 25)),
                        withVelocity: .slow, thenHoldForDuration: 0.4)
            textsStandStill(screen, after: pull)
        }
        if let sliver = sliverAtTop() { print("A11Y_CONTRAST_SLIVER \(screen) still: \(sliver)") }
    }

    /// Waits until two readings of the texts' tops 0.3 s apart are the same, at most 3 s.
    private func textsStandStill(_ screen: String, after pull: Int) {
        let start = Date()
        var last: [String: CGFloat] = [:]
        let still = UITestWait.holds(timeout: 3, interval: 0.3) {
            let now = textTops()
            defer { last = now }
            return !now.isEmpty && now == last
        }
        let took = String(format: "%.1f", Date().timeIntervalSince(start))
        print("A11Y_CONTRAST_SLIVER \(screen) after pull \(pull): \(still ? "still" : "still moving") after \(took) s")
    }

    /// The first text or image the screen's top cuts so that less than `sliver` shows.
    private func sliverAtTop() -> String? {
        guard let root = try? app.snapshot() else { return nil }
        let top = app.frame.minY
        var stack: [any XCUIElementSnapshot] = [root]
        while let node = stack.popLast() {
            stack.append(contentsOf: node.children)
            guard node.elementType == .staticText || node.elementType == .image else { continue }
            let frame = node.frame
            if frame.minY < top, frame.maxY > top, frame.maxY - top < Self.sliver {
                return "\(node.elementType.rawValue) '\(node.label.prefix(24))' \(Int(frame.minY))-\(Int(frame.maxY))"
            }
        }
        return nil
    }

    /// Evidence for A28 after a real hang, never a pass: is it the touch state XCTest's swipes
    /// left, or what is on screen at the page's end? UI run 46210444904 showed the old pulls were
    /// no 35 pt steps: a 0.05 s drag flung the page (the first "35 pt" moved the texts 264 pt),
    /// so "it completes after any pull" said nothing about the position. Now first a touch that
    /// moves nothing, then six pulls of 25 pt held at the end (no fling), each measured by how far
    /// the texts moved, with the contrast audit alone after each: the first that completes names
    /// what left the screen, a touch alone that completes names the touch state.
    private func contrastBisect(_ screen: String, options: XCTExpectedFailure.Options) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
        let first = textTops()
        for pull in 0...6 {
            let before = textTops()
            if pull == 0 {
                start.press(forDuration: 0.3)
            } else {
                start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 25)),
                            withVelocity: .slow, thenHoldForDuration: 0.4)
            }
            _ = UITestWait.until("\(screen): at rest for contrast experiment \(pull)", timeout: 5) { (try? self.app.snapshot()) != nil }
            if pull <= 1 { print("A11Y_CONTRAST_EDGES \(screen) \(pull == 0 ? "touch only" : "pull 1"): \(elementsOnEdges())") }
            let now = textTops()
            let started = Date()
            var completed = false
            XCTExpectFailure("The screen changed during the accessibility audit", options: options) {
                completed = (try? app.performAccessibilityAudit(for: .contrast) { _ in true }) != nil
            }
            let took = String(format: "%.1f", Date().timeIntervalSince(started))
            let step = pull == 0 ? "touch only" : "pull \(pull)"
            print("A11Y_CONTRAST_BISECT \(screen) \(step): moved \(Self.moved(before, now)) pt, "
                  + "\(Self.moved(first, now)) pt in all: \(completed ? "completed" : "hung") in \(took) s; texts: \(textsOnScreen())")
        }
    }

    /// Every element a line of the screen runs through (the screen's top, the navigation bar's
    /// bottom, the top of the page's own bar and of the tab bar): type, label and frame. UI run
    /// 46223139395: the contrast audit of "en plan lower" hung after a touch that moved nothing,
    /// and completed after a held pull of 15 pt; what crosses a line in the one and not in the
    /// other is what the audit hangs on.
    private func elementsOnEdges() -> String {
        guard let root = try? app.snapshot() else { return "-" }
        let bar = app.navigationBars.firstMatch
        let tabs = app.tabBars.firstMatch
        let ownBar = app.descendants(matching: .any).matching(identifier: "plan.bar").firstMatch
        var lines: [(String, CGFloat)] = [("screen top", app.frame.minY)]
        if bar.exists { lines.append(("navigation bar", bar.frame.maxY)) }
        if ownBar.exists { lines.append(("plan bar", ownBar.frame.minY)) }
        if tabs.exists { lines.append(("tab bar", tabs.frame.minY)) }
        var found: [String] = []
        var stack: [any XCUIElementSnapshot] = [root]
        while let node = stack.popLast() {
            stack.append(contentsOf: node.children)
            let frame = node.frame
            guard !frame.isEmpty, frame.height < app.frame.height / 2 else { continue }
            for (name, y) in lines where frame.minY < y && frame.maxY > y {
                let label = node.label.isEmpty ? node.identifier : node.label
                found.append("\(name) \(Int(y)): \(node.elementType.rawValue) '\(label.prefix(24))' \(Int(frame.minY))-\(Int(frame.maxY))")
            }
        }
        return found.isEmpty ? "none" : found.joined(separator: "; ")
    }

    /// Each text's top on screen by its label, to measure how far a pull moved the page.
    private func textTops() -> [String: CGFloat] {
        guard let root = try? app.snapshot() else { return [:] }
        var tops: [String: CGFloat] = [:]
        var stack: [any XCUIElementSnapshot] = [root]
        while let node = stack.popLast() {
            stack.append(contentsOf: node.children)
            if node.elementType == .staticText, !node.label.isEmpty { tops[node.label] = node.frame.minY }
        }
        return tops
    }

    /// How far the texts moved between two readings: the most common shift of the texts in both
    /// (the bars' texts do not move, the page's all move alike). Nil when none is in both.
    static func moved(_ before: [String: CGFloat], _ after: [String: CGFloat]) -> String {
        var counts: [Int: Int] = [:]
        for (label, top) in after {
            guard let old = before[label] else { continue }
            let shift = Int((top - old).rounded())
            if shift != 0 { counts[shift, default: 0] += 1 }
        }
        guard let best = counts.max(by: { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }) else { return "0" }
        return String(best.key)
    }

    /// Evidence for A28, report only, never a finding: does load alone make the contrast audit of
    /// "en plan lower" hang, and only with its bottom on screen? It hung under Mac load (median
    /// 400-600) in four runs and completed at load 170 (UI run 46049560731). Here the test runner
    /// busies every core itself (the simulator shares the Mac), and the contrast audit runs alone
    /// four times: as is, pulled down 140 pt, as is, pulled down 140 pt, each with the time it
    /// took and the Mac's load. The page is first swiped to its end again as `check` found it:
    /// after a hang the experiments above leave it elsewhere (UI run 46210444904), and the pulls
    /// are held at their end, so "pulled" is 140 pt and not a fling.
    private func contrastUnderLoad(_ screen: String) {
        let options = XCTExpectedFailure.Options()
        options.isStrict = false
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
        for _ in 0..<3 { app.swipeUp() }
        UITestWait.screenAtRest(app, "\(screen): at the end again for the loaded contrast runs")
        let burner = CPUBurner(threads: ProcessInfo.processInfo.activeProcessorCount * 2)
        defer { burner.stop() }
        for run in 1...4 {
            let pulled = run % 2 == 0
            if pulled {
                start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 140)),
                            withVelocity: .slow, thenHoldForDuration: 0.4)
            }
            _ = UITestWait.until("\(screen): at rest for the loaded contrast run \(run)", timeout: 5) { (try? self.app.snapshot()) != nil }
            let started = Date()
            var completed = false
            XCTExpectFailure("Experiment, report only", options: options) {
                completed = (try? app.performAccessibilityAudit(for: .contrast) { _ in true }) != nil
            }
            let took = String(format: "%.1f", Date().timeIntervalSince(started))
            print("A11Y_CONTRAST_LOAD \(screen) \(pulled ? "pulled 140 pt" : "as is") run \(run): "
                  + "\(completed ? "completed" : "hung") in \(took) s, load(1m) \(CPUBurner.load())")
            if pulled {
                start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -140)),
                            withVelocity: .slow, thenHoldForDuration: 0.4)
            }
        }
    }

    /// The texts on screen, top to bottom, shortened: "'Lissabon, April 2022' 230; …".
    private func textsOnScreen() -> String {
        guard let root = try? app.snapshot() else { return "-" }
        let screen = app.frame
        var texts: [(Int, String)] = []
        var stack: [any XCUIElementSnapshot] = [root]
        while let node = stack.popLast() {
            stack.append(contentsOf: node.children)
            if node.elementType == .staticText, node.frame.intersects(screen) {
                texts.append((Int(node.frame.minY), "'\(node.label.prefix(24))' \(Int(node.frame.minY))"))
            }
        }
        return texts.sorted { $0.0 < $1.0 }.map(\.1).joined(separator: "; ")
    }

    /// How many texts a bar cuts (partly under it, partly not): evidence for A28, whether the
    /// contrast audit is slow or hangs where text runs under a bar's blur ("en plan lower" in
    /// UI run 45997759108, "xxxl suggestion detail lower" in 45971115191 both had such text).
    private func logTextsUnderBars(_ screen: String, chrome: [CGRect]) {
        guard let root = try? app.snapshot() else { return }
        var cut: [String] = []
        var stack: [any XCUIElementSnapshot] = [root]
        while let node = stack.popLast() {
            stack.append(contentsOf: node.children)
            guard node.elementType == .staticText, !node.frame.isEmpty else { continue }
            if chrome.contains(where: { $0.intersects(node.frame) && !$0.contains(node.frame) }) {
                cut.append("'\(node.label.prefix(24))' \(Int(node.frame.minY))-\(Int(node.frame.maxY))")
            }
        }
        print("A11Y_TEXTS_UNDER_BARS \(screen) \(cut.count): \(cut.joined(separator: "; "))")
    }

    /// The audit types other than contrast. Run on their own when the whole audit did not
    /// complete twice (`contrastHangRetry`).
    private static let otherAuditTypes: XCUIAccessibilityAuditType = [.textClipped, .hitRegion, .sufficientElementDescription]

    private enum ContrastRetry { case otherTypesHung, completed, hungAgain, screenChanged }

    /// The screen as the tree says it: each element's type, label and frame, for "the same
    /// screen" before and after the background (`contrastHangRetry`). Nil when unreadable.
    private func screenSignature() -> Set<String>? {
        guard let root = try? app.snapshot() else { return nil }
        var seen = Set<String>()
        var stack: [any XCUIElementSnapshot] = [root]
        while let node = stack.popLast() {
            let frame = node.frame
            seen.insert(String(format: "%lu '%@' %.0f,%.0f %.0fx%.0f", node.elementType.rawValue, node.label,
                               frame.minX, frame.minY, frame.width, frame.height))
            stack.append(contentsOf: node.children)
        }
        return seen
    }

    /// After the whole audit did not complete twice (coordinator's rule of 27.11.2026, CLAUDE.md).
    /// XCTest's contrast audit hung on calm Macs on screens that passed in 4.5 s before: in UI run
    /// 45971115191 it hung on "xxxl suggestion detail lower" at load 164 (passed twice before),
    /// and "en plan lower", which hung in run 45911944178, passed in 5.6 s. The tree and the
    /// screen's pixels stood still both times. The other three types are audited first, with
    /// their findings recorded as in `audit`. Only when they complete is the app sent to the
    /// background and brought back: the same screen, a new connection for the audit. Then the
    /// contrast audit runs once more, counted (`UI_FLAKY_RETRY`, in the daily KPI), when the
    /// tree is the same as before the background. `.completed`: its findings are confirmed as
    /// always (`confirmContrast`). A contrast audit that completed with findings never comes
    /// here: those are findings. A second hang, or a changed screen, is red.
    private func contrastHangRetry(_ screen: String, chrome: [CGRect], bounds: CGRect, barOverContent: Bool) -> ContrastRetry {
        let started = Date()
        do {
            try app.performAccessibilityAudit(for: Self.otherAuditTypes) { issue in
                self.record(issue, screen: screen, chrome: chrome, bounds: bounds, barOverContent: barOverContent)
                return true
            }
        } catch {
            auditFailures = []
            print("A11Y_CONTRAST_HANG \(screen) no retry: the other audit types did not complete either "
                  + "(\(error.localizedDescription), \(String(format: "%.1f", Date().timeIntervalSince(started))) s)")
            return .otherTypesHung
        }
        let before = screenSignature()
        print("A11Y_CONTRAST_HANG \(screen) the other audit types completed in "
              + "\(String(format: "%.1f", Date().timeIntervalSince(started))) s; only the contrast audit hung")
        print("UI_FLAKY_RETRY \(UITestWait.testID(self)) contrast audit of \(screen) hung twice while the other "
              + "audit types completed; one more after the app went to the background and came back")
        let why = "for the contrast audit of \(screen)"
        UITestWait.toBackground(app, why, atLeast: 1, in: self)
        let back = UITestWait.toForeground(app, why, in: self)
        // Answers again: a snapshot in under 2 s, at most 30 s.
        _ = UITestWait.holds(timeout: 30, interval: 1) {
            let asked = Date()
            return (try? app.snapshot()) != nil && Date().timeIntervalSince(asked) < 2
        }
        // The same screen, or no retry: coming back can rebuild a page (the start page begins a
        // visit) or take a keyboard away (second review of 27.11.).
        let after = screenSignature()
        guard let before, let after, before == after else {
            let changed = (before ?? []).symmetricDifference(after ?? []).sorted().prefix(5)
            print("A11Y_CONTRAST_HANG \(screen) the screen is not the same after the background "
                  + "(app back in front: \(back)): \(changed.joined(separator: " / "))")
            return .screenChanged
        }
        let again = Date()
        do {
            try app.performAccessibilityAudit(for: .contrast) { issue in
                self.record(issue, screen: screen, chrome: chrome, bounds: bounds, barOverContent: barOverContent)
                return true
            }
        } catch {
            print("A11Y_CONTRAST_HANG \(screen) retry did not complete either (app back in front: \(back), "
                  + "\(String(format: "%.1f", Date().timeIntervalSince(again))) s): a real finding")
            return .hungAgain
        }
        print("A11Y_CONTRAST_HANG \(screen) retry completed in \(String(format: "%.1f", Date().timeIntervalSince(again))) s "
              + "(app back in front: \(back))")
        return .completed
    }

    /// Before the second attempt of an audit that did not complete: waits until the app's
    /// accessibility tree answers quickly again, as ui_tests.py `settle` waits for the simulator.
    /// A fixed 2 s pause was not enough on a busy Mac: "overview after first analysis" timed out
    /// twice in a row (UI run 45651824235, Mac load 549) while the same group was green on the
    /// commit before. Two snapshots in a row under 2 s count as caught up, at most 90 s; the
    /// second attempt runs anyway after that, and a second timeout still fails the screen.
    ///
    /// Then waits for the Mac itself (coordinator's rule of 26.11.2026): the app can answer
    /// quickly while XCTest's own audit has no room (UI run 45759464360: "en plan lower" timed
    /// out twice although the app answered after 1.5 s; load 370-452 the whole pass, testmanagerd
    /// at 80-200 % CPU; the green pass on main, run 45743255283, had a median load of 247). Until
    /// the 1-minute load is under `calmLoad`, at most 120 s, the load is logged every 10 s (the
    /// pass's PASS_TOP lines say what kept the Mac busy at that clock). The wait is a counted
    /// retry (`UI_FLAKY_RETRY`), never silent; a second timeout stays red as a real finding.
    private func waitForResponsiveApp(before screen: String) {
        let start = Date()
        var calm = 0
        let caughtUp = UITestWait.holds(timeout: 90, interval: 1) {
            let asked = Date()
            let answered = (try? app.snapshot()) != nil
            calm = answered && Date().timeIntervalSince(asked) < 2 ? calm + 1 : 0
            return calm >= 2
        }
        let waited = String(format: "%.1f", Date().timeIntervalSince(start))
        print("A11Y_AUDIT_RETRY \(screen) app \(caughtUp ? "answered quickly again" : "still slow") after \(waited) s")
        waitForCalmMac(before: screen)
    }

    /// Between the green pass's median (247) and the lowest load of the red one (370).
    static let calmLoad = 300.0

    /// The Mac's 1-minute load as the simulator sees it (the host's kernel), nil when unknown.
    static func macLoad() -> Double? {
        var loads = [Double](repeating: 0, count: 1)
        return getloadavg(&loads, 1) == 1 ? loads[0] : nil
    }

    private func waitForCalmMac(before screen: String) {
        let start = Date()
        let first = Self.macLoad()
        var lastLog = Date.distantPast
        let calmed = UITestWait.holds(timeout: 120, interval: 2) {
            guard let load = Self.macLoad() else { return true }
            if Date().timeIntervalSince(lastLog) >= 10 {
                lastLog = Date()
                print("A11Y_AUDIT_LOAD \(screen) load(1m) \(String(format: "%.0f", load)) after \(Int(Date().timeIntervalSince(start))) s")
            }
            return load < Self.calmLoad
        }
        let end = Self.macLoad().map { String(format: "%.0f", $0) } ?? "unknown"
        let began = first.map { String(format: "%.0f", $0) } ?? "unknown"
        print("UI_FLAKY_RETRY \(UITestWait.testID(self)) audit of \(screen) did not complete, second attempt after "
              + "\(Int(Date().timeIntervalSince(start))) s for the Mac (load(1m) \(began) to \(end), \(calmed ? "under" : "still over") "
              + "\(Int(Self.calmLoad)))")
    }

    /// "Contrast failed" must repeat in a second contrast audit two seconds later to count.
    /// In UI run 2 and 3 the first audit reported black titles and buttons on white (over
    /// 15:1) on screens that had just scrolled: it measured them mid-movement. Text that
    /// really lacks contrast fails both times.
    private func confirmContrast(_ screen: String) {
        guard !pendingContrast.isEmpty else { return }
        let pending = pendingContrast
        pendingContrast = []
        // Kept: the two seconds are the check. A fade (opacity) that the first audit measured
        // moves no frame, so there is no state to wait for; text that lacks contrast fails both.
        sleep(2)
        var again = Set<String>()
        // A peeking card's text of the same label ("Neu" on every new album) fails every audit; it
        // must not confirm a finding on screen that did not repeat (`SideShelfCheck`).
        let cards = peekingCards
        let bounds = app.frame
        do {
            try app.performAccessibilityAudit(for: .contrast) { issue in
                let peeking = issue.element.map { SideShelfCheck.inPeekingCard($0.frame, cards: cards, screen: bounds) } ?? false
                if !issue.compactDescription.localizedCaseInsensitiveContains("nearly") && !peeking {
                    again.insert(issue.element?.label ?? "-")
                }
                return true
            }
        } catch {
            // Without a second measurement the first one stands.
            print("A11Y_AUDIT_ERROR \(screen) contrast confirmation \(error.localizedDescription)")
            again = Set(pending.map { $0.label })
        }
        let picture = again.isEmpty ? nil : app.screenshot().image.cgImage
        for finding in pending {
            if again.contains(finding.label) {
                judge(finding, shown: finding.frame.flatMap { pictureContrast($0, in: picture, screen: bounds) }, screen: screen)
            } else {
                print("A11Y_WARN \(finding.line) | did not repeat in a second contrast audit (measured mid-movement)")
            }
        }
    }

    /// A finding of both audits, by the contrast the picture of the screen shows (`shown`; nil: not measured).
    private func judge(_ finding: PendingContrast, shown: Double?, screen: String) {
        let value = shown.map { String(format: "the picture shows %.1f to 1", $0) } ?? "not measured in the picture"
        if let shown, shown >= PictureContrast.enough {
            print("A11Y_WARN \(finding.line) | \(value): readable, the audit misreads text on glass and paper (Z453)")
            return
        }
        print("A11Y_FAIL \(finding.line)")
        print("A11Y_DETAIL \(screen) | \(finding.detail) | \(value)")
        auditFailures.append("contrast '\(finding.label.prefix(40))'")
    }

    /// The contrast of a text as `picture`, the screen's, shows it (`PictureContrast`). Nil where it cannot be measured, for example
    /// when the picture lies on its side: then the audit's finding stands.
    private func pictureContrast(_ frame: CGRect, in picture: CGImage?, screen: CGRect) -> Double? {
        guard let picture, screen.width > 0, screen.height > 0, screen.contains(frame) else { return nil }
        let scale = CGFloat(picture.width) / screen.width
        guard abs(CGFloat(picture.height) / screen.height - scale) < 0.05 else { return nil }
        let part = PictureContrast.part(of: frame)
        let area = CGRect(x: part.minX * scale, y: part.minY * scale, width: part.width * scale, height: part.height * scale).integral
        guard let cut = picture.cropping(to: area), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var bytes = [UInt8](repeating: 0, count: cut.width * cut.height * 4)
        let isDrawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: cut.width, height: cut.height, bitsPerComponent: 8, bytesPerRow: cut.width * 4,
                                          space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.draw(cut, in: CGRect(x: 0, y: 0, width: cut.width, height: cut.height))
            return true
        }
        guard isDrawn else { return nil }
        return PictureContrast.ratio(PictureContrast.Pixels(rgb: stride(from: 0, to: bytes.count, by: 4).flatMap { bytes[$0..<$0 + 3] }))
    }

    private func record(_ issue: XCUIAccessibilityAuditIssue, screen: String, chrome: [CGRect], bounds: CGRect, barOverContent: Bool) {
        let type = issue.auditType
        let summary = issue.compactDescription
        var reason: String?
        var place = "-"
        var label = "-"
        if let element = issue.element {
            let frame = element.frame
            label = element.label
            place = "\(Int(frame.minX)),\(Int(frame.minY)) \(Int(frame.width))x\(Int(frame.height))"
                + " type \(element.elementType.rawValue) id '\(element.identifier)'"
            // The same element before the audit: same label, column and size (a scroll only moves it up or down).
            let before = (framesBeforeAudit[label] ?? []).filter {
                abs($0.minX - frame.minX) < 1 && abs($0.width - frame.width) < 1 && abs($0.height - frame.height) < 1
            }
            let frames = [frame] + before
            if let given = Self.notOurs(issue, element) {
                reason = given
            } else if type == .contrast && summary.localizedCaseInsensitiveContains("nearly") {
                reason = "contrast nearly passed (system secondary text)"
            } else if type == .contrast && !element.isEnabled {
                reason = "disabled control (WCAG exempt)"
            } else if !isOwnBarElement(label: label, frame: frame) && frames.contains(where: { frame in chrome.contains { $0.intersects(frame) } }) {
                reason = "on or under a system Liquid Glass bar, or under the preview's own bar"
            } else if Self.isEmojiOnly(label) {
                reason = "emoji only (a flag is a picture, not text)"
            } else if pictureFrames.contains(where: { $0.insetBy(dx: -1, dy: -1).contains(frame) }) {
                reason = "inside a labelled picture (share image preview)"
            } else if (type == .contrast || type == .textClipped) && frames.contains(where: { SideShelfCheck.inPeekingCard($0, cards: peekingCards, screen: bounds) }) {
                reason = "in a card peeking in from the side of a shelf (measured on the part on screen)"
            } else if type == .contrast && SideShelfCheck.isBeside(frame, rows: rows, screen: bounds) {
                reason = "wholly beside the screen (the next card of a row)"
            } else if type == .textClipped, let clipped = clippedReason(frame, label: label) {
                reason = clipped
            } else if frame.minX >= bounds.minX - 1 && frame.maxX <= bounds.maxX + 1
                        && (frame.minY < bounds.minY || frame.maxY > bounds.maxY) {
                reason = "cut by the top or bottom edge of the screen (scrolled)"
            }
        } else {
            reason = Self.reasonWithoutElement(type, summary: summary, barOverContent: barOverContent)
        }
        let line = "\(screen) | audit \(Self.name(of: type)) | \(summary) | label '\(label)' | \(place)"
        printInternals(of: issue, screen: screen)
        if let reason {
            print("A11Y_WARN \(line) | \(reason)")
        } else if type == .contrast {
            pendingContrast.append(PendingContrast(issue, label: label, line: line))
        } else {
            print("A11Y_FAIL \(line)")
            print("A11Y_DETAIL \(screen) | \(String(issue.detailedDescription.prefix(400)))")
            auditFailures.append("\(Self.name(of: type)) '\(label.prefix(40))'")
        }
    }

    /// Why nobody can change this element; nil: it is the app's own.
    private static func notOurs(_ issue: XCUIAccessibilityAuditIssue, _ element: XCUIElement) -> String? {
        if issue.detailedDescription.contains("MKAttributionLabel") {
            // MapKit's own logo and legal link: Apple draws them at its size and colour, and Apple's licence for maps
            // forbids changing or covering them (Z42). Since A106 they stand above the map's sheet, where the audit
            // sees them (run 48431468988: "The size of this MKAttributionLabel is too small", 102 x 10 points).
            return "Apple's map attribution (MKAttributionLabel), drawn by MapKit and not ours to change (Z42)"
        }
        return element.identifier == "analysis.atRest" ? "the UI runs' own marker (AnalysisAtRestMarker), never drawn outside them" : nil
    }

    /// Why "Text clipped" on this frame is no failure; nil: it is one.
    private func clippedReason(_ frame: CGRect, label: String) -> String? {
        if !accessibilitySize { return "text clipped at a standard size (the audit enlarges text; the largest-size run decides)" }
        if passportPages.contains(where: { $0.contains(frame) }) {
            return "print in the passport's book, scaled with the whole page (at the largest text its words are rows under it: passportStates)"
        }
        if frame.height > Self.wrappedHeight { return "text clipped on wrapped text (every line shown in the screenshot)" }
        let lines = linesInPicture(frame), isWhole = PictureWords.showsAll(of: label, in: lines)
        print("UI_FACT text clipped '\(label)': the picture shows '\(lines.joined(separator: " / "))', \(isWhole ? "whole" : "not the whole text")")
        return isWhole ? "one line whose every letter the picture shows (nothing grows beyond the largest size, Z592)" : nil
    }

    /// The lines of text the picture of the screen shows within `frame`, read by Vision and without a dictionary, which could complete a
    /// word that is cut; from the top, none when `frame` is not wholly on the screen or nothing could be read.
    private func linesInPicture(_ frame: CGRect) -> [String] {
        let bounds = app.frame
        guard bounds.contains(frame), let picture = app.screenshot().image.cgImage else { return [] }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["de-DE", "en-US"]
        do {
            try VNImageRequestHandler(cgImage: picture).perform([request])
        } catch {
            print("UI_FACT the picture of the screen could not be read: \(error.localizedDescription)")
            return []
        }
        // Vision's boxes are parts of the picture, from its lower left corner.
        let lines = (request.results ?? []).filter { line in
            let box = line.boundingBox
            return frame.contains(CGPoint(x: bounds.minX + box.midX * bounds.width, y: bounds.minY + (1 - box.midY) * bounds.height))
        }
        return lines.sorted { $0.boundingBox.midY > $1.boundingBox.midY }.compactMap { $0.topCandidates(1).first?.string }
    }

    /// What XCTest keeps of a finding without an element (start page of the daily build,
    /// 2.12.2026, Z106): which element it was, where and in which process (`UITestFindingDump`).
    private func printInternals(of issue: XCUIAccessibilityAuditIssue, screen: String) {
        guard issue.element == nil else { return }
        print("A11Y_NOELEMENT \(screen) | \(Self.name(of: issue.auditType)) | \(UITestFindingDump.describe(issue))")
    }

    /// Why a finding without an element is only a warning, if it is.
    private static func reasonWithoutElement(_ type: XCUIAccessibilityAuditType, summary: String,
                                             barOverContent: Bool) -> String? {
        if type == .textClipped {
            return "text clipped, no element (text inside a combined row)"
        }
        guard type == .contrast else { return nil }
        if summary.localizedCaseInsensitiveContains("nearly") {
            return "contrast nearly passed (system secondary text), no element"
        }
        return barOverContent ? "no element, screen has content passing under a system bar" : nil
    }

    /// Taller than two lines of body text at the largest accessibility size: text that wraps.
    private static let wrappedHeight: CGFloat = 100

    /// Flags and other emoji, without letters or digits.
    private static func isEmojiOnly(_ label: String) -> Bool {
        let scalars = label.unicodeScalars.filter { !CharacterSet.whitespaces.contains($0) }
        return !scalars.isEmpty && scalars.allSatisfy {
            $0.properties.isEmojiPresentation || (0x1F1E6...0x1F1FF).contains($0.value) || $0.properties.isEmojiModifier
                || $0.value == 0xFE0F || $0.value == 0x200D
        }
    }

    private static func name(of type: XCUIAccessibilityAuditType) -> String {
        switch type {
        case .contrast: "contrast"
        case .textClipped: "textClipped"
        case .hitRegion: "hitRegion"
        case .sufficientElementDescription: "elementDescription"
        case .dynamicType: "dynamicType"
        case .elementDetection: "elementDetection"
        case .trait: "trait"
        default: "type \(type.rawValue)"
        }
    }

    /// Top folders the German first run created in the library: data in the English run.
    private static let germanFolderNames: Set<String> = ["Länder", "Reisen", "Orte", "Länder und Orte", "Themen", "Dokumente"]

    /// Words that only a German interface shows (the English run must show none of them).
    private static let germanWords: Set<String> = [
        "und", "oder", "nicht", "der", "die", "das", "Der", "Die", "Das", "dein", "deine", "deinen", "deiner", "deinem",
        "Dein", "Deine", "mit", "für", "Alle", "alle",
        "werden", "wird", "ist", "sind", "jetzt", "noch", "von", "Fotos", "Alben", "Aufnahmen", "Vorschläge", "Vorschlag",
        "Einstellungen", "Übersicht", "Mediathek", "Unsortiert", "Startpaket", "Reisen", "Länder", "Orte", "Städte", "anlegen", "prüfen",
        "Zurück", "Fertig", "Weiter", "Abbrechen", "Schließen", "Analyse", "sortiert", "Sortiert", "Jahre", "Tage",
    ]

    /// One snapshot of the accessibility tree: labels, placeholders, untranslated words, text
    /// running off the side, and (reported only) small targets and overlapping text. `given`:
    /// the snapshot `check` already took once the screen was still; else a new one.
    private func inspectTree(_ screen: String, root given: (any XCUIElementSnapshot)?, chrome: [CGRect], english: Bool) {
        // First of all: without a tree nothing of the screen before may excuse a finding on this one.
        (framesBeforeAudit, pictureFrames, passportPages, peekingCards, rows) = ([:], [], [], [], [])
        let root: any XCUIElementSnapshot
        if let given {
            root = given
        } else {
            do {
                root = try app.snapshot()
            } catch {
                print("A11Y_WARN \(screen) | tree | no snapshot: \(error.localizedDescription)")
                return
            }
        }
        let bounds = root.frame
        var texts: [(label: String, frame: CGRect)] = []
        var seen = 0
        // Texts off the side and the shelves' cards off the side, decided once the whole tree is
        // read: the tree may list a card's texts beside the card (`SideShelfCheck`).
        var offSide: [(label: String, frame: CGRect, ancestors: [SideShelfCheck.Ancestor])] = []
        var shelfCards: [CGRect] = []

        func fail(_ kind: String, _ label: String, _ frame: CGRect) {
            print("A11Y_FAIL \(screen) | \(kind) | label '\(label)' | \(Int(frame.minX)),\(Int(frame.minY)) \(Int(frame.width))x\(Int(frame.height))")
            screenFailures.append("\(kind) '\(label.prefix(40))'")
        }

        // `ancestors`: the elements above the node, outermost first (for the side check).
        func visit(_ node: any XCUIElementSnapshot, ancestors: [SideShelfCheck.Ancestor]) {
            seen += 1
            let frame = node.frame
            let visible = !frame.isEmpty && frame.intersects(bounds)
            let label = node.label.trimmingCharacters(in: .whitespacesAndNewlines)
            // The preview bar's own elements are content, not something under a bar.
            let inChrome = !isOwnBarElement(label: label, frame: frame) && chrome.contains { $0.intersects(frame) }
            let type = node.elementType
            if !label.isEmpty { framesBeforeAudit[label, default: []].append(frame) }
            if type == .image && !label.isEmpty && SideShelfCheck.speaksForItsWords(frame, screen: bounds) { pictureFrames.append(frame) }
            if type == .scrollView && SideShelfCheck.isRow(frame, screen: bounds) { rows.append(frame) }
            if node.identifier == "passport.page" { passportPages.append(frame) }
            if visible {
                if label.contains("%lld") || label.contains("%@") || label.contains("%ld") {
                    fail("format placeholder", label, frame)
                }
                if english {
                    // Folder paths ("Albumist › Reisen › 2024") are names of folders that exist in
                    // the library, made in the German first run: data, not interface text.
                    // So are the top folders standing alone as a value ("Folder, Länder"), and
                    // names in quotes: the plan's new folders since A102 ("New folders, “Reisen”
                    // with “Japan”, “Spanien”, and 7 more inside", UI run 46956724676).
                    let unquoted = label.replacingOccurrences(of: "“[^”]*”", with: " ", options: .regularExpression)
                    let interface = unquoted.components(separatedBy: ", ")
                        .filter { !$0.contains("›") && !Self.germanFolderNames.contains($0) }.joined(separator: " ")
                    let words = interface.components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty }
                    if let word = words.first(where: { Self.germanWords.contains($0) }) {
                        fail("German word '\(word)' in English UI", label, frame)
                    }
                }
            }
            if visible && !inChrome {
                switch type {
                case .button, .link, .switch, .toggle:
                    let isMenus = type == .button && label.isEmpty && SideShelfCheck.isMenusOwnButton(frame, ancestors: ancestors)
                    if !isMenus, (label.isEmpty && (type == .button || type == .link)) || label == "-" || Self.looksLikeSymbolName(label) {
                        fail("no VoiceOver label (\(type.rawValue))", label, frame)
                        print("A11Y_DETAIL \(screen) | id '\(node.identifier)' in \(ancestors.suffix(3).map(\.name)), "
                              + "holds \(node.children.map { "type \($0.elementType.rawValue) '\($0.label)'" })")
                    }
                    if (type == .button || type == .link) && node.isEnabled && (frame.height < 43.5 || frame.width < 43.5) {
                        print("A11Y_WARN \(screen) | small target \(Int(frame.width))x\(Int(frame.height)) | label '\(label)'")
                    }
                case .staticText:
                    texts.append((label, frame))
                    // Wider than the screen or starting off its side: decided below.
                    if SideShelfCheck.runsOffSide(frame, screen: bounds) { offSide.append((label, frame, ancestors)) }
                default:
                    break
                }
            }
            if visible, type != .staticText, type != .scrollView, SideShelfCheck.runsOffSide(frame, screen: bounds),
               SideShelfCheck.isShelfCard(frame, ancestors: ancestors, screen: bounds) {
                shelfCards.append(frame)
            }
            let below = ancestors + [SideShelfCheck.Ancestor(frame: frame, isScrollView: type == .scrollView, isNamedButton: type == .button && !label.isEmpty,
                                                             name: "type \(type.rawValue) '\(node.identifier)'")]
            for child in node.children { visit(child, ancestors: below) }
        }
        visit(root, ancestors: [])

        // Text off the side: the layout does not fit, unless the text is in a card that peeks in
        // from the side of a shelf (design wave 1, `SideShelfCheck`).
        for text in offSide {
            if let card = SideShelfCheck.peekingCard(of: text.frame, ancestors: text.ancestors, cards: shelfCards, screen: bounds) {
                peekingCards.append(card)
                let f = text.frame
                print("A11Y_WARN \(screen) | text in a card peeking in from the side of a shelf | label '\(text.label)' | \(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height))")
            } else {
                fail("text runs off the side of the screen", text.label, text.frame)
                print("A11Y_DETAIL \(screen) | above '\(text.label.prefix(40))': \(SideShelfCheck.chain(text.ancestors))")
            }
        }

        // Overlapping texts (reported): two labels drawn over each other.
        for i in texts.indices {
            for j in texts.indices where j > i {
                let overlap = texts[i].frame.intersection(texts[j].frame)
                guard !overlap.isNull, overlap.width > 4, overlap.height > 4 else { continue }
                let smaller = min(texts[i].frame.width * texts[i].frame.height, texts[j].frame.width * texts[j].frame.height)
                if overlap.width * overlap.height > 0.3 * smaller {
                    print("A11Y_WARN \(screen) | overlapping text | '\(texts[i].label.prefix(40))' and '\(texts[j].label.prefix(40))'")
                }
            }
        }
        print("A11Y_TREE \(screen) \(seen) elements, \(texts.count) texts")
    }

    /// The passport from its list of countries on: a country's page with its photos, those at home, and the picture to share. `short`: the page alone.
    private func auditPassport(_ tag: String, _ w: Words, english: Bool, short: Bool) {
        let country = app.buttons.matching(identifier: "passport.country").matching(NSPredicate(format: "label BEGINSWITH %@", w.country)).firstMatch
        // The list keeps only rows near the screen in the tree, and at the largest text a screen holds two: the row was "Missing"
        // while it lay further down (UI run 51105347887).
        var swipes = 0
        while accessibilitySize, !country.exists, swipes < 8 { app.swipeUp(velocity: .slow); swipes += 1 }
        if swipes > 0 { print("UI_FACT \(tag) the row of \(w.country) after \(swipes) swipe(s): \(country.exists ? "there" : "not there")") }
        guard tap(country, "\(tag) open the country's page", timeout: 10) else {
            tap(app.buttons["passport.sheet.close"], "\(tag) close the countries", timeout: 5)
            return
        }
        UITestWait.disappears(app.buttons["passport.sheet.close"], "\(tag) countries closed", timeout: 10)
        // A container, no button: under the book stand the country's photos, so the page has turned to it.
        guard opened(app.descendants(matching: .any).matching(identifier: "passport.photos").firstMatch, "\(tag) passport page") else { return }
        UITestWait.screenAtRest(app, "\(tag) passport page at rest")
        check("\(tag) passport", english: english)
        guard !short else { return }
        scrollUp("\(tag) passport lower", swipes: 1)
        check("\(tag) passport lower", english: english)
        // Home has no page in the passport: its photos have a screen of their own, behind the list of countries.
        if tap(app.buttons["passport.countries"], "\(tag) all countries", timeout: 5),
           tap(app.buttons["passport.home"], "\(tag) home in the list", timeout: 10),
           tap(app.buttons["passport.home.photos"], "\(tag) open the photos at home", timeout: 10),
           opened(app.navigationBars[english ? "Germany" : "Deutschland"], "\(tag) country") {
            // Kept: the colour wash behind the title and caption (PhotoGlow) comes from a photo that loads after the screen and
            // fades in over 0.8 s. It is hidden from VoiceOver and only fades, so neither an element nor a frame says it is
            // there, and the contrast audit is meant to measure the text on it.
            sleep(2)
            check("\(tag) country", english: english)
            back("\(tag) country", confirmed: true)
            UITestWait.appears(app.buttons["passport.share"], "\(tag) passport again", timeout: 10)
        }
        if tap(app.buttons["passport.share"], "\(tag) share the page", timeout: 5) {
            UITestWait.appears(anything(exactly: w.sharePreview), "\(tag) picture to share", timeout: 20)
            UITestWait.screenAtRest(app, "\(tag) picture to share at rest")
            check("\(tag) share sheet", english: english)
            tap(app.buttons["passport.sheet.close"], "\(tag) close share")
            UITestWait.disappears(anything(exactly: w.sharePreview), "\(tag) share sheet closed", timeout: 10)
        }
    }

    // MARK: Layout checks the audit does not make

    /// Largest text: a row of „Alle Länder“ holds the country's name in whole words (review P3-11 / G3-01: "Ver-ei-nig-te
    /// Sta-a-ten" over six lines, and the audit passed: wrapped text is not "clipped"). The row is one VoiceOver element, so its
    /// height is measured: at most the stamp, one line per word of the name and one more (a single word wider than the screen of
    /// the small iPhone may still break once), and the line under it as tall as it needs.
    private func checkCountryRows(_ tag: String) {
        let traits = UITraitCollection(preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge)
        let nameLine = UIFont.preferredFont(forTextStyle: .headline, compatibleWith: traits).lineHeight
        let small = UIFont.preferredFont(forTextStyle: .subheadline, compatibleWith: traits)
        let screen = app.frame
        let rows = app.buttons.matching(identifier: "passport.country")
        // Only rows wholly on screen: a row cut by the edge has no meaningful height.
        func wholeRows() -> [XCUIElement] {
            rows.allElementsBoundByIndex.filter { $0.exists && !$0.frame.isEmpty && screen.contains($0.frame) }
        }
        var shown = wholeRows()
        var swipes = 0
        while shown.isEmpty && swipes < 8 { app.swipeUp(velocity: .slow); swipes += 1; shown = wholeRows() }
        print("UI_FACT \(tag) country rows: \(rows.count) in the tree, \(shown.count) wholly on screen after \(swipes) more swipe(s)")
        defer { for _ in 0..<swipes { app.swipeDown(velocity: .slow) } }
        for row in shown {
            let frame = row.frame
            // "Vereinigte Staaten, seit Mai 2011 · 2 Reisen": the name is the part before the comma.
            let parts = row.label.components(separatedBy: ", ")
            let words = max(1, (parts.first ?? row.label).split(whereSeparator: { $0 == " " || $0 == "-" }).count)
            // The arrow grows with the type: at the largest size "October 2024" beside it takes two lines of 370 pt (Mac proof 51316384826).
            let underneath = (parts.dropFirst().joined(separator: ", ") as NSString)
                .boundingRect(with: CGSize(width: frame.width - 80, height: 2_000), options: .usesLineFragmentOrigin, attributes: [.font: small], context: nil)
                .height
            let allowed = 48 + CGFloat(words + 1) * nameLine + underneath + 2 * 8
            if frame.height > allowed {
                print("A11Y_FAIL \(tag) countries | country row broken mid-word | label '\(row.label)' | height \(Int(frame.height)) > \(Int(allowed)) for \(words) word(s)")
                XCTFail("\(tag) countries: the row '\(row.label)' is \(Int(frame.height)) pt tall, more than \(Int(allowed)) pt for \(words) word(s): "
                        + "the name breaks mid-word")
            }
        }
        if shown.isEmpty {
            print("UI_STEP_MISSING \(tag) country rows measured (no country row wholly on screen)")
            XCTFail("\(tag) countries: no country row wholly on screen to measure")
        } else {
            print("UI_STEP_OK \(tag) country rows measured \(shown.count)")
        }
    }

    /// A label shown in full, not ending in "…" (review P3-17 / G3-08: "Ordner für neue Al…"
    /// in the settings at the default text size; the audit leaves clipped text at standard
    /// sizes to the largest-size run, see `record`). On one line the label is as wide as the
    /// text needs; wrapped, it is at least two lines tall. Scrolls the list until the label is
    /// on screen.
    private func checkFullyShown(_ text: String, identifier: String, _ screen: String, in list: XCUIElement) {
        var element = app.staticTexts[text]
        if !element.exists { element = app.staticTexts[identifier] }
        func visible() -> Bool {
            element.exists && !element.frame.isEmpty && app.frame.contains(element.frame)
        }
        // No fixed sleep after a swipe (SleepRuleTests): XCTest waits for the app to be idle,
        // and only the width and height of the label are measured, not its position. Called
        // below the label's section. Down first went to the top
        // and then up 6 times, which fell short once at the largest text size on a busy Mac
        // (UI run 46049560731, xxxl settings; 5 runs before found it): now 10 each way, and how
        // many swipes it took is logged, to see the margin. Back towards the top first since PR #50:
        // the settings' label sits in their second section, and "down first, to the end" took
        // 10 on and 9 back on main (UI run 46389299135) and missed by one once the iCloud switch
        // got its own line (U-08, UI run 46448183516). Back first finds it in a few swipes.
        var back = 0
        while !visible() && back < 12 { list.swipeDown(); back += 1; if !element.exists { element = app.staticTexts[identifier] } }
        var swipes = 0
        while !visible() && swipes < 12 { list.swipeUp(); swipes += 1; if !element.exists { element = app.staticTexts[identifier] } }
        print("UI_FACT \(screen) label '\(text)' after \(back) swipes back and \(swipes) on")
        guard visible() else {
            print("UI_STEP_MISSING \(screen) label '\(text)' on screen")
            XCTFail("\(screen): the label '\(text)' was not found on screen")
            return
        }
        let category: UIContentSizeCategory = accessibilitySize ? .accessibilityExtraExtraExtraLarge : .large
        let font = UIFont.preferredFont(forTextStyle: .body, compatibleWith: UITraitCollection(preferredContentSizeCategory: category))
        let needed = (text as NSString).size(withAttributes: [.font: font]).width
        let frame = element.frame
        let oneLineInFull = frame.width + 2 >= needed
        let wrapped = frame.height >= 1.8 * font.lineHeight
        if oneLineInFull || wrapped {
            print("UI_STEP_OK \(screen) label '\(text)' shown in full (\(Int(frame.width))x\(Int(frame.height)), needs \(Int(needed)) on one line)")
        } else {
            print("A11Y_FAIL \(screen) | label cut | label '\(text)' | \(Int(frame.width))x\(Int(frame.height)), needs \(Int(needed)) pt on one line")
            XCTFail("\(screen): the label '\(text)' is cut: \(Int(frame.width)) pt wide on one line, it needs \(Int(needed)) pt")
        }
    }

    /// "Zum Ergebnis" is on screen while the sorting show runs, without scrolling,
    /// below the navigation bar and clear of the tab bar (review P3-18, `ui-a11y-xxxl-sorting-
    /// show-1`: at the largest text it lay below the visible part of the screen). Content under
    /// the tab bar counts as hittable for XCUITest, so frames are compared, as for the plan's
    /// button (`expectApplyInReach`). Each poll reads one snapshot of the app and takes button,
    /// bars (the first of each in the tree's order, as `firstMatch`) and show from it: the show
    /// of a short plan may end at any moment, and a query on an element that has just gone
    /// records "No matches found". The show ends by itself after a few seconds, so its end is
    /// harmless only when no poll saw it (it had ended before the check began); a show seen with
    /// its button out of reach that then ends fails, with the last frames seen.
    private func expectSkipInReach(_ step: String, _ w: Words) {
        var lastSkip: CGRect?
        var lastBar: CGRect?
        var lastTabs: CGRect?
        var pollsWithShow = 0
        var ended = false
        let start = Date()
        let settled = UITestWait.holds(timeout: 10) {
            guard let root = try? app.snapshot() else { return false }
            var show = false
            var skip: CGRect?
            var bar: CGRect?
            var tabs: CGRect?
            var stack: [any XCUIElementSnapshot] = [root]
            while let node = stack.popLast() {
                if node.identifier == "show.skip", skip == nil { skip = node.frame }
                if node.elementType == .navigationBar, bar == nil { bar = node.frame }
                if node.elementType == .tabBar, tabs == nil { tabs = node.frame }
                if node.label == w.sortingShow { show = true }
                stack.append(contentsOf: node.children.reversed())
            }
            if let frame = skip, !frame.isEmpty, root.frame.contains(frame),
               bar.map({ frame.minY >= $0.maxY - 1 }) ?? true,
               tabs.map({ frame.maxY <= $0.minY + 1 }) ?? true {
                lastSkip = frame
                return true
            }
            if show || skip != nil {
                pollsWithShow += 1
                lastSkip = skip; lastBar = bar; lastTabs = tabs
                return false
            }
            ended = true
            return true
        }
        print("UI_TIMING wait \(step): skip button in reach \(String(format: "%.1f", Date().timeIntervalSince(start))) s")
        let place = lastSkip.map { "\($0)" } ?? "missing"
        let barPlace = lastBar.map { "\($0)" } ?? "missing"
        let tabPlace = lastTabs.map { "\($0)" } ?? "missing"
        if settled && !ended {
            print("UI_STEP_OK \(step): skip button in reach without scrolling (\(place))")
        } else if ended && pollsWithShow == 0 {
            print("UI_FACT \(step): the show had ended before its button was measured")
        } else {
            let how = ended ? "the show ended after \(pollsWithShow) look(s) with the button out of reach" : "timeout"
            print("A11Y_FAIL \(step) | skip button out of reach (\(how)) | button \(place), navigation bar \(barPlace), tab bar \(tabPlace)")
            XCTFail("\(step): \"Zum Ergebnis\" is not on screen without scrolling (\(how)): button \(place), tab bar \(tabPlace)")
        }
    }

    /// "chevron.right", "square.and.arrow.up": a symbol name read out instead of a label.
    private static func looksLikeSymbolName(_ label: String) -> Bool {
        guard label.contains("."), !label.contains(" "), label == label.lowercased() else { return false }
        let parts = label.split(separator: ".")
        let plain = parts.allSatisfy { part in !part.isEmpty && part.allSatisfy { character in character.isLetter || character.isNumber } }
        return parts.count >= 2 && plain && label.contains(where: { character in character.isLetter })
    }

    private func finish(_ test: String) {
        print("A11Y_TEST_DONE \(test)")
    }

    // MARK: Helpers (copied from AlbumistFlowUITests, which another change owns)

    private func launch(english: Bool = false, textSize: String? = nil, dark: Bool = false, checkingDemoLibrary: Bool = false) {
        // The app's stalls and stacks of each launch (UITestStalls; the contrast run's long
        // stalls before "close settings" had no stack, UI run 44012530107).
        // The app of the last launch is ended in UITestAppEnd.launch (its process id stays known
        // when the report removes the stall file, `UITestLaunchRecord`).
        UITestStalls.report()
        if !stallsReportedAtEnd {
            stallsReportedAtEnd = true
            addTeardownBlock { UITestStalls.report() }
        }
        app = XCUIApplication()
        // The analysed library (rebuild stage S4) in every launch: no accessibility test tests the
        // analysis; test1 and test5 audit the screens around it, which the fixed results leave alike.
        var arguments = ["-AlbumistUITestUnlocked", UITestOnboarding.analysedLibrary] + UITestStalls.arguments(besides: [])
        if checkingDemoLibrary { arguments.append(UITestOnboarding.checkDemoLibrary) }
        arguments += english ? ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"] : ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]
        if let textSize { arguments += ["-UIPreferredContentSizeCategoryName", textSize] }
        accessibilitySize = textSize?.contains("Accessibility") ?? false
        if dark { arguments.append("-AlbumistUITestDark") }
        app.launchArguments = arguments
        UITestAppEnd.launch(app)
    }

    private var stallsReportedAtEnd = false

    private func slug(_ text: String) -> String {
        text.lowercased().replacingOccurrences(of: " ", with: "-")
    }

    private func button(_ text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func anything(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func anything(exactly text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", text)).firstMatch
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

    /// Taps "Beispiel-Mediathek anlegen" and checks that the seeding started: its progress text
    /// shows, or the button is gone, within 20 s. Accessibility run 44144000817: at the largest
    /// text the demo card's button was still 2 pt above the tab bar after 10 swipes
    /// (element y 582, bar from 584), the tap landed on the bar, nothing was seeded, the test
    /// waited 600 s and tests 2 to 4 then ran on the simulator's 6 photos ("Missing: open
    /// suggestions"). A tap that started nothing is said with the button's state and repeated
    /// on the part of the button clear of the bars, at most 3 times; then the test fails at once.
    private func seedDemoLibrary(_ demo: XCUIElement) -> Bool {
        let seeding = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Beispielfotos werden angelegt")).firstMatch
        for attempt in 1...3 {
            if attempt == 1 {
                // Not while the first analysis still grows the page above the button (Z119).
                if UITestOnboarding.demoAtRest(app, demo, in: "seed demo library") { tap(demo, "seed demo library") }
            } else if !tapClearOfBars(demo, "seed demo library, attempt \(attempt)") {
                break
            }
            if UITestWait.holds(timeout: 20, { seeding.exists || !demo.exists }) { return true }
            let tabs = app.tabBars.firstMatch
            print("UI_FACT seed demo library attempt \(attempt): nothing started; button enabled \(demo.isEnabled), hittable \(demo.isHittable), frame \(demo.frame), tab bar \(tabs.exists ? "\(tabs.frame)" : "none")")
        }
        print("UI_STEP_MISSING seed demo library started")
        shot("a11y-x-missing-seed-demo-library")
        XCTFail("Tapping \"Beispiel-Mediathek anlegen\" started no seeding")
        return false
    }

    /// A point near the top of `element` at least 18 pt above the tab bar (the bar takes taps a
    /// little above its frame, see `tap`), when the element starts that far above it; else nil.
    private func topClearOfTabs(_ element: XCUIElement) -> CGFloat? {
        let tabs = app.tabBars.firstMatch
        guard tabs.exists else { return nil }
        let frame = element.frame
        let y = frame.minY + min(8, frame.height / 4)
        return y <= tabs.frame.minY - 18 ? y : nil
    }

    /// The part of `element` clear of both bars (top and bottom; empty or negative when none).
    private func clearBand(_ element: XCUIElement) -> (top: CGFloat, bottom: CGFloat) {
        let window = app.windows.firstMatch.frame
        let bar = app.navigationBars.firstMatch
        let tabs = app.tabBars.firstMatch
        let frame = element.frame
        let top = max(frame.minY, bar.exists ? bar.frame.maxY + 8 : window.minY + 60)
        let bottom = min(frame.maxY, tabs.exists ? tabs.frame.minY - 24 : window.maxY - 24)
        return (top, bottom)
    }

    /// Scrolls `element` by short drags (up above the tab bar, or down below the navigation bar
    /// for an element under it) until at least 30 pt of it are clear of both bars, then taps the
    /// middle of that part. False when it never got clear.
    private func tapClearOfBars(_ element: XCUIElement, _ step: String) -> Bool {
        guard element.exists else { return false }
        let window = app.windows.firstMatch.frame
        let bar = app.navigationBars.firstMatch
        let tabs = app.tabBars.firstMatch
        func band() -> (top: CGFloat, bottom: CGFloat) { clearBand(element) }
        let origin = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
        // Content under the navigation bar is dragged down, everything else up. (`tap` calls
        // this only when the band is already 30 pt, so it drags only when called directly.)
        let down = bar.exists && element.frame.midY < bar.frame.maxY
        var drags = 0
        while band().bottom - band().top < 30 && drags < 6 {
            let from = down ? (bar.exists ? bar.frame.maxY : window.minY + 60) + 40 : (tabs.exists ? tabs.frame.minY : window.maxY) - 40
            origin.withOffset(CGVector(dx: window.midX, dy: from))
                .press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: window.midX, dy: down ? from + 220 : from - 220)))
            drags += 1
            // The drag may fling the list on: measured once the element stops moving (the same
            // frame twice in a row). Not asserted: an element a lazy list dropped for a moment
            // is measured again by the loop, as after the old second.
            var lastFrame: CGRect?
            _ = UITestWait.holds(timeout: 5) {
                let now: CGRect? = element.exists ? element.frame : nil
                let same = now != nil && now == lastFrame
                lastFrame = now
                return same
            }
        }
        let clear = band()
        print("UI_FACT tap \(step): element \(element.frame), clear band \(Int(clear.top))-\(Int(clear.bottom)), \(drags) drags")
        guard clear.bottom - clear.top >= 30 else { return false }
        UITestOnboarding.clock("tap \(step)")
        origin.withOffset(CGVector(dx: element.frame.midX, dy: (clear.top + clear.bottom) / 2)).tap()
        return true
    }

    /// "Jetzt anlegen" is in reach as the plan opens, without scrolling and clear of the tab
    /// bar, at this walk's text size and orientation (review P3-05 = G3-05: it stood at the end
    /// of the plan, below the fold). Content under the tab bar counts as hittable for XCUITest,
    /// so the frame is read too. `required`: the walk applies the plan next, so the button has to
    /// be there; otherwise a plan that something stops (no button) is only reported.
    private func expectApplyInReach(_ step: String, required: Bool) {
        let apply = app.buttons["plan.apply"]
        guard required || apply.waitUntilExists(timeout: 5) else {
            print("UI_FACT \(step): no \"plan.apply\" (something stops the plan), its reach not checked")
            return
        }
        let tabs = app.tabBars.firstMatch
        let reached = UITestWait.until("\(step): button in reach without scrolling", timeout: 10) {
            apply.exists && apply.isHittable && app.frame.contains(apply.frame)
                && (!tabs.exists || apply.frame.maxY <= tabs.frame.minY + 1)
        }
        if !reached {
            print("UI_FACT \(step): button \(apply.exists ? "\(apply.frame)" : "missing"), tab bar \(tabs.exists ? "\(tabs.frame)" : "missing")")
        }
    }

    /// Brings the lower part of a page up for its "lower" check: `swipes` swipes, and when they
    /// moved nothing on the screen, as many drags inside the part of the page that shows,
    /// between the navigation bar and the page's own bar ("plan.bar", "proposal.bar") or the
    /// tab bar. At the largest text size of UI run 44852630315 a swipe left the suggestion's page
    /// and the preview where they were (their "lower" shots equal the first ones, their trees
    /// too), so their lower parts went unchecked; both have a tall bar of their own at the
    /// bottom. Not asserted: a page too short to scroll stays where it is, and says so.
    private func scrollUp(_ step: String, swipes: Int) {
        let before = XCUIScreen.main.screenshot().pngRepresentation
        for _ in 0..<swipes { app.swipeUp() }
        UITestWait.screenAtRest(app, "\(step): after the swipes")
        guard XCUIScreen.main.screenshot().pngRepresentation == before else { return }
        let window = app.windows.firstMatch.frame
        let bar = app.navigationBars.firstMatch
        let tabs = app.tabBars.firstMatch
        let ownBar = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier IN %@", ["plan.bar", "proposal.bar"])).firstMatch
        let top = (bar.exists ? bar.frame.maxY : window.minY + 60) + 24
        var bottom = tabs.exists ? tabs.frame.minY : window.maxY
        if ownBar.exists { bottom = min(bottom, ownBar.frame.minY) }
        bottom -= 24
        print("UI_FACT \(step): \(swipes) swipe(s) moved nothing; dragging from \(Int(bottom)) to \(Int(top))")
        guard bottom - top > 40 else { return }
        let origin = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
        for _ in 0..<swipes {
            origin.withOffset(CGVector(dx: window.midX, dy: bottom))
                .press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: window.midX, dy: top)))
        }
        UITestWait.screenAtRest(app, "\(step): after the drags")
        let moved = XCUIScreen.main.screenshot().pngRepresentation != before
        print("UI_FACT \(step): the drags \(moved ? "moved the page" : "moved nothing either")")
    }

    /// A step on the globe or the map failed (the test is red already): closes what is still open there, from the top, so the walk looks
    /// at the screens after it as well instead of missing each of them.
    private func leaveTheWorld(_ tag: String) {
        for name in ["worldmap.film.close", "worldmap.story.close", "passport.sheet.close", "passport.close", "worldmap.close",
                     "world.sheet.close", "world.close"] {
            let close = app.buttons[name].firstMatch
            guard close.exists, close.isHittable else { continue }
            close.tap()
            _ = UITestWait.holds(timeout: 5) { !close.exists }
            print("UI_FACT \(tag): left the globe's screens by \(name)")
        }
    }

    /// The globe (E30-111) with its trips and its words, then its map button: Apple's audit and the tree checks of `check`.
    private func auditGlobe(_ tag: String, english: Bool) -> Bool {
        guard opened(app.descendants(matching: .any)["world.trip"].firstMatch, "\(tag) globe") else { return false }
        // The buttons come with the shapes of the countries, the colours a moment later.
        _ = app.buttons["world.story"].firstMatch.waitUntilExists(timeout: 20)
        UITestWait.screenAtRest(app, "\(tag) globe at rest")
        check("\(tag) globe", english: english)
        // A trip's card, unfolded (E30-133), then the row again.
        if tap(app.descendants(matching: .any)["world.trip"].firstMatch, "\(tag) card of the globe", timeout: 10),
           opened(app.descendants(matching: .any)["world.sheet.title"].firstMatch, "\(tag) unfolded card") {
            UITestWait.screenAtRest(app, "\(tag) unfolded card at rest")
            check("\(tag) globe card", english: english)
            tap(app.buttons["world.sheet.close"].firstMatch, "\(tag) fold the card up", timeout: 5)
            UITestWait.disappears(app.buttons["world.sheet.close"].firstMatch, "\(tag) card folded up", timeout: 10)
        }
        return tap(UITestScreens.World.map(app), "\(tag) map button of the globe", timeout: 10)
    }

    /// The map "Deine Welt" on the small iPhone (senior reviews 3 and 4, Mac part, 1.12.2026): its sheet with the trips,
    /// a trip's sheet, its photo story or film, and the film paused at its first station (from the row's "Abspielen",
    /// A69, when the first trip tells its photos as a story). Before, the walk only passed through the map to the list of countries,
    /// and Apple's audit never saw it. Also the tree checks of V-01 (the story's photo says place, date and position)
    /// and V-02 (the map's "Schließen" stays reachable while the sheet is open). Returns whether the trips are shown
    /// again, for the way on to the list of countries. Every query takes its first match: the trips are several "worldmap.trip"
    /// rows (contrast run 46717633414: "Multiple matching elements found" ended the test).
    /// The globe stands near the trip whose card was unfolded and opens the map there, with that trip's sheet (E30-133,
    /// `EarthScreen.openMap`): back to all trips first, so the list and a trip's sheet are both looked at. The walk looked for the list
    /// at once and missed it in both languages, and with the map still open every tab after it (night run 52043578495, Z592).
    private func auditMap(_ tag: String, english: Bool) -> Bool {
        // The map's close button shows it opened: its "Alle Reisen" comes only once a trip is chosen (Z246).
        let close = app.descendants(matching: .any)["worldmap.close"].firstMatch
        guard UITestWait.appears(close, "\(tag) map", timeout: 30) else { return false }
        // The map's pins draw after it opens: the first pin, then the screen at rest (no fixed sleep).
        let pin = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "worldmap.pin.")).firstMatch
        if !pin.waitUntilExists(timeout: 10) { print("UI_FACT \(tag) map: no pin within 10 s, audited as it is") }
        UITestWait.screenAtRest(app, "\(tag) map at rest")
        let sheetClose = app.buttons["worldmap.sheet.close"].firstMatch
        if sheetClose.exists {
            print("UI_FACT \(tag) map: opened at the trip the globe stood at, now all trips")
            guard tapOverMap(sheetClose, "\(tag) all trips from the globe's trip", timeout: 5),
                  UITestWait.appears(app.descendants(matching: .any)["worldmap.countryList"].firstMatch, "\(tag) all trips", timeout: 10) else { return false }
            UITestWait.screenAtRest(app, "\(tag) map with all trips at rest")
        }
        XCTAssertTrue(app.buttons["worldmap.close"].firstMatch.isHittable, "\(tag) map: \"Schließen\" not reachable with the sheet open (V-02)")
        check("\(tag) map", english: english)
        let trip = app.descendants(matching: .any)["worldmap.trip"].firstMatch
        reach(trip, "\(tag) map trip", timeout: 15)
        guard tapOverMap(trip, "\(tag) map trip", timeout: 15) else { return false }
        guard UITestWait.appears(sheetClose, "\(tag) trip sheet", timeout: 10) else { return false }
        UITestWait.screenAtRest(app, "\(tag) trip sheet at rest")
        check("\(tag) map trip", english: english)
        let play = app.buttons["worldmap.play"].firstMatch
        let story = app.buttons["worldmap.story"].firstMatch
        var filmAudited = false
        if play.exists, tapOverMap(play, "\(tag) play trip", timeout: 5) {
            filmAudited = auditFilm(tag, english: english)
        } else if story.exists, tapOverMap(story, "\(tag) photo story", timeout: 5) {
            auditStory(tag, english: english)
        } else {
            XCTFail("\(tag) map: the trip has neither \"Abspielen\" nor \"Fotos ansehen\"")
        }
        guard tapOverMap(sheetClose, "\(tag) back to the trips", timeout: 15) else { return false }
        let countryList = app.descendants(matching: .any)["worldmap.countryList"].firstMatch
        guard UITestWait.appears(countryList, "\(tag) trips again", timeout: 10) else { return false }
        // Both walks of contrast run 46725039833 opened Kyoto, a trip in one town told as a story: the film was never audited.
        if !filmAudited {
            let rowPlay = app.buttons["worldmap.trip.play"].firstMatch
            reach(rowPlay, "\(tag) play from the trips", timeout: 5)
            if rowPlay.waitUntilExists(timeout: 5), tapOverMap(rowPlay, "\(tag) play from the trips", timeout: 5) {
                auditFilm(tag, english: english)
                UITestWait.appears(countryList, "\(tag) trips after the film", timeout: 15)
            } else {
                print("UI_STEP_MISSING \(tag) play from the trips: no trip plays as a film, the film station is not audited")
            }
        }
        return countryList.exists
    }

    /// The film paused at its first station, so the audit reads a still screen; then closed. Whether it was audited.
    @discardableResult
    private func auditFilm(_ tag: String, english: Bool) -> Bool {
        var audited = false
        // The film "Durch deine Augen" (#73) opens on its title card (up to 10 s while the map loads) and, after a warm-up
        // of up to 4 s, flies to the first stop before its photo comes; on the cloud Mac with fewer frames: 60 s, as
        // `WorldMapUITests` waits for it (run 46940175140: no photo after 32.9 s, Z109).
        if UITestWait.appears(app.descendants(matching: .any)["worldmap.film.station"].firstMatch, "\(tag) film station", timeout: 60) {
            // The place's name and its dark wash fade in together 0.3 to 0.8 s after the photo comes
            // (`TripFlight.captionDelay`, `captionFade`) and stay until 0.3 s before it shrinks (4.5 s on screen). Paused
            // at once, the audit read a half-faded name over half the wash: "Reykjavík" too light at xxxl dark (PR #102
            // job 148030138568; 4.12. green on the same film). 1.5 s on, the name stands whole when the film pauses.
            _ = UITestWait.holds(timeout: 1.5, interval: 0.5) { false }
            tapOverMap(app.buttons["worldmap.film.pause"].firstMatch, "\(tag) pause film", timeout: 5)
            UITestWait.screenAtRest(app, "\(tag) film paused")
            check("\(tag) film station", english: english)
            audited = true
        }
        tapOverMap(app.buttons["worldmap.film.close"].firstMatch, "\(tag) close film", timeout: 10)
        return audited
    }

    /// The photo story: V-01 as built after Fable round 1 (K5), place, date and position in the photo's value, which
    /// VoiceOver reads again after each swipe (its label is "Foto"); then the audit, then closed.
    private func auditStory(_ tag: String, english: Bool) {
        let photo = app.descendants(matching: .any)["worldmap.story.photo"].firstMatch
        if UITestWait.appears(photo, "\(tag) photo story photo", timeout: 10) {
            let value = (photo.value as? String) ?? ""
            print("UI_FACT \(tag) photo story photo: label '\(photo.label)', value '\(value)'")
            XCTAssertGreaterThanOrEqual(value.components(separatedBy: ", ").count, 3,
                                        "\(tag) photo story: the photo does not say place, date and position (V-01): '\(value)'")
            check("\(tag) photo story", english: english)
        }
        tapOverMap(app.buttons["worldmap.story.close"].firstMatch, "\(tag) close photo story", timeout: 10)
    }

    /// A tap on the map's sheet or on a screen over the map, without the walk's scrolling: the map has no tab bar, and
    /// `tap` took a full-screen story's "Schließen" for a button under a bar (contrast run 46725039833: 6 drags, 30 s).
    /// The map covers the app's bars, but they are still in the tree behind it, so `tap(_:_:)` took "Alle Länder als
    /// Liste" for a button under the tab bar, swiped the sheet past it and tapped the map above the sheet (UI run
    /// 46569163299, en xxxl dark: button frame y -71...196, "Not opened: atlas"); XCTest scrolls to it itself.
    /// The map's low sheet does not scroll (Fuchs' iPhone 2.12.2026: a pull anywhere on it moves the sheet, as in Apple
    /// Maps, `WorldMapSheet`), so XCTest cannot scroll a trip below its edge into view: the walk pulls the sheet up by
    /// its title first, as a person does. At the accessibility text sizes the sheet scrolls as before.
    private func reach(_ element: XCUIElement, _ step: String, timeout: TimeInterval) {
        guard element.waitUntilExists(timeout: timeout), !element.isHittable else { return }
        let title = app.descendants(matching: .any)["worldmap.sheet.title"].firstMatch
        guard title.exists else { return }
        let from = title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        UITestOnboarding.clock("pull \(step)")
        from.press(forDuration: 0.1, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -app.frame.height * 0.45)))
        UITestWait.screenAtRest(app, "\(step): the sheet pulled up")
        print("UI_FACT \(step): the sheet pulled up by its title, hittable \(element.isHittable)")
    }

    @discardableResult
    private func tapOverMap(_ element: XCUIElement, _ step: String, timeout: TimeInterval) -> Bool {
        guard element.waitUntilExists(timeout: timeout) else {
            print("UI_STEP_MISSING \(step)")
            shot("a11y-x-missing-" + slug(step))
            XCTFail("Missing: \(step)")
            return false
        }
        print("UI_FACT tap \(step): over the map at \(element.frame), hittable \(element.isHittable), XCTest scrolls it")
        UITestOnboarding.clock("tap \(step)")
        element.tap()
        print("UI_STEP_OK \(step)")
        return true
    }

    @discardableResult
    private func tap(_ element: XCUIElement, _ step: String, timeout: TimeInterval = 15) -> Bool {
        guard element.waitUntilExists(timeout: timeout) else {
            print("UI_STEP_MISSING \(step)")
            shot("a11y-x-missing-" + slug(step))
            XCTFail("Missing: \(step)")
            return false
        }
        UITestWait.enabled(element, step)
        // Content under the tab bar also counts as hittable, but a tap there lands on the bar
        // (contrast run 43918684247: the atlas teaser sat under the tab bar on a fresh simulator,
        // the tap opened nothing, and `back()` then tapped the overview's settings button). The
        // bar takes taps a little above its frame too: run 43945035122 tapped the teaser 6 pt
        // above it (centre y 578, bar from 584) and the atlas did not open, so the centre has
        // to be clear of the bar by the scroll edge it softens (see `chromeFrames`) and more.
        let bar = app.navigationBars.firstMatch
        let tabs = app.tabBars.firstMatch
        func underBar() -> Bool {
            bar.exists && !bar.frame.contains(element.frame) && element.frame.midY < bar.frame.maxY
        }
        func underTabs() -> Bool {
            tabs.exists && !tabs.frame.contains(element.frame) && element.frame.midY > tabs.frame.minY - 24
        }
        var swipes = 0
        var unmoved = 0
        var stuck = false
        // The direction of the last swipe: up (+1) for an element under the tab bar or below the
        // screen, down (-1) for one under the navigation bar.
        var lastDirection = 0
        var overshot = false
        while swipes < 10 {
            let before = element.frame
            let direction: Int
            if underBar() { direction = -1 } else if underTabs() || !element.isHittable { direction = 1 } else { break }
            // The last swipe took the element past the band between the bars to the other bar: a
            // swipe scrolls further than that band is tall, so further swipes only sent it back
            // and forth (UI runs 44630953220 and job 136352444079: ten swipes, then one short drag
            // of `tapClearOfBars` brought it clear, 30-50 s per such tap in the accessibility and
            // contrast walks). The short drags below take over at once.
            if lastDirection != 0, direction != lastDirection { overshot = true; break }
            if direction < 0 { app.swipeDown() } else { app.swipeUp() }
            lastDirection = direction
            swipes += 1
            // The list is at its end: two swipes in a row did not move the element (accessibility
            // run 44202318875: ten swipes, the row stayed at y 500-765 under the tab bar from 584).
            unmoved = element.frame == before ? unmoved + 1 : 0
            if unmoved >= 2 { stuck = true; break }
        }
        if tabs.exists, swipes > 0 || element.frame.maxY > tabs.frame.minY {
            print("UI_FACT tap \(step): element \(element.frame), tab bar \(tabs.frame), \(swipes) swipes\(stuck ? ", it no longer moves" : "")\(overshot ? ", the last one took it past the band between the bars" : "")")
        }
        // An element under a bar with at least 30 pt clear of both bars is tapped there, not on
        // its centre, which the bar takes: in accessibility run 44202318875 (test3) the tap meant
        // for a suggestion row (y 500-765, tab bar from 584) opened the Mediathek tab, and every
        // later step ran on the wrong screen ("Missing: xxxl open atlas"). With less clear,
        // `element.tap()` as before: XCTest scrolls it into view itself (green runs 44130058787,
        // 44164854295: atlas teaser and seed button at y 592-690 after ten swipes). A tap that
        // lands elsewhere fails where the walk checks the screen it opened (`opened`).
        if underBar() || underTabs() {
            let band = clearBand(element)
            if band.bottom - band.top >= 30, tapClearOfBars(element, step) {
                print("UI_STEP_OK \(step)")
                return true
            }
            print("UI_FACT tap \(step): under a bar with less than 30 pt clear (\(Int(band.top))-\(Int(band.bottom)))")
            // Contrast run 44582675590 (light, small iPhone): after ten swipes the button "open
            // suggestions" still sat at y 557-607 under the tab bar from 584, `element.tap()` hit
            // its centre (582) and the bar took it ("Not opened: contrast light suggestions").
            // Short drags first; if it still has no 30 pt clear, its top part above the bar.
            if tapClearOfBars(element, step) {
                print("UI_STEP_OK \(step)")
                return true
            }
            if underTabs(), let top = topClearOfTabs(element) {
                print("UI_FLAKY_RETRY \(UITestWait.testID(self)) \(step): tapped at y \(Int(top)), the top of the element above the tab bar")
                UITestOnboarding.clock("tap \(step)")
                app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
                    .withOffset(CGVector(dx: element.frame.midX, dy: top)).tap()
                print("UI_STEP_OK \(step)")
                return true
            }
            print("UI_FACT tap \(step): XCTest scrolls it")
        }
        UITestOnboarding.clock("tap \(step)")
        element.tap()
        print("UI_STEP_OK \(step)")
        return true
    }

    /// A screen that was tapped open is there. Only such a screen is left with `back()`: on the
    /// start page the first button of the navigation bar is the settings button, and `back()`
    /// there opened the settings in the middle of the walk (contrast run 43918684247).
    private func opened(_ screen: XCUIElement, _ step: String) -> Bool {
        guard screen.waitUntilExists(timeout: 10) else {
            print("UI_STEP_MISSING \(step) opened")
            shot("a11y-x-missing-" + slug("\(step) opened"))
            XCTFail("Not opened: \(step)")
            return false
        }
        return true
    }

    /// Taps the back button. Never on the start page, whose first bar button is the settings
    /// button: after the suggestions list had closed by itself, `back()` opened the settings,
    /// and every later step of the contrast walk ran on the settings sheet until "settings"
    /// tapped its "Fertig" (contrast run 44038288087: "close settings" missing, the screenshots
    /// show the sheet). Told by the bar's title, not the button's label: the back button of a
    /// screen opened from the settings is called "Einstellungen" too (UI run 44055738268).
    /// `confirmed`: the walk saw the screen open (its bar or `opened`); finding the start page
    /// instead means the screen closed by itself, which is a finding. Unconfirmed screens (only
    /// the tap is known) are left alone there. The start page is told by its title and its gear
    /// together: a list could carry the same title (as the list of all suggestions did with "Vorschläge").
    private func back(_ step: String, confirmed: Bool) {
        let bar = app.navigationBars.firstMatch
        let first = bar.buttons.element(boundBy: 0)
        guard first.exists else { return }
        let gear = bar.buttons.matching(NSPredicate(format: "label IN %@", ["Einstellungen", "Settings"])).firstMatch
        if [UITestScreens.Tabs.german.suggestions, UITestScreens.Tabs.english.suggestions].contains(bar.identifier) && gear.exists {
            print("UI_FACT back: no back button, the start page is showing (\(step))")
            shot("a11y-x-back-on-start-page-" + slug(step))
            if confirmed { XCTFail("Closed by itself before going back: \(step)") }
            return
        }
        first.tap()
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

    /// The notification question can come later than the onboarding waits for it: on a busy Mac
    /// (load 669, UI run 44880878362) it came only after the demo library was made and covered
    /// "overview after first analysis". The audit then could not reach the app ("Invalid target
    /// app" twice) and the screen went unaudited. So every check first looks once whether the
    /// system alert is in front and answers it as the onboarding does (from main, PR #16).
    private func answerLateNotificationAlert(before screen: String) {
        let alert = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch
        guard alert.exists else { return }
        let aboutNotifications = ["Notification", "Mitteilung"].contains { alert.label.localizedCaseInsensitiveContains($0) }
        for label in ["Erlauben", "Allow"] where aboutNotifications && alert.buttons[label].exists {
            alert.buttons[label].tap()
            UITestWait.disappears(alert, "late notification alert before \(screen) answered", timeout: 10)
            print("UI_FACT notification alert came late, answered before \(screen)")
            return
        }
        print("UI_FACT system alert in front before \(screen): \(alert.label)")
    }

    @discardableResult
    private func waitStable(_ what: String, timeout: TimeInterval, stableChecks: Int = 3, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        var streak = 0
        while Date() < deadline {
            let asked = Date()
            streak = condition() ? streak + 1 : 0
            UITestOnboarding.reportSlowCheck(since: asked)
            if streak >= stableChecks { return true }
            // pacing: the poll's interval, kept: "three checks in a row" means the state held for
            // about four seconds (the analysis idle, not only between two batches).
            sleep(2)
        }
        print("UI_STEP_MISSING \(what) (timeout \(Int(timeout)) s)")
        return false
    }

    /// The Pause button first: while the analysis runs it is there, and one query answers.
    /// Then the start page's line by its identifier (`UITestScreens.Analysis.isIdle`): a query
    /// over every element held the app's main thread for 16 to 48 s during the analysis (UI run
    /// 43979263666: each long stall began within half a second of a check of this wait).
    private var analysisIdle: Bool {
        UITestScreens.Analysis.isIdle(app)
    }
}

/// Busy threads in the test runner for `contrastUnderLoad`: the simulator runs on the same Mac,
/// so they load it as other jobs did in the runs where the contrast audit hung (A28).
private final class CPUBurner: @unchecked Sendable {
    private let lock = NSLock()
    private var running = true

    init(threads: Int) {
        for _ in 0..<threads {
            Thread { [self] in
                var sum = 0.0
                while isRunning {
                    for step in 0..<20_000 { sum += sin(Double(step)) }
                }
                if sum.isNaN { print("") }
            }.start()
        }
    }

    private var isRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return running
    }

    func stop() {
        lock.lock()
        running = false
        lock.unlock()
    }

    /// The Mac's load over the last minute.
    static func load() -> String {
        var loads = [Double](repeating: 0, count: 3)
        return getloadavg(&loads, 3) > 0 ? String(format: "%.0f", loads[0]) : "-"
    }
}
