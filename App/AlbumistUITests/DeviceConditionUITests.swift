import XCTest
import UIKit

/// Device conditions on the simulator. The first iPhone test (15.11.) found what no simulator
/// run had shown: a warm phone ended the analysis, Photos ignored a deletion, a full run was
/// lost when iOS took the time away. Each test here starts the real app with a switch from
/// `UITestSwitches.swift` that makes it behave as on a phone under that condition, and checks
/// what the user sees. Every test sets itself up (fast start, demo library), so any group of
/// them runs alone on a fresh simulator, as CI runs them.
/// Log conventions as in AlbumistFlowUITests: `UI_STEP_OK` / `UI_STEP_MISSING`, `UI_FACT`,
/// `UI_TIMING`, screenshots as `PREVIEW_JPEG ui-dc-…` chunks.
@MainActor
final class DeviceConditionUITests: XCTestCase {
    private var app = XCUIApplication()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    // MARK: Helpers (copied from AlbumistFlowUITests, which stays as it is)

    private func launch(_ extra: [String] = []) {
        // The app of the last launch is ended in UITestAppEnd.launch (its process id stays known
        // when the report removes the stall file, `UITestLaunchRecord`).
        UITestStalls.report()
        if !stallsReportedAtEnd {
            stallsReportedAtEnd = true
            addTeardownBlock { UITestStalls.report() }
        }
        app = XCUIApplication()
        let stalls = UITestStalls.arguments(besides: extra)
        // The measuring tests 11 and 12 keep the app's animations (`UITestMotion`).
        app.launchArguments = ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE", "-AlbumistUITestUnlocked"] + stalls + extra
            + UITestMotion.markers(for: name)
        launchExtra = extra
        idleCounts = nil
        UITestAppEnd.launch(app)
    }

    /// The test's own arguments of the last launch: the onboarding helpers open the app again
    /// with them. They opened it as a fast start, and test 10 (empty library, own database) then
    /// ran on the demo library after the photo access had to be given back (UI run 44108052342).
    private var launchExtra: [String] = []

    private var stallsReportedAtEnd = false

    /// After a relaunch: the tabs within 15 s, as every start (`startsAfterPlan` in
    /// AlbumistFlowUITests), else a finding of its own with its time and picture. In UI run
    /// 46194213066 (job 141145919700, test03) "Albumist wird geladen" stood about 80 s, the 60 s
    /// for the analysis ran out in it, and the test said the analysis did not go on, which it then
    /// did. The analysis starts only after the load (`AlbumistApp`); the app's load steps are in
    /// the log (`UI_FACT app load …`). False without the tabs: the checks of the analysis would
    /// only repeat the finding under another name (second review of 0231926). The failure text
    /// names no seconds (they are in the `UI_TIMING` line before it): a "report only" entry matches
    /// a failure by its exact text, and the second slow load put the test there (Z12; PR #103, job
    /// 148277308090: 23 s, 45 s of it in the step "derived", while the Mac's load probes, every 2 min,
    /// had a gap of almost 6 min).
    private func loadedAfterRelaunch() -> Bool {
        let loadStarted = Date()
        // The tabs, not only no spinner: right after the launch neither may be on screen yet.
        let loaded = app.tabBars.firstMatch.waitUntilExists(timeout: 120)
        let loadSeconds = Date().timeIntervalSince(loadStarted)
        print("UI_TIMING app loaded after the relaunch \(String(format: "%.1f", loadSeconds)) s (\(loaded ? "loaded" : "still loading"))")
        if !loaded || loadSeconds > 15 {
            let stillLoading = app.activityIndicators["Albumist wird geladen"].exists
            print("UI_FACT load after the relaunch: still loading \(stillLoading), state \(app.state.rawValue)")
            shot("06-slow-load-after-relaunch")
            let how = loaded ? "" : stillLoading ? " and was still loading" : " and showed no tabs (not loading either)"
            XCTFail("Albumist needed over 15 s to load after the relaunch\(how)")
        }
        return loaded
    }

    /// A launch on a prepared simulator: the onboarding counts as done.
    private func start(_ extra: [String] = []) {
        launch(["-AlbumistUITestFastStart"] + extra)
    }

    /// A launch right after photo access changed (test09), then its first screen: up to 120 s, as the tabs after a
    /// relaunch (`loadedAfterRelaunch`), with the time from the launch request in the log. iOS ends the app when its
    /// access changes, and the next launch was the slow one in the group's red runs: Z107 (PR #84, UI run
    /// 46940175140, after the reset: the load stood 49 s at "finalize") and PR #118 (UI run 48946434811, job
    /// 150543733968, 12.12.2026, after the denial): with the Mac's load at 340-530 the process started 12 s after the
    /// request and its code 12 s later, the start's step after "derived-plans" took 28 s with 1 s of CPU, and the
    /// screen was right (picture 17b) but came after the 20 s wait. How fast a start is stays the finding of
    /// `loadedAfterRelaunch` (test03, Z12) and of the flows (`startsAfterPlan`, 15 s); here a first screen after over
    /// 15 s is a `UI_FACT` with its picture, not a failure. False when it did not show: the caller fails with its text.
    private func startShowing(_ element: XCUIElement, _ what: String, _ extra: [String] = []) -> Bool {
        let asked = Date()
        start(extra)
        let launched = Date().timeIntervalSince(asked)
        let shown = element.waitUntilExists(timeout: 120)
        let seconds = Date().timeIntervalSince(asked)
        print("UI_TIMING \(what) \(String(format: "%.1f", seconds)) s after the launch request "
              + "(the launch returned after \(String(format: "%.1f", launched)) s, \(shown ? "shown" : "not shown"))")
        if !shown || seconds > 15 {
            let stillLoading = app.activityIndicators["Albumist wird geladen"].exists
            print("UI_FACT slow first screen (\(what)): still loading \(stillLoading), state \(app.state.rawValue)")
            shot("x-slow-" + what.replacingOccurrences(of: " ", with: "-"))
        }
        return shown
    }

