#if ALBUMIST_OWNER
import Foundation

/// How a thread lies beside the straight line between its ends, taken apart into bends as one takes a sound apart into its notes (A299): the first is
/// one wide curve, each next one finer. Silk that is pulled loses its fine bends first, and as it is let go they come back last. So it never has a
/// corner on its way.
struct SilkBends {
    static let count = 14
    private let points: [SilkPoint]
    private let share: [Double]
    private let tip: SIMD2<Double>
    private let line: SIMD2<Double>
    private var strong = Array(repeating: SIMD2(0.0, 0.0), count: count)

    /// `share`: how far along the thread each point is.
    init(_ points: [SilkPoint], _ share: [Double]) {
        (self.points, self.share) = (points, share)
        let first = points.first ?? SilkPoint(x: 0, y: 0), last = points.last ?? first
        (tip, line) = (SIMD2(first.x, first.y), SIMD2(last.x - first.x, last.y - first.y))
        for index in points.indices.dropFirst().dropLast() {
            let out = beside(index) * (share[index + 1] - share[index - 1])
            each(index) { strong[$0] += out * $1 }
        }
    }

    init(_ points: [SilkPoint]) {
        let last = Double(max(points.count - 1, 1))
        self.init(points, points.indices.map { Double($0) / last })
    }

    private func beside(_ index: Int) -> SIMD2<Double> { SIMD2(points[index].x, points[index].y) - tip - line * share[index] }

    /// Every bend with its height there.
    private func each(_ index: Int, _ work: (Int, Double) -> Void) {
        let angle = Double.pi * share[index], twice = 2 * cos(angle)
        var (before, now) = (0.0, sin(angle))
        for bend in 0..<Self.count {
            work(bend, now)
            (before, now) = (now, twice * now - before)
        }
    }

    /// The thread with so much of each bend; what is finer than all of them goes with the last. `line`: from its first point to where its last one is
    /// now; `along`: how far along that each point is then; `off`: what it swings beside that, so far along it.
    func drawn(_ amounts: [Double], line: SIMD2<Double>? = nil, along: [Double]? = nil, off: (Double) -> SIMD2<Double> = { _ in SIMD2(0, 0) })
        -> [SilkPoint] {
        let now = line ?? self.line
        return points.indices.map { index in
            var made = points[index], all = SIMD2(0.0, 0.0), left = all
            each(index) { bend, height in
                all += strong[bend] * height
                left += strong[bend] * height * amounts[bend]
            }
            let out = left + (beside(index) - all) * amounts[Self.count - 1] + off(share[index])
            let goes = along?[index] ?? share[index]
            (made.x, made.y) = (tip.x + now.x * goes + out.x, tip.y + now.y * goes + out.y)
            return made
        }
    }

    /// Pulled: 0 as it lies, 1 straight.
    func taut(_ tight: Double) -> [SilkPoint] {
        tight > 0 ? drawn((0..<Self.count).map { pow(1 - min(tight, 1), 1 + 0.55 * Double($0)) }) : points
    }
}
#endif
