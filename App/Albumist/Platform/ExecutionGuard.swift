import UIKit

/// Keeps a running plan from being cut off by the device. A plan of a few hundred albums
/// takes minutes; auto-lock would suspend Albumist in the middle of it, and the user would
/// come back to an interrupted plan to sort out. So the screen stays on while Albumist
/// writes to Photos, and if the user switches away anyway, iOS grants the usual short
/// background time, so the step in progress can finish and be written down.
@MainActor
final class ExecutionGuard {
    private let background: BackgroundAssertion
    private var ended = false
    /// How many are held, and whether the screen stayed on without them: whoever ends first never turns auto-lock on under the others.
    private static var held = 0, wasDisabled = false

    init() {
        background = BackgroundAssertion(name: "Albumist plan")
        if Self.held == 0 { Self.wasDisabled = UIApplication.shared.isIdleTimerDisabled }
        Self.held += 1
        UIApplication.shared.isIdleTimerDisabled = true
    }

    /// Gives both back. Auto-lock returns with the last one, and only if it was on before the first one.
    func end() {
        guard !ended else { return }
        ended = true
        background.end()
        Self.held -= 1
        if Self.held == 0, !Self.wasDisabled { UIApplication.shared.isIdleTimerDisabled = false }
    }
}
