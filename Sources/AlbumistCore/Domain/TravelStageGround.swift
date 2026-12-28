import Foundation

/// The calm ground of the stage until its photo is there, and where no photo of the trip is sharp on this iPhone (A204): the colours of the
/// trip's small preview, else an evening sky over dark land in the app's teal. White words stand on it, so it is deeper than the covers' pale
/// one, under which the words' shade was a grey fog (Mac run 51488278375). Never black.
public struct TravelStageGround: Hashable, Sendable {
    /// The colours in the four corners (sRGB, 0 to 1): upper left and right, lower left and right.
    public let corners: [SIMD3<Double>]

    /// `preview`: the colours of the small preview in the same order; anything but four of them is none.
    public init(preview: [SIMD3<Double>], isDark: Bool) {
        if preview.count == 4, preview.allSatisfy({ $0.min().isFinite && $0.max().isFinite }) {
            corners = preview.map { $0.clamped(lowerBound: .zero, upperBound: .one) }
        } else if isDark {
            corners = [SIMD3(0.20, 0.31, 0.35), SIMD3(0.25, 0.36, 0.39), SIMD3(0.07, 0.15, 0.18), SIMD3(0.09, 0.19, 0.22)]
        } else {
            corners = [SIMD3(0.55, 0.73, 0.77), SIMD3(0.67, 0.81, 0.82), SIMD3(0.12, 0.31, 0.37), SIMD3(0.16, 0.38, 0.43)]
        }
    }

    /// What the words' shade and the signs under the clock are worked out from.
    public var look: TravelStageShade.Look? {
        let columns = 4, rows = 12
        var bytes: [UInt8] = []
        for row in 0..<rows {
            for column in 0..<columns {
                let x = (Double(column) + 0.5) / Double(columns), y = (Double(row) + 0.5) / Double(rows)
                let above = corners[0] + (corners[1] - corners[0]) * x, below = corners[2] + (corners[3] - corners[2]) * x
                let color = above + (below - above) * y
                bytes += [color.x, color.y, color.z, 1].map { UInt8(($0 * 255).rounded()) }
            }
        }
        return TravelStageShade.Look(columns: columns, rows: rows, bytes: bytes)
    }
}
