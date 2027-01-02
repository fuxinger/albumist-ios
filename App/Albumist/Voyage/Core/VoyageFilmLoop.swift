#if ALBUMIST_OWNER
import Foundation

/// From one photo to the next (A299): „Die Spitze zieht weiter. Das erste Foto entfernt sich ein wenig. Der Faden gleitet aus ihm heraus, während bereits
/// das nächste aus der Dunkelheit auftaucht“ (Fuchs' script). The silk of the old photo does not leave the screen: its tip runs on into the dark and has the
/// next one there. So for a moment both hang on one thread, in a wide loop under them. Then that is pulled tight: the next photo comes along it, and the
/// silk slides out of the old one.
extension VoyageFilm {
    /// How far that has come.
    struct Loop: Sendable {
        /// The photo that draws back and the one that comes.
        var old: Act
        var next: Act
        var time: Double
        /// 0: the loop's lowest point is still under the screen, 1: it hangs.
        var risen: Double
        /// 0: it hangs loose, 1: it is pulled tight.
        var tight: Double
        /// So much of the silk to the next photo is not there yet: its tip is on the way.
        var ahead: Double
        /// The silk of the old photo goes down at the right; else all of it is the other way round.
        var isRight: Bool { old.lie.side == .right }
    }

    /// The loop from the photo before this one; nil: there is none, or not yet.
    func loop(into number: Int, at time: Double) -> Loop? {
        guard !isCalm, number > 0, acts.indices.contains(number), acts[number].scene.hangs > 0, time >= acts[number].scene.from else { return nil }
        let scene = acts[number].scene, there = scene.from + scene.runs
        return Loop(old: acts[number - 1], next: acts[number], time: time, risen: VoyageTaleScore.softer(time, scene.from + 0.02, there + 0.42),
                    tight: VoyageGlobe.smooth(time, scene.caught - 0.28, scene.caught),
                    ahead: pow(1 - min(max((time - scene.from) / max(scene.runs, 1e-6), 0), 1), 1.7))
    }

    /// There the loop under an old photo goes as it is pulled: down out of the screen.
    func pulled(_ old: Act) -> SIMD2<Double> { SIMD2((old.lie.side == .right ? 0.56 : 0.44) * stage.width, 1.16 * stage.height) }

    /// Where the two photos are meanwhile: the old one above at its silk's side, the next one lower at the other.
    func drawnBack(_ act: Act, at time: Double) -> VoyageLens {
        let back = Self.back(act.scene, at: time), side = act.lie.side == .right ? 1.0 : -1
        return VoyageLens(scale: 1 - 0.50 * back, centre: stage.middle, aside: SIMD2(0.235 * side * stage.width, -0.145 * stage.height) * back)
    }

    /// 0: it stands, 1: it has drawn back and hangs there beside the next one.
    static func back(_ scene: VoyageTaleScore.Scene, at time: Double) -> Double {
        scene.isLooped ? VoyageTaleScore.softer(time, scene.leaves, scene.leaves + 1.05) : 0
    }

    /// Knots of the loop that hangs, as if the old photo were at the right: from where the silk leaves that one down to the lowest point, and from
    /// where it comes to the next one down to there.
    private struct Knots {
        var down: [SilkPoint]
        var low: SilkPoint
        var up: [SilkPoint]
    }

    /// `heading`: how the silk leaves the next photo.
    private func knots(from old: SilkPoint, to next: SilkPoint, heading: SIMD2<Double>) -> Knots {
        let share = stage.width / 402, from = SIMD2(old.x / stage.width, old.y / stage.height)
        func at(_ x: Double, _ y: Double, _ width: Double, _ blur: Double = 0) -> SilkPoint {
            VoyageStage.lit(SilkPoint(x: x * stage.width, y: y * stage.height, width: width * share, blur: blur * share))
        }
        let low = at(min(max(0.525, next.x / stage.width + 0.14), 0.70), 0.858, 17.5, 2.4)
        // In one swing out of the photo and into the round at the bottom.
        let far = low.spot - next.spot, long = 1.15 * hypot(far.x, far.y)
        func swings(_ share: Double) -> SIMD2<Double> {
            let (one, two) = (share * share, share * share * share), starts = heading * long * (two - 2 * one + share), ends = SIMD2(long, 0) * (two - one)
            return next.spot * (2 * two - 3 * one + 1) + low.spot * (3 * one - 2 * two) + starts + ends
        }
        let (one, two) = (swings(0.34), swings(0.67))
        // Where it comes out of the photo further at the side it stays there longer.
        let beside = max(from.x - 0.885, 0)
        return Knots(down: [at((from.x + 0.885) / 2 + 0.02, from.y + (0.60 - from.y) * 0.45, 5), at(0.885 + 0.6 * beside, 0.605, 7.5),
                            at(0.862 + 0.2 * beside, 0.72, 11, 0.4), at(0.735, 0.815, 15, 1.4)],
                     low: low, up: [at(one.x / stage.width, one.y / stage.height, 8.5), at(two.x / stage.width, two.y / stage.height, 14, 1.2)])
    }

