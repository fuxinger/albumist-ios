import XCTest
import UIKit

/// The map for laypeople on the analysed demo library, as the App Store build has it (A43, Fuchs
/// approved the draft "Deine Welt" on 29.11.2026): the start page's card "Deine Welt" opens the
/// map with one tap, every pin answers a tap, a trip opens with one main button, and "Alle Länder
/// als Liste" in the sheet leads to the travel atlas with its list of countries. No launch
/// argument: the map is in every build now, the measuring page of wave 0 is gone.
///
/// Apple's map needs map tiles from the network, which a CI simulator may not get: pins found are
/// tapped and reported as `UI_STEP_OK` / `UI_STEP_MISSING`; the sheet is the app's own and must
/// work. Screenshots are printed as `PREVIEW_JPEG ui-w…` chunks.
@MainActor
final class WorldMapUITests: XCTestCase {
    private var app = XCUIApplication()
    private var stallsReportedAtEnd = false
    /// The fast start (onboarding done, the demo library created and analysed, with the fixed
    /// results of the analysed library: this test does not test the analysis).
    private let extra = ["-AlbumistUITestFastStart", UITestOnboarding.analysedLibrary]

    // MARK: Helpers (as in SearchUITests)

    /// `looks`: the dark look and the largest text for the screenshots of a screen change
    /// (project rule, stage B), as AccessibilityUITests launches them.
    private func launch(looks: [String] = []) {
        // The app's stalls since the last launch; the app itself is ended in UITestAppEnd.launch.
        UITestStalls.report()
        if !stallsReportedAtEnd {
            stallsReportedAtEnd = true
            addTeardownBlock { UITestStalls.report() }
        }
        app = XCUIApplication()
        // The stall file also gives the Mac the app's process id to end it by (`UITestAppEnd`).
        app.launchArguments = ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE", "-AlbumistUITestUnlocked"]
            + UITestStalls.arguments(besides: extra + looks) + extra + looks
        UITestAppEnd.launch(app)
    }

