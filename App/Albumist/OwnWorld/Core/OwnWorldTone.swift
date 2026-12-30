#if ALBUMIST_OWNER
import Foundation

/// How the landscape's colours turn into the photo's before it arises out of it. From the same places, drawn and in the photo: water, wood and rock
/// each get their own tone. One number for each colour alone would turn a wood red where the photo's sea is greyer.
struct OwnWorldTone {
    typealias Point = OwnWorldField.Point

    private(set) var gain: [Double]
    private(set) var lift: [Double]
    /// The photo a little back towards the landscape, while it arises.
    private(set) var backGain: [Double]
    private(set) var backLift: [Double]
    private(set) var table: [[Double]]?
    /// How much white stays white: all the more, the more of it the photo knows.
    let white: Double

    init(_ photo: OwnWorldRevealPhoto, over sight: OwnWorldSight, near: [Float]) {
        let all = photo.colours.points.indices, drawn = sight.colours.points, real = photo.colours.points
        let paper = OwnWorldOrder(all.lazy.map { min(real[$0].x, real[$0].y, real[$0].z) }).value(at: 0.9985), bright = min(max((paper - 0.62) / 0.26, 0), 1)
        white = Double(0.8 * bright * bright * (3 - 2 * bright))
        let isLand = all.map { !sight.isSky($0) }, isReal = all.map { photo.kinds.points[$0].x < 0.5 }
        func points(_ mask: [Bool]) -> [Int] {
            let far = all.filter { mask[$0] && !photo.near[$0] }
            return far.count * 20 > mask.count ? far : all.filter { mask[$0] }
        }
        let one = Spread(points(isLand).map { drawn[$0] }), other = Spread(points(isReal).map { real[$0] })
        let share = (0..<3).map { other.width[$0] / one.width[$0] }, middle = min(max(share.reduce(0, +) / 3, 0.5), 1.4)
        let gain = share.map { min(max($0, 0.8 * middle), 1.25 * middle) }
        self.gain = gain
        lift = (0..<3).map { other.mean[$0] - gain[$0] * one.mean[$0] }
        let backGain = (0..<3).map { min(max((0.28 * one.width[$0] + 0.72 * other.width[$0]) / other.width[$0], 0.6), 1.6) }
        self.backGain = backGain
        backLift = (0..<3).map { 0.28 * one.mean[$0] + 0.72 * other.mean[$0] - backGain[$0] * other.mean[$0] }
        // The same place, drawn and in the photo: land in both, without what stands close by and without people.
        let kinds = photo.kinds, both = OwnWorldField(width: kinds.width, height: kinds.height, points: all.map { point in
            Point(repeating: isLand[point] && isReal[point] && near[point] < 0.1 && kinds.points[point].w < 0.45 ? 1 : 0)
        }).worn(1)
        let pairs = all.filter { both.points[$0].x > 0 }
        if pairs.count * 25 > all.count {
            learn(pairs, sight.colours.blurred(8 * OwnWorldReveal.scale).points, photo.colours.blurred(8 * OwnWorldReveal.scale).points)
        }
    }

    /// Means and spreads of red, green and blue.
    private struct Spread {
        let mean: [Double]
        let width: [Double]

        init(_ points: [Point]) {
            let count = Double(max(points.count, 1))
            let mean = (0..<3).map { colour in points.reduce(0) { $0 + Double($1[colour]) } / count }
            self.mean = mean
            width = (0..<3).map { colour in
                (points.reduce(0) { $0 + (Double($1[colour]) - mean[colour]) * (Double($1[colour]) - mean[colour]) } / count).squareRoot() + 0.008
            }
        }
    }

    // MARK: Every colour out of all three

    /// The table that brings the drawn colours nearest to the photo's; a row of greys keeps grey about grey.
    private mutating func learn(_ pairs: [Int], _ drawn: [Point], _ real: [Point]) {
        let count = Double(pairs.count)
        func mean(_ points: [Point]) -> Double { pairs.reduce(0) { $0 + Double(points[$1].x + points[$1].y + points[$1].z) } / 3 / count }
        let light = min(max(mean(real) / max(mean(drawn), 0.001), 0.7), 1.4)
        var left = [[Double]](repeating: [0, 0, 0, 0], count: 4), right = [[Double]](repeating: [0, 0, 0], count: 4)
        func add(_ from: [Double], _ into: [Double], _ weight: Double) {
            for row in 0..<4 {
                for column in 0..<4 { left[row][column] += from[row] * from[column] * weight }
                for column in 0..<3 { right[row][column] += from[row] * into[column] * weight }
            }
        }
        func colours(_ point: Point) -> [Double] { [Double(point.x), Double(point.y), Double(point.z)] }
        for pair in pairs { add(colours(drawn[pair]) + [1], colours(real[pair]), 1) }
        for step in 0..<40 {
            let grey = 0.03 + 0.94 * Double(step) / 39, wanted = min(max(grey * light, 0), 1)
            add([grey, grey, grey, 1], [wanted, wanted, wanted], 0.1 * count / 40)
        }
        for row in 0..<4 {
            left[row][row] += (row < 3 ? 0.006 : 0.002) * count
            if row < 3 { right[row][row] += 0.006 * count * light }
        }
        guard let found = Self.solved(left, right) else { return }
        let table = (0..<3).map { colour in (0..<3).map { found[$0][colour] } }, lift = found[3]
        // The way back: the photo's own colours towards what the landscape then shows.
        let pairs = pairs.map { pair -> (real: [Double], wanted: [Double]) in
            let from = colours(drawn[pair])
            return (colours(real[pair]), (0..<3).map { colour in
                let turned = table[colour][0] * from[0] + table[colour][1] * from[1] + table[colour][2] * from[2] + lift[colour]
                return 0.28 * from[colour] + 0.72 * min(max(turned, 0), 1)
            })
        }
        for colour in 0..<3 {
            let one = pairs.reduce(0) { $0 + $1.real[colour] } / count, other = pairs.reduce(0) { $0 + $1.wanted[colour] } / count
            let own = pairs.reduce(0) { $0 + ($1.real[colour] - one) * ($1.real[colour] - one) } / count
            let together = pairs.reduce(0) { $0 + ($1.real[colour] - one) * ($1.wanted[colour] - other) } / count
            backGain[colour] = min(max(together / (own + 0.0001), 0.8), 1.2)
            backLift[colour] = other - backGain[colour] * one
        }
        (self.table, self.lift) = (table, lift)
    }

    /// Four equations with three right sides; nil where they do not say anything.
    static func solved(_ left: [[Double]], _ right: [[Double]]) -> [[Double]]? {
        var rows = zip(left, right).map { $0 + $1 }
        let count = rows.count
        for step in 0..<count {
            guard let best = (step..<count).max(by: { abs(rows[$0][step]) < abs(rows[$1][step]) }), abs(rows[best][step]) > 1e-9 else { return nil }
            rows.swapAt(step, best)
            let head = rows[step].map { $0 / rows[step][step] }
            rows[step] = head
            for row in 0..<count where row != step {
                let share = rows[row][step]
                rows[row] = zip(rows[row], head).map { $0 - share * $1 }
            }
        }
        return rows.map { Array($0[count...]) }
    }
}
#endif
