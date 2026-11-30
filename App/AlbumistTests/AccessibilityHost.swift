import Darwin
import Foundation

/// BEFUNDE Z19 (30.11.2026): in the unit-test host SwiftUI builds no accessibility tree (0
/// elements for the onboarding, UI run 46326316635), because no assistive technology runs there.
/// The image tests (`ScreenRendering.render`) turn on the accessibility automation the way XCTest's
/// UI runner does for an app (`_AXSSetAutomationEnabled` in the simulator's libAccessibility),
/// in the test bundle only, never in the app. Mac proof 30.11. (run 46341310437, job
/// 141593387733): the onboarding read 0 elements before and 7 after, `onboarding.letsGo` among them.
@MainActor
enum AccessibilityHost {
    /// True when the switch was found and turned on (once per test process).
    static let enabled: Bool = {
        let paths = ["/usr/lib/libAccessibility.dylib",
                     (ProcessInfo.processInfo.environment["IPHONE_SIMULATOR_ROOT"] ?? "") + "/usr/lib/libAccessibility.dylib"]
        for path in paths {
            guard let handle = dlopen(path, RTLD_NOW), let symbol = dlsym(handle, "_AXSSetAutomationEnabled") else { continue }
            typealias SetEnabled = @convention(c) (Int32) -> Void
            unsafeBitCast(symbol, to: SetEnabled.self)(1)
            print("SCREEN_AX automation enabled via \(path)")
            return true
        }
        print("SCREEN_AX no _AXSSetAutomationEnabled found")
        return false
    }()
}