    func button(_ text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    private func anything(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// One of the map's elements, by its accessibility identifier ("worldmap.…").
    func page(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// A tab bar button: the one shared helper brings a bar that scrolled away back.
    private func tabButton(_ name: String) -> XCUIElement {
        UITestScreens.tabButton(app, name)
    }

    @discardableResult
    func tap(_ element: XCUIElement, _ step: String, timeout: TimeInterval = 15) -> Bool {
        guard element.waitForExistence(timeout: timeout) else {
            print("UI_STEP_MISSING \(step)")
            shot("x-missing-" + step.replacingOccurrences(of: " ", with: "-"))
            XCTFail("Missing: \(step)")
            return false
        }
        // Into view first (as in AlbumistFlowUITests): content under the navigation bar counts
        // as hittable, but a tap there lands on the bar; content below the screen is scrolled up.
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

    func shot(_ name: String) {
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

    private func allowPhotosIfAsked() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let labels = ["Zugriff auf alle Fotos erlauben", "Allow Full Access", "Allow Access to All Photos", "Alle Fotos erlauben", "Vollzugriff erlauben"]
        // Taps the alert's button when it is there; the trial step means it was not needed.
        _ = UITestWait.holds(timeout: 25) {
            for source in [springboard, app] {
                for label in labels where source.buttons[label].exists {
                    source.buttons[label].tap()
                    return true
                }
            }
            return button("Analyse starten").exists
        }
    }

    // MARK: Setup

    /// The analysed demo library. The fast start creates and analyses it by itself; a simulator
    /// without photo access gets it granted first, and `UITestOnboarding.completeIfNeeded` does
    /// the onboarding on a fresh one, a demo library still offered or an analysis cut off.
    private func prepareLibrary() {
        launch()
        _ = UITestWait.holds(timeout: 15) {
            app.tabBars.firstMatch.exists || app.buttons["access.continue"].exists || button("Los geht").exists
        }
        if app.buttons["access.continue"].exists {
            // Photo access is not granted (the CI grant did not hold): granted, then opened once
            // more so the fast start runs as with access (as `prepare` in AlbumistFlowUITests).
            UITestOnboarding.choosePlaceNames(app)
            app.buttons["access.continue"].tap()
            allowPhotosIfAsked()
            launch()
            _ = UITestWait.holds(timeout: 15) { app.tabBars.firstMatch.exists || button("Los geht").exists }
        }
        if !button("Los geht").exists {
            if app.tabBars.buttons[UITestScreens.Tabs.german.suggestions].exists { tabButton(UITestScreens.Tabs.german.suggestions).tap() }
            analysisSettled()
        }
        UITestOnboarding.completeIfNeeded(app, in: "world map")
    }

    /// The overview is idle on three checks in a row, 2 s apart: the demo library is created and
    /// analysed. "Beispiel-Mediathek anlegen" is tapped when the overview still offers it in the
    /// first seconds (as `prepare` in AlbumistFlowUITests).
    private func analysisSettled() {
        let demo = button("Beispiel-Mediathek anlegen")
        let seeding = anything("Beispielfotos werden angelegt")
        let offerUntil = Date().addingTimeInterval(3)
        var offered = false
        var streak = 0
        let settled = UITestWait.holds(timeout: 900, interval: 2) {
            if !offered, Date() < offerUntil, demo.exists, !seeding.exists {
                offered = true
                demo.tap()
                return false
            }
            let idle = UITestOnboarding.analysisIdle(app) && !seeding.exists && !demo.exists
            streak = idle ? streak + 1 : 0
            return streak >= 3
        }
        print(settled ? "UI_STEP_OK world map demo library analysed" : "UI_STEP_MISSING world map demo library analysed (timeout 900 s)")
        XCTAssertTrue(settled, "The demo library was not created and analysed")
    }

    // MARK: Test

    /// Apple's map must show its logo and its legal link ("Rechtliches") where people can tap it
    /// (review R-08, 30.11.2026: the sheet under the map may cover them). Reported, not yet a
    /// failure: this run shows whether the fix is needed (CLAUDE.md, cause with evidence first).
    private func mapLegalLink() {
        let legal = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS[c] 'Rechtliches' OR label CONTAINS[c] 'Legal'")).firstMatch
        let found = legal.waitForExistence(timeout: 5)
        let tappable = found && legal.isHittable
        print(tappable ? "UI_STEP_OK map legal link tappable" : "UI_STEP_MISSING map legal link tappable (R-08, found \(found))")
        // Read from a snapshot: `frame` of a link that went away in between would fail the test,
        // and this step only reports (second review A82).
        if found, let snapshot = try? legal.snapshot() {
            print("MAP_LEGAL frame \(snapshot.frame) window \(app.windows.firstMatch.frame)")
        }
    }

    func testWorldMapFromTheStartPage() {
        continueAfterFailure = true
        prepareLibrary()

        // "Deine Welt" on the start page names the map and opens it (U-05: before, the map hid
        // behind a globe without words in the atlas).
        if app.tabBars.buttons[UITestScreens.Tabs.german.suggestions].exists { tabButton(UITestScreens.Tabs.german.suggestions).tap() }
        guard tap(page("startPage.atlas"), "open Deine Welt", timeout: 30) else { return }
        guard UITestWait.appears(page("worldmap.all"), "map for laypeople", timeout: 30) else { return }
        XCTAssertFalse(page("worldmap.more").exists, "The map still has the menu of the measuring page")
        mapLegalLink()
        worldMap()

        // The list of countries stays one tap away: the map closes and the atlas opens.
        guard tap(page("worldmap.countryList"), "all countries as a list") else { return }
        UITestWait.appears(app.navigationBars["Reise-Atlas"], "atlas with its list of countries", timeout: 30)
        shot("w4-atlas")
        atlasTiles()

        // The card, the map and a trip's sheet dark and at the largest text (the library stays
        // analysed across the launches).
        for (look, arguments) in [("dark", ["-AlbumistUITestDark"]),
                                  ("largest", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])] {
            launch(looks: arguments)
            if app.tabBars.buttons[UITestScreens.Tabs.german.suggestions].exists { tabButton(UITestScreens.Tabs.german.suggestions).tap() }
            let card = page("startPage.atlas")
            guard card.waitForExistence(timeout: 60) else { XCTFail("No card Deine Welt (\(look))"); continue }
            UITestScreens.Cards.reach(card, in: app)
            shot("w5-card-\(look)")
            guard tap(card, "open Deine Welt \(look)"), UITestWait.appears(page("worldmap.all"), "map \(look)", timeout: 30) else { continue }
            shot("w6-map-\(look)")
            mapBarKeepsOneLine(look)
            if tap(page("worldmap.trip"), "map trip row \(look)", timeout: 15) {
                UITestWait.appears(page("worldmap.sheet.close"), "trip sheet \(look)", timeout: 10)
                shot("w7-trip-\(look)")
                // The film's station card dark and at the largest text (second review 30.11.2026).
                if page("worldmap.play").exists, tap(page("worldmap.play"), "play trip \(look)"),
                   UITestWait.appears(page("worldmap.film.station"), "film station \(look)", timeout: 30) {
                    shot("w8-film-\(look)")
                    tap(page("worldmap.film.close"), "close film \(look)")
                }
                atlasShot(look)
            }
        }
    }

    /// The bar over the map keeps one line at the largest text (before 1.12.2026 "Deine Welt" broke into one letter per
    /// line, about 450 pt tall, and covered the map and its pins; screenshot w6-map-largest).
    private func mapBarKeepsOneLine(_ look: String) {
        guard look == "largest" else { return }
        let bar = page("worldmap.all").frame
        XCTAssertLessThan(bar.height, 100, "The bar over the map is \(bar.height) pt tall at the largest text")
    }

    /// The map for laypeople (26.11.2026): every pin answers a tap, a trip opens with one main
    /// button, the film shows a station (or the story a photo), and the sheet goes back to the
    /// trips. Pins depend on the demo library's trips and the camera, so each kind found is
    /// tapped and reported; the trip list in the sheet is the app's own and must work.
    func worldMap() {
        shot("w1-map")
        for kind in ["region", "country", "trip", "place", "group"] {
            let pin = page("worldmap.pin.\(kind)")
            if pin.waitForExistence(timeout: kind == "region" ? 5 : 1) && pin.isHittable {
                pin.tap()
                print("UI_STEP_OK map pin \(kind) tapped")
                _ = UITestWait.holds(timeout: 2, interval: 0.5) { self.page("worldmap.sheet.close").exists }
                if page("worldmap.sheet.close").exists { page("worldmap.sheet.close").tap() }
            } else {
                print("UI_STEP_MISSING map pin \(kind) (none on screen)")
            }
        }
        if page("worldmap.all").exists { page("worldmap.all").tap() }
        sheetMoves()
        guard tap(page("worldmap.trip"), "map trip row", timeout: 15) else { return }
        guard UITestWait.appears(page("worldmap.sheet.close"), "trip sheet", timeout: 10) else { return }
        shot("w2-trip")
        let playedAFilm = page("worldmap.play").exists
        if playedAFilm {
            tap(page("worldmap.play"), "play trip")
            UITestWait.appears(page("worldmap.film.station"), "film shows a station", timeout: 30)
            shot("w3-film")
            // On the way to the next station: the photo went back into its place (5.9 s after it began to grow, and
            // up to 4 s longer while the map draws the next view, `FilmTimeline.longestWait`), the camera flies on and
            // the line grows behind it.
            _ = UITestWait.holds(timeout: 10, interval: 0.5) { false }
            shot("w3b-film-way")
            // One tap beside the xmark closes the film (I-05): the trip's sheet is back within 15 s, or the test fails.
            tapOffTheSymbol(page("worldmap.film.close"), "close film")
        } else if page("worldmap.story").exists {
            tap(page("worldmap.story"), "photo story")
            UITestWait.appears(page("worldmap.story.close"), "photo story open", timeout: 10)
            shot("w3-story")
            tap(page("worldmap.story.close"), "close photo story")
        } else {
            XCTFail("The trip has no main button")
        }
        UITestWait.appears(page("worldmap.sheet.close"), "trip sheet again", timeout: 15)
        tap(page("worldmap.sheet.close"), "back to the trips")
        UITestWait.appears(page("worldmap.trip"), "trip list", timeout: 10)
        // "Abspielen" in a trip's row plays it at once (A69), and the list comes back after. A
        // library whose trip played above has a film, so its row must have the button.
        if page("worldmap.trip.play").waitForExistence(timeout: 5) {
            shot("w2b-trip-list-play")
            tap(page("worldmap.trip.play"), "play from the trip list")
            UITestWait.appears(page("worldmap.film.station"), "film from the trip list", timeout: 30)
            tap(page("worldmap.film.close"), "close film from the trip list")
            UITestWait.appears(page("worldmap.trip"), "trip list after the film", timeout: 15)
        } else if playedAFilm {
            XCTFail("A trip plays as a film, but no row has \"Abspielen\"")
        } else {
            print("UI_STEP_MISSING play from the trip list (no trip plays as a film)")
        }
    }

    /// The tiles open the map (A69): "Reisen" at all trips, the longest trip at its own sheet
    /// with its main button; closing comes back to the atlas.
    private func atlasTiles() {
        atlasTile("atlas.tile.trips", "trips") { UITestWait.appears(self.page("worldmap.trip"), "trip list from the atlas tile", timeout: 30) }
        atlasTile("atlas.tile.longest", "longest trip") {
            UITestWait.appears(self.page("worldmap.sheet.close"), "longest trip's sheet", timeout: 30)
                && (self.page("worldmap.play").waitForExistence(timeout: 5) || self.page("worldmap.story").exists)
        }
    }

    /// The atlas's tiles with their arrows (A69), from a trip's sheet.
    private func atlasShot(_ look: String) {
        guard tap(page("worldmap.sheet.close"), "back to the trips \(look)"),
              tap(page("worldmap.countryList"), "atlas \(look)", timeout: 10),
              UITestWait.appears(app.navigationBars["Reise-Atlas"], "atlas \(look)", timeout: 30) else { return }
        // At the largest text the map and the number fill the screen: up to the tiles first.
        let tile = page("atlas.tile.trips")
        for _ in 0..<4 where !(tile.exists && tile.isHittable) { app.swipeUp() }
        shot("w9-atlas-\(look)")
    }

    /// Taps an atlas tile and checks where the map opened, then closes the map.
    private func atlasTile(_ identifier: String, _ name: String, opened: () -> Bool) {
        guard tap(page(identifier), "atlas tile \(name)", timeout: 10) else { return }
        XCTAssertTrue(opened(), "The atlas tile \(name) did not open the map where it should")
        // One tap beside the xmark closes the map (I-05): the atlas is back within 15 s, or the test fails.
        tapOffTheSymbol(page("worldmap.close"), "close the map from the atlas tile \(name)")
        UITestWait.appears(app.navigationBars["Reise-Atlas"], "atlas again after \(name)", timeout: 15)
    }
}

/// What Fuchs' iPhone showed and these tests had missed (2.12.2026): a button that takes taps only on its symbol (I-05),
/// a sheet nobody had pulled (I-06).
extension WorldMapUITests {
    /// Taps a round button once near its edge, off its symbol, as a thumb does (Fuchs' iPhone, 2.12.2026, I-05: "das X
    /// muss einige Male geklickt werden, bis es schließt"; only the xmark took taps, and these tests had tapped the
    /// middle of each button). The button must be at least 44 points, so the tap lands beside the symbol.
    @discardableResult
    func tapOffTheSymbol(_ element: XCUIElement, _ step: String, timeout: TimeInterval = 15) -> Bool {
        guard element.waitForExistence(timeout: timeout) else {
            print("UI_STEP_MISSING \(step)")
            shot("x-missing-" + step.replacingOccurrences(of: " ", with: "-"))
            XCTFail("Missing: \(step)")
            return false
        }
        let frame = (try? element.snapshot())?.frame ?? element.frame
        XCTAssertGreaterThanOrEqual(min(frame.width, frame.height), 43.5, "\(step): the button is \(frame.size), less than 44 points")
        UITestOnboarding.clock("tap \(step)")
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.18, dy: 0.5)).tap()
        print("UI_STEP_OK \(step) (off the symbol)")
        return true
    }

    /// The sheet under the map moves between its heights (Fuchs' iPhone, 2.12.2026, I-06: "Deine Reisen" "lässt sich
    /// nicht nach oben oder unten ziehen"; no test had pulled it). It starts low with the map above it; pulled up by
    /// its title it fills the screen with the title still in sight (the sheet grew, its list did not scroll the title
    /// away); pulled down it is low again.
    private func sheetMoves() {
        let title = page("worldmap.sheet.title")
        guard UITestWait.appears(title, "the sheet's title", timeout: 10) else { return }
        let height = app.windows.firstMatch.frame.height
        func top() -> CGFloat { ((try? title.snapshot())?.frame ?? title.frame).minY }
        func pull(_ step: String, by distance: CGFloat) {
            let from = title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            UITestOnboarding.clock("pull \(step)")
            from.press(forDuration: 0.1, thenDragTo: from.withOffset(CGVector(dx: 0, dy: distance)))
        }
        print("SHEET_TITLE start y \(Int(top())) of \(Int(height))")
        XCTAssertGreaterThan(top(), height * 0.4, "The sheet does not start low under the map")
        pull("the sheet up", by: -height * 0.45)
        let grew = UITestWait.holds(timeout: 3) { title.isHittable && top() < height * 0.25 }
        print("SHEET_TITLE up y \(Int(top())) hittable \(title.isHittable)")
        shot("w1b-sheet-up")
        XCTAssertTrue(grew, "Pulled up by its title, the sheet did not grow to the top")
        pull("the sheet down", by: height * 0.45)
        let back = UITestWait.holds(timeout: 3) { top() > height * 0.4 }
        print("SHEET_TITLE down y \(Int(top()))")
        XCTAssertTrue(back, "Pulled down by its title, the sheet did not go back down")
    }
}

/// Mac proof only (claude/mac-proof-karte-film, 2.12.2026, never merged): I-06 and I-05 alone, without the whole flow
/// of the map, so their cause shows in a few minutes.
extension WorldMapUITests {
    func testSheetProof() {
        continueAfterFailure = true
        prepareLibrary()
        if app.tabBars.buttons[UITestScreens.Tabs.german.suggestions].exists { tabButton(UITestScreens.Tabs.german.suggestions).tap() }
        guard tap(page("startPage.atlas"), "open Deine Welt", timeout: 30) else { return }
        guard UITestWait.appears(page("worldmap.all"), "map", timeout: 30) else { return }
        shot("p1-map")
        let title = page("worldmap.sheet.title")
        if let snapshot = try? app.snapshot() {
            print("SHEET_TREE \(snapshot.children.count) windows; title \(String(describing: (try? title.snapshot())?.frame))")
        }
        // 1. By the title, as the full flow does.
        sheetMoves()
        // 2. By the first trip row, as a thumb on the list does.
        let height = app.windows.firstMatch.frame.height
        let row = page("worldmap.trip")
        if row.waitForExistence(timeout: 10) {
            let from = row.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            print("SHEET_ROW start y \(Int(row.frame.minY)) title y \(Int(title.frame.minY)) of \(Int(height))")
            from.press(forDuration: 0.1, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -height * 0.45)))
            _ = UITestWait.holds(timeout: 2) { false }
            print("SHEET_ROW up title y \(Int(title.frame.minY)) hittable \(title.isHittable) row y \(Int(row.frame.minY))")
            shot("p2-row-up")
            let back = title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            back.press(forDuration: 0.1, thenDragTo: back.withOffset(CGVector(dx: 0, dy: height * 0.45)))
            _ = UITestWait.holds(timeout: 2) { false }
            print("SHEET_ROW down title y \(Int(title.frame.minY)) hittable \(title.isHittable)")
        }
        // 3. A quick flick up on the title, as people do.
        let flick = title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        flick.press(forDuration: 0.05, thenDragTo: flick.withOffset(CGVector(dx: 0, dy: -160)), withVelocity: .fast,
                    thenHoldForDuration: 0)
        _ = UITestWait.holds(timeout: 2) { false }
        print("SHEET_FLICK up title y \(Int(title.frame.minY)) hittable \(title.isHittable)")
        shot("p3-flick-up")
        let down = title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        down.press(forDuration: 0.05, thenDragTo: down.withOffset(CGVector(dx: 0, dy: 160)), withVelocity: .fast, thenHoldForDuration: 0)
        _ = UITestWait.holds(timeout: 2) { false }
        print("SHEET_FLICK down title y \(Int(title.frame.minY)) hittable \(title.isHittable)")
        // 4. I-05: one tap beside the map's xmark closes the map.
        tapOffTheSymbol(page("worldmap.close"), "close the map")
        let closed = UITestWait.disappears(page("worldmap.all"), "map closed by one tap beside the xmark", timeout: 15)
        print("SHEET_CLOSE closed \(closed)")
    }
}
