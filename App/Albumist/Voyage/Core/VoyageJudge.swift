#if ALBUMIST_OWNER
import Foundation

/// What speaks against a way of the thread through a photo of the start page (A299): it stays on the page and clear of the people, bends softly, and
/// goes behind what stands in front without coming apart. What is where stands in a small table, for hundreds of ways are tried for every photo.
struct VoyageJudge: Sendable {
    /// A way that is tried, in points at about the same distance from each other.
    struct Way {
        var points: [SIMD2<Double>]
        /// Between these of its points it goes behind what stands in front; the others lie over it.
        var behind = 0..<0
        /// It ends in this photo.
        var isFree = false
        /// Where it turns round far away: there it may bend more sharply.
        var turn: Int?
        /// It goes round something: behind it on the way there, before it on the way back.
        var isRound = false
    }

    let room: VoyageRoom
    /// What stands in front is the land itself: the thread lies on it, or dips behind its crest.
    let isLand: Bool
    let hasFront: Bool
    /// How much of the thread's room it takes, 0 to 1: what fills the photo is its ground, and the thread may lie on it.
    let filled: Double
    private static let cell = 3.0
    private let columns, rows: Int
    /// For each cell of the page: how much of it is in front; whether a head is there; and how much the thread harms there.
    private let covers: [UInt8]
    private let heads: [Bool]
    private let harm: [Double]

    init(_ view: VoyagePath.View, in room: VoyageRoom) {
        let columns = Int(view.width / Self.cell) + 1, rows = Int(view.height / Self.cell) + 1
        let page = VoyageRoom(width: view.width, height: view.height, top: 0, foot: view.height)
        var covers = [UInt8](repeating: 0, count: columns * rows), heads = [Bool](repeating: false, count: columns * rows)
        var harm = [Double](repeating: 0, count: columns * rows)
        func each(_ box: VoyageBox, air: Double, _ work: (Int) -> Void) {
            let left = max(Int((box.left - air) / Self.cell), 0), right = min(Int((box.right + air) / Self.cell), columns - 1)
            let top = max(Int((box.top - air) / Self.cell), 0), foot = min(Int((box.foot + air) / Self.cell), rows - 1)
            guard left <= right, top <= foot else { return }
            for row in top...foot { for column in left...right { work(row * columns + column) } }
        }
        if let front = view.front {
            for row in 0..<rows {
                for column in 0..<columns {
                    covers[row * columns + column] = UInt8(front.covers((Double(column) + 0.5) * Self.cell, (Double(row) + 0.5) * Self.cell, in: page) * 255)
                }
            }
        }
        for person in view.people {
            each(person.body, air: 4) { harm[$0] = max(harm[$0], 0.13) }
            each(person.head, air: 28) { harm[$0] = max(harm[$0], 0.2) }
            each(person.head, air: 12) { harm[$0] = max(harm[$0], 1.1) }
            each(person.head, air: 10) { heads[$0] = true }
        }
        (self.room, self.columns, self.rows, self.covers, self.heads, self.harm) = (room, columns, rows, covers, heads, harm)
        (hasFront, isLand) = (view.front != nil, view.front?.isLand ?? false)
        let inRoom = covers[min(max(Int(room.top / Self.cell), 0), rows - 1) * columns..<min(max(Int(room.foot / Self.cell), 1), rows) * columns]
        filled = Double(inRoom.count { $0 > 127 }) / Double(max(inRoom.count, 1))
    }

    private func cell(_ x: Double, _ y: Double) -> Int? {
        let column = Int((x / Self.cell).rounded(.down)), row = Int((y / Self.cell).rounded(.down))
        return column >= 0 && column < columns && row >= 0 && row < rows ? row * columns + column : nil
    }

    /// Where it goes behind what stands in front: everywhere but over what stands at the page's side, where it comes in or goes out. There it is always
    /// seen, for it goes on in the next photo; only never across a face: it goes behind whoever stands there.
    func behind(_ points: [SIMD2<Double>], until last: Int? = nil) -> Range<Int> {
        guard hasFront, let first = points.firstIndex(where: { $0.x > 0 && !isCovered($0) }) else { return 0..<0 }
        let end = max(last ?? (points.lastIndex { $0.x < room.width && !isCovered($0) } ?? first) + 1, first)
        func isHead(_ spot: SIMD2<Double>) -> Bool { cell(spot.x, spot.y).map { heads[$0] } ?? false }
        return (points[..<first].contains(where: isHead) ? 0 : first)..<(last == nil && points[end...].contains(where: isHead) ? points.count : end)
    }

