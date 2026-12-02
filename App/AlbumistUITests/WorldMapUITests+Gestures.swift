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
    /// away); pulled down it is low again. Then the same by its main button, as a finger does: straight away, slower,
    /// resting a moment before it lets go (Fuchs' iPhone, 18:15, with I-06's fix in the build: it moved "nur wenn ich
    /// ganz genau den kleinen Schieber erwische"; the fix of I-06 had never run here before it was merged). Then by a
    /// trip in the list: low, the list does not scroll, the sheet grows (Mac proof 46935504623: the list scrolled).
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
        func moves(_ how: String, up: () -> Void, down: () -> Void) {
            print("SHEET_TITLE \(how) start y \(Int(top())) of \(Int(height))")
            XCTAssertGreaterThan(top(), height * 0.4, "The sheet does not start low under the map (\(how))")
            up()
            let grew = UITestWait.holds(timeout: 3) { title.isHittable && top() < height * 0.25 }
            print("SHEET_TITLE \(how) up y \(Int(top())) hittable \(title.isHittable)")
            shot("w1b-sheet-up-" + how.replacingOccurrences(of: " ", with: "-"))
            XCTAssertTrue(grew, "Pulled up \(how), the sheet did not grow to the top")
            down()
            let back = UITestWait.holds(timeout: 3) { top() > height * 0.4 }
            print("SHEET_TITLE \(how) down y \(Int(top()))")
            XCTAssertTrue(back, "Pulled down \(how), the sheet did not go back down")
        }
        moves("by its title", up: { pull("the sheet up", by: -height * 0.45) }, down: { pull("the sheet down", by: height * 0.45) })
        func drag(_ element: XCUIElement, _ step: String, by distance: CGFloat) {
            let from = element.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
            UITestOnboarding.clock("drag \(step)")
            from.press(forDuration: 0.02, thenDragTo: from.withOffset(CGVector(dx: 0, dy: distance)), withVelocity: .slow,
                       thenHoldForDuration: 0.2)
        }
        let button = page("worldmap.countryList")
        guard UITestWait.appears(button, "the sheet's main button", timeout: 5) else { return }
        moves("by its button", up: { drag(button, "the sheet up", by: -height * 0.45) },
              down: { drag(button, "the sheet down", by: height * 0.45) })
        // Dragged, not tapped: the map is still there with its sheet.
        XCTAssertTrue(title.exists, "A drag on \"Alle Länder als Liste\" opened the list instead of moving the sheet")
        let trip = page("worldmap.trip")
        guard UITestWait.appears(trip, "a trip in the sheet", timeout: 5) else { return }
        moves("by a trip", up: { drag(trip, "the sheet up by a trip", by: -height * 0.45) },
              down: { pull("the sheet down", by: height * 0.45) })
        // Dragged, not tapped: still the trips, no trip's sheet with its close button.
        XCTAssertFalse(page("worldmap.sheet.close").exists, "A drag on a trip opened it instead of moving the sheet")
    }
}
