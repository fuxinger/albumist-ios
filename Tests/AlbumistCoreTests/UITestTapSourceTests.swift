import Testing
import AlbumistTestSupport

@Suite("The taps of the UI tests")
struct UITestTapSourceTests {
    /// Full run 51258037025: the test tapped "Rest rückgängig machen" while the button was greyed out and its wheel turned, and went on
    /// as if it had tapped (Z445). Every `tap` of the UI tests waits until its button takes one, before it taps.
    @Test func everyTapWaitsUntilItsButtonTakesOne() throws {
        let files = AppSource.swiftFiles(under: "App/AlbumistUITests")
        var found = 0
        for file in files {
            let source = try AppSource.read(file)
            for start in ["func tap(_ element: XCUIElement, _ step: String", "func tap(id: String"] {
                guard source.contains(start) else { continue }
                found += 1
                let tap = try #require(AppSource.body(of: start, in: source), "\(file)")
                let waits = try #require(tap.firstRange(of: "UITestWait.enabled("), "\(file): taps a greyed out button")
                let taps = try #require(tap.firstRange(of: "element.tap()"), "\(file)")
                #expect(waits.lowerBound < taps.lowerBound, "\(file)")
            }
        }
        #expect(found == 12, "\(found) helpers")
    }

    /// The simulator's first keyboard may hold the app still for many seconds; a test that typed right after its tap typed into nothing (UI run
    /// 53101819692, `test05`). Whatever is typed, but the return that ends it, waits for the keyboard first.
    @Test func nothingIsTypedBeforeTheKeyboardIsThere() throws {
        var typed = 0
        for file in AppSource.swiftFiles(under: "App/AlbumistUITests") {
            let lines = try AppSource.read(file).components(separatedBy: "\n")
            for (index, line) in lines.enumerated() where line.contains(".typeText(") && !line.contains(".typeText(\"\\n\")") {
                typed += 1
                let before = lines[max(0, index - 5)..<index].joined(separator: "\n")
                #expect(before.contains("UITestWait.keyboard(for: "), "\(file):\(index + 1)")
            }
        }
        #expect(typed >= 9, "only \(typed) found")
    }

    /// Full run 51544517030: right after its launch the app stood still for 3.2 s, longer than the flow tests wait for the start page's title.
    /// They took the first button of its bar for "back": it was the gear, and the settings lay over everything they tapped next.
    @Test func theWayBackNeverTapsTheGearOfTheStartPage() throws {
        let page = try AppSource.read("App/Albumist/Views/Start/Stage/TravelStagePage.swift")
        #expect(page.contains(".accessibilityIdentifier(\"overview.settings\")"), "the gear has another name now: the tests below look for this one")
        let back = try #require(AppSource.body(of: "static func back(_ app: XCUIApplication)", in: try UITestScreensSource.read()))
        let gear = try #require(back.firstRange(of: ".identifier == \"overview.settings\" {"), "the gear passes for a back button: \(back)")
        let leaves = try #require(back[gear.upperBound...].firstRange(of: "return"), "\(back)")
        let taps = try #require(back.firstRange(of: ".tap()"), "\(back)")
        #expect(leaves.lowerBound < taps.lowerBound, "\(back)")
        #expect(back.components(separatedBy: ".tap()").count == 2, "a tap beside the checked one: \(back)")
        // Every blind way back goes through it. Left out: the accessibility walk has a check of its own (its `back(_:confirmed:)`).
        for file in AppSource.swiftFiles(under: "App/AlbumistUITests") where !file.hasSuffix("/AccessibilityUITests.swift") {
            #expect(!(try AppSource.read(file).contains("if bar.buttons.firstMatch.exists { bar.buttons.element(boundBy: 0).tap() }")), "\(file)")
        }
        // Without a tap the loop only waits again: five looks of two seconds.
        let flow = try AppSource.read("App/AlbumistUITests/AlbumistFlowUITests.swift")
        let start = try #require(AppSource.body(of: "private func backToStartPage()", in: flow))
        #expect(start.contains("timeout: 2") && start.contains("steps < 4") && start.contains("back()"), "\(start)")
    }

