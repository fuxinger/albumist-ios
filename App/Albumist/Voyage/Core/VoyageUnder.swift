#if ALBUMIST_OWNER
import Foundation

/// What lies under the thread in a photo (A299): on the ground its shadow falls right beside it; before something that stands there it hangs in the air,
/// and its shadow falls far beside it, wide and faint; before the sky there is none. So one sees how deep in the photo it is.
enum VoyageUnder {
    /// How high it hangs before what stands there, and where nothing is known of the photo; at its free end it rises from the ground once more.
    private static let before = 1.9, unknown = 1.1, end = 1.7

    /// The same points with their shadows. `top`: where the photo begins on the screen; `isFree`: the thread ends with them.
    static func shaded(_ points: [SilkPoint], in view: VoyagePath.View, top: Double = 0, isFree: Bool = false) -> [SilkPoint] {
        guard points.count > 2, view.width > 0, view.height > 0 else { return points }
        let page = VoyageRoom(width: view.width, height: view.height, top: 0, foot: view.height)
        let found = points.map { point -> SIMD2<Double> in
            let x = min(max(point.x, 2), view.width - 2), y = min(max(point.y - top, 2), view.height - 2)
            // A tower stands before the sky.
            let isBefore = !(view.front?.isGround ?? false) && view.front?.covers(x, y, in: page) ?? 0 > 0.5
            let sky = view.sky(at: x).map { VoyageGlobe.smooth(y, $0 - 6, $0 + 14) } ?? 0.5, much = isBefore ? 1 : sky
            // The ground begins softly: where it does is known only roughly.
            guard let level = view.level(at: x) else { return SIMD2(much, isBefore ? before : unknown) }
            return SIMD2(much, before * (1 - (isBefore ? 0.5 : 1) * VoyageGlobe.smooth(y, level - 6, level + 22)))
        }
        let soft = evened(evened(found))
        var left = 0.0
        return points.indices.reversed().map { index in
            var made = points[index]
            if index < points.count - 1 { left += hypot(points[index + 1].x - points[index].x, points[index + 1].y - points[index].y) }
            (made.casts, made.lifted) = (soft[index].x, soft[index].y + (isFree ? end * (1 - VoyageGlobe.smooth(left, 0, 64)) : 0))
            return made
        }.reversed()
    }

    /// Each one as those beside it are: no shadow begins or ends at once.
    private static func evened(_ values: [SIMD2<Double>], reach: Int = 9) -> [SIMD2<Double>] {
        var sums = [SIMD2(0.0, 0.0)]
        for value in values { sums.append(sums[sums.count - 1] + value) }
        return values.indices.map { index in
            let first = max(index - reach, 0), last = min(index + reach + 1, values.count)
            return (sums[last] - sums[first]) / Double(last - first)
        }
    }
}
#endif
