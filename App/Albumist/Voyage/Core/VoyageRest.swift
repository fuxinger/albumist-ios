#if ALBUMIST_OWNER
import Foundation

/// Where the thread goes from one photo of the start page into the next: always the same for the same two trips. In turns it passes far away, high and
/// fine, and close by the person, low and thick.
struct VoyageSeam: Hashable, Sendable {
    var y: Double
    /// Its heading there, in radians: 0 is level, below 0 it climbs.
    var lean: Double
    var width: Double
    var blur = 0.0

    /// - Parameters:
    ///   - older: the trip on its left.
    ///   - isLast: it leads into the newest photo.
    static func after(_ older: UInt64, isNear: Bool, isLast: Bool = false, in room: VoyageRoom) -> VoyageSeam {
        var chance = SilkChance(UInt32(truncatingIfNeeded: older ^ older >> 32) | 1)
        _ = chance.next()
        let high = room.foot - room.top, one = chance.next(), two = chance.next(), three = chance.next(), isOdd = chance.next() < 0.16
        func at(_ from: Double, _ until: Double) -> Double { room.top + high * (from + (until - from) * one) }
        if isLast { return VoyageSeam(y: at(0.16, 0.50), lean: -0.15 - 0.45 * two, width: 3.8 + 1.4 * three) }
        // What is near lies low, as on the ground, unless it passes over one's head.
        if isNear {
            return VoyageSeam(y: isOdd ? at(0.06, 0.30) : at(0.66, 1), lean: (two - 0.5) * 1.5, width: 8.6 + 4.6 * three, blur: 0.15 + 0.6 * three)
        }
        return VoyageSeam(y: isOdd ? at(0.52, 0.72) : at(0.04, 0.36), lean: (two - 0.5) * 1.3, width: 1.7 + 0.8 * three)
    }
}

/// Between which seams the thread lies in a trip's photo. Always the same for the same neighbours.
struct VoyageLies: Hashable, Sendable {
    var trip: UInt64
    var from: VoyageSeam
    /// nil: it ends there.
    var until: VoyageSeam?

    /// `trips`: the oldest first.
    init(_ number: Int, of trips: [UInt64], in room: VoyageRoom) {
        // Counted from the newest photo: into it the thread comes at half height, so it is near just before, and the second photo has a wide swing too.
        let last = trips.count - 1, isNear = !(last - number).isMultiple(of: 2)
        // The oldest photo's thread comes from before the first trip.
        trip = trips[number]
        from = .after(number > 0 ? trips[number - 1] : ~trips[number], isNear: isNear, isLast: number == last, in: room)
        until = number == last ? nil : .after(trips[number], isNear: !isNear, isLast: number == last - 1, in: room)
    }
}

/// How the thread lies in one photo of the start page while nothing moves (A299): a way of its own for every photo, worked out from what stands in it.
struct VoyageRest: Hashable, Sendable {
    /// In points of the page, dense enough to be drawn: from beside its left edge to beside its right one, or to its free end.
    let points: [SilkPoint]
    /// The thread ends here.
    let isFree: Bool
    /// Where the lamp stands.
    let lamp: SIMD2<Double>
    /// What speaks against it (`VoyageJudge`): from about 1 on another photo of the trip does better.
    let cost: Double

    /// Something stands in front of it.
    let isBehind: Bool
    /// How often its fibres go round each other on its way.
    var turns: Double { (points.last?.turn ?? 0) - (points.first?.turn ?? 0) }
    /// How it is lit while nothing moves.
    var light: SilkLight { SilkLight(around: 0.68, lamp: 1.25, place: lamp, reach: 120) }

