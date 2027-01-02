#if ALBUMIST_OWNER
import Foundation

/// A thread on its way (A299): where it lies, dense enough to be drawn, and how it gets there. Its tip goes ahead, what follows swings out softly,
/// and its other end leaves in the same direction (Fuchs' law of the thread: „Die Spitze führt. Der übrige Faden folgt leicht verzögert und
/// schwingt weich aus.“).
struct SilkRun: Hashable, Sendable {
    /// From the end that leaves last to the tip.
    let points: [SilkPoint]
    /// How far along the whole way each point is: in points of the screen, in shares of it, and in turns of the fibres.
    let gone: [Double]
    let share: [Double]
    let turns: [Double]

    /// `isSpun`: its points know already how far its fibres have turned.
    init(_ points: [SilkPoint], isSpun: Bool = false) {
        var gone = [0.0], turns = [0.0]
        gone.reserveCapacity(points.count)
        turns.reserveCapacity(points.count)
        for (one, next) in zip(points, points.dropFirst()) {
            let long = hypot(next.x - one.x, next.y - one.y)
            gone.append(gone[gone.count - 1] + long)
            turns.append(turns[turns.count - 1] + SilkYarn.turns(along: long, width: (one.width + next.width) / 2))
        }
        let whole = max(gone[gone.count - 1], 1e-6)
        if isSpun, let first = points.first { turns = points.map { $0.turn - first.turn } }
        (self.points, self.gone, self.turns, share) = (points, gone, turns, gone.map { $0 / whole })
    }

    /// Through a few knots.
    init(through knots: [SilkPoint]) { self.init(SilkWay(through: knots).points) }

    /// How much of it is there, and how it moves.
    struct Pull: Hashable, Sendable {
        /// How far its tip has come, and how far its other end has left, in shares of the way.
        var tip = 1.0
        var tail = 0.0
        /// When the tip set out and how long it takes; nil: it has long come to rest.
        var began: (at: Double, takes: Double)?
        /// Now, in seconds. nil: it lies still (Reduce Motion).
        var time: Double?
        /// How lively it swings.
        var wind = 1.0
        /// It is cast out from the near end, and its tip runs ahead into the distance: so far along the way that tip is, 0: it is there.
        var ahead = 0.0
        /// Where something holds the silk: its fibres hang on that point. nil: on the tip.
        var held: Int?
        /// It goes on behind its last point, so much further; and how still that one is held (0 to 1): there another piece of silk begins.
        var beyond = 0.0
        var still = 0.0
        /// So far all its fibres are rolled, in turns, so that they go on into those of the other piece.
        var rolled = 0.0

        /// The tip sets out at `from` and takes so long, slowly at both ends.
        static func growing(from: Double, takes: Double, at time: Double) -> Pull {
            Pull(tip: VoyageGlobe.smooth(time, from, from + takes), began: (from, takes), time: time)
        }

        /// How long ago the tip passed a place.
        func since(_ share: Double) -> Double {
            guard let time, let began else { return 9 }
            // The soft step, turned round.
            let asked = 0.5 - sin(asin(1 - 2 * min(max(share, 0), 1)) / 3)
            return max(0, time - began.at - began.takes * asked)
        }

        static func == (one: Pull, other: Pull) -> Bool {
            (one.tip, one.tail, one.time, one.wind, one.ahead, one.held) == (other.tip, other.tail, other.time, other.wind, other.ahead, other.held)
                && one.began?.at == other.began?.at && one.began?.takes == other.began?.takes
                && (one.beyond, one.still, one.rolled) == (other.beyond, other.still, other.rolled)
        }

        func hash(into hasher: inout Hasher) { hasher.combine([tip, tail, time ?? -1, wind, ahead]) }
    }

