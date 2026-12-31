import Foundation

/// When the analysis catches up with changes in Photos (`LibraryChangeWatcher`): a moment after the last of several in a row, so an album and
/// its photos start one check. While iCloud brings photos the changes never end, and each began the wait anew: on a new iPhone nothing was
/// looked at before the last photo had come (BEFUNDE Z836). So it begins at the latest `longest` after the first of the row.
public struct CatchUpPace: Sendable {
    /// So long nothing changed.
    public static let quiet: TimeInterval = 3
    /// Least time between the end of a run and the next check: each reads the whole library and warms the iPhone.
    public static let gap: TimeInterval = 20
    public static let longest: TimeInterval = 60
    private var first: Date?

    public init() {}

    /// A change came: how long the check waits from now, instead of any wait before. `lastRun`: when the last run ended.
    public mutating func wait(at now: Date, lastRun: Date?) -> TimeInterval {
        // The clock was set back: the row begins now.
        let begun = first.map { min($0, now) } ?? now
        first = begun
        let quiet = min(Self.quiet, max(0, begun.addingTimeInterval(Self.longest).timeIntervalSince(now)))
        let gap = lastRun.map { Self.gap - max(0, now.timeIntervalSince($0)) } ?? 0
        return max(quiet, gap)
    }

    /// The wait is over: the next change begins a new row.
    public mutating func ended() { first = nil }
}
