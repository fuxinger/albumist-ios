#if ALBUMIST_OWNER
import Foundation

/// How the thread runs through a photo of the first opening (A299, the draft's sixth law: always another way): like a path through a landscape.
/// Far away it comes out from behind something or from the horizon, fine as a hair, swings from side to side, wider and thicker the nearer it
/// comes, and leaves the photo beside the words. Every photo lays its own way: where it comes from, how often it turns and how far it swings.
struct VoyagePath: Hashable, Sendable {
    struct Person: Hashable, Sendable {
        var head: VoyageBox
        var body: VoyageBox
    }

    /// What is known of a photo, in points of its place on the stage.
    struct View: Hashable, Sendable {
        var width: Double
        var height: Double
        var people: [Person] = []
        var front: VoyageFront?
        /// Where the ground or the water ends and the far side begins, at equal distances from left to right; empty: nothing of the kind was found.
        var horizon: [Double] = []
        /// How far down there is only sky, at equal distances from left to right; empty: nobody has looked.
        var sky: [Double] = []
        /// Half the width of the words under it: the thread goes round them.
        var words = 150.0

        /// Left for right.
        var mirrored: View {
            func turned(_ box: VoyageBox) -> VoyageBox { VoyageBox(left: width - box.right, top: box.top, right: width - box.left, foot: box.foot) }
            return View(width: width, height: height, people: people.map { Person(head: turned($0.head), body: turned($0.body)) }, front: front?.turned,
                        horizon: horizon.reversed(), sky: sky.reversed(), words: words)
        }

        /// How far out the thread has to go beside the words, in points: clear of them, and never over the edge.
        var side: Double { min(max(width / 2 + words + 34, 0.85 * width), 0.962 * width) }

        /// The far side at a place, as the whole line has it.
        func level(at x: Double) -> Double? { Self.near(x / max(width, 1), in: horizon).map { $0.x + ($0.y - $0.x) * $0.z } }
        /// Where the sky ends at a place: right beside a tower it goes on down to the ground. Found in parts of the photo's width, the tower fills
        /// some of them only in part: the lowest end of a part and the two beside it holds.
        func sky(at x: Double) -> Double? {
            guard !sky.isEmpty else { return nil }
            let part = min(max(Int(x / max(width, 1) * Double(sky.count)), 0), sky.count - 1)
            return sky[max(part - 1, 0)...min(part + 1, sky.count - 1)].max()
        }

        /// The line's heights on the left and on the right of a place, and how far on from the one to the other that lies.
        private static func near(_ place: Double, in line: [Double]) -> SIMD3<Double>? {
            guard line.count > 1 else { return line.first.map { SIMD3($0, $0, 0) } }
            let along = min(max(place, 0), 1) * Double(line.count - 1), index = min(Int(along), line.count - 2)
            return SIMD3(line[index], line[index + 1], along - Double(index))
        }

        fileprivate var room: VoyageRoom { VoyageRoom(width: width, height: height, top: 0, foot: height) }
    }

    /// From the near end at the photo's side to the far one.
    let points: [SilkPoint]
    /// What speaks against it.
    let cost: Double
    /// Its far end lies behind something; else it is lost in the distance.
    let isHiddenFar: Bool

    /// One way, as its few numbers.
    fileprivate struct Shape: Hashable {
        var exit: SIMD2<Double>
        var tip: SIMD2<Double>
        /// How often it swings from one side to the other, how far, and how flat it lies between the turns.
        var bends: Double
        var wide: Double
        var flat: Double
        /// How much smaller the swings are far away: 1 as on the ground, less: they stay wide, as if one stood high above it.
        var far: Double
        /// How far it is already on its way to the other side where it comes into the photo, in half swings: 0 runs straight up.
        var lead: Double
        /// How thick it is where it leaves the photo.
        var near: Double

        static let hair = 0.7

        /// `share`: 0 at the photo's side, 1 far away. As on the ground: where it turns it goes away from the viewer, and in between it lies across,
        /// nearly flat; and equal steps away come closer and closer to the horizon, so the swings and the thread grow smaller.
        func point(_ share: Double) -> SilkPoint {
            func gone(_ phase: Double) -> Double { phase + flat / 2 * sin(2 * phase) }
            let begins = .pi * lead, ends = .pi * (lead + bends), phase = begins + (ends - begins) * share
            let way = (gone(phase) - gone(begins)) / (gone(ends) - gone(begins)), steps = 1.1 + 0.9 * bends, last = 1 / (1 + steps)
            let depth = max((1 / (1 + steps * way) - last) / (1 - last), 0), swing = wide * pow(depth, far), from = exit.x - wide * cos(begins)
            return SilkPoint(x: from + (tip.x - from) * (1 - pow(depth, 0.6)) + swing * cos(phase), y: tip.y + (exit.y - tip.y) * depth,
                             width: Self.hair + (near - Self.hair) * depth)
        }

        func points(_ count: Int) -> [SilkPoint] { (0..<count).map { point(Double($0) / Double(count - 1)) } }
    }

