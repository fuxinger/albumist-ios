import Foundation
import Testing
@testable import AlbumistUITestLogic

/// Which launches of the UI tests keep the app's animations (`UITestMotion`, A100 1b): every launch
/// of a debug build gets `-AlbumistUITestNoAnimations`, but those of the tests that check motion or
/// measure, which carry `-AlbumistUITestKeepAnimations`.
@Suite("UI test motion")
struct UITestMotionTests {
    @Test func xctestsNameGivesClassAndTest() {
        #expect(UITestMotion.testID("-[AlbumistUITests.AlbumistFlowUITests test1_FullFlow]") == "AlbumistFlowUITests/test1_FullFlow")
        #expect(UITestMotion.testID("-[WorldMapUITests testWorldMapFromTheStartPage]") == "WorldMapUITests/testWorldMapFromTheStartPage")
        for name in ["", "test1_FullFlow", "AlbumistFlowUITests.test1_FullFlow", "-[AlbumistFlowUITests]", "-[A b c]",
                     "[AlbumistFlowUITests test1_FullFlow]", "-[AlbumistUITests. test1_FullFlow]"] {
            #expect(UITestMotion.testID(name) == nil, "\(name)")
        }
    }

    /// The tests that check motion or measure keep the animations, a whole class where it is
    /// listed alone; every other test gets them off.
    @Test func onlyTheMotionTestsKeepTheAnimations() {
        let keeping = ["-[AlbumistUITests.AlbumistFlowUITests test1_FullFlow]",
                       "-[AlbumistUITests.AlbumistFlowUITests test1b_AtlasLibrarySearch]",
                       "-[AlbumistUITests.ShowAndHandwritingUITests test2_SortingShowCountsThePhotosItSorts]",
                       "-[AlbumistUITests.WorldMapUITests testWorldMapFromTheStartPage]",
                       "-[AlbumistUITests.WorldMapUITests testAnyLaterOne]",
                       "-[AlbumistUITests.PerformanceUITests test2_LibraryScroll]",
                       "-[AlbumistUITests.DeviceConditionUITests test12_StressManyPhotosICloudOnlyOffline]"]
        for name in keeping {
            #expect(UITestMotion.keepsAnimations(name), "\(name)")
            #expect(UITestMotion.markers(for: name) == [UITestMotion.keep], "\(name)")
        }
        let calm = ["-[AlbumistUITests.AlbumistFlowUITests test1d_TripWorkshop]",
                    "-[AlbumistUITests.AlbumistFlowUITests test1_FullFlowAgain]",
                    "-[AlbumistUITests.ShowAndHandwritingUITests test3_SuggestionPageTakesItsCoversCalmColour]",
                    "-[AlbumistUITests.DeviceConditionUITests test03_BackgroundExpiryAndRelaunchContinue]",
                    "-[AlbumistUITests.AccessibilityUITests test6_MainScreensAuditedOnce]",
                    "-[AlbumistUITests.WorldMapUITestsMore testWorldMapFromTheStartPage]",
                    "WorldMapUITests", "PerformanceUITests/test1_LaunchTime", ""]
        for name in calm {
            #expect(!UITestMotion.keepsAnimations(name), "\(name)")
            #expect(UITestMotion.markers(for: name).isEmpty, "\(name)")
        }
    }

    /// `UITestAppEnd.launch` adds the switch once, to a debug build's launch only, and never to a
    /// launch that keeps the animations.
    @Test func theLaunchGetsTheSwitchUnlessItKeepsTheAnimations() {
        let unlocked = ["-AppleLanguages", "(de)", "-AlbumistUITestUnlocked", "-AlbumistUITestFastStart"]
        #expect(UITestMotion.arguments(besides: unlocked) == ["-AlbumistUITestNoAnimations"])
        #expect(UITestMotion.arguments(besides: unlocked + [UITestMotion.keep]).isEmpty)
        // A relaunch of the same app object has it already.
        #expect(UITestMotion.arguments(besides: unlocked + UITestMotion.arguments(besides: unlocked)).isEmpty)
        // The release smoke test launches without the unlock.
        #expect(UITestMotion.arguments(besides: ["-AppleLanguages", "(de)", "-AppleLocale", "de_DE"]).isEmpty)
        #expect(UITestMotion.off == "-AlbumistUITestNoAnimations")
        #expect(UITestMotion.keep != UITestMotion.off)
    }
}
