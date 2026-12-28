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
}
