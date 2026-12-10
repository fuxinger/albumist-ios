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

    /// Z118 (UI run 48431996662): the pan ended at 0,50 at 232 pt/s on a lift that came with
    /// moves it never followed; the finger had pulled 115 pt and rested 0.3 s. The lift's own
    /// reading counts, and closes.
    @Test func aLiftThePanDidNotFollowCountsWhereTheFingerLifted() {
        let speed = PullToClose.liftSpeed(samples: [(50, 10.0), (80, 10.1), (115, 10.25), (115, 10.55)])
        #expect(speed == 0)
        let own = PullLift(x: 0, y: 115, unfollowed: 65, speed: speed)
        let lift = PullToClose.atLift(uikit: (0, 50), uikitSpeed: 232, own: own)
        #expect(lift.down == 115 && lift.sideways == 0 && lift.speed == 0)
        #expect(PullToClose.closes(down: lift.down, sideways: lift.sideways, speed: lift.speed))
        // What the run decided without it: springs back.
        #expect(!PullToClose.closes(down: 50, sideways: 0, speed: 232))
    }

    /// A lift where the pan last followed the finger (the usual case, and a flick lifted where it
    /// last moved) keeps UIKit's smoothed speed and its way sideways: the own speed of such a lift
    /// could read 0. Down counts the farther of the two ways.
    @Test func aLiftThePanFollowedKeepsUIKitsSpeed() {
        let own = PullLift(x: 1, y: 62, unfollowed: 2, speed: 0)
        let lift = PullToClose.atLift(uikit: (-3, 60), uikitSpeed: 900, own: own)
        #expect(lift.down == 62 && lift.sideways == 3 && lift.speed == 900)
        #expect(PullToClose.closes(down: lift.down, sideways: lift.sideways, speed: lift.speed))
        // UIKit's way when it is the farther one (its view's points), and without a reading.
        let farther = PullToClose.atLift(uikit: (0, 140), uikitSpeed: 300, own: PullLift(x: 0, y: 115, unfollowed: 0, speed: nil))
        #expect(farther.down == 140 && farther.speed == 300)
        let unread = PullToClose.atLift(uikit: (0, -20), uikitSpeed: -300, own: nil)
        #expect(unread.down == 0 && unread.sideways == 0 && unread.speed == -300)
    }

    /// Mac proof 48483943069 (main thread held 1 s as the pull began): UIKit asked and began at
    /// 0,0 and ended at 0,105, following every move, while the finger had gone 115 pt from where
    /// it touched; UIKit's way missed the first 10 pt, which the lead cannot see when UIKit asks
    /// at 0,0. The finger's own way counts: a pull of 105 pt that UIKit counted as 95 closes, and
    /// so does a flick of 45 pt that UIKit counted as 35.
    @Test func aWayUIKitBeganLateCountsHowFarTheFingerWent() {
        let proof = PullToClose.atLift(uikit: (0, 105), uikitSpeed: 204, own: PullLift(x: 0, y: 115, unfollowed: 0, speed: nil))
        #expect(proof.down == 115 && proof.sideways == 0 && proof.speed == 204)
        let calm = PullToClose.atLift(uikit: (0, 95), uikitSpeed: 150, own: PullLift(x: 0, y: 105, unfollowed: 0, speed: 0))
        #expect(PullToClose.closes(down: calm.down, sideways: calm.sideways, speed: calm.speed))
        #expect(!PullToClose.closes(down: 95, sideways: 0, speed: 150))
        let flick = PullToClose.atLift(uikit: (0, 35), uikitSpeed: 900, own: PullLift(x: 0, y: 45, unfollowed: 1, speed: 0))
        #expect(flick.down == 45 && flick.speed == 900)
        #expect(PullToClose.closes(down: flick.down, sideways: flick.sideways, speed: flick.speed))
        #expect(!PullToClose.closes(down: 35, sideways: 0, speed: 900))
        // A pull that stays short stays short: 90 pt of the finger's own way springs back.
        let short = PullToClose.atLift(uikit: (0, 80), uikitSpeed: 100, own: PullLift(x: 0, y: 90, unfollowed: 0, speed: 0))
        #expect(!PullToClose.closes(down: short.down, sideways: short.sideways, speed: short.speed))
    }

    /// A finger pushed back up while the pan did not follow springs back: its own last speed is up,
    /// where UIKit's last view of the pull (120 pt, still down) would have closed.
    @Test func aLiftPushedBackUpUnseenSpringsBack() {
        let speed = PullToClose.liftSpeed(samples: [(120, 5.0), (140, 5.125), (115, 5.1875), (101, 5.25)])
        #expect(speed == -224)
        let lift = PullToClose.atLift(uikit: (0, 120), uikitSpeed: 300, own: PullLift(x: 0, y: 101, unfollowed: 19, speed: speed))
        #expect(lift.down == 101 && lift.speed == -224)
        #expect(!PullToClose.closes(down: lift.down, sideways: lift.sideways, speed: lift.speed))
        #expect(PullToClose.closes(down: 120, sideways: 0, speed: 300))
        // Its own way sideways counts too: more sideways than down never closes.
        let sideways = PullToClose.atLift(uikit: (0, 50), uikitSpeed: 200, own: PullLift(x: -130, y: 110, unfollowed: 140, speed: 100))
        #expect(sideways.sideways == 130 && !PullToClose.closes(down: sideways.down, sideways: sideways.sideways, speed: sideways.speed))
    }

    /// The lift's speed: from the latest sample at least 50 ms before the lift, else from the
    /// first; none from one sample or from samples without time between them. Without a speed of
    /// its own, an unfollowed lift keeps UIKit's speed.
    @Test func theLiftSpeedComesFromTheLastSamples() {
        #expect(PullToClose.liftSpeed(samples: [(0, 1.0), (10, 1.03125), (20, 1.0625), (30, 1.09375)]) == 320)
        #expect(PullToClose.liftSpeed(samples: [(0, 1.0), (10, 1.015625), (30, 1.03125)]) == 960)
        #expect(PullToClose.liftSpeed(samples: [(10, 2.0)]) == nil)
        #expect(PullToClose.liftSpeed(samples: []) == nil)
        #expect(PullToClose.liftSpeed(samples: [(10, 2.0), (20, 2.0)]) == nil)
        let lift = PullToClose.atLift(uikit: (0, 30), uikitSpeed: 400, own: PullLift(x: 0, y: 120, unfollowed: 90, speed: nil))
        #expect(lift.down == 120 && lift.speed == 400)
    }
}
