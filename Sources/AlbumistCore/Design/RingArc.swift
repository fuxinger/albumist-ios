import Foundation

/// Which part of a ring's circle is drawn for a share, with round ends (`SortedRing`, `ProgressRing`, the steps in
/// "Details").
///
/// A round end reaches half a line width past the end of the arc. Drawn from 0 to the share, the ring on the start page
/// looked 4 % fuller than it was: at 97 % its ends met and it looked complete (Fuchs' iPhone, 23.12.2026, 3.058 of 3.150).
/// So the ends count with the arc: what is seen starts at the top and ends exactly at the share.
public struct RingArc: Equatable, Sendable {
    /// Where the arc begins and ends, as shares of the circle, clockwise from the top.
    public var from: Double
    public var to: Double

    /// The whole circle, without ends.
    public var isFull: Bool { from == 0 && to == 1 }

    /// `diameter`: of the circle the line is drawn on (its middle). A share smaller than the two round ends is a dot at
    /// the top; so is 0, as before.
    public init(share: Double, lineWidth: Double, diameter: Double) {
        // `min` and `max` hand a value that is no number through: nothing to draw then but the dot.
        let shown = share.isFinite ? min(max(share, 0), 1) : 0
        guard shown < 1 else {
            (from, to) = (0, 1)
            return
        }
        let end = Self.end(lineWidth: lineWidth, diameter: diameter)
        from = end
        to = max(end + Self.shortest, shown - end)
    }

    /// The length of one round end, as a share of the circle.
    public static func end(lineWidth: Double, diameter: Double) -> Double {
        guard diameter > 0, lineWidth > 0, diameter.isFinite, lineWidth.isFinite else { return 0 }
        return min(lineWidth / 2 / (.pi * diameter), 0.25)
    }

    /// The shortest arc a line with round ends is drawn for.
    static let shortest = 0.0005
}
