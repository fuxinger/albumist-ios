import Foundation

/// What the diagnostic report says about the last trip film played (`TripFlight`), measured on the iPhone (E30-18:
/// frame rate and loading only measured on an iPhone; Fuchs 2.12.2026: "es ruckelt noch etwas", "3D baut sich nicht
/// schnell genug auf"). Counts and times only, in English like the rest of the report: no place, no coordinate, no
/// name, nothing about home.
///
/// The frames are the screen's ticks the app got (its display link): whether the app kept up. Whether Apple's map drew
/// a new picture in each of them it does not say; that a screen recording on the iPhone shows (second check
/// 2.12.2026, M1). A frame is late against the pace the system allows then (`frame(at:part:period:)`): in Low Power
/// Mode or when the iPhone is hot it may be 30 a second, and the report names both states at the start and the end.
public struct FilmMeasurement: Codable, Hashable, Sendable {
    /// A frame more than this many of the screen's own periods after the one before counts as late (60 a second:
    /// 25 ms) ...
    public static let lateFrames = 1.5
    /// ... and one later than this, and than three periods, is a hitch the eye sees (60 a second: 50 ms).
    public static let hitch = 0.05
    /// The screen's period when the display link does not give one: 60 a second.
    public static let usualPeriod = 1.0 / 60

    public var stops = 0
    public var calm = false
    /// The film's own length (`TripFlight.duration - start`), seconds.
    public var length = 0.0
    /// How long it played on the screen from its start (`FilmTimeline.isWarm`), waits included, pauses not.
    public var played = 0.0
    public var frames = 0
    /// Times between two frames measured (not across a pause).
    public var intervals = 0
    public var slowFrames = 0
    public var hitches = 0
    /// The longest time between two frames, milliseconds.
    public var longestFrame = 0
    public var waits = 0
    /// Seconds waited at reveals in all.
    public var waited = 0.0
    /// Waits that ended at `FilmTimeline.longestWait` before the map was drawn.
    public var waitsTimedOut = 0
    /// Photos the film asked for, those that came sharp, and those it showed small or not at all.
    public var photosAsked = 0
    public var photosSharp = 0
    public var photosMissing = 0
    /// Whether the film ran to its end (not closed before).
    public var finished = false
    /// The fastest pace the screen allowed while it played, frames a second (nil in a report from before 2.12.2026).
    public var allowedRate: Int?
    /// Low Power Mode and the iPhone's warmth (`ProcessInfo.ThermalState`: nominal, fair, serious, critical) when the
    /// film started and when it ended.
    public var lowPowerAtStart: Bool?
    public var lowPowerAtEnd: Bool?
    public var warmthAtStart: String?
    public var warmthAtEnd: String?
    /// Stops whose photo Photos did not give in time at first: asked once more, then the stop's next best photo. Counted
    /// also when that came (second check 2.12.2026, N5): how often Photos was busy, not what the film missed
    /// (`photosMissing`).
    public var photosNoAnswer: Int?
    /// How long the film stood at its first frame until the screen ran smoothly (building Apple's map), milliseconds;
    /// its frames are not counted above.
    public var warmUp = 0
    /// How long the title card showed until the map did, from the tap on, pauses not counted (at most
    /// `FilmTimeline.longestTitle`).
    public var titleCard = 0.0
    /// Views the hidden map drew before they showed, views it left undrawn after `FilmPreloader.longestView`, and views
    /// it left because the film went on first (`FilmPreloader`).
    public var preloadDrawn = 0
    public var preloadUndrawn = 0
    public var preloadSkipped = 0
    /// Each part of the film on its own, by `FilmPart.rawValue`: where it stutters, if it does.
    public var parts: [String: Part] = [:]

    /// Frames of one part of the film (`FilmPart`).
    public struct Part: Codable, Hashable, Sendable {
        public var played = 0.0
        public var intervals = 0
        public var hitches = 0
        /// Milliseconds.
        public var longestFrame = 0
    }

    public init(stops: Int = 0, calm: Bool = false, length: Double = 0) {
        self.stops = stops
        self.calm = calm
        self.length = length
    }

    private var lastFrame: Double?

    enum CodingKeys: String, CodingKey {
        case stops, calm, length, played, frames, intervals, slowFrames, hitches, longestFrame, waits, waited, waitsTimedOut
        case photosAsked, photosSharp, photosMissing, finished, warmUp, titleCard, preloadDrawn, preloadUndrawn, preloadSkipped, parts
        case allowedRate, lowPowerAtStart, lowPowerAtEnd, warmthAtStart, warmthAtEnd, photosNoAnswer
    }

