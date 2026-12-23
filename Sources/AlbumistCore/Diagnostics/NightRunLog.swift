import Foundation

/// The overnight runs for the diagnostic report (Z491, Fuchs' iPhone 23.12.2026: 3,347 photos still without the name of their
/// town five weeks after the first analysis, and the report could not say whether a night run ever came, how long it had or
/// what it asked Apple). Times, counts and reasons only, nothing about the photos or places.
public struct NightRunLog: Codable, Equatable, Sendable {
    /// One night run, from iOS's call to its end.
    public struct Run: Codable, Equatable, Sendable {
        public var started: Date
        /// Nil: it never came to its end (iOS ended the app during it, or it still runs).
        public var ended: Date?
        /// How it ended: "finished", "held by the user's Pause", "stopped thermal" (`PauseReason`), "cut off", "not started or
        /// cut off".
        public var outcome: String?
        /// Heat, battery and power at its end.
        public var device: String?
        /// The device stopped its last pass (`PauseReason`).
        public var stopped: String?
        /// Lookups Apple answered or refused in this run.
        public var lookups = 0
        /// Apple's limit for lookups ended them.
        public var throttled = false
        /// Photos without the name of their town at its end, and of them those Apple was asked about and named none for.
        /// Nil: the run did not get that far.
        public var open: Int?
        public var answeredWithoutTown: Int?

        public init(started: Date) {
            self.started = started
        }
    }

    /// The newest runs, newest last.
    public private(set) var runs: [Run] = []
    /// How many runs iOS started since this log exists.
    public private(set) var count = 0
    /// The runs kept.
    public static let kept = 5

    public init() {}

    public mutating func begin(at date: Date) {
        count += 1
        runs.append(Run(started: date))
        if runs.count > Self.kept { runs.removeFirst(runs.count - Self.kept) }
    }

    /// A pass of the run in progress ended with these counts; a run has up to three passes.
    public mutating func pass(lookups: Int, throttled: Bool, open: Int, answeredWithoutTown: Int, stopped: String?) {
        guard var run = runs.last, run.ended == nil else { return }
        run.lookups += lookups
        run.throttled = throttled
        run.open = open
        run.answeredWithoutTown = answeredWithoutTown
        run.stopped = stopped
        runs[runs.count - 1] = run
    }

    /// `succeeded`: the refinement went through, or there was nothing to do; `heldByPause`: the user paused the analysis.
    public mutating func end(at date: Date, succeeded: Bool, heldByPause: Bool, device: String) {
        guard var run = runs.last, run.ended == nil else { return }
        run.ended = date
        run.device = device
        run.outcome = if heldByPause { "held by the user's Pause" } else if succeeded { "finished" } else if let stopped = run.stopped {
            "stopped \(stopped)"
        } else { run.open == nil ? "not started or cut off" : "cut off" }
        runs[runs.count - 1] = run
    }

    /// The report's lines, newest run first.
    public func lines(stamp: (Date) -> String) -> [String] {
        guard !runs.isEmpty else { return ["night runs none"] }
        return ["night runs \(count)"] + runs.reversed().map { run in
            let took = run.ended.map { "\(Self.minutes($0.timeIntervalSince(run.started))), \(run.outcome ?? "?")" } ?? "no end"
            let open = run.open.map { "\($0)" } ?? "?"
            let unnamed = run.answeredWithoutTown.map { "\($0)" } ?? "?"
            return "night run \(stamp(run.started)), \(took), lookups \(run.lookups), throttled \(run.throttled), "
                + "towns open \(open), of them asked and no town named \(unnamed), \(run.device ?? "-")"
        }
    }

    /// "14 min", "40 s": a run cut off after seconds is told from one that had its time.
    private static func minutes(_ seconds: TimeInterval) -> String {
        seconds < 60 ? "\(DiagnosticNumbers.whole(seconds)) s" : "\(DiagnosticNumbers.whole(seconds / 60)) min"
    }
}
