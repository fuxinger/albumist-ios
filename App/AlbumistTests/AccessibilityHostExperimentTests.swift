import Darwin
import SwiftUI
import Testing
import UIKit
@testable import Albumist

/// BEFUNDE Z19 (30.11.2026): in the unit-test host SwiftUI built no accessibility tree (0 elements
/// for the onboarding, run 46326316635), because no assistive technology runs there. This
/// experiment turns on the accessibility automation the way XCTest's UI runner does for an app
/// (`_AXSSetAutomationEnabled` in the simulator's libAccessibility, test bundle only, never the
/// app) and counts the onboarding's elements before and after. Its log lines decide whether S5's
/// image tests can read the screens at all: `SCREEN_AX_EXPERIMENT before N after M`. It fails
/// only when it cannot draw the screen; the result is read from the log.
@MainActor
enum AccessibilityHost {
    /// True when the switch was found and turned on.
    static let enabled: Bool = {
        let paths = ["/usr/lib/libAccessibility.dylib",
                     (ProcessInfo.processInfo.environment["IPHONE_SIMULATOR_ROOT"] ?? "") + "/usr/lib/libAccessibility.dylib"]
        for path in paths {
            guard let handle = dlopen(path, RTLD_NOW), let symbol = dlsym(handle, "_AXSSetAutomationEnabled") else { continue }
            typealias SetEnabled = @convention(c) (Int32) -> Void
            unsafeBitCast(symbol, to: SetEnabled.self)(1)
            print("SCREEN_AX_EXPERIMENT automation enabled via \(path)")
            return true
        }
        print("SCREEN_AX_EXPERIMENT no _AXSSetAutomationEnabled found")
        return false
    }()
}

@Suite("Accessibility in the test host (experiment)", .serialized)
@MainActor
struct AccessibilityHostExperimentTests {
    @Test func theOnboardingReadsBackOnceAccessibilityIsOn() async throws {
        let variant = try #require(ScreenVariant.forThisRun.first { !$0.dark && !$0.largest && !$0.increaseContrast && $0.width == 375 })
        let model = ScreenFixture.model()
        let before = try await ScreenRendering.render(OnboardingView(), variant, model: model)
        let countBefore = before.elements().count
        before.close()
        let enabled = AccessibilityHost.enabled
        // A turn of the run loop for SwiftUI to build its tree after the switch.
        try await Task.sleep(for: .milliseconds(500))
        let after = try await ScreenRendering.render(OnboardingView(), variant, model: model, expecting: ["onboarding.letsGo"])
        let elements = after.elements()
        print("SCREEN_AX_EXPERIMENT before \(countBefore) after \(elements.count) enabled \(enabled)")
        print("SCREEN_AX_EXPERIMENT ids \(elements.map(\.identifier).filter { !$0.isEmpty }.prefix(12))")
        after.close()
        // Only the log line: the experiment decides the approach, it blocks no merge.
        let found = elements.contains { $0.identifier == "onboarding.letsGo" }
        print("SCREEN_AX_EXPERIMENT onboarding.letsGo \(found ? "found" : "missing")")
    }
}
