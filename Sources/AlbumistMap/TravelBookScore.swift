import Foundation

/// When what happens in the album at the film's beginning, in seconds from its first picture. The times are those of the accepted draft
/// (`einstieg-4c-album-mit-uebergang.mp4`): the cover, one leaf after the other, the empty double page out of which the trip's country rises,
/// its name in paper letters, the dive to the first place, and clouds, under which Apple's real map takes over.
public struct TravelBookScore: Hashable, Sendable {
    /// Which beginning plays.
    public enum Version: String, Hashable, Sendable {
        /// The first time a trip is watched: pages of other trips first.
        case long
        /// The same trip again („beim nächsten Ansehen eine kurze Fassung“): the only leaf turns with the cover, right onto the country.
        case short
    }

    public let version: Version
    /// It begins with the start page's photo, which becomes the cover (`TravelBookCover.Stage`): the camera rises before the cover opens.
    public let fromStage: Bool
    /// How many leaves turn. The front of the last one is the trip's own page, its back is empty.
    public let leaves: Int
    /// The cover opens in this time.
    public let opens: ClosedRange<Double>
    /// When each leaf begins to turn.
    public let turns: [Double]
    /// The country begins to rise.
    public let rises: Double
    /// How fast everything from there on runs: 1 as in the draft.
    public let pace: Double

    static let turnSeconds = 1.7
    /// From one leaf to the next: both pages between them are looked at.
    static let betweenTurns = 5.0
    static let openSeconds = 2.2
    static let firstPage = 1.5
    /// The cover opens here; the way from the stage takes the time in which the album only lies there otherwise.
    static let opensAt = 1.9
    /// The short version's cover opens at once, and its way from the stage is so many times faster.
    static let opensSoon = 0.5
    static let fasterWay = 1.7
    /// In the short version the leaf follows the cover this much later.
    static let withCover = 0.45
    /// Counted from `rises`, at the draft's pace.
    static let cutAfter = 7.9
    static let clearAfter = 0.95
    /// A tap brings the clouds up in this time.
    public static let skipSeconds = 0.55

    /// From `time` on, how long until nothing large moves for `room` seconds: then something slow on the way (Apple's map comes to life behind
    /// the album) is not seen. The short version never stands still long enough, nor does the country.
    public func calm(after time: Double, room: Double = 0.8) -> Double {
        // The way from the stage alone has the room it needs.
        guard version == .long else { return fromStage ? max(opens.lowerBound - max(time, 0), 0) : 0 }
        let moving = [fromStage ? 0...opens.upperBound : opens] + turns.map { $0...($0 + Self.turnSeconds) } + [rises...cut]
        var at = max(time, 0)
        for part in moving where part.upperBound > at && part.lowerBound < at + room { at = part.upperBound }
        return at >= cut ? 0 : at - time
    }

    public init(version: Version, leaves: Int, fromStage: Bool = false) {
        (self.version, self.fromStage) = (version, fromStage)
        let count = version == .short ? 1 : max(leaves, 1)
        self.leaves = count
        let opensAt = version == .long ? Self.opensAt : fromStage ? Self.opensAt / Self.fasterWay : Self.opensSoon
        opens = opensAt...(opensAt + Self.openSeconds)
        let first = version == .short ? opensAt + Self.withCover : opens.upperBound + Self.firstPage
        turns = (0..<count).map { first + Double($0) * Self.betweenTurns }
        rises = first + Double(count - 1) * Self.betweenTurns + 2
        pace = version == .short ? 1.35 : 1
    }

    /// The way from the stage at `time`, in the draft's seconds; nil: this album does not begin there.
    public func way(_ time: Double) -> Double? { fromStage ? time * Self.opensAt / opens.lowerBound : nil }

    /// The outside of the cover, with the photo on it, is seen: until it stands upright.
    public func showsCover(at time: Double) -> Bool { time < opens.lowerBound + 1.1 }

    /// Seconds since the country began to rise, at the draft's pace.
    func land(_ time: Double) -> Double { (time - rises) * pace }

    /// The last moment before the page to the trip itself turns, and how long the album waits there for the country at most.
    public var holds: Double { (turns.last ?? rises) - 0.05 }
    public static let longestHold = 6.0

    /// Here Apple's map takes over, under the thickest cloud. The album waits here until the map is there.
    public var cut: Double { rises + Self.cutAfter / pace }
    /// Here the last cloud is gone.
    public var end: Double { cut + Self.clearAfter }

