#if ALBUMIST_OWNER
import Foundation

/// What the thread must not lie on: people. In points of the page.
struct VoyageBox: Hashable, Sendable {
    var left: Double
    var top: Double
    var right: Double
    var foot: Double

    init(left: Double, top: Double, right: Double, foot: Double) { (self.left, self.top, self.right, self.foot) = (left, top, right, foot) }

    /// A face with its hair and chin, and the body under it: about three faces wide and seven high.
    static func person(face x: Double, _ y: Double, width: Double, height: Double) -> (head: VoyageBox, body: VoyageBox) {
        let head = VoyageBox(left: x - width * 0.25, top: y - height * 0.45, right: x + width * 1.25, foot: y + height * 1.2)
        return (head, VoyageBox(left: x - width * 0.9, top: y + height, right: x + width * 1.9, foot: y + height * 7))
    }

    /// Someone seen from behind or far away: no face is known, only where the whole person stands.
    static func person(whole box: VoyageBox) -> (head: VoyageBox, body: VoyageBox) {
        let neck = box.top + min((box.foot - box.top) * 0.2, (box.right - box.left) * 0.8)
        return (VoyageBox(left: box.left, top: box.top, right: box.right, foot: neck), VoyageBox(left: box.left, top: neck, right: box.right, foot: box.foot))
    }

    func holds(_ x: Double, _ y: Double, air: Double) -> Bool { x > left - air && x < right + air && y > top - air && y < foot + air }
}

/// How the thread lies in one photo: which way, how high, and where it is hidden because no way leads past a person.
struct VoyageRest: Hashable, Sendable {
    /// In points of the page, the first at its left edge.
    let knots: [SilkPoint]
    /// The thread ends here.
    let isFree: Bool
    /// How much of the thread is seen at each of its points; nil: all of it. Where no way leads past a person it goes behind them.
    let seen: [Double]?
    /// Something stands in front of it in the photo (`VoyageFront`).
    let isBehind: Bool
    /// Which way round it lies, up for down.
    let isTurned: Bool
    /// The curl at its end; nil: the thread goes on.
    private let bend: Bend?

    private struct Bend: Hashable, Sendable {
        var curl: VoyageLay.Curl
        var isTurned: Bool
        /// How large it is drawn, in points.
        var size: SIMD2<Double>
    }

    /// The height at which the thread goes from the photo of trip `older` into the one after it, in points: always the same for the same trip, and
    /// a little another one for each.
    static func seam(after older: UInt64, in room: VoyageRoom) -> Double {
        var chance = SilkChance(UInt32(truncatingIfNeeded: older ^ older >> 32) | 1)
        _ = chance.next()
        return room.top + (room.foot - room.top) * (0.50 + 0.16 * chance.next())
    }

    /// One way through the photo and what speaks against it.
    private struct Try {
        var cost: Double
        var knots: [SilkPoint]
        var way: Int
        var isTurned: Bool
    }

    /// - Parameters:
    ///   - from: the height at the page's left edge, `until`: at its right edge; nil: the thread ends in this photo.
    ///   - people: heads and bodies in the photo.
    ///   - front: what stands in front in it; the thread goes behind that. nil: nothing is known of it.
    ///   - ground: where the photo melts into the dark, in points; nil: it fills the screen. The thread lies in the photo, not under it.
    ///   - turned: which way round it should rather lie, for it comes from a photo where it lay so; nil: it does not matter.
    init(from: Double, until: Double?, trip: UInt64, people: [(head: VoyageBox, body: VoyageBox)], front: VoyageFront? = nil, ground: Double? = nil,
         turned: Bool? = nil, in room: VoyageRoom) {
        isFree = until == nil
        let asked = Asked(from: from, until: until, trip: trip, people: people, ground: ground, turned: turned, room: room)
        var found = Self.found(asked, front), behind = front
        // Under a wide sky too little of it might be seen: then it lies on the photo as without.
        if front?.isGround == true, found.cost > 0.9 { (found, behind) = (Self.found(asked, nil), nil) }
        (knots, isBehind, isTurned) = (found.knots, behind != nil, found.isTurned)
        let size = SIMD2(room.width, Self.tall(in: room))
        bend = until == nil ? Bend(curl: (VoyageLay.curls + VoyageLay.tight)[found.way], isTurned: found.isTurned, size: size) : nil
        let whole = SilkWay(through: found.knots, pieces: Array(repeating: VoyageThread.pieces, count: found.knots.count - 1))
        let bare = Self.parted(people, behind, in: room).bare
        seen = Self.hits(whole.points, bare) < 1 ? nil : Self.behind(bare, whole)
    }

