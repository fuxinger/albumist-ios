import Foundation

/// How evenly „Deine Zeitreise“ (A195) was drawn and what it took, for the diagnostic report: whether it reaches the screen's 60 pictures a
/// second while the first analysis works, only the user's iPhone can say. Counts only: no photo, no place, no year.
public struct JourneyPace: Hashable, Sendable {
    /// Later than this after the one before a picture is late: two of the screen's sixtieths were missed.
    static let lateAfter = 1 / 30.0 + 0.004
    /// So long without a new picture is seen as a stop.
    static let stallAfter = 0.1

    public private(set) var pictures = 0
    public private(set) var seconds = 0.0
    public private(set) var late = 0
    public private(set) var stalls = 0
    /// The longest wait for a picture, in seconds.
    public private(set) var longest = 0.0
    /// The most memory the app had while it played.
    public private(set) var megabytes: Int?
    private var lit: Set<Int> = []
    /// The years whose photo showed in its own light (HDR).
    public var bright: Int { lit.count }

    public init() {}

    /// A picture was drawn, `passed` seconds after the one before. Only the flight counts, from the title to the landing. While the app is
    /// not in front nothing is drawn and nothing counted.
    public mutating func count(_ passed: Double, flying: Bool) {
        guard flying, passed > 0, passed.isFinite else { return }
        pictures += 1
        seconds += passed
        longest = max(longest, passed)
        if passed > Self.lateAfter { late += 1 }
        if passed > Self.stallAfter { stalls += 1 }
    }

    /// The show stuttered since `before`, while something was worked out beside it: one picture in ten was late, and at least six.
    public func stutters(since before: JourneyPace) -> Bool {
        let late = late - before.late, pictures = pictures - before.pictures
        return late >= 6 && late * 10 >= pictures
    }

    /// Whether the show stutters while something else moves in it: looked at for two seconds at a time, so that a long calm while does not
    /// hide a bad moment.
    public struct Watch: Hashable, Sendable {
        private var began: JourneyPace?

        public init() {}

        public mutating func stutters(_ now: JourneyPace, while moves: Bool) -> Bool {
            guard moves else {
                began = nil
                return false
            }
            guard let before = began else {
                began = now
                return false
            }
            if now.stutters(since: before) { return true }
            if now.seconds - before.seconds >= 2 { began = now }
            return false
        }
    }

    public mutating func shone(_ stop: Int) { lit.insert(stop) }

    public mutating func holds(megabytes: Int?) {
        guard let megabytes else { return }
        self.megabytes = max(self.megabytes ?? 0, megabytes)
    }

    public var line: String {
        let rate = seconds > 0 ? Int((Double(pictures) / seconds).rounded()) : 0
        return "\(rate) pictures a second, \(late) of \(pictures) late, \(stalls) stops, longest \(Int((longest * 1_000).rounded())) ms, "
            + "\(bright) photos in their own light, memory at most \(megabytes.map { "\($0) MB" } ?? "not measured")"
    }
}
