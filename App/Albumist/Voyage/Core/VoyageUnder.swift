#if ALBUMIST_OWNER
import Foundation

/// What lies under the thread in a photo (A299): on the ground its shadow falls right beside it; before something that stands there it hangs in the air,
/// and its shadow falls far beside it, wide and faint; before the sky there is none. So one sees how deep in the photo it is. And behind somebody nobody
/// sees its light.
enum VoyageUnder {
    /// How high it hangs before what stands there, and where nothing is known of the photo; at its free end it rises from the ground once more.
    private static let before = 1.2, unknown = 0.8, end = 1.2
    /// So far behind the edge of what stands there the last of its light comes past, in points.
    private static let past = 12.0

    /// The same points with their shadows. `top`: where the photo begins on the screen; `isFree`: the thread ends with them.
    static func shaded(_ points: [SilkPoint], in view: VoyagePath.View, top: Double = 0, isFree: Bool = false) -> [SilkPoint] {
        guard points.count > 2, view.width > 0, view.height > 0 else { return points }
        let page = VoyageRoom(width: view.width, height: view.height, top: 0, foot: view.height)
        // How much of a shadow, how high it hangs, and how far that counts.
        let found = points.map { point -> SIMD3<Double> in
            let x = min(max(point.x, 2), view.width - 2), y = min(max(point.y - top, 2), view.height - 2)
            // A tower stands before the sky. Where the thread runs behind it nobody sees what is under it.
            let covered = view.front?.covers(x, y, in: page) ?? 0, isCovered = covered > 0.5, isBefore = isCovered && !(view.front?.isGround ?? false)
            // Cut out along the sky, the photo says it point by point; else the sky's end is known only roughly.
            let sky = view.front?.isGround == true ? covered : view.sky(at: x).map { VoyageGlobe.smooth(y, $0 + 3, $0 + 27) } ?? 0.5
            let much = isBefore ? 1 : sky
            let counts = isCovered && point.hidden > 0.5 ? 0.001 : 1
            // The ground begins softly: where it does is known only roughly.
            guard let level = view.level(at: x) else { return SIMD3(much, isBefore ? before : unknown, 1) * counts }
            return SIMD3(much, before * (1 - (isBefore ? 0.5 : 1) * VoyageGlobe.smooth(y, level - 6, level + 22)), 1) * counts
        }
        // It grows softly where something begins under it, but on the sky beside a tower it is gone at once: there it has nothing to fall on.
        let soft = evened(evened(found)).map { SIMD2($0.x, $0.y) / $0.z }, near = evened(found, reach: 2).map { $0.x / $0.z }
        var left = 0.0
        return points.indices.reversed().map { index in
            var made = points[index]
            if index < points.count - 1 { left += hypot(points[index + 1].x - points[index].x, points[index + 1].y - points[index].y) }
            made.casts = soft[index].x * min(2 * near[index], 1)
            made.lifted = soft[index].y + (isFree ? end * (1 - VoyageGlobe.smooth(left, 0, 64)) : 0)
            made.deep = view.front.map { deep(SIMD2(made.x, made.y - top), behind: $0, in: page) } ?? 0
            return made
        }.reversed()
    }

    /// Nothing at the edge of what stands there, all of it where only that is around.
    private static func deep(_ spot: SIMD2<Double>, behind front: VoyageFront, in page: VoyageRoom) -> Double {
        let around = (0..<8).reduce(0) { sum, side in
            let angle = Double(side) * .pi / 4
            // Whoever stands at the page's side goes on there.
            let x = min(max(spot.x + past * cos(angle), 0), page.width), y = min(max(spot.y + past * sin(angle), 0), page.height)
            return sum + front.covers(x, y, in: page)
        }
        return VoyageGlobe.smooth(around / 8, 0.5, 1)
    }

    /// Each one as those beside it are: no shadow begins or ends at once.
    private static func evened(_ values: [SIMD3<Double>], reach: Int = 9) -> [SIMD3<Double>] {
        var sums = [SIMD3(0.0, 0.0, 0.0)]
        for value in values { sums.append(sums[sums.count - 1] + value) }
        return values.indices.map { index in
            let first = max(index - reach, 0), last = min(index + reach + 1, values.count)
            return (sums[last] - sums[first]) / Double(last - first)
        }
    }
}
#endif
