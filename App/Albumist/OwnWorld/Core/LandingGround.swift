#if ALBUMIST_OWNER
import Foundation

/// The heights of the landscape just as it is drawn, and where its water is (A272): what a photo's edge of the sky is laid along. Three layers, finer
/// near the photo and coarser far away, as the rules were learned.
struct LandingGround: Sendable {
    /// Square cells in the landscape's own metres, the first row in the north.
    struct Layer: Sendable {
        let count: Int
        /// Metres from one cell to the next.
        let step: Double
        /// Its middle: metres to the east and to the north.
        let east: Double
        let north: Double
        let heights: [Float]
        /// 1: water. Empty: not known in this layer.
        var water: [UInt8] = []

        var isRight: Bool { count > 1 && step > 0 && heights.count == count * count && (water.isEmpty || water.count == count * count) }

        /// How far a place lies inside it, in metres; below 0 outside.
        func inside(_ place: SIMD2<Double>) -> Double {
            Double(count - 1) / 2 * step - max(abs(place.x - east), abs(place.y - north))
        }

        func height(_ place: SIMD2<Double>) -> Double {
            let column = (place.x - east) / step + Double(count - 1) / 2, row = (north - place.y) / step + Double(count - 1) / 2
            let left = max(0, min(count - 2, Int(column))), top = max(0, min(count - 2, Int(row)))
            let across = Float(max(0, min(1, column - Double(left)))), down = Float(max(0, min(1, row - Double(top)))), at = top * count + left
            let upper = heights[at] * (1 - across) + heights[at + 1] * across
            let lower = heights[at + count] * (1 - across) + heights[at + count + 1] * across
            return Double(upper * (1 - down) + lower * down)
        }

        func isWater(_ place: SIMD2<Double>) -> Bool {
            let column = Int(((place.x - east) / step + Double(count) / 2).rounded(.down))
            let row = Int(((north - place.y) / step + Double(count) / 2).rounded(.down))
            return water[max(0, min(count - 1, row)) * count + max(0, min(count - 1, column))] != 0
        }

        /// Coarser by a whole number: every cell the mean of `times` x `times`.
        func coarser(_ times: Int) -> Layer {
            let size = count / times
            var means = [Float](repeating: 0, count: size * size)
            for row in 0..<(size * times) {
                for column in 0..<(size * times) { means[row / times * size + column / times] += heights[row * count + column] }
            }
            let share = 1 / Float(times * times), rest = Double(count - size * times) / 2 * step
            return Layer(count: size, step: step * Double(times), east: east - rest, north: north + rest, heights: means.map { $0 * share })
        }
    }

    /// About 30 m a cell, 120 m and 360 m.
    let near: Layer
    let middle: Layer
    let wide: Layer
    /// Where the water is, as fine as 10 m.
    let shore: Layer

    /// So far around a photo each layer has to reach.
    static let reach = (near: 7_500.0, middle: 31_000.0, wide: 50_000.0, shore: 2_500.0)

    /// The skyline from here is a whole one: a photo at the landscape's edge would be laid along the edge of the maps.
    func holds(_ place: SIMD2<Double>) -> Bool {
        near.inside(place) >= Self.reach.near && middle.inside(place) >= Self.reach.middle && wide.inside(place) >= Self.reach.wide
    }

    private func height(_ place: SIMD2<Double>, _ distance: Double) -> Double {
        (distance < Self.reach.near ? near : distance < Self.reach.middle ? middle : wide).height(place)
    }

    // MARK: From one place

    /// The skyline from one height of the eye, in metres above the sea.
    struct View: Sendable {
        let eye: Double
        let skyline: LandingSkyline
    }

