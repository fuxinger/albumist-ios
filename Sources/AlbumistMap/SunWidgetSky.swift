import Foundation

/// The sky of a photo for the sun widget (A254, E30-203): the film's own cut (`FilmSkyCut`), and two steps more, as the sun stands in
/// front of everything the cut forgets. Measured on 147 free photos (29.12.2026): behind arches, beside towers and between ropes pieces of
/// sky stayed blue while the rest turned to evening.
struct SunWidgetSky: Sendable {
    let width: Int
    let height: Int
    let colors: [SIMD3<Float>]
    private(set) var sky: [Bool]

    /// How far a forgotten piece may lie from the smooth sky, and how much it may change inside.
    static let near: Float = 0.17
    static let calm: Float = 0.16
    /// Smaller pieces are none; one that reaches below the skyline has to be the sky's very color.
    static let smallest = 60, smallestBelow = 25
    static let veryNear: Float = 0.075

    /// `small`: the photo, `FilmSkyCut.longSide` points long. nil where it has no sky worth a sun, or nothing before it.
    init?(_ small: FilmPixels) {
        let cut = FilmSkyCut(small)
        width = cut.width
        height = cut.height
        colors = cut.colors
        sky = cut.sky
        let share = Double(sky.count { $0 }) / Double(sky.count)
        guard share > 0.02, share < 0.97 else { return nil }
        gather(cut.fitted())
    }

    /// The pieces of sky the cut missed: nearly the smooth sky's color, soft inside, not below the skyline.
    private mutating func gather(_ smooth: [SIMD3<Float>]) {
        let far = zip(colors, smooth).map { $0.off($1) }, change = edges()
        let open = FilmPlane(colors.indices.map { !sky[$0] && far[$0] < Self.near && change[$0] < Self.calm }, width: width, height: height)
            .smallest(1).largest(1)
        let pieces = FilmPieces(open.values.map { $0 > 0.5 }, width: width, height: height)
        var lowest = Array(repeating: 0, count: pieces.sizes.count), away = Array(repeating: Float(0), count: pieces.sizes.count)
        for index in pieces.names.indices where pieces.names[index] > 0 {
            lowest[pieces.names[index]] = max(lowest[pieces.names[index]], index / width + 1)
            away[pieces.names[index]] += far[index]
        }
        let line = skyline(), below = line + height * 12 / 100
        let taken = pieces.sizes.indices.map { piece in
            guard piece > 0, pieces.sizes[piece] > 0 else { return false }
            if pieces.sizes[piece] >= Self.smallest, lowest[piece] <= line + 4 { return true }
            return pieces.sizes[piece] >= Self.smallestBelow && lowest[piece] <= below && away[piece] / Float(pieces.sizes[piece]) < Self.veryNear
        }
        for index in sky.indices where taken[pieces.names[index]] { sky[index] = true }
        sky = FilmPlane(sky, width: width, height: height).largest(1).smallest(1).values.map { $0 > 0.5 }
    }

    /// The height nine of ten columns' sky ends above.
    private func skyline() -> Int {
        let ends = (0..<width).map { x in ((0..<height).last { sky[$0 * width + x] } ?? -1) + 1 }.sorted()
        return ends[min(ends.count * 9 / 10, ends.count - 1)]
    }

    /// How much each point changes to its neighbours, across and down (Sobel), on the slightly softened picture.
    private func edges() -> [Float] {
        var out = Array(repeating: Float(0), count: colors.count)
        for channel in 0..<3 {
            let soft = FilmPlane(width: width, height: height, values: colors.map { $0[channel] }).softened(1).values
            func at(_ x: Int, _ y: Int) -> Float { soft[min(max(y, 0), height - 1) * width + min(max(x, 0), width - 1)] }
            for y in 0..<height {
                for x in 0..<width {
                    let across = at(x + 1, y - 1) + 2 * at(x + 1, y) + at(x + 1, y + 1) - at(x - 1, y - 1) - 2 * at(x - 1, y) - at(x - 1, y + 1)
                    let down = at(x - 1, y + 1) + 2 * at(x, y + 1) + at(x + 1, y + 1) - at(x - 1, y - 1) - 2 * at(x, y - 1) - at(x + 1, y - 1)
                    out[y * width + x] = max(out[y * width + x], abs(across), abs(down))
                }
            }
        }
        return out
    }

