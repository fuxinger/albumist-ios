import Foundation
import AlbumistCore

/// How many photos a minute the image step looks at, with Albumist on screen and in the background, for the diagnostic report.
///
/// iOS 27 lets an app in the background use the Neural Engine only with a right of its own (finding Z670, E30-176: Apple's release
/// notes, 179282606). Whether that right makes the background faster is seen by comparing builds, so the numbers are kept per build.
///
/// Only time in which the image step was seen working counts: between two readings of that step in the same place, at most `maxGap`
/// apart. A longer silence means that iOS held the app, and the step's first reading may still carry the count of the step before
/// (`BatteryStretchTracker.Open`). On power or not makes no difference here, unlike for the battery. Only numbers, nothing about the photos.
public struct ImageStepPace: Codable, Sendable, Equatable {
    public struct Share: Codable, Sendable, Equatable {
        public var photos = 0
        public var seconds = 0.0

        /// Photos a minute; `nil` until there is enough to say it (`minPhotos`, `minSeconds`).
        public var perMinute: Double? {
            photos >= ImageStepPace.minPhotos && seconds >= ImageStepPace.minSeconds ? Double(photos) * 60 / seconds : nil
        }
    }

    public struct Build: Codable, Sendable, Equatable {
        public var number: String
        public var foreground = Share()
        public var background = Share()
    }

    public static let maxGap: TimeInterval = 10
    /// The builds kept: the newest and the ones before it, to compare with.
    public static let kept = 4
    /// Less is chance: a few photos, or a few seconds.
    public static let minPhotos = 50
    public static let minSeconds = 10.0

    /// Newest last.
    public private(set) var builds: [Build] = []
    /// The reading before, and whether its count belongs to its step for certain. Never stored: time in which the app did not run is no work.
    private var last: (seen: BatteryStretchTracker.Observation, settled: Bool)?

    private enum CodingKeys: String, CodingKey { case builds }

    public init() {}

    public static func == (a: ImageStepPace, b: ImageStepPace) -> Bool { a.builds == b.builds }

    /// Takes one reading of the analysis, as `BatteryStretchTracker` does.
    public mutating func observe(_ seen: BatteryStretchTracker.Observation, build: String) {
        guard seen.analysing, seen.stage == .content else { return last = nil }
        let gap = last.map { seen.now.timeIntervalSince($0.seen.now) } ?? .infinity
        // Nothing before, or too long ago: a new beginning.
        guard let before = last, gap <= Self.maxGap else { return last = (seen, false) }
        last = (seen, true)
        // A count that falls belongs to a new run; one below 0 is damaged.
        guard before.settled, before.seen.onScreen == seen.onScreen, gap > 0,
              before.seen.completed >= 0, seen.completed >= before.seen.completed else { return }
        if builds.last?.number != build {
            // A build installed again goes on where it was, as the newest.
            let known = builds.first { $0.number == build } ?? Build(number: build)
            builds = builds.filter { $0.number != build }.suffix(Self.kept - 1) + [known]
        }
        let place = seen.onScreen ? \Build.foreground : \Build.background, at = builds.count - 1
        builds[at][keyPath: place].photos = DiagnosticNumbers.sum([builds[at][keyPath: place].photos, seen.completed - before.seen.completed])
        builds[at][keyPath: place].seconds += gap
    }

    /// iOS ended the background time, or the app was held: what comes next is a new beginning.
    public mutating func pause() { last = nil }

    /// One line for support, newest build first: "photos per minute (image step): build 129 on screen 4080 (12247 in 180 s), background
    /// 790 (2381 in 181 s); build 126 …".
    public var line: String {
        guard !builds.isEmpty else { return "photos per minute (image step): not measured yet" }
        func say(_ share: Share) -> String {
            let rate = share.perMinute.map(DiagnosticNumbers.whole) ?? (share.photos == 0 && share.seconds == 0 ? "-" : "too little")
            return "\(rate) (\(share.photos) in \(DiagnosticNumbers.whole(share.seconds)) s)"
        }
        return "photos per minute (image step): " + builds.reversed().map {
            "build \($0.number) on screen \(say($0.foreground)), background \(say($0.background))"
        }.joined(separator: "; ")
    }
}
