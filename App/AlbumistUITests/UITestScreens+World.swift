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
