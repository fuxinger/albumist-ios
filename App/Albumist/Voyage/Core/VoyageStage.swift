#if ALBUMIST_OWNER
import Foundation

/// The first opening's stage (A299, as the draft's film has it): the photos stand one after the other in the upper part of the dark, and the one
/// thread comes from the person, thick and close by, past the words and into the photo. Always the same thread with the same number of knots: from
/// photo to photo it only lies down another way.
struct VoyageStage: Hashable, Sendable {
    var width: Double
    var height: Double
    /// Where the photos stand, in points.
    var top: Double
    var photo: Double

    /// `bar`: the height of the clock's row.
    init(width: Double, height: Double, bar: Double) {
        (self.width, self.height) = (width, height)
        top = bar + 2
        photo = max(height * 0.645 - top, 40)
    }

    /// The thread's side: where it goes up beside the words and into the photo.
    enum Side: Hashable, Sendable { case left, right }

    /// How the thread lies while nothing moves.
    struct Pose: Hashable, Sendable {
        var knots: [SilkPoint]
        /// How much of it is seen at each point of the way; nil: all of it.
        var seen: [Double]?
        /// Something stands in front of it in the photo.
        var isBehind = false
        /// Which way round its curl lies.
        var isTurned = false
        /// What speaks against it (`VoyagePath`).
        var cost = 0.0
    }

    /// Knots from the person to the photo, and those in it (`VoyageLay.knots`).
    static let near = 12
    static var knots: Int { near + VoyageLay.knots }
    static let pieces = 14
    static var points: Int { (knots - 1) * pieces + 1 }
    static var inside: Int { near * pieces }

    /// The fibres: the same for the whole opening, thick by the person and fine in the photo.
    var yarn: SilkYarn {
        let usual = lying(in: 1, people: [], front: nil, side: .right)
        return SilkYarn(along: way(from: usual, to: usual, 1), spin: .init(width: 11))
    }

    /// The photo as the thread's room: it lies in its lower part.
    var room: VoyageRoom { VoyageRoom(width: width, height: photo, top: photo * 0.30, foot: photo * 0.95) }

    /// From here on a photo is lost in the dark at its foot, and up to here at its top, in shares of its height.
    static let melts = 0.80
    static let comesOut = 0.12

    // MARK: In the dark

    /// Part I: from the lower edge up at the right, and its tip is the full stop of the first sentence (`stop`).
    func rising(to stop: SIMD2<Double>) -> Pose {
        let right = max(0.94 * width, stop.x + 12)
        let ways = [Self.at(-0.06 * width, 1.04 * height, 15.0), Self.at(0.20 * width, 0.985 * height, 14.0), Self.at(0.50 * width, 0.945 * height, 12.0),
                    Self.at(0.78 * width, 0.895 * height, 10.0), Self.at(right - 0.02 * width, 0.81 * height, 8.2), Self.at(right, 0.70 * height, 6.6),
                    Self.at(right - 0.015 * width, max(0.60 * height, stop.y + 70), 5.2), Self.at(right - 0.03 * width, stop.y + 34, 4.0),
                    Self.at(stop.x + (right - stop.x) * 0.52, stop.y + 9, 3.2), Self.at(stop.x, stop.y, 2.8)]
        return Pose(knots: Self.even(ways))
    }

    // MARK: In a photo

    /// - Parameters:
    ///   - people: heads and bodies in the photo, in points of `room`.
    ///   - side: the thread always enters from there.
    ///   - turned: how its curl lay in the photo before: it rather stays so than to swing over.
    func lying(in trip: UInt64, people: [(head: VoyageBox, body: VoyageBox)], front: VoyageFront?, side: Side, turned: Bool? = nil) -> Pose {
        func mirrored(_ box: VoyageBox) -> VoyageBox { VoyageBox(left: width - box.right, top: box.top, right: width - box.left, foot: box.foot) }
        let isRight = side == .right, room = room, who = isRight ? people.map { (mirrored($0.head), mirrored($0.body)) } : people
        let rest = VoyageRest(from: VoyageRest.seam(after: ~trip, in: room), until: nil, trip: trip, people: who, front: isRight ? front?.turned : front,
                              turned: turned, in: room)
        // It enters where the way beside the words ends, a little inside the edge.
        let inside = rest.knots.enumerated().map { index, knot -> SilkPoint in
            let edge = 0.045 * width * max(0, 1 - Double(index) / 4), x = knot.x + edge
            return SilkPoint(x: isRight ? width - x : x, y: top + knot.y, width: knot.width)
        }
        return Pose(knots: Self.rounded(beside(inside[0], side) + inside), seen: rest.seen.map(padded), isBehind: rest.isBehind, isTurned: rest.isTurned)
    }

