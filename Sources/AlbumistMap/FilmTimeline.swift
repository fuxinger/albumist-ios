import Foundation

/// The clock of the trip film (`TripFlight`) in the app: turns the screen's clock (seconds, as the display link gives
/// them) into the film's time, frame by frame.
///
/// - It starts once the screen runs smoothly (`isWarm`): building Apple's 3D map holds the screen at first (the Mac
///   proof, 2.12.2026: 1.5 s before the first frame, then 2.2 s without one), and the title card's numbers would stand
///   still meanwhile.
/// - At each of the film's `reveals` (the map shows again after the cover or a full-screen photo) it waits until the
///   hidden map has visited the next flight's views and drawn its picture (`FilmPreloader`), at most `longestWait`:
///   the photo stays a little longer instead of the map showing grey tiles (blind check 6, S3; Fuchs 2.12.2026: "3D
///   baut sich nicht schnell genug auf"). The title card at the start stays until the map is drawn, at most
///   `longestTitle` in all (Fuchs 2.12.2026: "am Anfang ist noch nicht alles fertig geladen").
/// - A late frame never makes the film jump: the film moves on by at most `longestStep` per frame, so after a hitch
///   it goes on from where it was (Fuchs 2.12.2026: "es ruckelt noch etwas").
/// - Paused, it stands still; going on carries on from the same moment.
/// - In beginning A (`FilmOpening.signature`) the light draws the route slower while the hidden map still loads (Fable:
///   „Lädt die Karte noch, zeichnet der Lichtpunkt langsamer: Die Linie ist die Ladeanzeige.“): within `slowWindow` the
///   film runs at `slowPace` until the map is drawn.
public struct FilmTimeline: Sendable {
    /// The longest the film waits at a reveal for the map: then it shows what is there.
    public static let longestWait = 4.0
    /// The longest the title card stays (until the reveal at 0 or before), from when it appeared, pauses not counted:
    /// the trip's numbers show meanwhile.
    public static let longestTitle = 10.0
    /// The most the film moves on in one frame (two frames at 30 a second).
    public static let longestStep = 1.0 / 15
    /// The film starts after this many frames in a row, each within `FilmMeasurement.hitch` of the one before ...
    public static let warmFrames = 3
    /// ... or this long after its first frame.
    public static let longestWarmUp = 4.0
    /// Beginning A starts once the paper's line has its place on the map (`ready`; the app: `FilmMap.placePaper`, from
    /// the markers the map's own line goes through, once they stood `FilmLight.settle` on the drawn picture), at most this
    /// long after its first frame: the paper shows its time alone meanwhile. Placed from the map's first picture, before
    /// it had lifted its markers, the line moved 6.7 points while the light drew it (Mac run 47211920293).
    public static let longestReady = 2.0
    /// The film's pace in `slowWindow` while the map loads, and how long it takes from one pace to the other: never a
    /// jolt in the light's drawing.
    public static let slowPace = 0.5
    public static let paceEase = 0.3
    /// Seconds of real playback watched (without pauses, background time, warm-up or map waits) before a free film
    /// counts as used (E30-28).
    public static let claimAfter = 10.0

    public let start: Double
    public let end: Double
    public let reveals: [Double]
    /// Beginning A's drawing of the route (the film's times, `TripFlight.drawingWindow`), where the film runs slower
    /// while the map loads; nil in every other film.
    public let slowWindow: ClosedRange<Double>?
    /// The film's time now.
    public private(set) var time: Double
    /// How fast the film's time runs now against the screen's: 1, or slower in `slowWindow` while the map loads.
    public private(set) var pace = 1.0
    public private(set) var isRunning = true
    /// Whether the screen runs smoothly and the film has started.
    public private(set) var isWarm = false
    /// How long the film stood at its start until then, from its first frame (seconds).
    public private(set) var warmUp = 0.0
    /// Seconds of active playback watched since `isWarm`, excluding pauses, background time and map waits (E30-28).
    public private(set) var activePlayed = 0.0
    /// How long the title card has shown so far, pauses not counted (seconds): from when it appeared (`titleSince`,
    /// else the first frame) until the reveal at 0 or before.
    public private(set) var titleSeconds = 0.0
    /// The waits at reveals so far: how long each took and whether it ended because the map was drawn.
    public private(set) var waits: [Wait] = []

    public struct Wait: Hashable, Sendable {
        public var seconds: Double
        public var mapDrawn: Bool
    }

    /// The screen's time the title card appeared, if before the first frame (paused before it: when it went on).
    private var titleSince: Double?
    private var hasStarted = false
    /// Frames in a row so far within `FilmMeasurement.hitch` of the one before, until the film is warm.
    private var smoothFrames = 0
    /// The screen's time of the last frame (nil before the first one and after a pause).
    private var lastNow: Double?
    /// The next reveal ahead (an index into `reveals`).
    private var nextReveal = 0
    /// When the film began to wait at `reveals[nextReveal]`, in the screen's time.
    private var waitingSince: Double?
    /// Paused while waiting: how long it had waited by then.
    private var waitedBeforePause: Double?

