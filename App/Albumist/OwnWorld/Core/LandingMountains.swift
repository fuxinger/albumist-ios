#if ALBUMIST_OWNER
import Foundation

/// Which way a photo with mountains looks (A272): the edge of its sky laid along the landscape's skyline, all the way round. Known are the
/// place, the lens and how the phone was held; the direction is looked for, and with it a small mistake in how it was held.
struct LandingMountains: Sendable {
    /// Where the sky ends in one column of the photo, in lengths of its long side from its middle.
    struct Point: Hashable, Sendable {
        let x: Double
        let y: Double
        /// How much it counts: a mountain's edge counts wholly, a person's not at all.
        let weight: Double
        /// What stands there may stand before the skyline and hide it: the skyline is at most this high.
        let hides: Bool
    }

    /// In the order of `LandingPicture.Kind`.
    static let weights: [Double] = [0, 0.35, 0.5, 1, 0.6, 0.9, 0, 0.4]
    private static let hiding: Set<LandingPicture.Kind> = [.sky, .building, .tree, .front, .other]

    let camera: LandingCamera
    let points: [Point]

    /// Nothing if less than a third of the photo shows where its sky ends.
    init?(_ picture: LandingPicture, sky: LandingPicture.Sky, camera: LandingCamera) {
        guard sky.hangs else { return nil }
        let columns = picture.columns, long = picture.long
        points = columns.compactMap { column in
            guard let edge = picture.edge(in: column, of: sky, hanging: true) else { return nil }
            let kind = picture.kind(below: edge, in: picture.column(column))
            return Point(x: (Double(column) + 0.5 - Double(picture.width) / 2) / long, y: (Double(edge) - Double(picture.height) / 2) / long,
                         weight: Self.weights[kind.rawValue], hides: Self.hiding.contains(kind))
        }
        self.camera = camera
        guard Double(points.count) > 0.3 * Double(columns.count) else { return nil }
    }

    // MARK: Laying the edge along the skyline

    /// How well the photo fits one direction.
    struct Fit: Hashable, Sendable {
        var direction = 0.0
        /// 0: every point lies on the skyline.
        var cost = 0.0
        /// How far the phone's own word about its tilt had to be mended, in degrees.
        var pitch = 0.0
        var roll = 0.0
        /// How far each point lies above the skyline.
        var off: [Double] = []
    }

    /// How freely the tilt may be mended.
    private struct Freedom {
        var pitch = 1.5
        var roll = 1.5
        /// A mistake that is already known.
        var known = LandingCamera(pitch: 0, roll: 0, focal: 1)
    }

    /// A point as seen from the place, with what it needs again and again.
    private struct Ray {
        let aside: Double
        let up: Double
        let along: Double
        let across: Double
        let weight: Double
        let hides: Bool
    }

    private static let cap = 1.2

    private static func fits(_ rays: [Ray], _ directions: [Double], on skyline: LandingSkyline, freedom: Freedom) -> [Fit] {
        let whole = rays.reduce(0) { $0 + $1.weight }, hold = 0.02 * max(whole, 1e-3)
        let first = hold / (freedom.pitch * freedom.pitch), second = hold / (freedom.roll * freedom.roll)
        var rest = [Double](repeating: 0, count: rays.count), oneSided = [Bool](repeating: false, count: rays.count)
        return directions.map { direction in
            for (number, ray) in rays.enumerated() {
                let at = LandingSkyline.number(direction + ray.aside)
                rest[number] = ray.up - Double(skyline.up[at]) - freedom.known.roll * ray.across
                oneSided[number] = ray.hides || skyline.far[at] < 350
            }
            var pitch = 0.0, roll = 0.0
            for _ in 0..<6 {
                var aa = first, ab = 0.0, bb = second, ar = 0.0, br = 0.0
                for (number, ray) in rays.enumerated() {
                    let off = rest[number] - pitch * ray.along - roll * ray.across, part = off / 0.35
                    let weight = oneSided[number] && off > 0.35 ? ray.weight * 0.02 : ray.weight / (1 + part * part)
                    aa += weight * ray.along * ray.along
                    ab += weight * ray.along * ray.across
                    bb += weight * ray.across * ray.across
                    ar += weight * ray.along * rest[number]
                    br += weight * ray.across * rest[number]
                }
                let size = aa * bb - ab * ab
                pitch = max(-3.5, min(3.5, (ar * bb - br * ab) / size))
                roll = max(-3.5, min(3.5, (br * aa - ar * ab) / size))
            }
            var cost = 0.0
            for (number, ray) in rays.enumerated() {
                let off = rest[number] - pitch * ray.along - roll * ray.across, far = min(abs(off), cap)
                cost += ray.weight * (oneSided[number] && off > 0 ? min(far, 0.55 * cap) : far)
            }
            return Fit(direction: direction, cost: cost / whole, pitch: pitch, roll: roll)
        }
    }

    private static func least(_ fits: [Fit]) -> Fit { fits.dropFirst().reduce(fits[0]) { $1.cost < $0.cost ? $1 : $0 } }

    private static func rays(_ points: [Point], _ camera: LandingCamera) -> [Ray] {
        points.map { point in
            let look = camera.look(x: point.x, y: point.y), aside = look.aside * .pi / 180
            return Ray(aside: look.aside, up: look.up, along: cos(aside), across: sin(aside), weight: point.weight, hides: point.hides)
        }
    }

    // MARK: The best direction

    /// What one half of the photo says alone.
    struct Half: Hashable, Sendable {
        var off = 9.0
        var cost = 9.0
    }