    /// Where the way beside the words turns into the photo it bends like silk, without a corner.
    private static func rounded(_ knots: [SilkPoint], by share: Double = 1) -> [SilkPoint] {
        guard share > 0 else { return knots }
        var made = knots
        for _ in 0..<6 {
            let old = made
            for index in 2...near + 4 {
                made[index].x = (old[index - 1].x + old[index].x * 2 + old[index + 1].x) / 4
                made[index].y = (old[index - 1].y + old[index].y * 2 + old[index + 1].y) / 4
            }
        }
        return share < 1 ? zip(knots, made).map { between($0, $1, share) } : made
    }

    /// The thread in a photo (`VoyagePath`), and from there under the words towards the person: thick, and out of focus at the screen's corner.
    func laid(_ view: VoyagePath.View, side: Side, turn: Int) -> Pose {
        let isRight = side == .right, path = VoyagePath(through: isRight ? view : view.mirrored, turn: turn), entry = path.points[0]
        // It swings out around the words, further where they are long.
        let side = view.side / width, out = entry.x / width, clear = 0.5 + (view.words + 20) / width
        let low = [Self.at(-0.075, 1.064, 40, 12), Self.at(0.229, 0.993, 29, 6), Self.at(side - 0.45, 0.952, 20, 2.6), Self.at(side - 0.20, 0.910, 14, 0.9),
                   Self.at(side - 0.052, 0.847, 9.8, 0.2), Self.at(side, 0.768, 7.3, 0), Self.at(max(out + (side - out) * 0.70, clear), 0.700, 6.0, 0)]
        // Into the photo without a corner: the first points in it already say where it goes.
        let inside = [entry, path.points[5], path.points[11]].map { SilkPoint(x: $0.x, y: top + $0.y, width: $0.width) }
        let near = low.map { SilkPoint(x: $0.x * width, y: $0.y * height, width: $0.width, blur: $0.blur) } + inside
        var knots = Self.even(near, count: Self.near + 1, until: low.count).dropLast() + Self.shared(path.points).map { knot in
            var made = knot
            made.y += top
            return made
        }
        if !isRight { for index in knots.indices { knots[index].x = width - knots[index].x } }
        return Pose(knots: Array(knots), isBehind: view.front.map { !$0.isGround } ?? false, cost: path.cost)
    }

    /// The same way with as many knots as every thread has in a photo, closer to each other where it is fine and far.
    private static func shared(_ points: [SilkPoint]) -> [SilkPoint] {
        var gone = [0.0]
        for (one, next) in zip(points, points.dropFirst()) {
            gone.append(gone[gone.count - 1] + hypot(next.x - one.x, next.y - one.y) / max(one.width, 0.5).squareRoot())
        }
        let whole = gone[gone.count - 1]
        var from = 0
        return (0..<VoyageLay.knots).map { number in
            let aim = whole * Double(number) / Double(VoyageLay.knots - 1)
            while from < points.count - 2, gone[from + 1] < aim { from += 1 }
            let long = gone[from + 1] - gone[from]
            return between(points[from], points[from + 1], long > 0 ? min(max((aim - gone[from]) / long, 0), 1) : 0)
        }
    }

    private static func at(_ x: Double, _ y: Double, _ width: Double, _ blur: Double) -> SilkPoint { SilkPoint(x: x, y: y, width: width, blur: blur) }

