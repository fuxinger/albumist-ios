#if ALBUMIST_OWNER
import Foundation

/// A small picture with four numbers at every point, row by row from the top, and the few things `OwnWorldReveal` does with one.
struct OwnWorldField: Hashable, Sendable {
    typealias Point = SIMD4<Float>

    let width: Int
    let height: Int
    var points: [Point]

    init(width: Int, height: Int, points: [Point]) {
        precondition(width > 0 && height > 0 && points.count == width * height)
        (self.width, self.height, self.points) = (width, height, points)
    }

    init(width: Int, height: Int, _ value: (Int, Int) -> Point) {
        (self.width, self.height) = (width, height)
        points = (0..<width * height).map { value($0 % width, $0 / width) }
    }

    subscript(column: Int, row: Int) -> Point { points[row * width + column] }

    func map(_ change: (Point) -> Point) -> OwnWorldField { OwnWorldField(width: width, height: height, points: points.map(change)) }

    /// These rows alone.
    func rows(_ rows: Range<Int>) -> OwnWorldField {
        OwnWorldField(width: width, height: rows.count, points: Array(points[rows.lowerBound * width..<rows.upperBound * width]))
    }

    // MARK: Soft

    /// Out of focus; at the edges as if it went on there mirrored.
    func blurred(_ sigma: Double) -> OwnWorldField {
        guard sigma > 0.3 else { return self }
        // Very soft: half the size says as much, and costs a quarter.
        if sigma > 6, max(width, height) > 8 {
            return sized(max((width + 1) / 2, 1), max((height + 1) / 2, 1)).blurred(sigma / 2).sized(width, height)
        }
        let reach = Int((sigma * 4).rounded(.up)), all = (-reach...reach).map { exp(-Double($0 * $0) / (2 * sigma * sigma)) }, sum = all.reduce(0, +)
        let weights = all.map { Float($0 / sum) }
        let across = Self.mirrored(width, reach), down = Self.mirrored(height, reach)
        var half = points, result = points
        points.withUnsafeBufferPointer { points in
            half.withUnsafeMutableBufferPointer { half in
                for row in 0..<height {
                    for column in 0..<width {
                        var value = Point.zero
                        for (step, weight) in weights.enumerated() { value += points[row * width + across[column + step]] * weight }
                        half[row * width + column] = value
                    }
                }
            }
        }
        half.withUnsafeBufferPointer { half in
            result.withUnsafeMutableBufferPointer { result in
                for row in 0..<height {
                    for column in 0..<width { result[row * width + column] = .zero }
                    for (step, weight) in weights.enumerated() {
                        let from = down[row + step] * width
                        for column in 0..<width { result[row * width + column] += half[from + column] * weight }
                    }
                }
            }
        }
        return OwnWorldField(width: width, height: height, points: result)
    }

    /// For every place from `-reach` on the one inside that it mirrors.
    private static func mirrored(_ count: Int, _ reach: Int) -> [Int] {
        guard count > 1 else { return Array(repeating: 0, count: count + 2 * reach) }
        let turn = 2 * (count - 1)
        return (-reach..<count + reach).map { place in
            let inside = ((place % turn) + turn) % turn
            return inside < count ? inside : turn - inside
        }
    }

    // MARK: Larger and smaller areas

    /// Every point gets the largest numbers within a square of so many points around it.
    func grown(_ reach: Int) -> OwnWorldField { reached(reach) { pointwiseMax($0, $1) } }

    /// And the smallest.
    func worn(_ reach: Int) -> OwnWorldField { reached(reach) { pointwiseMin($0, $1) } }

    private func reached(_ reach: Int, _ pick: (Point, Point) -> Point) -> OwnWorldField {
        guard reach > 0 else { return self }
        let half = OwnWorldField(width: width, height: height) { column, row in
            (max(column - reach, 0)...min(column + reach, width - 1)).reduce(self[column, row]) { pick($0, self[$1, row]) }
        }
        return OwnWorldField(width: width, height: height) { column, row in
            (max(row - reach, 0)...min(row + reach, height - 1)).reduce(half[column, row]) { pick($0, half[column, $1]) }
        }
    }

    // MARK: Another size

    /// Smaller: every point is the mean of what it covers. Larger: in between straight.
    func sized(_ width: Int, _ height: Int) -> OwnWorldField {
        let across = Self.shares(self.width, width), down = Self.shares(self.height, height)
        let half = OwnWorldField(width: width, height: self.height) { column, row in
            across[column].reduce(.zero) { $0 + self[$1.at, row] * $1.share }
        }
        return OwnWorldField(width: width, height: height) { column, row in down[row].reduce(.zero) { $0 + half[column, $1.at] * $1.share } }
    }

    private static func shares(_ count: Int, _ wanted: Int) -> [[(at: Int, share: Float)]] {
        let step = Double(count) / Double(wanted)
        return (0..<wanted).map { place in
            guard step > 1 else {
                let at = min(max((Double(place) + 0.5) * step - 0.5, 0), Double(count - 1)), first = min(Int(at), max(count - 2, 0))
                let part = Float(at - Double(first))
                return count == 1 ? [(0, 1)] : [(first, 1 - part), (first + 1, part)]
            }
            let from = Double(place) * step, till = min(from + step, Double(count))
            return (Int(from)..<min(Int(till.rounded(.up)), count)).map { at in
                (at, Float((min(Double(at + 1), till) - max(Double(at), from)) / (till - from)))
            }
        }
    }
}

/// Numbers put in order, to ask for the one that a share of them lies under.
struct OwnWorldOrder {
    let sorted: [Float]

    init(_ values: some Sequence<Float>) { sorted = values.sorted() }

    /// In between straight; `share` 0 is the smallest, 1 the largest.
    func value(at share: Double) -> Float {
        guard let last = sorted.last else { return 0 }
        let place = min(max(share, 0), 1) * Double(sorted.count - 1), first = Int(place)
        return first + 1 < sorted.count ? sorted[first] + (sorted[first + 1] - sorted[first]) * Float(place - Double(first)) : last
    }

    /// Which share of them is smaller than `value`.
    func share(under value: Float) -> Float {
        var from = 0, till = sorted.count
        while from < till {
            let middle = (from + till) / 2
            if sorted[middle] < value { from = middle + 1 } else { till = middle }
        }
        return Float(from) / Float(max(sorted.count, 1))
    }
}
#endif