    /// The part that is there now. The silk itself moves along the way: its fibres hang on the tip (`SilkPoint.turn`).
    func drawn(_ pull: Pull) -> SilkWay {
        guard points.count > 2, pull.tip > 1e-4, pull.tail < 1.02 else { return SilkWay(points: []) }
        let last = pull.tip >= 1 ? points.count - 1 : max((share.firstIndex { $0 > pull.tip } ?? points.count) - 1, 0), isOnItsWay = last < points.count - 1
        // Exactly as far as it has come, so it does not go in jerks.
        let over = isOnItsWay ? (pull.tip - share[last]) / max(share[last + 1] - share[last], 1e-9) : 0
        let end = isOnItsWay ? gone[last] + (gone[last + 1] - gone[last]) * over : gone[last]
        let atTip = isOnItsWay ? turns[last] + (turns[last + 1] - turns[last]) * over : turns[last]
        let hangs = pull.held.map { turns[min(max($0, 0), turns.count - 1)] } ?? atTip
        let turned = hangs + (pull.tail + pull.ahead) * turns[turns.count - 1] - pull.rolled
        var made = (0...last).map { index -> SilkPoint in
            var point = swung(index, pull)
            point.turn = turns[index] - turned
            return point
        }
        if isOnItsWay {
            var tip = made[last].mixed(with: swung(last + 1, pull), over)
            tip.turn = -pull.tail * turns[turns.count - 1]
            made.append(tip)
            // The last few points before it is there: what remains is the silk's own end.
            let thin = (34 + 2.2 * tip.width) * min(max((gone[gone.count - 1] - end) / 24, 0.02), 1)
            for index in made.indices { made[index].width *= 0.06 + 0.94 * pow(min(max((end - (index > last ? end : gone[index])) / thin, 0), 1), 0.6) }
        }
        if pull.ahead > 0 { casts(&made, pull.ahead) }
        if pull.tail > 0 {
            for index in made.indices {
                let left = VoyageGlobe.smooth(share[min(index, last)], pull.tail - 0.001, pull.tail + 0.07)
                made[index].alpha *= Self.veil(left)
                made[index].width *= 0.4 + 0.6 * left
            }
        }
        return SilkWay(points: made)
    }

    /// Only what lies between the tip that runs ahead and the near end is there yet.
    private func casts(_ made: inout [SilkPoint], _ ahead: Double) {
        guard ahead < 1, let first = share.firstIndex(where: { $0 > ahead }), first > 0, first < made.count else { return made = [] }
        let over = (ahead - share[first - 1]) / max(share[first] - share[first - 1], 1e-9), from = gone[first - 1] + (gone[first] - gone[first - 1]) * over
        made[first - 1] = made[first - 1].mixed(with: made[first], over)
        let thin = 30 + 3.4 * made[first].width
        for index in first..<made.count {
            let share = (gone[index] - from) / thin
            guard share < 1 else { break }
            made[index].width *= 0.05 + 0.95 * pow(max(share, 0), 0.62)
        }
        made[first - 1].width *= 0.05
        made.removeFirst(first - 1)
    }

    /// One point of it as it swings now.
    private func swung(_ index: Int, _ pull: Pull) -> SilkPoint {
        var point = points[index]
        guard let time = pull.time else { return point }
        // Counted from its end, which stays where it is, however long the rest of the way is by now.
        let left = gone[gone.count - 1] - gone[index], held = 1 - pull.still * (1 - VoyageGlobe.smooth(left, 70, 190))
        let swing = Self.swing(width: point.width, since: pull.since(share[index]), gone: -left - pull.beyond, time: time) * pull.wind * held
        let before = points[max(index - 3, 0)], after = points[min(index + 3, points.count - 1)]
        let along = SIMD2(after.x - before.x, after.y - before.y), long = max(hypot(along.x, along.y), 1e-6)
        point.x -= along.y / long * swing
        point.y += along.x / long * swing
        return point
    }

    /// Across its way, in points: much right behind the tip and close by the person, then it only breathes; hardly any far away.
    private static func swing(width: Double, since: Double, gone: Double, time: Double) -> Double {
        // From the thin end to the near one without a step, else one sees the silk jump there.
        let most = 0.10 * width + (0.85 * pow(width, 0.78) - 0.10 * width) * VoyageGlobe.smooth(width, 2.6, 6), whole = 2 * Double.pi
        return most * (1.5 * exp(-since / 0.95) * sin(whole * since / 1.7) + 0.34 * sin(whole * (time / 4.6 + gone / 460))
            + 0.16 * sin(whole * (time / 2.9 - gone / 240 + 0.3)))
    }

    /// Many fibres lie on each other: so solid is each of them, for the whole silk to be `solid`.
    static func veil(_ solid: Double, fibres: Double = 9) -> Double {
        guard solid < 1 else { return 1 }
        let each = 1 - pow(1 - min(max(solid, 0), 0.995), 1 / fibres)
        return each + (1 - each) * VoyageGlobe.smooth(solid, 0.72, 1)
    }
}
#endif