    /// A frame shown at `now` (the screen's clock, seconds), in `part` of the film; `period`: the screen's time per
    /// frame then, as the display link gives it (`targetTimestamp - timestamp`).
    public mutating func frame(at now: Double, part: FilmPart? = nil, period: Double? = nil) {
        defer { lastFrame = now }
        frames += 1
        let period = min(max(period ?? Self.usualPeriod, 1.0 / 240), 0.1)
        let rate = Int((1 / period).rounded())
        allowedRate = max(allowedRate ?? 0, rate)
        guard let last = lastFrame else { return }
        let gap = max(now - last, 0)
        let milliseconds = Int((gap * 1_000).rounded())
        let hitch = gap > max(Self.hitch, 3 * period)
        intervals += 1
        played += min(gap, 1)
        if gap > Self.lateFrames * period { slowFrames += 1 }
        if hitch { hitches += 1 }
        longestFrame = max(longestFrame, milliseconds)
        guard let part else { return }
        var counts = parts[part.rawValue] ?? Part()
        counts.intervals += 1
        counts.played += min(gap, 1)
        if hitch { counts.hitches += 1 }
        counts.longestFrame = max(counts.longestFrame, milliseconds)
        parts[part.rawValue] = counts
    }

    /// The film was paused: the time until the next frame does not count.
    public mutating func paused() { lastFrame = nil }

    /// The waits of the film's clock (`FilmTimeline.waits`).
    public mutating func take(_ waits: [FilmTimeline.Wait]) {
        self.waits = waits.count
        waited = waits.reduce(0) { $0 + $1.seconds }
        waitsTimedOut = waits.filter { !$0.mapDrawn }.count
    }

    /// What the film's clock and the hidden map counted (`FilmPlayback`).
    public mutating func take(_ playback: FilmPlayback) {
        take(playback.timeline.waits)
        warmUp = Int((playback.timeline.warmUp * 1_000).rounded())
        titleCard = playback.timeline.titleSeconds
        preloadDrawn = playback.preloader.drawn
        preloadUndrawn = playback.preloader.timedOut
        preloadSkipped = playback.preloader.skipped
    }

    /// The report's lines.
    public var lines: [String] {
        let rate = played > 0 ? Int((Double(intervals) / played).rounded()) : 0
        let end = finished ? "to the end" : frames == 0 ? "closed before it started" : "closed before the end"
        let allowed = allowedRate.map { " of \($0) allowed" } ?? ""
        return [
            "map film last: stops \(stops), calm \(calm ? "yes" : "no"), length \(Self.seconds(length)) s, "
                + "played \(Self.seconds(played)) s, \(end)",
            "map film app frames \(frames) (the screen's ticks the app got, not the map's own drawing), \(rate) a second\(allowed), "
                + "late \(slowFrames), hitches \(hitches), longest \(longestFrame) ms",
            "map film iPhone at the start: low power \(Self.yesNo(lowPowerAtStart)), warmth \(warmthAtStart ?? "-"); "
                + "at the end: low power \(Self.yesNo(lowPowerAtEnd)), warmth \(warmthAtEnd ?? "-")",
            "map film title card \(Self.seconds(titleCard)) s (warm-up \(warmUp) ms); waits for the map \(waits) "
                + "(\(Self.seconds(waited)) s), shown undrawn \(waitsTimedOut); photos \(photosSharp) sharp of \(photosAsked), "
                + "missing \(photosMissing), no answer at first \(photosNoAnswer.map(String.init) ?? "-"); "
                + "hidden map views drawn \(preloadDrawn), undrawn \(preloadUndrawn), skipped \(preloadSkipped)",
            "map film parts: " + FilmPart.allCases.map { part in
                guard let counts = parts[part.rawValue], counts.played > 0 else { return "\(part.rawValue) -" }
                let rate = Int((Double(counts.intervals) / counts.played).rounded())
                return "\(part.rawValue) \(rate) a second, hitches \(counts.hitches), longest \(counts.longestFrame) ms"
            }.joined(separator: "; "),
        ]
    }

    static func seconds(_ value: Double) -> String {
        String((value * 10).rounded() / 10)
    }

    static func yesNo(_ value: Bool?) -> String {
        value.map { $0 ? "yes" : "no" } ?? "-"
    }
}
