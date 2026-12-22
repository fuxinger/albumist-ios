import Foundation

/// How a leaf of the passport turns around its spine: angles, shadows and times, apart from the screen so that Linux tests them.
///
/// A leaf lies at 0° on the right and at −180° on the left, where it has been turned over. The book has position 0, its cover,
/// and then its pages by number: the leaf of position n lies over the one of n + 1.
public enum PassportTurn {
    public enum Direction: Sendable { case forward, backward }

    /// The points of the page a finger travels for half a turn.
    static let span = 300.0
    /// Farther than this the pages fade instead of being flipped one by one.
    public static let longestFlip = 7

    /// The leaf's angle under a finger that moved `dx` points of the page.
    public static func angle(_ direction: Direction, dragged dx: Double) -> Double {
        let turned = dx / span * 180
        return min(0, max(-180, direction == .forward ? turned : turned - 180))
    }

    /// Whether the leaf let go at `angle` turns over or falls back: past the first two fifths, or flicked that way
    /// (`velocity` in points of the page a second).
    public static func goesOver(_ direction: Direction, angle: Double, velocity: Double) -> Bool {
        let flick = 450.0
        switch direction {
        case .forward: return velocity < -flick || (angle < -70 && velocity <= flick)
        case .backward: return velocity > flick || (angle > -110 && velocity >= -flick)
        }
    }

    /// The seconds a leaf let go takes for the rest of its way.
    public static func settling(from angle: Double, to end: Double) -> Double { 0.26 + abs(end - angle) * 0.0016 }

    /// The seconds of one leaf: alone calm, in a jump quick, and its last leaf slower.
    public static func seconds(left: Int, isAlone: Bool) -> Double { isAlone ? 0.64 : left > 1 ? 0.23 : 0.42 }

    /// How dark the leaf's own side gets as it leaves the light, 0…1 of its shade.
    public static func shade(at angle: Double) -> Double {
        let turned = min(1, max(0, -angle / 180))
        return (turned < 0.5 ? turned : 1 - turned) * 1.15
    }

    /// The shadow it throws on the page under it.
    public static func cast(at angle: Double) -> Double { sin(min(1, max(0, -angle / 180)) * .pi) * 0.9 }

    /// A tap beside the words turns: the outer fifth forward, the fifth at the spine back.
    public static func tap(at x: Double, width: Double) -> Direction? {
        guard width > 0 else { return nil }
        return x > width * 0.8 ? .forward : x < width * 0.2 ? .backward : nil
    }

    /// The leaves worth drawing at `position` of 0…`last`: the open page, the next one under it, and the one or two turned over
    /// last, whose back shows left of the spine (two, because one of them still falls while the next is open).
    public static func leaves(at position: Int, last: Int) -> ClosedRange<Int> {
        let open = min(max(0, position), max(0, last))
        return max(0, open - 2)...min(max(0, last), open + 1)
    }
}

/// The way back after a jump: a tap on a country, a stamp or a number leaves the page, and the bar names it. Turning a page by
/// hand begins anew.
public struct PassportTrail: Sendable, Equatable {
    public struct Stop: Sendable, Equatable {
        public var page: Passport.Page
        /// How far the screen was scrolled there.
        public var offset: Double
    }

    /// The oldest is forgotten at the seventh.
    static let longest = 6
    public private(set) var stops: [Stop] = []

    public init() {}

    public var last: Stop? { stops.last }

    /// The same page stands in it once, so back never runs in a circle.
    public mutating func leave(_ page: Passport.Page, offset: Double) {
        stops.removeAll { $0.page == page }
        stops.append(Stop(page: page, offset: offset))
        if stops.count > Self.longest { stops.removeFirst() }
    }

    public mutating func back() -> Stop? { stops.popLast() }

    public mutating func clear() { stops = [] }

    /// Pages that are gone (a change of planes no longer counted) are no way back.
    public mutating func keep(_ pages: [Passport.Page]) { stops.removeAll { !pages.contains($0.page) } }
}
