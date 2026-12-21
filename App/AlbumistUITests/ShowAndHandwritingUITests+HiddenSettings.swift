import XCTest

/// UI test 5: the row „Version“ in Settings opens the hidden section „Kauf (Test)“ (E30-86) by five taps and by a hold.
///
/// Z233 (Fuchs' iPhone, build 72, 15.12.2026): the hidden section did not show after he held Settings › „Über“ ›
/// „Version“ for 3 s. No test had opened it the way he does. This test opens it both ways the row offers: five taps, then,
/// in a new launch (the section stays shown until the app quits), the hold. The film's own section „Reisefilm (Test)“
/// went with E30-94 („Neuer Film wird Standard“), „Entwurf (Test)“ with E30-100 („Es wird Entwurf A“); the same row opens
/// the one that remains. A UI run starts with its switch off (`TestUnlockStore`), so only the row can show it.
///
/// An extension of the class like test 3 and 4 (`ShowAndHandwritingUITests+Handwriting.swift`), in the UI group "other
/// flows": `.github/ui-groups.json` names the class's other tests for other groups, not this one.
extension ShowAndHandwritingUITests {
    func test5_TheVersionRowOpensTheHiddenSettings() {
        continueAfterFailure = true
        prepare("hidden settings taps")
        if let row = versionRow("hidden settings taps") {
            row.tap(withNumberOfTaps: 5, numberOfTouches: 1)
            expectHiddenSettings("hidden settings taps")
        }
        prepare("hidden settings hold")
        if let row = versionRow("hidden settings hold") {
            // Longer than the app's hold (`HiddenSettingsHold.holdSeconds`, 3 s), still and in one place, as a finger.
            row.press(forDuration: 3.5)
            expectHiddenSettings("hidden settings hold")
        }
    }

    /// Settings open and scrolled until the row „Version“ can be touched, or nil with the step missing.
    func versionRow(_ step: String) -> XCUIElement? {
        guard tap(app.element(id: "overview.settings"), "\(step): settings") else { return nil }
        app.waitFor(id: "settings.done", "\(step): settings open", timeout: 10)
        let version = app.element(id: "settings.about.version")
        var swipes = 0
        while !(version.exists && version.isHittable) && swipes < 12 {
            app.swipeUp()
            swipes += 1
        }
        guard version.exists && version.isHittable else {
            print("UI_STEP_MISSING \(step): the row „Version“")
            XCTFail("\(step): Settings shows no row „Version“ to touch")
            return nil
        }
        UITestWait.screenAtRest(app, "\(step): settings at rest at „Version“")
        return version
    }

    /// The section „Kauf (Test)“ shows below „Über“, with its switch „Vollversion (Test)“ (scrolled to, as it is the last
    /// section); then the settings close. The switch is only looked at, never used.
    func expectHiddenSettings(_ step: String) {
        let unlock = app.element(id: "settings.testUnlock")
        var shown = false
        for round in 0..<4 {
            if round > 0 { app.swipeUp() }
            if UITestWait.holds(timeout: 2, { unlock.exists && unlock.isHittable }) {
                shown = true
                break
            }
        }
        print(shown ? "UI_STEP_OK \(step): the section „Kauf (Test)“ shows"
                    : "UI_STEP_MISSING \(step): the section „Kauf (Test)“ shows")
        XCTAssertTrue(shown, "\(step): the row „Version“ did not open the hidden section „Kauf (Test)“ (Z233)")
        tap(app.element(id: "settings.done"), "\(step): close settings", timeout: 5)
    }
}
