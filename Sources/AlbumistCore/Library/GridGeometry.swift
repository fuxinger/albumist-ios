import Foundation

// Places and ways of a photo grid in points, kept in the core as numbers (`PhotoGridGestures`).

/// A rectangle of a photo grid in points (the app's `CGRect`, kept in the core as numbers).
public struct GridRect: Equatable, Sendable {
    public var minX: Double
    public var minY: Double
    public var maxX: Double
    public var maxY: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        minX = x
        minY = y
        maxX = x + width
        maxY = y + height
    }

    public var height: Double { maxY - minY }

    /// Whether it and `other` lie over each other by more than a sliver (a point each way):
    /// neighbours that touch or lie 2 pt apart do not.
    public func overlaps(_ other: GridRect) -> Bool {
        min(maxX, other.maxX) - max(minX, other.minX) > 1 && min(maxY, other.maxY) - max(minY, other.minY) > 1
    }
}

/// A finger's way or speed in a photo grid in points (the app's `CGPoint`, kept in the core as
/// numbers): from where it touched, or per second.
public struct GridMove: Equatable, Sendable {
    public var dx: Double
    public var dy: Double

    public init(dx: Double, dy: Double) {
        self.dx = dx
        self.dy = dy
    }

    public static let zero = GridMove(dx: 0, dy: 0)

    public var length: Double { (dx * dx + dy * dy).squareRoot() }
}