    /// The silk on which both photos hang, in two pieces that meet at its lowest point: from its end in the old photo to there, and from its tip in the
    /// next one to there. The old one goes on a little under the other, which begins there clear: so nobody sees a seam.
    struct Hung: Sendable {
        var old: [SilkPoint]
        var next: [SilkPoint]
        /// Where in the old piece the other one begins.
        var seam: Int
        /// What is cut off at the lowest point because it is under the screen anyway: so long that was.
        var beyond: Double

        /// So far one lies under the other, in points of a screen 402 wide.
        static let over = 60.0
    }

    /// `held`: the silk as it lies in the next photo, far away; `near`: from there to the person, as it will lie when that one stands.
    func hung(_ held: [SilkPoint], near: [SilkPoint], in loop: Loop) -> Hung {
        let act = loop.old, seat = seat(of: act, at: loop.time).place
        let was = turned(Self.lying(seated(act.lie.inside, in: seat), act.lie.inside, act.lie.near), loop), inside = turned(held, loop)
        guard let until = inside.last, let last = near.last else { return Hung(old: turned(was, loop), next: held, seam: was.count - 1, beyond: 0) }
        let edge = act.inside - 1, end = outside(was, from: edge), knots = knots(from: was[edge], to: until, heading: Self.heading(inside))
        // The lowest point comes up from where the old silk leaves the screen; pulled, it goes down out of it, and only there it is as thick as later.
        let goes = pulled(act), out = SIMD2(loop.isRight ? goes.x : stage.width - goes.x, goes.y), low = knots.low
        var foot = was[end].mixed(with: low, loop.risen).mixed(with: last, pow(loop.tight, 3))
        let deep = low.spot + (out - low.spot) * loop.tight, goal = was[end].spot + (deep - was[end].spot) * loop.risen
        (foot.x, foot.y) = (goal.x, goal.y)
        var old = goesDown(Array(was[...end]), knots, to: deep, near, loop), next = comesUp(inside, near, knots, from: foot, loop)
        Self.ends(&old, like: foot, from: edge)
        Self.ends(&next, like: foot, from: inside.count - 1)

        // There it goes round, however it comes, and where it leaves the old photo too: no corner. Pulled, it lies around something down there that is as
        // wide as silk needs it, until nobody sees that any more.
        let share = stage.width / 402, pulls = VoyageGlobe.smooth(loop.tight, 0, 0.3), round = loop.tight * (1 - VoyageGlobe.smooth(loop.tight, 0.75, 1))
        let bends = max(pulls, VoyageGlobe.smooth(loop.risen, 0, 0.12) * (1 - 0.3 * VoyageGlobe.smooth(loop.risen, 0.7, 1)))
        old = Self.around(SilkWay.rounded(old, at: edge, over: 130 * bends * share), aside: 32 * share, round, from: edge)
        next = Self.around(next, aside: -32 * share, round, from: inside.count - 1)
        let hangs = 90 + 210 * VoyageGlobe.smooth(loop.risen, 0, 0.15) - 180 * VoyageGlobe.smooth(loop.risen, 0.5, 1)
        let whole = SilkWay.rounded(old + next.reversed().dropFirst(), at: old.count - 1, over: (hangs + (60 - hangs) * pulls) * share)
        var made = Self.parted(whole, at: old.count - 1, over: Hung.over * share)
        (made.old, made.next, made.beyond) = (turned(made.old, loop), turned(made.next, loop), SilkRun(Array(was[end...])).gone.last ?? 0)
        return made
    }