    /// The skylines a photo with mountains is laid along: from the ground, and from as high as the phone says if that can be.
    func mountains(at place: SIMD2<Double>, altitude: Double?) -> [View] {
        guard holds(place) else { return [] }
        let ground = near.height(place)
        var eyes = [ground + 2]
        if let altitude, 6 < altitude - ground, altitude - ground < 200 { eyes.append(altitude) }
        return zip(skylines(at: place, eyes: eyes), eyes).map { View(eye: $1, skyline: $0) }
    }

    /// The same for a photo with water, with what is water and what land below the horizon.
    func coast(at place: SIMD2<Double>, altitude: Double?) -> [View] {
        guard holds(place), shore.inside(place) >= Self.reach.shore, !shore.water.isEmpty else { return [] }
        let ground = near.height(place), rays = Self.shoreRays(place, self)
        let level = rays.level ?? ground, foot = max(ground, level)
        var eyes = [foot + 1.8]
        if let altitude, 6 < altitude - foot, altitude - foot < 250 { eyes.append(altitude) }
        return zip(skylines(at: place, eyes: eyes), eyes).map { skyline, eye in
            View(eye: eye, skyline: LandingSkyline(up: skyline.up, far: skyline.far, shore: rays.steps(eye: eye, level: level)))
        }
    }

    /// The distances that are looked at: every 25 m near by, ever farther apart far away.
    private static let distances: [Double] = {
        func spread(_ from: Double, _ till: Double, _ count: Int) -> [Double] {
            (1..<count).map { from * pow(till / from, Double($0) / Double(count - 1)) }
        }
        return Array(stride(from: 40, to: 2_000, by: 25)) + spread(2_000, 7_500, 120) + spread(7_500, 31_000, 140) + spread(31_000, 108_000, 110)
    }()

    private func skylines(at place: SIMD2<Double>, eyes: [Double]) -> [LandingSkyline] {
        // How far the earth bends away below the line of sight, the air's bending taken off.
        let drops = Self.distances.map { $0 * (1 - 0.13) / (2 * 6_371_000) }
        var ups = eyes.map { _ in [Float]() }, fars = ups
        for number in 0..<LandingSkyline.directions {
            let angle = Double(number) * .pi / 1_800, way = SIMD2(sin(angle), cos(angle))
            var best = eyes.map { _ in -Double.infinity }, far = eyes.map { _ in 0.0 }
            for (index, distance) in Self.distances.enumerated() {
                let point = place + way * distance
                guard distance < Self.reach.wide || wide.inside(point) >= 0 else { break }
                let height = height(point, distance)
                for (each, eye) in eyes.enumerated() {
                    let slope = (height - eye) / distance - drops[index]
                    if slope > best[each] { (best[each], far[each]) = (slope, distance) }
                }
            }
            for each in eyes.indices {
                ups[each].append(Float(atan(best[each]) * 180 / .pi))
                fars[each].append(Float(far[each]))
            }
        }
        return eyes.indices.map { LandingSkyline(up: ups[$0], far: fars[$0]) }
    }

    // MARK: Water and land below the horizon

    private struct ShoreRays {
        /// For every half degree of direction, at every distance.
        var water: [Bool] = []
        var heights: [Double] = []
        /// The water's own height near by, if there is enough of it.
        var level: Double?

        /// Every 6 m up to 300 m, then every 20 m.
        static let distances: [Double] = Array(stride(from: 6, to: 300, by: 6)) + Array(stride(from: 300, to: 2_500, by: 20))

        /// Water (1) or land (0) where the line of sight meets the ground at each of the steps below the horizon; hidden counts as land.
        func steps(eye: Double, level: Double) -> [Int8] {
            let above = max(1.5, eye - level), count = Self.distances.count
            let places = LandingSkyline.steps.map { step in
                let meets = above / tan(-step * .pi / 180)
                return min(Self.distances.firstIndex { $0 >= meets } ?? count, count - 2)
            }
            var result: [Int8] = []
            for direction in 0..<720 {
                var highest = -Double.infinity, tops: [Double] = []
                for (index, distance) in Self.distances.enumerated() {
                    let at = direction * count + index, height = water[at] ? min(heights[at], level) : heights[at]
                    let up = atan((height - eye) / distance) * 180 / .pi
                    highest = max(highest, distance < 45 ? min(up, -2) : up)
                    tops.append(highest)
                }
                for (number, step) in LandingSkyline.steps.enumerated() {
                    result.append(tops[places[number]] <= step + 0.4 && water[direction * count + places[number]] ? 1 : 0)
                }
            }
            return result
        }
    }

