import Testing
@testable import AlbumistCore

/// Pull down to close the photo view (Z9): the rule, and the way the finger moved in all.
struct PullToCloseTests {
    /// UI run 46245906671: 117 pt measured at 664 pt/s, 23 pt lost before the pull began. The
    /// finger moved 140 pt and still moved down: that closes, as in Photos.
    @Test func theSlowPullOfTheRunCloses() {
        let moved = PullToClose.travel(lead: (0, 23), sinceBegan: (0, 117))
        #expect(moved.y == 140)
        #expect(PullToClose.closes(down: moved.y, sideways: abs(moved.x), speed: 664))
        // Even the 117 pt the app counted then close now.
        #expect(PullToClose.closes(down: 117, sideways: 0, speed: 664))
    }

    /// The lead is what UIKit took out of the translation: all of it in UI run 46245906671,
    /// nothing should a UIKit keep it in (then nothing is counted twice), sideways too.
    @Test func theLeadIsMeasuredNotAssumed() {
        #expect(PullToClose.lead(asked: (0, 23), atBegin: (0, 0)) == (0, 23))
        #expect(PullToClose.lead(asked: (0, 23), atBegin: (0, 23)) == (0, 0))
        let lead = PullToClose.lead(asked: (-6, 18), atBegin: (0, 0))
        let moved = PullToClose.travel(lead: lead, sinceBegan: (-20, 90))
        #expect(moved.x == -26 && moved.y == 108)
        #expect(PullToClose.closes(down: moved.y, sideways: abs(moved.x), speed: 300))
    }

    @Test func aCalmPullFarEnoughCloses() {
        #expect(PullToClose.closes(down: 100, sideways: 10, speed: 0))
        #expect(!PullToClose.closes(down: 99, sideways: 10, speed: 0))
    }

    @Test func aShortFlickCloses() {
        #expect(PullToClose.closes(down: 40, sideways: 0, speed: 500))
        #expect(!PullToClose.closes(down: 40, sideways: 0, speed: 499))
        #expect(!PullToClose.closes(down: 39, sideways: 0, speed: 2000))
    }

    /// The finger pushed back up before lifting: "not after all", however far it went.
    @Test func aPullPushedBackUpSpringsBack() {
        #expect(!PullToClose.closes(down: 300, sideways: 0, speed: -200))
        #expect(PullToClose.closes(down: 300, sideways: 0, speed: -100))
        #expect(!PullToClose.closes(down: 300, sideways: 0, speed: -150))
    }

    /// A swipe to the next photo that ended more sideways than down never closes.
    @Test func aSidewaysSwipeNeverCloses() {
        #expect(!PullToClose.closes(down: 150, sideways: 150, speed: 900))
        #expect(!PullToClose.closes(down: 150, sideways: 200, speed: 900))
    }
}
