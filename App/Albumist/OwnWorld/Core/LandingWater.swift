#if ALBUMIST_OWNER
import Foundation

/// Which way a photo with a coast, a lake or a river looks (A272). The far edge of the water makes the tilt exact; the skyline over the water and
/// what is water and what land just below the horizon give the direction, looked for all the way round.
struct LandingWater: Sendable {
    /// One column of the photo as seen from the place, with the tilt mended.
    struct Point: Hashable, Sendable {
        /// Degrees from the camera's direction, and above the horizon.
        var aside: Double
        var up: Double
        var weight: Double
        /// What stands there may hide the skyline.
        var hides: Bool
        /// Nothing but water below the sky.
        var open: Bool
        /// Land that stands on the water.
        var over: Bool
    }

    /// The camera, its tilt mended by the far edge of the water where that is to be seen.
    private(set) var camera: LandingCamera
    /// The far edge of the water lies straight across the photo: its tilt is right, though its direction may not be known.
    private(set) var horizon = false
    /// The part of the photo's columns that show water.
    private(set) var wet = 0.0
    private(set) var points: [Point] = []
    /// The direction of each column, and at each of `LandingSkyline.steps` 1 for water, 0 for land, -1 for neither.
    private var columns: [Double] = []
    /// The sine of each point's `aside`, needed again and again.
    private var sines: [Double] = []
    private var shore: [Int8] = []
    private static let count = LandingSkyline.steps.count
    /// From this part on it is a photo with water.
    static let enough = 0.2

    init?(_ picture: LandingPicture, sky: LandingPicture.Sky, camera: LandingCamera) {
        self.camera = camera
        let all = picture.columns.map { Strip(picture, column: $0) }
        level(all, height: picture.height)
        for strip in all {
            if let point = Self.point(strip, picture, sky: sky, camera: self.camera) { points.append(point) }
            columns.append(self.camera.look(x: strip.x, y: 0).aside)
            shore += Self.shore(strip, camera: self.camera)
        }
        sines = points.map { sin($0.aside * .pi / 180) }
        guard points.count >= 30, points.reduce(0, { $0 + $1.weight }) >= 8 else { return nil }
    }

    // MARK: What the photo shows

    /// One column of the photo.
    private struct Strip {
        let column: Int
        let x: Double
        let height: Int
        let long: Double
        let kinds: LandingPicture.Column
        /// Water, and not the sky's mirror image that the network takes for it.
        let water: [Bool]

        init(_ picture: LandingPicture, column: Int) {
            (self.column, height, long, kinds) = (column, picture.height, picture.long, picture.column(column))
            x = (Double(column) + 0.5 - Double(picture.width) / 2) / picture.long
            let kinds = kinds
            water = (0..<picture.height).map { picture.sky[$0 * picture.width + column] == 0 && kinds.isMost(.water, at: $0) }
        }

        func y(_ row: Int) -> Double { (Double(row) - Double(height) / 2) / long }
    }

    /// A line that many tops of the water share: how many, how high above the horizon, and how it leans.
    private struct Line {
        let share: Double
        let up: Double
        let roll: Double
    }

    /// The highest line that the tops of many columns of water share is the far edge of the water: it lies on the horizon.
    private mutating func level(_ strips: [Strip], height: Int) {
        let looks = strips.compactMap { strip -> LandingCamera.Look? in
            guard Double(strip.water.count(where: { $0 })) > Double(height) * 0.01, let top = strip.water.firstIndex(of: true) else { return nil }
            return camera.look(x: strip.x, y: strip.y(top))
        }
        wet = Double(looks.count) / Double(strips.count)
        guard wet >= Self.enough else { return }
        let sines = looks.map { sin($0.aside * .pi / 180) }, count = Double(looks.count)
        var best: Line?
        for step in 0...70 {
            let roll = -3.5 + Double(step) / 10, tops = looks.indices.map { looks[$0].up - roll * sines[$0] }, sorted = tops.sorted()
            for tenth in 0..<10 {
                let line = LandingNumbers.part(0.5 + Double(tenth) / 20, of: sorted)
                let near = tops.count { abs($0 - line) < 0.2 }, above = tops.count { $0 > line + 0.3 }
                let share = Double(near) / count - 0.25 * Double(above) / count - 0.02 * abs(roll)
                if best.map({ share > $0.share }) ?? true { best = Line(share: share, up: line, roll: roll) }
            }
        }
        guard let best else { return }
        let on = looks.indices.filter { abs(looks[$0].up - best.roll * sines[$0] - best.up) < 0.25 }
        guard Double(on.count) / count > 0.35, Double(on.count) >= 0.15 * Double(strips.count), abs(best.up) < 4 else { return }
        var aa = 0.0, ab = 0.0, bb = 0.0, ar = 0.0, br = 0.0
        for each in on {
            let along = cos(looks[each].aside * .pi / 180), across = sines[each], up = looks[each].up
            (aa, ab, bb) = (aa + along * along, ab + along * across, bb + across * across)
            (ar, br) = (ar + along * up, br + across * up)
        }
        let size = aa * bb - ab * ab
        guard size > 1e-9 else { return }
        horizon = true
        // The sea's horizon lies a little below the level of the eye.
        camera.pitch -= (ar * bb - br * ab) / size + 0.08
        camera.roll += (br * aa - ar * ab) / size
    }

