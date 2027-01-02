#if ALBUMIST_OWNER
import Foundation

/// The silk between the photo and the earth, while the page is pulled up (`VoyageSink`): where it leaves the ground, and how it hangs in the air (A299).
extension VoyageSink {
    /// As wide as it is on the earth; a little finer where one holds the whole of it.
    static func wide(on globe: VoyageGlobe) -> Double { 2.6 * pow(min(globe.wide, 1), 0.3) }

    /// One end of the silk in the air: where it is, and where it runs there.
    struct Joint {
        var point: SilkPoint
        var heading: SIMD2<Double>
        /// How much of that one sees, 0 to 1: at the earth's rim it runs towards the eye.
        var across = 1.0
        /// 1: in front on the earth; below 0 it lies behind it, and only what stands out over the rim is seen.
        var front = 1.0
        /// The earth's middle and radius on the screen.
        var ball: SIMD3<Double>?
    }

    /// Between the ground and the photo: one bow, which leaves the one and comes into the other just as the silk runs there.
    static func air(_ one: Joint, to other: Joint) -> [SilkPoint] {
        let from = one.point.spot, until = other.point.spot, way = until - from, far = max(hypot(way.x, way.y), 1e-6)
        let (begins, ends) = holds(turned(one.heading, from: way / far) * one.across, turned(way / far, from: other.heading) * other.across)
        let first = from + one.heading * (begins * far * one.across), second = until - other.heading * (ends * far * other.across)
        let count = max(Int(far * (begins + ends + 0.6) / 2.4), 3), ground = one.ball == nil ? other : one
        // It swings a little to both sides, as silk does in still air.
        let line = (until - from) / max(far, 1), beside = SIMD2(-line.y, line.x) * 0.055 * max(far - 20, 0)
        return (1..<count).map { step in
            let share = Double(step) / Double(count), left = 1 - share
            let bow = from * (left * left * left) + first * (3 * left * left * share) + second * (3 * left * share * share) + until * (share * share * share)
            let spot = bow + beside * sin(2 * .pi * share) * pow(sin(.pi * share), 2)
            var made = one.point.mixed(with: other.point, VoyageGlobe.smooth(share, 0, 1))
            (made.x, made.y) = (spot.x, spot.y)
            // Over the ground its shadow parts from it and is lost.
            let high = one.ball == nil ? left : share
            let solid = one.ball == nil ? VoyageGlobe.smooth(share, 0.6, 1) : VoyageGlobe.smooth(share, 0, 0.4)
            made.alpha = one.point.alpha + (other.point.alpha - one.point.alpha) * solid
            (made.casts, made.lifted, made.hidden) = (0.7 * (1 - VoyageGlobe.smooth(high, 0, 0.5)), 9 * high, 0)
            if ground.front < 0, let ball = ground.ball {
                let here = VoyageGlobe.smooth(ground.front + 1.2 * high, -0.15, 0)
                let over = VoyageGlobe.smooth(hypot(spot.x - ball.x, spot.y - ball.y) / max(ball.z, 1), 1, 1.02)
                made.alpha *= here + (1 - here) * over
            }
            return made
        }
    }

    /// How long a bow's two handles have to be that it turns evenly, in shares of the way between its ends (John Hobby's rule for curves, 1986), for the
    /// angles by which it leaves that way and comes back into it.
    private static func holds(_ out: Double, _ back: Double) -> (Double, Double) {
        let (out, back) = (min(max(out, -2.5), 2.5), min(max(back, -2.5), 2.5)), less = (3 - sqrt(5)) / 2
        let uneven = sqrt(2) * (sin(out) - sin(back) / 16) * (sin(back) - sin(out) / 16) * (cos(out) - cos(back))
        return ((2 + uneven) / (1 + (1 - less) * cos(out) + less * cos(back)) / 3, (2 - uneven) / (1 + (1 - less) * cos(back) + less * cos(out)) / 3)
    }

    /// From one direction to another one, in radians.
    private static func turned(_ way: SIMD2<Double>, from other: SIMD2<Double>) -> Double {
        atan2(other.x * way.y - other.y * way.x, (other * way).sum())
    }

