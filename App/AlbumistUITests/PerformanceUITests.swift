import XCTest

/// Speed measurements for the night (owner's decision 16.11.2026: start, scrolling and analysis). Since A176
/// (22.12.2026) they run in `nightly.yml` alone, no longer in every full UI run: a slow value never made a run red
/// there. Each test takes the time itself and prints `UI_PERF <name> <seconds> s`; `.github/scripts/speed.py`
/// compares the values with the median of the nights before and is red when one is missing or far above it. XCTest's
/// `measure`, used until then, never wrote a value on these simulators.
///
/// Each test onboards and seeds the demo library when it is the first (`UITestOnboarding`).
///
/// The values come from a CI simulator on a shared Mac: they show trends between nights, not
/// what a phone does (the iPhone measurements stay with the owner).
@MainActor
final class PerformanceUITests: XCTestCase {
    private var app = XCUIApplication()

    private static let arguments = ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE", "-AlbumistUITestUnlocked",
                                    "-AlbumistUITestFastStart"]

    private func launch(_ extra: [String] = []) {
        app = XCUIApplication()
        // The measurements keep the app's animations (`UITestMotion`), as the runs before measured.
        app.launchArguments = Self.arguments + extra + UITestMotion.markers(for: name)
        UITestAppEnd.launch(app)
    }

    /// An onboarded demo library with nothing running, as the other groups' tests start from.
    private func prepare(_ test: String) {
        // The analysed library (rebuild stage S4) only here: the measured analysis of test3 is a
        // launch of its own with Vision (`Self.arguments` without it).
        launch([UITestOnboarding.analysedLibrary])
        UITestOnboarding.completeIfNeeded(app, in: test)
        let idle = waitIdle(timeout: 900)
        print(idle ? "UI_STEP_OK \(test) ready" : "UI_STEP_MISSING \(test) ready")
        XCTAssertTrue(idle, "\(test): the analysis did not come to rest before the measurement")
    }

    /// Nothing runs, three checks in a row two seconds apart (as `waitStable` in the flow tests).
    private func waitIdle(timeout: TimeInterval) -> Bool {
        UITestOnboarding.waitStable(timeout: timeout) { UITestOnboarding.analysisIdle(app) }
    }

    /// A tab bar button, as every UI test class takes it (`UITestScreens.tabButton`: it leaves an
    /// open search, brings back a bar that scrolled away and never taps into the bar).
    private func tabButton(_ name: String) -> XCUIElement {
        UITestScreens.tabButton(app, name)
    }

    // MARK: 1 Start

    /// Cold start until the tab bar of the onboarded app can be tapped, five launches with the demo library. The
    /// clock starts after `UITestAppEnd.launch` has ended the app of the launch before.
    func test1_LaunchTime() {
        prepare("perf start")
        for number in 1...5 {
            var began = Date()
            app = XCUIApplication()
            app.launchArguments = Self.arguments + UITestMotion.markers(for: name)
            UITestAppEnd.launch(app) { began = Date() }
            let trips = app.tabBars.buttons[UITestScreens.Tabs.german.suggestions]
            let ready = UITestWait.holds(timeout: 60, interval: 0.1) { trips.isHittable }
            let seconds = Date().timeIntervalSince(began)
            XCTAssertTrue(ready, "Launch \(number): the tab bar did not come within 60 s")
            if ready { print("UI_PERF launch \(String(format: "%.1f", seconds)) s") }
        }
        print("UI_STEP_OK perf start measured")
    }

    // MARK: 2 Scrolling

    /// Scrolls the library's photo grid fast, five times from the top. It has no value of its own: the hang watch of
    /// the run (`UI_MAIN_HANG`, .github/hang-gate.json) turns red when the app stops answering while it glides.
    func test2_LibraryScroll() {
        prepare("perf scroll")
        let library = tabButton(UITestScreens.Tabs.german.unsorted)
        guard library.waitUntilExists(timeout: 15) else {
            print("UI_STEP_MISSING perf scroll library tab")
            XCTFail("No library tab")
            return
        }
        library.tap()
        let grid = app.collectionViews.firstMatch.waitUntilExists(timeout: 10) ? app.collectionViews.firstMatch : app.scrollViews.firstMatch
        guard grid.waitUntilExists(timeout: 10) else {
            print("UI_STEP_MISSING perf scroll grid")
            XCTFail("No scrolling photo grid in the library")
            return
        }
        print("UI_STEP_OK perf scroll grid (\(grid.elementType == .collectionView ? "collection view" : "scroll view"))")
        for _ in 1...5 {
            grid.swipeUp(velocity: .fast)
            grid.swipeDown(velocity: .fast)
            grid.swipeDown(velocity: .fast)
        }
        XCTAssertTrue(grid.exists, "The photo grid is gone after scrolling")
        print("UI_STEP_OK perf scroll done")
    }

    // MARK: 3 Analysis

    /// The whole analysis of the demo library from the start: a launch sets the database aside
    /// (`-AlbumistUITestRebuildDatabase`, as the stress test does) and analyses every photo.
    /// Measured once: `UI_PERF analysis <s> s`.
    func test3_AnalysisTime() {
        prepare("perf analysis")
        // The clock starts right before the launch, after `UITestAppEnd.launch` has ended the app
        // of `prepare` (that end can take up to a minute on a busy Mac and is no analysis).
        var began = Date()
        app = XCUIApplication()
        app.launchArguments = Self.arguments + ["-AlbumistUITestRebuildDatabase"] + UITestMotion.markers(for: name)
        UITestAppEnd.launch(app) { began = Date() }
        // The analysis starts at launch with this switch; until its card shows "Pause" the idle
        // check would see the overview of a moment before it began.
        let pause = app.buttons["Pause"]
        let started = UITestWait.holds(timeout: 30) { pause.exists }
        if !started { print("UI_FACT perf analysis: no Pause within 30 s (a very quick analysis or a late card)") }
        let done = waitIdle(timeout: 1200)
        // `waitIdle` needs three idle checks two seconds apart: the analysis ended about 4 s
        // before it says so.
        let seconds = max(0, Date().timeIntervalSince(began) - 4)
        print(done ? "UI_STEP_OK perf analysis done" : "UI_STEP_MISSING perf analysis done")
        XCTAssertTrue(done, "The analysis of the demo library did not finish within 20 min")
        // Only a measured analysis is a value: without "Pause" the idle check may have seen the
        // overview before the analysis began, and the time would look like a fast analysis.
        if done && started {
            print("UI_PERF analysis \(String(format: "%.1f", seconds)) s")
        }
    }
}
