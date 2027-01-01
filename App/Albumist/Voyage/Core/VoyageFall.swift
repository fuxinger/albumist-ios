#if ALBUMIST_OWNER
import Foundation

/// The thread while the photo is pulled up (A299): its free end is drawn down to the newest trip's place on the earth, and it comes out of its bends
/// on the way. Under an older photo, where the thread goes on to the next one, it comes out of the dark.
enum VoyageFall {
    /// How far its end is on its way; in the same time its bends go, the small ones first.
    static func drawn(_ share: Double) -> Double { VoyageGlobe.smooth(share, 0.03, 0.80) }

    /// The newest photo's thread, whose end goes down to the earth. `points`: where it lies now; `share`: how far the page is pulled up, 0 to 1.
    static func fallen(_ points: [SilkPoint], to spot: SIMD2<Double>, _ share: Double) -> [SilkPoint] {
        guard let first = points.first, let last = points.last, points.count > 8 else { return points }
        let down = drawn(share), end = SIMD2(last.x, last.y) + (spot - SIMD2(last.x, last.y)) * down, line = end - SIMD2(first.x, first.y)
        let beside = SIMD2(-line.y, line.x), left = (0..<SilkBends.count).map { pow(1 - down, 1 + 0.35 * Double($0)) }
        let made = SilkBends(points).drawn(left, line: line) { along in
            // As it hangs: a long quiet swing to the left and a smaller one to the right.
            beside * (0.055 * sin(.pi * along) + 0.05 * sin(2 * .pi * along)) * down
        }
        return made.enumerated().map { index, point in
            let along = Double(index) / Double(made.count - 1)
            var point = point
            // It comes nearer on its way: thicker in the middle, fine where it meets the earth.
            point.width += (2.9 + 2.2 * sin(.pi * pow(along, 0.8)) - point.width) * down
            point.light += (1 - point.light) * 0.5 * down
            return point
        }
    }

    /// The earth is turned and the place goes behind it: the thread goes with it.
    static func seen(_ spot: VoyageGlobe.Sight?) -> Double { spot.map { VoyageGlobe.smooth($0.front, 0.02, 0.2) } ?? 0 }

    /// Under an older trip's photo: out of the dark down to the earth.
    static func thread(from room: VoyageRoom, _ rise: VoyageRise?, _ spot: VoyageGlobe.Sight?) -> VoyagePicture.Thread? {
        guard let rise, let spot, rise.way > 0 else { return nil }
        let grown = VoyageGlobe.smooth(rise.share, 0.12, 0.78)
        guard grown > 0 else { return nil }
        let start = SIMD2(room.width * 0.63, rise.height * 0.80 - rise.photoUp), end = SIMD2(spot.x, rise.onEarth(spot.y)), line = end - start
        let beside = SIMD2(-line.y, line.x)
        let points = (0...220).map { index -> SilkPoint in
            let along = Double(index) / 220, place = start + line * along + beside * (-0.06 * sin(2 * .pi * along) * (1 - 0.3 * along))
            return SilkPoint(x: place.x, y: place.y, width: 2.9 + 2.4 * sin(.pi * pow(along, 0.8)))
        }
        let way = SilkRun(points).drawn(.init(tip: grown)).fading(over: 90).shimmering()
            .lost(above: room.top - 38, whole: room.top + 28, by: VoyageGlobe.smooth(rise.share, 0.55, 0.9))
        var made = VoyagePicture.Thread(way: way, light: SilkLight(around: 0.62, lamp: 0.9, place: SIMD2(room.width * 0.6, room.height * (0.5 - 0.3 * rise.share)),
                                                                   reach: 110), shadow: VoyageRow.shadow(0, rise.share))
        made.solid = seen(spot)
        return made
    }
}
#endif