    /// How much is in front there, 0 to 1.
    func covers(_ spot: SIMD2<Double>) -> Double { hasFront ? cell(spot.x, spot.y).map { Double(covers[$0]) / 255 } ?? 0 : 0 }
    func isCovered(_ spot: SIMD2<Double>) -> Bool { covers(spot) > 0.5 }

    // MARK: Along the way

    private struct Walk {
        var out = 0.0, side = 0.0, sharp = 0.0, turned = 0.0, harm = 0.0
        /// In points of the screen: all of it, what is seen of it, what of that lies over something, over something at the page's side as it comes in
        /// or goes out, and what runs along an edge.
        var long = 0.0, seen = 0.0, over = 0.0, enters = 0.0, grazed = 0.0
        var end = SIMD2(0.0, 0.0)
        var times = 0, slivers = 0, loops = 0, feet = 0, heads = 0
        var high = Double.infinity, low = -Double.infinity, right = 0.0
        fileprivate var stretch = 0.0, graze = 0.0, isFirst = true, wasGone: Bool?, cameOut: SIMD2<Double>?

        /// The first and the last stretch go on in the next photo, or end there.
        mutating func closes(isLast: Bool) {
            if stretch < (wasGone == true ? 14 : 24), !isFirst, !isLast { slivers += 1 }
            (isFirst, stretch) = (false, 0)
        }
    }

    private func walk(_ way: Way) -> Walk {
        var made = Walk()
        let points = way.points, last = points.count - 1
        for (index, point) in points.enumerated() {
            (made.high, made.low) = (min(made.high, point.y), max(made.low, point.y))
            made.out += max(0, (room.top - 4 - point.y) / 30) + max(0, (point.y - room.foot - 2) / 30)
            if index > 5, index < last - 5 || way.isFree { made.side += max(0, (11 - point.x) / 11) + max(0, (point.x - room.width + 11) / 11) }
            let step = index > 0 ? point - points[index - 1] : SIMD2(0, 0), far = (step * step).sum().squareRoot(), cover = covers(point)
            let isGone = cover > 0.5 && way.behind.contains(index)
            passes(point, far, cover, isGone, &made)
            if way.isFree, index > points.count * 7 / 10 { made.end += SIMD2(isGone ? 0 : far, far) }
            if !isGone, cover > 0.5 {
                if index < way.behind.lowerBound || !way.isFree && index >= way.behind.upperBound { made.enters += far } else { made.over += far }
            }
            guard index > 0, index < last else { continue }
            let next = points[index + 1] - point, angle = abs(atan2(step.x * next.y - step.y * next.x, step.x * next.x + step.y * next.y))
            made.turned += angle
            let round = way.turn.map { abs(index - $0) < 5 } ?? false ? 9.0 : 28
            if !isGone { made.sharp += max(0, angle / max((far + (next * next).sum().squareRoot()) / 2, 0.1) * round - 1) }
        }
        made.closes(isLast: true)
        return made
    }

    /// One more step of it: seen, or gone behind something.
    private func passes(_ point: SIMD2<Double>, _ far: Double, _ cover: Double, _ isGone: Bool, _ made: inout Walk) {
        made.long += far
        if !isGone {
            made.seen += far
            made.right = max(made.right, point.x)
            made.harm += cell(point.x, point.y).map { harm[$0] } ?? 0
        }
        // Over an edge is no harm; along it is.
        made.graze = cover > 0.15 && cover < 0.85 ? made.graze + far : 0
        if made.graze > 14 { made.grazed += far }
        if let wasGone = made.wasGone, wasGone != isGone {
            if isGone, let out = made.cameOut, hypot(point.x - out.x, point.y - out.y) < 60 { made.loops += 1 }
            if cell(point.x, point.y).map({ heads[$0] }) == true { made.heads += 1 }
            if comesOutBelow(point) { made.feet += 1 }
            made.cameOut = isGone ? nil : point
            made.closes(isLast: false)
        }
        if isGone, made.wasGone != true { made.times += 1 }
        made.wasGone = isGone
        made.stretch += far
    }

    /// It comes out from under something that stands there, as no thread does. Leaves hang from above, and it does come out below them.
    private func comesOutBelow(_ point: SIMD2<Double>) -> Bool {
        guard isCovered(point - SIMD2(0, 12)), !isCovered(point + SIMD2(0, 12)) else { return false }
        return !stride(from: point.y - 12, to: 4, by: -12).allSatisfy { covers(SIMD2(point.x, $0)) > 0.4 }
    }

    // MARK: What speaks against it

    func cost(_ way: Way) -> Double { parts(way).reduce(0, +) }