    /// - Parameters:
    ///   - until: where it goes on into the next photo; nil: it ends in this one.
    ///   - trip: always the same way for the same trip.
    init(_ view: VoyagePath.View, from: VoyageSeam, until: VoyageSeam?, trip: UInt64, in room: VoyageRoom) {
        var chance = SilkChance(UInt32(truncatingIfNeeded: (trip ^ trip >> 32) &* 2_654_435_761) | 1)
        _ = chance.next()
        isFree = until == nil
        let begin = SIMD2(-VoyageRoom.gap / 2, from.y)
        guard let until else {
            let made = VoyageEnd(view, from: from, &chance, in: room)
            points = VoyageUnder.shaded(SilkWay(points: made.points.setting(out: from.lean)).resting(isFree: true, glows: 0.24), in: view, isFree: true)
            cost = made.cost
            lamp = points.isEmpty ? begin : points[points.count * 3 / 4].spot
            isBehind = points.contains { $0.hidden > 0 }
            return
        }
        let end = SIMD2(room.width + VoyageRoom.gap / 2, until.y), judge = VoyageJudge(view, in: room)
        let found = Self.passing(.init(from: begin, leaves: from.lean, to: end, arrives: until.lean), grows: until.width > from.width, judge, &chance)
        cost = found.cost
        let way = Self.silk(found, from: from, until: until).setting(out: from.lean)
        let grows = until.width > from.width, silk = SilkWay(points: way.reversed().setting(out: until.lean + .pi).reversed())
        points = VoyageUnder.shaded(silk.resting(glows: grows ? 0.24 : 0.76), in: view)
        // Where it is nearest.
        lamp = points.isEmpty ? begin : points[points.count * (grows ? 64 : 36) / 100].spot
        isBehind = points.contains { $0.hidden > 0 }
    }

    private init(_ points: [SilkPoint], lamp: SIMD2<Double>, as other: VoyageRest) {
        (self.points, self.lamp, isFree, cost, isBehind) = (points, lamp, other.isFree, other.cost, other.isBehind)
    }

    /// The thread lay here while there was no photo, and goes over to where that one has it. `share`: 0 it still lies here, 1 it is there.
    func goingOver(to next: VoyageRest, _ share: Double) -> VoyageRest {
        guard share < 1, points.count > 1, next.points.count > 1 else { return next }
        // As many points as it is long then: they lie at the same distance from each other all the time, or it would tighten in another way.
        let count = points.count + Int((Double(next.points.count - points.count) * share).rounded())
        let made = (0..<count).map { index in
            let along = Double(index) / Double(count - 1)
            return point(at: along).mixed(with: next.point(at: along), share)
        }
        return VoyageRest(made, lamp: lamp + (next.lamp - lamp) * share, as: next)
    }

    private func point(at along: Double) -> SilkPoint {
        let place = along * Double(points.count - 1), low = min(Int(place), points.count - 2)
        return points[low].mixed(with: points[low + 1], place - Double(low))
    }

    private struct Passing {
        var points: [SIMD2<Double>] = []
        var behind = 0..<0
        var cost = 9.0
    }

    /// From one seam to the other as evenly as a river, between what stands there.
    private static func passing(_ ends: VoyageRiver.Ends, grows: Bool, _ judge: VoyageJudge, _ chance: inout SilkChance) -> Passing {
        let liked = SIMD2(0.55 + 0.75 * chance.next(), 1.2 + 1.9 * chance.next())
        var best: VoyageRiver?, found = Passing(points: [ends.from, ends.to])
        _ = VoyageTries.best(of: 2, first: 44, &chance) { numbers, most in
            let swing = 0.35 + 1.4 * numbers[0], nears = 3.2 * numbers[1] * (grows ? 1 : -1)
            var least = most
            for river in VoyageRiver.leading(ends, swing: swing, nears: nears, halves: 0.5...3.4) {
                let dear = abs(swing - liked.x) * 0.14 + abs(river.halves - liked.y) * 0.07
                guard dear < least else { continue }
                let points = river.points(from: ends.from, to: ends.to, count: 64)
                for behind in judge.hasFront ? [judge.behind(points), 0..<0] : [0..<0] {
                    let cost = dear + judge.cost(.init(points: points, behind: behind))
                    guard cost < least else { continue }
                    least = cost
                    if cost < found.cost { (best, found) = (river, Passing(points: points, behind: behind, cost: cost)) }
                }
            }
            return least
        }
        guard let best else { return found }
        let fine = best.points(from: ends.from, to: ends.to, count: 320), isBehind = !found.behind.isEmpty
        return Passing(points: fine, behind: isBehind ? judge.behind(fine) : 0..<0, cost: found.cost)
    }

