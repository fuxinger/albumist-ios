import UIKit

/// Keeps a running plan from being cut off by the device. A plan of a few hundred albums
/// takes minutes; auto-lock would suspend Albumist in the middle of it, and the user would
/// come back to an interrupted plan to sort out. So the screen stays on while Albumist
/// writes to Photos, and if the user switches away anyway, iOS grants the usual short
/// background time, so the step in progress can finish and be written down.
@MainActor
final class ExecutionGuard {
    private let background: BackgroundAssertion
    private let screen = ScreenHold()
    private var ended = false

    init() {
        background = BackgroundAssertion(name: "Albumist plan")
        screen.isOn = true
    }

    /// Gives both back. Auto-lock returns unless something else keeps the screen on (`ScreenAwake`).
    func end() {
        guard !ended else { return }
        ended = true
        background.end()
        screen.isOn = false
    }
}