    /// How far leaf `index` has turned.
    func turned(_ index: Int, at time: Double) -> Double { FlightPace.smoothstep((time - turns[index]) / Self.turnSeconds) }

    /// The right page `index` (0: the first one) lies open to be looked at in this time, before its leaf turns; the left page is the back
    /// of leaf `index`.
    public func rightPage(_ index: Int) -> ClosedRange<Double> {
        let from = index == 0 ? opens.lowerBound + 1.6 : turns[index - 1] + 3.1
        return from...max(from, turns[index] + 0.5)
    }

    public func leftPage(_ index: Int) -> ClosedRange<Double> { (turns[index] + 1.1)...(turns[index] + 3.8) }
}

/// The album's own clock: it runs from the tap on, while the film behind it is still worked out, waits in the clouds until Apple's map is
/// there, and lets the clouds go together with the film. Pausing and skipping work at every moment.
public struct TravelBookClock: Hashable, Sendable {
    public let score: TravelBookScore
    /// Where the album's pictures stand.
    public private(set) var time = 0.0
    /// The clouds never stand still while the album waits.
    public private(set) var drift = 0.0
    /// Since the tap that skips it, nil before.
    public private(set) var skipped: Double?
    /// Seconds spent waiting on the last page before the country, because its picture was not there yet.
    public private(set) var held = 0.0
    /// Seconds spent waiting in the clouds.
    public private(set) var waited = 0.0
    public private(set) var isRunning = true
    /// Closed before the cover opened: it goes back the way it came.
    public private(set) var isTurning = false

    /// The longest step a picture takes: after a hitch the album goes on where it was.
    static let longestStep = 1.0 / 15
    private var last: Double?

    public init(score: TravelBookScore) { self.score = score }

    /// Nothing of the album is seen any more.
    public var isOver: Bool { time >= score.end }
    /// The album is far enough for the film to begin: Apple's map lies under thick clouds.
    public var isAtCut: Bool { time >= score.cut }

    /// `ready`: the film can begin. `landReady`: the country can rise; the album waits for it on the page before, but not for ever.
    public mutating func advance(to now: Double, ready: Bool, landReady: Bool = true) {
        let gap = max(now - (last ?? now), 0)
        last = now
        guard isRunning, !isOver else { return }
        let step = min(gap, Self.longestStep)
        drift += step
        if isTurning {
            let back = time - step * TravelStageWay.backwards * score.opens.lowerBound / TravelBookScore.opensAt
            time = back < 1e-6 ? 0 : back
            return
        }
        if let since = skipped {
            skipped = since + step
            guard since + step >= TravelBookScore.skipSeconds || isAtCut else {
                time = min(time + step, score.cut)
                return
            }
            if time < score.cut { time = score.cut }
        } else if time < score.cut {
            if !landReady, held < TravelBookScore.longestHold, time + step > score.holds {
                (time, held) = (max(time, score.holds), held + step)
                return
            }
            time = min(time + step, score.cut)
            return
        }
        if time <= score.cut, !ready {
            waited += step
        } else {
            time = min(time + step, score.end)
        }
    }

    public mutating func pause() {
        isRunning = false
        last = nil
    }

    public mutating func resume() { isRunning = true }

    /// A tap at any moment: clouds come up, and the film begins as soon as it can.
    public mutating func skip() {
        guard skipped == nil, time < score.cut else { return }
        skipped = 0
    }

    /// The photo can go back onto the stage the way it came: its cover is still shut, or has only just begun to open.
    public var canTurnBack: Bool { skipped == nil && !isTurning && (score.way(time) ?? .infinity) < TravelStageWay.turns }

    /// The same pictures backwards until the photo lies on the stage again (`isBack`); also while it was paused.
    public mutating func turnBack() {
        guard canTurnBack else { return }
        (isTurning, isRunning) = (true, true)
    }

    public var isBack: Bool { isTurning && time <= 0 }

    /// How thick the clouds are (0 ... 1).
    public var cloud: Double {
        let own = TravelBook.smooth(6.95, 7.75, score.land(min(time, score.cut)))
            * (1 - TravelBook.smooth(score.cut + 0.12, score.end, time))
        guard let skipped, time <= score.cut else { return own }
        return max(own, FlightPace.smoothstep(skipped / (TravelBookScore.skipSeconds * 0.9)))
    }

    /// How far the clouds have opened in the middle, where the first place lies.
    public var clearing: Double { TravelBook.smooth(score.cut - 0.15, score.cut + 0.4, time) }
}
