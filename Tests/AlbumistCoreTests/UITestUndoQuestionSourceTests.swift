import Foundation
import Testing
import AlbumistTestSupport

/// How the UI tests answer "Alles rückgängig machen?", read as source: they build only on a Mac.
@Suite("UI tests: the question before everything is taken back")
struct UITestUndoQuestionSourceTests {
    /// On a starved Mac the app drew "Alles rückgängig machen?" for 8.8 s; the test had given up after 8 s, and the two tests after
    /// it failed at the plan it left open, like faults of their own (run 51367907259, Z492). The question, as the app words it, has
    /// 30 s of its own and is told from the button behind it, a late one is counted, and the tests after name the consequence.
    @Test func theUndoQuestionIsWaitedForBeforeItsButton() throws {
        let overview = try AppSource.read("App/Albumist/Views/OverviewView.swift")
        let device = try AppSource.read("App/AlbumistUITests/DeviceConditionUITests.swift")
        #expect(overview.contains(".confirmationDialog(\"Alles rückgängig machen?\", isPresented: $confirmUndo, titleVisibility: .visible)"))
        #expect(device.contains("guard confirm(\"Alles rückgängig machen?\", with: \"Alles rückgängig machen\","))
        let confirm = try #require(AppSource.body(of: "private func confirm(", in: device))
        let question = try #require(confirm.range(of: "app.staticTexts[question].waitUntilExists(timeout: 30)"))
        let button = try #require(confirm.range(of: "asked && UITestWait.holds(timeout: 8)"))
        #expect(question.upperBound < button.lowerBound)
        #expect(confirm.contains("if asked, took >= 8 {") && confirm.contains("UI_FLAKY_RETRY \\(UITestWait.testID(self))"))

        #expect(overview.contains(".accessibilityIdentifier(\"interrupted.resume\")"))
        let left = try #require(AppSource.body(of: "static func hasPlanLeftOpen(", in: try UITestScreensSource.read()))
        #expect(left.contains("app.buttons[\"interrupted.resume\"].exists") && left.contains("XCTFail(\"Only a consequence: "))
        let frame = try AppSource.read("App/AlbumistUITests/FrameUITests.swift")
        for (test, source) in [("func test08_RemoveManagedAlbumAndUndo(", device), ("func test3_CreateFromCardThenUndo(", frame)] {
            #expect(try #require(AppSource.body(of: test, in: source)).contains("guard !UITestScreens.StartPage.hasPlanLeftOpen(app)"), "\(test)")
        }
    }
}
