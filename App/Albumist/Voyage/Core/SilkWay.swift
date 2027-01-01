#if ALBUMIST_OWNER
import Foundation

/// One point of the silk thread's way, in points of the screen (A299: the thread of „Eine Reise durch deine Reisen“).
struct SilkPoint: Hashable, Sendable {
    var x: Double
    var y: Double
    /// How wide the thread is here: fine and far in the photo, thick close by the person.
    var width = 2.6
    /// How far out of focus.
    var blur = 0.0
    var alpha = 1.0
    var light = 1.0
    /// How much of it is hidden by whatever stands in front of it in the photo (`SilkScene.Cover`), 0 to 1.
    var hidden = 0.0
}

/// The way of the thread: a smooth curve through a few knots, with a point every so many points of the screen.
struct SilkWay: Hashable, Sendable {
    private(set) var points: [SilkPoint]

    init(points: [SilkPoint]) { self.points = points }

    /// - Parameters:
    ///   - pieces: how many points each stretch between two knots gets. A thread that moves keeps those of its rest (`pieces(through:step:)`):
    ///     its fibres hang on the points (`SilkYarn`).
    init(through knots: [SilkPoint], pieces: [Int]) {
        guard knots.count > 1, pieces.count == knots.count - 1 else {
            points = knots
            return
        }
        let ends = [knots[0].mirrored(at: knots[1])] + knots + [knots[knots.count - 1].mirrored(at: knots[knots.count - 2])]
        points = []
        points.reserveCapacity(pieces.reduce(1, +))
        for (index, count) in pieces.enumerated() {
            let stretch = Stretch(before: ends[index], from: ends[index + 1], until: ends[index + 2], after: ends[index + 3])
            for step in 0..<max(1, count) { points.append(stretch.point(Double(step) / Double(max(1, count)))) }
        }
        points.append(knots[knots.count - 1])
    }

    init(through knots: [SilkPoint], step: Double = 1.6) {
        self.init(through: knots, pieces: Self.pieces(through: knots, step: step))
    }

    static func pieces(through knots: [SilkPoint], step: Double = 1.6) -> [Int] {
        zip(knots, knots.dropFirst()).map { max(2, Int((hypot($0.x - $1.x, $0.y - $1.y) * 1.25 / max(0.1, step)).rounded(.up))) }
    }

    /// The free end: it grows thinner over the last stretch. `after`: so much more thread hangs on it, so the end is not here yet.
    func tapered(over length: Double = 26, to least: Double = 0.06, after: Double = 0) -> SilkWay {
        var made = self, gone = after
        for index in points.indices.reversed() {
            if index < points.count - 1 { gone += hypot(points[index].x - points[index + 1].x, points[index].y - points[index + 1].y) }
            let share = gone / max(1, length)
            guard share < 1 else { break }
            made.points[index].width *= least + (1 - least) * pow(max(0, share), 0.62)
        }
        return made
    }

    /// Only its first part is there yet, 0 to 1: it grows out of what it hangs on. Its end is thin until it has arrived.
    func grown(_ share: Double, over length: Double = 34) -> SilkWay {
        guard share < 1 else { return self }
        let until = self.length * max(0, share), thin = 0.06 + 0.94 * VoyageGlobe.smooth(share, 0.85, 1)
        var made = self, gone = 0.0
        for index in points.indices {
            if index > 0 { gone += hypot(points[index].x - points[index - 1].x, points[index].y - points[index - 1].y) }
            let left = (until - gone) / max(1, length)
            if left <= 0 {
                (made.points[index].width, made.points[index].alpha) = (points[index].width * thin, 0)
            } else if left < 1 {
                made.points[index].width *= thin + (1 - thin) * pow(left, 0.62)
            }
        }
        return made
    }

    /// It is lost upwards between two heights, under the clock and the buttons.
    func lost(above high: Double, whole low: Double, by amount: Double = 1) -> SilkWay {
        guard amount > 0 else { return self }
        var made = self
        for index in points.indices { made.points[index].alpha *= 1 - amount * (1 - VoyageGlobe.smooth(points[index].y, high, low)) }
        return made
    }

    /// Dark depths and a sheen that comes and goes along the thread.
    func shimmering(from start: Double, by amount: Double = 0.34) -> SilkWay {
        var made = self, gone = start
        for index in points.indices {
            if index > 0 { gone += hypot(points[index].x - points[index - 1].x, points[index].y - points[index - 1].y) }
            let slow = 0.62 * sin(gone / 23), quick = 0.55 * sin(gone / 9.7 + 1.3) * sin(gone / 41 + 0.4)
            made.points[index].light *= 1 + amount * (slow + quick)
        }
        return made
    }

    var widest: Double { points.map(\.width).max() ?? 0 }
    var length: Double { zip(points, points.dropFirst()).reduce(0) { $0 + hypot($1.0.x - $1.1.x, $1.0.y - $1.1.y) } }
}

private extension SilkPoint {
    /// Where the curve would come from before its first knot, or go after its last.
    func mirrored(at next: SilkPoint) -> SilkPoint {
        var made = self
        (made.x, made.y) = (2 * x - next.x, 2 * y - next.y)
        return made
    }
}

/// The curve between two knots: Catmull and Rom's with the root of the distances, which neither loops nor overshoots.
private struct Stretch {
    let before, from, until, after: SilkPoint
    let one, two, three: Double

    init(before: SilkPoint, from: SilkPoint, until: SilkPoint, after: SilkPoint) {
        func root(_ one: SilkPoint, _ other: SilkPoint) -> Double { max(1e-3, hypot(one.x - other.x, one.y - other.y).squareRoot()) }
        (self.before, self.from, self.until, self.after) = (before, from, until, after)
        one = root(before, from)
        two = one + root(from, until)
        three = two + root(until, after)
    }

    func point(_ share: Double) -> SilkPoint {
        let time = one + (two - one) * share, soft = share * share * (3 - 2 * share)
        func along(_ path: KeyPath<SilkPoint, Double>) -> Double {
            let first = before[keyPath: path] * (one - time) / one + from[keyPath: path] * time / one
            let middle = from[keyPath: path] * (two - time) / (two - one) + until[keyPath: path] * (time - one) / (two - one)
            let last = until[keyPath: path] * (three - time) / (three - two) + after[keyPath: path] * (time - two) / (three - two)
            let early = first * (two - time) / two + middle * time / two
            let late = middle * (three - time) / (three - one) + last * (time - one) / (three - one)
            return early * (two - time) / (two - one) + late * (time - one) / (two - one)
        }
        func eased(_ path: KeyPath<SilkPoint, Double>) -> Double { from[keyPath: path] + (until[keyPath: path] - from[keyPath: path]) * soft }
        return SilkPoint(x: along(\.x), y: along(\.y), width: eased(\.width), blur: eased(\.blur), alpha: eased(\.alpha), light: eased(\.light),
                         hidden: eased(\.hidden))
    }
}
#endif