    /// Where it runs at a point, over a few points of the screen.
    static func heading(_ points: [SilkPoint], at index: Int) -> SIMD2<Double> {
        var (low, high) = (index, index)
        while high < points.count - 1 || low > 0 {
            if high < points.count - 1 { high += 1 }
            if low > 0 { low -= 1 }
            if hypot(points[high].x - points[low].x, points[high].y - points[low].y) > 4 { break }
        }
        let way = points[high].spot - points[low].spot, far = hypot(way.x, way.y)
        return far > 1e-6 ? way / far : SIMD2(1, 0)
    }

    /// The silk as it lies on the earth, on the screen now: to the photo's place, or on from there.
    struct Ground {
        private let globe: VoyageGlobe
        private let web: [VoyageWeb.Point]
        private let points: [SilkPoint]
        private let isComing: Bool

        init?(_ globe: VoyageGlobe, _ web: [VoyageWeb.Point], _ rise: VoyageRise, isComing: Bool) {
            guard web.count > 2 else { return nil }
            (self.globe, self.web, self.isComing) = (globe.seen(from: -rise.onEarth(0)), web, isComing)
            points = self.globe.way(of: web, width: VoyageSink.wide(on: globe)).points.map { point in
                var made = point
                made.casts = 0.7
                return made
            }
        }

        /// What of it lies there, and where it leaves the ground for the photo, which has it at `hand`: the further back the higher that hangs, and so far
        /// back that it goes up to it forwards. If it had to turn round it would lie across the photo and itself.
        func lying(below hand: SIMD2<Double>) -> ([SilkPoint], Joint) {
            let place = isComing ? points.count - 1 : 0, high = hypot(hand.x - points[place].x, hand.y - points[place].y)
            func turn(_ joint: Joint) -> Double {
                let way = hand - joint.point.spot
                return acos(min(max((way * joint.heading).sum() / max(hypot(way.x, way.y), 1e-6), -1), 1))
            }
            // The first place where it does. Seen softly: while the photo sinks one may come or go, and the silk must not jump.
            var back = max(0.3 * high, 14), good = 0.0
            for _ in 0..<64 where good < 5 {
                good += 0.5 * (1 - VoyageGlobe.smooth(turn(at(back: back).joint), 0.7, 1.9))
                back += high / 40 * exp(-good)
            }
            let near = at(back: back).joint
            var (next, joint) = at(back: back + min(8 + 0.35 * high, 56) * tan(min(turn(near), 2.9) / 2) * near.across)
            // None at all: the whole of it lies the wrong way round. Then it would hook into the ground; it comes out of the distance instead.
            let fits = 1 - VoyageGlobe.smooth(turn(joint), 1.4, 2)
            (joint.point.alpha, joint.across) = (joint.point.alpha * fits, joint.across * fits)
            if !isComing { joint.heading = -joint.heading }
            let lies = (isComing ? points[..<next] : points[next...]).map { point in
                var made = point
                made.alpha *= fits
                return made
            }
            return (isComing ? lies + [joint.point] : [joint.point] + lies, joint)
        }

        /// So far before the photo's place, or behind it where it goes on, in points of the screen as if the earth were flat: the next point of it, and how
        /// it lies there, running towards that place.
        private func at(back far: Double) -> (next: Int, joint: Joint) {
            let along = isComing ? web[web.count - 1].along - far / globe.radius : web[0].along + far / globe.radius
            let next = max(web.firstIndex { $0.along > along } ?? web.count - 1, 1), one = points[next - 1], other = points[next]
            let long = max(web[next].along - web[next - 1].along, 1e-9), share = min(max((along - web[next - 1].along) / long, 0), 1)
            let runs = VoyageSink.heading(points, at: next - 1) * (1 - share) + VoyageSink.heading(points, at: next) * share
            var joint = Joint(point: one.mixed(with: other, share), heading: runs / max(hypot(runs.x, runs.y), 1e-6) * (isComing ? 1 : -1))
            joint.across = VoyageGlobe.smooth(hypot(other.x - one.x, other.y - one.y) / (long * globe.radius), 0, 0.5)
            (joint.front, joint.ball) = (globe.sight(on: web[next].place).front, SIMD3(globe.centre.x, globe.centre.y, globe.radius))
            return (next, joint)
        }
    }
}
#endif
