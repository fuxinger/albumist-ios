import Foundation

/// Numbers the app keeps itself (`UserDefaults`: MetricKit's numbers, the battery stretches, the
/// background runs; the plans' journals in the database) and adds up or rounds for the
/// diagnostic report. The values are the app's own, but a damaged one (2^40 crashes, `Int.max`,
/// a stretch ending far in the future) must neither stop the report nor end the app, as an
/// overflowing `+` or an `Int(_:)` of a `Double` beyond `Int` would (BEFUNDE Z84; the same in the
/// lines beside it, second review of Z84).
public enum DiagnosticNumbers {
    /// The sum of stored counts, a negative one as 0 (a count is never below 0), at most `Int.max`.
    public static func sum(_ counts: [Int]) -> Int {
        counts.reduce(0) { sum, count in
            let (result, overflow) = sum.addingReportingOverflow(max(0, count))
            return overflow ? Int.max : result
        }
    }

    /// `value` rounded to a whole number for a report line; "?" when it is none (not finite, or
    /// beyond `Int`).
    public static func whole(_ value: Double) -> String {
        Int(exactly: value.rounded()).map(String.init) ?? "?"
    }
}
