import Foundation

/// Plays the film's music (`FilmTune`) frame by frame towards the next great moment of the film: it is always in whole bars, the band's entrance
/// falls on the picture even where the map had to load before it, and while the film waits the quiet part goes on instead of stopping.
///
/// The app plays the recording from `Cut.to` on when a cut is due, and sets its speed to `rate`; everything else is decided here, so that it
/// can be tested without a sound.
public struct FilmMusic: Sendable {
    /// The recording is left at `at` and goes on at `to` (its own seconds).
    public struct Cut: Hashable, Sendable {
        /// Seconds from now until the cut, on the screen's clock.
        public var after: Double
        /// Nil: the music begins.
        public var at: Double?
        public var to: Double
        /// How long the old place fades and the new one comes.
        public var fadeOut: Double
        public var fadeIn: Double

        public init(after: Double, at: Double?, to: Double, fadeOut: Double, fadeIn: Double) {
            self.after = after
            self.at = at
            self.to = to
            self.fadeOut = fadeOut
            self.fadeIn = fadeIn
        }

        /// Not told beforehand: what was made ready of the old place is not to be heard any more.
        public var isAtOnce: Bool { at != nil && after <= 0 }
    }

    /// The app is told of a cut at least this long before, so that the sound is ready.
    public static let ahead = 0.3
    /// The most the band plays faster or slower to be there in time: nobody hears it (less than half a semitone).
    static let mostChange = 0.025
    /// How fast the speed may change, per second.
    static let easeRate = 0.04
    /// While the film waits for the map, the entrance stays at least this many beats away.
    static let waiting = 40

    /// Where the recording plays; nil: silence.
    public private(set) var position: Double?
    public private(set) var rate = 1.0
    /// How often it was cut, for the report.
    public private(set) var cuts = 0
    private var next: Cut?
    /// The goal begins with `next`, or began with the last cut.
    private var isArriving = false
    /// The bar whose follower is settled.
    private var settled: Int?
    private var plan: Plan?

    /// How long the way to `goal` takes after `bar`, with `left` beats to go.
    private struct Plan: Sendable {
        var bar: Int
        var left: Int
        var goal: FilmTune.Goal
        var seconds: Double
    }

    public init() {}

    public var bar: Int? { position.map(FilmTune.bar(at:)) }
    public var isOver: Bool { position.map { $0 >= FilmTune.end } ?? false }

    /// What a frame brought.
    public struct Step: Hashable, Sendable {
        public var cut: Cut?
        /// The music has just come to its goal.
        public var arrived = false
    }

    /// One frame later (`seconds`). `goal`: what it heads for, `remaining`: the film's seconds until that; `isWaiting`: the film stands still.
    public mutating func advance(by seconds: Double, to goal: FilmTune.Goal?, remaining: Double, isWaiting: Bool = false) -> Step {
        var step = Step()
        guard let from = position else {
            step.cut = goal.map { begin(to: $0, remaining: remaining, isWaiting: isWaiting) }
            return step
        }
        var now = from + seconds * rate
        if let cut = next, let at = cut.at, now >= at - 1e-6 {
            now = cut.to + max(now - at, 0)
            next = nil
            settled = nil
            step.arrived = isArriving
            isArriving = false
        } else if next == nil, isArriving, let goal, FilmTune.bar(at: now) >= goal.bar {
            step.arrived = true
            isArriving = false
        }
        position = now
        guard next == nil, !step.arrived, !isOver else { return step }
        if let goal { step.cut = settle(now, goal, remaining, isWaiting) } else { step.cut = loop(now) }
        return step
    }

    /// The music goes on at `bar` at once, whatever it plays (after a silence, or for the last chord after a tap).
    public mutating func jump(to bar: Int, after: Double = 0, fadeOut: Double = 0.3) -> Cut {
        let cut = Cut(after: after, at: position.map { $0 + after * rate }, to: FilmTune.time(bar), fadeOut: fadeOut, fadeIn: 0.01)
        (position, rate, next, settled, plan, isArriving) = (FilmTune.time(bar) - after, 1, nil, nil, nil, false)
        cuts += 1
        return cut
    }

    // MARK: Inside

