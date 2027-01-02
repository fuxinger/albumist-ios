#if ALBUMIST_OWNER
import Foundation

/// The line one searches on is the thread (A299, Fuchs 31.12.2026: „die Linie bei der Suche wo man tippt, der Faden … Der sich spannt“): it hangs
/// loose, tightens when the finger comes, and swings out like a string.
struct VoyageLine: Hashable, Sendable {
    /// Of the whole width, and where the tight line lies in it.
    var width: Double
    var line: Double

    /// How far it hangs: at its lowest 0.93 of this.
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

    /// The thread, from beyond the left edge to beyond the right one. The number of its points is always the same, and its fibres stay where they are
    /// on it while it moves.
    func way(hanging share: Double) -> SilkWay {
        let knots = (0...16).map { number -> SilkPoint in
            // Lowest left of the middle; at the right it nearly lies already.
            let at = -0.06 + Double(number) / 16 * 1.12, bow = sin(.pi * min(max(at, 0), 1)), down = bow * (0.9 * bow + 0.34 * sin(5.2 * at + 0.7))
            return SilkPoint(x: at * width, y: line + Self.depth * share * down, width: 3.6 + 1.6 * min(max(share, 0), 1))
        }
        return SilkWay(points: SilkWay(through: knots, pieces: Array(repeating: 18, count: 16)).points.map { point in
            var made = point
            made.turn = SilkYarn.turns(along: point.x, width: 3.6)
            return made
        })
    }

    /// So long a light runs along it when something was found: it sets out as the hits come.
    static let finds = 1.3

    /// Its own light, and what runs along it. `tight`: seconds since the finger came, nil: it hangs loose; `found`: since something was found; `rests`:
    /// since a light set out along the loose thread, as on the start page (`VoyageBreath`).
    static func glow(tight: Double?, found: Double? = nil, rests: Double? = nil) -> SilkGlow {
        var made = SilkGlow(much: tight == nil ? 1 : 1.25)
        for (share, strength) in [(tight.map { $0 / 0.9 }, 0.7), (found.map { $0 / finds }, 1), (rests.map { $0 / VoyageBreath.runs }, 0.8)] {
            guard let share, share > 0, share < 1 else { continue }
            made.runs.append(.init(at: share, strength: strength * VoyageGlobe.smooth(share, 0, 0.1) * (1 - VoyageGlobe.smooth(share, 0.9, 1))))
        }
        return made
    }

    /// The light that falls on it: it runs along the thread while that tightens, and is brighter there.
    func light(_ seconds: Double?) -> SilkLight {
        guard let seconds else { return SilkLight(around: 0.72, lamp: 0.8, place: SIMD2(0.57 * width, line), reach: 130) }
        return SilkLight(around: 0.72, lamp: 1.5, place: SIMD2(width * (0.1 + 0.85 * min(max(seconds / 0.9, 0), 1)), line), reach: 90)
    }
}
#endif
