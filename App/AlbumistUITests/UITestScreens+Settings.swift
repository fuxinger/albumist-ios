import XCTest

/// The settings as the UI tests reach them (`UITestScreens`; a file of its own for SwiftLint's file length).
extension UITestScreens {
    @MainActor
    enum Settings {
        /// E30-134: once something is sorted, the first section of the settings has the ring above the analysis; its sheet
        /// "Sortiert" leads to the switches that decide what counts, further down in the same settings. That the settings
        /// scroll there once the sheet is gone shows only on a device. From the start page and back to it.
        ///
        /// `albumsMade`: test1 made its albums on this library, so the ring must be there. Without them nothing is sorted,
        /// and the row stays away (U-01).
        static func sortedLeadsToWhatCounts(_ app: XCUIApplication, albumsMade: Bool) {
            let what = "settings: what is sorted"
            UITestWait.clearSystemAlert("before the settings for the sorted count")
            app.tap(id: "overview.settings", "\(what), open the settings", timeout: 10)
            guard app.waitFor(id: "settings.done", "\(what), settings open", timeout: 20).exists else { return }
            defer {
                app.tap(id: "settings.done", "\(what), close the settings", timeout: 10)
                UITestWait.disappears(app.buttons["settings.done"], "\(what), back on the start page", timeout: 10)
            }
            let row = app.buttons["settings.sorted"]
            guard row.waitUntilExists(timeout: 10) else {
                print(albumsMade ? "UI_STEP_MISSING \(what)" : "UI_FACT \(what): no ring, no albums made on this library yet")
                XCTAssertFalse(albumsMade, "The settings do not show how much is sorted (settings.sorted), though albums were made")
                return
            }
            let analysis = app.buttons["analysis.summary"]
            XCTAssertTrue(analysis.exists && row.frame.minY < analysis.frame.minY, "The ring is not above the analysis in the settings")
            app.tap(id: "settings.sorted", "\(what), its sheet", timeout: 5)
            app.tap(id: "sorted.settings", "\(what), change what counts", timeout: 10)
            UITestWait.disappears(app.buttons["sorted.settings"], "\(what), its sheet closed", timeout: 10)
            let counts = app.switches.matching(identifier: "settings.counts").firstMatch
            let shown = UITestWait.holds(timeout: 10) { counts.exists && counts.isHittable }
            print(shown ? "UI_STEP_OK \(what), the switches are on screen" : "UI_STEP_MISSING \(what), the switches are on screen")
            XCTAssertTrue(shown, "\"Was zählt, ändern\" does not bring the switches of \"Zählt als sortiert\" on screen")
        }
    }
}
