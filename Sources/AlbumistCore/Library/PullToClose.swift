import Foundation

/// Pull down to close the photo view (Z9): what a pull that ended decides, as in Photos.
///
/// UI run 46245906671 (PR #37): a slow pull on a video that should have closed sprang back. The
/// app measured 117 pt at 664 pt/s, under the old rule (more than 120 pt, or more than 40 pt at
/// more than 800 pt/s), and the 23 pt the finger had moved before UIKit let the pan begin were
/// not counted (`asked to begin at 0,23`, `began at 0,0`): the finger had moved 140 pt. Photos
/// closes on a shorter, calm pull that still moves down when the finger lifts, and springs back
/// when the finger was pushed back up before lifting. Apple publishes no numbers; these are
/// chosen so a deliberate pull of about a sixth of a small iPhone's height closes.
public enum PullToClose {
    /// Far enough to close while the finger still moves down (or rests).
    public static let distance: Double = 100
    /// A short flick down closes from this far on, when quicker than `flickSpeed`.
    public static let flickDistance: Double = 40
    /// Points per second downwards at the lift that make a short pull a flick.
    public static let flickSpeed: Double = 500
    /// Moving back up quicker than this at the lift means "not after all", however far.
    public static let backUpSpeed: Double = 150

    /// The way the finger moved in all: what it moved before UIKit let the pull begin (`lead`)
    /// and since.
    public static func travel(lead: (x: Double, y: Double), sinceBegan: (x: Double, y: Double)) -> (x: Double, y: Double) {
        (lead.x + sinceBegan.x, lead.y + sinceBegan.y)
    }

    /// The lead, measured instead of assumed (second check of Z9): the way moved when UIKit asked
    /// whether the pull may begin, less the pan's translation once it began. UIKit took it out
    /// in UI run 46245906671 (`asked to begin at 0,23`, `began at 0,0`): the whole 23 pt. Should
    /// a UIKit keep it in the translation, the lead is 0 and nothing is counted twice.
    public static func lead(asked: (x: Double, y: Double), atBegin: (x: Double, y: Double)) -> (x: Double, y: Double) {
        (asked.x - atBegin.x, asked.y - atBegin.y)
    }

    /// Within this many points of where the pan last followed the finger, the finger lifted where
    /// UIKit last saw it: UIKit's smoothed speed counts (`atLift`).
    public static let followedWithin: Double = 4
    /// The lift's own speed is taken over at least this long before the lift (seconds; `liftSpeed`).
    public static let speedSpan: Double = 0.05

    /// What the pull counts when the finger lifts (Z118): down, sideways (never negative) and the
    /// downward speed. UIKit's pan can end on a lift that reached the app together with moves the
    /// pan never followed: under Mac load it ended at 0,50 at 232 pt/s, while the finger had pulled
    /// 115 pt and rested 0.3 s (UI run 48431996662; 4.12.: 96 of the 115 pt, UI run 47361529544).
    /// The touch that lifted knows where it lifted: when that is more than `followedWithin` from
    /// where the pan last followed it, its own way since it touched and its own last speed count.
    /// Otherwise UIKit's speed and way sideways count, and the farther of the two ways down: UIKit's
    /// way misses the first points the finger moved when UIKit asks before it saw a move, which the
    /// lead cannot see (Mac proof 48483943069, main thread held 1 s as the pull began: asked and
    /// began at 0,0, ended at 0,105 with nothing unfollowed, while the finger lifted at 115).
    /// Without a reading of the lift, UIKit's way and speed, as before.
    public static func atLift(uikit: (x: Double, y: Double), uikitSpeed: Double, own: PullLift?) -> PullEnd {
        guard let own else { return PullEnd(down: max(uikit.y, 0), sideways: abs(uikit.x), speed: uikitSpeed) }
        guard own.unfollowed > followedWithin else {
            return PullEnd(down: max(uikit.y, own.y, 0), sideways: abs(uikit.x), speed: uikitSpeed)
        }
        return PullEnd(down: max(own.y, 0), sideways: abs(own.x), speed: own.speed ?? uikitSpeed)
    }

    /// The downward speed at the lift from the finger's own samples (`y` down since it touched,
    /// `time` in seconds), the lift last (UIKit's coalesced touches, Z118): from the latest sample
    /// at least `speedSpan` before the lift, else from the first one. A finger that rested before
    /// lifting has the speed 0. Nil with fewer than two samples or no time between them.
    public static func liftSpeed(samples: [(y: Double, time: Double)]) -> Double? {
        guard let lift = samples.last, samples.count >= 2 else { return nil }
        let earlier = samples.dropLast()
        let from = earlier.last { lift.time - $0.time >= speedSpan } ?? earlier[earlier.startIndex]
        let span = lift.time - from.time
        guard span > 0 else { return nil }
        return (lift.y - from.y) / span
    }

    /// Whether the pull closes. `down` is the distance down (never below 0), `sideways` the
    /// distance sideways (never negative), `speed` the downward speed at the lift (negative is
    /// up). A pull more sideways than down was a swipe to the next photo and never closes.
    public static func closes(down: Double, sideways: Double, speed: Double) -> Bool {
        guard down > sideways, speed > -backUpSpeed else { return false }
        return down >= distance || (down >= flickDistance && speed >= flickSpeed)
    }
}

/// The finger at the lift, as the pull's own pan read it from the touch that lifted (Z118).
public struct PullLift: Equatable, Sendable {
    /// From where the finger touched to where it lifted, in points (down is positive).
    public var x: Double
    public var y: Double
    /// How far it lifted from where the pan last followed it (its last move before the lift).
    public var unfollowed: Double
    /// Its downward speed over its last samples (`PullToClose.liftSpeed`), nil without any.
    public var speed: Double?

    public init(x: Double, y: Double, unfollowed: Double, speed: Double?) {
        self.x = x
        self.y = y
        self.unfollowed = unfollowed
        self.speed = speed
    }
}

/// A pull as it decides when the finger lifts (`PullToClose.atLift`, then `closes`).
public struct PullEnd: Equatable, Sendable {
    /// The distance down, never below 0.
    public var down: Double
    /// The distance sideways, never negative.
    public var sideways: Double
    /// The downward speed (points per second, negative is up).
    public var speed: Double

    public init(down: Double, sideways: Double, speed: Double) {
        self.down = down
        self.sideways = sideways
        self.speed = speed
    }
}
