#if ALBUMIST_OWNER
import Foundation

/// The thread while the photo is pulled up (A299): its end is drawn down to the trip's place on the earth, and it comes out of its bends on the way.
enum VoyageFall {
    /// How far its end is on its way; in the same time its bends go, the small ones first.
    static func drawn(_ share: Double) -> Double { VoyageGlobe.smooth(share, 0.03, 0.80) }

    /// How it hangs once it is down, as silk does: it falls in from above, swings out to one side and from there into its place (the draft).
    private struct Hang {
        var spot: SIMD2<Double>
        /// From where it comes into sight down to its place, and how far out it swings.
        var high: Double
        var bow: Double

        /// `side`: where its end comes from. It keeps clear of the round buttons.
        init(to spot: SIMD2<Double>, from side: Double, in room: VoyageRoom) {
            let isRight = side >= spot.x, free = isRight ? room.width - 64 - spot.x : spot.x - 78
            (self.spot, high) = (spot, max(spot.y - 0.4 * room.top, 60))
            bow = (isRight ? 1 : -1) * min(max(free, 12), 0.17 * high, 52)
        }

        /// Where it is at a height. Over the screen it goes on to where it leaves the photo (`start`).
        func x(at y: Double, from start: SIMD2<Double>) -> Double {
            let over = max(spot.y - y, 0) / high, x = spot.x + bow * sin(Self.turned(2.45 * over))
            return x + (start.x - x) * VoyageGlobe.smooth(over, 1, max((spot.y - start.y) / high, 1.4))
        }

        /// It swings out and most of the way back; higher up it comes to rest there, without a corner.
        private static func turned(_ way: Double) -> Double { way < 2.2 ? way : 2.75 - 0.55 * exp((2.2 - way) / 0.55) }
    }

    /// The photo's thread, whose end goes down to the earth. `points`: where it lies now; `spot`: the place on the earth once the page is up.
    static func fallen(_ points: [SilkPoint], to spot: VoyageGlobe.Sight, _ rise: VoyageRise, in room: VoyageRoom) -> [SilkPoint] {
        guard let first = points.first, let last = points.last, points.count > 8 else { return points }
        let down = drawn(rise.share), start = SIMD2(first.x, first.y), from = SIMD2(last.x, last.y)
        let end = from + (SIMD2(spot.x, rise.onEarth(spot.y)) - from) * down, line = end - start, long = hypot(line.x, line.y)
        // How it hangs in the end is known from the beginning: it goes there evenly, and never folds on its way.
        let whole = VoyageRise(height: rise.height, way: rise.height, isCalm: rise.isCalm), up = SIMD2(start.x, start.y + rise.photoUp - whole.photoUp)
        let place = SIMD2(spot.x, spot.y), hang = Hang(to: place, from: last.x, in: room)
        let made = SilkBends(points).drawn((0..<SilkBends.count).map { pow(1 - down, 1 + 0.35 * Double($0)) }, line: line) { along in
            let straight = up + (place - up) * along
            return SIMD2((hang.x(at: straight.y, from: up) - straight.x) * down, 0)
        }
        return made.enumerated().map { index, point in
            var point = point
            point.width += (Self.width(long * (1 - Double(index) / Double(made.count - 1))) - point.width) * down
            point.light += (1.1 - point.light) * 0.6 * down
            return point
        }
    }

    /// It comes nearer on its way from the photo to the earth: fine where it meets that, thick a hand's breadth over it. `left`: so far to go, in points.
    private static func width(_ left: Double) -> Double { 2.8 + 3.8 * VoyageGlobe.smooth(left, 0, 230) }

    /// Between the photo and the earth it is dark: the light goes with the thread, and reaches further.
    static func lit(_ light: SilkLight, at spot: SIMD2<Double>, _ share: Double) -> SilkLight {
        let down = drawn(share)
        var made = light
        made.place += (spot - light.place) * down
        made.around += 0.27 * down
        made.lamp += 0.25 * down
        made.reach += 75 * down
        return made
    }

    /// Pulled up, the page's thread comes out of the photo over it, and is lost only under the clock, as in the draft.
    static func lost(_ way: SilkWay, _ share: Double, in room: VoyageRoom) -> SilkWay {
        way.lost(above: room.top - 68, whole: room.top - 24, by: VoyageGlobe.smooth(share, 0.55, 0.9))
    }

    /// The earth is turned and the place goes behind it: the thread goes with it.
    static func seen(_ spot: VoyageGlobe.Sight?) -> Double { spot.map { VoyageGlobe.smooth($0.front, 0.02, 0.2) } ?? 0 }

    /// Reduce Motion: the photo's thread stays as it lies, and one comes out of the dark down to the earth.
    static func thread(from room: VoyageRoom, _ rise: VoyageRise?, _ spot: VoyageGlobe.Sight?) -> VoyagePicture.Thread? {
        guard let rise, let spot, rise.way > 0 else { return nil }
        let grown = VoyageGlobe.smooth(rise.share, 0.12, 0.78)
        guard grown > 0 else { return nil }
        let start = SIMD2(room.width * 0.68, rise.height * 0.80 - rise.photoUp), end = SIMD2(spot.x, rise.onEarth(spot.y)), line = end - start
        let hang = Hang(to: end, from: room.width, in: room), long = hypot(line.x, line.y)
        let points = (0...220).map { index -> SilkPoint in
            let along = Double(index) / 220, y = start.y + line.y * along
            return SilkPoint(x: hang.x(at: y, from: start), y: y, width: width(long * (1 - along)))
        }
        let way = lost(SilkRun(points).drawn(.init(tip: grown)).fading(over: 90).shimmering(), rise.share, in: room)
        let light = SilkLight(around: 0.9, lamp: 1.1, place: start + line * 0.6, reach: 180)
        var made = VoyagePicture.Thread(way: way, light: light, shadow: VoyageRow.shadow(0, rise.share))
        made.solid = seen(spot)
        return made
    }
}
#endif