    /// From the old photo down to the lowest point: out of the bow that lay around the words, and straight when it is pulled.
    private func goesDown(_ was: [SilkPoint], _ knots: Knots, to foot: SIMD2<Double>, _ near: [SilkPoint], _ loop: Loop) -> [SilkPoint] {
        let edge = loop.old.inside - 1, rest = Array(was[edge...]), shares = SilkRun(rest).share, thick = pow(loop.tight, 3)
        let hangs = Self.joined(Array(was[...edge]), knots.down + [knots.low] + knots.up.reversed())
        let low = hangs.knots.count > knots.down.count ? hangs.knots[knots.down.count] : hangs.points.count - 1
        let inside = zip(was[...edge], hangs.points[...edge]).map { $0.mixed(with: $1, loop.risen) }
        return inside + zip(rest.indices, Self.spread(Array(hangs.points[edge...low]), at: shares)).dropFirst().map { index, point in
            // Pulled, both pieces are as thick at the same height: it is one thread that goes round something down there.
            var straight = near[Int((shares[index] * Double(near.count - 1)).rounded())]
            straight.width += (was[edge].width - near[0].width) * (1 - shares[index])
            let along = was[edge].spot + (foot - was[edge].spot) * shares[index]
            // Its round goes down with the lowest point, where the other piece begins.
            let sinks = (foot - knots.low.spot) * pow(shares[index], 2)
            let spot = point.spot + sinks + (along - point.spot - sinks) * loop.tight
            var pulls = point.mixed(with: straight, thick)
            (pulls.x, pulls.y) = (spot.x, spot.y)
            return rest[index].mixed(with: pulls, loop.risen)
        }
    }

    /// From the next photo down to the lowest point: a straight line as long as the tip is on its way, then the same round; pulled, it is straight up to
    /// the tip in the photo.
    private func comesUp(_ inside: [SilkPoint], _ near: [SilkPoint], _ knots: Knots, from foot: SilkPoint, _ loop: Loop) -> [SilkPoint] {
        guard let edge = inside.last, let tip = inside.first, var on = knots.down.last else { return inside }
        let rises = zip(knots.up, [0.3, 0.65]).map { knot, share -> SilkPoint in
            var made = knot
            let line = edge.spot + (foot.spot - edge.spot) * share
            (made.x, made.y) = (line.x + (knot.x - line.x) * loop.risen, line.y + (knot.y - line.y) * loop.risen)
            return made
        }
        (on.x, on.y) = (foot.x + on.x - knots.low.x, foot.y + on.y - knots.low.y)
        let comes = Self.joined(inside, rises + [foot, on]), low = comes.knots.count > rises.count ? comes.knots[rises.count] : comes.points.count - 1
        var made = Array(comes.points[..<inside.count])
        made += Self.spread(Array(comes.points[(inside.count - 1)...low]), at: SilkRun(near).share).dropFirst()
        guard loop.tight > 0 else { return made }
        let share = SilkRun(made).share, rests = loop.next.run.share.count == share.count ? loop.next.run.share : share
        made = SilkBends(made, share).drawn((0..<SilkBends.count).map { pow(1 - loop.tight, 1 + 0.3 * Double($0)) }, line: foot.spot - tip.spot,
                                            along: zip(share, rests).map { $0 + ($1 - $0) * loop.tight })
        for (index, point) in near.enumerated().dropFirst() {
            let at = inside.count - 1 + index, spot = made[at].spot
            made[at] = made[at].mixed(with: point, pow(loop.tight, 3))
            (made[at].x, made[at].y) = (spot.x, spot.y)
        }
        return made
    }

    /// A straight leg of the loop ends at its lowest point in a corner. This moves it by `much` of the way to where it ended in a quarter of a round: it
    /// comes down so far beside (`aside`, to the right) and turns in below that point.
    private static func around(_ leg: [SilkPoint], aside: Double, _ much: Double, from edge: Int) -> [SilkPoint] {
        let wide = abs(aside), quarter = wide * .pi / 2, gone = SilkRun(leg).gone
        guard much > 0, let whole = gone.last, let foot = leg.last?.spot, leg.indices.contains(edge), whole - gone[edge] > 2 * quarter else { return leg }
        let long = whole - gone[edge], top = leg[edge].spot, side = foot + SIMD2(aside, 0)
        return zip(leg, gone).enumerated().map { index, pair in
            guard index > edge else { return pair.0 }
            let left = whole - pair.1, turned = max(quarter - left, 0) / wide
            let round = left < quarter ? foot + SIMD2(aside * cos(turned), wide * sin(turned)) : side + (top - side) * ((left - quarter) / (long - quarter))
            let by = (round - foot - (top - foot) * (left / long)) * much
            var made = pair.0
            (made.x, made.y) = (made.x + by.x, made.y + by.y)
            return made
        }
    }