    /// `titleSince`: the screen's time the title card appeared, before the film's first frame (the film was worked
    /// out and its map built meanwhile).
    public init(start: Double, end: Double, reveals: [Double], titleSince: Double? = nil, slowWindow: ClosedRange<Double>? = nil) {
        self.start = start
        self.end = max(end, start)
        self.reveals = reveals.filter { $0 > start }.sorted()
        self.titleSince = titleSince
        self.slowWindow = slowWindow
        time = start
    }

    public init(_ flight: TripFlight, titleSince: Double? = nil) {
        self.init(start: flight.start, end: flight.duration, reveals: flight.reveals, titleSince: titleSince,
                  slowWindow: flight.drawingWindow)
    }

    public var isFinished: Bool { time >= end }
    /// Whether this playback has reached `claimAfter` (or finished a shorter film) and should claim a free film.
    public var shouldClaimFreeFilm: Bool { activePlayed >= Self.claimAfter || (isFinished && activePlayed > 0) }
    /// Whether the film stands at a reveal, waiting for the map.
    public var isWaiting: Bool { waitingSince != nil }
    /// Whether the title card still shows: the film has not passed its reveal at 0 or before.
    public var isUnderTitle: Bool { nextReveal < reveals.count && reveals[nextReveal] <= 0 }

    /// How long the film has stood at the current reveal, at `now`.
    public func waited(at now: Double) -> Double { waitingSince.map { max(now - $0, 0) } ?? 0 }

    /// The most the film still waits for the map at `now` before it shows what is there: under the title card the
    /// rest of `longestTitle`, at a photo's reveal once it waits there the rest of `longestWait`; nil before that.
    public func waitLeft(at now: Double) -> Double? {
        if isUnderTitle { return max(Self.longestTitle - titleSeconds, 0) }
        guard let since = waitingSince else { return nil }
        return max(Self.longestWait - (now - since), 0)
    }

    /// The film's time for the frame shown at `now` (the screen's clock, seconds). `mapDrawn`: the map has drawn
    /// everything since the camera last moved, and the hidden map has no views left to visit before the reveal.
    /// `ready`: the film may start (`longestReady`).
    public mutating func advance(to now: Double, mapDrawn: Bool, ready: Bool = true) -> Double {
        guard isRunning, !isFinished else {
            lastNow = nil
            return time
        }
        let gap = lastNow.map { max(now - $0, 0) }
        if isUnderTitle { titleSeconds += gap ?? (hasStarted ? 0 : max(now - (titleSince ?? now), 0)) }
        hasStarted = true
        lastNow = now
        guard isWarm else {
            warm(gap, ready: ready)
            return time
        }
        if let since = waitingSince {
            let waited = max(now - since, 0)
            let over = isUnderTitle ? titleSeconds >= Self.longestTitle : waited >= Self.longestWait
            guard mapDrawn || over else { return time }
            waits.append(Wait(seconds: waited, mapDrawn: mapDrawn))
            waitingSince = nil
            nextReveal += 1
            return time
        }
        let step = min(gap ?? 0, Self.longestStep)
        if let window = slowWindow {
            let wanted = window.contains(time) && !mapDrawn ? Self.slowPace : 1
            let change = step / Self.paceEase * (1 - Self.slowPace)
            pace = wanted < pace ? max(pace - change, wanted) : min(pace + change, wanted)
        }
        var next = min(time + step * pace, end)
        if nextReveal < reveals.count, next >= reveals[nextReveal] {
            if mapDrawn {
                nextReveal += 1
            } else {
                next = reveals[nextReveal]
                waitingSince = now
            }
        }
        if next > time {
            activePlayed += pace > 0 ? min(step, (next - time) / pace) : step
        }
        time = next
        return time
    }

    /// Before the film starts: counts the frames that came at the screen's pace (`gap`: since the frame before), and
    /// waits for `ready` at most `longestReady`.
    private mutating func warm(_ gap: Double?, ready: Bool) {
        warmUp += gap ?? 0
        smoothFrames = gap.map { $0 <= FilmMeasurement.hitch } == true ? smoothFrames + 1 : 0
        let smooth = smoothFrames >= Self.warmFrames
        if (smooth && (ready || warmUp >= Self.longestReady)) || warmUp >= Self.longestWarmUp { isWarm = true }
    }

    /// Stands still. Paused before the first frame (at `now`, the screen's time), the title card's time so far counts
    /// and the pause does not (the pause button shows from the tap on, before the film is worked out).
    public mutating func pause(at now: Double? = nil) {
        if !hasStarted, isRunning, let now, let since = titleSince {
            titleSeconds += max(now - since, 0)
            titleSince = nil
        }
        if isRunning, let since = waitingSince, let moment = now ?? lastNow { waitedBeforePause = max(moment - since, 0) }
        isRunning = false
        lastNow = nil
    }

    /// Goes on at `now`. A wait at a reveal goes on where it stood, the pause not counted (second check 2.12.2026, M1:
    /// it started again with 4 s, and the time waited before was in no report); if the map drew meanwhile it ends at
    /// the next frame. Before the first frame the title card's time counts on from `now`.
    public mutating func resume(at now: Double? = nil) {
        guard !isRunning else { return }
        isRunning = true
        if !hasStarted, let now { titleSince = now }
        if waitingSince != nil { waitingSince = now.flatMap { now in waitedBeforePause.map { now - $0 } } }
        waitedBeforePause = nil
    }
}
