import AlbumistCore
import SwiftUI
import UIKit

/// Pull down to close the photo view: a pan that begins only when it starts mostly downwards,
/// so it never competes with the pages' sideways swipe (Build 41, A12). The SwiftUI drag it
/// replaces ran beside every touch, and a finger's slower, drifting swipe to the next photo
/// went through only every third or fourth time.
struct PullDownToClose: UIGestureRecognizerRepresentable {
    /// Only at normal size: zoomed, the drag moves the photo.
    var isEnabled: Bool
    /// How far the photo is pulled down, in points (never below 0).
    var changed: (CGFloat) -> Void
    /// The distance down, the distance sideways (never negative) and the downward speed
    /// (points per second) when the finger lifts.
    var ended: (CGFloat, _ sideways: CGFloat, _ speed: CGFloat) -> Void

    func makeUIGestureRecognizer(context: Context) -> PullDownRecognizer {
        let pan = PullDownRecognizer()
        pan.delegate = context.coordinator
        pan.maximumNumberOfTouches = 1
        pan.isEnabled = isEnabled
        return pan
    }

    func updateUIGestureRecognizer(_ recognizer: PullDownRecognizer, context: Context) {
        recognizer.isEnabled = isEnabled
    }

    func handleUIGestureRecognizerAction(_ recognizer: PullDownRecognizer, context: Context) {
        // UIKit takes the way moved before the pull began out of the translation; the finger
        // moved it all the same (Z9, UI run 46245906671: 23 pt of a 140 pt pull were lost).
        // Measured at the beginning, not assumed (`PullToClose.lead`).
        let since = recognizer.translation(in: recognizer.view)
        if recognizer.state == .began {
            let asked = context.coordinator.asked
            let measured = PullToClose.lead(asked: (Double(asked.x), Double(asked.y)), atBegin: (Double(since.x), Double(since.y)))
            context.coordinator.lead = CGPoint(x: measured.x, y: measured.y)
        }
        let lead = context.coordinator.lead
        let travel = PullToClose.travel(lead: (Double(lead.x), Double(lead.y)), sinceBegan: (Double(since.x), Double(since.y)))
        let moved = CGPoint(x: travel.x, y: travel.y)
        let distance = max(moved.y, 0)
        let speed = recognizer.state == .ended ? recognizer.velocity(in: recognizer.view).y : 0
        // For a UI run's record (Z9, a first swipe without effect): when the pull began and how
        // it ended, with the way moved; never each move. At the lift also the finger's own
        // reading of it (Z118: UIKit's pan ended at 0,50, the finger had pulled 115 pt).
        if ProgressLineLog.isOn, recognizer.state != .changed {
            ProgressLineLog.mark("viewer gesture pull \(recognizer.state.recordName) at \(Int(moved.x)),\(Int(moved.y))"
                                 + (recognizer.state == .ended ? ", speed \(Int(speed)), \(recognizer.liftRecord)" : ""))
        }
        #if DEBUG
        if recognizer.state == .began { PullDownBusyHold.holdOnce() }
        #endif
        switch recognizer.state {
        case .began, .changed: changed(distance)
        case .ended:
            // Where the finger lifted, also when UIKit's pan did not follow it there (Z118).
            let lift = PullToClose.atLift(uikit: (Double(moved.x), Double(moved.y)), uikitSpeed: Double(speed), own: recognizer.lift)
            ended(CGFloat(lift.down), CGFloat(lift.sideways), CGFloat(lift.speed))
        case .cancelled, .failed: ended(0, 0, 0)
        default: break
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        /// The way moved when UIKit asked whether the pull may begin.
        var asked: CGPoint = .zero
        /// What of it UIKit left out of the translation when the pull began (`PullToClose.lead`).
        var lead: CGPoint = .zero

        /// Mostly downwards so far (more down than sideways, as the drag before it); anything
        /// sideways or upwards is the pages' swipe. The way moved, not the speed of the moment:
        /// a slow pull with a small wobble still begins.
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let moved = pan.translation(in: pan.view)
            // For a UI run's record: the way moved when UIKit asks (it begins when more down than sideways).
            if ProgressLineLog.isOn { ProgressLineLog.mark("viewer gesture pull asked to begin at \(Int(moved.x)),\(Int(moved.y))") }
            let begins = moved.y > 0 && moved.y > abs(moved.x)
            asked = begins ? moved : .zero
            lead = .zero
            return begins
        }

        /// The pages' scroll view and the Live Photo press may follow the same touch; the pages
        /// do not move on a pull straight down.
        func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }
}