    /// Two pieces out of one: the first goes on a little under the other.
    private static func parted(_ whole: [SilkPoint], at seam: Int, over: Double) -> Hung {
        let gone = SilkRun(whole).gone, from = gone[seam], until = whole.indices.last { gone[$0] - from <= over } ?? seam
        var old = Array(whole[...until]), next = Array(whole[seam...])
        for index in seam...until {
            let far = (gone[index] - from) / over
            old[index].alpha *= SilkRun.veil(1 - VoyageGlobe.smooth(far, 0.7, 1))
            next[index - seam].alpha *= SilkRun.veil(VoyageGlobe.smooth(far, 0, 0.7))
        }
        return Hung(old: old, next: next.reversed(), seam: seam, beyond: 0)
    }

    /// The last point of a piece is as wide, as soft and as light as the one it meets there, and that comes little by little.
    private static func ends(_ points: inout [SilkPoint], like foot: SilkPoint, from edge: Int) {
        guard let last = points.last, points.count > edge + 1 else { return }
        for index in points.indices.dropFirst(edge) {
            let share = pow(Double(index - edge) / Double(points.count - 1 - edge), 3)
            points[index].width += (foot.width - last.width) * share
            points[index].blur += (foot.blur - last.blur) * share
            points[index].light += (foot.light - last.light) * share
        }
    }

    /// Silk as it lies once it has fallen into its bow, in a photo that is somewhere else than on the stage. All of it is right where it leaves the
    /// photo, so it has no corner there; the person's end stays.
    static func lying(_ held: [SilkPoint], _ inside: [SilkPoint], _ near: [SilkPoint]) -> [SilkPoint] {
        guard let edge = held.last, let was = inside.last else { return held + near.dropFirst() }
        let last = Double(max(near.count - 1, 1))
        return held + near.enumerated().dropFirst().map { index, point in
            var made = point
            let along = Double(index) / last, hangs = pow(1 - along, 3) * (1 + 3 * along)
            made.x += (edge.x - was.x) * hangs
            made.y += (edge.y - was.y) * hangs
            return made
        }
    }

    /// Where the light falls while both hang there, the same for both pieces of silk: it runs ahead with the tip, and then stays by the loop.
    func lamp(_ loop: Loop) -> SIMD2<Double> {
        func at(_ x: Double, _ y: Double) -> SIMD2<Double> { SIMD2((loop.isRight ? x : 1 - x) * stage.width, y * stage.height) }
        let scene = loop.next.scene, there = scene.from + scene.runs, runs = at(0.12, 1.03) + (at(0.32, 0.56) - at(0.12, 1.03)) * (1 - loop.ahead)
        return runs + (at(0.56, 0.81) - runs) * VoyageGlobe.smooth(loop.time, there - 0.2, there + 0.35)
    }

    /// The first point that is under the screen with all its width.
    private func outside(_ points: [SilkPoint], from edge: Int) -> Int {
        points.indices.dropFirst(edge).first { points[$0].y - points[$0].width / 2 - points[$0].blur > stage.height } ?? points.count - 1
    }

    private func turned(_ points: [SilkPoint], _ loop: Loop) -> [SilkPoint] {
        guard !loop.isRight else { return points }
        return points.map { point in
            var made = point
            made.x = stage.width - point.x
            return made
        }
    }

    /// A way with points at these shares of it.
    static func spread(_ points: [SilkPoint], at shares: [Double]) -> [SilkPoint] {
        let run = SilkRun(points)
        var index = 0
        return shares.map { aim in
            while index < run.share.count - 2, run.share[index + 1] < aim { index += 1 }
            let long = run.share[index + 1] - run.share[index]
            return run.points[index].mixed(with: run.points[index + 1], min(max((aim - run.share[index]) / max(long, 1e-9), 0), 1))
        }
    }
}
#endif
