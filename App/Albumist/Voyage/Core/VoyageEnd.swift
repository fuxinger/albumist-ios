#if ALBUMIST_OWNER
import Foundation

/// How the thread ends in the newest photo (A299): it comes in from the older trips at the left and goes far away into the photo, behind whatever stands
/// there; then it comes back over the ground to the person, and here is its one free end. Where there is no ground it hangs in the air in one lazy bow,
/// or goes round what stands there once.
struct VoyageEnd {
    private(set) var points: [SilkPoint] = []
    private(set) var cost = 9.0
    /// What was found, for the workshop's pictures.
    private(set) var isOnGround = false

    private let begin: SIMD2<Double>
    private let from: VoyageSeam
    private let room: VoyageRoom
    private let judge: VoyageJudge
    /// What this trip likes: where its thread ends, and where it turns round.
    private let likes: SIMD2<Double>
    private let swing: Double

    private struct Found {
        var way: VoyageJudge.Way
        var isOnGround: Bool
        var cost: Double
    }

    init(_ view: VoyagePath.View, from: VoyageSeam, _ chance: inout SilkChance, in room: VoyageRoom) {
        (self.from, self.room, judge, begin) = (from, room, VoyageJudge(view, in: room), SIMD2(-VoyageRoom.gap / 2, from.y))
        likes = SIMD2(0.30 + 0.42 * chance.next(), 0.45 + 0.4 * chance.next())
        swing = 1.0 + 0.5 * chance.next()
        var best: Found?
        func takes(_ found: Found?, _ most: Double) -> Double {
            guard let found, found.cost < most else { return .infinity }
            if found.cost < best?.cost ?? .infinity { best = found }
            return found.cost
        }
        let ground = Ground.level(of: view, in: room)
        if let ground { _ = VoyageTries.best(of: 8, first: 520, &chance) { takes(onGround($0, view, ground, most: $1), $1) } }
        // Nothing to lie on, or no good way over it.
        if best?.cost ?? 9 > 0.34 { _ = VoyageTries.best(of: 6, first: 220, &chance) { takes(inAir($0, hasGround: ground != nil, most: $1), $1) } }
        guard let best else { return }
        (cost, isOnGround) = (best.cost, best.isOnGround)
        points = silk(best)
    }

    // MARK: Over the ground

    /// The ground as the photo shows it: it begins at `level` and comes nearer and nearer until `foot`.
    private struct Ground {
        var level: Double
        var foot: Double
        /// So much flatter than it is everything on it looks.
        static let flat = 2.3

        var high: Double { (foot - level) * Self.flat }

        /// From a place on the ground seen from above to the screen.
        func place(_ spot: SIMD2<Double>) -> SIMD2<Double> {
            let share = min(max(spot.y / max(high, 1), -0.1), 1.2)
            return SIMD2(spot.x, level + (foot - level) * (share < 0 ? share * 0.4 : 0.42 * share + 0.58 * share * share))
        }

        /// Where the ground begins; nil: there is none.
        static func level(of view: VoyagePath.View, in room: VoyageRoom) -> Double? {
            if !view.horizon.isEmpty {
                let level = view.horizon.reduce(0, +) / Double(view.horizon.count)
                if level > room.top + 40, level < room.foot - 130 { return level }
                if level >= room.foot - 130 { return nil }
            }
            // Something stands on the ground: there is some.
            guard let front = view.front else { return nil }
            let page = VoyageRoom(width: view.width, height: view.height, top: 0, foot: view.height)
            let low = stride(from: 0.1, through: 0.9, by: 0.05).compactMap { x in
                stride(from: view.height - 6, to: room.top, by: -6).first { front.covers(x * view.width, $0, in: page) > 0.5 }
            }.max()
            guard let low, low < view.height * 0.97, low > view.height * 0.5 else { return nil }
            return min(low - 130, view.height * 0.47)
        }
    }

    /// `numbers`: where it turns round and how far below the horizon, where it ends and how low, how far and how often it swings, where in its swing it
    /// begins, and how high it was thrown.
    private func onGround(_ numbers: [Double], _ view: VoyagePath.View, _ level: Double, most: Double) -> Found? {
        let across = 0.20 + 0.68 * numbers[0], end = 0.26 + 0.50 * numbers[2], low = 1 - 0.14 * numbers[3], swing = 0.85 + 0.8 * numbers[4]
        let halves = 1.2 + 1.4 * numbers[5], lift = -0.20 + 0.27 * numbers[7]
        let here = view.horizon.isEmpty ? level : view.horizon[min(Int(across * Double(view.horizon.count)), view.horizon.count - 1)]
        let tip = SIMD2(across * room.width, min(max(here, level - 30), level + 30) + 2 + 26 * numbers[1]), isHidden = judge.isCovered(tip)
        let ground = Ground(level: tip.y, foot: room.top + (room.foot - room.top) * low)
        var dear = abs(swing - self.swing) * 0.1 + abs(halves - 1.9) * 0.06 + abs(end - likes.x) * 0.2 + (1 - low) * 0.6 + numbers[1] * 0.03
        dear += (isHidden ? 0 : 0.06) + abs(across - likes.y) * 0.12 + abs(lift + 0.06) * 0.3
        guard dear < most, ground.foot - ground.level > 90 else { return nil }
        let river = VoyageRiver(swing: swing, begins: 2 * numbers[6] - 0.5, halves: halves, nears: 0.8)
        let near = river.points(from: SIMD2(tip.x, 0), to: SIMD2(end * room.width, ground.high), count: 40).map(ground.place)
        let far = thrown(to: near, lift: lift * (room.foot - room.top))
        var way = VoyageJudge.Way(points: far + near.dropFirst(), isFree: true, turn: far.count), last = far.count
        // Out of sight where it turns, it comes out at the side of what stands there, not through it.
        if isHidden, !judge.isLand {
            while last < way.points.count, judge.isCovered(way.points[last]) { last += 1 }
        }
        way.behind = judge.behind(way.points, until: last)
        return Found(way: way, isOnGround: true, cost: dear + judge.cost(way))
    }