    private static func point(_ strip: Strip, _ picture: LandingPicture, sky: LandingPicture.Sky, camera: LandingCamera) -> Point? {
        guard let edge = picture.edge(in: strip.column, of: sky, hanging: false) else { return nil }
        let kind = picture.kind(below: edge, in: strip.kinds), look = camera.look(x: strip.x, y: strip.y(edge))
        let water = strip.water[edge...].firstIndex(of: true)
        let open = water.map { Double($0 - edge) < max(3, 0.004 * strip.long) } ?? false
        let over = !open && (water.map { abs(camera.look(x: strip.x, y: strip.y($0)).up) < 0.5 } ?? false)
        let stands = [.building, .tree, .mountain, .ground].contains(kind)
        return Point(aside: look.aside, up: look.up, weight: open || over ? 1 : LandingMountains.weights[kind.rawValue],
                     hides: !(open || over && stands || [.mountain, .water, .ground].contains(kind)), open: open, over: over)
    }

    private static func shore(_ strip: Strip, camera: LandingCamera) -> [Int8] {
        let rows = Array(stride(from: 0, to: strip.height, by: 2)), ups = rows.map { camera.look(x: strip.x, y: strip.y($0)).up }
        return LandingSkyline.steps.map { step in
            guard let first = ups.first, let last = ups.last, last <= step, first >= step else { return -1 }
            let row = rows[LandingNumbers.least(ups.map { abs($0 - step) })]
            switch strip.kinds.kind(row..<(row + 1)) {
            case .water: return 1
            case .building, .tree, .mountain, .ground: return 0
            default: return -1
            }
        }
    }

    // MARK: The best direction

    struct Answer: Hashable, Sendable {
        var direction = 0.0
        /// The whole cost, and its two parts: the skyline, and water and land below it.
        var cost = 0.0
        var edge = 0.0
        var shore = 0.0
        /// The best cost more than ten degrees away from it.
        var next = 0.0
        var pitch = 0.0
        var roll = 0.0
        /// How uneven the skyline is there, and from its lowest to its highest point.
        var relief = 0.0
        var height = 0.0
        /// How far the points that hide nothing lie off the skyline, the middle one of them.
        var middle = 9.0
        var open = 0.0
        var over = 0.0
        /// The smaller part of water and land below the horizon.
        var mixed = 0.0
        var far = 0.0
    }

    /// The best direction over the eye's possible heights (`skylines`): standing on the ground, and as high as the phone says.
    func answer(on skylines: [LandingSkyline]) -> Answer? {
        let answers = skylines.filter { !$0.shore.isEmpty }.map(answer(on:))
        return answers.dropFirst().reduce(answers.first) { $1.cost < ($0?.cost ?? .infinity) ? $1 : $0 }
    }

    private var share: Double {
        let water = shore.count { $0 == 1 }, land = shore.count { $0 == 0 }
        return Double(min(water, land)) / Double(max(shore.count, 1))
    }

    private func answer(on skyline: LandingSkyline) -> Answer {
        let mixed = share, weight = min(1, mixed / 0.12) * 0.6
        let round = (0..<720).map { Double($0) / 2 }
        let costs = round.map { cost(Lie(points, $0, on: skyline)) + weight * shoreCost($0, on: skyline) }
        let rough = round[LandingNumbers.least(costs)]
        var answer = Answer()
        answer.mixed = mixed
        answer.next = round.indices.filter { LandingSkyline.apart(round[$0], rough) > 10 }.map { costs[$0] }.min() ?? 0
        let close = (0..<30).map { rough - 1.5 + Double($0) / 10 }, lies = close.map { Lie(points, $0, on: skyline) }
        let shores = close.map { shoreCost($0, on: skyline) }
        let pitches = horizon ? (0..<7).map { -0.3 + Double($0) * 0.1 } : (0..<21).map { -2 + Double($0) * 0.2 }
        let rolls = horizon ? (0..<5).map { -0.2 + Double($0) * 0.1 } : (0..<9).map { -1 + Double($0) * 0.25 }
        let hold = 0.01 * (horizon ? 4 : 0.5)
        answer.cost = .infinity
        for pitch in pitches {
            for roll in rolls {
                for (number, lie) in lies.enumerated() {
                    let edge = cost(lie, pitch: pitch, roll: roll), whole = edge + weight * shores[number] + hold * (pitch * pitch + roll * roll)
                    guard whole < answer.cost else { continue }
                    (answer.cost, answer.edge, answer.shore) = (whole, edge, shores[number])
                    (answer.direction, answer.pitch, answer.roll) = (close[number], pitch, roll)
                }
            }
        }
        measure(&answer, on: skyline)
        return answer
    }

