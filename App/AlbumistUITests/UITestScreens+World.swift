import XCTest

extension UITestScreens {
    /// The globe behind the start page's tile "Weltkugel" (E30-111): from it one more tap opens Apple's map.
    @MainActor
    enum World {
        static func close(_ app: XCUIApplication) -> XCUIElement { app.buttons["world.close"].firstMatch }
        static func map(_ app: XCUIApplication) -> XCUIElement { app.buttons["world.map"].firstMatch }

        /// The globe's way to Apple's map, where it is there: the caller times and checks the map itself.
        static func tapMap(_ app: XCUIApplication) {
            let map = map(app)
            if map.exists { map.tap() }
        }

        /// The trip's card in the middle of the globe's row, or the one nearest to it; nil without a card. The row keeps cards far beside
        /// the screen in the tree, so the first match may lie where no finger reaches: after the earth was pulled by hand the row stood
        /// at the sixth trip, and XCTest ended the test at the first one ("Failed to determine hittability", night run 52043578495,
        /// Z592). From one snapshot; the card's words pick it.
        static func middleCard(_ app: XCUIApplication) -> XCUIElement? {
            guard let root = try? app.snapshot() else { return nil }
            var cards: [(label: String, frame: CGRect)] = [], stack: [any XCUIElementSnapshot] = [root]
            while let node = stack.popLast() {
                if node.identifier == "world.trip" { cards.append((node.label, node.frame)) }
                stack.append(contentsOf: node.children)
            }
            let middle = root.frame.midX
            guard let nearest = cards.min(by: { abs($0.frame.midX - middle) < abs($1.frame.midX - middle) }) else { return nil }
            print("UI_FACT the globe's row has \(cards.count) cards in the tree, '\(nearest.label)' in the middle at \(nearest.frame)")
            let named = NSPredicate(format: "label == %@", nearest.label) // text: the trip's name picks its card
            return app.descendants(matching: .any).matching(identifier: "world.trip").matching(named).firstMatch
        }

        /// Closes the globe that comes back once the map, or the passport over it, is closed. True when it is gone.
        @discardableResult
        static func leave(_ app: XCUIApplication, timeout: TimeInterval = 10) -> Bool {
            let close = close(app)
            guard UITestWait.holds(timeout: timeout, { close.exists && close.isHittable }) else {
                print("UI_STEP_MISSING close the globe")
                return false
            }
            close.tap()
            return UITestWait.holds(timeout: timeout) { !close.exists }
        }
    }
}