    private static func shoreRays(_ place: SIMD2<Double>, _ ground: LandingGround) -> ShoreRays {
        var rays = ShoreRays(), close: [Double] = []
        for direction in 0..<720 {
            let angle = Double(direction) * .pi / 360, way = SIMD2(sin(angle), cos(angle))
            for distance in ShoreRays.distances {
                let point = place + way * distance, water = ground.shore.isWater(point), height = ground.near.height(point)
                rays.water.append(water)
                rays.heights.append(height)
                if water, distance < 900 { close.append(height) }
            }
        }
        if close.count > 30 { rays.level = LandingNumbers.median(close) }
        return rays
    }
}

extension LandingGround {
    /// How the landscape writes heights into its pictures (`h….webp`): red and green are one number of 16 bits, blue tells the water from the land.
    struct Code: Sendable {
        /// Metres a step, and the height of 0.
        let step: Double
        let zero: Double
        /// With a sea: the number of its level, and the finer steps below it.
        let sea: (number: Double, step: Double)?

        /// From the landscape's own `angaben.json`.
        init?(step: Double, zero: Double, sea: [Double]?) {
            guard step > 0, zero.isFinite else { return nil }
            self.step = step
            if let sea {
                guard sea.count == 2, sea[0] > 0, sea[1] > 0 else { return nil }
                self.sea = (sea[0], sea[1])
                self.zero = zero - sea[0] * step
            } else {
                self.sea = nil
                self.zero = zero
            }
        }

        /// The surface: the sea lies at 0, whatever its ground does.
        func height(red: UInt8, green: UInt8) -> Float {
            let number = Double(red) * 256 + Double(green)
            if let sea { return number < sea.number ? 0 : Float(max(0, number * step + zero)) }
            return Float(number * step + zero)
        }

        /// - Parameter rgba: four bytes a cell, row by row from the north west.
        func layer(rgba: UnsafeBufferPointer<UInt8>, count: Int, step cell: Double, middle: SIMD2<Double>) -> Layer? {
            guard count > 1, rgba.count == count * count * 4 else { return nil }
            var heights = [Float](), water = [UInt8]()
            heights.reserveCapacity(count * count)
            water.reserveCapacity(count * count)
            for at in stride(from: 0, to: rgba.count, by: 4) {
                heights.append(height(red: rgba[at], green: rgba[at + 1]))
                water.append(rgba[at + 2] >= 128 ? 1 : 0)
            }
            return Layer(count: count, step: cell, east: middle.x, north: middle.y, heights: heights, water: water)
        }
    }

    /// From the landscape's rings of maps, any order. Nothing if one of the three layers is missing.
    init?(rings: [Layer]) {
        let rings = rings.filter(\.isRight).sorted { $0.step < $1.step }
        guard let near = rings.first(where: { (15...40).contains($0.step) }), let wide = rings.last, wide.step <= 360,
              let middle = rings.first(where: { $0.step >= near.step && $0.inside(SIMD2($0.east, $0.north)) >= 1.2 * Self.reach.middle }),
              let shore = rings.first(where: { (8...20).contains($0.step) && !$0.water.isEmpty }) else { return nil }
        self.near = near
        self.middle = middle.coarser(max(1, Int((120 / middle.step).rounded())))
        self.wide = wide.coarser(max(1, Int((360 / wide.step).rounded())))
        self.shore = shore
    }
}
#endif
