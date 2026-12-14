import AlbumistCore
import UIKit.UIGestureRecognizerSubclass

/// The pan of pull down to close, which reads its own finger at the lift (Z118).
/// Where the finger touched, where the pan last followed it, and where it lifted, in the window:
/// UIKit's pan ended on a lift that reached the app together with moves it never followed (UI run
/// 48431996662: ended at 0,50 at 232 pt/s, the finger had pulled 115 pt and rested 0.3 s); the
/// touch that lifted still knows where it lifted, and the event the moves it carried
/// (`UIEvent.coalescedTouches`). What counts is `PullToClose.atLift`.
final class PullDownRecognizer: UIPanGestureRecognizer {
    private weak var finger: UITouch?
    private var touchedAt: CGPoint?
    /// Where and when the pan last followed the finger: its touch, then each move UIKit delivered.
    private var followedAt: CGPoint?
    private var followedTime: TimeInterval = 0
    private var moves = 0
    /// The lift as its own touch read it, until the pan resets.
    private(set) var lift: PullLift?
    /// For a UI run's record: the samples the lift carried, and how late the app handled it (ms).
    private var liftSamples = 0
    private var liftLate = 0

    // Read before UIKit's handling of the touch, which may end the pan at once.
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if finger == nil, let touch = touches.first {
            finger = touch
            touchedAt = touch.location(in: nil)
            followedAt = touchedAt
            followedTime = touch.timestamp
            #if DEBUG
            // Z179: what the pages do with this touch, for a UI run's record.
            PagerPanRecord.touched(touch)
            #endif
        }
        super.touchesBegan(touches, with: event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        if let finger, touches.contains(finger) {
            followedAt = finger.location(in: nil)
            followedTime = finger.timestamp
            moves += 1
        }
        super.touchesMoved(touches, with: event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        readLift(touches, event)
        super.touchesEnded(touches, with: event)
    }

    override func reset() {
        super.reset()
        finger = nil
        touchedAt = nil
        followedAt = nil
        moves = 0
        lift = nil
        liftSamples = 0
        liftLate = 0
    }

    /// The finger's lift from its own touch: where it lifted since it touched, how far from where
    /// the pan last followed it, and its last speed from the moves the lift carried.
    private func readLift(_ touches: Set<UITouch>, _ event: UIEvent) {
        guard let finger, touches.contains(finger), let touchedAt, let followedAt else { return }
        let at = finger.location(in: nil)
        let carried = event.coalescedTouches(for: finger) ?? []
        var samples = [(y: Double(followedAt.y - touchedAt.y), time: followedTime)]
        samples += carried.map { (y: Double($0.location(in: nil).y - touchedAt.y), time: $0.timestamp) }
        if samples.last?.time != finger.timestamp { samples.append((y: Double(at.y - touchedAt.y), time: finger.timestamp)) }
        lift = PullLift(x: Double(at.x - touchedAt.x), y: Double(at.y - touchedAt.y),
                        unfollowed: Double(hypot(at.x - followedAt.x, at.y - followedAt.y)),
                        speed: PullToClose.liftSpeed(samples: samples))
        liftSamples = carried.count
        liftLate = Int(((ProcessInfo.processInfo.systemUptime - finger.timestamp) * 1000).rounded())
    }

    /// For a UI run's record of the lift: "own 0,115 after 9 moves, 65 pt unfollowed, 40 samples,
    /// own speed 0, 812 ms late", or "no own lift".
    var liftRecord: String {
        guard let lift else { return "no own lift after \(moves) moves" }
        let speed = lift.speed.map { String(Int($0.rounded())) } ?? "-"
        return "own \(Int(lift.x.rounded())),\(Int(lift.y.rounded())) after \(moves) moves, \(Int(lift.unfollowed.rounded())) pt unfollowed, "
            + "\(liftSamples) samples, own speed \(speed), \(liftLate) ms late"
    }
}

#if DEBUG
/// UI runs only (`-AlbumistUITestBusyPull <seconds>`, Z118): the first pull of a launch holds the
/// main thread that long as it begins, as Mac load did in UI run 48431996662, so the rest of the
/// pull and the lift reach the app together (FrameUITests test4).
@MainActor
enum PullDownBusyHold {
    private static var held = false

    static func holdOnce() {
        guard !held, let text = UITestSupport.busyPull, let seconds = Double(text), seconds > 0 else { return }
        held = true
        if ProgressLineLog.isOn { ProgressLineLog.mark("viewer gesture pull holds the main thread \(text) s (UI test)") }
        Thread.sleep(forTimeInterval: seconds)
    }
}
#endif
