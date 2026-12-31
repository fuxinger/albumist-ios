#if ALBUMIST_OWNER
import Foundation

/// The room a photo's page has on the screen, in points: the whole screen, and between which heights the thread may lie, under the round buttons
/// and over the place's name.
struct VoyageRoom: Hashable, Sendable {
    /// The black between two photos while they pass.
    static let gap = 12.0

    var width: Double
    var height: Double
    var top: Double
    var foot: Double

    /// From one photo to the next.
    var step: Double { width + Self.gap }
    var isSound: Bool { [width, height, top, foot].allSatisfy(\.isFinite) && width > 0 && height > 0 && top >= 0 && foot > top + 40 && foot <= height }
}

/// How the thread lies in one photo while nothing moves (A299): it comes from the older trip on the left and goes on to the newer one on the
/// right; in the newest it has its one free end. In shares of the page's width, from the edge it comes in at. At the edges it runs level, so it
/// goes from photo to photo without a corner.
struct VoyageLay: Hashable, Sendable {
    struct Knot: Hashable, Sendable {
        var x: Double
        var y: Double
        var width: Double
    }

    /// So many knots has every way, so its fibres stay the same whatever photo it lies in.
    static let knots = 21
    /// How wide it is at the page's edges, where the next photo's thread goes on.
    static let edge = 3.6

    let ways: [Knot]

    /// Ways through a photo.
    static let passing: [VoyageLay] = [
        // As in the lake of the draft: it sinks and rises again.
        through { 0.36 * pow(sin(.pi * pow($0, 1.15)), 2) } width: { 4.0 + 1.0 * sin(2 * .pi * ($0 - 0.42)) },
        // A lazy wave.
        through { -0.27 * sin(2 * .pi * $0) * sin(.pi * $0) } width: { 3.6 - 0.8 * sin(.pi * $0) },
        // As in the northern lights: down first, then a long rise.
        through { 0.30 * sin(2 * .pi * pow($0, 1.12)) * sin(.pi * $0) - 0.05 * pow(sin(.pi * $0), 2) } width: { 3.6 + 1.0 * $0 * sin(.pi * $0) },
        // A shallow arch.
        through { -0.24 * pow(sin(.pi * pow($0, 0.86)), 2) } width: { 3.6 - 0.7 * sin(.pi * $0) }
    ]

    /// Ways into the newest photo, where the thread ends: over to the right, then it curls.
    static let curls = [Curl(long: 1.60, wave: 0.55, turns: 4.30, from: 0.38), Curl(long: 1.48, wave: 0.50, turns: 3.90, from: 0.40),
                        Curl(long: 1.72, wave: 0.60, turns: 4.70, from: 0.40)]
    /// Smaller ones, for a photo where only little room is left beside what stands in front.
    static let tight = [Curl(long: 1.30, wave: 0.62, turns: 5.10, from: 0.52), Curl(long: 1.02, wave: 0.70, turns: 5.00, from: 0.40),
                        Curl(long: 1.44, wave: 0.70, turns: 5.30, from: 0.60)]
    static let ending = (curls + tight).map(\.lay)

    /// The other way round, up for down.
    var turned: VoyageLay { VoyageLay(ways: ways.map { Knot(x: $0.x, y: -$0.y, width: $0.width) }) }

    private static func through(_ height: (Double) -> Double, width: (Double) -> Double) -> VoyageLay {
        VoyageLay(ways: (0..<knots).map { index in
            let share = Double(index) / Double(knots - 1), inside = min(1, 4 * min(share, 1 - share))
            return Knot(x: share, y: height(share), width: edge + (width(share) - edge) * inside)
        })
    }

    /// A curve that bends more and more, as silk does that lies down.
    struct Curl: Hashable, Sendable {
        /// In page widths.
        var long: Double
        var wave: Double
        /// How far it has turned at its end, in radians.
        var turns: Double
        /// Where along it the curl begins.
        var from: Double

        /// The page is pulled up (`share`, 0 to 1): the curl opens until its end hangs down. `isTurned`: it lies the other way round.
        func loosened(_ share: Double, isTurned: Bool) -> Curl {
            var open = self
            open.long += (1.02 - long) * share
            open.turns += ((isTurned ? -1.7 : 1.7) - turns) * share
            return open
        }

