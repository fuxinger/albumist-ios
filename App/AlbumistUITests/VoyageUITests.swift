import XCTest

/// „Neue Startseite (Test)“ (A299) under real fingers, on the demo library: a swipe brings the trip before, two fingers that come together let the photo
/// sink to the earth, a finger turns that while everything under it makes room, and pulled down the photo is back.
///
/// The page's own tests have no fingers: what they ask for its two fingers they have to ask the recogniser itself. So they were green while nobody heard the
/// fingers at all (Mac proof 53299663514, 2 January 2027, the first run of this test). How the pages look is the part of `ScreenImageTests`, how far the
/// page goes with the fingers that of `VoyagePinchTests` on Linux.
@MainActor
final class VoyageUITests: XCTestCase {
    private var app = XCUIApplication()

    func test1_FingersOnTheNewStartPage() {
        continueAfterFailure = true
        launch(["-AlbumistUITestFastStart", UITestOnboarding.analysedLibrary])
        mayReadThePhotos()
        UITestOnboarding.completeIfNeeded(app, in: "voyage")
        turnsItOn()
        // The first row under the earth.
        let rows = app.element(id: "voyage.trips")
        app.waitFor(id: "voyage.open", "the photo", timeout: 30)
        UITestWait.screenAtRest(app, "the new start page at rest")
        shot("v1-photo")

        // One finger sideways: the trip before.
        let newest = shown
        app.swipeRight()
        UITestWait.until("another trip after a swipe", timeout: 10) { shown != nil && shown != newest }
        print("UI_FACT voyage: first \(newest ?? "-"), after a swipe \(shown ?? "-")")
        shot("v2-swiped")

        // Two fingers together: the photo sinks, and the earth is there with its words.
        XCTAssertFalse(isThere(rows), "what stands under the earth is there already")
        app.pinch(withScale: 0.3, velocity: -1.5)
        let isBelow = UITestWait.until("the earth after two fingers", timeout: 10) { isThere(rows) }
        shot("v3-pinched")
        // So the rest is seen too.
        if !isBelow {
            drags(from: CGVector(dx: 0.5, dy: 0.8), to: CGVector(dx: 0.5, dy: 0.1))
            UITestWait.until("the earth after one finger", timeout: 10) { isThere(rows) }
            shot("v3-pulled")
        }

        // A finger on the earth: what stands under it makes room, until somebody taps beside it.
        drags(from: CGVector(dx: 0.72, dy: 0.34), to: CGVector(dx: 0.30, dy: 0.38))
        UITestWait.until("the earth alone", timeout: 10) { !isThere(rows) }
        shot("v4-turned")
        at(CGVector(dx: 0.5, dy: 0.93)).tap()
        UITestWait.until("the rows again after a tap beside the earth", timeout: 10) { isThere(rows) }
        shot("v4-rows")

        tells("below", ["voyage.trips", "voyage.world.title", "voyage.earth", "voyage.search", "voyage.world"])

        // Pulled down below it: the photo again.
        drags(from: CGVector(dx: 0.5, dy: 0.66), to: CGVector(dx: 0.5, dy: 0.99))
        UITestWait.until("the photo after pulling down", timeout: 10) { !isThere(rows) && shown != nil }
        shot("v5-back")

        // Once more to the earth: a tap on a row opens its page, and the way back leads to the earth.
        app.pinch(withScale: 0.3, velocity: -1.5)
        UITestWait.until("the earth a second time", timeout: 10) { isThere(rows) }
        rows.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).tap()
        UITestWait.until("all trips after a tap on their row", timeout: 10) { app.element(id: "suggestion.row").exists }
        shot("v6-trips")
        app.navigationBars.buttons.firstMatch.tap()
        UITestWait.until("the earth after the way back", timeout: 10) { isThere(rows) }
        shot("v7-earth")
    }

    // MARK: Helpers

    private func launch(_ extra: [String]) {
        app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE", "-AlbumistUITestUnlocked"]
            + UITestStalls.arguments(besides: extra) + extra + UITestMotion.markers(for: name)
        UITestAppEnd.launch(app)
    }

    /// Where nobody has let the app at the photos yet (a short proof; the UI runs do it beforehand), its page that asks for that comes first.
    private func mayReadThePhotos() {
        let ask = app.buttons["access.continue"], tabs = app.tabBars.firstMatch
        _ = UITestWait.holds(timeout: 20) { ask.exists || tabs.exists }
        guard ask.exists else { return }
        ask.tap()
        // The system's question names its button twice here (Mac proof 53295864912): the first one will do.
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let full = springboard.buttons.matching(NSPredicate(format: "label IN %@", ["Allow Full Access", "Zugriff auf alle Fotos erlauben"])).firstMatch
        XCTAssertTrue(full.waitUntilExists(timeout: 25), "the system does not ask for the photos")
        full.tap()
    }

    /// The trip in the middle; its neighbours are there too.
    private var shown: String? {
        let wide = app.frame.width
        return app.elements(id: "voyage.open").allElementsBoundByIndex.first { $0.exists && $0.frame.midX > 0 && $0.frame.midX < wide }?.label
    }

    /// The switch at the end of the settings, as Fuchs finds it.
    private func turnsItOn() {
        app.tap(id: "overview.settings", "the settings", timeout: 20)
        app.waitFor(id: "settings.done", "the settings are open", timeout: 10)
        let row = app.element(id: "settings.voyage")
        for _ in 0..<16 where !(row.exists && row.isHittable) { app.swipeUp() }
        XCTAssertTrue(row.exists && row.isHittable, "the settings have no switch for the new start page")
        UITestWait.screenAtRest(app, "the switch at rest")
        // The switch itself stands at the row's end; its words turn nothing.
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
    }

    /// On the screen. Not `isHittable`: that said no of a row in plain sight (Mac proof 53312344421), so a tap on it has to prove that it can be tapped.
    /// Asked for its frame while the words go, a row that is gone ends the test (53316298960); a snapshot only says that there is none.
    private func isThere(_ row: XCUIElement) -> Bool {
        guard row.exists, let seen = try? row.snapshot().frame else { return false }
        return app.frame.contains(CGPoint(x: seen.midX, y: seen.midY))
    }

    /// What the run's log has to say where a test finds something else than one sees.
    private func tells(_ step: String, _ ids: [String]) {
        for id in ids {
            let one = app.element(id: id)
            print("UI_FACT voyage \(step): \(id) \(one.exists ? "\(one.isHittable ? "free" : "covered") at \(one.frame)" : "not there")")
        }
        for line in app.debugDescription.split(separator: "\n") where line.contains("voyage.") {
            print("UI_FACT voyage \(step) tree: \(line.trimmingCharacters(in: .whitespaces).prefix(220))")
        }
    }

    private func at(_ place: CGVector) -> XCUICoordinate { app.coordinate(withNormalizedOffset: place) }

    private func drags(from: CGVector, to: CGVector) {
        at(from).press(forDuration: 0.05, thenDragTo: at(to), withVelocity: .default, thenHoldForDuration: 0)
    }

    private func shot(_ name: String) { UITestReport.shot(name, in: self) }
}
