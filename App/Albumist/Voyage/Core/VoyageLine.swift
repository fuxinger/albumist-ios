#if ALBUMIST_OWNER
import Foundation

/// The line one searches on is the thread (A299, Fuchs 31.12.2026: „die Linie bei der Suche wo man tippt, der Faden … Der sich spannt“): it hangs
/// loose, tightens when the finger comes, and swings out like a string.
struct VoyageLine: Hashable, Sendable {
    /// Of the whole width, and where the tight line lies in it.
    var width: Double
    var line: Double

    /// So far it hangs down at its lowest.
    static let depth = 74.0
    /// In so many seconds it is tight; then it still swings a little.
    static let pull = 0.30
    /// It is still after this many seconds.
    static let tightAfter = 1.0
    static let looseAfter = 0.8
    private static let swings = 9.0

    /// How far it hangs, 1 loose, 0 tight, below 0 it swings over the line. `seconds`: since the finger came.
    static func tightening(_ seconds: Double) -> Double {
        if seconds <= 0 { return 1 }
        if seconds < pull { return cos(seconds / pull * .pi / 2) }
        if seconds >= tightAfter { return 0 }
        // It arrives at the line as fast as it leaves it on the other side.
        let after = seconds - pull
        return -(1 / (4 * swings * pull)) * exp(-after / 0.12) * sin(2 * .pi * swings * after)
    }

    /// The finger has gone and nothing was written: it sinks again.
    static func loosening(_ seconds: Double) -> Double {
        if seconds <= 0 { return 0 }
        if seconds >= looseAfter { return 1 }
        let share = seconds / 0.115
        return 1 - exp(-share) * (1 + share)
    }

    /// The thread, from beyond the left edge to beyond the right one. The number of its points is always the same.
    func way(hanging share: Double) -> SilkWay {
        let knots = (0...16).map { number in
            let at = -0.06 + Double(number) / 16 * 1.12, near = min(abs(at - 0.41) / 0.43, 1)
            return SilkPoint(x: at * width, y: line + Self.depth * share * 0.5 * (1 + cos(.pi * near)), width: 3.4, blur: 0)
        }
        return SilkWay(through: knots, pieces: Array(repeating: 18, count: 16))
    }

    /// The light that runs along it while it tightens.
    func lamp(_ seconds: Double) -> Double { width * (0.1 + 0.8 * min(max(seconds / 0.7, 0), 1)) }
}
#endif
