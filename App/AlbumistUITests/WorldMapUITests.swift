import XCTest
import UIKit

/// The map for laypeople on the analysed demo library, as the App Store build has it (A43, Fuchs
/// approved the draft "Deine Welt" on 29.11.2026): the start page's tile "Karte" opens the
/// map with one tap, every pin answers a tap, a trip opens with one main button, and "Alle Länder
/// als Liste" in the sheet leads to the passport with its list of countries. No launch
/// argument: the map is in every build now, the measuring page of wave 0 is gone.
///
/// Apple's map needs map tiles from the network, which a CI simulator may not get: pins found are
/// tapped and reported as `UI_STEP_OK` / `UI_STEP_MISSING`; the sheet is the app's own and must
/// work. Screenshots are printed as `PREVIEW_JPEG ui-w…` chunks.
@MainActor
final class WorldMapUITests: XCTestCase {
    private(set) var app = XCUIApplication()
    private var stallsReportedAtEnd = false
    /// The fast start (onboarding done, the demo library created and analysed, with the fixed
    /// results of the analysed library: this test does not test the analysis).
    private let extra = ["-AlbumistUITestFastStart", UITestOnboarding.analysedLibrary]

    // MARK: Helpers (as in SearchUITests)

    /// `looks`: the dark look and the largest text for the screenshots of a screen change
    /// (project rule, stage B), as AccessibilityUITests launches them; also a test's own switch
    /// (`WorldMapUITests+HomeQuestion`).
    func launch(looks: [String] = []) {
        // The app's stalls since the last launch; the app itself is ended in UITestAppEnd.launch.
        UITestStalls.report()
        if !stallsReportedAtEnd {
            stallsReportedAtEnd = true
            addTeardownBlock { UITestStalls.report() }
        }
        app = XCUIApplication()
        // The stall file also gives the Mac the app's process id to end it by (`UITestAppEnd`).
        // The film and the camera's flight keep the app's animations (`UITestMotion`).
        app.launchArguments = ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE", "-AlbumistUITestUnlocked"]
            + UITestStalls.arguments(besides: extra + looks) + extra + looks + UITestMotion.markers(for: name)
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
        guard element.waitUntilExists(timeout: timeout) else {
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
    /// `looks`: the arguments of every launch here (`launch(looks:)`).
    func prepareLibrary(_ looks: [String] = []) {
        launch(looks: looks)
        _ = UITestWait.holds(timeout: 15) {
            app.tabBars.firstMatch.exists || app.buttons["access.continue"].exists || button("Los geht").exists
        }
        if app.buttons["access.continue"].exists {
            // Photo access is not granted (the CI grant did not hold): granted, then opened once
            // more so the fast start runs as with access (as `prepare` in AlbumistFlowUITests).
            app.buttons["access.continue"].tap()
            allowPhotosIfAsked()
            launch(looks: looks)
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
                // Not while the first analysis still grows the page above the button (Z119).
                if UITestOnboarding.demoAtRest(app, demo, in: "world map"), !seeding.exists { demo.tap() }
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

    func testWorldMapFromTheStartPage() {
        continueAfterFailure = true
        prepareLibrary()

        // "Deine Welt" on the start page names the map and opens it (U-05: before, the map hid
        // behind a globe without words).
        if app.tabBars.buttons[UITestScreens.Tabs.german.suggestions].exists { tabButton(UITestScreens.Tabs.german.suggestions).tap() }
        // Before the map, the big trip's "Film abspielen" above it (draft 1 of A95).
        startPageFilm()
        let cardCountries = countries(in: page("startPage.passport"))
        guard tap(page("startPage.map"), "open Deine Welt", timeout: 30) else { return }
        // The close button shows the map opened: "Alle Reisen" comes only once something is chosen (Z246).
        guard UITestWait.appears(page("worldmap.close"), "map for laypeople", timeout: 30) else { return }
        sameCountries(asCard: cardCountries)
        // The toolbar comes with the push (the map keeps its animations): watched for a second, as XCTest's own wait
        // gave it before A100 1c (second review of 1a-1c, M1).
        UITestWait.never("the map has no menu of the measuring page", for: 1) { page("worldmap.more").exists }
        mapLegalLink()
        worldMap()

        // The list of countries stays one tap away: the map closes and the passport opens with it.
        guard tap(page("worldmap.countryList"), "all countries as a list") else { return }
        passport(countries: cardCountries)

        // The card, the map and a trip's sheet dark and at the largest text (the library stays
        // analysed across the launches).
        for (look, arguments) in [("dark", ["-AlbumistUITestDark"]),
                                  ("largest", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])] {
            launch(looks: arguments)
            if app.tabBars.buttons[UITestScreens.Tabs.german.suggestions].exists { tabButton(UITestScreens.Tabs.german.suggestions).tap() }
            let card = page("startPage.map")
            guard card.waitUntilExists(timeout: 60) else { XCTFail("No card Deine Welt (\(look))"); continue }
            UITestScreens.Cards.reach(card, in: app)
            shot("w5-card-\(look)")
            mapTripAndFilm(card, look)
        }
        // The new film behind the hidden switch (E30-42), a short pass.
        newFilm()
    }

    /// The map for laypeople (26.11.2026): every pin answers a tap, a trip opens with one main
    /// button, the film shows a station (or the story a photo), and the sheet goes back to the
    /// trips. Pins depend on the demo library's trips and the camera, so each kind found is
    /// tapped and reported; the trip list in the sheet is the app's own and must work.
    func worldMap() {
        shot("w1-map")
        // At all trips the bar offers nothing to go back to (Fuchs' iPhone, 16.12.2026, Z246: "Was genau macht der Button
        // deine Welt? Der führt zu nichts"; it stood there always, and no test looked whether it did anything).
        UITestWait.never("no \"Alle Reisen\" at all trips", for: 1) { page("worldmap.all").exists }
        pinsStayClear("map opened")
        tapEachKindOfPin()
        // A pin moved the map: "Alle Reisen" takes it back to all trips and goes (Z246).
        let all = page("worldmap.all")
        if all.exists {
            all.tap()
            UITestWait.disappears(all, "\"Alle Reisen\" gone at all trips", timeout: 5)
        }
        pinsStayClear("Alle Reisen")
        sheetMoves()
        guard tap(page("worldmap.trip"), "map trip row", timeout: 15) else { return }
        let sheet = Date()
        guard UITestWait.appears(page("worldmap.sheet.close"), "trip sheet", timeout: 10) else { return }
        // A trip chosen: "Alle Reisen" is there to go back (Z246).
        UITestWait.appears(all, "\"Alle Reisen\" with a trip chosen", timeout: 5)
        shot("w2-trip", since: sheet)
        let playedAFilm = page("worldmap.play").exists
        if playedAFilm {
            tap(page("worldmap.play"), "play trip")
            let film = Date()
            // The first photo comes after the title card (2.6 s, up to 10 s while the map loads, `FilmTimeline.longestTitle`),
            // a warm-up of up to 4 s and the first flight (up to 13 s); on the cloud Mac the map draws fewer frames and the
            // film moves on by at most 1/15 s a frame (`FilmTimeline.longestStep`). Run 46940175140 (PR #84, main with the
            // film): open, no photo after 32.9 s; Mac proof 46934943632 (short first flight, one test): 17.6 s.
            UITestWait.appears(page("worldmap.film.station"), "film shows a station", timeout: 60)
            shot("w3-film", since: film)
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
        if page("worldmap.trip.play").waitUntilExists(timeout: 5) {
            shot("w2b-trip-list-play")
            tap(page("worldmap.trip.play"), "play from the trip list")
            // As long as from the trip's sheet (above).
            UITestWait.appears(page("worldmap.film.station"), "film from the trip list", timeout: 60)
            tap(page("worldmap.film.close"), "close film from the trip list")
            UITestWait.appears(page("worldmap.trip"), "trip list after the film", timeout: 15)
        } else if playedAFilm {
            XCTFail("A trip plays as a film, but no row has \"Abspielen\"")
        } else {
            print("UI_STEP_MISSING play from the trip list (no trip plays as a film)")
        }
    }

    /// The passport (E30-109) from the map's "Alle Länder als Liste": the list holds as many countries as the start page says, a
    /// country turns to its page, the bar leads back to the page before, the arrow turns the page, and a trip opens.
    private func passport(countries: Int?) {
        guard UITestWait.appears(page("passport.sheet.close"), "list of countries over the passport", timeout: 30) else { return }
        shot("w4-countries")
        let words = "\\d+ (Land|Länder) · \\d+ (Kontinent|Kontinente)"
        let line = app.descendants(matching: .any).matching(NSPredicate(format: "label MATCHES %@", words)).firstMatch // text: the number
        let listed = line.waitUntilExists(timeout: 10) ? Self.countries(inText: line.label) : nil
        XCTAssertEqual(listed, countries, "The passport's list says another number of countries than the start page (Z41)")
        guard tap(page("passport.country"), "a country of the list", timeout: 10) else { return }
        UITestWait.disappears(page("passport.sheet.close"), "list of countries closed", timeout: 10)
        guard UITestWait.appears(page("passport.photos"), "the country's page", timeout: 15) else { return }
        UITestWait.screenAtRest(app, "the country's page")
        shot("w4-passport-country")
        tap(page("passport.back"), "back to the page before", timeout: 5)
        UITestWait.disappears(page("passport.back"), "the page before", timeout: 10)
        UITestWait.screenAtRest(app, "the passport's overview")
        shot("w4-passport")
        tap(page("passport.close"), "close the passport", timeout: 10)
        UITestWait.appears(page("startPage.passport"), "start page after the passport", timeout: 15)
    }

    /// The passport with its list of countries and its overview, from a trip's sheet.
    private func passportShot(_ look: String) {
        guard tap(page("worldmap.sheet.close"), "back to the trips \(look)"),
              tap(page("worldmap.countryList"), "countries \(look)", timeout: 10),
              UITestWait.appears(page("passport.sheet.close"), "countries \(look)", timeout: 30) else { return }
        UITestWait.screenAtRest(app, "countries \(look)")
        shot("w9-countries-\(look)")
        tap(page("passport.sheet.close"), "close the countries \(look)", timeout: 5)
        UITestWait.disappears(page("passport.sheet.close"), "countries closed \(look)", timeout: 10)
        UITestWait.screenAtRest(app, "passport \(look)")
        shot("w9-passport-\(look)")
    }
}

extension WorldMapUITests {
    /// `shot` a second after the wait for the screen began, at the earliest: the map keeps its
    /// animations (`UITestMotion.motionTests`), its sheets slide in and the film's card comes in, and
    /// neither shows as an element to wait for. XCTest's own wait looked first about a second after
    /// it began; since A100 1c the quick look finds the screen at once, and a shot right after it
    /// caught a sheet on its way (second review of A100 1a-1c, K4).
    func shot(_ name: String, since start: Date) {
        UITestWait.atLeast(1, since: start)
        shot(name)
    }

    /// One look (dark, largest text) from the start page's card on: the map, a trip's sheet and the
    /// film's station card, each shot a second after its tap at the earliest, then the passport. Its own
    /// function since the waits from the tap on (K4) made the test too complex for SwiftLint.
    func mapTripAndFilm(_ card: XCUIElement, _ look: String) {
        guard tap(card, "open Deine Welt \(look)") else { return }
        let map = Date()
        guard UITestWait.appears(page("worldmap.close"), "map \(look)", timeout: 30) else { return }
        shot("w6-map-\(look)", since: map)
        pinsStayClear("map \(look)")
        // The biggest sheet, at the largest text: Apple's link still above it, and no pin on it (A106).
        if look == "largest" { mapLegalLink(look) }
        guard tap(page("worldmap.trip"), "map trip row \(look)", timeout: 15) else { return }
        let sheet = Date()
        UITestWait.appears(page("worldmap.sheet.close"), "trip sheet \(look)", timeout: 10)
        shot("w7-trip-\(look)", since: sheet)
        mapBarKeepsOneLine(look)
        // The film's station card dark and at the largest text (second review 30.11.2026).
        if page("worldmap.play").exists, tap(page("worldmap.play"), "play trip \(look)") {
            let film = Date()
            // As long as in `worldMap()`: the first photo comes after the title card and the first flight.
            if UITestWait.appears(page("worldmap.film.station"), "film station \(look)", timeout: 60) {
                shot("w8-film-\(look)", since: film)
                tap(page("worldmap.film.close"), "close film \(look)")
            }
        }
        passportShot(look)
    }

    /// The new film, since E30-94 (Fuchs 18.12.2026: „Neuer Film wird Standard“) the film of every trip, on the satellite
    /// map. A short pass in a new launch: "Abspielen" in the trip list (A69, as in `worldMap()`) plays the first trip that
    /// is a film on the new film's paper (`worldmap.film.paper`, which only the new film shows), it runs a few seconds,
    /// and closing it brings the trip list back. The first trip of the list may have only its photo story (Mac proof
    /// 49000049938: its sheet had no "Reise abspielen", and the pass played nothing); `worldMap()` has played a trip of
    /// this library as a film from the list before, so a list without "Abspielen" fails here. What it plays is
    /// `FilmDirection` and `FilmJourney` on Linux, the app's choice `FilmSwitchSourceTests`.
    func newFilm() {
        launch()
        if app.tabBars.buttons[UITestScreens.Tabs.german.suggestions].exists { tabButton(UITestScreens.Tabs.german.suggestions).tap() }
        let card = page("startPage.map")
        guard card.waitUntilExists(timeout: 60) else {
            XCTFail("No card Deine Welt (new film)")
            return
        }
        UITestScreens.Cards.reach(card, in: app)
        guard tap(card, "open Deine Welt (new film)"), UITestWait.appears(page("worldmap.close"), "map (new film)", timeout: 30),
              UITestWait.appears(page("worldmap.trip"), "trip list (new film)", timeout: 15) else { return }
        guard page("worldmap.trip.play").waitUntilExists(timeout: 5) else {
            print("UI_STEP_MISSING new film (no trip of the list plays as a film)")
            shot("x-missing-new-film-play")
            XCTFail("No trip of the list has \"Abspielen\": the new film played nothing")
            return
        }
        guard tap(page("worldmap.trip.play"), "play the new film from the trip list") else { return }
        let film = Date()
        // The paper comes with the tap, before the film is worked out (`FilmOpeningCard`), and stays while the route is
        // drawn on it.
        guard UITestWait.appears(page("worldmap.film.paper"), "the new film's paper", timeout: 15) else { return }
        // A few seconds of it: the route drawn on the paper, then the paper going and the light on the satellite map.
        _ = UITestWait.holds(timeout: 8, interval: 0.5) { false }
        shot("w10-new-film", since: film)
        tapOffTheSymbol(page("worldmap.film.close"), "close the new film")
        UITestWait.appears(page("worldmap.trip"), "trip list after the new film", timeout: 15)
    }
}