    /// The bar the music begins with: the piece's quiet beginning, or later in it when the entrance is near. It begins up to one beat late, so
    /// that the entrance is exact from the start.
    private mutating func begin(to goal: FilmTune.Goal, remaining: Double, isWaiting: Bool) -> Cut {
        let way = FilmTuneWay.to(goal), beats = isWaiting ? max(remaining / FilmTune.beat, Double(Self.waiting)) : max(remaining / FilmTune.beat, 1)
        let left = min(Int(beats), FilmTuneWay.most)
        let bars = goal == .entrance ? Array(FilmTune.first...(-1)) : Array(FilmTune.first...FilmTune.breath) + [FilmTune.ending]
        let bar = bars.min { price($0, left, way) < price($1, left, way) } ?? FilmTune.first
        let seconds = way.way(before: bar, left: left).seconds
        let delay = isWaiting || left == FilmTuneWay.most ? 0 : min(max(remaining - seconds, 0), FilmTune.beat)
        position = FilmTune.time(bar) - delay
        return Cut(after: delay, at: nil, to: FilmTune.time(bar), fadeOut: 0, fadeIn: 0.3)
    }

    private func price(_ bar: Int, _ left: Int, _ way: FilmTuneWay) -> Double {
        way.price(before: bar, left: left) + (bar == FilmTune.first ? 0 : bar < FilmTune.breath ? 0.2 : 1)
    }

    /// Decides what follows the bar that plays, shortly before it ends, and keeps the speed so that the goal is met.
    private mutating func settle(_ now: Double, _ goal: FilmTune.Goal, _ remaining: Double, _ isWaiting: Bool) -> Cut? {
        let bar = FilmTune.bar(at: now), after = max(FilmTune.time(bar + 1) - now, 0)
        guard bar < FilmTune.chord else { return nil }
        // From the end of this bar on: how many beats are left. Rather a little too many: the last bar can be left early, not late.
        let rest = remaining - after / rate
        var left = Int((max(rest, 0) / FilmTune.beat - 0.25).rounded(.up))
        if isWaiting { left = max(left, Self.waiting) }
        left = min(left, FilmTuneWay.most)
        let way = FilmTuneWay.to(goal)
        if plan.map({ $0.bar != bar || $0.left != left || $0.goal != goal }) ?? true {
            plan = Plan(bar: bar, left: left, goal: goal, seconds: way.way(before: bar + 1, left: left).seconds)
        }
        steer(after + (plan?.seconds ?? 0), in: remaining, isFree: isWaiting || left == FilmTuneWay.most)
        let until = left == 0 ? min(after / rate, max(remaining, 0)) : after / rate
        guard until <= Self.ahead, settled != bar else { return nil }
        settled = bar
        guard let step = way.next(before: bar + 1, left: left) else {
            isArriving = true
            // The piece itself goes on into its goal, on the beat.
            if bar + 1 == goal.bar, after / rate - until < 0.02 { return nil }
            return cut(Cut(after: until, at: now + until * rate, to: FilmTune.time(goal.bar), fadeOut: 0.02, fadeIn: 0.005))
        }
        guard step.bar != bar + 1 || step.beat > 0 else { return nil }
        let fades = bar >= 0 && step.bar < 0
        return cut(Cut(after: until, at: now + after, to: FilmTune.time(step.bar, beat: step.beat), fadeOut: fades ? 0.35 : 0.06, fadeIn: 0.04))
    }

    /// No goal ahead: the full band goes on in its circle.
    private mutating func loop(_ now: Double) -> Cut? {
        rate = 1
        let bar = FilmTune.bar(at: now), after = max(FilmTune.time(bar + 1) - now, 0)
        guard bar == FilmTune.full - 1, after <= Self.ahead, settled != bar else { return nil }
        settled = bar
        return cut(Cut(after: after, at: now + after, to: FilmTune.time(2), fadeOut: 0.06, fadeIn: 0.04))
    }

    private mutating func cut(_ cut: Cut) -> Cut {
        next = cut
        cuts += 1
        return cut
    }

    private mutating func steer(_ seconds: Double, in remaining: Double, isFree: Bool) {
        let wanted = isFree || remaining < 0.2 ? 1 : min(max(seconds / remaining, 1 - Self.mostChange), 1 + Self.mostChange)
        rate += min(max(wanted - rate, -Self.easeRate / 60), Self.easeRate / 60)
    }
}