    /// The best direction of the full circle, and what tells whether it is the right one.
    struct Answer: Hashable, Sendable {
        var fit = Fit()
        /// The best cost more than 12 degrees away from it.
        var next = 0.0
        /// How far the points that count lie off the skyline, the middle one of them.
        var middle = 9.0
        /// The part of the points that stand on mountains and ground.
        var firm = 0.0
        /// How uneven the skyline is there: a straight one fits everywhere.
        var relief = 0.0
        var far = 0.0
        var left = Half()
        var right = Half()
    }

    func answer(on skyline: LandingSkyline) -> Answer? {
        guard points.reduce(0, { $0 + $1.weight }) >= 8, points.count >= 12 else { return nil }
        let rays = Self.rays(points, camera)
        let round = Self.fits(rays, (0..<720).map { Double($0) / 2 }, on: skyline, freedom: Freedom()), rough = Self.least(round)
        var answer = Answer()
        answer.next = round.filter { LandingSkyline.apart($0.direction, rough.direction) > 12 }.map(\.cost).min() ?? 0
        answer.fit = Self.least(Self.fits(rays, (0...30).map { rough.direction - 1.5 + Double($0) / 10 }, on: skyline, freedom: Freedom()))
        let best = answer.fit
        let heights = rays.map { Double(skyline.up[LandingSkyline.number(best.direction + $0.aside)]) }
        answer.fit.off = rays.indices.map { rays[$0].up - heights[$0] - best.pitch * rays[$0].along - best.roll * rays[$0].across }
        let firm = rays.indices.filter { rays[$0].weight >= 0.5 }
        if !firm.isEmpty { answer.middle = LandingNumbers.median(firm.map { abs(answer.fit.off[$0]) }) }
        answer.firm = LandingNumbers.mean(rays.map { $0.weight >= 0.9 ? 1 : 0 })
        answer.relief = Self.unevenness(heights, along: rays.map(\.aside))
        answer.far = LandingNumbers.median(rays.map { Double(skyline.far[LandingSkyline.number(best.direction + $0.aside)]) })
        answer.left = half(points.filter { $0.x < 0 }, best, on: skyline)
        answer.right = half(points.filter { $0.x >= 0 }, best, on: skyline)
        return answer
    }

    /// One half of the photo looks for itself, close by and with the tilt as good as fixed.
    private func half(_ points: [Point], _ best: Fit, on skyline: LandingSkyline) -> Half {
        guard points.count >= 12 else { return Half() }
        // A half without one point that counts says nothing: the photo is not sure.
        guard points.contains(where: { $0.weight > 0 }) else { return Half(off: -6, cost: .nan) }
        var level = camera
        // The wrong way round (`mended` takes it off), and the rule below was learned with it. Turned right and learned again, 23 instead of 14 of
        // 3 682 wrong places passed as sure (31.12.2026, Z824): turn it only together with a rule learned from more photos.
        level.pitch += best.pitch
        let freedom = Freedom(pitch: 0.4, roll: 0.15, known: LandingCamera(pitch: 0, roll: best.roll, focal: 1))
        let least = Self.least(Self.fits(Self.rays(points, level), (0...120).map { best.direction - 6 + Double($0) / 10 }, on: skyline, freedom: freedom))
        return Half(off: least.direction - best.direction, cost: least.cost)
    }

    private static func unevenness(_ heights: [Double], along places: [Double]) -> Double {
        let middle = LandingNumbers.mean(places), height = LandingNumbers.mean(heights)
        let across = places.reduce(0) { $0 + ($1 - middle) * ($1 - middle) }
        let slope = across > 0 ? places.indices.reduce(0) { $0 + (places[$1] - middle) * (heights[$1] - height) } / across : 0
        return LandingNumbers.spread(places.indices.map { heights[$0] - height - slope * (places[$0] - middle) })
    }

    // MARK: Sure or not

    static let rule = LandingRule(
        means: [-0.758420452, 0.167548192, -0.196044867, 1.627233542, -0.121491607, -0.52795713, -0.617307102, 1.894750404, 1.055411136, 0.670684176,
                0.783988125],
        spreads: [0.551499673, 0.232002149, 1.873252104, 0.536489388, 0.507976898, 1.167995586, 0.917039677, 1.204943555, 0.885938452, 0.322564936,
                  0.331161932],
        weights: [-0.546813836, 0.374221087, -0.074807358, -0.005025021, -0.279594857, -0.174776422, 0.352772856, -0.099686765, 0.381830714,
                  -0.165529908, -1.811409243, -2.891068739],
        limit: 2.4738237511102685
    )

    /// How sure the answer is; `compass`: what the photo's file says about the direction. Without it, it counts as one that is wrong.
    static func value(_ answer: Answer, compass: Double?) -> Double { numbers(answer, compass: compass).map(rule.value) ?? -.infinity }

    /// What the rule asks about an answer. Nothing if one half of the photo says nothing at all.
    static func numbers(_ answer: Answer, compass: Double?) -> [Double]? {
        let left = answer.left, right = answer.right, cost = answer.fit.cost
        guard !left.cost.isNaN, !right.cost.isNaN else { return nil }
        let most = max(abs(left.off), abs(right.off)), between = abs(left.off - right.off), worse = max(left.cost, right.cost)
        let compass = compass.map { min(LandingSkyline.apart(answer.fit.direction, $0), 60) } ?? 60
        return [
            log(max(cost, 0.05)), log(answer.next / max(cost, 0.05)), log(0.1 + min(between, 6)), log(0.1 + min(most, 6)),
            log(max(min(worse, 3), 0.05)), log(max(min(answer.middle, 3), 0.03)), log(max(answer.relief, 0.05)),
            abs(answer.fit.pitch), abs(answer.fit.roll), answer.firm, compass / 60
        ]
    }
}
#endif
