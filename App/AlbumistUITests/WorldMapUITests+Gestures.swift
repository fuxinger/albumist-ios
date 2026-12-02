import XCTest
import UIKit

/// What Fuchs' iPhone showed and these tests had missed (2.12.2026): a button that takes taps only on its symbol (I-05),
/// a sheet nobody had pulled (I-06).
extension WorldMapUITests {
    /// Taps a round button once near its edge, off its symbol, as a thumb does (Fuchs' iPhone, 2.12.2026, I-05: "das X
    /// muss einige Male geklickt werden, bis es schließt"; only the xmark took taps, and these tests had tapped the
    /// middle of each button). The button must be at least 44 points, so the tap lands beside the symbol.
    @discardableResult
    func tapOffTheSymbol(_ element: XCUIElement, _ step: String, timeout: TimeInterval = 15) -> Bool {
        guard element.waitUntilExists(timeout: timeout) else {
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
    func sheetMoves() {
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
