#if ALBUMIST_OWNER
import Foundation

/// The trips as they lie side by side: the oldest first, the newest last, where the thread ends.
enum VoyageOrder {
    /// `days`: the first and the last day of each trip; those nobody knows stand before the others, in the order they came in.
    static func inTime<ID: Hashable>(_ trips: [(id: ID, days: ClosedRange<Int>?)]) -> [ID] {
        trips.enumerated().sorted { one, other in
            let a = one.element.days, b = other.element.days
            return (a?.upperBound ?? .min, a?.lowerBound ?? .min, one.offset) < (b?.upperBound ?? .min, b?.lowerBound ?? .min, other.offset)
        }.map(\.element.id)
    }

    /// Width for height up to which a photo counts as upright.
    static let upright = 0.9

    /// The photos to try, best first: upright ones before the others, of which the screen shows only a third. One far down the row is no longer
    /// beautiful enough for that.
    static func tries<ID>(_ photos: [(id: ID, aspect: Double?)], among: Int = 14, most: Int = 5) -> [ID] {
        let near = photos.prefix(among), upright = near.filter { ($0.aspect ?? 1.5) <= Self.upright }
        // The best of the others follows after two: a sharp photo in landscape format before a third blurry upright one.
        let rest = near.filter { ($0.aspect ?? 1.5) > Self.upright }
        return Array((upright.prefix(3) + rest).prefix(most)).map(\.id)
    }
}

/// What needs the person now, the most pressing first (the order of today's start page, `StartTopCards`): the page names only the first one, in
/// a small capsule, and how many more there are.
enum VoyageNeed: Int, CaseIterable, Hashable, Sendable, Comparable {
    /// Making or taking back albums was interrupted.
    case unfinishedAlbums
    /// The decisions did not come back from the backup yet.
    case backup
    /// Where the home is, or whether a place is one.
    case home
    /// Suggestions are open again after an update.
    case rechecked
    /// Albumist sees only a few photos.
    case access
    /// The analysis was paused by the person, or it ended and waits.
    case paused
    case waiting

    static func < (a: VoyageNeed, b: VoyageNeed) -> Bool { a.rawValue < b.rawValue }

    /// The one the capsule names, and how many others wait.
    static func first(of needs: Set<VoyageNeed>) -> (need: VoyageNeed, more: Int)? { needs.min().map { ($0, needs.count - 1) } }
}
#endif
