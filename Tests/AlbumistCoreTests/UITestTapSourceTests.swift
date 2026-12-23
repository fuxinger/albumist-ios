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
}
