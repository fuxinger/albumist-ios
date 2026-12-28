import Foundation

/// How a large photo answers a tilt of the iPhone (A220, E30-155, Fuchs 24.12.2026: „leichten tiefeneffekt“, „So bauen“): one looks around
/// what is near in it a little, as through a window. It takes how fast the iPhone turns and says where the eye stands before the photo's
/// depth (`FilmSwing.lines`). Ornament only: nothing is started or becomes readable by it.
///
/// - An iPhone that lies still has a photo that stands still: it stays exactly where the hand left it (`Reading.turning` under `calm`).
/// - The middle is the posture one reads in, not the ground. It only drifts there while the hand moves anyway.
/// - Flat on a table and while one walks or rides the photo stands as it was taken, and answers again only after a rest.
///
/// Angles in degrees, times in seconds, lengths as in `FilmSwing`. What it is told is neither kept nor passed on.
public struct PhotoTilt: Hashable, Sendable {
    /// What the iPhone's sensors say at one moment, in the screen's own axes: x to the right, y to the upper edge, z out of the glass.
    public struct Reading: Hashable, Sendable {
        /// Seconds on the sensors' own clock.
        public var time: Double
        /// Degrees a second around the axis to the right: the upper edge comes nearer.
        public var turnsUp: Double
        /// Degrees a second around the axis to the upper edge: the right edge goes away.
        public var turnsRight: Double
        /// The ground's pull along the axis out of the glass: -1 flat on its back.
        public var flat: Double
        /// How strongly it is moved about, in g, without the ground's pull.
        public var shaken: Double

        public init(time: Double, turnsUp: Double = 0, turnsRight: Double = 0, flat: Double = -0.6, shaken: Double = 0) {
            (self.time, self.turnsUp, self.turnsRight, self.flat, self.shaken) = (time, turnsUp, turnsRight, flat, shaken)
        }

        var turns: SIMD2<Double> { SIMD2(turnsRight, turnsUp) }
        var isUsable: Bool { [time, turnsUp, turnsRight, flat, shaken].allSatisfy(\.isFinite) }
    }

    /// Why the photo does not answer just now, though it may.
    public enum Pause: String, Codable, Hashable, Sendable {
        /// It has only just begun: it answers once the hand has come to rest.
        case fresh
        case flat
        case swaying

        /// So long the hand must be still before the photo answers again.
        var rest: Double { self == .swaying ? 1 : 0.3 }
    }

    /// The eye's farthest place to a side: about as far as the photo goes by itself once a day (`TravelStageShow`). Up and down less.
    static let most = 0.034
    static let upright = 0.6
    /// The angle at which three quarters of it are reached; under `none` around the middle nothing happens.
    static let wide = 13.0
    static let none = 1.0
    /// Farther from the middle the middle comes along, so the photo answers at once when the hand turns back.
    static let leash = 20.0
    /// Slower turns do not count at all, those twice as fast wholly: a hand is never quite still. In degrees a second.
    static let calm = 1.5
    /// A hand's trembling evens out over so long.
    private static let evens = 0.1
    /// The middle comes after the hand while that turns by so many degrees, to and fro: never while it rests.
    private static let drifts = 90.0
    /// A stop this short is still the same swaying.
    private static let breath = 0.15
    /// So long without a stop the hand may move the photo: shaken by steps or a road, and by itself.
    static let sways = 3.0
    static let plays = 10.0
    static let shakes = 0.05
    /// How closely the eye follows, and how closely it goes back to the middle when the photo stops answering.
    private static let follows = 14.0
    private static let settles = 22.0

    /// Where the eye stands now.
    public private(set) var pose = FilmSwing.Pose.rest
    public private(set) var pause: Pause? = .fresh
    /// How far the iPhone is turned from the middle, and how fast it turns; x: to the right, y: up.
    private var angle = SIMD2<Double>.zero
    private var turning = SIMD2<Double>.zero
    private var speed = SIMD2<Double>.zero
    private var shaking = 0.0
    private var still = 0.0
    private var moving = 0.0
    private var last: Reading?

    public init() {}

    /// The photo stands and nothing has to be drawn.
    public var isStill: Bool { pose == goal && speed == .zero }

    /// The hand moves just now.
    public var isTurning: Bool { last != nil && still == 0 && pause == nil }

    private var goal: FilmSwing.Pose { pause == nil ? Self.eye(angle) : .rest }

    /// Where the eye stands when the iPhone is turned so far from the middle: with the right edge away one sees the photo from the left, with
    /// the lower edge nearer from below.
    static func eye(_ angle: SIMD2<Double>) -> FilmSwing.Pose {
        let way = length(angle)
        guard way > none else { return .rest }
        let counts = angle * (way - none) / way / wide
        return FilmSwing.Pose(x: -most * tanh(counts.x), y: -most * upright * tanh(counts.y), z: 0)
    }

