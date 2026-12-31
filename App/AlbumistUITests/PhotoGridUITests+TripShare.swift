import XCTest

/// A trip as a picture (A68), from its page (`openTrip`): the preview, another photo out of all, the photo moved with the finger without
/// closing the sheet, and iOS' own share sheet over it. Nothing is sent. What the picture shows is tested without the simulator
/// (`TripPictureTests`), how the sheet looks in `ScreenImageTests.tripShare`, the finished file in `TripShareAppTests`.
extension PhotoGridUITests {
    func test4_ATripIsSharedAsAPicture() {
        continueAfterFailure = true
        prepare("PhotoGridUITests.test4")
        guard tap(tabButton(UITestScreens.Tabs.german.suggestions), "test4: tab Reisen"), openTrip("test4") else { return }
        guard tap(app.buttons["tripShare.open"], "test4: Als Bild teilen") else { return }
        let preview = app.element(id: "tripShare.preview"), go = app.buttons["tripShare.go"]
        guard UITestWait.appears(preview, "test4: the picture of the trip", timeout: 20) else {
            shot("x-trip-share-none")
            XCTFail("The sheet shows no picture (refused: \(app.element(id: "tripShare.none").exists))")
            return
        }
        print("UI_FACT test4: the picture says '\(preview.label)'")
        let first = app.buttons.matching(identifier: "tripShare.photo").firstMatch
        XCTAssertTrue(first.waitUntilExists(timeout: 20), "No photo of the trip is offered")
        XCTAssertTrue(UITestWait.holds(timeout: 5) { first.isSelected }, "The first photo offered is not on the picture")
        UITestWait.screenAtRest(app, "test4: the picture at rest")
        shot("trip-share")

        // Down and back up over the picture: the photo moves, the sheet stays.
        let middle = preview.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
        middle.press(forDuration: 0.05, thenDragTo: preview.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)))
        XCTAssertTrue(UITestWait.never("the sheet closes while the photo is moved", for: 2) { !go.exists }, "Moving the photo closed the sheet")

        choosesOutOfAll(first)
        guard tap(go, "test4: Teilen", timeout: 10) else { return }
        let system = app.otherElements.matching(NSPredicate(format: "identifier == %@", "ActivityListView")).firstMatch, copy = app.cells.firstMatch
        let isShown = UITestWait.holds(timeout: 20) { system.exists || copy.exists }
        print(isShown ? "UI_STEP_OK test4: iOS' share sheet" : "UI_STEP_MISSING test4: iOS' share sheet")
        XCTAssertTrue(isShown, "\"Teilen\" did not open iOS' share sheet")
        UITestWait.screenAtRest(app, "test4: iOS' share sheet at rest")
        shot("trip-share-system")
    }

    /// "Alle Fotos", the first photo there that can be taken, and back: it is on the picture.
    private func choosesOutOfAll(_ first: XCUIElement) {
        guard tap(app.buttons["tripShare.all"], "test4: Alle Fotos", timeout: 5) else { return }
        let photos = app.buttons.matching(identifier: "tripShare.pick")
        guard photos.firstMatch.waitUntilExists(timeout: 10) else { return XCTFail("\"Alle Fotos\" shows no photo") }
        UITestWait.screenAtRest(app, "test4: all photos at rest")
        shot("trip-share-all")
        let other = photos.matching(NSPredicate(format: "enabled == true AND selected == false")).firstMatch
        guard tap(other, "test4: another photo", timeout: 5) else { return }
        XCTAssertTrue(UITestWait.holds(timeout: 10) { !photos.firstMatch.exists && first.exists }, "The sheet did not come back after the choice")
        let isOnIt = UITestWait.holds(timeout: 5) {
            app.buttons.matching(identifier: "tripShare.photo").matching(NSPredicate(format: "selected == true")).firstMatch.exists
        }
        XCTAssertTrue(isOnIt, "The photo taken out of all is not on the picture")
        shot("trip-share-chosen")
    }
}
