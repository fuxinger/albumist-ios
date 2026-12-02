import XCTest

/// Mac proof of A100 1a-1c (2.12.2026), only on the proof branch `claude/mac-proof-a100`, never on
/// main: what the three steps of the plan "Wartezeiten auf die Macs" do on a CI Mac. Every
/// measurement is a `TEMPO_` line (the proof's MARKER). It breaks two rules of main on purpose, to
/// compare: it calls XCTest's own wait for an element (1c), and it keeps the animations in some of
/// its launches by hand (1b). Order: test1 on the fresh simulator (seed and check), test2 and
/// test3 on the library test1 left.
@MainActor
final class TempoProofUITests: XCTestCase {
    private var app = XCUIApplication()

    /// A launch as the groups' tests have it: German, unlocked, fast start, analysed library.
    /// `UITestAppEnd.launch` adds the watch file and, unless `animations`, the switch of 1b.
    private func launch(_ extra: [String] = [], animations: Bool = false) {
        app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE", "-AlbumistUITestUnlocked",
                               "-AlbumistUITestFastStart", UITestOnboarding.analysedLibrary] + extra
            + (animations ? [UITestMotion.keep] : [])
        UITestAppEnd.launch(app)
    }

    private static func ms(_ seconds: TimeInterval) -> Int { Int((seconds * 1000).rounded()) }

    /// When the app of this launch wrote `step` into its watch file (seconds since 1970).
    private func written(_ step: String) -> Double? {
        let text = (try? String(contentsOfFile: UITestStalls.path, encoding: .utf8)) ?? ""
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: " ")
            if parts.count == 3, parts[0] == "~", parts[2] == step, let seconds = Double(parts[1]) { return seconds }
        }
        return nil
    }

    /// The start page at rest: its bar, the analysis' line, no "Pause", no seed waiting; three
    /// checks 2 s apart.
    @discardableResult
    private func startPageAtRest(_ what: String, timeout: TimeInterval = 900) -> Bool {
        let started = Date()
        let bar = app.navigationBars["Vorschläge"]
        let rest = UITestOnboarding.waitStable(timeout: timeout) {
            bar.exists && UITestScreens.Analysis.isIdle(app) && !app.buttons["Beispiel-Mediathek anlegen"].exists
        }
        print("TEMPO_REST \(what) \(rest) after \(Int(Date().timeIntervalSince(started))) s")
        XCTAssertTrue(rest, "\(what): the start page did not come to rest")
        return rest
    }

    // MARK: 1a

    /// The first launch with `-AlbumistUITestCheckDemoLibrary` on the fresh simulator seeds the
    /// demo library and checks it against the table (`expectDemoLibraryChecked` sees the end);
    /// a later launch without the switch does not check.
    func test1_DemoLibraryCheckedOnlyWhenAsked() {
        continueAfterFailure = true
        let started = Date()
        launch([UITestOnboarding.checkDemoLibrary])
        UITestOnboarding.expectDemoLibraryChecked(in: "tempo 1a")
        let seeded = written("demo-written")
        let begin = written("demo-check-begin")
        let end = written("demo-check-end")
        let launched = written("begin")
        func span(_ from: Double?, _ to: Double?) -> String {
            guard let from, let to else { return "-" }
            return String(format: "%.1f s", to - from)
        }
        print("TEMPO_1A launch to demo written \(span(launched, seeded)), check \(span(begin, end)), seed to check end \(span(seeded, end)), "
              + "test \(Int(Date().timeIntervalSince(started))) s")
        let checked = Date()
        startPageAtRest("tempo 1a analysis after the check")
        print("TEMPO_1A analysis at rest \(Int(Date().timeIntervalSince(checked))) s after the check")

        let again = Date()
        launch()
        startPageAtRest("tempo 1a later launch")
        UITestWait.never("tempo 1a no check without the switch", for: 20) { self.written("demo-check-begin") != nil }
        print("TEMPO_1A later launch at rest and unchecked \(Int(Date().timeIntervalSince(again))) s")
    }

    // MARK: 1b

    /// One screen change: how long XCTest's tap took (it waits for the app to be idle before and
    /// after the event, animations included), and when `there` held, looked for every 0.05 s.
    private func change(_ what: String, _ tag: String, tap element: XCUIElement, until there: () -> Bool) {
        guard element.waitUntilExists(timeout: 10) else {
            print("TEMPO_1B \(tag) \(what): nothing to tap")
            XCTFail("\(tag) \(what): nothing to tap")
            return
        }
        let tapped = Date()
        element.tap()
        let tapTook = Date().timeIntervalSince(tapped)
        let atOnce = there()
        var shown = atOnce
        if !shown { shown = UITestWait.holds(timeout: 10, interval: 0.05, there) }
        let took = Date().timeIntervalSince(tapped)
        print("TEMPO_1B \(tag) \(what): tap \(Self.ms(tapTook)) ms, there \(shown) at once \(atOnce) after \(Self.ms(took)) ms")
        XCTAssertTrue(shown, "\(tag) \(what): the next screen did not come")
    }

    /// The same screen changes, two rounds with the app's animations and two without, in turn:
    /// three tabs, the settings as a sheet open and closed, the list "Alle N" and back.
    func test2_ScreenChangesWithAndWithoutAnimations() {
        continueAfterFailure = true
        for round in 1...4 {
            let animations = round % 2 == 1
            let tag = "\(animations ? "on" : "off") \(round)"
            launch(animations: animations)
            guard startPageAtRest("tempo 1b \(tag)") else { continue }
            change("tab Unsortiert", tag, tap: UITestScreens.tabButton(app, "Unsortiert")) { app.navigationBars["Unsortiert"].exists }
            change("tab Alben", tag, tap: UITestScreens.tabButton(app, "Alben")) { app.navigationBars["Alben"].exists }
            change("tab Vorschläge", tag, tap: UITestScreens.tabButton(app, "Vorschläge")) { app.navigationBars["Vorschläge"].exists }
            let settings = app.navigationBars["Einstellungen"]
            change("settings open", tag, tap: app.buttons["Einstellungen"]) { settings.exists }
            change("settings closed", tag, tap: app.buttons["Fertig"].firstMatch) { !settings.exists }
            let all = UITestScreens.StartPage.allSuggestions(app)
            if all.waitUntilExists(timeout: 10) {
                UITestScreens.Cards.reach(all, in: app)
                change("list Alle N", tag, tap: all) { UITestScreens.SuggestionList.cards(app).firstMatch.exists }
                change("list back", tag, tap: app.navigationBars.buttons.element(boundBy: 0)) { app.buttons["Einstellungen"].exists }
            } else {
                print("TEMPO_1B \(tag) no \"Alle N\" on the start page")
            }
        }
    }

    // MARK: 1c

    /// XCTest's own wait for an element against `waitUntilExists` (quick looks, then XCTest's
    /// wait): an element that is there, the tab bar after a launch, and a sheet that goes.
    func test3_ElementWaits() {
        continueAfterFailure = true
        launch()
        guard startPageAtRest("tempo 1c") else { return }
        let gear = app.buttons["Einstellungen"]
        for round in 1...5 {
            let there = gear.exists
            let before = Date()
            let xctest = gear.waitForExistence(timeout: 5)
            let xctestTook = Date().timeIntervalSince(before)
            let then = Date()
            let quick = gear.waitUntilExists(timeout: 5)
            let quickTook = Date().timeIntervalSince(then)
            print("TEMPO_1C there \(round) (exists \(there)): XCTest \(xctest) \(Self.ms(xctestTook)) ms, quick \(quick) \(Self.ms(quickTook)) ms")
        }
        for round in 1...4 {
            let quick = round % 2 == 0
            launch()
            let bar = app.tabBars.firstMatch
            let before = Date()
            let found = quick ? bar.waitUntilExists(timeout: 60) : bar.waitForExistence(timeout: 60)
            print("TEMPO_1C tab bar after launch \(round) \(quick ? "quick" : "XCTest"): \(found) \(Self.ms(Date().timeIntervalSince(before))) ms")
        }
        guard startPageAtRest("tempo 1c sheet") else { return }
        let settings = app.navigationBars["Einstellungen"]
        for round in 1...4 {
            let quick = round % 2 == 0
            guard gear.waitUntilExists(timeout: 10) else { break }
            gear.tap()
            guard settings.waitUntilExists(timeout: 10) else { break }
            app.buttons["Fertig"].firstMatch.tap()
            let before = Date()
            let gone: Bool
            if quick {
                gone = UITestWait.gone(settings, timeout: 10)
            } else {
                let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: settings)
                gone = XCTWaiter().wait(for: [expectation], timeout: 10) == .completed
            }
            print("TEMPO_1C sheet gone \(round) \(quick ? "quick" : "XCTest"): \(gone) \(Self.ms(Date().timeIntervalSince(before))) ms")
        }
    }
}