    /// Each reason by itself, in this order.
    static let reasons = ["out", "side", "sharp", "turned", "small", "harm", "seen", "over", "never", "times", "slivers", "loops", "grazes", "feet", "heads",
                          "end", "tangled"]

    func parts(_ way: Way) -> [Double] {
        let made = walk(way), count = Double(max(way.points.count, 1)), long = max(made.long, 1), seen = made.seen / long, hidden = made.long - made.seen
        let most = way.isFree ? 7.4 : 5.2, turns = max(0, made.turned - most) * 0.2 + max(0, 1.5 - made.turned) * 0.35
        // It swings out wide, as in the draft: over two thirds of the page where it ends, and high and low where it goes on.
        let tall = (made.low - made.high) / max(room.foot - room.top, 1), wide = made.right / room.width
        let small = way.isFree ? max(0, 0.72 - wide) * 0.9 + max(0, 0.62 - tall) * 0.6 : max(0, 0.45 - tall) * 1.4
        // Round something it may lie before it, if one sees how it comes round.
        let isSeenRound = way.isRound && way.turn.map { !isCovered(way.points[$0]) } ?? false
        let dear = isLand ? 0.05 : isSeenRound ? 0.35 : way.isFree ? 2.2 * pow(1 - filled, 2) : 0.55
        let over = made.over / long * dear + made.enters / long * (isLand ? 0.05 : 0.4)
        var parts = [made.out / count * 9, made.side * 0.06, made.sharp / count * 2.2, turns, small, made.harm]
        parts += [max(0, 0.62 - seen) * 2.7 + max(0, 0.4 - seen) * 4, over, hasFront ? (isLand ? 0.05 : 0.24) * (1 - min(hidden / 40, 1)) : 0]
        parts += [Double(max(0, made.times - 2)) * 0.14, Double(made.slivers) * 0.20, Double(made.loops) * 0.35]
        parts += [max(0, made.grazed / long - 0.06) * 1.2, Double(made.feet) * (way.isFree ? 0.3 : 0.45), Double(made.heads)]
        parts += [way.isFree ? (1 - made.end.x / max(made.end.y, 1)) * 2 : 0, tangles(way.points) * 0.07]
        return parts
    }

    /// How much it crosses itself or runs close beside itself.
    private func tangles(_ points: [SIMD2<Double>]) -> Double {
        var made = 0.0
        for one in stride(from: 0, to: points.count, by: 3) {
            for other in stride(from: one + 15, to: points.count, by: 3) {
                let way = points[other] - points[one], far = (way * way).sum()
                if far < 30 * 30 { made += 1 - far / 900 }
            }
        }
        return made
    }
}

/// Looks for the best way: many at random, then a few steps around the best of them. The same chance finds the same way.
enum VoyageTries {
    private struct Try {
        var cost: Double
        var numbers: [Double]
    }

    /// `count`: so many numbers from 0 to 1 make a way. `cost`: what speaks against it, told how dear it may be at the most.
    static func best(of count: Int, first: Int, _ chance: inout SilkChance, _ cost: ([Double], Double) -> Double) -> [Double]? {
        var kept: [Try] = []
        for _ in 0..<first {
            let numbers = (0..<count).map { _ in chance.next() }, most = kept.count < 4 ? .infinity : kept[3].cost, made = cost(numbers, most)
            guard made < most else { continue }
            kept.insert(Try(cost: made, numbers: numbers), at: kept.firstIndex { $0.cost > made } ?? kept.count)
            if kept.count > 4 { kept.removeLast() }
        }
        for reach in [0.16, 0.09, 0.05, 0.025] {
            for index in kept.indices {
                for _ in 0..<7 {
                    let numbers = kept[index].numbers.map { min(max($0 + (chance.next() * 2 - 1) * reach, 0), 1) }, made = cost(numbers, kept[index].cost)
                    if made < kept[index].cost { kept[index] = Try(cost: made, numbers: numbers) }
                }
            }
        }
        return kept.min { $0.cost < $1.cost }?.numbers
    }
}

extension VoyageFront {
    /// It is the land itself rather than something on it: from side to side over a good part of the photo, down to near its foot.
    var isLand: Bool {
        if isGround { return true }
        var run = 0, longest = 0
        for row in 0..<rows {
            let here = (0..<columns).count { part[row * columns + $0] > 127 }
            run = Double(here) > 0.78 * Double(columns) ? run + 1 : 0
            if Double(row) > 0.68 * Double(rows) { longest = max(longest, run) }
        }
        return Double(longest) > 0.22 * Double(rows)
    }
}
#endif