    /// The way from the person past the words up to where it enters the photo.
    func beside(_ entry: SilkPoint, _ side: Side) -> [SilkPoint] {
        let isRight = side == .right, enters = isRight ? width - entry.x : entry.x
        // Drawn for the left side; the right one is its mirror.
        let last = min(entry.y + 0.05 * height, 0.62 * height)
        var ways = [Self.at(1.06 * width, 1.04 * height, 15.0), Self.at(0.80 * width, 0.985 * height, 14.0), Self.at(0.50 * width, 0.945 * height, 12.0),
                    Self.at(0.22 * width, 0.895 * height, 10.0), Self.at(0.075 * width, 0.82 * height, 8.4), Self.at(0.04 * width, 0.74 * height, 7.0),
                    Self.at(0.045 * width, 0.665 * height, 5.8), Self.at(enters * 0.5 + 0.02 * width, last, 4.6), Self.at(enters, entry.y, entry.width)]
        if isRight { for index in ways.indices { ways[index].x = width - ways[index].x } }
        return Array(Self.even(ways, count: Self.near + 1).dropLast())
    }

    /// At the place it came back to: the thread leaves the photo at its side, and goes through the years as a line of its own.
    func leaving(_ pose: Pose, _ side: Side) -> Pose {
        guard pose.knots.count == Self.knots else { return pose }
        let entry = pose.knots[Self.near], sign = side == .right ? 1.0 : -1, edge = side == .right ? width : 0
        var made = pose
        for index in 0..<Self.near {
            let share = Double(index) / Double(Self.near), out = edge + sign * (0.16 * width)
            let foot = min(entry.y + 0.075 * height, top + photo * 1.0)
            // Out over the edge and down a little, as if the photo lay on the table.
            made.knots[index] = SilkPoint(x: out + (entry.x - out) * share, y: foot + (entry.y - foot) * pow(share, 1.6),
                                          width: 5.0 + (entry.width - 5.0) * share)
        }
        return made
    }

    /// The line of the years, from edge to edge through the words: it hangs down where a finger lies on it (`touch`, in points of the screen).
    /// `gaps`: where the words stand.
    func years(at line: Double, gaps: [ClosedRange<Double>], touch: Double?, pressed: Double) -> SilkWay {
        let knots = (0...Self.yearKnots).map { number -> SilkPoint in
            let x = (-0.04 + 1.08 * Double(number) / Double(Self.yearKnots)) * width
            let down = touch.map { 17 * pressed * exp(-pow((x - $0) / 34, 2)) } ?? 0
            return SilkPoint(x: x, y: line + down, width: 2.7)
        }
        var points = SilkWay(through: knots, pieces: Array(repeating: 9, count: Self.yearKnots)).points
        for index in points.indices {
            for gap in gaps {
                let inside = min(points[index].x - gap.lowerBound, gap.upperBound - points[index].x)
                points[index].alpha *= 1 - VoyageGlobe.smooth(inside, -7, 1)
            }
        }
        return SilkWay(points: points)
    }

    static let yearKnots = 30
    static var yearYarn: SilkYarn {
        let way = SilkWay(points: (0...yearKnots * 9).map { SilkPoint(x: Double($0) * VoyageThread.nominalStep, y: 0, width: 2.7) })
        return SilkYarn(along: way, spin: .init(width: 2.7))
    }

    // MARK: Into the start page

    /// The newest photo as the start page shows it, seen on the stage: smaller and higher, until it has grown.
    struct Growth: Hashable, Sendable {
        /// Points of the page in points of the stage, and where its corner is.
        var scale: Double
        var left: Double
        var top: Double

        /// `share`: 0 on the stage, 1 the page itself.
        func grown(_ share: Double) -> Growth {
            Growth(scale: scale + (1 - scale) * share, left: left * (1 - share), top: top * (1 - share))
        }

        func place(_ point: SilkPoint) -> SilkPoint {
            var made = point
            (made.x, made.y) = (left + point.x * scale, top + point.y * scale)
            return made
        }
    }

