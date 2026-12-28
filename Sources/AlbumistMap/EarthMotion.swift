import Foundation
import AlbumistCore

/// How the earth of „Deine Welt“ moves (E30-111): a flight, the cards that pull it along, a finger's push that runs out. One at a time:
/// whatever starts last ends the one before. Advanced once for each picture drawn; still, it needs no pictures.
public struct EarthMotion: Hashable, Sendable {
    public typealias Aim = EarthFrame.Aim

    enum Way: Hashable, Sendable {
        case still
        case flight(Flight)
        case following(Aim)
        case coasting(x: Double, y: Double)
    }

    struct Flight: Hashable, Sendable {
        var from: Aim
        var to: Aim
        var seconds: Double
        var passed = 0.0
        var rise: Double
        /// The share of the time by which the heading is that of the end: earlier where the far map is on the way, for that is north up.
        var turned = 1.0
    }

    /// The room between the title and the cards on its way to another height, beside whatever else moves (`fit`).
    struct Glide: Hashable, Sendable {
        var from: Double
        var to: Double
        var seconds: Double
        var passed = 0.0
    }

    public private(set) var frame: EarthFrame
    public private(set) var aim: Aim
    private(set) var way = Way.still
    private(set) var glide: Glide?
    /// Apple's map can come over the earth now: it is allowed and drawn. Else the earth stays as near as its own picture is sharp.
    public var lands = false

    public init(frame: EarthFrame, aim: Aim) {
        self.frame = frame
        self.aim = aim
    }

    public var isMoving: Bool { way != .still || glide != nil }
    public var isFlying: Bool { if case .flight = way { true } else { false } }
    /// Where it stands once a flight has ended.
    public var goal: Aim { if case .flight(let flight) = way { flight.to } else { aim } }
    /// The camera as drawn.
    public var view: EarthView { frame.view(of: aim.middle, radius: aim.radius, heading: aim.heading) }

    /// The whole earth is in sight.
    public var showsAll: Bool { aim.radius < frame.whole * 1.12 }
    public var showsPhotos: Bool { aim.radius > frame.photos }
    /// Nothing nearer to come.
    public var isClosest: Bool { aim.radius > nearest * 0.9 }
    /// How near it goes now.
    public var nearest: Double { lands ? frame.street : frame.closest }
    /// How much of Apple's map is seen over the earth.
    public var landing: Double { lands ? frame.landing(aim.radius) : 0 }
    /// How much of a turn is left at `radius`: all of it as long as no map comes over the earth.
    func turning(_ radius: Double) -> Double { lands ? frame.turning(radius) : 1 }
    /// The map may come over the earth from here: it is upright, or will be before the map is seen. Else north has to be up first.
    public var canLand: Bool { aim.heading == 0 || frame.turning(aim.radius) > 0.01 }
    /// What is left at `radius` of a turn the earth has at `start`: it goes on the way to the map, and does not grow on the way back.
    func release(of start: Double, at radius: Double) -> Double {
        let before = turning(start)
        return before > 0 ? min(1, turning(radius) / before) : 0
    }

    // MARK: Starting

    public mutating func jump(to aim: Aim) {
        (self.aim, way) = (aim, .still)
    }

    /// No map comes over the earth any more: offline, or the memory ran short. What was on its way to the ground ends on the globe, over the
    /// same place: it flew on 58 times as near as the globe goes and showed nothing but mush (finding Z658).
    public mutating func staysOnGlobe() {
        lands = false
        switch way {
        case .flight(let flight) where flight.to.radius > nearest:
            fly(to: .init(middle: flight.to.middle, radius: nearest, heading: flight.to.heading))
        case .following(var goal) where goal.radius > nearest:
            goal.radius = nearest
            way = .following(goal)
        default: break
        }
    }

    /// Turns to `target`; `seconds` nil: as long as the way asks for.
    public mutating func fly(to target: Aim, seconds: Double? = nil, rise: Double = EarthView.rise) {
        guard target != aim else { return way = .still }
        let time = seconds ?? (isOverMap(aim, target) ? min(2.4, max(0.62, path(aim, target).pathLength * 0.42)) : Self.eye(aim).seconds(to: Self.eye(target)))
        guard time > 0 else { return jump(to: target) }
        var flight = Flight(from: aim, to: target, seconds: time, rise: rise)
        if aim.heading != target.heading, isOverMap(aim, target) {
            // The step before the first on which north is up.
            flight.turned = (1..<120).first { frame.turning(along(flight, at: Double($0) / 120).radius) == 0 }.map { Double(max($0 - 1, 1)) / 120 } ?? 1
        }
        way = .flight(flight)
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
        aim = grip.aim(at: point, on: self)
    }