    private struct Asked {
        var from: Double
        var until: Double?
        var trip: UInt64
        var people: [(head: VoyageBox, body: VoyageBox)]
        var ground: Double?
        var turned: Bool?
        var room: VoyageRoom
    }

    /// Who stands in front, large, hides the thread; of the others it keeps clear.
    private static func parted(_ people: [(head: VoyageBox, body: VoyageBox)], _ front: VoyageFront?, in room: VoyageRoom)
        -> (hiding: [(head: VoyageBox, body: VoyageBox)], bare: [(head: VoyageBox, body: VoyageBox)]) {
        func hides(_ person: (head: VoyageBox, body: VoyageBox)) -> Bool {
            let head = person.head, middle = front?.covers((head.left + head.right) / 2, (head.top + head.foot) / 2, in: room) ?? 0
            return middle > 0.5 && person.body.foot - head.top > large
        }
        return (people.filter(hides), people.filter { !hides($0) })
    }

    /// The first way that suits, or the best of all.
    private static func found(_ asked: Asked, _ front: VoyageFront?) -> Try {
        let room = asked.room, isFree = asked.until == nil, people = asked.people
        let ways = isFree ? VoyageLay.ending : VoyageLay.passing, usual = isFree ? VoyageLay.curls.count : ways.count
        var chance = SilkChance(UInt32(truncatingIfNeeded: asked.trip ^ asked.trip >> 32) | 1)
        _ = chance.next()
        let first = Int(chance.next() * Double(usual)) % usual, (hiding, bare) = parted(people, front, in: room)
        func placed(_ way: VoyageLay, _ lift: Double) -> [SilkPoint] { Self.placed(way, from: asked.from, until: asked.until, lift: lift, in: room) }
        // Nothing to look out for: the trip's own way.
        guard !people.isEmpty || front != nil || asked.ground ?? room.foot < room.foot else {
            let isTurned = asked.turned ?? false
            return Try(cost: 0, knots: placed(isTurned ? ways[first].turned : ways[first], 0), way: first, isTurned: isTurned)
        }
        var best: Try?
        for turn in ways.indices {
            // First the usual ones, from the trip's own on, then those for little room.
            let number = turn < usual ? (first + turn) % usual : turn
            for (row, way) in [ways[number], ways[number].turned].enumerated() {
                for lift in lifts {
                    // A little dearer the further it is from the way it would take: the first one that suits wins.
                    var cost = Double(turn) * 0.01 + (turn < usual ? 0 : 0.05) + Double(row) * 0.015 + abs(lift) * 0.02
                    if let turned = asked.turned, turned != (row == 1) { cost += 0.25 }
                    guard cost < best?.cost ?? .infinity else { continue }
                    let knots = placed(way, lift), points = steps(along: knots)
                    cost += hits(points, bare) + lassos(points, people)
                    if let front {
                        cost += front.passing(points, free: isFree ? freeEnd : 0, in: room).cost + behindHeads(points, hiding, front, in: room)
                    }
                    if let ground = asked.ground { cost += Double(points.count { $0.y > ground }) / Double(points.count) * 2.2 }
                    if cost < best?.cost ?? .infinity { best = Try(cost: cost, knots: knots, way: number, isTurned: row == 1) }
                }
            }
        }
        return best ?? Try(cost: 0, knots: placed(ways[first], 0), way: first, isTurned: false)
    }

    /// So far up or down a way is tried, in shares of the room.
    private static let lifts = [0, -0.12, 0.12, -0.24, 0.22, -0.36, -0.46]
    /// From this height on a person hides the thread, in points; it keeps clear of smaller ones.
    private static let large = 170.0
    /// So much of the free end has to be seen, in points.
    private static let freeEnd = 90.0

    /// Behind a head the thread looks as if it went through the ears, and it never comes out of one: only where nothing else is left.
    private static func behindHeads(_ points: [SilkPoint], _ people: [(head: VoyageBox, body: VoyageBox)], _ front: VoyageFront,
                                    in room: VoyageRoom) -> Double {
        guard !people.isEmpty else { return 0 }
        var cost = 0.0, wasHidden: Bool?
        for point in points {
            let isHidden = front.covers(point.x, point.y, in: room) > 0.5, isHead = people.contains { $0.head.holds(point.x, point.y, air: 14) }
            if isHead { cost += wasHidden.map { $0 != isHidden } ?? false ? 1.6 : 0.06 }
            wasHidden = isHidden
        }
        return cost
    }

