import Foundation

/// The small unevenness of paper and rubber ink (E30-109), worked out once as a tile that repeats without a seam. One byte a
/// pixel; the app lays the tile over a page or cuts it out of a stamp.
public enum PaperNoise {
    /// The grain of the paper: how strongly each pixel is tinted, 0 to 255, on average half.
    public static func grain(side: Int) -> [UInt8] {
        let fine = field(side: side, cell: 1, seed: 1), soft = field(side: side, cell: 2, seed: 2)
        return zip(fine, soft).map { UInt8((($0 * 2 + $1) / 3 * 255).rounded()) }
    }

    /// How much ink a worn rubber stamp left at each pixel, 0 to 255: nearly everywhere all of it, with bare specks and a few
    /// paler patches. Words stay readable: on average nine tenths.
    public static func ink(side: Int, seed: UInt64) -> [UInt8] {
        let specks = field(side: side, cell: 2, seed: seed &* 2 &+ 11), patches = field(side: side, cell: max(4, side / 8), seed: seed &* 2 &+ 12)
        return zip(specks, patches).map { speck, patch in
            let left = min(1, max(0, 2.35 - 2.2 * speck)) * min(1, max(0.7, 1.5 - 0.9 * patch))
            return UInt8((left * 255).rounded())
        }
    }

    /// Smooth noise from 0 to 1, a new value every `cell` pixels, the same at both edges.
    private static func field(side: Int, cell: Int, seed: UInt64) -> [Double] {
        let cells = max(1, side / cell)
        var state = seed &* 0x9E37_79B9_7F4A_7C15 | 1
        let knots = (0..<(cells * cells)).map { _ -> Double in
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return Double(state >> 11) / Double(1 << 53)
        }
        func smooth(_ x: Double) -> Double { x * x * (3 - 2 * x) }
        var values = [Double](repeating: 0, count: side * side)
        for y in 0..<side {
            let row = Double(y) * Double(cells) / Double(side), top = Int(row), down = smooth(row - Double(top))
            for x in 0..<side {
                let column = Double(x) * Double(cells) / Double(side), left = Int(column), across = smooth(column - Double(left))
                let above = knots[top % cells * cells + left % cells] * (1 - across) + knots[top % cells * cells + (left + 1) % cells] * across
                let below = knots[(top + 1) % cells * cells + left % cells] * (1 - across)
                    + knots[(top + 1) % cells * cells + (left + 1) % cells] * across
                values[y * side + x] = above * (1 - down) + below * down
            }
        }
        return values
    }
}
