import Foundation

/// The clock of the trip film (`TripFlight`) in the app: turns the screen's clock (seconds, as the display link gives
/// them) into the film's time, frame by frame.
///
/// - At each of the film's `reveals` (the map shows again after the cover or a full-screen photo) it waits until the
///   hidden map has visited the next flight's views and drawn its picture (`FilmPreloader`), at most `longestWait`:
///   the photo stays a little longer instead of the map showing grey tiles (blind check 6, S3; Fuchs 2.12.2026: "3D
///   baut sich nicht schnell genug auf"). Under the title card at the start it waits up to `longestIntroWait` (Fuchs
///   2.12.2026: "am Anfang ist noch nicht alles fertig geladen").
/// - A late frame never makes the film jump: the film moves on by at most `longestStep` per frame, so after a hitch
///   it goes on from where it was (Fuchs 2.12.2026: "es ruckelt noch etwas").
/// - Paused, it stands still; going on carries on from the same moment.
public struct FilmTimeline: Sendable {
    /// The longest the film waits at a reveal for the map: then it shows what is there.
    public static let longestWait = 4.0
    /// The same under the title card at the start (a reveal at 0 or before): the trip's numbers show meanwhile.
    public static let longestIntroWait = 10.0
    /// The most the film moves on in one frame (two frames at 30 a second).
    public static let longestStep = 1.0 / 15

    public let start: Double
    public let end: Double
    public let reveals: [Double]
    /// The film's time now.
    public private(set) var time: Double
    public private(set) var isRunning = true
    /// The waits at reveals so far: how long each took and whether it ended because the map was drawn.
    public private(set) var waits: [Wait] = []

    public struct Wait: Hashable, Sendable {
        public var seconds: Double
        public var mapDrawn: Bool
    }

    /// The screen's time of the last frame (nil before the first one and after a pause).
    private var lastNow: Double?
    /// The next reveal ahead (an index into `reveals`).
    private var nextReveal = 0
    /// When the film began to wait at `reveals[nextReveal]`, in the screen's time.
    private var waitingSince: Double?

    public init(start: Double, end: Double, reveals: [Double]) {
        self.start = start
        self.end = max(end, start)
        self.reveals = reveals.filter { $0 > start }.sorted()
        time = start
    }

    public init(_ flight: TripFlight) {
        self.init(start: flight.start, end: flight.duration, reveals: flight.reveals)
    }

    public var isFinished: Bool { time >= end }
    /// Whether the film stands at a reveal, waiting for the map.
    public var isWaiting: Bool { waitingSince != nil }

    /// How long the film has stood at the current reveal, at `now`.
    public func waited(at now: Double) -> Double { waitingSince.map { max(now - $0, 0) } ?? 0 }

    /// The film's time for the frame shown at `now` (the screen's clock, seconds). `mapDrawn`: the map has drawn
    /// everything since the camera last moved, and the hidden map has no views left to visit before the reveal.
    public mutating func advance(to now: Double, mapDrawn: Bool) -> Double {
        guard isRunning, !isFinished else {
            lastNow = nil
            return time
        }
        let step = min(max(now - (lastNow ?? now), 0), Self.longestStep)
        lastNow = now
        if let since = waitingSince {
            let waited = max(now - since, 0)
            let longest = reveals[nextReveal] <= 0 ? Self.longestIntroWait : Self.longestWait
            guard mapDrawn || waited >= longest else { return time }
            waits.append(Wait(seconds: waited, mapDrawn: mapDrawn))
            waitingSince = nil
            nextReveal += 1
            return time
        }
        var next = min(time + step, end)
        if nextReveal < reveals.count, next >= reveals[nextReveal] {
            if mapDrawn {
                nextReveal += 1
            } else {
                next = reveals[nextReveal]
                waitingSince = now
            }
        }
        time = next
        return time
    }

    public mutating func pause() {
        isRunning = false
        lastNow = nil
    }

    /// Goes on; a wait at a reveal starts again (the map may have drawn meanwhile).
    public mutating func resume() {
        guard !isRunning else { return }
        isRunning = true
        if waitingSince != nil { waitingSince = nil }
    }
}
