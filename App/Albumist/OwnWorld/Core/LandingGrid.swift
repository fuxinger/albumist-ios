#if ALBUMIST_OWNER
import Foundation

/// How a photo lies before the network that says what is where in it (A272): always the same square, the upright photo at its upper left, the rest
/// filled with one colour. The network says for every cell of 200 x 200 how much of it is each of the eight kinds (`LandingPicture.Kind`).
struct LandingGrid: Hashable, Sendable {
    static let side = 800
    /// The colour of the rest: what the network takes for nothing at all.
    static let rest = SIMD3<Double>(124, 116, 104)
    /// The network's own cells, for which it is told whether they hold any photo, and the cells it answers in.
    static let cells = 25
    static let answers = 200

    /// The photo in the square, in points.
    let width: Int
    let height: Int

    init?(width: Int, height: Int) {
        guard width > 0, height > 0 else { return nil }
        let share = Double(Self.side) / Double(max(width, height))
        (self.width, self.height) = (Int((Double(width) * share).rounded()), Int((Double(height) * share).rounded()))
        guard min(self.width, self.height) >= 100 else { return nil }
    }

    /// 1 for every cell that holds photo, row by row.
    var valid: [Float] {
        let across = Self.up(width, Self.side / Self.cells), down = Self.up(height, Self.side / Self.cells)
        return (0..<Self.cells * Self.cells).map { $0 % Self.cells < across && $0 / Self.cells < down ? 1 : 0 }
    }

    /// The part of the network's answer that shows the photo, as `LandingPicture` takes it. Nil if it is not an answer.
    func kinds(_ shares: [Float]) -> (kinds: [UInt8], width: Int)? {
        let side = Self.answers, kinds = LandingPicture.Kind.allCases.count
        guard shares.count == kinds * side * side, shares.allSatisfy(\.isFinite) else { return nil }
        let across = Self.up(width, Self.side / side), down = Self.up(height, Self.side / side)
        var cut: [UInt8] = []
        cut.reserveCapacity(kinds * across * down)
        for kind in 0..<kinds {
            for row in 0..<down {
                let start = (kind * side + row) * side
                for share in shares[start..<start + across] { cut.append(UInt8((min(max(share, 0), 1) * 255).rounded())) }
            }
        }
        return (cut, across)
    }

    private static func up(_ count: Int, _ step: Int) -> Int { (count + step - 1) / step }
}
#endif