    /// One picture further. `reading`: the sensors' newest, nil while there is none; `answers`: false while something else moves the photo or
    /// a finger is on it: the eye goes back to the middle, and the posture then is the new middle.
    public mutating func step(_ reading: Reading?, seconds: Double, answers: Bool = true) {
        if let reading, reading.isUsable, reading.time != last?.time { take(reading) }
        if !answers { stops(.fresh) }
        follow(min(max(seconds.isFinite ? seconds : 0, 0), 0.1))
    }

    private mutating func stops(_ reason: Pause) {
        if pause != reason { pause = reason }
        (angle, still, moving) = (.zero, 0, 0)
    }

    private mutating func take(_ now: Reading) {
        defer { last = now }
        // The first one, or after a while without any (the app was away): what happened in between is not known.
        guard let before = last, now.time > before.time, now.time - before.time < 0.25 else {
            (turning, shaking) = (.zero, 0)
            return stops(.fresh)
        }
        let passed = now.time - before.time, share = 1 - exp(-passed / Self.evens)
        turning += (now.turns - turning) * share
        shaking += (now.shaken - shaking) * (1 - exp(-passed / 1))
        let fast = Self.length(turning)
        if fast < Self.calm {
            still += passed
            if still >= Self.breath { moving = 0 }
        } else {
            (still, moving) = (0, moving + passed)
        }
        if now.flat <= -0.985 { return stops(.flat) }
        if let pause {
            if still >= pause.rest, now.flat > -0.966 { self.pause = nil }
            return
        }
        if moving >= (shaking >= Self.shakes ? Self.sways : Self.plays) { return stops(.swaying) }
        guard fast >= Self.calm else { return }
        // The way since the last reading: the mean of both speeds.
        let way = (before.turns + now.turns) * FilmSwing.soft((fast - Self.calm) / Self.calm) * passed / 2
        angle = (angle + way) * exp(-Self.length(way) / Self.drifts)
        let off = Self.length(angle)
        if off > Self.leash { angle *= Self.leash / off }
    }

    /// The eye goes after its goal softly and never past it.
    private mutating func follow(_ passed: Double) {
        let goal = goal, at = SIMD2(pose.x, pose.y), end = SIMD2(goal.x, goal.y)
        let closely = pause == nil ? Self.follows : Self.settles, left = exp(-closely * passed)
        let off = at - end, pull = speed + closely * off
        let next = end + (off + pull * passed) * left, fast = (speed - closely * pull * passed) * left
        // Under a tenth of a pixel: there.
        if Self.length(next - end) < 4e-5, Self.length(fast) < 1e-3 {
            (pose, speed) = (goal, .zero)
        } else {
            (pose, speed) = (FilmSwing.Pose(x: next.x, y: next.y, z: 0), fast)
        }
    }

    private static func length(_ way: SIMD2<Double>) -> Double { (way * way).sum().squareRoot() }
}

extension FilmSwing.Pose {
    /// The photo as it was taken.
    public static let rest = FilmSwing.Pose(x: 0, y: 0, z: 0)

    /// The same with `share` of its strength.
    public func times(_ share: Double) -> Self {
        let share = min(max(share, 0), 1)
        return share == 1 ? self : FilmSwing.Pose(x: x * share, y: y * share, z: z * share)
    }
}

extension FilmSwing {
    /// So much of a photo stays outside its card at each side, in shares of the photo: while it answers a tilt nothing opens at its border.
    public static let air = 0.03

    /// Where the camera stands before this photo when the eye stands at `eye`: as far, or in a long narrow photo so much less far that what is
    /// nearest and farthest in it does not go farther than `air`.
    public func answers(_ eye: Pose) -> Pose {
        let reach = PhotoTilt.most * Self.lens * Double(max(width, height)) * (1 - 1 / farthest) * max(focus, 1 - focus)
        return eye.times(Self.air * 1.05 / max(reach / Double(width), reach * PhotoTilt.upright / Double(height), 1e-6))
    }

    /// How far what is `near` goes with the camera at `pose`, to the right and down, in shares of the photo's width and height.
    public func moves(_ near: Double, at pose: Pose) -> (x: Double, y: Double) {
        let way = -Self.lens * Double(max(width, height)) * (near - focus) * (1 - 1 / farthest)
        return (pose.x * way / Double(width), pose.y * way / Double(height))
    }

    static func soft(_ share: Double) -> Double {
        let share = min(max(share, 0), 1)
        return share * share * (3 - 2 * share)
    }
}
