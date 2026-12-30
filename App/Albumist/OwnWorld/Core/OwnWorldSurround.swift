#if ALBUMIST_OWNER
import Foundation

/// What goes on beyond a photo's edges while the film stands in it: above it the photo's own sky, ever softer sideways and a little darker upwards as
/// real sky is; elsewhere its outermost colours, ever softer. A blurred copy of the photo would give bands, and clouds cut off at its edge.
struct OwnWorldSurround {
    typealias Point = OwnWorldField.Point

    /// The sky in the upper half, the colours beyond the edges in the lower.
    let field: OwnWorldField

    /// The size of each half.
    static let size = (width: 128, height: 288)
    /// It is reckoned at so many points across.
    private static let width = 128

    /// - Parameter above: how much there is above the photo, and below, in the photo's points.
    init(_ photo: OwnWorldRevealPhoto, above: Double) {
        let height = max(photo.colours.height * Self.width / photo.colours.width, 8), scale = Double(Self.width) / Double(photo.colours.width)
        let small = photo.colours.sized(Self.width, height), room = max(Int((above * scale).rounded()), 0)
        let outside = Self.outside(small, room: room)
        let sky = Sky(photo, height: height, room: room)?.field ?? outside
        field = OwnWorldField(width: Self.size.width, height: 2 * Self.size.height,
                              points: sky.sized(Self.size.width, Self.size.height).points + outside.sized(Self.size.width, Self.size.height).points)
    }

    /// The photo with its uppermost and lowest rows gone on, the farther the softer.
    private static func outside(_ small: OwnWorldField, room: Int) -> OwnWorldField {
        let width = small.width, height = small.height, more = room + 40, rows = min(3, height)
        func mean(_ range: Range<Int>) -> [Point] { (0..<width).map { column in range.reduce(.zero) { $0 + small[column, $1] } / Float(rows) } }
        let top = mean(0..<rows), low = mean(height - rows..<height)
        let long = OwnWorldField(width: width, height: height + 2 * more) { column, row in
            row < more ? top[column] : row < more + height ? small[column, row - more] : low[column]
        }
        let soft = [3.0, 9, 18, 30].map(long.blurred), steps = Steps([0, 0.03, 0.08, 0.18, 0.4], [0, 1, 2, 3, 3])
        return OwnWorldField(width: width, height: height + 2 * room) { column, row in
            let off = max(0, room - row, row - room - height + 1), (at, part) = steps.step(Double(off) / Double(width), below: 2)
            return soft[at][column, row + 40] * (1 - part) + soft[at + 1][column, row + 40] * part
        }.map { $0.clamped(lowerBound: .zero, upperBound: .one) }
    }

    /// Which of several ever softer pictures belongs to a distance.
    fileprivate struct Steps {
        let from: [Double]
        let values: [Double]

        init(_ from: [Double], _ values: [Double]) { (self.from, self.values) = (from, values) }

        func step(_ distance: Double, below most: Int) -> (at: Int, part: Float) {
            guard let next = from.firstIndex(where: { $0 > distance }), next > 0 else {
                return distance <= from[0] ? (0, 0) : (most, Float(values[values.count - 1]) - Float(most))
            }
            let share = (distance - from[next - 1]) / (from[next] - from[next - 1])
            let value = values[next - 1] + (values[next] - values[next - 1]) * share, at = min(Int(value), most)
            return (at, Float(value - Double(at)))
        }
    }

    // MARK: The sky

    private struct Sky {
        let field: OwnWorldField

        /// Nil where the photo has none.
        init?(_ photo: OwnWorldRevealPhoto, height: Int, room: Int) {
            let width = OwnWorldSurround.width, all = photo.kinds.points
            // Well within its sky, colour by colour with the share of the sky beside them.
            let sure = all.map { SIMD4<Float>(repeating: $0.x > 0.85 && $0.y > 0.6 ? 1 : 0) }
            let inside = OwnWorldField(width: photo.kinds.width, height: photo.kinds.height, points: sure).worn(3)
            guard inside.points.reduce(0, { $0 + $1.x }) > 0.01 * Float(inside.points.count) else { return nil }
            let own = OwnWorldField(width: inside.width, height: inside.height, points: zip(photo.colours.points, inside.points).map { colour, mask in
                var point = colour * mask.x
                point.w = mask.x
                return point
            }).sized(width, height)
            let wide = Self.wide(own, room: room), top = Top(own)
            let first = max(3, Int((0.07 * Double(height)).rounded()))
            field = OwnWorldField(width: width, height: height + 2 * room) { column, row in
                let above = top.colour(column, distance: Double(max(0, room - row)) / Double(width))
                let share = min(max(Float(row - room) / Float(first), 0), 1), soft = share * share * (3 - 2 * share)
                return (above * (1 - soft) + wide[column, row] * soft).clamped(lowerBound: .zero, upperBound: .one)
            }
        }

        /// The photo's sky with its gaps filled from what lies nearest.
        private static func wide(_ own: OwnWorldField, room: Int) -> OwnWorldField {
            let more = room + 20
            let long = OwnWorldField(width: own.width, height: own.height + 2 * more) { column, row in
                (more..<more + own.height).contains(row) ? own[column, row - more] : .zero
            }
            var sum = [Point](repeating: .zero, count: long.points.count)
            for (sigma, weight) in [(3.0, Float(1)), (10, 0.05), (35, 0.002), (120, 0.00001)] {
                for (point, value) in long.blurred(sigma).points.enumerated() { sum[point] += value * weight }
            }
            let filled = OwnWorldField(width: own.width, height: long.height, points: sum).map { $0 / ($0.w + 1e-12) }
            return filled.rows(20..<20 + own.height + 2 * room)
        }
    }