    /// Which parts of the photo the stage and the page show, in shares of the photo: with them the page lies on the stage point for point.
    /// `pageHeight`: how high the photo is on the page, in points.
    func growth(stage: CGRect, page: CGRect, pageHeight: Double) -> Growth {
        guard stage.width > 0, stage.height > 0, page.width > 0, page.height > 0, pageHeight > 0 else { return Growth(scale: 1, left: 0, top: 0) }
        // Points of the stage for the whole photo's width, and the page's for it.
        let small = width / stage.width, large = width / page.width, tall = photo / stage.height
        return Growth(scale: small / large, left: (page.minX - stage.minX) * small, top: top + (page.minY - stage.minY) * tall)
    }

    /// The newest photo's thread is the start page's own (`rest`, in points of the page) from the first moment on: it grows with the photo.
    func arriving(_ rest: [SilkPoint], _ growth: Growth, share: Double, seen: [Double]?, isBehind: Bool) -> Pose {
        let now = growth.grown(share), inside = rest.map(now.place), entry = inside[0]
        // At the end it comes from the left edge, from the trip before.
        let gone = (0..<Self.near).map { index -> SilkPoint in
            SilkPoint(x: entry.x - Double(Self.near - index) * 14, y: entry.y, width: entry.width)
        }
        let way = Self.passing(from: beside(entry, .left), over: under(entry, .left), to: gone, share)
        return Pose(knots: Self.rounded(way + inside, by: 1 - VoyageGlobe.smooth(share, 0.3, 1)), seen: seen.map(padded), isBehind: isBehind)
    }

    // MARK: From one to the other

    /// The thread on its way from one pose to the next, `share` 0 to 1; `drift`: seconds, for it never lies quite still.
    func way(from old: Pose, to new: Pose, _ share: Double, drift: Double? = nil) -> SilkWay {
        guard old.knots.count == Self.knots, new.knots.count == Self.knots else { return SilkWay(points: []) }
        let near = Self.near, entry = Self.between(old.knots[near], new.knots[near], share), low = height * 1.0
        var made: [SilkPoint]
        if old.knots[0].y > low, new.knots[0].y < low {
            // Its near end goes along under the screen: a thread has no end there that one could see.
            made = Self.passing(from: Array(old.knots.prefix(near)), over: under(entry, new.knots[0].x > width / 2 ? .right : .left),
                                to: Array(new.knots.prefix(near)), share)
        } else {
            made = zip(old.knots, new.knots).prefix(near).map { Self.between($0, $1, share) }
        }
        made += Self.swinging(from: Array(old.knots[near...]), to: Array(new.knots[near...]), at: entry, share)
        if let drift {
            for index in made.indices {
                // Most of it close by the person, none in the photo.
                let part = 1 - VoyageGlobe.smooth(Double(index), 3, Double(Self.near)), beat = drift * 0.9 - Double(index) * 0.55
                made[index].x += sin(beat) * 3.4 * part
                made[index].y += cos(beat * 0.83 + 0.6) * 2.2 * part
            }
        }
        var way = SilkWay(through: made, pieces: Array(repeating: Self.pieces, count: Self.knots - 1)).points
        // What stands in front hides it only as long as its photo is the one that is seen.
        let hidden = share < 0.5 ? (old.isBehind ? 1 - share * 2 : 0) : (new.isBehind ? share * 2 - 1 : 0)
        for index in way.indices {
            way[index].hidden = hidden
            let before = old.seen?[index] ?? 1, after = new.seen?[index] ?? 1
            way[index].alpha *= before + (after - before) * share
        }
        return SilkWay(points: way)
    }

    /// In the photo the curl opens and closes, as silk does: it turns from one heading into the other. Moved straight from place to place it would
    /// fold up flat halfway.
    private static func swinging(from old: [SilkPoint], to new: [SilkPoint], at entry: SilkPoint, _ share: Double) -> [SilkPoint] {
        let one = headings(old), other = headings(new)
        var made = [entry], place = SIMD2(entry.x, entry.y)
        for index in one.indices {
            let long = one[index].long + (other[index].long - one[index].long) * share
            let heading = one[index].heading + (other[index].heading - one[index].heading) * share
            place += SIMD2(cos(heading), sin(heading)) * long
            var knot = between(old[index + 1], new[index + 1], share)
            (knot.x, knot.y) = (place.x, place.y)
            made.append(knot)
        }
        return made
    }