    private func measure(_ answer: inout Answer, on skyline: LandingSkyline) {
        let numbers = points.map { LandingSkyline.number(answer.direction + $0.aside) }, heights = numbers.map { Double(skyline.up[$0]) }
        let (pitch, roll) = (answer.pitch, answer.roll)
        let off = points.indices.filter { !points[$0].hides }.map { each -> Double in
            abs(points[each].up - pitch - roll * sines[each] - heights[each])
        }
        if !off.isEmpty { answer.middle = LandingNumbers.median(off) }
        answer.relief = LandingNumbers.spread(heights)
        answer.height = (heights.max() ?? 0) - (heights.min() ?? 0)
        answer.open = LandingNumbers.mean(points.map { $0.open ? 1 : 0 })
        answer.over = LandingNumbers.mean(points.map { $0.over ? 1 : 0 })
        answer.far = LandingNumbers.median(numbers.map { Double(skyline.far[$0]) })
        answer.direction = (answer.direction + 360).truncatingRemainder(dividingBy: 360)
    }

    /// The photo's points over the skyline in one direction.
    private struct Lie {
        /// How far each point lies above the skyline.
        var off: [Double]
        /// Four times what still counts as lying on it.
        var room: [Double]
        var hides: [Bool]

        init(_ points: [Point], _ direction: Double, on skyline: LandingSkyline) {
            (off, room, hides) = ([], [], [])
            off.reserveCapacity(points.count)
            room.reserveCapacity(points.count)
            hides.reserveCapacity(points.count)
            for point in points {
                let at = LandingSkyline.number(direction + point.aside), height = Double(skyline.up[at])
                off.append(point.up - height)
                room.append(4 * (0.25 + 0.075 * max(0, min(4, height))))
                hides.append(point.hides || skyline.far[at] < 150)
            }
        }
    }

    private func cost(_ lie: Lie, pitch: Double = 0, roll: Double = 0) -> Double {
        var sum = 0.0, whole = 0.0
        for (number, point) in points.enumerated() {
            let off = lie.off[number] - pitch - roll * sines[number]
            let part = min(abs(off) / lie.room[number], 1)
            sum += point.weight * (lie.hides[number] && off > 0 ? min(part, 0.45) : part)
            whole += point.weight
        }
        return sum / whole
    }

    /// The part of what is water in the photo and land here, or the other way round; water and land count the same.
    private func shoreCost(_ direction: Double, on skyline: LandingSkyline) -> Double {
        let water = shore.count { $0 == 1 }, land = shore.count { $0 == 0 }
        guard water + land > 0 else { return 0 }
        let whole = (water > 0 ? 0.5 : 0) + (land > 0 ? 0.5 : 0)
        let weights = [0.5 / Double(max(land, 1)) / whole, 0.5 / Double(max(water, 1)) / whole]
        var sum = 0.0
        for (number, column) in columns.enumerated() {
            let at = LandingSkyline.shoreNumber(direction + column) * Self.count
            for step in 0..<Self.count {
                let seen = shore[number * Self.count + step], real = skyline.shore[at + step]
                if seen >= 0, real >= 0, seen != real { sum += weights[Int(seen)] }
            }
        }
        return sum
    }

    // MARK: Sure or not

    static let rule = LandingRule(
        means: [-0.079105638, -0.369478001, 0.568684462, 0.407957512, 0.404538026, 0.081123904, 0.676251425, -0.41001643, 0.853222359, 0.083600603,
                0.290268967, 0.162862547, 0.796325132],
        spreads: [1.174527617, 0.543527734, 0.238654742, 0.201075196, 0.230582182, 0.09953108, 0.371557277, 1.146104619, 1.025973098, 0.212421761,
                  0.332614629, 0.155836966, 0.32102961],
        weights: [0.128666924, 1.18734675, 0.064058742, -0.251294409, -0.49649482, 0.340253393, -0.417320236, -0.020878217, 0.058636649, 0.212423201,
                  -0.109793949, -0.216027625, -2.095526966, -6.401953301],
        limit: 0
    )

    /// How sure the answer is. `elsewhere`: what the same photo costs at places it was not taken at; it has to fit its own place better.
    static func value(_ answer: Answer, elsewhere: [Double], compass: Double?) -> Double {
        numbers(answer, elsewhere: elsewhere, compass: compass).map(rule.value) ?? -.infinity
    }

    /// What the rule asks about an answer. Nothing without places to compare with.
    static func numbers(_ answer: Answer, elsewhere: [Double], compass: Double?) -> [Double]? {
        guard elsewhere.count >= 3, let least = elsewhere.min() else { return nil }
        let compass = compass.map { min(LandingSkyline.apart(answer.direction, $0), 60) } ?? 60
        return [
            (LandingNumbers.mean(elsewhere) - answer.cost) / (LandingNumbers.spread(elsewhere) + 0.05), log(max(least, 0.03) / max(answer.cost, 0.03)),
            answer.cost, answer.edge, answer.shore, min(answer.next, 1) - answer.cost, min(answer.middle, 1), log(max(answer.relief, 0.02)),
            log(max(answer.height, 0.2)), answer.open, answer.over, answer.mixed, compass / 60
        ]
    }
}
#endif
