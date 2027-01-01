import XCTest

/// The waits for an element (A100 1c, 2.12.2026): XCTest's own wait looks first about a second
/// after it begins, also when the element is there at once (`UITestPolling`). Every wait of the UI
/// tests for an element comes here, looks at once and then four times a second for its first
/// `UITestPolling.quickFor` seconds; XCTest's own wait does the rest, as before. The only calls of
/// XCTest's waits for an element are here (`UITestPollingSourceTests`).
@MainActor
extension UITestWait {
    /// `element` exists within `timeout` seconds; neither prints nor fails (`appears` does,
    /// `waitUntilExists` is the same wait).
    static func exists(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let start = Date()
        if quickly(within: timeout, { element.exists }) { return true }
        let rest = timeout - Date().timeIntervalSince(start)
        return rest > 0 && element.waitForExistence(timeout: rest)
    }

    /// `element` is gone within `timeout` seconds, looked for as in `exists`; neither prints nor
    /// fails (`disappears` does).
    static func gone(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let start = Date()
        if quickly(within: timeout, { !element.exists }) { return true }
        let rest = timeout - Date().timeIntervalSince(start)
        guard rest > 0 else { return false }
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        return XCTWaiter().wait(for: [gone], timeout: rest) == .completed
    }

    /// `element` can be tapped: a greyed out button takes no tap, and the test goes on as if it had (Z445). Asked by every `tap` of the UI
    /// tests; waits up to a minute and says so. Fails nothing: what the tap should have opened is missing then.
    @discardableResult
    static func enabled(_ element: XCUIElement, _ step: String) -> Bool {
        if element.isEnabled { return true }
        let enabled = holds(timeout: 60) { element.isEnabled }
        print("UI_FACT \(step) was greyed out, can be tapped now: \(enabled)")
        return enabled
    }

    /// The keyboard is there and writes into `field`, tapped just before. A simulator's first keyboard holds the app still: 2 to 4 s in the runs
    /// until 31.12., 12.8 s in UI run 53101819692, where the test had typed before it came. Waits up to half a minute and says so if it took long.
    /// Fails nothing: what is typed without a keyboard fails by itself.
    @discardableResult
    static func keyboard(for field: XCUIElement) -> Bool {
        let start = Date()
        let there = holds(timeout: 30, interval: 0.25) { (field.value(forKey: "hasKeyboardFocus") as? Bool) ?? false }
        let took = Date().timeIntervalSince(start)
        if !there || took > 2 { print("UI_FACT keyboard for the field after \(String(format: "%.1f", took)) s: \(there)") }
        return there
    }

    /// The quick looks of an element's wait: for its first `UITestPolling.quickFor` seconds (at
    /// most `timeout`), a look at once and then one after each `UITestPolling.quickPause`.
    private static func quickly(within timeout: TimeInterval, _ look: () -> Bool) -> Bool {
        poll(timeout: min(timeout, UITestPolling.quickFor), pause: UITestPolling.quickPause(afterLook:), look)
    }
}

extension XCUIElement {
    /// XCTest's `waitForExistence(timeout:)` with quick looks for the first seconds
    /// (`UITestWait.exists`). The UI tests wait for an element through this one or `UITestWait`.
    @MainActor
    func waitUntilExists(timeout: TimeInterval) -> Bool {
        UITestWait.exists(self, timeout: timeout)
    }
}
