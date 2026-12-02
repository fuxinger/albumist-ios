import Foundation

/// When the trip film's lines are drawn again whole, and when only the piece a line grew by (`FilmMap.show`).
///
/// Apple's map draws a line in tiles, each as wide as the camera's distance says at the moment it is drawn, and shows a
/// tile as it was drawn until it is drawn again. Drawn again whole every frame, the line fell up to 0.7 s behind the
/// pen (blind check of the fifth recording, M2). Drawn again only where it grew, it showed in the eighth recording
/// (2.12.2026) thick behind the pen and thin at it while the camera came down, with a break between: its older tiles
/// had been drawn from farther away. So every line that shows is drawn whole again once the camera has been nearer and
/// farther by more than `largestChange` since they last were: no two pieces of line on the map, nor a piece and the
/// camera now, differ by more than that, and on the way down the lines are drawn whole a few times a second instead of
/// every frame.
public struct FilmLineRedraw: Sendable, Equatable {
    /// The nearest and the farthest the camera has been since the lines were last drawn whole, in metres.
    public private(set) var since: ClosedRange<Double>?

    /// How much nearer or farther the camera may come before the lines are drawn whole again: the line, 7 points wide
    /// with its edge, differs by about a point at most between its tiles.
    public static let largestChange = 1.15

    public init() {}

    /// Whether every line that shows is to be drawn again whole for a camera `distance` metres away (each frame in
    /// which a line shows); if so, remembers that they were.
    public mutating func whole(at distance: Double) -> Bool {
        if let since, distance > 0 {
            let near = min(since.lowerBound, distance), far = max(since.upperBound, distance)
            if far / near <= Self.largestChange {
                self.since = near...far
                return false
            }
        }
        since = distance...distance
        return true
    }
}
