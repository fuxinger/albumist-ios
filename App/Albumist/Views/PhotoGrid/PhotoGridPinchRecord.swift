import UIKit

// The record of a pinch on the photo grid for a UI run (`PhotoGridPinchRecognizer`).

/// What one touch of the grid did with the pinch, for the record of a UI run that asks for it
/// (`ProgressLineLog`, `-AlbumistUITestProgressLog`; never otherwise): one line when the fingers
/// lift, "grid pinch: fingers 2, apart 212, began 0.96, scale 0.78, spread 0.70, stopped 2 […]".
/// Fingers: how many touched the grid; apart: how far apart the first two were (pt); began:
/// their own scale when the pinch began ("-": it never began); scale: UIKit's at the end,
/// counted from where it began; spread: their own scale at the end; stopped: the gestures the
/// fingers ended when they moved apart or together (`takeOver`; "-": they never did). The
/// grid's UI test reads it when a pinch made no step.
struct PhotoGridPinchRecord {
    var fingers = 0
    /// How far apart the first two fingers were when the second touched, and at the last move.
    var apart: CGFloat?
    var now: CGFloat?
    var began: CGFloat?
    var scale: CGFloat?
    /// Whether the fingers took over (`takeOver`), and what they ended.
    var tookOver = false
    var stopped: [String] = []

    mutating func touched(fingers count: Int, apart distance: CGFloat?) {
        fingers = max(fingers, count)
        if apart == nil { apart = distance }
        if let distance { now = distance }
    }

    /// The fingers moved; `running`: the pinch has begun, its scale is UIKit's.
    mutating func moved(apart distance: CGFloat?, running: Bool, scale: CGFloat) {
        if let distance { now = distance }
        guard running else { return }
        if began == nil, let apart, apart > 0, let now { began = now / apart }
        self.scale = scale
    }

    /// The record's line; nil when no finger touched.
    var line: String? {
        guard fingers > 0 else { return nil }
        let spread = apart.flatMap { first in now.map { first > 0 ? $0 / first : 1 } }
        let distance = apart.map { "\(Int($0.rounded()))" } ?? "-"
        let ended = tookOver ? "\(stopped.count) [\(stopped.joined(separator: ", "))]" : "-"
        return "grid pinch: fingers \(fingers), apart \(distance), began \(Self.text(began)), scale \(Self.text(scale)), "
            + "spread \(Self.text(spread)), stopped \(ended)"
    }

    private static func text(_ value: CGFloat?) -> String {
        value.map { String(format: "%.2f", Double($0)) } ?? "-"
    }
}