    /// As wide as it is at either seam, and finer between them: there it lies deeper in the photo.
    private static func silk(_ way: Passing, from: VoyageSeam, until: VoyageSeam) -> [SilkPoint] {
        let last = Double(max(way.points.count - 1, 1))
        return way.points.enumerated().map { index, spot in
            let share = Double(index) / last, soft = share * share * (3 - 2 * share), deep = 1 - 0.16 * pow(sin(.pi * pow(share, 0.85)), 2)
            return SilkPoint(x: spot.x, y: spot.y, width: (from.width + (until.width - from.width) * soft) * deep,
                             blur: from.blur * pow(1 - share, 3) + until.blur * pow(share, 3), hidden: way.behind.contains(index) ? 1 : 0)
        }
    }
}

extension SilkPoint {
    var spot: SIMD2<Double> { SIMD2(x, y) }
}

private extension [SilkPoint] {
    /// Its first stretch turned by as much as it needs to set out in exactly this direction: on the other side of the seam the next photo's thread comes
    /// in from there. It is a few degrees at most, and a few points.
    func setting(out lean: Double) -> [SilkPoint] {
        guard count > 8, let first else { return self }
        func heading(_ index: Int) -> Double { atan2(self[index + 1].y - self[index].y, self[index + 1].x - self[index].x) }
        let begins = heading(0), off = remainder(lean - begins + remainder(heading(1) - begins, 2 * .pi) / 2, 2 * .pi), long = 90.0
        var made = self, gone = 0.0
        for index in indices.dropFirst() {
            gone += hypot(self[index].x - self[index - 1].x, self[index].y - self[index - 1].y)
            guard gone < long else { break }
            let turn = off * pow(1 - gone / long, 2), x = self[index].x - first.x, y = self[index].y - first.y
            (made[index].x, made[index].y) = (first.x + x * cos(turn) - y * sin(turn), first.y + x * sin(turn) + y * cos(turn))
        }
        return made
    }
}

private extension SilkWay {
    /// Ready to be drawn: its points at the same distance from each other, its fibres and its sheen in it. From one seam to the other the fibres go
    /// round each other a whole number of times, and at a seam there is no sheen, so the next photo's thread goes on without a break. `glows`: where
    /// it is lit once more, far from its lamp, in shares of the way.
    func resting(isFree: Bool = false, glows: Double) -> [SilkPoint] {
        guard points.count > 2, let first = points.first else { return points }
        let long = length, count = max(Int((long / 2).rounded()), 8), step = long / Double(count)
        var made = [first], index = 0, from = 0.0, next = hypot(points[1].x - first.x, points[1].y - first.y)
        for number in 1...count {
            let aim = min(Double(number) * step, long)
            while from + next < aim, index < points.count - 2 {
                from += next
                index += 1
                next = hypot(points[index + 1].x - points[index].x, points[index + 1].y - points[index].y)
            }
            made.append(points[index].mixed(with: points[index + 1], next > 0 ? min((aim - from) / next, 1) : 0))
        }
        let spun = SilkWay(points: made).spun(), whole = spun.points[count].turn, fits = max(whole.rounded(), 1) / max(whole, 1e-6), shiny = spun.shimmering()
        return made.indices.map { number in
            var point = spun.points[number]
            let gone = Double(number) * step, seam = VoyageGlobe.smooth(gone, 0, 70) * (isFree ? 1 : VoyageGlobe.smooth(long - gone, 0, 70))
            point.turn *= fits
            let glow = 1 + 0.9 * exp(-pow((gone - glows * long) / 84, 2))
            point.light += (shiny.points[number].light * glow - point.light) * seam
            return point
        }
    }
}
#endif
