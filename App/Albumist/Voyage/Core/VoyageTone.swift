#if ALBUMIST_OWNER
import Foundation

/// What a photo's own light says of it (A299): how it is toned, so that the red silk and the warm words glow on it, and where its far side begins,
/// the shore, the hills, the end of the street. Worked out from a very small picture of it. The draft's photos were toned by hand; these numbers give
/// them the same within a few hundredths.
struct VoyageTone: Hashable, Sendable {
    /// Its light by this much, its contrast around the middle, its colour.
    var bright = 0.8
    var contrast = 1.1
    var colour = 0.92
    /// A little cooler, as at dusk.
    var tint = SIMD3<Double>(0.97, 0.99, 1.03)
    /// Where the ground or the water ends and the far side begins, at equal distances from left to right, in shares of its height; empty: nowhere.
    var horizon: [Double] = []

    static let columns = 48
    static let rows = 120
    private static let parts = 12

    init() {}

    /// `picture`: red, green, blue, whatever, for each point, row after row, `columns` times `rows`, as the screen shows them.
    init?(of picture: [UInt8]) {
        let count = Self.columns * Self.rows
        guard picture.count == count * 4 else { return nil }
        func part(_ point: Int, _ colour: Int) -> Double { Double(picture[point * 4 + colour]) / 255 }
        var light = 0.0, grey = [Double](repeating: 0, count: count)
        for point in 0..<count {
            let red = part(point, 0), green = part(point, 1), blue = part(point, 2)
            light += 0.2126 * pow(red, 2.2) + 0.7152 * pow(green, 2.2) + 0.0722 * pow(blue, 2.2)
            grey[point] = 0.299 * red + 0.587 * green + 0.114 * blue
        }
        light /= Double(count)
        bright = min(max(0.30 / (light + 0.11), 0.48), 0.96)
        contrast = 1.10 + 0.12 * VoyageGlobe.smooth(light, 0.3, 0.6)
        horizon = Self.horizon(in: Self.softened(grey))
    }

    /// The row where the light changes at once right across the photo, and then for each part of its width where exactly.
    private static func horizon(in grey: [Double]) -> [Double] {
        // Three rows below against the three above.
        let last = rows - 5
        var change = [Double](repeating: 0, count: last * columns)
        for row in 0..<last {
            for column in 0..<columns {
                func at(_ below: Int) -> Double { grey[(row + below) * columns + column] }
                change[row * columns + column] = (at(3) + at(4) + at(5) - at(0) - at(1) - at(2)) / 3
            }
        }
        var best = (row: 0, worth: 0.0, sign: 1.0)
        for row in 0..<last {
            let line = change[row * columns..<(row + 1) * columns], sorted = line.sorted()
            let middle = abs(sorted[columns / 2 - 1] + sorted[columns / 2]) / 2
            let up = Double(line.count { $0 > 0.012 }) / Double(columns), down = Double(line.count { $0 < -0.012 }) / Double(columns)
            let usual = exp(-pow((Double(row) + 3) / Double(rows) - 0.5, 2) / (2 * 0.24 * 0.24))
            let worth = middle * min(max((max(up, down) - 0.55) / 0.3, 0), 1) * usual
            if worth > best.worth { best = (row, worth, up > down ? 1 : -1) }
        }
        guard best.worth > 0.03 else { return [] }
        let wide = columns / parts
        let found = (0..<parts).map { part -> Double in
            var most = (row: best.row, change: 0.015)
            for row in max(0, best.row - 8)..<min(last, best.row + 9) {
                let here = change[(row * columns + part * wide)..<(row * columns + (part + 1) * wide)].reduce(0, +) / Double(wide) * best.sign
                let near = here * exp(-pow(Double(row - best.row) / 6, 2))
                if near > most.change { most = (row, near) }
            }
            return Double(most.row + 3) / Double(rows)
        }
        return found.indices.map { index in
            let around = found[max(0, index - 1)...min(parts - 1, index + 1)].sorted()
            return around.count == 3 ? around[1] : (around[0] + around[1]) / 2
        }
    }

    /// Gauss with a width of 0.8 points, first across, then down.
    private static func softened(_ grey: [Double]) -> [Double] {
        let weights = (-2...2).map { exp(-0.5 * pow(Double($0) / 0.8, 2)) }, sum = weights.reduce(0, +)
        func pass(_ values: [Double], _ along: Int, _ count: Int, _ other: Int, _ others: Int) -> [Double] {
            var made = values
            for line in 0..<others {
                for place in 0..<count {
                    made[line * other + place * along] = (-2...2).reduce(0) { all, off in
                        all + values[line * other + min(max(place + off, 0), count - 1) * along] * weights[off + 2] / sum
                    }
                }
            }
            return made
        }
        return pass(pass(grey, 1, columns, columns, rows), columns, rows, 1, columns)
    }
}
#endif
