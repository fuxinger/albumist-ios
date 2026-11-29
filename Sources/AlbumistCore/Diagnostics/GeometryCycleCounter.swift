/// One geometry action's swings (finding Z7, UI runs only): SwiftUI logs "Geometry action is
/// cycling between duplicate values" without naming the `onGeometryChange` or
/// `onScrollGeometryChange` it means. `GeometryCycleWatch` in the app keeps one counter per site
/// (and per instance where the site names one) and notes each value the action gets; a value that
/// comes back after exactly one other value (A, B, A) is a cycle. A site's cycles are logged only
/// at a few counts (`isReported`), so a cycling site cannot flood the log. Pure, so the rule is tested on
/// Linux (`GeometryCycleCounterTests`).
public struct GeometryCycleCounter: Sendable {
    /// The cycle counts at which the app logs a fault.
    public static let reportedCounts: Set<Int> = [1, 10, 100, 1_000]

    public private(set) var cycles = 0
    /// Calls with the same value as the last one (as printed): an action is called only when its
    /// value changed, so the value is never equal to itself (NaN) or changed below what is printed.
    public private(set) var repeats = 0
    /// The value noted last, and the one before it.
    public private(set) var last: String?
    public private(set) var beforeLast: String?

    public init() {}

    /// Notes the action's new value; true when it closes a cycle (equal to the value two calls
    /// back, different from the last one).
    public mutating func note(_ value: String) -> Bool {
        let cycled = beforeLast == value && last != nil && last != value
        if last == value { repeats += 1 }
        beforeLast = last
        last = value
        if cycled { cycles += 1 }
        return cycled
    }

    /// Whether a site's cycle count is one to log.
    public static func isReported(_ count: Int) -> Bool { reportedCounts.contains(count) }
}
