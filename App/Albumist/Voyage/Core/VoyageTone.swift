#if ALBUMIST_OWNER
import Foundation

/// How a photo is toned, so that the red silk and the warm words glow on it (A299). The draft's photos were toned by hand; the numbers worked out by
/// `VoyageGlance` give them the same within a few hundredths.
struct VoyageTone: Hashable, Sendable {
    /// Its light by this much, its contrast around the middle, its colour.
    var bright = 0.8
    var contrast = 1.1
    var colour = 0.92
    /// A little cooler, as at dusk.
    var tint = SIMD3<Double>(97, 99, 103) / 100

    /// How bright a point is once it is toned, from its light in red, green and blue: the same sum as in `VoyageLightShader`.
    func light(_ point: SIMD3<Double>) -> Double {
        let eye = SIMD3(0.2290, 0.6917, 0.0793), own = (point * eye).sum(), middle = pow(0.18, 1 - contrast)
        let mixed = SIMD3(repeating: own) + (point - SIMD3(repeating: own)) * colour
        func toned(_ part: Double) -> Double { pow(max(part, 0), contrast) * middle * bright }
        return (SIMD3(toned(mixed.x), toned(mixed.y), toned(mixed.z)) * tint * eye).sum()
    }
}

/// One look at a very small picture of a photo (A299): how it is toned, where its far side begins, the shore, the hills, the end of the street, and how
/// dark it has to be under the words.
struct VoyageGlance: Hashable, Sendable {
    let tone: VoyageTone
    /// Where the ground or the water ends and the far side begins, at equal distances from left to right, in shares of its height; empty: nowhere.
    let horizon: [Double]
    /// How far down from its top there is only sky, at equal distances from left to right, in shares of its height: 0 where there is none.
    let sky: [Double]
    /// For each row how bright its bright parts are, toned.
    let lights: [Double]

    static let columns = 48
    static let rows = 120
    private static let parts = 12

    /// `picture`: red, green, blue, whatever, for each point, row after row, `columns` times `rows`, as the screen shows them.
    init?(of picture: [UInt8]) {
        let count = Self.columns * Self.rows
        guard picture.count == count * 4 else { return nil }
        var light = 0.0, grey = [Double](repeating: 0, count: count), colours = [SIMD3<Double>](repeating: .zero, count: count)
        for point in 0..<count {
            let here = SIMD3(Double(picture[point * 4]), Double(picture[point * 4 + 1]), Double(picture[point * 4 + 2])) / 255
            colours[point] = SIMD3(pow(here.x, 2.2), pow(here.y, 2.2), pow(here.z, 2.2))
            light += (colours[point] * SIMD3(0.2126, 0.7152, 0.0722)).sum()
            grey[point] = (here * SIMD3(0.299, 0.587, 0.114)).sum()
        }
        light /= Double(count)
        var tone = VoyageTone()
        tone.bright = min(max(0.30 / (light + 0.11), 0.48), 0.96)
        tone.contrast = 1.10 + 0.12 * VoyageGlobe.smooth(light, 0.3, 0.6)
        self.tone = tone
        (horizon, sky) = (Self.horizon(in: Self.softened(grey)), Self.sky(in: grey))
        // What stands in the middle matters: there the words are.
        let beside = Self.columns / 10
        lights = (0..<Self.rows).map { row in
            let line = (beside..<Self.columns - beside).map { tone.light(colours[row * Self.columns + $0]) }.sorted()
            return line[line.count * 9 / 10]
        }
    }

    /// The brightest row between two heights, in shares of the whole.
    func light(from: Double, until: Double) -> Double {
        let first = min(max(Int(from * Double(Self.rows)), 0), Self.rows - 1), last = min(max(Int(until * Double(Self.rows)), first), Self.rows - 1)
        return lights[first...last].max() ?? 0
    }

    /// The sky is soft; what stands under it is full of small things. From the top down to where that begins and goes on.
    private static func sky(in grey: [Double]) -> [Double] {
        let wide = columns / parts
        func at(_ row: Int, _ column: Int) -> Double { grey[row * columns + column] }
        return middles(of: (0..<parts).map { part -> Double in
            let first = part * wide, last = first + wide, beside = max(first - 1, 0)..<min(last, columns - 1)
            let isFull = (0..<rows).map { row -> Bool in
                let across = beside.reduce(0) { $0 + abs(at(row, $1 + 1) - at(row, $1)) } / Double(beside.count)
                let down = row < rows - 1 ? (first..<last).reduce(0) { $0 + abs(at(row + 1, $1) - at(row, $1)) } / Double(wide) : 0
                return (across + down) / 2 > 0.030
            }
            let light = (0..<rows).map { row in (first..<last).reduce(0) { $0 + at(row, $1) } / Double(wide) }
            return Double(Self.sky(isFull, light)) / Double(rows)
        })
    }

    /// The row where the sky ends in one part of its width. `isFull`: small things are in that row; `light`: how bright it is.
    private static func sky(_ isFull: [Bool], _ light: [Double]) -> Int {
        let rows = isFull.count, reach = 6
        func full(from row: Int) -> Int { isFull[row..<min(row + reach, rows)].count { $0 } }
        func next(after row: Int) -> Int { (row..<rows).first { full(from: $0) >= min(4, rows - $0) } ?? rows }
        func middle(_ part: Range<Int>) -> Double { light[part].reduce(0, +) / Double(part.count) }
        var end = next(after: 0)
        while end < rows {
            // A cloud belongs to it: brighter than the sky above it and below it, which are alike, and not tall.
            guard let over = (end..<rows).first(where: { full(from: $0) < 2 }), over - end <= 18, over + reach <= rows else { break }
            let below = middle(over..<over + reach)
            if end > 2 {
                let above = middle(max(end - reach, 0)..<end), cloud = light[end..<max(over, end + 1)]
                guard abs(above - below) <= 0.16, (cloud.max() ?? 0) >= max(above, below) + 0.03, (cloud.min() ?? 0) >= min(above, below) - 0.05 else { break }
            } else if below < 0.3 {
                // At the photo's upper edge it may be anything that hangs in, leaves or a roof: but under it the sky is light.
                break
            }
            let goesOn = next(after: over)
            guard goesOn - over >= 8 else { break }
            end = goesOn
        }
        // Of the rows it was found by, the first one may still be sky.
        return (end..<rows).first { isFull[$0] } ?? end
    }

    /// Each one or the middle one of it and its two neighbours: a single wrong one goes.
    private static func middles(of values: [Double]) -> [Double] {
        values.indices.map { index in
            let around = values[max(0, index - 1)...min(values.count - 1, index + 1)].sorted()
            return around.count == 3 ? around[1] : (around[0] + around[1]) / 2
        }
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
        return middles(of: found)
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
