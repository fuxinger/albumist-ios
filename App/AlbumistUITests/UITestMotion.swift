import Foundation

/// Animations in the UI tests (A100 1b, 2.12.2026): a launch of a UI test passes `off`
/// (`-AlbumistUITestNoAnimations`, `UITestSupport.disablesAnimations` in the app), and SwiftUI's
/// animations and transitions end at once, so a test waits less after each step.
/// `UITestAppEnd.launch` adds it to every launch of a debug build (`arguments(besides:)`). The tests
/// that check motion, or measure what a user would wait for, keep the app's animations
/// (`motionTests`; their launches carry `keep`). Plain Foundation, so SwiftPM also builds it on
/// Linux (target `AlbumistUITestLogic`, tests in `UITestMotionTests`).
enum UITestMotion {
    /// The app's switch (`UITestSupport.disablesAnimations`).
    static let off = "-AlbumistUITestNoAnimations"

    /// A launch that carries it keeps the animations; the app does not read it.
    static let keep = "-AlbumistUITestKeepAnimations"

    /// The tests that keep the animations: "Class/test", or "Class" for every test of it.
    static let motionTests: Set<String> = [
        // The sorting show's frames (screenshots 1.1 s and 2 s into it) and the welcome's sequence.
        "AlbumistFlowUITests/test1_FullFlow",
        // The video plays in the photo view, and a pull closes it.
        "AlbumistFlowUITests/test1b_AtlasLibrarySearch",
        // The tap-through sweep, at night and before uploads only (large-library): taps during a
        // transition and hangs in an animation, which no other test sees since A100 1b (second
        // review of 1a-1c, K3; it costs a pull request's run nothing).
        "AlbumistFlowUITests/test3_TapThroughSweep",
        // The first analysis' 100 % once, and the sorting show's count while it runs.
        "ShowAndHandwritingUITests/test1_FirstFullAnalysisShowsItsHundredPercentOnce",
        "ShowAndHandwritingUITests/test2_SortingShowCountsThePhotosItSorts",
        // The film of a trip and the camera's flight on the map.
        "WorldMapUITests",
        // The new start page: its photos, its thread and its earth follow the finger and run on.
        "VoyageUITests",
        // Measurements, compared with the runs before: launch, scroll and analysis, the large
        // library, the stress test.
        "PerformanceUITests",
        "DeviceConditionUITests/test11_LargeLibrary",
        "DeviceConditionUITests/test12_StressManyPhotosICloudOnlyOffline",
        // The swipe from the left edge back from a trip's page: UIKit's interactive transition.
        // Without animations its control swipe stayed on the page (PR #70, run 46830854730, the
        // first run after 1b; green with them before).
        "PhotoGridUITests/test3_FromTheLeftEdgeASuggestionsPageGoesBackWhileSelecting",
    ]

    /// "Class/test" of XCTest's name of a test ("-[AlbumistUITests.Class test]"); nil for another text.
    static func testID(_ name: String) -> String? {
        guard name.hasPrefix("-["), name.hasSuffix("]") else { return nil }
        let parts = name.dropFirst(2).dropLast().split(separator: " ")
        guard parts.count == 2, let type = parts[0].split(separator: ".", omittingEmptySubsequences: false).last, !type.isEmpty else {
            return nil
        }
        return "\(type)/\(parts[1])"
    }

    /// Whether the test named `name` (`XCTestCase.name`) keeps the animations.
    static func keepsAnimations(_ name: String) -> Bool {
        guard let id = testID(name) else { return false }
        let type = String(id.prefix { $0 != "/" })
        return motionTests.contains(id) || motionTests.contains(type)
    }

    /// What a test class puts into its launches: `keep` for a test of `motionTests`, else nothing.
    static func markers(for name: String) -> [String] {
        keepsAnimations(name) ? [keep] : []
    }

    /// What `UITestAppEnd.launch` adds to a launch: `off`, for a launch of a debug build in a UI
    /// run (`-AlbumistUITestUnlocked`) that neither keeps the animations nor has `off` already. The
    /// release smoke test (no unlock) gets nothing; its build would not read it either.
    static func arguments(besides launchArguments: [String]) -> [String] {
        guard launchArguments.contains("-AlbumistUITestUnlocked"), !launchArguments.contains(keep),
              !launchArguments.contains(off) else { return [] }
        return [off]
    }
}