    /// From the page's side to where the ground begins: in a wide bow, and round into the way back.
    private func thrown(to near: [SIMD2<Double>], lift: Double) -> [SIMD2<Double>] {
        let tip = near[0], on = near[2] - tip, back = on / max((on * on).sum().squareRoot(), 1e-6), far = tip - begin, wide = (far * far).sum().squareRoot()
        let one = begin + SIMD2(cos(from.lean), sin(from.lean)) * wide * 0.42 + SIMD2(0, lift * 0.6)
        let two = tip - back * min(wide * 0.45, 110) + SIMD2(0, lift)
        return (0...34).map { index in
            let share = Double(index) / 34, left = 1 - share
            return begin * (left * left * left) + one * (3 * left * left * share) + two * (3 * left * share * share) + tip * (share * share * share)
        }
    }

    // MARK: In the air

    /// `numbers`: where it ends and how low, how far it swings, how much nearer it comes, which of the ways there are, and whether it goes behind what
    /// stands there, round it, or before it.
    private func inAir(_ numbers: [Double], hasGround: Bool, most: Double) -> Found? {
        let end = 0.30 + 0.42 * numbers[0], low = 0.5 + 0.5 * numbers[1], swing = 0.9 + 0.55 * numbers[2]
        let place = SIMD2(end * room.width, room.top + (room.foot - room.top) * low)
        let rivers = VoyageRiver.leading(.init(from: begin, leaves: from.lean, to: place), swing: swing, nears: 1.8 * numbers[3], halves: 1.6...3)
        guard !rivers.isEmpty else { return nil }
        let river = rivers[min(Int(numbers[4] * Double(rivers.count)), rivers.count - 1)]
        var dear = abs(swing - 1.15) * 0.1 + abs(river.halves - 2.1) * 0.05 + abs(end - likes.x) * 0.2 + (1 - low) * 0.34 + (hasGround ? 0.08 : 0)
        guard dear < most else { return nil }
        var way = VoyageJudge.Way(points: river.points(from: begin, to: place, count: 72), isFree: true)
        if judge.hasFront {
            way.behind = judge.behind(way.points, until: way.points.count)
            if numbers[5] > 0.4 {
                // Where it is furthest to the right it turns back.
                guard let turn = way.points.indices.max(by: { way.points[$0].x < way.points[$1].x }), turn > 18, turn < 62 else { return nil }
                (way.behind, way.turn, way.isRound) = (judge.behind(way.points, until: turn), turn, true)
            }
            if numbers[5] > 0.85 {
                dear += 0.16
                (way.behind, way.turn, way.isRound) = (0..<0, nil, false)
            }
        }
        return Found(way: way, isOnGround: false, cost: dear + judge.cost(way))
    }

    // MARK: The silk

    /// Dense, round, and as wide as it is near: fine far away, thick close by.
    private func silk(_ found: Found) -> [SilkPoint] {
        let way = found.way, last = Double(way.points.count - 1), turn = Double(way.turn ?? 0) / last
        let knots = way.points.enumerated().map { index, spot -> SilkPoint in
            let share = Double(index) / last, width: Double
            if !found.isOnGround {
                width = (from.width + (5.0 - from.width) * share) * (1 - 0.35 * pow(sin(.pi * share), 2))
            } else if share < turn {
                let gone = share / turn
                width = from.width + (1.3 - from.width) * gone * gone * (3 - 2 * gone)
            } else {
                width = 1.3 + 4.1 * pow((share - turn) / max(1 - turn, 1e-6), 1.1)
            }
            return SilkPoint(x: spot.x, y: spot.y, width: width, hidden: way.behind.contains(index) ? 1 : 0)
        }
        return SilkWay(points: Self.rounder(SilkWay(through: knots).points)).tapered(over: 30).points
    }

    /// Every bend a little rounder.
    private static func rounder(_ points: [SilkPoint]) -> [SilkPoint] {
        guard points.count > 20 else { return points }
        var made = points
        for index in points.indices.dropFirst().dropLast() {
            let reach = min(14, index, points.count - 1 - index)
            var x = 0.0, y = 0.0, all = 0.0
            for off in -reach...reach {
                let weight = exp(-pow(Double(off) / 6, 2))
                (x, y, all) = (x + points[index + off].x * weight, y + points[index + off].y * weight, all + weight)
            }
            (made[index].x, made[index].y) = (x / all, y / all)
        }
        return made
    }
}
#endif
