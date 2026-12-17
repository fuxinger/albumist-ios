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
    /// Pulled down from low it keeps only its edge with the title (`sheetKeepsItsEdge`). A pull down lets go slowly,
    /// resting a moment, so the sheet stops low and does not fly on to its edge.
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
        func drag(_ element: XCUIElement, _ step: String, by distance: CGFloat) {
            let from = element.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
            UITestOnboarding.clock("drag \(step)")
            from.press(forDuration: 0.02, thenDragTo: from.withOffset(CGVector(dx: 0, dy: distance)), withVelocity: .slow,
                       thenHoldForDuration: 0.2)
        }
        func isLow() -> Bool { top() > height * 0.4 && top() < height * 0.8 }
        func moves(_ how: String, up: () -> Void, down: () -> Void) {
            print("SHEET_TITLE \(how) start y \(Int(top())) of \(Int(height))")
            XCTAssertTrue(isLow(), "The sheet does not start low under the map (\(how))")
            up()
            let grew = UITestWait.holds(timeout: 3) { title.isHittable && top() < height * 0.25 }
            print("SHEET_TITLE \(how) up y \(Int(top())) hittable \(title.isHittable)")
            shot("w1b-sheet-up-" + how.replacingOccurrences(of: " ", with: "-"))
            XCTAssertTrue(grew, "Pulled up \(how), the sheet did not grow to the top")
            down()
            let back = UITestWait.holds(timeout: 3) { isLow() }
            print("SHEET_TITLE \(how) down y \(Int(top()))")
            XCTAssertTrue(back, "Pulled down \(how), the sheet did not go back down to low")
        }
        moves("by its title", up: { pull("the sheet up", by: -height * 0.45) }, down: { drag(title, "the sheet down", by: height * 0.4) })
        let button = page("worldmap.countryList")
        guard UITestWait.appears(button, "the sheet's main button", timeout: 5) else { return }
        moves("by its button", up: { drag(button, "the sheet up", by: -height * 0.45) },
              down: { drag(button, "the sheet down", by: height * 0.4) })
        // Dragged, not tapped: the map is still there with its sheet.
        XCTAssertTrue(title.exists, "A drag on \"Alle Länder als Liste\" opened the list instead of moving the sheet")
        let trip = page("worldmap.trip")
        guard UITestWait.appears(trip, "a trip in the sheet", timeout: 5) else { return }
        moves("by a trip", up: { drag(trip, "the sheet up by a trip", by: -height * 0.45) },
              down: { drag(title, "the sheet down", by: height * 0.4) })
        // Dragged, not tapped: still the trips, no trip's sheet with its close button.
        XCTAssertFalse(page("worldmap.sheet.close").exists, "A drag on a trip opened it instead of moving the sheet")
        sheetKeepsItsEdge(title, height: height, top: top, drag: drag)
    }

    /// Pulled down from low, the sheet keeps only its edge: the grabber and the title, the world above it almost whole
    /// (Fuchs' iPhone, 4.12.2026: "Deine Reisen sollte sich auch ganz runterziehen lassen, so dass man nur noch den
    /// oberen Rand zum hochziehen hat und die Welt fast ganz sieht"). The map moved by hand there offers "Alle Reisen",
    /// which shows all trips above the edge, no pin under the bar or another (Z246); pulled up by its title the sheet is
    /// low again.
    private func sheetKeepsItsEdge(_ title: XCUIElement, height: CGFloat, top: () -> CGFloat,
                                   drag: (XCUIElement, String, CGFloat) -> Void) {
        drag(title, "the sheet to its edge", height * 0.3)
        let edge = UITestWait.holds(timeout: 3) { top() > height * 0.8 && title.isHittable }
        print("SHEET_TITLE edge y \(Int(top())) of \(Int(height)) hittable \(title.isHittable)")
        shot("w1c-sheet-edge")
        // With nothing near Apple's link: does XCTest call it hittable here (A106, `mapLegalLink`)? Only for the log.
        mapLegalLinkFact("sheet at its edge")
        XCTAssertTrue(edge, "Pulled down from low, the sheet did not keep its edge with the title in sight")
        // At all trips the bar has no "Alle Reisen"; moved by hand, the map offers it (MapKit marks the position
        // `positionedByUser`), and it frames all trips for the sheet at its edge (Z246).
        let all = page("worldmap.all")
        if dragMapByHand("the map by hand at the sheet's edge"),
           UITestWait.appears(all, "\"Alle Reisen\" after moving the map by hand", timeout: 3) {
            all.tap()
        }
        pinsStayClear("all trips over the sheet's edge")
        shot("w1d-sheet-edge-all")
        XCTAssertTrue(top() > height * 0.8, "\"Alle Reisen\" moved the sheet up from its edge")
        drag(title, "the sheet up from its edge", -height * 0.3)
        let low = UITestWait.holds(timeout: 3) { top() > height * 0.4 && top() < height * 0.8 }
        print("SHEET_TITLE back from the edge y \(Int(top()))")
        XCTAssertTrue(low, "Pulled up by its title, the sheet did not come back low from its edge")
        // A pin chosen at the edge brings the sheet up, and the map shows what it chose above the sheet as it stands
        // then (second check 4.12.2026, M1: the map framed down to the edge, and the sheet coming up covered the south).
        drag(title, "the sheet to its edge again", height * 0.3)
        _ = UITestWait.holds(timeout: 3) { top() > height * 0.8 }
        guard let pin = ["country", "trip", "place"].map({ page("worldmap.pin.\($0)") }).first(where: { $0.exists && $0.isHittable }) else {
            print("UI_STEP_MISSING a pin to choose at the sheet's edge (none on screen)")
            // Back up by the title, so the next steps find the trips (PR #102 run 48223517959: only a group's pin over
            // the edge, the sheet stayed there, "map trip row" missing).
            drag(title, "the sheet up from its edge again", -height * 0.3)
            _ = UITestWait.holds(timeout: 3) { top() > height * 0.4 && top() < height * 0.8 }
            return
        }
        pin.tap()
        let raised = UITestWait.holds(timeout: 3) { top() > height * 0.4 && top() < height * 0.8 }
        XCTAssertTrue(raised, "A pin chosen at the sheet's edge did not bring the sheet up")
        pinsStayClear("a pin chosen at the sheet's edge")
        shot("w1e-pin-from-the-edge")
        if page("worldmap.sheet.close").exists { page("worldmap.sheet.close").tap() }
    }

    /// Moves the map a little to the side by hand, from a point between the bar and the sheet away from every pin (a drag
    /// that starts on a pin may press it). Whether the pins moved: only then did the drag reach Apple's map.
    func dragMapByHand(_ step: String) -> Bool {
        let before = pinFrames()
        guard let bar = (try? page("worldmap.close").snapshot())?.frame, let sheetTop = mapSheetTop(), sheetTop > bar.maxY + 60 else {
            print("UI_STEP_MISSING \(step) (no room between the bar and the sheet)")
            return false
        }
        let window = app.windows.firstMatch
        let width = window.frame.width
        let line = (bar.maxY + sheetTop) / 2
        let points = [0.5, 0.25, 0.75, 0.12, 0.88].map { CGPoint(x: width * $0, y: line) }
        guard let start = points.first(where: { point in !before.contains { $0.insetBy(dx: -24, dy: -24).contains(point) } }) else {
            print("UI_STEP_MISSING \(step) (pins all along the line between the bar and the sheet)")
            return false
        }
        let from = window.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: start.x, dy: start.y))
        UITestOnboarding.clock("drag \(step)")
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: width * 0.2, dy: 0)), withVelocity: .slow,
                   thenHoldForDuration: 0.2)
        let moved = UITestWait.holds(timeout: 3) {
            self.pinFrames().contains { pin in !before.contains { abs($0.minX - pin.minX) < 2 && abs($0.minY - pin.minY) < 2 } }
        }
        print((moved ? "UI_STEP_OK " : "UI_STEP_MISSING ") + "\(step) (from \(Int(start.x)),\(Int(start.y)); pins "
              + (moved ? "moved)" : "did not move)"))
        return moved
    }

    /// Where the map's pins stand, from one snapshot of the app.
    private func pinFrames() -> [CGRect] {
        guard let root = try? app.snapshot() else { return [] }
        var frames: [CGRect] = []
        var stack = [root]
        while let node = stack.popLast() {
            if node.identifier.hasPrefix("worldmap.pin.") { frames.append(node.frame) }
            stack.append(contentsOf: node.children)
        }
        return frames
    }
}