    /// From knot to knot: how far, and where to, counted on over a whole turn. From the right side to the left it swings over the top.
    private static func headings(_ knots: [SilkPoint]) -> [(long: Double, heading: Double)] {
        var made: [(long: Double, heading: Double)] = []
        for (one, next) in zip(knots, knots.dropFirst()) {
            var heading = atan2(next.y - one.y, next.x - one.x)
            if let last = made.last {
                heading = last.heading + remainder(heading - last.heading, 2 * .pi)
            } else if heading > .pi / 2 {
                heading -= 2 * .pi
            }
            made.append((hypot(next.x - one.x, next.y - one.y), heading))
        }
        return made
    }

    /// The near part from one way to another over a third.
    private static func passing(from old: [SilkPoint], over middle: [SilkPoint], to new: [SilkPoint], _ share: Double) -> [SilkPoint] {
        // Both halves without a stop between them.
        let first = 1 - share
        return old.indices.map { index in
            let one = between(old[index], middle[index], share), two = between(middle[index], new[index], share)
            return between(one, two, 1 - first)
        }
    }

    /// The near part while its end goes along under the screen's lower corner: from there up beside the screen and in to where it enters the photo.
    private func under(_ entry: SilkPoint, _ side: Side) -> [SilkPoint] {
        let foot = side == .right ? width * 1.5 : -width * 0.5
        return (0..<Self.near).map { index in
            let share = Double(index) / Double(Self.near)
            return SilkPoint(x: foot + (entry.x - foot) * pow(share, 1.4), y: height * 1.3 + (entry.y - height * 1.3) * share,
                             width: 9 + (entry.width - 9) * share)
        }
    }

    /// `VoyageRest` knows only the part in the photo; its points are other ones (`VoyageThread.pieces`).
    private func padded(_ seen: [Double]) -> [Double] {
        let last = Self.points - 1 - Self.inside
        return (0..<Self.points).map { index in
            guard index >= Self.inside, seen.count > 1 else { return seen.first ?? 1 }
            return seen[min(Int((Double(index - Self.inside) / Double(last) * Double(seen.count - 1)).rounded()), seen.count - 1)]
        }
    }

    private static func between(_ one: SilkPoint, _ other: SilkPoint, _ share: Double) -> SilkPoint {
        func mixed(_ path: KeyPath<SilkPoint, Double>) -> Double { one[keyPath: path] + (other[keyPath: path] - one[keyPath: path]) * share }
        return SilkPoint(x: mixed(\.x), y: mixed(\.y), width: mixed(\.width), blur: mixed(\.blur))
    }

    /// Thick means close by, and close by it is out of focus.
    private static func at(_ x: Double, _ y: Double, _ width: Double) -> SilkPoint {
        SilkPoint(x: x, y: y, width: width, blur: max(0, (width - 8.5) * 0.2))
    }

    /// The same way with knots at equal distances. `until`: only up to this one of its points, the others say how it goes on.
    private static func even(_ ways: [SilkPoint], count: Int = knots, until: Int? = nil) -> [SilkPoint] {
        let pieces = SilkWay.pieces(through: ways, step: 2)
        var points = SilkWay(through: ways, pieces: pieces).points
        if let until { points = Array(points.prefix(pieces.prefix(until).reduce(1, +))) }
        var gone = [0.0]
        for (one, next) in zip(points, points.dropFirst()) { gone.append(gone[gone.count - 1] + hypot(next.x - one.x, next.y - one.y)) }
        let whole = gone[gone.count - 1]
        var from = 0
        return (0..<count).map { number in
            let aim = whole * Double(number) / Double(count - 1)
            while from < points.count - 2, gone[from + 1] < aim { from += 1 }
            let long = gone[from + 1] - gone[from]
            return between(points[from], points[from + 1], long > 0 ? min(max((aim - gone[from]) / long, 0), 1) : 0)
        }
    }
}

extension VoyageFront {
    /// Left for right.
    var turned: VoyageFront? {
        var turned = part
        for row in 0..<rows { for column in 0..<columns { turned[row * columns + column] = part[row * columns + columns - 1 - column] } }
        return VoyageFront(columns: columns, rows: rows, part: turned, isGround: isGround)
    }
}
#endif