    /// The best way through a photo whose thread leaves at the right.
    /// - Parameters:
    ///   - other: another photo of the same place, which the same bow has to suit.
    ///   - turn: which photo of the opening it is, so that no way looks like the last.
    init(through view: View, also other: View? = nil, turn: Int, near: Double = 5.2) {
        let photo = Stands(view), others = other.map { Stands($0).bare } ?? []
        // The one it takes if none is good: up to the middle of the photo.
        let plain = Shape(exit: SIMD2(view.side, 0.965 * view.height), tip: SIMD2(0.5 * view.width, 0.5 * view.height), bends: 1.5,
                          wide: 0.3 * view.width, flat: 0.7, far: 0.5, lead: 0, near: near)
        var best = Found(shape: plain, cost: .infinity, isHidden: false)
        for tip in photo.lies ? Self.ridge(in: view) : Self.tips(in: view) {
            for number in Self.bends.indices {
                // The one whose turn it is first, and the others a little dearer.
                let all = Self.bends[(turn + number) % Self.bends.count]
                for (wide, flat, far, dear) in Self.swings {
                    for (index, out) in Self.exits.enumerated() {
                        let isOwn = index == turn % Self.exits.count, exit = SIMD2(view.side - out.in * view.width, out.foot * view.height)
                        // So far in it would run through the words below.
                        guard exit.x > view.width / 2 + view.words * 0.72 else { continue }
                        let shape = Shape(exit: exit, tip: tip.place, bends: all - out.lead, wide: wide * out.reach * (0.25 * view.width + 0.75 * exit.x),
                                          flat: flat, far: far, lead: out.lead, near: near)
                        var cost = Double(number) * 0.05 + dear + (isOwn ? 0 : 0.06) + tip.cost
                        guard cost < best.cost else { continue }
                        let points = shape.points(72)
                        cost += Self.cost(of: points, in: photo, isHidden: tip.isHidden)
                        if !others.isEmpty { cost += Self.cost(of: points, hitting: others) }
                        if cost < best.cost { best = Found(shape: shape, cost: cost, isHidden: tip.isHidden) }
                    }
                }
            }
        }
        (points, cost, isHiddenFar) = (best.shape.points(320), best.cost.isFinite ? best.cost : 0, best.isHidden)
    }

    private struct Found {
        var shape: Shape
        var cost: Double
        var isHidden: Bool
    }

    /// Who and what stands in a photo, as the thread has to see it.
    private struct Stands {
        let view: View
        let room: VoyageRoom
        /// Who stands in front, large, hides the thread; of the others it keeps clear.
        let hiding: [Person]
        let bare: [Person]
        /// On the ground the thread lies on what is in front, and only its far end is behind the hills.
        let lies: Bool

        init(_ view: View) {
            let room = view.room, hiding = view.people.filter { VoyagePath.hides($0, view.front, room) }
            (self.view, self.room, self.hiding) = (view, room, hiding)
            (bare, lies) = (view.people.filter { !hiding.contains($0) }, view.front?.isGround == true)
        }
    }

    /// How far it swings, how flat it lies between its turns, how much of that is left far away, and what speaks against it: wide and lazy is best.
    private static let swings = [(0.46, 0.82, 0.27, 0.0), (0.43, 0.76, 0.38, 0.02), (0.38, 0.70, 0.5, 0.05), (0.30, 0.66, 0.5, 0.09), (0.22, 0.62, 0.5, 0.14)]
    /// How often it swings over, with what it brings along (`Shape.lead`): it is always lost on the way from one side to the other, not in a turn.
    private static let bends = [1.55, 2.5, 1.35, 2.35, 3.45, 1.65, 2.6]
    /// Where it leaves the photo, seen from its furthest point beside the words (`View.side`): right above it, or further in, and then it swings
    /// out around them.
    /// With a wide reach it comes across the whole photo in one bow.
    private static let exits = [(in: 0.10, foot: 0.945, lead: 0.46, reach: 1.62), (in: 0.0, foot: 0.96, lead: 0.0, reach: 1.0),
                                (in: 0.17, foot: 0.97, lead: 0.30, reach: 1.0), (in: 0.12, foot: 0.95, lead: 0.44, reach: 1.4),
                                (in: 0.05, foot: 0.95, lead: 0.12, reach: 1.0), (in: 0.27, foot: 0.98, lead: 0.36, reach: 1.0),
                                (in: 0.15, foot: 0.97, lead: 0.0, reach: 1.0)]

    private struct Tip {
        var place: SIMD2<Double>
        var cost: Double
        var isHidden: Bool
    }

