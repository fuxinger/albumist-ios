import Foundation
import AlbumistCore

/// How the earth of „Deine Welt“ moves (E30-111): a flight, the cards that pull it along, a finger's push that runs out. One at a time:
/// whatever starts last ends the one before. Advanced once for each picture drawn; still, it needs no pictures.
public struct EarthMotion: Hashable, Sendable {
    public typealias Aim = EarthFrame.Aim

    enum Way: Hashable, Sendable {
        case still
        case flight(from: Aim, to: Aim, seconds: Double, passed: Double, rise: Double)
        case following(Aim)
        case coasting(x: Double, y: Double)
    }

    public var frame: EarthFrame
    public private(set) var aim: Aim
    private(set) var way = Way.still

    public init(frame: EarthFrame, aim: Aim) {
        self.frame = frame
        self.aim = aim
    }

    public var isMoving: Bool { way != .still }
    public var isFlying: Bool { if case .flight = way { true } else { false } }
    /// The camera as drawn.
    public var view: EarthView { frame.view(of: aim.middle, radius: aim.radius, heading: aim.heading) }

    /// The whole earth is in sight.
    public var showsAll: Bool { aim.radius < frame.whole * 1.12 }
    public var showsPhotos: Bool { aim.radius > frame.photos }
    /// Nothing sharper to come: Apple's map shows more.
    public var isClosest: Bool { aim.radius > frame.closest * 0.9 }

    // MARK: Starting

    public mutating func jump(to aim: Aim) {
        (self.aim, way) = (aim, .still)
    }

    /// Turns to `target`; `seconds` nil: as long as the way asks for.
    public mutating func fly(to target: Aim, seconds: Double? = nil, rise: Double = EarthView.rise) {
        guard target != aim else { return way = .still }
        let time = seconds ?? Self.eye(aim).seconds(to: Self.eye(target))
        guard time > 0 else { return jump(to: target) }
        way = .flight(from: aim, to: target, seconds: time, passed: 0, rise: rise)
    }

    /// The cards under a finger: between two trips the earth stands between them (`EarthMotion.between`).
    public mutating func follow(_ target: Aim) { way = .following(target) }

    /// A finger turned the earth by so many points.
    public mutating func turn(byX x: Double, y: Double) {
        way = .still
        aim.middle = Self.eye(aim).turned(byX: x, y: y).middle
    }

    /// The finger let go at this speed, in points a second.
    public mutating func coast(x: Double, y: Double) {
        way = hypot(x, y) > Self.slowest * 5 ? .coasting(x: x, y: y) : .still
    }

    /// Two fingers that hold the earth moved (`EarthGrip`).
    public mutating func hold(_ grip: EarthGrip, at point: EarthView.Point) {
        way = .still
        aim = grip.aim(at: point, in: frame, from: aim)
    }

    /// The fingers let go: an earth smaller than whole comes back, and one turned by hardly anything stands north up again, at once
    /// with Reduce Motion (`calm`). Whether there was anything to do.
    @discardableResult
    public mutating func comeBack(calm: Bool = false) -> Bool {
        let rest = Aim(middle: aim.middle, radius: max(aim.radius, frame.whole), heading: abs(aim.heading) < Self.nearlyNorth ? 0 : aim.heading)
        guard rest != aim else { return false }
        fly(to: rest, seconds: calm ? 0 : 0.25, rise: 0)
        return true
    }

    public mutating func halt() { way = .still }

    // MARK: Moving

    static let slowest = 6.0
    /// Turned by less than this many degrees nobody meant it.
    static let nearlyNorth = 8.0

    /// Moves on by `seconds`; whether it still moves.
    @discardableResult
    public mutating func advance(by seconds: Double) -> Bool {
        let seconds = min(max(seconds, 0), 0.1)
        switch way {
        case .still:
            return false
        case .flight(let from, let to, let time, let passed, let rise):
            let now = passed + seconds
            guard now < time else { jump(to: to); return false }
            aim = Self.between(from, to, at: Self.ease(now / time), rise: rise)
            way = .flight(from: from, to: to, seconds: time, passed: now, rise: rise)
        case .following(let goal):
            aim = Self.between(aim, goal, at: 1 - exp(-seconds * 11), rise: 0)
            if Self.eye(aim).angle(to: goal.middle) * aim.radius < 0.3, abs(aim.radius - goal.radius) < 0.5,
               abs(EarthView.wrapped(aim.heading - goal.heading)) < 0.1 {
                jump(to: goal)
                return false
            }
        case .coasting(let x, let y):
            aim.middle = Self.eye(aim).turned(byX: x * seconds, y: y * seconds).middle
            let left = exp(-seconds / 0.45)
            guard hypot(x, y) * left > Self.slowest else { way = .still; return false }
            way = .coasting(x: x * left, y: y * left)
        }
        return true
    }

    /// Between two trips at `t`: far apart the earth rises, so both are in sight on the way.
    public static func between(_ start: Aim, _ end: Aim, at t: Double, rise: Double = EarthView.rise) -> Aim {
        let view = eye(start).toward(eye(end), at: t, rise: rise)
        return Aim(middle: view.middle, radius: view.radius, heading: view.heading)
    }

    private static func eye(_ aim: Aim) -> EarthView { EarthView(middle: aim.middle, radius: aim.radius, heading: aim.heading) }

    static func ease(_ t: Double) -> Double { t < 0.5 ? 4 * t * t * t : 1 - pow(2 - 2 * t, 3) / 2 }
}