    /// The land as a plane: 1 where something stands before the sky.
    var land: FilmPlane { FilmPlane(sky.map { !$0 }, width: width, height: height) }
}

extension FilmPlane {
    /// Softened like a Gaussian of `sigma` points: two boxes whose spread together is as wide.
    func softened(_ sigma: Double) -> FilmPlane {
        // Two boxes of 2r + 1 points spread by 2 * ((2r + 1)^2 - 1) / 12; a box between two sizes is a mix of both.
        let r = ((6 * sigma * sigma + 1).squareRoot() - 1) / 2, whole = Int(r), part = Float(r - Double(whole))
        guard sigma > 0 else { return self }
        let less = blurred(whole)
        guard part > 0.02 else { return less }
        let more = blurred(whole + 1)
        return FilmPlane(width: width, height: height, values: zip(less.values, more.values).map { $0 * (1 - part) + $1 * part })
    }

    /// This plane in another size: the mean of the points each new one covers when smaller, between the neighbours when larger. `x`, `y`,
    /// `across` and `down` cut a part out of it, in its own points.
    func scaled(to columns: Int, _ rows: Int, x: Double = 0, y: Double = 0, across: Double? = nil, down: Double? = nil) -> FilmPlane {
        let stepX = (across ?? Double(width)) / Double(columns), stepY = (down ?? Double(height)) / Double(rows)
        let wide = Self.shares(from: width, to: columns, start: x, step: stepX), high = Self.shares(from: height, to: rows, start: y, step: stepY)
        var half = [Float](repeating: 0, count: columns * height), out = [Float](repeating: 0, count: columns * rows)
        values.withUnsafeBufferPointer { from in
            half.withUnsafeMutableBufferPointer { to in
                for v in 0..<height {
                    for u in 0..<columns {
                        var sum: Float = 0
                        for (offset, share) in wide[u].shares.enumerated() { sum += from[v * width + wide[u].first + offset] * share }
                        to[v * columns + u] = sum
                    }
                }
            }
        }
        half.withUnsafeBufferPointer { from in
            out.withUnsafeMutableBufferPointer { to in
                for v in 0..<rows {
                    for (offset, share) in high[v].shares.enumerated() {
                        let row = (high[v].first + offset) * columns
                        for u in 0..<columns { to[v * columns + u] += from[row + u] * share }
                    }
                }
            }
        }
        return FilmPlane(width: columns, height: rows, values: out)
    }

    /// Which points of a line of `count` each of `parts` new points takes, and how much of each.
    private static func shares(from count: Int, to parts: Int, start: Double, step: Double) -> [(first: Int, shares: [Float])] {
        (0..<parts).map { part in
            let middle = start + (Double(part) + 0.5) * step, reach = max(step / 2, 0.5)
            guard step > 1 else {
                let at = min(max(middle - 0.5, 0), Double(count - 1)), first = min(Int(at), max(count - 2, 0)), share = Float(at - Double(first))
                return (first, count > 1 ? [1 - share, share] : [1])
            }
            let from = max(middle - reach, 0), to = min(middle + reach, Double(count)), first = min(Int(from), count - 1)
            let last = min(max(Int(to.rounded(.up)) - 1, first), count - 1)
            var taken = (first...last).map { Float(max(min(Double($0 + 1), to) - max(Double($0), from), 0)) }
            let sum = taken.reduce(0, +)
            taken = sum > 0 ? taken.map { $0 / sum } : [1] + Array(repeating: 0, count: taken.count - 1)
            return (first, taken)
        }
    }
}