    /// Points close enough to each other for judging a way, straight from knot to knot.
    private static func steps(along knots: [SilkPoint]) -> [SilkPoint] {
        var made: [SilkPoint] = []
        made.reserveCapacity(knots.count * 5)
        for (one, next) in zip(knots, knots.dropFirst()) {
            for step in 0..<5 {
                let share = Double(step) / 5
                made.append(SilkPoint(x: one.x + (next.x - one.x) * share, y: one.y + (next.y - one.y) * share))
            }
        }
        return made + knots.suffix(1)
    }

    /// Its curl never lies around a head like a sling.
    private static func lassos(_ points: [SilkPoint], _ people: [(head: VoyageBox, body: VoyageBox)]) -> Double {
        people.reduce(0) { sum, person in
            let x = (person.head.left + person.head.right) / 2, y = (person.head.top + person.head.foot) / 2
            var turned = 0.0
            for (one, next) in zip(points, points.dropFirst()) {
                let from = SIMD2(one.x - x, one.y - y), to = SIMD2(next.x - x, next.y - y)
                turned += atan2(from.x * to.y - from.y * to.x, from.x * to.x + from.y * to.y)
            }
            return sum + (abs(turned) > 3.6 ? 1.2 : 0)
        }
    }

    /// The curl opens while the page is pulled up, until its end hangs down (`share`, 0 to 1): the thread goes on from there (`VoyageFall`).
    func loosened(_ share: Double) -> [SilkPoint] {
        guard let bend, share > 0 else { return knots }
        let lies = bend.curl.lay.ways, open = bend.curl.loosened(min(share, 1), isTurned: bend.isTurned).lay.ways, side = bend.isTurned ? -1.0 : 1
        return knots.indices.map { index in
            var made = knots[index]
            made.x += (open[index].x - lies[index].x) * bend.size.x
            made.y += (open[index].y - lies[index].y) * bend.size.y * side
            return made
        }
    }

    /// Nothing of the thread on a person, and a soft end on both sides.
    private static func behind(_ people: [(head: VoyageBox, body: VoyageBox)], _ way: SilkWay) -> [Double] {
        let covered = way.points.map { point in
            people.contains { $0.head.holds(point.x, point.y, air: 6) || $0.body.holds(point.x, point.y, air: 0) }
        }
        let soft = 12
        return covered.indices.map { index in
            let near = (max(0, index - soft)...min(covered.count - 1, index + soft)).filter { covered[$0] }.map { abs($0 - index) }.min()
            return near.map { Double($0) / Double(soft + 1) } ?? 1
        }
    }

    /// Of a low screen less: the way stays as it is drawn, only flatter.
    private static func tall(in room: VoyageRoom) -> Double { min(room.width, (room.foot - room.top) * 0.86) }

    private static func placed(_ way: VoyageLay, from: Double, until: Double?, lift: Double, in room: VoyageRoom) -> [SilkPoint] {
        let high = room.foot - room.top, tall = tall(in: room)
        let ends = until == nil, last = Double(way.ways.count - 1)
        var made = way.ways.enumerated().map { index, knot in
            let share = Double(index) / last, base = until.map { from + ($0 - from) * share * share * (3 - 2 * share) } ?? from
            return SilkPoint(x: knot.x * room.width, y: base + knot.y * tall, width: knot.width)
        }
        // As a whole up or down, never cut off at the room's edge; at the page's edges it stays where it is.
        func moves(by way: Double) {
            for index in made.indices {
                let share = Double(index) / last, ease = min(1, share * 2.2), weight = ends ? ease * ease * (3 - 2 * ease) : pow(sin(.pi * share), 2)
                made[index].y += way * weight
            }
        }
        if lift != 0 { moves(by: lift * high) }
        for _ in 0..<3 {
            let lowest = made.map(\.y).max() ?? 0, highest = made.map(\.y).min() ?? 0
            if lowest > room.foot { moves(by: room.foot - lowest) }
            if highest < room.top { moves(by: room.top - highest) }
        }
        for index in made.indices { made[index].y = min(max(made[index].y, room.top - 6), room.foot + 6) }
        return made
    }

    /// 100 for each point on a head, 1 for each on a body.
    private static func hits(_ points: [SilkPoint], _ people: [(head: VoyageBox, body: VoyageBox)]) -> Double {
        guard !people.isEmpty else { return 0 }
        return points.reduce(0) { sum, point in
            sum + people.reduce(0) { most, person in
                max(most, person.head.holds(point.x, point.y, air: 10) ? 100 : person.body.holds(point.x, point.y, air: 4) ? 1 : 0)
            }
        }
    }
}
#endif