    /// The fingers let go: an earth smaller than whole comes back, one between globe and map goes on (`down`: the way the fingers went) or
    /// back, and one turned by hardly anything stands north up again, at once with Reduce Motion (`calm`). Whether there was anything to do.
    @discardableResult
    public mutating func comeBack(calm: Bool = false, down: Bool = false) -> Bool {
        let rest = rest(down: down)
        guard rest != aim else { return false }
        fly(to: rest, seconds: calm ? 0 : 0.25, rise: 0)
        return true
    }

    /// Where the earth comes to rest once the fingers let go now (`comeBack`).
    public func rest(down: Bool = false) -> Aim {
        let radius = min(nearest, frame.settled(max(aim.radius, frame.whole), down: down && lands))
        return Aim(middle: aim.middle, radius: radius, heading: abs(aim.heading) < Self.nearlyNorth ? 0 : aim.heading)
    }

    /// Half as near, never between globe and map; turned as it is as long as the map there can be.
    public var oneStepBack: Aim {
        let radius = frame.settled(max(frame.whole, aim.radius / 2), down: false)
        return Aim(middle: aim.middle, radius: radius, heading: turning(radius) == 1 ? aim.heading : 0)
    }

    public mutating func halt() { way = .still }

    /// The earth has `frame` for its room: a card that unfolds or folds up takes it along within `seconds`, else it stands there at once.
    public mutating func fit(_ frame: EarthFrame, seconds: Double = 0) {
        let from = self.frame.bottom
        (self.frame, glide) = (frame, nil)
        guard seconds > 0, from != frame.bottom else { return }
        self.frame.bottom = from
        glide = Glide(from: from, to: frame.bottom, seconds: seconds)
    }

    // MARK: Moving

    static let slowest = 6.0
    /// Turned by less than this many degrees nobody meant it.
    static let nearlyNorth = 8.0

    /// Moves on by `seconds`; whether it still moves.
    @discardableResult
    public mutating func advance(by seconds: Double) -> Bool {
        let seconds = min(max(seconds, 0), 0.1)
        let glides = moveRoom(by: seconds), moves = moveAim(by: seconds)
        return glides || moves
    }

    /// Both ways of `fit` end smoothly: fast at first, as the system moves a sheet.
    private mutating func moveRoom(by seconds: Double) -> Bool {
        guard var glide else { return false }
        glide.passed += seconds
        let t = min(1, glide.passed / glide.seconds)
        frame.bottom = glide.from + (glide.to - glide.from) * (1 - pow(1 - t, 3))
        self.glide = t < 1 ? glide : nil
        return t < 1
    }

    private mutating func moveAim(by seconds: Double) -> Bool {
        switch way {
        case .still:
            return false
        case .flight(var flight):
            flight.passed += seconds
            let share = flight.passed / flight.seconds
            guard share < 1 else { jump(to: flight.to); return false }
            aim = isOverMap(flight.from, flight.to) ? along(flight, at: share)
                : Self.between(flight.from, flight.to, at: Self.ease(share), rise: flight.rise)
            way = .flight(flight)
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

    // MARK: Over the map

    private func isOverMap(_ from: Aim, _ to: Aim) -> Bool { max(from.radius, to.radius) > frame.closest * 1.001 }

    /// From street to street the camera rises until both ends are in sight, back over the globe where they lie far apart, and comes down
    /// again, as Apple's Maps fly (`FlightPath`).
    private func path(_ from: Aim, _ to: Aim) -> FlightPath {
        FlightPath(from: from.middle, width: frame.meters(from.radius), to: to.middle, width: frame.meters(to.radius), rho: 1.42)
    }

    private func along(_ flight: Flight, at share: Double) -> Aim {
        let (from, to) = (flight.from, flight.to), spot = path(from, to).at(Self.ease(share))
        // From one side of the earth to the other the whole earth is enough.
        let radius = max(min(frame.whole, from.radius, to.radius), frame.radius(across: spot.width))
        let turn = EarthView.wrapped(to.heading - from.heading) * EarthView.smooth(0, flight.turned, share)
        return Aim(middle: spot.center, radius: radius, heading: EarthView.wrapped(from.heading + turn))
    }

    private static func eye(_ aim: Aim) -> EarthView { EarthView(middle: aim.middle, radius: aim.radius, heading: aim.heading) }

    static func ease(_ t: Double) -> Double { t < 0.5 ? 4 * t * t * t : 1 - pow(2 - 2 * t, 3) / 2 }
}
