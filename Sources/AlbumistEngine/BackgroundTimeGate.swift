import Foundation

/// Which analysis run may ask iOS for background time (iOS 26 continued processing:
/// `BGContinuedProcessingTask`, progress on the Lock Screen and in the Dynamic Island).
///
/// Apple: "The app submits this request from the foreground. Submission needs to occur as a
/// result of a person's action, such as tapping a button." (`BGContinuedProcessingTaskRequest`)
/// and "your app needs to run the task only in response to someone's action" ("Performing
/// long-running tasks on iOS and iPadOS"). App Store review 29.11.2026 (2.5.4): the app asked
/// for every long run, also the ones it starts by itself.
///
/// So each run keeps why it started (`AnalysisStartCause`), and only a run the user started
/// (a tap, the user's own change) may ask, also again when the user comes back to the app while
/// that same run is still going (the request stays the result of the user's tap; iOS may have
/// ended the time meanwhile). A run the app starts by itself never asks: the start at launch
/// (also after the app was ended, the cause is never stored), a follow-up, a retry, changes in
/// Photos, the run that goes on when the app is opened again, Shortcuts, the overnight
/// refinement. Such a run goes on while Albumist is open, and the Lock Screen shows nothing.
///
/// A task iOS started for a run shows only that run: a run that starts right after it (within
/// the task's idle gap, `ContinuedTaskHeartbeat.idleLimit`) is not carried on the user's task.
public struct BackgroundTimeGate: Sendable, Equatable {
    /// The number of the latest run since launch (0: none yet).
    public private(set) var run = 0
    /// Why the latest run started; `nil` before the first run of this launch.
    public private(set) var cause: AnalysisStartCause?
    /// Background time was asked for the latest run.
    public private(set) var askedForRun = false
    /// The latest run has ended.
    public private(set) var ended = true

    public init() {}

    /// A run starts (`AppModel.startAnalysis`, the overnight refinement with `.automatic`).
    /// Returns its number.
    @discardableResult
    public mutating func runStarted(cause: AnalysisStartCause) -> Int {
        run += 1
        self.cause = cause
        askedForRun = false
        ended = false
        return run
    }

    /// The latest run has ended (finished, paused, stopped): nothing may ask until the next start.
    public mutating func runEnded() { ended = true }

    /// The latest run may ask iOS now. `running`: the app's analysis is busy; `refining`: it is
    /// the overnight refinement seen in the app. Whether the work is long enough is the app's
    /// own check (`AppModel.keepRunningInBackgroundIfLong`).
    public func mayAsk(running: Bool, refining: Bool) -> Bool {
        running && !refining && !ended && cause?.isUserInitiated == true
    }

    /// A request for the latest run went out (`ContinuedAnalysis.begin`). Returns its number,
    /// which the task iOS starts keeps (`taskShows`).
    @discardableResult
    public mutating func asked() -> Int {
        askedForRun = true
        return run
    }

    /// A task iOS started for run `taskRun` shows the analysis now: it is busy, and it is still
    /// that run. Else the task ends as for a run that ended.
    public static func taskShows(run taskRun: Int, current: Int, running: Bool) -> Bool {
        running && taskRun == current
    }

    /// For the diagnostic report: "last run 3 tap (user), background time asked yes, ended no".
    public var summary: String {
        guard let cause else { return "last run none this launch" }
        let who = cause.isUserInitiated ? "user" : "app"
        return "last run \(run) \(cause) (\(who)), background time asked \(askedForRun ? "yes" : "no"), ended \(ended ? "yes" : "no")"
    }
}
