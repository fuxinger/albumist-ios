#if ALBUMIST_OWNER
import Foundation
import AlbumistCore
import AlbumistEngine

/// The checks of the big self-test. The first ones are the rules of the self-test every user has (`SelfCheck`, A157), looked at now
/// instead of after the next analysis, and its night part whole: every hour and every world in one go, where the night takes some of
/// them each time. They only read.
enum OwnerChecks {
    /// S1 to S5 and V1 to V4 on the library as it would be shown now.
    static func rules(_ found: SelfCheckFindings, numbers: OwnerNumbers, seconds: Double) -> [OwnerReport.CheckResult] {
        SelfCheckKind.allCases.compactMap { kind in
            if let count = found.counts[kind] {
                let suggestions = (found.subjects[kind] ?? []).compactMap(numbers.number(of:)).sorted()
                return .init(code: kind.rawValue, isFault: !kind.isSuspicion, count: count, why: nil,
                             suggestions: Array(suggestions.prefix(OwnerReport.subjectsKept)), seconds: seconds)
            }
            return found.skipped[kind].map {
                .init(code: kind.rawValue, isFault: !kind.isSuspicion, count: nil, why: $0.rawValue, suggestions: [], seconds: nil)
            }
        }
    }

    /// Every change of the library that must not change its trips (N1, N2), each with its own line.
    static let changes: [SelfCheckDetection.Change] = [.hoursLater(1)] + SelfCheckDetection.hours.map { .hoursLater($0) }
        + SelfCheckDetection.World.allCases.map { .world($0) } + (1...3).map { .order(seed: $0) } + [.everyPhotoTwice]

    /// What `change` is called in the report.
    static func code(of change: SelfCheckDetection.Change) -> String {
        switch change {
        case .hoursLater(let hours): "\(change.kind.rawValue) \(hours) h later"
        case .world(let world): "\(change.kind.rawValue) \(world.rawValue)"
        case .order(let seed): "\(change.kind.rawValue) order \(seed)"
        case .everyPhotoTwice: change.kind.rawValue
        }
    }

    /// The code of the first line: trips a detection right now finds otherwise than the analysis stored them.
    static let detectedNow = "D1 detected now"

    /// The lines of `detection` when it could not begin at all.
    static func noDetection(because why: SelfCheckKind.Skip) -> [OwnerReport.CheckResult] {
        [.init(code: detectedNow, isFault: false, count: nil, why: why.rawValue, suggestions: [], seconds: nil)]
            + changes.map { .init(code: code(of: $0), isFault: true, count: nil, why: why.rawValue, suggestions: [], seconds: nil) }
    }

    /// The trips of the library found again on changed copies of it. `stop` is asked all the time; what was not looked at until then
    /// says so. `progress`: how many of the detections are done, of `changes.count + 1`.
    static func detection(_ detection: SelfCheckDetection, stored: SelfCheckDetection.Trips, stoppingWhen stop: () -> Bool = { false },
                          progress: (Int) -> Void = { _ in }) -> [OwnerReport.CheckResult] {
        var results: [OwnerReport.CheckResult] = []
        func note(_ code: String, _ count: Int?, isFault: Bool = true, why: String? = nil, how: [String]? = nil, since: ContinuousClock.Instant) {
            let seconds = count == nil ? nil : Double((since.duration(to: .now) / .milliseconds(1)).rounded()) / 1_000
            results.append(.init(code: code, isFault: isFault, count: count, why: why, suggestions: [], seconds: seconds, how: how))
        }
        let begun = ContinuousClock.now
        guard let baseline = try? detection.baseline(stoppingWhen: stop) else { return noDetection(because: .stopped) }
        // No fault for sure: a photo or an answer may have come since the analysis.
        note(detectedNow, baseline.trips.symmetricDifference(stored).count, isFault: false, since: begun)
        progress(1)
        for (index, change) in changes.enumerated() {
            let started = ContinuousClock.now
            do {
                let difference = try detection.difference(after: change, from: baseline, homeMayChange: true, stoppingWhen: stop)
                note(code(of: change), difference.count, how: difference.isEmpty ? nil : story(of: difference, in: detection, after: change), since: started)
                if difference.byHome > 0 {
                    note("\(SelfCheckKind.tripsDependOnTheHome.rawValue) \(code(of: change))", difference.byHome, isFault: false, since: started)
                }
            } catch is SelfCheckDetection.NothingToCompare {
                note(code(of: change), nil, why: SelfCheckKind.Skip.notWithThisLibrary.rawValue, since: started)
            } catch {
                note(code(of: change), nil, why: SelfCheckKind.Skip.stopped.rawValue, since: started)
            }
            progress(index + 2)
        }
        return results
    }

    /// The trips there are on one side only, a few of them, in numbers: how to make the case again.
    static func story(of difference: SelfCheckDetection.Difference, in detection: SelfCheckDetection, after change: SelfCheckDetection.Change) -> [String] {
        func lines(_ side: String, _ trips: SelfCheckDetection.Trips, _ library: SelfCheckDetection) -> [String] {
            trips.compactMap { library.shape(of: $0)?.description }.sorted().prefix(tripsTold).map { "\(side): \($0)" }
        }
        return lines("gone", difference.gone, detection) + lines("new", difference.new, detection.changed(by: change))
    }

    private static let tripsTold = 3
}
#endif