        var lay: VoyageLay {
            let fine = 20, count = (VoyageLay.knots - 1) * fine
            var ways = [Knot(x: 0, y: 0, width: edge)], x = 0.0, y = 0.0
            for index in 0..<count {
                let share = (Double(index) + 0.5) / Double(count), curl = max(0, (share - from) / (1 - from))
                let heading = -wave * sin(.pi * min(1, share / (from + 0.1))) * (share < from + 0.1 ? 1 : 0) + turns * pow(curl, 1.25)
                x += cos(heading) * long / Double(count)
                y += sin(heading) * long / Double(count)
                if (index + 1) % fine == 0 { ways.append(Knot(x: x, y: y, width: edge + 1.2 * sin(.pi * min(1, share * 0.62)) * min(1, share * 3))) }
            }
            return VoyageLay(ways: ways)
        }
    }
}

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
    init(from: Double, until: Double?, trip: UInt64, people: [(head: VoyageBox, body: VoyageBox)], front: VoyageFront? = nil, ground: Double? = nil,
         in room: VoyageRoom) {
        isFree = until == nil
        let asked = Asked(from: from, until: until, trip: trip, people: people, ground: ground, room: room)
        var found = Self.found(asked, front), behind = front
        // Under a wide sky too little of it might be seen: then it lies on the photo as without.
        if front?.isGround == true, found.cost > 0.9 { (found, behind) = (Self.found(asked, nil), nil) }
        (knots, isBehind) = (found.knots, behind != nil)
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
            return Try(cost: 0, knots: placed(ways[first], 0), way: first, isTurned: false)
        }
        var best: Try?
        for turn in ways.indices {
            // First the usual ones, from the trip's own on, then those for little room.
            let number = turn < usual ? (first + turn) % usual : turn
            for (row, way) in [ways[number], ways[number].turned].enumerated() {
                for lift in lifts {
                    // A little dearer the further it is from the way it would take: the first one that suits wins.
                    var cost = Double(turn) * 0.01 + (turn < usual ? 0 : 0.05) + Double(row) * 0.015 + abs(lift) * 0.02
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

/// How the thread answers the finger: it tightens between two photos, runs through the fingers, swings a little when it is let go and comes to rest.
struct VoyageSway: Hashable, Sendable {
    /// How tight it is: 0 as it lies in the photo, 1 straight.
    private(set) var pull = 0.0
    private var pullSpeed = 0.0
    /// How far it lags behind the photos, in points.
    private(set) var lag = 0.0
    private var lagSpeed = 0.0
    /// The finger on the screen, and how firmly it holds the thread.
    private(set) var finger = SIMD2<Double>(0, 0)
    private(set) var hold = 0.0
    private var holdSpeed = 0.0

    var rests: Bool {
        abs(pull) < 0.002 && abs(pullSpeed) < 0.02 && abs(lag) < 0.05 && abs(lagSpeed) < 0.5 && abs(hold) < 0.002 && abs(holdSpeed) < 0.02
    }

    /// Goes on by `seconds`. `place`: which photo is seen, 3.5 is halfway between two; `speed`: photos a second.
    mutating func goesOn(by seconds: Double, place: Double, speed: Double, touch: SIMD2<Double>?) {
        let between = abs(place - place.rounded()), tight = sin(.pi * min(1, between * 1.6) / 2) * 0.62
        if let touch { finger = hold < 0.02 ? touch : finger + (touch - finger) * min(1, seconds * 22) }
        // In small steps of their own length: the same swing on every screen.
        var left = min(max(seconds, 0), 0.1)
        while left > 0 {
            let step = min(left, 1.0 / 240)
            left -= step
            Spring(stiff: 95, damped: 7.4).moves(&pull, &pullSpeed, to: tight, step)
            Spring(stiff: 120, damped: 11).moves(&lag, &lagSpeed, to: min(max(-speed * 7, -16), 16), step)
            Spring(stiff: 130, damped: 20).moves(&hold, &holdSpeed, to: touch == nil ? 0 : 1, step)
        }
    }

    mutating func rest() { self = VoyageSway() }

    private struct Spring {
        var stiff: Double
        var damped: Double

        func moves(_ value: inout Double, _ speed: inout Double, to aim: Double, _ step: Double) {
            speed += ((aim - value) * stiff - speed * damped) * step
            value += speed * step
        }
    }
}

/// The one thread through all photos, as much of it as is seen: a piece for each page.
struct VoyageThread: Hashable, Sendable {
    /// So many points lie between two knots, and between two pages.
    static let pieces = 16
    static let gapPieces = 8
    static var points: Int { (VoyageLay.knots - 1) * pieces + gapPieces + 1 }
    static var freePoints: Int { (VoyageLay.knots - 1) * pieces + 1 }
    static let spin = SilkYarn.Spin(width: 4.8)
    /// What a page takes of the thread, in half widths: its fibres go on where those of the page before it end.
    static var length: Double { Double(points - 1) * nominalStep / (nominalWidth / 2) }
    static var freeLength: Double { Double(freePoints - 1) * nominalStep / (nominalWidth / 2) }
    static let nominalWidth = 3.8
    static let nominalStep = 1.6

    /// From one page's sheen to the next one's.
    static let shimmer = 607.0

    struct Page: Hashable, Sendable {
        /// Which photo, the oldest trip's is 0.
        var number: Int
        var rest: VoyageRest
    }

    struct Piece: Hashable, Sendable {
        var number: Int
        var way: SilkWay
    }

    /// The fibres of page `number`: they hang on the page alone, not on the way the thread takes in its photo.
    static func yarn(for number: Int, isFree: Bool) -> SilkYarn {
        let count = isFree ? freePoints : points
        let way = SilkWay(points: (0..<count).map { SilkPoint(x: Double($0) * nominalStep, y: 0, width: nominalWidth) })
        return SilkYarn(along: way, spin: spin, from: Double(number) * length)
    }

    /// The thread on the screen: `pages` next to each other from the oldest on, `place` is in the middle of the screen. `rise`: the page is pulled up.
    static func pieces(of pages: [Page], at place: Double, _ sway: VoyageSway, _ rise: VoyageRise? = nil, in room: VoyageRoom) -> [Piece] {
        guard !pages.isEmpty else { return [] }
        let up = rise?.photoUp ?? 0, loose = VoyageFall.loose(rise?.share ?? 0)
        var knots: [SilkPoint] = [], counts: [Int] = []
        for (index, page) in pages.enumerated() {
            let left = (Double(page.number) - place) * room.step, rest = page.rest.loosened(loose), last = rest.count - 1
            if index > 0 { counts.append(gapPieces) }
            counts += Array(repeating: Self.pieces, count: last)
            let end = page.rest.isFree ? SIMD2(room.width * 0.66, rest[0].y + (room.foot - room.top) * 0.10) : SIMD2(rest[last].x, rest[last].y)
            for (number, knot) in rest.enumerated() {
                let share = Double(number) / Double(last), inside = page.rest.isFree ? share : sin(.pi * share)
                let taut = SIMD2(rest[0].x + (end.x - rest[0].x) * share, rest[0].y + (end.y - rest[0].y) * share)
                var place = SIMD2(knot.x, knot.y) + (taut - SIMD2(knot.x, knot.y)) * sway.pull
                place += SIMD2(left + sway.lag * inside, -up)
                // Through the fingers: the thread close to it comes over, a little.
                let away = place - sway.finger, near = exp(-(away.x * away.x) / 9_800) * exp(-(away.y * away.y) / 48_000)
                place.y -= away.y * near * 0.5 * sway.hold
                var moved = knot
                (moved.x, moved.y) = (place.x, place.y)
                knots.append(moved)
            }
        }
        if let last = pages.last, !last.rest.isFree, var next = knots.last {
            // It goes on out of the screen.
            next.x += VoyageRoom.gap
            knots.append(next)
            counts.append(gapPieces)
        }
        let whole = SilkWay(through: knots, pieces: counts).points
        var from = 0
        return pages.map { page in
            let count = page.rest.isFree ? freePoints : points
            defer { from += count - 1 }
            var made = Array(whole[from..<(from + count)])
            if page.rest.isBehind { for index in made.indices { made[index].hidden = 1 } }
            if let seen = page.rest.seen { for index in seen.indices where index < made.count { made[index].alpha *= seen[index] } }
            var way = SilkWay(points: made)
            if page.rest.isFree { way = way.tapered(over: 34, after: rise.map { VoyageFall.grown($0.share) * 400 } ?? 0) }
            return Piece(number: page.number, way: way.shimmering(from: Double(page.number) * shimmer))
        }
    }
}
#endif
