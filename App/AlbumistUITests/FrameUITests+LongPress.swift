import XCTest
import UIKit

/// The long presses of test4: a card, a photo of "Unsortiert", one while selecting and a suggestion's photo (SwiftLint's file length).
extension FrameUITests {
    /// An item of an open menu by its identifier, or by its name where the menu does not pass
    /// the identifier on.
    func menuItem(_ identifier: String, _ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == %@ OR label == %@", identifier, name)).firstMatch
    }

    /// The menu's items as the tree lists them, for the log: whether the identifiers reach the
    /// system's menu is itself worth knowing.
    private func logMenu(_ what: String, prefix: String) {
        let items = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).allElementsBoundByIndex
        print("UI_FACT \(what) menu: \(items.map { "\($0.identifier)='\($0.label)'" })")
    }

    /// The photo is lifted as large as the screen leaves room for (I-04): its menu still lies
    /// whole on the screen, every item in reach, nothing scrolled away. Where the items lie goes
    /// to the log, to measure how much room the lift leaves (`PhotoMenu.previewHeightShare`).
    private func expectWholeMenu(_ items: [XCUIElement], _ what: String) {
        let screen = app.frame
        print("UI_FACT \(what) menu items at \(items.map { $0.frame.integral }) on a screen of \(screen.integral)")
        UITestWait.until("\(what): its menu whole on the screen, every item in reach", timeout: 3) {
            items.allSatisfy { $0.exists && $0.isHittable && screen.contains($0.frame) }
        }
    }

    /// A finger resting on `element`, longer than the half second after which iOS lifts it.
    private func pressLong(_ element: XCUIElement, _ step: String) {
        element.press(forDuration: 1.2)
        print("UI_STEP_OK long press: \(step)")
    }

    /// `pressLong` on a card of the sideways shelf, whose frame (`frame`, read before the press) can stand partly beyond
    /// the screen's side: then on the middle of its part on the screen, as `UITestScreens.Cards.tapAction` taps since
    /// PR #103. A press on the middle of such a card lands beside the screen and no menu comes (Z295: PR #171, runs
    /// 49984242243 and 50002752018, the shelf's second card from x 294 on a screen 402 pt wide, twice no menu). The same
    /// for one whose middle lies under a bar or off the top (Z447).
    func pressLongOnScreen(_ element: XCUIElement, frame: CGRect, _ step: String) {
        let screen = app.frame, band = UITestScreens.Cards.visibleBand(app)
        print("UI_FACT \(step) at \(frame.integral) on a screen of \(screen.integral)")
        guard frame.minX < screen.minX || frame.maxX > screen.maxX || frame.midY < band.top || frame.midY > band.bottom else {
            pressLong(element, step)
            return
        }
        guard let point = ReachPlan.tapPoint(for: frame, top: band.top, bottom: band.bottom, left: screen.minX,
                                             right: screen.maxX) else {
            print("UI_FACT \(step): no part of it on the screen, pressed at its middle")
            pressLong(element, step)
            return
        }
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: point.x, dy: point.y)).press(forDuration: 1.2)
        print("UI_FACT \(step) stood beyond the screen's side or a bar, pressed at \(Int(point.x)),\(Int(point.y))")
        print("UI_STEP_OK long press: \(step)")
    }

    /// The places a tap beside an open menu may go: not on the lifted view (`pressed`, its frame
    /// before the press, as a band across the screen, since the lift may move it a little) and
    /// not in the column of the menu's items (`items`).
    private func besideTheMenu(pressed: CGRect, items: [CGRect]) -> [CGPoint] {
        let screen = app.frame
        let blocked = [CGRect(x: screen.minX, y: pressed.minY - 32, width: screen.width, height: pressed.height + 64)]
            + items.map { CGRect(x: $0.minX - 16, y: screen.minY, width: $0.width + 32, height: screen.height) }
        let points = [
            CGPoint(x: screen.maxX - 24, y: screen.minY + 90), CGPoint(x: screen.minX + 24, y: screen.minY + 90),
            CGPoint(x: screen.maxX - 24, y: screen.maxY - 130), CGPoint(x: screen.minX + 24, y: screen.maxY - 130),
            CGPoint(x: screen.maxX - 24, y: screen.midY), CGPoint(x: screen.minX + 24, y: screen.midY),
        ]
        return points.filter { point in !blocked.contains { $0.contains(point) } }
    }

    /// Closes an open menu with a tap on the dimmed screen beside it, as a person does: true once
    /// `item` is gone. Nothing of the screen below is reached (the dimmed layer takes the tap).
    @discardableResult
    private func closeMenu(_ item: XCUIElement, pressed: CGRect, items: [CGRect], _ step: String) -> Bool {
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let screen = app.frame
        for point in besideTheMenu(pressed: pressed, items: items).prefix(3) {
            origin.withOffset(CGVector(dx: point.x - screen.minX, dy: point.y - screen.minY)).tap()
            if UITestWait.holds(timeout: 3, { !item.exists }) {
                print("UI_STEP_OK \(step) (tap at \(Int(point.x)),\(Int(point.y)))")
                return true
            }
        }
        print("UI_STEP_MISSING \(step)")
        shot("x-menu-stays-" + step.replacingOccurrences(of: " ", with: "-"))
        XCTFail("\(step): the menu did not close on a tap beside it")
        return false
    }

    /// The photos of "Unsortiert" (named by their date), or of "Unsicher" when "Unsortiert" has
    /// none left (as in AlbumistFlowUITests.test1b).
    private func unsortedPhotos() -> XCUIElementQuery {
        let photos = app.buttons.matching(NSPredicate(format: "label MATCHES %@", ".*20[0-9][0-9].*"))
        if !photos.firstMatch.waitUntilExists(timeout: 10) {
            UITestScreens.Unsorted.show(app, "uncertain", named: "Unsicher", "uncertain photos for the long press")
            _ = photos.firstMatch.waitUntilExists(timeout: 10)
        }
        return photos
    }

    /// A card of the start page: it lifts with its menu, and a tap beside the menu closes it
    /// with nothing done (the card is still there, no question, no sheet).
    func longPressACard() {
        guard let card = UITestScreens.Cards.first(app, swipes: 4) else {
            print("UI_STEP_MISSING a suggestion card on the start page")
            XCTFail("No suggestion card on the start page to press long")
            return
        }
        let body = card.buttons["photoCard.body"]
        UITestScreens.Cards.reach(body, in: app)
        // One swipe can fling the card from under the tab bar up under the navigation bar, and `reach` does not turn back
        // (Z447, night run 51261275913: the card at y -163 to 119, pressed at y -22, no menu).
        UITestScreens.Cards.bring(body, in: app)
        // Read before the press: the lifted card is drawn apart from the page.
        let identifier = card.identifier
        let name = body.label
        let pressed = body.frame
        pressLongOnScreen(body, frame: pressed, "card '\(name)'")
        let notNow = menuItem("suggestionMenu.notNow", "Nicht jetzt")
        guard UITestWait.appears(notNow, "the card's menu with \"Nicht jetzt\"", timeout: 5) else {
            shot("x-card-without-menu")
            return
        }
        logMenu("card", prefix: "suggestionMenu.")
        shot("longpress-card")
        guard closeMenu(notNow, pressed: pressed, items: [notNow.frame], "card menu closed by a tap beside it") else { return }
        let same = app.descendants(matching: .any).matching(identifier: identifier)
            .containing(NSPredicate(format: "identifier == %@ AND label == %@", "photoCard.body", name)).firstMatch
        XCTAssertTrue(same.waitUntilExists(timeout: 5), "After closing its menu the card '\(name)' is gone")
        // A sheet or question that the tap beside the menu set off late: watched for a second, as XCTest's own wait
        // gave it before A100 1c (second review of 1a-1c, M1).
        UITestWait.never("closing the card's menu leaves no question or sheet", for: 1) {
            app.sheets.firstMatch.exists || app.alerts.firstMatch.exists
        }
    }

    /// A photo of "Unsortiert": it lifts with its three items, and "Ansehen" opens it large.
    func longPressAnUnsortedPhoto() {
        let title = UITestScreens.Tabs.german.unsorted
        guard tap(tabButton(title), "tab \(title) for the long press") else { return }
        let photo = unsortedPhotos().element(boundBy: 0)
        guard photo.exists else {
            print("UI_STEP_MISSING a photo in \(title) to press long")
            XCTFail("\"\(title)\" and \"Unsicher\" show no photo to press long")
            return
        }
        pressLong(photo, "a photo of \(title)")
        let view = menuItem("photoMenu.view", "Ansehen")
        guard UITestWait.appears(view, "the photo's menu with \"Ansehen\"", timeout: 5) else {
            shot("x-photo-without-menu")
            return
        }
        let add = menuItem("photoMenu.addToAlbum", "Zu Album hinzufügen …")
        let ignore = app.buttons.matching(NSPredicate(format: "identifier IN %@ OR label IN %@",
                                                      ["photoMenu.ignore", "photoMenu.unignore"],
                                                      ["Ignorieren", "Nicht mehr ignorieren"])).firstMatch
        XCTAssertTrue(add.exists, "The photo's menu has no \"Zu Album hinzufügen …\"")
        XCTAssertTrue(ignore.exists, "The photo's menu has neither \"Ignorieren\" nor \"Nicht mehr ignorieren\"")
        logMenu("photo", prefix: "photoMenu.")
        expectWholeMenu([view, add, ignore], "a photo of \(title)")
        shot("longpress-photo")
        guard tap(view, "Ansehen in the photo's menu") else { return }
        let close = app.buttons["viewer.close"]
        guard UITestWait.appears(close, "the photo opened from its menu", timeout: 10) else { return }
        pullDownWhileBusy(close)
    }

    /// The app's record of test4's launch (`-AlbumistUITestProgressLog`): in the runner's temporary
    /// folder, which the simulator's app reaches on the Mac.
    static var pullRecord: String { NSTemporaryDirectory() + "frame-pull-record.txt" }

    /// Z118: a calm pull of 115 pt that rests 0.3 s before it lifts closes the photo, also when the
    /// app's main thread is busy for 3 s as the pull begins (`-AlbumistUITestBusyPull 3` in test4's
    /// launch), longer than the whole pull, so the rest of the pull and the lift reach it together,
    /// as under Mac load (UI run 48431996662: UIKit's pan ended at 0,50 at 232 pt/s). Held 1 s
    /// (Mac proof 48483943069), the lift came after the hold and UIKit followed every move, but its
    /// way missed the first 10 pt (105 of 115). Prints what the app saw.
    func pullDownWhileBusy(_ close: XCUIElement) {
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
        let pulledAt = Date()
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 115)),
                   withVelocity: .slow, thenHoldForDuration: 0.3)
        let closed = UITestWait.disappears(close, "a pull of 115 pt while the app is busy closes the photo", timeout: 10)
        let marks = UITestAppRecord.marks(at: Self.pullRecord, since: pulledAt.addingTimeInterval(-2), prefix: "viewer gesture pull") ?? []
        if marks.isEmpty { print("UI_FACT busy pull: the app recorded nothing of the pull at \(Self.pullRecord)") }
        for mark in marks {
            print("UI_FACT busy pull: the app saw '\(mark.text)' at " + String(format: "%+.2f", mark.time - pulledAt.timeIntervalSince1970) + " s")
        }
        if !closed, close.exists { close.tap() }
    }

    /// While "Auswählen" a long press is a tap: it ticks the photo, and no menu opens and
    /// nothing lifts (a lifted photo would take the touch, so the tick is the proof). After
    /// "Abbrechen" the same photo's long press shows its menu again.
    func longPressWhileSelecting() {
        guard tap(app.buttons["Auswählen"], "Auswählen for the long press") else { return }
        let photo = unsortedPhotos().element(boundBy: 1)
        guard photo.exists else {
            print("UI_STEP_MISSING a second photo to press long while selecting")
            XCTFail("No second photo to press long while selecting")
            return
        }
        let ticked = photo.isSelected
        pressLong(photo, "a photo while selecting")
        let view = menuItem("photoMenu.view", "Ansehen")
        UITestWait.until("a long press while selecting ticks the photo", timeout: 5) { photo.isSelected != ticked }
        UITestWait.never("a menu while selecting", for: 2) { view.exists }
        shot("longpress-selecting")
        let done = app.buttons["Abbrechen"]
        guard tap(done, "end the selection after the long press") else { return }
        // A lifted photo would have taken that tap: then once more, so the next step starts clean.
        if UITestWait.holds(timeout: 2, { done.exists }) {
            print("UI_FACT the selection was still on after one tap on Abbrechen")
            done.tap()
        }
        // After "Fertig" the photo has its menu again: its cell is built anew with the long press
        // switched back on (review C2 of design wave 2, N1).
        guard UITestWait.appears(app.buttons["Auswählen"], "Auswählen back after Fertig", timeout: 5) else { return }
        let again = unsortedPhotos().element(boundBy: 1)
        guard again.exists else {
            print("UI_STEP_MISSING the second photo after Fertig")
            XCTFail("The second photo is gone after Fertig")
            return
        }
        let pressed = again.frame
        pressLong(again, "the same photo after Fertig")
        guard UITestWait.appears(view, "the photo's menu again after Fertig", timeout: 5) else {
            shot("x-photo-without-menu-after-selecting")
            return
        }
        shot("longpress-after-selecting")
        closeMenu(view, pressed: pressed, items: [view.frame], "close the photo's menu after Fertig")
    }

    /// A photo of a suggestion: "Aus Vorschlag entfernen" takes it out without a question, its
    /// note with "Rückgängig" shows (A159 point 7), and the suggestion has one photo less.
    func longPressASuggestionsPhoto() {
        let title = UITestScreens.Tabs.german.suggestions
        guard tap(tabButton(title), "tab \(title) for a suggestion's photo") else { return }
        guard let card = UITestScreens.Cards.first(app, swipes: 4),
              UITestScreens.Cards.open(card, in: app, "open a suggestion to press a photo long"),
              UITestWait.until("the suggestion's page", timeout: 10, { UITestScreens.SuggestionPage.isShown(app) }) else { return }
        var seen: Int?
        UITestWait.until("the number of the suggestion's photos", timeout: 5) {
            seen = UITestScreens.SuggestionPage.photoCount(app)
            return seen != nil
        }
        guard let before = seen else { return }
        guard before >= 2 else {
            print("UI_FACT the first suggestion has \(before) photo(s): nothing to take out and keep")
            return
        }
        guard let photo = UITestScreens.SuggestionPage.photoInReach(app) else {
            print("UI_STEP_MISSING a photo of the suggestion in reach")
            XCTFail("No photo of the suggestion came clear of the bars to be pressed long")
            return
        }
        pressLong(photo, "a photo of the suggestion")
        let remove = menuItem("photoMenu.removeFromSuggestion", "Aus Vorschlag entfernen")
        guard UITestWait.appears(remove, "the photo's menu with \"Aus Vorschlag entfernen\"", timeout: 5) else {
            shot("x-suggestion-photo-without-menu")
            return
        }
        logMenu("suggestion photo", prefix: "photoMenu.")
        expectWholeMenu([menuItem("photoMenu.view", "Ansehen"), remove], "a photo of the suggestion")
        shot("longpress-suggestion-photo")
        guard tap(remove, "Aus Vorschlag entfernen in the photo's menu") else { return }
        var after: Int?
        let fewer = UITestWait.until("the suggestion has one photo less", timeout: 15) {
            after = UITestScreens.SuggestionPage.photoCount(app)
            return after == before - 1
        }
        print("UI_FACT suggestion photos \(before) -> \(after.map { String($0) } ?? "-")")
        XCTAssertFalse(app.buttons["Entfernen"].exists, "A question came before the photo was taken out")
        let note = app.descendants(matching: .any)["changeNote.banner"]
        guard UITestWait.appears(note, "the note with Rückgängig after the photo is taken out", timeout: 5) else { return }
        if fewer { shot("longpress-photo-taken-out") }
    }
}