    /// The sky's uppermost rows, gone on upwards.
    private struct Top {
        /// Ever softer sideways.
        private var soft: [[Point]] = []
        /// How much darker it gets for each of the photo's widths upwards, as a logarithm.
        private var slope = SIMD4<Float>(0.42, 0.30, 0.18, 0)
        /// The clear sky beside the clouds at the edge: where there is enough of it, they end above it.
        private var clear: [Point]?
        private var clearMean = Point.zero
        private var clearShare: Float = 0
        private static let steps = Steps([0, 0.02, 0.06, 0.14, 0.30, 0.60], [0, 1, 2, 3, 4, 5])

        init(_ own: OwnWorldField) {
            let width = own.width, first = max(3, Int((0.07 * Double(own.height)).rounded()))
            let sums = (0..<width).map { column in (0..<first).reduce(Point.zero) { $0 + own[column, $1] } }
            let line = sums.map { sum -> Point in
                var point = sum / (sum.w + 1e-6 * Float(first))
                point.w = 1
                return point * (min(max(sum.w / Float(first), 0), 1) + 0.0001)
            }
            func softly(_ line: [Point], _ sigma: Double, _ least: Float = 0) -> [Point] {
                // Mirrored with its edge.
                let more = min(Int(sigma * 4) + 1, 4 * width), turn = 2 * width
                let long = (-more..<width + more).map { place -> Point in
                    let inside = ((place % turn) + turn) % turn
                    return line[inside < width ? inside : turn - 1 - inside]
                }
                return OwnWorldField(width: long.count, height: 1, points: long).blurred(sigma).points[more..<more + width].map { $0 / ($0.w + least) }
            }
            soft = [2, 5, 11, 24, 50, 90].map { softly(line, $0) }
            learn(own)
            // Clouds at the upper edge end where blue sky stands beside them.
            func blue(_ point: Point) -> Float { (point.z - point.x) / (point.z + 0.001) }
            let most = OwnWorldOrder(own.points.lazy.filter { $0.w > 0.98 }.map(blue)).value(at: 0.9)
            let share = line.map { point -> Float in
                let part = min(max((blue(point / point.w) / max(most, 0.05) - 0.55) / 0.3, 0), 1)
                return part * part * (3 - 2 * part)
            }
            let clear = zip(line, share).map { $0 * $1 }, sum = clear.reduce(.zero, +)
            clearShare = sum.w / max(line.reduce(0) { $0 + $1.w }, 1e-6)
            if clearShare > 0.12, most > 0.12 { (self.clear, clearMean) = (softly(clear, 22, 0.00001), sum / sum.w) }
        }

        /// How the photo's own clear sky gets brighter downwards, within what real sky does.
        private mutating func learn(_ own: OwnWorldField) {
            let rows = max(4, Int((0.6 * Double(own.height)).rounded())), least = slope
            var points = (0..<min(rows, own.height) * own.width).filter { own.points[$0].w > 0.98 }
            var found = SIMD4<Float>.zero
            if points.count > 400 {
                func blue(_ point: Point) -> Float { (point.z - point.x) / (point.z + 0.001) }
                let limit = OwnWorldOrder(points.map { blue(own.points[$0]) }).value(at: 0.55)
                points = points.filter { blue(own.points[$0]) > limit }
                let places = points.map { Float($0 / own.width) / Float(own.width) }, middle = places.reduce(0, +) / Float(max(points.count, 1))
                let spread = places.reduce(0) { $0 + ($1 - middle) * ($1 - middle) }
                if points.count > 200, (spread / Float(points.count)).squareRoot() > 0.01 {
                    for colour in 0..<3 {
                        let lights = points.map { Foundation.log(max(own.points[$0][colour] / own.points[$0].w, 0.02)) }
                        let mean = lights.reduce(0, +) / Float(points.count)
                        found[colour] = zip(places, lights).reduce(0) { $0 + ($1.0 - middle) * ($1.1 - mean) } / spread
                    }
                }
            }
            slope = pointwiseMax(found.clamped(lowerBound: SIMD4(repeating: 0.1), upperBound: SIMD4(repeating: 0.7)), least)
            let mean = (slope.x + slope.y + slope.z) / 3
            slope = slope.clamped(lowerBound: SIMD4(repeating: mean * 0.6), upperBound: SIMD4(repeating: mean * 1.5))
        }

        /// `distance`: above the photo, in its widths.
        func colour(_ column: Int, distance: Double) -> Point {
            let (at, part) = Self.steps.step(distance, below: 4), off = Float(distance)
            var colour = soft[at][column] * (1 - part) + soft[at + 1][column] * part
            if let clear {
                let even = 0.35 + 0.5 * min(max((off - 0.05) / 0.45, 0), 1), whole = min(max((off - 0.02) / 0.26, 0), 1)
                let share = whole * whole * (3 - 2 * whole) * min(1, clearShare / 0.3)
                colour = colour * (1 - share) + (clear[column] * (1 - even) + clearMean * even) * share
            }
            let far = 0.42 * (1 - exp(-off / 0.42))
            return Point(colour.x * exp(-far * slope.x), colour.y * exp(-far * slope.y), colour.z * exp(-far * slope.z), 1)
        }
    }
}
#endif
