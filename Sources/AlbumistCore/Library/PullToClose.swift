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

    /// The way the finger moved in all: what it moved before UIKit let the pull begin (`lead`,
    /// which UIKit takes out of the pan's translation when it begins) and since.
    public static func travel(lead: (x: Double, y: Double), sinceBegan: (x: Double, y: Double)) -> (x: Double, y: Double) {
        (lead.x + sinceBegan.x, lead.y + sinceBegan.y)
    }

    /// Whether the pull closes. `down` is the distance down (never below 0), `sideways` the
    /// distance sideways (never negative), `speed` the downward speed at the lift (negative is
    /// up). A pull more sideways than down was a swipe to the next photo and never closes.
    public static func closes(down: Double, sideways: Double, speed: Double) -> Bool {
        guard down > sideways, speed > -backUpSpeed else { return false }
        return down >= distance || (down >= flickDistance && speed >= flickSpeed)
    }
}