    private func button(_ text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func anything(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// A tab bar button (`UITestScreens.tabButton`: leaves an active search first, brings a bar
    /// that scrolled away back).
    private func tabButton(_ name: String) -> XCUIElement {
        UITestScreens.tabButton(app, name)
    }

    @discardableResult
    private func tap(_ element: XCUIElement, _ step: String, timeout: TimeInterval = 15) -> Bool {
        guard element.waitUntilExists(timeout: timeout) else {
            print("UI_STEP_MISSING \(step)")
            shot("x-missing-" + step.replacingOccurrences(of: " ", with: "-"))
            XCTFail("Missing: \(step)")
            return false
        }
        let bar = app.navigationBars.firstMatch
        var swipes = 0
        while swipes < 8 {
            if UITestWait.underNavigationBar(element, bar) { app.swipeDown() } else if !element.isHittable { app.swipeUp() } else { break }
            swipes += 1
        }
        // A greyed out button takes no tap (Z445, run 51258037025: "Rest rückgängig machen" was tapped while its wheel
        // still turned on a loaded Mac, so iOS never asked). Greyed out for good is a finding.
        guard UITestWait.enabled(element, step) else {
            shot("x-disabled-" + step.replacingOccurrences(of: " ", with: "-"))
            XCTFail("Greyed out for 60 s: \(step)")
            return false
        }
        UITestOnboarding.clock("tap \(step)")
        element.tap()
        print("UI_STEP_OK \(step)")
        return true
    }

    private func waitGone(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        UITestWait.gone(element, timeout: timeout)
    }

    private func shot(_ name: String) {
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "dc-" + name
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
            print("PREVIEW_JPEG ui-dc-\(name) \(index + 1)/\(total) \(text[start..<end])")
            start = end
            index += 1
        }
    }

    /// Sends the app to the background and waits until iOS reports it there, then keeps it there
    /// at least `atLeast` seconds, counted from that report. A fixed sleep was not enough on a starved Mac: in PR #9's UI run
    /// 44480215847 (test06, 19.11.) the app was back before it had ever entered the background,
    /// so the full disk (cleared by didEnterBackground) stayed full and the analysis stood still
    /// for 2 min with the notice coming back. A lost Home press is tried again, then the Settings
    /// app is brought to the front (UI run 44497741096): see `UITestWait.toBackground`.
    @discardableResult
    private func sendToBackground(_ why: String, atLeast: TimeInterval, timeout: TimeInterval = 30,
                                  file: StaticString = #filePath, line: UInt = #line) -> Bool {
        // The caller's file and line, so a failure points at the test, not at this helper.
        UITestWait.toBackground(app, why, atLeast: atLeast, in: self, timeout: timeout, file: file, line: line)
    }

    /// Polls until `condition` held on `stableChecks` checks in a row (2 s apart).
    @discardableResult
    /// `whileUnmet`: seconds between checks while the condition does not hold (2 s by default);
    /// once it holds, the next checks come every 2 s, so "`stableChecks` in a row" keeps its meaning.
    private func waitStable(_ what: String, timeout: TimeInterval, stableChecks: Int = 3, whileUnmet: UInt32 = 2,
                            _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        var streak = 0
        UITestOnboarding.clock("wait start \(what)")
        defer { UITestOnboarding.clock("wait end \(what)") }
        while Date() < deadline {
            let asked = Date()
            let met = condition()
            UITestOnboarding.reportSlowCheck(since: asked)
            streak = met ? streak + 1 : 0
            if streak >= stableChecks { return true }
            // pacing: the poll's interval, kept: "`stableChecks` in a row" means the state held
            // over that many 2 s steps (prepare: about four seconds, not only between two batches).
            sleep(met ? 2 : whileUnmet)
        }
        print("UI_STEP_MISSING \(what) (timeout \(Int(timeout)) s)")
        return false
    }

    /// The start page says the analysis is done and nothing runs (no "Pause"): its line "Alle 246
    /// Fotos analysiert", "239 von 246 Fotos analysiert" or "Analyse fertig", or the card for an
    /// empty library (`UITestScreens.Analysis.isIdle`; design wave 1 moved the notes into the
    /// sheet "Analyse"). Whenever it is not idle, the counts read from the sheet are dropped
    /// (`idleCounts`).
    /// (No query over every element: one timed out while the app was busy.)
    private var analysisIdle: Bool {
        let idle = UITestScreens.Analysis.isIdle(app)
        if !idle { idleCounts = nil }
        return idle
    }

    /// What the start page's line or the sheet "Analyse" said since the page last went idle:
    /// a poll reads the sheet once per idle stretch, not every few seconds (it is opened and
    /// closed for "Analyse fertig"). Dropped at each launch, while something runs, and before a
    /// check the test starts itself.
    private var idleCounts: UITestScreens.Analysis.Counts?

    /// The counts while nothing runs (`idleCounts`, read once per idle stretch; a read that
    /// failed is tried again at the next call).
    private func currentCounts() -> UITestScreens.Analysis.Counts? {
        guard analysisIdle else { return nil }
        if let known = idleCounts { return known }
        let read = UITestScreens.Analysis.counts(app, wait: 1)
        if let read, !read.readFailed { idleCounts = read }
        return read
    }

    private var analysisRunning: Bool { app.buttons["Pause"].exists }

    /// The card's progress element (one element since rc-1): value "120 von 412 Fotos, fertig
    /// gegen 23:40, Schritt 4 von 6, …", as (step, done, total). Read from one snapshot: the
    /// element can go away between an `exists` and reading it, and that read would fail the
    /// test (test6, run 43743310212).
    private func analysisCount() -> (step: Int, done: Int, total: Int)? {
        guard let text = progressText() else { return nil }
        let digits = text.replacingOccurrences(of: ".", with: "")
        guard let s = digits.firstMatch(of: #/Schritt (\d+) von \d+/#), let step = Int(s.1),
              let m = digits.firstMatch(of: #/(\d+) von (\d+) /#), let done = Int(m.1), let total = Int(m.2) else { return nil }
        return (step, done, total)
    }

    /// Label and value of the card's progress element, from one snapshot.
    private func progressText() -> String? {
        guard let snapshot = try? app.descendants(matching: .any)["analysis.progress"].firstMatch.snapshot() else { return nil }
        return snapshot.label + " " + ((snapshot.value as? String) ?? "")
    }

    /// The counts after a run, as (analysed, total): "Alle 246 Fotos analysiert" from the start
    /// page's line, "239 von 246 Fotos analysiert" from the sheet "Analyse" (the line says the
    /// same then, the sheet also what could not be read). Nil while something runs or when they
    /// could not be read.
    private func analysedPhotos() -> (analysed: Int, total: Int)? {
        guard let counts = currentCounts(), !counts.readFailed else { return nil }
        return (counts.analyzed, counts.photos)
    }

    /// Every photo is analysed ("Alle 246 Fotos analysiert", on the line or in the sheet). An
    /// idle page with "239 von 246 Fotos analysiert" is work left that nothing does: never "goes
    /// on".
    private var everyPhotoAnalysed: Bool {
        guard let counts = analysedPhotos() else { return false }
        return counts.total > 0 && counts.analysed == counts.total
    }

    /// Every label inside `element`, read from one snapshot.
    private func allLabels(_ element: XCUIElement) -> String {
        guard let snapshot = try? element.snapshot() else { return "" }
        var labels: [String] = []
        func walk(_ s: XCUIElementSnapshot) {
            if !s.label.isEmpty && !labels.contains(s.label) { labels.append(s.label) }
            s.children.forEach(walk)
        }
        walk(snapshot)
        return labels.joined(separator: " | ")
    }

    // MARK: Count that never goes back

    private var seen: [(step: Int, done: Int, total: Int)] = []

    /// Prints the progress and fails when it went back since the last record.
    private func record(_ moment: String) {
        guard let count = analysisCount() else {
            print("UI_FACT analysis \(moment): no count (running \(analysisRunning))")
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

    /// The analysis goes on by itself, waiting until it does: its count moved at least `by`
    /// photos (or to a later step) from the first count read here, or it is done with every
    /// photo analysed. An idle card with photos left, no count at all, or a count that stands
    /// still is not "going on", so a run that stopped with work left fails (review of 5e01883).
    private func waitAnalysisMoves(_ what: String, timeout: TimeInterval, by: Int = 1, dismissing: Bool = false, each: () -> Void = {}) -> Bool {
        var from = analysisCount()
        return waitStable(what, timeout: timeout, stableChecks: 1) {
            each()
            if dismissing, app.alerts.firstMatch.exists { dismissNotices() }
            if analysisIdle { return everyPhotoAnalysed }
            guard let now = analysisCount() else { return false }
            guard let start = from else {
                from = now
                return false
            }
            return now.step > start.step || (now.step == start.step && now.done >= start.done + by)
        }
    }

    /// The analysis visibly goes on: within `timeout` its count moves past where it stood at
    /// the call (or it ends with every photo analysed), the count never goes back (`record`),
    /// and nothing waits for a tap. That such a run then ends with every photo is the pipeline's
    /// work, checked in the fast tests (`DeviceConditionRunTests`); waiting for the whole demo
    /// library here took 2 to 3 min per test (docs/TEST_PLAN.md, "UI-Tests: Dauer und
    /// Verlagerung"). The app's own part (it starts again by itself after the condition, after
    /// a relaunch, after the disk had space) is what this checks: the fast tests cover only the
    /// pipeline. `dismissing`: notices on the way are closed (the full disk of test06).
    @discardableResult
    private func expectAnalysisGoesOn(_ context: String, timeout: TimeInterval = 120, dismissing: Bool = false) -> Bool {
        record("\(context), before")
        let moved = waitAnalysisMoves("analysis goes on \(context)", timeout: timeout, dismissing: dismissing)
        record(context)
        print(moved ? "UI_STEP_OK analysis goes on \(context)" : "UI_STEP_MISSING analysis goes on \(context)")
        XCTAssertTrue(moved, "The analysis did not go on \(context)")
        XCTAssertFalse(app.buttons["Fortsetzen"].exists, "The analysis waits for a tap \(context)")
        return moved
    }

    /// The end of a condition test: the analysis still runs or every photo is analysed. An idle
    /// card with photos left ("180 von 246 Fotos analysiert") is a run that said "fertig" too
    /// early while the test watched it.
    /// Waits up to 15 s: a single read can fall just as the running card turns into the finished
    /// one and see neither (the flake that made expectEveryPhotoAnalysed wait, UI run 44091312348).
    private func expectRunningOrComplete(_ context: String) {
        _ = waitStable("running or complete \(context)", timeout: 15, stableChecks: 1) { analysisRunning || everyPhotoAnalysed }
        let running = analysisRunning
        let complete = !running && everyPhotoAnalysed
        print(running || complete ? "UI_STEP_OK analysis running or complete \(context)" : "UI_STEP_MISSING analysis running or complete \(context)")
        XCTAssertTrue(running || complete, "The analysis stopped with photos left \(context): \(analysedPhotos().map { "\($0.analysed) of \($0.total)" } ?? "no count readable")")
    }

    /// Waits until the image step (4) runs, where most of the time goes.
    @discardableResult
    private func waitForImageStep(_ what: String) -> Bool {
        let reached = waitStable(what, timeout: 300, stableChecks: 1) { (analysisCount()?.step ?? 0) >= 4 }
        XCTAssertTrue(reached, "The analysis did not reach the image step (\(what))")
        return reached
    }

    // MARK: Setup

    /// Each test may be the first on a fresh simulator: the onboarding counts as done, the
    /// demo library is created and analysed. Later tests on the same simulator find it ready.
    ///
    /// Ready means: the demo library is there (headline with at least 200 photos) and nothing
    /// runs. It does NOT mean every photo is analysed: tests 01, 02, 03, 06 and 09 now end
    /// while the analysis still runs, and a UI run does not resume it at launch, so the next
    /// test can find "180 von 246 Fotos analysiert". Every test after them starts its own run
    /// ("Analyse neu aufbauen") or waits for every photo itself (test11); a new test that needs
    /// a fully analysed library checks `everyPhotoAnalysed` after `prepare()`.
    ///
    /// `extra`: the test's own arguments of its next launch (`start(extra)`), nil when the test
    /// launches as it needs by itself. Once a `prepare` on this simulator found the library ready
    /// (`UITestOnboarding.preparedLibrary`, bundle C 27.11.), the test's own launch comes first
    /// and is only looked at (`preparedInOwnLaunch`): the overview, the demo library there and
    /// the same ready condition at rest at all three checks. Nothing is tapped or repaired in it,
    /// so a heat script, a full disk or unreadable photos are all still there for the test, and
    /// no repair ever runs under a test's switches. When anything is missing that launch is ended
    /// and everything goes as before: a launch without switches, the repair, then the test's.
    /// In the full UI run 45865545486 the wait held at its first check in all 9 tests after a
    /// group's first, and the second launch cost each of them 12-15 s (end, launch, first screen).
    /// Not for a switch that starts work at launch (the large library, a rebuilt database).
    ///
    /// The launch without switches is the analysed library's (`UITestOnboarding.analysedLibrary`,
    /// rebuild stage S4: fixed results for the demo library, seconds instead of minutes): every
    /// test that tests the analysis starts its own run in its own launch ("Analyse neu aufbauen"
    /// under a heat script, a slowed analysis) with Vision. `vision`: the stress test (test12)
    /// keeps the real analysis here too.
    private func prepare(then extra: [String]? = nil, vision: Bool = false) {
        let started = Date()
        if let extra, UITestOnboarding.preparedLibrary.reachedItsEnd {
            if preparedInOwnLaunch(extra) {
                print("UI_STEP_OK prepared")
                print("UI_FACT prepared in the test's own launch (at rest at every check), no second launch")
                print("UI_TIMING prepare \(Int(Date().timeIntervalSince(started))) s")
                return
            }
            print("UI_FACT prepare: the test's own launch was not ready at rest, prepared without its switches first")
        }
        start(vision ? [] : [UITestOnboarding.analysedLibrary])
        onboardIfNeeded()
        // "Beispiel-Mediathek anlegen" is tapped (once) when it shows in the first 3 s of the
        // wait below (its checks at about 0 and 2 s). It used to get a wait of its own of the
        // same 3 s before it, which a seeded library (every test after the group's first)
        // waited out: the button shows only on an empty library. Looked for only in those 3 s:
        // a query more in every check of the analysis would slow the app down.
        let demo = button("Beispiel-Mediathek anlegen")
        let demoUntil = Date().addingTimeInterval(3)
        var demoTapped = false
        // UI run 44144000817: test07 waited the full 900 s right after test05 and nothing said
        // what the start page showed. The state is now printed every 60 s and at the end, with
        // a screenshot when it never got ready.
        var lastState = Date.distantPast
        let ready = waitStable("demo library analysed", timeout: 900) {
            if !demoTapped, Date() < demoUntil, demo.exists, !anything("Beispielfotos werden angelegt").exists {
                demoTapped = true
                // Not while the first analysis still grows the page above the button (Z119); the
                // library may be seeded meanwhile, then there is nothing to tap.
                if UITestOnboarding.demoAtRest(app, demo, in: "prepare"), !anything("Beispielfotos werden angelegt").exists {
                    UITestOnboarding.clock("tap demo library")
                    demo.tap()
                }
                return false
            }
            let met = preparedLibraryReady
            if !met && Date().timeIntervalSince(lastState) >= 60 {
                lastState = Date()
                printPrepareState()
            }
            return met
        }
        if !ready {
            printPrepareState()
            shot("prepare-not-ready")
        }
        print(ready ? "UI_STEP_OK prepared" : "UI_STEP_MISSING prepared")
        XCTAssertTrue(ready, "The demo library was not created and analysed")
        if ready { UITestOnboarding.preparedLibrary.ends() }
        print("UI_TIMING prepare \(Int(Date().timeIntervalSince(started))) s")
        if let extra { start(extra) }
    }

    /// What `prepare` waits for: the demo library is there (at least 200 photos) and nothing runs.
    private var preparedLibraryReady: Bool {
        analysisIdle && !anything("Beispielfotos werden angelegt").exists && (analysedPhotos()?.total ?? 0) >= 200
    }

    /// The test's own launch (`extra`), only looked at: the overview shows (no welcome, no
    /// "Kein Zugriff"), no demo library is offered, and `preparedLibraryReady` holds at all three
    /// checks of the wait (a check that fails ends it after three checks, about 4 s, and counts as
    /// not ready). Nothing is tapped. False: `prepare` launches without switches and repairs there.
    /// (A demo library the fast start would still create cannot be missing while the marker is
    /// there; if it were, its seeding text fails the check and the launch without switches
    /// creates it.)
    private func preparedInOwnLaunch(_ extra: [String]) -> Bool {
        start(extra)
        let welcome = app.buttons["onboarding.letsGo"]
        _ = UITestWait.holds(timeout: 20) {
            welcome.exists || app.tabBars.firstMatch.exists || askAgain.exists || toSettings.exists
        }
        guard app.tabBars.firstMatch.exists, !welcome.exists, !askAgain.exists, !toSettings.exists else { return false }
        let demo = button("Beispiel-Mediathek anlegen")
        var unmet = false
        _ = waitStable("demo library analysed in the test's own launch", timeout: 30) {
            if !unmet, demo.exists || !preparedLibraryReady { unmet = true }
            // A failed check ends the wait (three checks in a row "done") instead of its time.
            return true
        }
        return !unmet
    }

    /// What `prepare` waits on, in one line: the start page's analysis line, "Pause",
    /// "Fortsetzen", the seeding text and the card's progress element.
    private func printPrepareState() {
        let label = (try? UITestScreens.Analysis.line(app).snapshot().label) ?? "none"
        print("UI_FACT prepare state: line '\(label)', Pause \(app.buttons["Pause"].exists), Fortsetzen \(app.buttons["Fortsetzen"].exists), seeding \(anything("Beispielfotos werden angelegt").exists), progress '\(progressText() ?? "none")'")
    }

    private enum PhotoChoice { case full, limited, deny }

    /// "Kein Zugriff auf deine Fotos" (plugin review W4): once the introduction is done, an app
    /// without photo access shows this screen instead of the introduction. "Weiter" when iOS
    /// will ask, "Einstellungen öffnen" when access was denied.
    private var askAgain: XCUIElement { app.buttons["access.continue"] }
    private var toSettings: XCUIElement { app.buttons["access.settings"] }

    /// The introduction (fresh install) or the "Kein Zugriff" screen (access taken away after
    /// it), if one of them shows; afterwards the app has full access. A denied access cannot be
    /// given back inside the app: the workflow gives it back from the Mac (`grantFromHost`).
    private func onboardIfNeeded(attempt: Int = 1) {
        let extra = launchExtra
        let welcome = app.buttons["onboarding.letsGo"]
        _ = waitStable("first screen", timeout: 20, stableChecks: 1) {
            welcome.exists || app.tabBars.firstMatch.exists || askAgain.exists || toSettings.exists
        }
        var asked = false
        if welcome.exists {
            if onboarding(.full) { return }
        } else if askAgain.exists {
            asked = grantOnNoAccessScreen(.full)
        }
        // In UI runs 43766407272 and 43795445305 iOS answered for the user after a reset (no
        // question, access denied), and every later test of the group ran without photos.
        if attempt < 3, !app.tabBars.firstMatch.exists, toSettings.waitUntilExists(timeout: 3) {
            print("UI_FACT photo access denied: given back from the Mac")
            grantFromHost(relaunchWith: extra)
            onboardIfNeeded(attempt: attempt + 1)
        } else if asked {
            // Opened once more, so the launch runs as with access (the fast start's demo
            // library, if missing), with the test's own arguments.
            launch(extra)
        }
    }

    /// Full photo access given back from outside: the simulator in CI shows no iOS question
    /// after a reset (the answer is "denied" at once), and "Einstellungen öffnen" lands on the
    /// Settings app's first page, not on Albumist's. The test asks with a log line; the
    /// workflow, which follows the log, grants the access with `simctl privacy` and the app is
    /// opened again. (Run in Xcode without the workflow, nobody answers and this returns false.)
    /// `relaunchWith`: the test's own launch arguments (nil: a fast start).
    @discardableResult
    private func grantFromHost(relaunchWith extra: [String]? = nil) -> Bool {
        // The Mac writes "granted" or "failed" into this file once its grant is done
        // (`write_host_answer` in ui_tests.py). A path with a space could not be named in the
        // line: then the bare request, and the wait below as before.
        let answer = NSTemporaryDirectory() + "uitest-host-answer-\(UUID().uuidString)"
        let answered = ProcessInfo.processInfo.environment["ALBUMIST_HOST_HELPER"] == "1"
            && !answer.contains(where: \.isWhitespace)
        print(answered ? "UI_HOST_GRANT_PHOTOS \(answer)" : "UI_HOST_GRANT_PHOTOS")
        defer { try? FileManager.default.removeItem(atPath: answer) }
        // A launch before the grant lands loses its new process to it: UI run 44355110562 (test
        // 09) launched 5 s after the request, the grant took 8 s and ended that launch
        // ("Application ... does not have a process ID", a failure no later attempt could undo).
        // So the first launch waits until the Mac says its grant is done. Without that answer
        // it waits until the grant has ended the app, up to the limit (two grant attempts of up
        // to 90 s each, ui_tests.py). That end never came: in 9 of 9 requests the app was still
        // running after 190 s (UI runs 44617747359, 44630953220, job 136352444126), about 9.5
        // minutes of test09 each run.
        if answered || app.state != .notRunning {
            let start = Date()
            // Not asserted: a grant that changes nothing ends nothing, and a failed grant is
            // answered "failed" (the launches below decide either way).
            _ = UITestWait.holds(timeout: 190, interval: 1) {
                (answered && FileManager.default.fileExists(atPath: answer)) || (!answered && app.state == .notRunning)
            }
            let reply = answered ? (try? String(contentsOfFile: answer, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) : nil
            print("UI_FACT app \(app.state == .notRunning ? "ended" : "still running") \(Int(Date().timeIntervalSince(start))) s after the grant request"
                  + (answered ? ", the Mac answered '\(reply ?? "nothing")'" : ""))
        }
        for attempt in 1...12 {
            // pacing: the gap between launch attempts; the grant's end of the app is awaited above
            sleep(5)
            if let extra { launch(extra) } else { start() }
            let shown = waitStable("first screen after the grant", timeout: 30, stableChecks: 1) {
                app.tabBars.firstMatch.exists || askAgain.exists || toSettings.exists || button("Los geht").exists
            }
            // Given back only when the app shows a screen with access (UI run 44022880773 counted
            // a launch that showed none of these screens as given back, and the test then
            // waited for an overview that did not come).
            if shown, !askAgain.exists, !toSettings.exists {
                print("UI_STEP_OK photo access given back from the Mac")
                return true
            }
            if !shown { shot("x-no-screen-after-grant-\(attempt)") }
        }
        print("UI_STEP_MISSING photo access given back from the Mac")
        XCTFail("No screen with photo access after the grant from the Mac")
        return false
    }

    /// "Weiter" on the "Kein Zugriff" screen, then the iOS question answered with `choice`.
    /// Returns false when the screen or the question did not show.
    @discardableResult
    private func grantOnNoAccessScreen(_ choice: PhotoChoice) -> Bool {
        guard tap(askAgain, "no photo access: continue", timeout: 20) else { return false }
        return answerPhotoQuestion(choice)
    }

    /// Walks through the onboarding (the welcome, then the access page: decision 1A of 17.11.,
    /// no areas page) and answers the system's photo question with `choice`. Returns true when
    /// the main screen was reached.
    @discardableResult
    private func onboarding(_ choice: PhotoChoice) -> Bool {
        guard tap(app.buttons["onboarding.letsGo"], "welcome") else { return false }
        // The access step is pushed; its own button follows below (or not, when access was
        // given before).
        _ = UITestWait.holds(timeout: 10) { app.staticTexts["Zugriff auf deine Fotos"].exists }
        // "Weiter" before the iOS question (plugin review K5; it said "Zugriff erlauben" before).
        var answered = false
        // When a tap on "Analyse starten" makes sense: at once where the photos could be read before.
        var startsByHand = Date()
        if askAgain.waitUntilExists(timeout: 5) {
            askAgain.tap()
            answered = answerPhotoQuestion(choice)
            // After "Weiter" the app goes on by itself; for a moment its button says "Analyse starten" and goes under the
            // finger (full run 52313033906, `UITestOnboarding.passAccessPage`): tapped only when it still waits after 15 s.
            startsByHand = Date().addingTimeInterval(15)
        }
        guard choice != .deny else { return false }
        // With access the analysis starts at once and the tabs follow (decision 2A); "Analyse
        // starten" (`onboarding.start`) only when the photos could be read before. Checked every
        // second (a button tapped twice within the push adds no step).
        let startButton = app.buttons["onboarding.start"]
        var deniedWithoutQuestion = false
        _ = UITestWait.holds(timeout: 30, interval: 1) {
            if app.tabBars.firstMatch.exists { return true }
            // iOS answered "denied" without asking (CI after an access reset, also one left
            // by an earlier test): the caller gives the access back from the Mac and walks
            // the onboarding again (`onboardIfNeeded`), instead of failing on a missing
            // "Analyse starten" (test 10 in UI run 44108052342). After a question this test
            // answered, the screen is the app's doing and stays a failure below.
            if !answered, toSettings.exists {
                deniedWithoutQuestion = true
                return true
            }
            if Date() >= startsByHand, startButton.exists, startButton.isHittable { startButton.tap() }
            return false
        }
        if deniedWithoutQuestion {
            print("UI_FACT onboarding: photo access denied without a question")
            return false
        }
        guard app.tabBars.firstMatch.exists else {
            // The limited picker could not be driven: the caller falls back to the switch.
            print("UI_STEP_MISSING onboarding reached the main screen (\(choice))")
            return false
        }
        // No notification question here since 3B: iOS asks only after "Bescheid sagen, wenn
        // fertig" on the analysis card.
        print("UI_STEP_OK onboarding reached the main screen (\(choice))")
        return true
    }

    /// The button that gives `choice` in the system's photo question (in the simulator's own
    /// language).
    private func photoAnswer(_ choice: PhotoChoice) -> NSPredicate {
        switch choice {
        case .full:
            return NSPredicate(format: "label CONTAINS[c] 'full access' OR label CONTAINS[c] 'all photos' OR label CONTAINS[c] 'alle Fotos' OR label CONTAINS[c] 'vollen Zugriff' OR label CONTAINS[c] 'Vollzugriff'")
        case .limited:
            return NSPredicate(format: "label CONTAINS[c] 'limit' OR label CONTAINS[c] 'beschränken' OR label CONTAINS[c] 'select photos' OR label CONTAINS[c] 'Fotos auswählen'")
        case .deny:
            return NSPredicate(format: "label IN %@", ["Don’t Allow", "Don't Allow", "Nicht erlauben"])
        }
    }

    private var photoQuestionAnswered = false

    /// Called by the interruption monitor with the alert iOS shows.
    private func answer(_ alert: XCUIElement, _ choice: PhotoChoice) -> Bool {
        print("UI_FACT photo question: \(allLabels(alert))")
        let answer = alert.buttons.matching(photoAnswer(choice)).firstMatch
        guard answer.exists else { return false }
        answer.tap()
        photoQuestionAnswered = true
        return true
    }

    /// The system's photo question.
    @discardableResult
    private func answerPhotoQuestion(_ choice: PhotoChoice, timeout: TimeInterval = 25) -> Bool {
        let predicate = photoAnswer(choice)
        // In UI run 43763236960 the question was not found among Springboard's buttons, and
        // XCTest's own handler then answered it with "Don't Allow" at the next wait. A monitor
        // sees the alert wherever iOS shows it; a tap on the status bar (scrolls to the top,
        // nothing else) is the interaction that lets XCTest call it.
        photoQuestionAnswered = false
        let monitor = addUIInterruptionMonitor(withDescription: "photo question") { alert in
            MainActor.assumeIsolated { self.answer(alert, choice) }
        }
        defer { removeUIInterruptionMonitor(monitor) }
        var grantedBefore = false
        var deniedWithoutQuestion = false
        _ = UITestWait.holds(timeout: timeout) {
            if photoQuestionAnswered { return true }
            if let answer = [springboard.buttons.matching(predicate).firstMatch, app.alerts.buttons.matching(predicate).firstMatch].first(where: { $0.exists }) {
                shot("photo-question-\(choice)")
                answer.tap()
                photoQuestionAnswered = true
                return true
            }
            if choice == .full && button("Analyse starten").exists { // granted before
                grantedBefore = true
                return true
            }
            // "Einstellungen öffnen": the app has iOS's answer already, "denied", so no question
            // comes any more (the CI simulator after an access reset). Waiting out the 25 s for it
            // cost test09 about 20 s at each such step; the result is the same as after them.
            if toSettings.exists {
                deniedWithoutQuestion = true
                return true
            }
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.01)).tap()
            return false
        }
        if grantedBefore && !photoQuestionAnswered { return false }
        if deniedWithoutQuestion && !photoQuestionAnswered { print("UI_FACT photo question: access denied without a question") }
        guard photoQuestionAnswered else {
            print("UI_STEP_MISSING photo question (\(choice))")
            print("UI_FACT springboard shows: \(allLabels(springboard).prefix(400))")
            shot("x-no-photo-question")
            return false
        }
        print("UI_STEP_OK photo question answered (\(choice))")
        if choice == .limited { finishLimitedPicker() }
        return true
    }

    /// After "Limit Access" iOS shows its picker; it is closed as it is (limited to what was
    /// picked, possibly nothing).
    private func finishLimitedPicker() {
        let done = NSPredicate(format: "label IN %@", ["Done", "Fertig", "Continue", "Fortfahren"])
        let closed = UITestWait.holds(timeout: 15) {
            for source in [app, springboard] {
                if let close = source.buttons.matching(done).allElementsBoundByIndex.last(where: { $0.exists && $0.isHittable }) {
                    shot("limited-picker")
                    print("UI_FACT limited picker closed with '\(close.label)'")
                    close.tap()
                    return true
                }
            }
            return false
        }
        if closed { return }
        shot("x-limited-picker")
        print("UI_STEP_MISSING limited picker closed")
    }

    /// iOS asks before an app deletes albums. Returns true when it asked and was answered;
    /// stops waiting once `done` holds.
    private func answerDeleteQuestion(allow: Bool, timeout: TimeInterval, done: () -> Bool = { false }) -> Bool {
        let labels = allow ? ["Delete", "Löschen"] : ["Don’t Allow", "Don't Allow", "Nicht erlauben", "Cancel", "Abbrechen"]
        var answered = false
        // Ends at the answer or once `done` holds; the caller decides what a missing question means.
        _ = UITestWait.holds(timeout: timeout) {
            for alert in [springboard.alerts.firstMatch, app.alerts.firstMatch] where alert.exists {
                let answer = alert.buttons.matching(NSPredicate(format: "label IN %@", labels)).firstMatch
                guard answer.exists else { continue }
                shot(allow ? "delete-question" : "delete-question-deny")
                print("UI_FACT delete question: \(allLabels(alert))")
                answer.tap()
                print("UI_STEP_OK delete question answered (\(allow ? "delete" : "don't allow"))")
                answered = true
                return true
            }
            return done()
        }
        return answered
    }

    /// Answers the dialog that asks `question` with its button `label`: first the question itself, then the button, looked for at
    /// least once after it. The button that opens the dialog has the same label and stays behind it; it is disabled while the app
    /// checks whether iOS will ask (up to 3 s, review of P3-07); tapped then, the dialog that opens after it was never confirmed.
    /// Question and button had 8 s together until 23.12.2026: at a Mac load of 431 to 542 the app drew the question for 8.8 s and
    /// the test gave up in front of it (run 51367907259, Z492). A question later than those 8 s is counted (`UI_FLAKY_RETRY`).
    private func confirm(_ question: String, with label: String, _ step: String) -> Bool {
        let since = Date()
        let asked = app.staticTexts[question].waitUntilExists(timeout: 30)
        let took = Date().timeIntervalSince(since)
        print("UI_TIMING \(step), the question \(String(format: "%.1f", took)) s (\(asked ? "shown" : "not shown"))")
        if asked, took >= 8 {
            print("UI_FLAKY_RETRY \(UITestWait.testID(self)) \(step): the question came only \(Int(took)) s after the tap, waited for")
        }
        let tapped = asked && UITestWait.holds(timeout: 8) {
            let candidates = app.buttons.matching(NSPredicate(format: "label == %@", label)).allElementsBoundByIndex
            guard let hit = candidates.last(where: { $0.exists && $0.isEnabled && $0.isHittable }) else { return false }
            hit.tap()
            return true
        }
        if tapped {
            print("UI_STEP_OK \(step)")
            return true
        }
        print("UI_STEP_MISSING \(step)")
        shot("x-missing-" + step.replacingOccurrences(of: " ", with: "-"))
        XCTFail("Missing: \(step)")
        return false
    }

    /// Closes the app's notices ("Hinweis") and returns their texts.
    @discardableResult
    private func dismissNotices() -> [String] {
        var texts: [String] = []
        for _ in 0..<6 {
            let alert = app.alerts.firstMatch
            guard alert.waitUntilExists(timeout: 1) else { break }
            let text = allLabels(alert)
            print("UI_FACT notice: \(text)")
            texts.append(text)
            let ok = alert.buttons["OK"]
            let tapped = Date()
            if ok.exists { ok.tap() } else if alert.buttons.firstMatch.exists { alert.buttons.firstMatch.tap() }
            // That notice has gone (a next one shows after it; the loop looks for it). Not
            // asserted: a notice still there is read and closed once more. At least the old
            // second, so a notice that follows later still falls in the loop's look (review).
            _ = UITestWait.holds(timeout: 3) { !alert.exists }
            UITestWait.atLeast(1, since: tapped)
        }
        return texts
    }

    /// "Analyse neu aufbauen" in the settings: a full run from scratch.
    @discardableResult
    private func rebuildAnalysis() -> Bool {
        // Right after a launch the app may not run yet: in UI run 44397301774 (test06) the
        // process started 15 s after the launch and its code 15 s later still (load after the
        // boot), and the 20 s for the tap ran out on the launch screen. Wait for the tab bar
        // first, as long as a slow Mac needs, and say how long it took.
        // The process state needs no look at the screen; a look before the app's accessibility
        // server is up failed test01 in UI run 45552393361 (kAXErrorServerNotFound, load over 300).
        let settings = app.buttons["Einstellungen"]
        let asked = Date()
        let front = app.wait(for: .runningForeground, timeout: 180)
        print("UI_TIMING app in the foreground for rebuild \(Int(Date().timeIntervalSince(asked))) s (\(front ? "yes" : "no"))")
        let ready = waitStable("app ready for rebuild", timeout: 180, stableChecks: 1) {
            UITestWait.lookAfterLaunch("for the rebuild", in: self) { app.tabBars.firstMatch.exists || settings.exists }
        }
        print("UI_TIMING app ready for rebuild \(Int(Date().timeIntervalSince(asked))) s (\(ready ? "ready" : "not ready"))")
        guard tap(settings, "settings for rebuild", timeout: 20) else { return false }
        let list = app.collectionViews.firstMatch
        let rebuild = app.buttons["Analyse neu aufbauen"]
        var swipes = 0
        while !(rebuild.exists && rebuild.isHittable) && swipes < 12 { (list.exists ? list : app).swipeUp(); swipes += 1 }
        let confirmRebuild = app.buttons["Neu aufbauen"]
        guard tap(rebuild, "rebuild analysis"), tap(confirmRebuild, "confirm rebuild") else { return false }
        // The dialog has closed, so "Fertig" of the settings is not behind it. Not asserted: the
        // analysis checks after this say whether the rebuild started.
        _ = UITestWait.holds(timeout: 5) { !confirmRebuild.exists }
        if app.buttons["Fertig"].exists { app.buttons["Fertig"].tap() }
        return true
    }

    /// The photos of the tab "Unsortiert" (each one is a button named with its date).
    private var libraryPhotos: XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "label MATCHES %@", ".*20[0-9][0-9].*"))
    }

    /// Two photos from the tab "Unsortiert" into a new album: opens the plan for it ("Anlegen").
    private func openManualPlan(_ title: String) -> Bool {
        guard tap(tabButton("Unsortiert"), "unsorted photos for \(title)") else { return false }
        // The first pass over the library comes before the photos (`library.preparing`): up to
        // the two seconds the fixed pause gave it, then the five below, as before.
        _ = UITestWait.holds(timeout: 2) { libraryPhotos.firstMatch.exists }
        if !libraryPhotos.firstMatch.waitUntilExists(timeout: 5) {
            // Everything sorted: the uncertain photos (the tab has no "Alle" since wave 1).
            UITestScreens.Unsorted.show(app, "uncertain", named: "Unsicher", "uncertain photos for \(title)")
            // Not asserted: the count below is.
            _ = UITestWait.holds(timeout: 5) { libraryPhotos.firstMatch.exists }
        }
        guard tap(app.buttons["Auswählen"], "select photos for \(title)") else { return false }
        // Selecting: "Auswählen" turns into "Abbrechen" and the tab bar goes. The photos are the
        // ones counted below.
        _ = UITestWait.holds(timeout: 5) { app.buttons["Abbrechen"].exists && libraryPhotos.count >= 2 }
        guard libraryPhotos.count >= 2 else {
            print("UI_STEP_MISSING two photos for \(title)")
            XCTFail("The library shows fewer than two photos")
            return false
        }
        libraryPhotos.element(boundBy: 0).tap()
        libraryPhotos.element(boundBy: 1).tap()
        guard tap(button("Zu Album hinzufügen"), "add to album for \(title)") else { return false }
        var field = app.textFields["Name des neuen Albums"]
        if !field.waitUntilExists(timeout: 5) { field = app.textFields.firstMatch }
        guard tap(field, "name for \(title)") else { return false }
        UITestWait.keyboard(for: field)
        field.typeText(title)
        guard tap(UITestScreens.Unsorted.createAlbum(app), "create \(title)") else { return false }
        let plan = app.navigationBars["Vorschau"].waitUntilExists(timeout: 20)
        print(plan ? "UI_STEP_OK plan for \(title)" : "UI_STEP_MISSING plan for \(title)")
        XCTAssertTrue(plan, "Adding photos to a new album did not open its plan")
        return plan
    }

    /// Applies a new album of two photos and waits for the result card.
    private func applyManualPlan(_ title: String) -> Bool {
        guard openManualPlan(title), tap(app.buttons["plan.apply"], "apply \(title)", timeout: 30) else { return false }
        let done = app.buttons["result.receipt"].waitUntilExists(timeout: 180)
        print(done ? "UI_STEP_OK \(title) applied" : "UI_STEP_MISSING \(title) applied")
        XCTAssertTrue(done, "The plan for \(title) did not finish")
        return done
    }

    /// Starts a plan made slow on purpose (`-AlbumistUITestSlowPlan`: the first change goes
    /// through at once, every later one waits 30 s), ends the app while it runs and opens it
    /// again. Returns the album's title when the interruption card came (and asserts that the
    /// plan was really half done, "Erledigt: 1 von 2 Schritten"), nil otherwise.
    ///
    /// UI run 44202318875 (this test, "No interruption card"): 70 s passed between the tap on
    /// "Jetzt umsetzen" and the end of the app on a slow simulator (a query over every element
    /// while the sorting show played, then the end), the plan's second change was through
    /// after its 30 s, and the plan was done. Its line "running when the app was closed: false"
    /// read the running card's title, which the sorting show covers, so it said nothing. Now:
    /// - between the tap and the end only two queries by identifier: the preview's button is
    ///   gone (the plan started) and no result is shown (it is not done); that is asserted;
    /// - the first change gets 5 s from the start of the plan (it goes through at once), and after the
    ///   relaunch the card must say that some but not all steps are done, so "Rest anlegen"
    ///   and "Alles rückgängig machen" run on a real half-done plan;
    /// - when the plan was over anyway (its result showed, or no card came after an end later
    ///   than 25 s), one more album is tried once and a `UI_FLAKY_RETRY` line says so. That
    ///   retry hides a flake and stays only until the switch holds every later change until the
    ///   app is ended (owner's decision, docs/IMPROVEMENTS.md "Wackelige Tests"). A plan that
    ///   did not start, or a card missing after an early end, still fails at once.
    /// `launched`: the first attempt finds the app running with the slow plan already
    /// (`prepare(then:)`); the plan's count of changes starts with its first plan either way.
    private func interruptManualPlan(_ title: String, launched: Bool = false) -> String? {
        for attempt in 1...2 {
            let name = attempt == 1 ? title : "\(title) Zwei"
            if attempt > 1 || !launched { start(["-AlbumistUITestSlowPlan"]) }
            let apply = app.buttons["plan.apply"]
            guard openManualPlan(name), apply.waitUntilExists(timeout: 30) else { return nil }
            let tapped = Date()
            guard tap(apply, "start \(name)", timeout: 5) else { return nil }
            let started = waitGone(apply, timeout: 10)
            let left = Date()
            guard started else {
                print("UI_STEP_MISSING \(name) started")
                shot("x-plan-not-started-\(name.replacingOccurrences(of: " ", with: "-"))")
                XCTFail("The plan for \(name) did not start: \"Jetzt anlegen\" (plan.apply) is still there 10 s after the tap")
                return nil
            }
            // The first change (the album) goes through at once; the next waits 30 s. Counted
            // from the moment the preview left (the plan started), not from the tap: a slow tap
            // while the sorting show starts would leave "Erledigt: 0 von N" (review of a26e8bc).
            let waited = Date().timeIntervalSince(left)
            // pacing: the plan's first 5 s (the test's design); its start is checked above
            if waited < 5 { usleep(UInt32((5 - waited) * 1_000_000)) }
            let finished = app.buttons["result.receipt"].exists
            UITestAppEnd.end(app, "during \(name)")
            let closedAfter = Int(Date().timeIntervalSince(tapped))
            print("UI_FACT \(name) running when the app was closed: \(!finished) (preview left, result shown \(finished)), closed \(closedAfter) s after the tap")
            // pacing: kept, a gap after the process has ended (awaited in UITestAppEnd.end)
            // before the next launch; no element shows what iOS still does with the ended app.
            sleep(2)
            start()
            let card = anything("wurde unterbrochen").waitUntilExists(timeout: 30)
            if card {
                print("UI_STEP_OK interruption card for \(name)")
                // The card's step count ("Erledigt: 1 von 2 Schritten"), read below and asserted.
                _ = UITestWait.holds(timeout: 5) { interruptedSteps() != nil }
                shot("interrupted-\(name.replacingOccurrences(of: " ", with: "-"))")
                let steps = interruptedSteps()
                let halfDone = steps.map { $0.done > 0 && $0.done < $0.total } ?? false
                print("UI_FACT \(name) interrupted with \(steps.map { "\($0.done) of \($0.total)" } ?? "no count readable") steps done")
                print(halfDone ? "UI_STEP_OK \(name) half done" : "UI_STEP_MISSING \(name) half done")
                XCTAssertTrue(halfDone, "The plan for \(name) was not half done when the app was closed: \(steps.map { "\($0.done) of \($0.total)" } ?? "no count readable") steps")
                return name
            }
            let late = finished || closedAfter >= 25
            print("UI_STEP_MISSING interruption card for \(name) (closed \(closedAfter) s after the tap)")
            shot("x-no-interruption-card-\(name.replacingOccurrences(of: " ", with: "-"))")
            if attempt == 1 && late {
                print("UI_FLAKY_RETRY DeviceConditionUITests.test07_InterruptedPlanContinueAndUndo slow plan for \(name) was done before the app was closed (\(closedAfter) s after the tap), retried with a second album")
                continue
            }
            XCTFail("No interruption card: the plan for \(name) finished before the app was closed (\(closedAfter) s after the tap)")
            return nil
        }
        return nil
    }

    /// "Erledigt: 1 von 2 Schritten" on the interruption card, as (done, total).
    private func interruptedSteps() -> (done: Int, total: Int)? {
        let line = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Erledigt:")).firstMatch
        guard let label = try? line.snapshot().label,
              let m = label.replacingOccurrences(of: ".", with: "").firstMatch(of: #/Erledigt: (\d+) von (\d+)/#),
              let done = Int(m.1), let total = Int(m.2) else { return nil }
        return (done, total)
    }

    /// The album is listed in the albums tab: its tile on the shelf "Von Albumist", behind its
    /// "Alle N" or under "Deine Alben" (`UITestScreens.Albums.find`; design 5C).
    private func albumExists(_ title: String) -> Bool {
        lookAtAlbum(title, "albums tab for \(title)") != nil
    }

    /// How many photos the album's tile in the albums tab names (its body: "Testalbum Vollendet,
    /// 2 Fotos"), nil when the tile is not there.
    private func albumPhotoCount(_ title: String) -> Int? {
        let label = lookAtAlbum(title, "albums tab for the photos of \(title)")?.label ?? ""
        print("UI_FACT album row \(title): \(label)")
        guard let count = label.firstMatch(of: #/([0-9][0-9.]*) Fotos?/#)?.1 else { return nil }
        return Int(count.replacingOccurrences(of: ".", with: ""))
    }

    /// How many tiles of the albums tab show the album, where it stands (each tile's body:
    /// "Testalbum Vollendet, 2 Fotos"; a merge suggestion naming it reads differently).
    private func albumRowCount(_ title: String) -> Int {
        lookAtAlbum(title, "albums tab for the rows of \(title)")?.count ?? 0
    }

    /// The album in the tab "Alben" (`UITestScreens.Albums.find`), then back on the start page;
    /// a screenshot when it is nowhere.
    private func lookAtAlbum(_ title: String, _ what: String) -> UITestScreens.AlbumFound? {
        guard tap(tabButton("Alben"), what) else { return nil }
        // pacing: kept, the albums tab lists the app's inventory, which Photos' change note
        // brings up to date after a plan or an undo; no element says it is current, and test07
        // asserts that an album taken back is gone (a wait for the tile would stop at a stale one).
        sleep(2)
        let found = UITestScreens.Albums.find(app, titled: title)
        if found == nil { shot("x-album-not-found-\(title.replacingOccurrences(of: " ", with: "-"))") }
        print("UI_FACT album \(title) exists: \(found != nil)")
        // Out of "Alle N" again, so the next look starts on the tab itself.
        if found?.place == "Alle N", !app.buttons["albums.managed"].exists {
            UITestScreens.back(app)
            _ = UITestWait.holds(timeout: 10) { app.buttons["albums.managed"].exists }
        }
        tap(tabButton(UITestScreens.StartPage.title), "start page after albums")
        return found
    }

    // MARK: 1, 2, 4, 6 moved to faster tests (rebuild stage S6)

    // test01 (heat), test02 (battery, Low Power Mode), test04 (unreadable, iCloud only, offline)
    // and test06 (full disk) ran here until 29.11.2026. What they asserted is checked without a
    // simulator now (plan of 26.11.2026 section 4; docs/TEST_PLAN.md, "UI-Tests: Dauer und
    // Verlagerung"): on Linux DeviceConditionCardTests, DeviceConditionCardWordsTests,
    // DeviceConditionRunTests, UnreadableOfflineRunTests, UnreadableOfflineWordsTests and
    // DiskFullPlanTests; in AlbumistTests AppModelDeviceConditionTests and StorageFullMessageTests.
    // The switches they used stay in the app: `-AlbumistUITestICloudOnly` and
    // `-AlbumistUITestOffline` for test12, `-AlbumistUITestPace`, `-AlbumistUITestUnreadable` and
    // `-AlbumistUITestDiskFull` for runs by hand on a simulator or an iPhone.

    // MARK: 3 Background time over, app ended

    /// The worst case of background time: iOS ends the run while the app is away. Coming back
    /// goes on without a tap. Then the app is ended during the analysis (A4) and started again:
    /// it goes on by itself and its count never goes down (that every photo ends up analysed:
    /// DeviceConditionRunTests, a fast test).
    func test03_BackgroundExpiryAndRelaunchContinue() {
        continueAfterFailure = true
        prepare(then: ["-AlbumistUITestSlowAnalysis", "-AlbumistUITestExpireInBackground"])
        seen = []
        guard rebuildAnalysis(), waitForImageStep("image step before leaving") else { return }
        record("before leaving")
        sendToBackground("for the background time to run out", atLeast: 6) // the run ends there: iOS took the time away
        UITestWait.toForeground(app, "after the background time ran out", in: self)
        var caughtUp = false
        let goesOn = waitStable("analysis goes on after the background time ran out", timeout: 40, stableChecks: 2) {
            if anything("Gleich wieder bei Schritt").exists || anything("macht da weiter").exists { caughtUp = true }
            return analysisRunning || analysisIdle
        }
        print("UI_FACT restart after expiry seen on screen: \(caughtUp)")
        XCTAssertTrue(goesOn, "After the background time ran out the analysis neither runs nor is done")
        XCTAssertFalse(app.buttons["Fortsetzen"].exists, "After the background time ran out the analysis waits for a tap")
        shot("05-after-expiry")
        _ = waitStable("count after expiry", timeout: 60, stableChecks: 1) { analysisCount() != nil || analysisIdle }
        record("after expiry")

        // A4: the app is ended during the analysis and opened again.
        if analysisIdle {
            guard rebuildAnalysis(), waitForImageStep("image step before ending the app") else { return }
            seen = []
        }
        record("before ending the app")
        UITestAppEnd.end(app, "during the analysis")
        // pacing: kept, a gap after the process has ended (awaited in UITestAppEnd.end) before
        // the next launch; no element shows what iOS still does with the ended app.
        sleep(2)
        start(["-AlbumistUITestSlowAnalysis", "-AlbumistUITestLaunchAnalysis"])
        // The app's own start first, a finding of its own (`loadedAfterRelaunch`).
        guard loadedAfterRelaunch() else { return }
        let restarted = waitStable("analysis runs by itself after relaunch", timeout: 60, stableChecks: 1) { analysisRunning || analysisIdle }
        XCTAssertTrue(restarted, "After the app was opened again the analysis did not go on")
        XCTAssertFalse(app.buttons["Fortsetzen"].exists, "After the app was opened again the analysis waits for a tap")
        shot("06-after-relaunch")
        _ = waitStable("count after relaunch", timeout: 120, stableChecks: 1) { analysisCount() != nil || analysisIdle }
        record("after relaunch")
        // It goes on from there and its count never goes back: it moves, then two more
        // readings while it runs. That it ends with every photo, none looked at twice, is
        // DeviceConditionRunTests.backgroundTimeOverThenRelaunchEndsWithEveryPhoto.
        expectAnalysisGoesOn("after the relaunch")
        for _ in 0..<2 where !analysisIdle {
            // pacing: two readings 6 s apart while the analysis runs
            sleep(6)
            record("after relaunch, running")
        }
        shot("07-running-after-relaunch")
        expectRunningOrComplete("at the end, after the relaunch")
    }

    // MARK: 5 Undo when Photos does not delete

    /// Undo asks iOS before albums are deleted. The real question is answered with "Nicht
    /// erlauben" (C4): the receipt says what is left and why, and "Rest rückgängig machen"
    /// takes back everything. Only when iOS does not ask (some simulator runs) the same path
    /// runs once more with the switch that plays the declined question, so the partial receipt
    /// and "Rest rückgängig machen" are walked in every run.
    /// The two failures of the first iPhone as such (declined, and Photos reporting success
    /// while deleting nothing) each walked this same path with only another sentence; they are
    /// fast tests now: PlanningExecutionTests.undoThatPhotosDidNotCarryOutSaysWhyAndCanBeRepeated
    /// (both faults: the reason, nothing counted as removed, the second attempt takes back
    /// everything) and AlbumistTests StepProblemTextTests (the sentence the receipt shows for each).
    func test05_UndoWhenDeletionIsDeclinedOrIgnored() {
        continueAfterFailure = true
        // The first undo launches as `prepare` does (no switch): it runs in prepare's launch.
        prepare(then: [])
        let asked = undo(fault: nil, title: "Testalbum Frage", reason: "Löschen in der Frage von iOS nicht erlaubt", launched: true)
        if !asked {
            undo(fault: "declined", title: "Testalbum Abgelehnt", reason: "Löschen in der Frage von iOS nicht erlaubt")
        }
    }

    /// One album made and undone with the deletion declined or not carried out. False only when
    /// the real question was meant (`fault` nil) and iOS did not ask: then nothing was left over
    /// and the partial receipt was not seen.
    /// `launched`: the app runs with the arguments already (`prepare(then:)`).
    @discardableResult
    private func undo(fault: String?, title: String, reason: String, launched: Bool = false) -> Bool {
        if !launched { start(fault.map { ["-AlbumistUITestDeletionFault", $0] } ?? []) }
        guard applyManualPlan(title), tap(app.buttons["result.receipt"], "receipt of \(title)") else { return true }
        let undo = app.buttons["receipt.undo"]
        // The receipt loads after the screen opens (an empty list until then): its share button
        // comes with the loaded receipt, the undo button at its end. Not asserted: the tap on
        // the undo button below is.
        _ = UITestWait.holds(timeout: 20) { app.buttons["Liste teilen"].exists || undo.exists }
        var swipes = 0
        // Up to 10: the receipt's album rows are taller since design wave 3 (DS-15 covers).
        while !(undo.exists && undo.isHittable) && swipes < 10 { app.swipeUp(); swipes += 1 }
        // Taken back at the tap: only iOS asks (E30-118).
        guard tap(undo, "undo \(title)") else { return true }
        let partial = anything("Nicht alles ließ sich rückgängig machen")
        let removed = anything("Entfernte Alben und Ordner")
        if fault == nil {
            let asked = answerDeleteQuestion(allow: false, timeout: 30) { partial.exists || removed.exists }
            guard asked else {
                // Some simulator runs never ask (run 43739129373); the switch then plays it.
                print("UI_FACT iOS did not ask before deleting \(title); real \"Nicht erlauben\" not tapped in this run, the switch plays it")
                let complete = removed.waitUntilExists(timeout: 60)
                XCTAssertTrue(complete, "Undo of \(title) did not finish")
                return false
            }
        }
        let leftOver = partial.waitUntilExists(timeout: 60)
        app.swipeUp()
        // The receipt has stopped scrolling before the screenshot (fails only if it still moves).
        UITestWait.screenAtRest(app, "partial receipt of \(title) at rest")
        shot("undo-partial-\(fault ?? "real")")
        print(leftOver ? "UI_STEP_OK partial undo shown (\(fault ?? "real question"))" : "UI_STEP_MISSING partial undo shown (\(fault ?? "real question"))")
        XCTAssertTrue(leftOver, "The receipt does not say that not everything was taken back (\(fault ?? "real question"))")
        let because = anything(reason)
        let shownReason = (try? because.snapshot().label) ?? "none"
        print("UI_FACT reason shown: \(shownReason)")
        XCTAssertTrue(because.exists, "The receipt does not say why (\(reason))")
        let rest = app.buttons["receipt.undoRest"]
        swipes = 0
        while !(rest.exists && rest.isHittable) && swipes < 4 { app.swipeUp(); swipes += 1 }
        guard tap(rest, "undo the rest of \(title)") else { return true }
        let asked = answerDeleteQuestion(allow: true, timeout: 30) { removed.exists && !partial.exists }
        print("UI_FACT second attempt asked by iOS: \(asked)")
        let complete = waitStable("rest of \(title) taken back", timeout: 60, stableChecks: 2) { removed.exists && !partial.exists }
        app.swipeUp()
        UITestWait.screenAtRest(app, "complete receipt of \(title) at rest")
        shot("undo-complete-\(fault ?? "real")")
        print(complete ? "UI_STEP_OK second attempt took back everything (\(fault ?? "real question"))" : "UI_STEP_MISSING second attempt took back everything (\(fault ?? "real question"))")
        XCTAssertTrue(complete, "The second attempt did not take back everything (\(fault ?? "real question"))")
        return true
    }

    // MARK: 7–8 Interrupted plan, removing an album

    /// A5: the app is closed while a plan runs (made slow, so it always lands half way). Both
    /// ways out: "Rest anlegen" finishes the album, "Alles rückgängig machen" takes back what was done.
    /// The slow plan stops before its add request reaches Photos, so "Rest anlegen" has to fill
    /// the album the plan made (UI run 43949880264 left "Testalbum Vollendet" with 0 photos).
    func test07_InterruptedPlanContinueAndUndo() {
        continueAfterFailure = true
        prepare(then: ["-AlbumistUITestSlowPlan"])
        let card = anything("wurde unterbrochen")
        // Album titles stay clear of the words the tap-through sweep never taps ("Fortsetzen",
        // "Entfernen", …, AlbumistFlowUITests.sweepSkip; UI run 43930271358: "The sweep reached
        // no screen from Alben", both album rows were skipped by their titles). Since 20.11.
        // this test runs in the group device-flows, not on the sweep's simulator; the sweep
        // makes its own album (AlbumistFlowUITests.ensureAlbumForSweep).
        if let continued = interruptManualPlan("Testalbum Vollendet", launched: true), tap(app.buttons["Rest anlegen"], "continue interrupted plan") {
            let done = waitGone(card, timeout: 120)
            print(done ? "UI_STEP_OK interrupted plan continued" : "UI_STEP_MISSING interrupted plan continued")
            XCTAssertTrue(done, "\"Rest anlegen\" did not finish the interrupted plan")
            // Nothing left over: no "Das hat nicht geklappt" (it would name an unfinished step).
            let leftOver = anything("nicht geklappt").waitUntilExists(timeout: 3)
            print("UI_FACT \"Rest anlegen\" left something undone: \(leftOver)")
            XCTAssertFalse(leftOver, "\"Rest anlegen\" reported something left undone")
            dismissNotices()
            let photos = albumPhotoCount(continued)
            XCTAssertNotNil(photos, "After \"Rest anlegen\" the album is missing")
            XCTAssertEqual(photos, 2, "After \"Rest anlegen\" the album does not hold the two photos of the plan")
            // Review P3-16: no folder for new albums, so the album lies at the top level; it
            // stood under "Von Albumist" ("angelegt oder ergänzt") and again under "Deine Alben".
            XCTAssertEqual(albumRowCount(continued), 1, "The album stands more than once in the albums tab")
        }
        if let undone = interruptManualPlan("Testalbum Zurueck"), tap(app.buttons["Alles rückgängig machen"].firstMatch, "undo interrupted plan") {
            // Without the answer the plan stays open: said once, by `confirm`.
            guard confirm("Alles rückgängig machen?", with: "Alles rückgängig machen", "confirm undo of interrupted plan") else { return }
            let asked = answerDeleteQuestion(allow: true, timeout: 30) { !card.exists }
            print("UI_FACT undo of interrupted plan asked by iOS: \(asked)")
            let done = waitGone(card, timeout: 120)
            print(done ? "UI_STEP_OK interrupted plan taken back" : "UI_STEP_MISSING interrupted plan taken back")
            XCTAssertTrue(done, "\"Alles rückgängig machen\" did not settle the interrupted plan")
            dismissNotices()
            XCTAssertFalse(albumExists(undone), "After \"Alles rückgängig machen\" the album is still there")
        }
    }

    /// C9: an album Albumist made is removed through Albumist ("Rückgängig" in the album: design
    /// 5C, the main way since 17.11., in sight since A159 point 7; the settings' "Alben von
    /// Albumist" is gone), and that removal is undone: the album is back.
    func test08_RemoveManagedAlbumAndUndo() {
        continueAfterFailure = true
        let title = "Testalbum Wiederhergestellt" // no sweep-skip word in it (see test07)
        prepare(then: [])
        guard !UITestScreens.StartPage.hasPlanLeftOpen(app), applyManualPlan(title) else { return }
        start()
        guard tap(tabButton("Alben"), "albums tab for the managed album", timeout: 20) else { return }
        // The album's tile on the shelf "Von Albumist" (newest first), or behind its "Alle N".
        guard let tile = UITestScreens.Albums.find(app, titled: title)?.tile else {
            print("UI_STEP_MISSING managed album tile")
            shot("x-missing-managed-album-tile")
            XCTFail("The albums tab does not show \(title)")
            return
        }
        shot("14-managed-albums")
        guard UITestScreens.Cards.open(tile, in: app, "open the managed album") else { return }
        let undo = UITestScreens.Albums.undo(app)
        if undo.waitUntilExists(timeout: 10) { shot("14b-album-page") }
        guard tap(undo, "Rückgängig in the album") else { return }
        // Removed at the tap, without a question or a preview of Albumist's (E30-118): only iOS
        // asks, and the album's screen says that it is gone.
        let gone = anything("gibt es nicht mehr")
        let asked = answerDeleteQuestion(allow: true, timeout: 40) { gone.exists }
        print("UI_FACT removal asked by iOS: \(asked)")
        let removed = gone.waitUntilExists(timeout: 120)
        print(removed ? "UI_STEP_OK managed album removed" : "UI_STEP_MISSING managed album removed")
        XCTAssertTrue(removed, "Removing the album did not finish")
        shot("15-album-removed")
        guard removed else { return }
        // The way back is the history's.
        let undone = UITestScreens.Albums.takeBackNewestPlans(app, limit: 1, "removal of \(title)") == 1
        shot("16-removal-undone")
        print(undone ? "UI_STEP_OK removal undone" : "UI_STEP_MISSING removal undone")
        XCTAssertTrue(undone, "Undoing the removal did not finish")
        XCTAssertFalse(anything("Teilweise rückgängig").exists, "Undoing the removal was only partial")
        start()
        XCTAssertTrue(albumExists(title), "After undoing the removal the album is not back")
    }

    // MARK: 9–10 Photo access, empty library

    /// B3 denied and B2 limited through the real system question, then access taken away while
    /// the analysis runs (iOS ends the app then, as when it is changed in Settings). Ends with
    /// full access again, so later tests on this simulator are not affected.
    func test09_PhotoAccessDeniedLimitedAndRevoked() {
        continueAfterFailure = true
        prepare()

        // Denied. After the introduction an app without access shows "Kein Zugriff auf deine
        // Fotos" (plugin review W4), not the introduction again: "Weiter" leads to the iOS question.
        app.resetAuthorizationStatus(for: .photos)
        let screen = startShowing(askAgain, "no-access screen after access reset")
        print(screen ? "UI_STEP_OK no-access screen after access reset" : "UI_STEP_MISSING no-access screen after access reset")
        XCTAssertTrue(screen, "Resetting photo access did not bring the \"Kein Zugriff\" screen")
        // Watched for a second, as XCTest's own wait gave it before A100 1c (second review of 1a-1c, M1).
        UITestWait.never("the introduction does not start again after access was taken away", for: 1) { button("Los geht").exists }
        // Z584 (review A219, 25.12.2026): the start read the album list without access, and iOS asked at once, over the
        // welcome page of a fresh install as over this screen (the same start, `AppModel.load`). Here XCTest's own handler
        // then answered "Don't Allow" at the tap below, which looked like a simulator that denies without a question.
        UITestWait.never("iOS asks for the photos only after a tap", for: 5) { springboard.alerts.firstMatch.exists || toSettings.exists }
        if screen {
            // The screen's explanation, for the screenshot (asserted after the denial below).
            _ = UITestWait.holds(timeout: 5) { anything("Kein Zugriff auf deine Fotos").exists }
            shot("17-no-access")
            grantOnNoAccessScreen(.deny)
            let denied = toSettings.waitUntilExists(timeout: 10)
            // The iOS question has gone before the screenshot (not asserted: answered above).
            _ = UITestWait.holds(timeout: 5) { !springboard.alerts.firstMatch.exists }
            shot("17a-access-denied")
            print(denied ? "UI_STEP_OK denied access explained" : "UI_STEP_MISSING denied access explained")
            XCTAssertTrue(denied, "Denied photo access offers no way to the Settings app")
            XCTAssertTrue(anything("Kein Zugriff auf deine Fotos").exists, "Denied photo access is not explained")
            XCTAssertFalse(app.tabBars.firstMatch.exists, "The app went on without photo access")
            let still = startShowing(toSettings, "relaunch with denied access")
            XCTAssertEqual(app.state, .runningForeground, "The app does not start with denied access")
            print(still ? "UI_STEP_OK relaunch with denied access explained" : "UI_STEP_MISSING relaunch with denied access explained")
            XCTAssertTrue(still, "After a relaunch denied access is not explained")
            shot("17b-relaunch-denied")
        }

        // Limited (the real picker if the simulator lets the test drive it, else the switch)
        app.resetAuthorizationStatus(for: .photos)
        // Not asserted: the tap on "Weiter" in `grantOnNoAccessScreen` is.
        _ = startShowing(askAgain, "no-access screen before limited access")
        var limited = false
        if grantOnNoAccessScreen(.limited) {
            limited = anything("Nur ausgewählte Fotos").waitUntilExists(timeout: 30)
        }
        print(limited ? "UI_STEP_OK limited access through the system question" : "UI_STEP_MISSING limited access through the system question")
        if !limited {
            restoreFullAccess()
            limited = startShowing(anything("Nur ausgewählte Fotos"), "limited access through the switch", ["-AlbumistUITestLimitedAccess"])
            print("UI_FACT limited access through the switch: \(limited)")
        }
        // The overview with nothing of iOS over it (question or picker) before the screenshot;
        // not asserted: `limited` is, below.
        _ = UITestWait.holds(timeout: 5) { app.tabBars.firstMatch.exists && !springboard.alerts.firstMatch.exists }
        shot("18-access-limited")
        XCTAssertTrue(limited, "Limited photo access is not explained on the overview")
        XCTAssertEqual(app.state, .runningForeground, "The app ended with limited access")

        // Revoked while the analysis runs
        restoreFullAccess()
        seen = []
        start(["-AlbumistUITestSlowAnalysis"])
        guard rebuildAnalysis(), waitForImageStep("image step before access is taken away") else { return }
        record("before access was taken away")
        app.resetAuthorizationStatus(for: .photos)
        // pacing: kept, iOS ends an app whose photo access changes, and the reset reaches the
        // privacy service on its own time; no element and no state of this app says it is done
        // (the launch after it must not be ended by it, see grantFromHost).
        sleep(2)
        print("UI_FACT app state after access was taken away: \(app.state.rawValue)")
        let asks = startShowing(askAgain, "asks for access again", ["-AlbumistUITestSlowAnalysis", "-AlbumistUITestLaunchAnalysis"])
        shot("19-access-revoked")
        print(asks ? "UI_STEP_OK asks for access again" : "UI_STEP_MISSING asks for access again")
        XCTAssertTrue(asks, "After access was taken away the app does not ask for it again")
        XCTAssertEqual(app.state, .runningForeground, "The app ended after access was taken away")
        if asks { grantOnNoAccessScreen(.full) }
        // Without the iOS question in CI the answer is "denied": given back from the Mac. When
        // that failed (recorded by `grantFromHost`), nothing after it can pass: the test ends
        // here instead of waiting 17 more minutes for an analysis without access (44108052342).
        // The overview, or "Einstellungen öffnen" (denied without a question: no overview can
        // come before the grant, so the 10 s are not waited out).
        _ = UITestWait.holds(timeout: 10) { app.tabBars.firstMatch.exists || toSettings.exists }
        if !app.tabBars.firstMatch.exists, !grantFromHost() { return }
        let back = app.tabBars.firstMatch.waitUntilExists(timeout: 30)
        print(back ? "UI_STEP_OK overview after access came back" : "UI_STEP_MISSING overview after access came back")
        if !back { shot("x-no-overview-after-access") }
        XCTAssertTrue(back, "The app does not go on after access came back")
        // On a phone the analysis goes on by itself once access is back; UI runs start their
        // analyses themselves, so the app is opened once more and starts it as at launch.
        start(["-AlbumistUITestSlowAnalysis", "-AlbumistUITestLaunchAnalysis"])
        _ = waitStable("count after access came back", timeout: 120, stableChecks: 1) { analysisCount() != nil || analysisIdle }
        record("after access came back")
        // It goes on with access (its count moves, never back). That it ends with every photo,
        // none looked at twice, is DeviceConditionRunTests.accessTakenAwayThenBackEndsWithEveryPhoto.
        expectAnalysisGoesOn("after access came back")
        shot("20-access-back")
        expectRunningOrComplete("at the end, after access came back")
    }

    /// Full photo access again through the onboarding.
    private func restoreFullAccess() {
        grantFromHost()
        onboardIfNeeded()
        let ready = waitStable("full access again", timeout: 60, stableChecks: 1) { app.tabBars.firstMatch.exists && !anything("Nur ausgewählte Fotos").exists }
        print(ready ? "UI_STEP_OK full access again" : "UI_STEP_MISSING full access again")
    }

    /// B5: a phone without photos, through the real onboarding (no notification question since
    /// 3B): a calm empty state, no error, nothing that waits forever.
    func test10_EmptyLibrary() {
        continueAfterFailure = true
        // Its own database; the onboarding shows although an earlier test finished it.
        launch(["-AlbumistUITestEmptyLibrary", "-onboarding.done", "NO"])
        onboardIfNeeded()
        let idle = waitStable("empty library analysed", timeout: 120) { analysisIdle }
        // Since K6 (EmptyLibraryCard, merged from rc-2) the overview says why there is nothing
        // to sort instead of "0 von 0 sortiert": the card for an empty library, with its title
        // and explanation inside it (the card contains its elements, id overview.libraryHint).
        let hint = app.descendants(matching: .any)["overview.libraryHint"]
        // The card before the screenshot (asserted below, with its own wait).
        _ = UITestWait.holds(timeout: 10) { hint.exists }
        shot("21-empty-overview")
        XCTAssertTrue(idle, "The analysis of an empty library did not end")
        func inHint(_ text: String) -> Bool {
            hint.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch.exists
        }
        let status = hint.waitUntilExists(timeout: 10) && inHint("Noch keine Fotos") && inHint("Deine Mediathek ist leer")
        print(status ? "UI_STEP_OK empty status" : "UI_STEP_MISSING empty status")
        if !status { print("UI_FACT empty overview: \(allLabels(app.scrollViews.firstMatch))") }
        XCTAssertTrue(status, "The overview does not say that there is nothing to sort")
        // Calm, and one statement: the card alone, no analysis card or line below it (D-19, design panel A144:
        // "Analyse aktuell · Gerade eben geprüft" said the card's "Neue Fotos erkennt Albumist von selbst." once more).
        XCTAssertFalse(app.buttons["Pause"].exists, "The analysis card of an empty library is not calm")
        UITestWait.never("an empty library has no analysis line below its card (D-19)", for: 1) {
            UITestScreens.Analysis.line(app).exists
        }
        // Watched for a second, as XCTest's own wait gave it before A100 1c, and so are the checks below (second
        // review of 1a-1c, M1).
        UITestWait.never("an empty library says why, not the sorted ring", for: 1) { anything("0 von 0 sortiert").exists }
        let offers = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH %@ OR identifier BEGINSWITH %@ OR identifier == %@",
            "startPage.all.", "suggestion.card.", "starterSet.create")).firstMatch
        XCTAssertFalse(offers.exists, "An empty library offers suggestions (\(offers.exists ? offers.identifier : ""))")
        XCTAssertFalse(app.alerts.firstMatch.exists, "An empty library shows an error")
        XCTAssertFalse(app.buttons["Fortsetzen"].exists, "An empty library waits for a tap")
        if tap(tabButton("Unsortiert"), "unsorted photos of empty library") {
            // The tab's count, there once its first pass is done (`library.preparing` before
            // it); that it says 0 is asserted below.
            _ = UITestWait.holds(timeout: 10) { anything("Fotos und Videos").exists }
            shot("22-empty-library")
            print("UI_FACT empty library screen: \(allLabels(app.scrollViews.firstMatch))")
            XCTAssertTrue(anything("0 Fotos und Videos").exists, "The tab \"Unsortiert\" does not say it is empty")
        }
        XCTAssertEqual(app.state, .runningForeground)
    }

    // MARK: 11 A library of real size

    /// 3,000 more photos (120 trips): created once, then analysed. Prints the times and checks
    /// that lists, the overview, search and the atlas stay quick with a real-sized library.
    /// It takes about 25 minutes (creating and analysing 3,000 photos), so a run per change can
    /// leave it out with ALBUMIST_UI_QUICK=1 (passed as TEST_RUNNER_ALBUMIST_UI_QUICK). Every full UI
    /// run keeps it, and a quick run never counts for an upload (the pipeline's gate). There is
    /// no nightly UI run yet. LoadTests checks 20,000 and 100,000 photos on Linux
    /// at every change (docs/TEST_PLAN.md, "UI-Tests: Dauer und Verlagerung").
    func test11_LargeLibrary() throws {
        if ProcessInfo.processInfo.environment["ALBUMIST_UI_QUICK"] == "1" {
            throw XCTSkip("Quick UI run (ALBUMIST_UI_QUICK): the large library runs only in a full UI run, which an upload needs")
        }
        continueAfterFailure = true
        prepare()
        let started = Date()
        start(["-AlbumistUITestLargeLibrary", "3000"])
        // pacing: every 15 s while the library is still being made and analysed. The test asked every
        // 2 s for 20.8 min in UI run 44828248004 (about 300 queries, 25 of them took 5 s), and each
        // query needs the busy app's main thread. Each check logs the counts, so the log shows how
        // long creating and how long analysing takes (the run gave only the sum, 1,250 s).
        let analysed = waitStable("large library created and analysed", timeout: 1800, stableChecks: 2, whileUnmet: 15) {
            let counts = analysedPhotos()
            let shown = counts.map { "\($0.analysed) of \($0.total) analysed" } ?? "card: \(progressText() ?? "no count")"
            print("UI_FACT large library after \(Int(Date().timeIntervalSince(started))) s: \(shown)")
            guard let counts else { return false }
            return counts.total >= 3200 && counts.analysed == counts.total && !analysisRunning
        }
        print("UI_TIMING large library create and analyse \(Int(Date().timeIntervalSince(started))) s")
        print("UI_FACT large library \(String(describing: analysedPhotos()))")
        XCTAssertTrue(analysed, "The large library was not analysed")
        shot("23-large-overview")

        func timed(_ what: String, limit: TimeInterval, _ action: () -> Void, until: () -> Bool) {
            let begin = Date()
            action()
            // Looked at every quarter second, up to twice the limit (the time is the measure).
            let reached = UITestWait.holds(timeout: limit * 2, interval: 0.25, until)
            let seconds = Date().timeIntervalSince(begin)
            print("UI_TIMING large \(what) \(String(format: "%.1f", seconds)) s")
            XCTAssertTrue(reached && seconds < limit, "\(what) took \(Int(seconds)) s with a large library (limit \(Int(limit)) s)")
        }
        timed("unsorted tab", limit: 15, { tabButton("Unsortiert").tap() }, until: { libraryPhotos.firstMatch.exists })
        // The tab has no "Alle" since design wave 1: the count of its first filter, once it holds
        // the large library's trips (their open suggestions count as unsorted; 3,000 photos
        // came, a third of them is a safe floor whatever the analysis left uncertain).
        timed("unsorted count", limit: 15, {}, until: {
            guard let label = try? anything("Fotos und Videos").snapshot().label else { return false }
            return (Int(label.replacingOccurrences(of: ".", with: "").prefix { $0.isNumber }) ?? 0) >= 1000
        })
        viewerCountsMatchTheLibrary("large library")
        timed("scroll library", limit: 20, { for _ in 0..<6 { app.swipeUp() } }, until: { libraryPhotos.firstMatch.exists })
        shot("24-large-library")
        timed("start page tab", limit: 10, { tabButton(UITestScreens.StartPage.title).tap() }, until: { UITestScreens.Analysis.line(app).exists })
        let entry = app.buttons["startPage.map"].firstMatch
        // Found and brought clear of the tab bar before the clock starts: the time is how long
        // the map takes to open, not how long XCTest takes to read the busy start page (UI run
        // 45759464360: the start page with 3,000 photos showed the card, yet no swipe and no tap
        // came within the 5 s the search had, and the step took 36 s without opening anything).
        let found = entry.waitUntilExists(timeout: 30)
        if found { UITestScreens.Cards.reach(entry, in: app) }
        let band = UITestScreens.Cards.visibleBand(app)
        print("UI_FACT large map entry found \(found), frame \(UITestScreens.Cards.frameIfThere(entry) ?? .zero), "
              + "page between y \(Int(band.top)) and \(Int(band.bottom))")
        // Reached again right before the tap, and where it was then logged: UI run 45911944178
        // logged the entry at y 9 after reaching it, yet the screenshot after the step showed the
        // start page back at its top with the atlas under the tab bar, and nothing opened in 30 s.
        // The entry was the last card of a long page (since draft 1 of A95 the tile, "Weltkugel" today, is near the top): the swipes
        // of `reach` carried it to the end, its top under the bar "Vorschläge" (frame y 9 in the nightly runs 46134025743 and
        // 46251085401, A41); a tap at its middle (y 116) is at that bar's lower edge, and nothing
        // opened in 31 s. So the tap goes to the middle of the part between the bars, and only there
        // (`Cards.tapVisible`): UI night 47968584243 (8.12.) tapped at y -944, off the screen (the swipes of
        // `reach` went only up then and carried the card near the page's top away), and map, sheet and atlas
        // each ran out their 30 s; the same app opened the map in 4.3 s the night after (48210837545).
        // Since A43 "Deine Welt" opens the map ("map"); its "Alle Länder als Liste" opens the passport with that list
        // ("passport", E30-109; the step measured the travel atlas before). The map's close button shows it
        // opened: its "Alle Reisen" comes only once a trip or a place is chosen (Z246).
        // Since E30-111 the globe comes first ("globe") and its button opens the map ("map").
        let globeMap = UITestScreens.World.map(app), worldMap = app.buttons["worldmap.close"]
        timed("globe", limit: 15, {
            guard found else { return }
            UITestScreens.Cards.reach(entry, in: app)
            let point = UITestScreens.Cards.tapVisible(entry, in: app)
            let band = UITestScreens.Cards.visibleBand(app)
            print("UI_FACT large map entry at the tap: frame \(UITestScreens.Cards.frameIfThere(entry) ?? .zero), page between y "
                  + "\(Int(band.top)) and \(Int(band.bottom)), " + (point.map { "tap at y \(Int($0.y))" } ?? "not on the page: no tap"))
        }, until: { globeMap.exists })
        // The shapes of the countries and their colours: the globe is whole.
        let globeStory = app.buttons["world.story"].firstMatch
        timed("globe with its colours", limit: 15, {}, until: { globeStory.exists })
        shot("25a-large-globe")
        timed("map", limit: 15, { UITestScreens.World.tapMap(app) }, until: { worldMap.exists })
        // The map's sheet comes once its data for 3,000 photos is made: a step of its own, so
        // "passport" stays the time from the tap to the passport (second review of A43).
        let countryList = app.buttons["worldmap.countryList"]
        timed("map sheet", limit: 15, {}, until: { countryList.exists })
        shot("25a-large-map")
        let passport = app.buttons["passport.sheet.close"]
        timed("passport", limit: 15, {
            guard countryList.exists else { return }
            countryList.tap()
        }, until: { passport.exists })
        shot("25-large-countries")
        if passport.exists {
            passport.tap()
            let close = app.buttons["passport.close"]
            _ = UITestWait.holds(timeout: 5) { !passport.exists && close.exists && close.isHittable }
            UITestWait.screenAtRest(app, "large library's passport")
            shot("25b-large-passport")
            if close.exists { close.tap() }
            // Back over the globe to the start page (not asserted: the search tab below is looked up either way).
            _ = UITestWait.holds(timeout: 5) { !close.exists }
            UITestScreens.World.leave(app)
        }
        // The search: the system's round button at the bar's end, never another tab.
        let searchTab = UITestScreens.Search.button(app)
        searchTab.tap()
        let field = app.searchFields.firstMatch
        if field.waitUntilExists(timeout: 10) {
            field.tap()
            UITestWait.keyboard(for: field)
            timed("search Paris", limit: 15, { field.typeText("Paris") }, until: { libraryPhotos.count > 5 || anything("Treffer").exists })
            shot("26-large-search")
        }
    }

    // MARK: 12 Stress: 50 000 photos, iCloud-only, offline

    /// Runs only when the runner sets ALBUMIST_STRESS_PHOTOS (ui-stress.yml: before each TestFlight
    /// build, weekly at night, or by hand; xcodebuild hands TEST_RUNNER_ALBUMIST_STRESS_PHOTOS on
    /// as that); the "device conditions" group of ui.yml skips it at once. Two phases, so that
    /// neither disturbs the other (stress runs 43795785359 and 43823462215 mixed them):
    /// 1. Creating: launches with `-AlbumistUITestCreateOnly` add that many photos and end the
    ///    app when they are done, writing how far they are into a file of the runner's.
    /// 2. Measuring: a fresh launch sets the database aside (-AlbumistUITestRebuildDatabase) and
    ///    analyses everything from the start, originals only in iCloud and no network. Printed:
    ///    speed per step, Pause and Fortsetzen reaction, the longest time the progress line
    ///    stood still, the slowest answer of the app (one snapshot). The workflow samples the
    ///    app's memory on the Mac and prints crash reports and why iOS ended the app. Fails
    ///    unless photos were counted in the image step and Pause and Fortsetzen were tried
    ///    (or the whole library was analysed before either could come).
    func test12_StressManyPhotosICloudOnlyOffline() throws {
        guard let count = ProcessInfo.processInfo.environment["ALBUMIST_STRESS_PHOTOS"].flatMap({ Int($0) }), count > 0 else {
            throw XCTSkip("Stress run only (ALBUMIST_STRESS_PHOTOS)")
        }
        continueAfterFailure = true
        // The real analysis of the demo library too (rebuild stage S4: only test1 and this test).
        prepare(vision: true)
        func elapsed(_ since: Date) -> Int { Int(Date().timeIntervalSince(since)) }

        // 1. Creating. The app writes how far it is into a file of ours, then `done`, and ends
        // itself; a launch that ended early (iOS ended it) is followed by another one that adds
        // the rest. Stress run 43833158673 waited 3 h on `app.state` for an app that had ended
        // after about 33 min, so the file comes first.
        let marker = NSTemporaryDirectory() + "stress-create.txt"
        let began = Date()
        var rounds = 0
        var complete = false
        while !complete && rounds < 4 && Date().timeIntervalSince(began) < 90 * 60 {
            rounds += 1
            let round = Date()
            try? FileManager.default.removeItem(atPath: marker)
            start(["-AlbumistUITestLargeLibrary", "\(count)", "-AlbumistUITestCreateOnly", "-AlbumistUITestCreateMarker", marker])
            print("UI_STRESS_PHASE create round \(rounds)")
            var said = ""
            var reachable = true
            while Date().timeIntervalSince(round) < 90 * 60 {
                let line = ((try? String(contentsOfFile: marker, encoding: .utf8)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if line != said {
                    print("UI_TIMING stress create round \(rounds) at \(elapsed(round)) s: \(line)")
                    said = line
                }
                if line.hasPrefix("done") { complete = true; break }
                if line.hasPrefix("stopped") { break }
                if reachable, line.isEmpty, elapsed(round) > 120 {
                    reachable = false
                    print("UI_FACT stress create: no word from the app in our file after 120 s, watching the app state only")
                }
                if app.state == .notRunning { break }
                // pacing: the poll's interval; each round reads the app's word and state
                sleep(5)
            }
            print("UI_TIMING stress create round \(rounds): \(elapsed(round)) s, last word '\(said)'")
            if app.state != .notRunning, !app.wait(for: .notRunning, timeout: 30) { UITestAppEnd.end(app, "after creating photos") }
        }
        print("UI_TIMING stress create \(elapsed(began)) s in \(rounds) launches (done: \(complete))")
        XCTAssertTrue(complete, "Creating \(count) photos did not finish")
        XCTAssertEqual(rounds, 1, "Creating the photos needed \(rounds) launches (the app ended before it was done)")

        // 2. Measuring
        try? FileManager.default.removeItem(atPath: mainStalls)
        try? FileManager.default.removeItem(atPath: progressRecord)
        print("UI_STRESS_PHASE measure")
        // The image step runs at about 1.7 photos/s in the simulator (stress run 43833158673):
        // 50,000 photos would take 8 h. The run measures for ALBUMIST_STRESS_MINUTES (45) and
        // reports how far it got; the simulator's speed is not a device's.
        let minutes = ProcessInfo.processInfo.environment["ALBUMIST_STRESS_MINUTES"].flatMap { Int($0) } ?? 45
        let arguments = ["-AlbumistUITestICloudOnly", "-AlbumistUITestOffline", "-AlbumistUITestWatchMain",
                         "-AlbumistUITestWatchMainLog", mainStalls, "-AlbumistUITestProgressLog", progressRecord]
        start(arguments + ["-AlbumistUITestRebuildDatabase"])
        let analysisBegan = Date()
        var lastLine = ""
        var lastChange = Date()
        var longestStill: (seconds: Double, line: String) = (0, "")
        var slowestAnswer = 0.0
        var stepCounts: [Int: (first: Int, last: Int, firstAt: Date, lastAt: Date)] = [:]
        var paused = false
        var ended = 0
        var lastReport = Date()
        let finished = waitStable("stress analysis finished", timeout: TimeInterval(minutes * 60), stableChecks: 3) {
            if app.state != .runningForeground {
                ended += 1
                print("UI_FACT stress app ended during the analysis (\(ended)) after \(elapsed(analysisBegan)) s, last line '\(lastLine)'")
                start(arguments + ["-AlbumistUITestLaunchAnalysis"])
            }
            let asked = Date()
            let line = progressText() ?? ""
            let answer = Date().timeIntervalSince(asked)
            slowestAnswer = max(slowestAnswer, answer)
            if answer > 10 { print("UI_FACT stress app answered after \(Int(answer)) s at '\(line)'") }
            let now = Date()
            if line != lastLine {
                let still = now.timeIntervalSince(lastChange)
                if !lastLine.isEmpty && still > longestStill.seconds { longestStill = (still, lastLine) }
                if !lastLine.isEmpty && still > 10 { print("UI_FACT stress line stood still \(Int(still)) s: '\(lastLine)'") }
                lastLine = line
                lastChange = now
            }
            if now.timeIntervalSince(lastReport) >= 300 {
                lastReport = now
                print("UI_FACT stress at \(elapsed(analysisBegan)) s: '\(line)'")
            }
            if let progress = analysisCount() {
                if stepCounts[progress.step] == nil {
                    print("UI_TIMING stress step \(progress.step) begins at \(elapsed(analysisBegan)) s (\(progress.done) von \(progress.total))")
                }
                let known = stepCounts[progress.step]
                stepCounts[progress.step] = (known?.first ?? progress.done, progress.done, known?.firstAt ?? now, now)
                // Pause once early in the image step, after 200 photos of it or 2 min, whichever
                // comes first; then Fortsetzen. It waited for a tenth of the step, which the
                // simulator never reached with 50,000 photos (3,419 in 45 min, stress run
                // 44116350940), so Pause was not measured at that size.
                if !paused, progress.step == 4, progress.total > 0, progress.done < progress.total, let step = stepCounts[4],
                   progress.done - step.first >= 200 || now.timeIntervalSince(step.firstAt) >= 120 {
                    paused = true
                    print("UI_FACT stress pause after \(progress.done - step.first) photos and \(Int(now.timeIntervalSince(step.firstAt))) s of the image step")
                    measurePauseAndResume()
                    lastChange = Date()
                }
            }
            return analysisIdle
        }
        let measureEnded = Date()
        print("UI_TIMING stress analysis \(elapsed(analysisBegan)) s, app ended \(ended) times")
        for (step, c) in stepCounts.sorted(by: { $0.key < $1.key }) {
            let seconds = c.lastAt.timeIntervalSince(c.firstAt)
            let rate = seconds > 0 ? Double(c.last - c.first) / seconds : 0
            print("UI_TIMING stress step \(step): \(c.last - c.first) in \(Int(seconds)) s (\(String(format: "%.1f", rate))/s)")
        }
        // The still time from the app's own record of the line (`-AlbumistUITestProgressLog`); the
        // one from this test's reads is a cross-check: they took up to 7 s each in stress run
        // 44116350940, and a time between two rounds of reads is off by up to a round either way.
        let recorded = longestStillInRecord(from: analysisBegan, to: measureEnded)
        if let recorded {
            print("UI_TIMING stress longest still line \(String(format: "%.1f", recorded.seconds)) s (app record, \(recorded.lines) lines) from \(UITestOnboarding.clockText(recorded.since)) UTC: '\(recorded.line)'")
        } else {
            print("UI_FACT stress: no progress record from the app; this test's reads are the measure")
        }
        print("UI_TIMING stress longest still line \(String(format: "%.1f", longestStill.seconds)) s (XCTest reads, cross-check): '\(longestStill.line)'")
        printImageStepStart()
        print("UI_TIMING stress slowest answer \(String(format: "%.1f", slowestAnswer)) s")
        print("UI_FACT stress result \(String(describing: analysedPhotos()))")
        shot("26-stress-done")
        if !finished { print("UI_FACT stress measured \(minutes) min; the analysis was not finished then (simulator speed)") }
        // The measurement means something only when the analysis got on and Pause was tried
        // (Prüfer B G5-07: a run that only said "Wartet" for 15 min, or never reached Pause,
        // was green). Photos counted in the image step while measured; or, for a library small
        // enough to be done before that, every photo analysed. The image step begins about 3 min
        // in with 10,000 photos and about 14 min in with 50,000 (stress run 44116350940: 3,419
        // photos in its last 31 of 45 min), so both passes count photos in it.
        let allAnalysed = finished && everyPhotoAnalysed
        let imageStep = stepCounts[4].map { $0.last - $0.first } ?? 0
        print("UI_FACT stress image step counted \(imageStep) photos while measured (all analysed: \(allAnalysed))")
        XCTAssertTrue(imageStep > 0 || allAnalysed,
                      "The analysis did not get on in \(minutes) min: no photo counted in the image step (steps seen: \(stepCounts.keys.sorted()), last line '\(lastLine)')")
        // Pause comes 200 photos or 2 min into the image step; it can only be missed by a library
        // whose whole analysis is done before that.
        if !paused && allAnalysed {
            print("UI_FACT stress pause not tried: the analysis was done before 200 photos or 2 min of the image step")
        }
        XCTAssertTrue(paused || allAnalysed, "Pause and Fortsetzen were never tried: the image step did not run 200 photos or 2 min within \(minutes) min")
        XCTAssertEqual(ended, 0, "The app ended during the analysis")
        let still = recorded.map { (seconds: $0.seconds, line: $0.line) } ?? longestStill
        XCTAssertLessThanOrEqual(still.seconds, 10, "The progress line stood still \(String(format: "%.1f", still.seconds)) s at '\(still.line)'")
        XCTAssertLessThan(slowestAnswer, 10, "The app took \(Int(slowestAnswer)) s to answer")
        let opened = Date()
        // The tab "Unsortiert" (design wave 1: no tab "Mediathek"), the photo grid of the library.
        tabButton("Unsortiert").tap()
        let listed = libraryPhotos.firstMatch.waitUntilExists(timeout: 60)
        let shown = Date()
        print("UI_TIMING stress unsorted tab \(String(format: "%.1f", shown.timeIntervalSince(opened))) s (\(listed))")
        // How much of that was the app's main thread (the rest is XCTest's tap and reads).
        if let stalls = mainStallsOverlapping(opened, shown) {
            print("UI_TIMING stress unsorted tab: main-thread stalls over 0.5 s \(stalls.map { "\($0.ms) ms" })")
        }
        shot("27-stress-library")
        viewerCountsMatchTheLibrary("stress")
        // The measured launch's stalls of 2 s or more, with stacks (its own file, not the one
        // `UITestStalls.report()` prints at every launch).
        UITestStalls.report(mainStalls)
    }

    /// For every list of the library tab: the photo viewer opened from it counts as many photos
    /// as the list says ("n Fotos und Videos"), so every photo of it can be reached (iPhone, Build
    /// 41, 26.11.: "Nicht sortiert" had 3.348 photos, the viewer said "1 von 3.000" and stopped
    /// there; the grid builds 3,000 thumbnails at a time and handed only those over). Runs in
    /// the large library (3,200+ photos) and the stress run (10,000), so the lists lie above the
    /// grid's page of 3,000 and the search's of 2,000. Lists without photos are skipped.
    private func viewerCountsMatchTheLibrary(_ context: String) {
        func number(_ text: String?) -> Int? {
            text.flatMap { Int($0.replacingOccurrences(of: ".", with: "").prefix { $0.isNumber }) }
        }
        let began = Date()
        defer { print("UI_TIMING \(context) viewer counts of the lists \(String(format: "%.1f", Date().timeIntervalSince(began))) s") }
        var checked: [String] = []
        // The tab's filters by their fixed names (`UITestScreens.Unsorted.filters`; since design
        // wave 1 "Unsortiert", "Unsicher" and "Ignoriert", no "Sortiert" or "Alle").
        for list in UITestScreens.Unsorted.filters {
            let chip = UITestScreens.Unsorted.filter(app, list)
            guard chip.waitUntilExists(timeout: 5) else {
                print("UI_FACT \(context) list \(list) not offered")
                continue
            }
            chip.tap()
            let header = anything("Fotos und Videos")
            guard header.waitUntilExists(timeout: 15), let listed = number(try? header.snapshot().label), listed > 0 else {
                print("UI_FACT \(context) list \(list) without photos")
                continue
            }
            guard tap(libraryPhotos.firstMatch, "\(context) first photo of \(list)") else { continue }
            let position = app.descendants(matching: .any)["viewer.position"]
            let label = position.waitUntilExists(timeout: 10) ? (UITestScreens.viewerPosition(position) ?? "") : ""
            let total = number(label.components(separatedBy: " von ").last)
            tap(app.buttons["viewer.close"], "\(context) close the photo of \(list)")
            _ = UITestWait.holds(timeout: 10) { !app.buttons["viewer.close"].exists }
            // A photo can change lists while the analysis still runs: the count before or after
            // the viewer counts (second review).
            let after = header.waitUntilExists(timeout: 5) ? number(try? header.snapshot().label) : nil
            print("UI_FACT \(context) list \(list): \(listed) photos (after \(after ?? -1)), viewer \(label)")
            XCTAssertTrue(total == listed || (total != nil && total == after),
                          "\(context): the photo viewer of \(list) counts \(total ?? -1) photos, the list \(listed)")
            checked.append(list)
        }
        // Never a pass without a check: "Unsortiert" has photos here (the large library and the
        // stress run are analysed only in part, or sort far fewer photos than they hold).
        XCTAssertTrue(checked.contains("unorganized"), "\(context): no viewer count was compared (lists checked: \(checked))")
        // Back on the first list ("Unsortiert"), as the tab opened: the steps after this check use
        // its photos. UI run 45884483812 left it on an empty "Ignoriert", and the large library's
        // "scroll library" waited 48 s for a photo that list never shows.
        if let first = UITestScreens.Unsorted.filters.first {
            let chip = UITestScreens.Unsorted.filter(app, first)
            if chip.waitUntilExists(timeout: 5) { chip.tap() }
            _ = libraryPhotos.firstMatch.waitUntilExists(timeout: 15)
        }
    }

    /// The card's progress line as the app recorded it (`-AlbumistUITestProgressLog`): every change
    /// with the app's own time, appended by each launch of the measurement.
    private var progressRecord: String { NSTemporaryDirectory() + "stress-progress-line.txt" }

    /// The record's lines between `from` and `to`: (time, line), the line nil at a relaunch
    /// ("@ …") and "-" where the card stopped showing it; the line shown when `from` came is
    /// the first one, from `from` on. Marks ("# …") come separately.
    private func readProgressRecord(from: Date, to: Date) -> (lines: [(at: Date, line: String?)], marks: [(at: Date, what: String)])? {
        guard let text = try? String(contentsOfFile: progressRecord, encoding: .utf8) else { return nil }
        var lines: [(at: Date, line: String?)] = []
        var marks: [(at: Date, what: String)] = []
        for row in text.split(separator: "\n") {
            let fields = row.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
            if fields.first == "@" {
                if fields.count == 3, let t = Double(fields[2]) { lines.append((Date(timeIntervalSince1970: t), nil)) }
            } else if fields.first == "#" {
                if fields.count == 3, let t = Double(fields[1]) { marks.append((Date(timeIntervalSince1970: t), fields[2])) }
            } else if let t = Double(fields[0]), fields.count >= 2 {
                lines.append((Date(timeIntervalSince1970: t), fields.dropFirst().joined(separator: " ")))
            }
        }
        var window = lines.filter { $0.at >= from && $0.at <= to }
        if let before = lines.last(where: { $0.at < from }) { window.insert((from, before.line), at: 0) }
        return (window, marks.filter { $0.at >= from && $0.at <= to })
    }

    /// The longest time the line stood still between `from` and `to` while the analysis
    /// worked, from the app's record (nil: no record, or no line in it). A line that says
    /// nothing runs (paused, pausing, waiting for the device, finished) and the time without a
    /// line do not count; a relaunch ends the line before it (an ended app fails on its own).
    private func longestStillInRecord(from: Date, to: Date) -> (seconds: Double, line: String, since: Date, lines: Int)? {
        guard let record = readProgressRecord(from: from, to: to) else { return nil }
        let rows = record.lines
        let resting = ["Analyse pausiert", "Wird angehalten", "Wartet", "Analyse fertig", "-"]
        var longest: (seconds: Double, line: String, since: Date, lines: Int)?
        var counted = 0
        for (i, row) in rows.enumerated() {
            guard let line = row.line else { continue }
            counted += 1
            if resting.contains(where: { line.hasPrefix($0) }) { continue }
            let end = i + 1 < rows.count ? rows[i + 1].at : to
            let seconds = end.timeIntervalSince(row.at)
            if seconds > (longest?.seconds ?? -1) { longest = (seconds, line, row.at, 0) }
        }
        guard counted > 0, var result = longest else { return nil }
        result.lines = counted
        return result
    }

    /// The start of the image step as the app recorded it: when "Schritt 4" was first shown,
    /// the next lines, and the app's marks (when the early suggestions were saved).
    private func printImageStepStart() {
        guard let record = readProgressRecord(from: .distantPast, to: .distantFuture) else { return }
        if let first = record.lines.firstIndex(where: { $0.line?.contains("Schritt 4 von") ?? false }) {
            let begin = record.lines[first].at
            for row in record.lines[first..<min(record.lines.count, first + 6)] {
                print("UI_FACT stress record +\(String(format: "%.1f", row.at.timeIntervalSince(begin))) s: '\(row.line ?? "(relaunch)")'")
            }
            for mark in record.marks {
                print("UI_FACT stress record \(String(format: "%+.1f", mark.at.timeIntervalSince(begin))) s from step 4: \(mark.what)")
            }
        }
    }

    /// The app's main-thread stalls over 0.5 s ("<end, s since 1970> <ms>"), written by the
    /// app (-AlbumistUITestWatchMainLog) into this file of ours.
    private var mainStalls: String { NSTemporaryDirectory() + "stress-main-stalls.txt" }

    /// Stalls of the main thread that overlap `from…to`: nil when the app's file cannot be read.
    private func mainStallsOverlapping(_ from: Date, _ to: Date) -> [(end: Date, ms: Int)]? {
        guard let text = try? String(contentsOfFile: mainStalls, encoding: .utf8) else { return nil }
        return text.split(separator: "\n").compactMap { line -> (end: Date, ms: Int)? in
            let parts = line.split(separator: " ")
            guard parts.count == 2, let end = Double(parts[0]), let ms = Int(parts[1]) else { return nil }
            let stall = (end: Date(timeIntervalSince1970: end), ms: ms)
            return PauseCountCheck.overlaps(stallEnd: stall.end, ms: ms, from: from, to: to) ? stall : nil
        }
    }

    /// Pause during the image step. The card must react to the tap at once ("Wird angehalten"
    /// or "Analyse pausiert" in the first look after the tap: XCTest's tap returns once the app
    /// took the touch, and Pause changes the card in that same call). Then the photos in work
    /// are finished (one per lane) and Fortsetzen appears, within the 10 s after which the card
    /// says "Dauert noch einen Moment". Stress run 43833158673 looked for a button labelled
    /// "Fortsetzen", but its label is "Analyse fortsetzen": found by its identifier now.
    private func measurePauseAndResume() {
        let pause = app.buttons["analysis.pause"]
        guard pause.waitUntilExists(timeout: 5) else {
            // The card shows Pause while the analysis runs (AnalysisProgressCard.control), and
            // this is called only while the image step counts: a missing button is a finding.
            print("UI_STEP_MISSING stress pause")
            XCTFail("No Pause button on the analysis card during the image step ('\(progressText() ?? "")')")
            return
        }
        let before = analysisCount()?.done ?? 0
        let tapStarted = Date()
        pause.tap()
        let tapped = Date()
        let resume = app.buttons["analysis.resume"]
        var firstLook: (line: String, took: Double)?
        var reacted: Double?
        var resumeShown: Double?
        // Each look's start and the count in its line (one snapshot: the count read separately
        // came half a second later and dated a move during the tap after Fortsetzen, TestFlight
        // run 44461253154; `PauseCountCheck`).
        var looks: [(at: Date, count: Int?)] = []
        var last = before
        var lastSeen = tapped
        // A look every tenth of a second, up to 60 s: until Fortsetzen shows and the count has
        // stood still for 5 s.
        _ = UITestWait.holds(timeout: 60, interval: 0.1) {
            let looked = Date()
            let line = progressText() ?? ""
            if firstLook == nil { firstLook = (line, Date().timeIntervalSince(looked)) }
            if reacted == nil, line.hasPrefix("Wird angehalten") || line.hasPrefix("Analyse pausiert") {
                reacted = looked.timeIntervalSince(tapped)
            }
            if resumeShown == nil, resume.exists { resumeShown = Date().timeIntervalSince(tapped) }
            let now = PauseCountCheck.done(in: line)
            looks.append((looked, now))
            if let now, now != last { last = now; lastSeen = Date() }
            return resumeShown != nil && Date().timeIntervalSince(lastSeen) > 5
        }
        let lookedUntil = Date()
        func s(_ v: Double?) -> String { v.map { String(format: "%.2f", $0) } ?? "never" }
        // The earliest the count can have moved for the last time, from the test's looks; the
        // app's record of the line (its own clock) decides when it can be read.
        let fromLooks = PauseCountCheck.lastMoveFromLooks(before: before, readBefore: tapStarted, looks: looks)
        var stopped = max(0, (fromLooks ?? tapStarted).timeIntervalSince(tapped))
        var limit = (resumeShown ?? 0) + 0.5
        var measure = "test's looks"
        let recordLines = readProgressRecord(from: tapStarted, to: lookedUntil)?.lines
        if let lines = recordLines,
           let record = PauseCountCheck.afterPausedInRecord(lines) {
            stopped = max(0, (record.lastMove ?? record.paused).timeIntervalSince(tapped))
            limit = max(0, record.paused.timeIntervalSince(tapped)) + 0.5
            measure = "app record: paused \(s(record.paused.timeIntervalSince(tapped))) s, \(record.more) more photos after it"
        }
        print("UI_TIMING stress pause: tap \(s(tapped.timeIntervalSince(tapStarted))) s, first look '\(firstLook?.line ?? "")' (took \(s(firstLook?.took)) s), reacted \(s(reacted)) s, Fortsetzen \(s(resumeShown)) s, counting stopped \(s(stopped)) s (\(measure); \(last - before) more photos than before the tap)")
        let firstShows = firstLook.map { $0.line.hasPrefix("Wird angehalten") || $0.line.hasPrefix("Analyse pausiert") } ?? false
        XCTAssertTrue(firstShows, "The first look after Pause still read '\(firstLook?.line ?? "")'")
        // Pause under 1 s: the app's main thread (which changes the card in the tap's own call)
        // was not held for 1 s or more around the moment the card reacted (from the app's
        // record; `PauseCountCheck.stallWindow`), else from the start of the tap until 1 s after
        // it. XCTest's tap itself also waits for the app to settle (7.15 s in stress run
        // 43833158673, 19.47 s in 44777843545); only when the app's stall file cannot be read
        // is that time the measure. Stalls during that wait are printed, not counted.
        let cardReacted = recordLines.flatMap { PauseCountCheck.reactedInRecord($0) }
        let window = PauseCountCheck.stallWindow(tapStarted: tapStarted, tapped: tapped, reacted: cardReacted)
        if let before = mainStallsOverlapping(tapStarted, window.from), !before.isEmpty, window.from > tapStarted {
            print("UI_FACT stress pause: main-thread stalls in XCTest's wait before the touch \(before.map { "\($0.ms) ms" }) (not the Pause's)")
        }
        if let stalls = mainStallsOverlapping(window.from, window.to) {
            print("UI_TIMING stress pause: main-thread stalls around the tap \(stalls.map { "\($0.ms) ms" }) (card reacted \(s(cardReacted?.timeIntervalSince(tapped))) s)")
            XCTAssertTrue(stalls.allSatisfy { $0.ms < 1000 }, "The main thread was held \(stalls.map(\.ms).max() ?? 0) ms around the Pause tap")
        } else {
            print("UI_FACT stress pause: the app's stall file cannot be read; the tap's own time is the measure")
            XCTAssertLessThan(tapped.timeIntervalSince(tapStarted), 1, "The Pause tap took \(s(tapped.timeIntervalSince(tapStarted))) s")
        }
        XCTAssertLessThan(resumeShown ?? 99, 10, "Fortsetzen came \(s(resumeShown)) s after Pause")
        XCTAssertLessThanOrEqual(stopped, limit, "The count went on after the analysis showed it was paused (\(measure))")
        shot("26a-stress-paused")
        guard resumeShown != nil else { print("UI_STEP_MISSING stress continue"); return }
        let resumed = Date()
        resume.tap()
        let moves = waitStable("stress count moves after Fortsetzen", timeout: 120, stableChecks: 1) { (analysisCount()?.done ?? last) != last }
        print("UI_TIMING stress continue moves \(String(format: "%.1f", Date().timeIntervalSince(resumed))) s (\(moves))")
        XCTAssertTrue(moves, "The analysis did not go on after Fortsetzen")
    }
}