    /// Full run 52313033906: after "Weiter" the app starts the analysis by itself, and its button says "Analyse starten" until the start page
    /// is drawn. test1c found it in that moment, tapped, and the button was gone ("no matches found"). After "Weiter" the tabs come first.
    @Test func afterWeiterNoTestTapsAnalyseStartenBeforeTheTabs() throws {
        let app = try AppSource.read("App/Albumist/Views/OnboardingView.swift")
        let asks = try #require(AppSource.body(of: "private func askForAccess()", in: app))
        #expect(asks.contains("if model.access.canRead { start() }"), "the app no longer goes on by itself after \"Weiter\": \(asks)")

        let onboarding = try AppSource.read("App/AlbumistUITests/UITestOnboarding.swift")
        let passes = try #require(AppSource.body(of: "static func passAccessPage(_ app: XCUIApplication)", in: onboarding))
        let weiter = try #require(passes.firstRange(of: "ask.tap()"), "\(passes)")
        let tabs = try #require(passes.firstRange(of: "if tabs.waitUntilExists(timeout: 30) { return true }"), "\(passes)")
        let starts = try #require(passes.firstRange(of: "start.tap()"), "\(passes)")
        #expect(weiter.lowerBound < tabs.lowerBound && tabs.lowerBound < starts.lowerBound, "\(passes)")
        #expect(passes.components(separatedBy: "start.tap()").count == 2, "a tap beside the checked one: \(passes)")

        let device = try AppSource.read("App/AlbumistUITests/DeviceConditionUITests.swift")
        let walks = try #require(AppSource.body(of: "private func onboarding(_ choice: PhotoChoice)", in: device))
        let later = try #require(walks.firstRange(of: "startsByHand = Date().addingTimeInterval(15)"), "\(walks)")
        let checks = "if Date() >= startsByHand, startButton.exists, startButton.isHittable { startButton.tap() }"
        let checked = try #require(walks.firstRange(of: checks), "\(walks)")
        #expect(later.lowerBound < checked.lowerBound, "\(walks)")
        #expect(walks.components(separatedBy: "startButton.tap()").count == 2, "a tap beside the checked one: \(walks)")

        // Every other test goes through `passAccessPage`: a tap of its own on the button would bring the race back.
        for file in AppSource.swiftFiles(under: "App/AlbumistUITests") {
            #expect(!(try AppSource.read(file).contains("buttons[\"onboarding.start\"].tap()")), "\(file)")
        }
    }

    /// The same run: test1c stopped after its plan and left its albums, so two trips of the start page said "Angelegt", and test3 failed over
    /// "Multiple matching elements found". It opens the card of the trip it made itself.
    @Test func theMadeCardIsFoundByItsTrip() throws {
        for file in AppSource.swiftFiles(under: "App/AlbumistUITests") {
            #expect(!(try AppSource.read(file).contains("[\"suggestion.card.made\"]")), "\(file): any card \"Angelegt\", also one of a test before")
        }
        let page = try AppSource.read("App/AlbumistUITests/FrameUITests+MadePage.swift")
        let checks = try #require(AppSource.body(of: "func checkTheMadePage(of trip: String?", in: page))
        let itsCard = /"suggestion\.card\.made"\)\)\s*\.containing\(NSPredicate\(format: "label BEGINSWITH %@", title\)\)\.firstMatch/
        #expect(checks.contains(itsCard), "\(checks)")
        let makes = try #require(AppSource.body(of: "func makeOnTheStartPage(banner: XCUIElement)", in: page))
        #expect(makes.contains("return name"), "\(makes)")
        let card = try AppSource.read("App/Albumist/Views/Start/StartTripCard.swift")
        #expect(card.contains("\"suggestion.card.\\(made ? \"made\" : text.action.kind)\""), "the card of a made trip has another name now")
    }
}