    /// Where it may come from: behind the edge of what stands in front, at the horizon, or somewhere in the distance.
    private static func tips(in view: View) -> [Tip] {
        let width = view.width, height = view.height
        var made: [Tip] = []
        for share in [0.5, 0.60, 0.40, 0.72, 0.28, 0.84, 0.16] {
            let aside = abs(share - 0.5) * 0.12
            if let level = view.level(at: share * width), level > 0.12 * height, level < 0.74 * height {
                made.append(Tip(place: SIMD2(share * width, level + 1), cost: 0.05 + aside, isHidden: false))
            }
            made.append(Tip(place: SIMD2(share * width, 0.50 * height), cost: 0.30 + aside, isHidden: false))
        }
        guard let front = view.front else { return made }
        // The edges of what is in front, seen from left to right at a few heights: a little inside of them.
        let room = view.room, across = stride(from: 4.0, through: width - 4, by: 6)
        for share in [0.30, 0.38, 0.46, 0.54, 0.62, 0.70] {
            let y = share * height
            var was = front.covers(across.first(where: { _ in true }) ?? 0, y, in: room) > 0.5
            for x in across {
                let now = front.covers(x, y, in: room) > 0.5
                if now != was {
                    let inside = now ? x + 5 : x - 11
                    // Best in the middle heights; near the far side, where one is known.
                    let off = abs(y - (view.level(at: x) ?? 0.5 * height)) / height
                    if inside > 0.08 * width, inside < 0.92 * width { made.append(Tip(place: SIMD2(inside, y), cost: off * 0.5, isHidden: true)) }
                }
                was = now
            }
        }
        return Array(made.sorted { $0.cost < $1.cost }.prefix(26))
    }

    /// Where the land ends under the sky: in the passes between the hills rather than on their tops.
    private static func ridge(in view: View) -> [Tip] {
        guard let front = view.front else { return [] }
        let room = view.room, across = stride(from: 0.10, through: 0.90, by: 0.05).map { $0 * view.width }
        let found = across.compactMap { x -> SIMD2<Double>? in
            stride(from: 2.0, through: view.height * 0.8, by: 4).first { front.covers(x, $0, in: room) > 0.5 }.map { SIMD2(x, $0) }
        }
        let lowest = found.map(\.y).max() ?? 0
        return found.map { Tip(place: $0, cost: (lowest - $0.y) / view.height * 0.5 + abs($0.x / view.width - 0.5) * 0.1, isHidden: true) }
    }

    private static func hides(_ person: Person, _ front: VoyageFront?, _ room: VoyageRoom) -> Bool {
        let head = person.head, middle = front?.covers((head.left + head.right) / 2, (head.top + head.foot) / 2, in: room) ?? 0
        return middle > 0.5 && person.body.foot - head.top > 84
    }

    /// Never over a face nor close by it, hardly ever over anybody.
    private static func cost(of points: [SilkPoint], hitting people: [Person]) -> Double {
        points.reduce(0) { all, point in
            all + people.reduce(0) { sum, person in
                if person.head.holds(point.x, point.y, air: 10) { return sum + 1 }
                return sum + (person.head.holds(point.x, point.y, air: 26) ? 0.2 : person.body.holds(point.x, point.y, air: 4) ? 0.12 : 0)
            }
        }
    }

    private static func cost(of points: [SilkPoint], in photo: Stands, isHidden: Bool) -> Double {
        let hiding = photo.hiding, room = photo.room
        var cost = self.cost(of: points, hitting: photo.bare) + Double(points.count { $0.x < 8 || $0.x > photo.view.width - 4 }) * 0.03
        guard let front = photo.view.front, !photo.lies else { return cost }
        // It comes out from behind something: then its end does not look out on the other side of it.
        if isHidden { cost += Double(points.suffix(5).count { front.covers($0.x, $0.y, in: room) < 0.5 }) * 0.09 }
        let passing = front.passing(points, free: 0, in: room)
        // Most of it is seen; behind something once or twice is best.
        cost += max(0, 0.66 - passing.seen) * 2.6 + Double(max(0, passing.times - 2)) * 0.14 + Double(passing.slivers) * 0.20
            + Double(passing.loops) * 0.35
        cost += max(0, passing.grazes - 0.06) * 1.2 + max(0, 0.12 - (1 - passing.seen)) * 2
        var wasHidden: Bool?
        for point in points {
            let isHidden = front.covers(point.x, point.y, in: room) > 0.5
            if hiding.contains(where: { $0.head.holds(point.x, point.y, air: 10) }) { cost += wasHidden.map { $0 != isHidden } ?? false ? 1 : 0.05 }
            // Beside a face it would look as if it came out of the mouth.
            if !isHidden, hiding.contains(where: { $0.head.holds(point.x, point.y, air: 26) }) { cost += 0.12 }
            wasHidden = isHidden
        }
        return cost
    }
}
#endif
