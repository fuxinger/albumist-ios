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
    /// How often the fibres have gone round each other up to here (`SilkYarn`).
    var turn = 0.0
    /// What lies under it here: how much of a shadow there is on that, none on the sky; and how high it hangs over that, in measures of how far beside
    /// it its shadow falls when it lies on something (`VoyageUnder`).
    var casts = 1.0
    var lifted = 0.0
    /// How deep it runs behind whatever stands there, 0 to 1: that lets no light of it through (`VoyageUnder`).
    var deep = 0.0

    /// The same point with everything halfway, or some other share of the way, to another one.
    func mixed(with other: SilkPoint, _ share: Double) -> SilkPoint {
        func at(_ path: KeyPath<SilkPoint, Double>) -> Double { self[keyPath: path] + (other[keyPath: path] - self[keyPath: path]) * share }
        return SilkPoint(x: at(\.x), y: at(\.y), width: at(\.width), blur: at(\.blur), alpha: at(\.alpha), light: at(\.light), hidden: at(\.hidden),
                         turn: at(\.turn), casts: at(\.casts), lifted: at(\.lifted), deep: at(\.deep))
    }
}

/// The way of the thread: a smooth curve through a few knots, drawn through points that lie as close as its thickness there asks for.
struct SilkWay: Hashable, Sendable {
    private(set) var points: [SilkPoint]

    init(points: [SilkPoint]) { self.points = points }

    /// `pieces`: how many points each stretch between two knots gets.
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

    init(through knots: [SilkPoint]) {
        self.init(through: knots, pieces: Self.pieces(through: knots))
    }

    static func pieces(through knots: [SilkPoint]) -> [Int] {
        zip(knots, knots.dropFirst()).map { max(2, Int((hypot($0.x - $1.x, $0.y - $1.y) * 1.15 / step(($0.width + $1.width) / 2)).rounded(.up))) }
    }

    /// So far apart are two points: fine silk makes small bends, thick silk large ones.
    static func step(_ width: Double) -> Double { min(max(1.9, 0.32 * width), 8) }

    /// The same way with its points as far apart as they have to be.
    func evened() -> SilkWay {
        guard let first = points.first, let last = points.last, points.count > 2 else { return self }
        var made = [first], left = Self.step(first.width)
        for (one, next) in zip(points, points.dropFirst()) {
            let long = hypot(next.x - one.x, next.y - one.y)
            var at = left
            while at < long {
                let point = one.mixed(with: next, at / long)
                made.append(point)
                at += Self.step(point.width)
            }
            left = at - long
        }
        made.append(last)
        return SilkWay(points: made)
    }

    /// Where two pieces of it meet it turns in a round and not in a corner: each point there goes where those beside it would have it, the more of them
    /// the nearer it lies to the seam. `reach`: so far to either side, in points of the screen.
    static func rounded(_ points: [SilkPoint], at seam: Int, over reach: Double) -> [SilkPoint] {
        guard points.indices.contains(seam), points.count > 4, reach > 1 else { return points }
        var gone = [0.0]
        for (one, next) in zip(points, points.dropFirst()) { gone.append(gone[gone.count - 1] + hypot(next.x - one.x, next.y - one.y)) }
        var made = points
        for index in points.indices {
            let near = 1 - pow((gone[index] - gone[seam]) / reach, 2)
            guard near > 0 else { continue }
            // As far to one side as to the other, so the ends stay where they are.
            let soft = 0.34 * reach * near * near, most = min(2.5 * soft, gone[index] - gone[0], gone[gone.count - 1] - gone[index])
            guard most > 0.5 else { continue }
            var x = 0.0, y = 0.0, all = 0.0
            func counts(_ other: Int) {
                let wide = gone[min(other + 1, gone.count - 1)] - gone[max(other - 1, 0)], off = (gone[other] - gone[index]) / soft
                let weight = wide * exp(-off * off / 2)
                (x, y, all) = (x + points[other].x * weight, y + points[other].y * weight, all + weight)
            }
            counts(index)
            var before = index - 1, after = index + 1
            while before >= 0, gone[index] - gone[before] <= most { counts(before); before -= 1 }
            while after < points.count, gone[after] - gone[index] <= most { counts(after); after += 1 }
            (made[index].x, made[index].y) = (x / all, y / all)
        }
        return made
    }

    /// How often its fibres have gone round each other at each point: `turn` at the first one, and on from there. Two pieces of a thread made one
    /// after the other fit at their seam.
    func spun(from turn: Double = 0) -> SilkWay {
        var made = self, turned = turn
        for index in points.indices {
            if index > 0 {
                let one = points[index - 1], next = points[index]
                turned += SilkYarn.turns(along: hypot(next.x - one.x, next.y - one.y), width: (one.width + next.width) / 2)
            }
            made.points[index].turn = turned
        }
        return made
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

    /// It is lost upwards between two heights, under the clock and the buttons.
    func lost(above high: Double, whole low: Double, by amount: Double = 1) -> SilkWay {
        guard amount > 0 else { return self }
        var made = self
        for index in points.indices { made.points[index].alpha *= 1 - amount * (1 - VoyageGlobe.smooth(points[index].y, high, low)) }
        return made
    }

    /// Its first stretch is lost in the distance: it comes out of nothing.
    func fading(over length: Double) -> SilkWay {
        var made = self, gone = 0.0
        for index in points.indices {
            if index > 0 { gone += hypot(points[index].x - points[index - 1].x, points[index].y - points[index - 1].y) }
            guard gone < length else { break }
            made.points[index].alpha *= SilkRun.veil(VoyageGlobe.smooth(gone, 0, length))
        }
        return made
    }

    /// Dark depths and a sheen that comes and goes along the thread: both lie in the silk, so they travel with it.
    func shimmering(by amount: Double = 0.34, beyond: Double = 0) -> SilkWay {
        var made = self, gone = -beyond
        for index in points.indices.reversed() {
            if index < points.count - 1 { gone -= hypot(points[index].x - points[index + 1].x, points[index].y - points[index + 1].y) }
            let slow = 0.62 * sin(gone / 23), quick = 0.55 * sin(gone / 9.7 + 1.3) * sin(gone / 41 + 0.4)
            made.points[index].light *= 1 + amount * (slow + quick)
        }
        return made
    }

    /// Only so much of it is there, all along.
    func veiled(_ solid: Double) -> SilkWay {
        guard solid < 1 else { return self }
        let each = SilkRun.veil(solid)
        return SilkWay(points: points.map { point in
            var made = point
            made.alpha *= each
            return made
        })
    }

    /// What stands in front in a photo hides it, as far down as the photo can be seen: `place`: where it stands (left, top, width, height); `melts`:
    /// from where on it is lost in the dark, in shares of its height.
    func hidden(in place: SIMD4<Double>, melts: Double = 1, by amount: Double = 1) -> SilkWay {
        var made = self
        for index in made.points.indices {
            let left = melts < 1 ? min(max((1 - (made.points[index].y - place.y) / max(place.w, 1)) / (1 - melts), 0), 1) : 1
            made.points[index].hidden = amount * left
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
                         hidden: eased(\.hidden), casts: eased(\.casts), lifted: eased(\.lifted))
    }
}
#endif
