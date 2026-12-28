import XCTest
import UIKit
@testable import Albumist

/// The screen stays on until the last of those that keep it on is done (finding Z628).
@MainActor
final class ScreenAwakeAppTests: XCTestCase {
    func testTheScreenMayLockOnceAllAreDone() {
        let before = ScreenAwake.shared.holds
        let film = ScreenHold(), plan = ScreenHold()
        film.isOn = true
        XCTAssertTrue(UIApplication.shared.isIdleTimerDisabled)
        plan.isOn = true
        film.isOn = false
        film.isOn = false
        XCTAssertTrue(UIApplication.shared.isIdleTimerDisabled, "the plan still writes")
        plan.isOn = false
        XCTAssertEqual(ScreenAwake.shared.holds, before)
        XCTAssertEqual(UIApplication.shared.isIdleTimerDisabled, !before.isEmpty)
    }
}
