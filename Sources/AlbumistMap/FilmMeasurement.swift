import Foundation
import AlbumistCore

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
    /// What the cards of the stops showed (`FilmPhotoArrivals`); nil in a report from before 24.12.2026.
    public var cards: FilmPhotoArrivals.Measured?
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
    /// The map while it showed (not under the cover, nor under the black of a photo or a photo filling the screen), by
    /// Apple's map's own word (Fuchs' acceptance list, point 6: no grey, empty or blurry moment while the map shows):
    /// seconds it was still loading its data (from `mapViewWillStartLoadingMap` to `mapViewDidFinishLoadingMap`, on
    /// the iPhone the network) and the longest stretch of that; seconds it had not drawn all it showed (`FilmMap.isDrawn`;
    /// on the Mac in the cloud the drawing itself was slow, 2.12.2026) and the longest stretch; how often loading
    /// failed. Nil in a report from before 2.12.2026, as all below.
    public var loadingSeen: Double?
    public var longestLoadingSeen: Double?
    public var drawingSeen: Double?
    public var longestDrawingSeen: Double?
    public var loadFailures: Int?
    /// The photos that grew out of their stop's marker (point 9: each place lands in the middle of the picture, and the
    /// photo grows out of exactly there): how many, how many began farther than `offMiddle` of the map's height from
    /// its middle, the farthest (points), and how many began while the map had not drawn all it showed (Mac proof
    /// 2.12.2026, run 46894411639: each marker began 85 to 790 points above the middle, and came there seconds later).
    public var landings: Int?
    public var landingsOff: Int?
    public var farthestLanding: Int?
    public var landingsDrawing: Int?
    /// The largest step of a growing or shrinking photo from one frame to the next, points: it follows its marker, so a
    /// marker the map moves late moves the photo at once.
    public var largestPhotoStep: Int?
    /// The new film behind the hidden switch (E30-42): which film played (with Reduce Motion today's calm version, second
    /// check of #120, K4) and on which map; nil where the switch did not ask for it, today's film, whose report stays as
    /// it was. Only then: its stops with two photos (Fable's idea 5: the rule should find a pair at 30 to 60 % of the
    /// stops), those whose second photo came in time, and the app's memory at its largest while it played, megabytes.
    /// Counts only, never a place, a name, a photo or a coordinate.
    public var edition: FilmEdition?
    public var mapLook: FilmMapLook?
    public var pairs: Int?
    public var pairsShown: Int?
    public var memoryPeak: Int?
    /// Film update v2 (22.12.2026), counts only: how many photos opened the film, at how many stops the photos stood as a
    /// fan, and how long the flights' pictures of the ground lay over Apple's map, seconds (`FilmGroundCover`).
    public var openingPhotos: Int?
    public var fans: Int?
    public var bridged: Double?
    /// At how many of those the first photo swung (`FilmSwing`), and how long the iPhone worked on average to find out whether and how.
    public var swings: Int?
    public var swingSeconds: Double?
    /// The flights' pictures of the ground (`TripFlight.groundShots`), counts and seconds only: how many the film asked for, how
    /// many of them were there as it set off, and how long the iPhone took for one on average. The film waits for them at most
    /// `FilmTimeline.longestLoad`; how fast an iPhone takes them no Mac tells.
    public var grounds: Int?
    public var groundsReady: Int?
    public var groundSeconds: Double?
    /// How far Apple's map was off the lens the pictures lie by as they first covered it (`FilmLens.apple`), points.
    public var lensOff: Double?
    /// The album around the film (A185); nil in a report from before 23.12.2026 and for today's film.
    public var book: TravelBookMeasurement?
    /// Its sound (E30-146); nil in a report from before 24.12.2026.
    public var sound: FilmSoundMeasurement?
    /// What of its waits lay under the album, seconds: nobody saw a map that stood there.
    public var waitedHidden: Double?
    /// Where its memory went, and what held its frames up; nil for today's film and in a report from before 24.12.2026.
    public var memory: FilmMemoryMeasurement?
    public var work: FilmWorkMeasurement?
    /// How still its light line lay, and where it may have shown grey (Z557, Z558); nil as the two above.
    public var line: FilmLineMeasurement?
    public var bare: FilmBareMeasurement?

    /// Frames of one part of the film (`FilmPart`).
    public struct Part: Codable, Hashable, Sendable {
        public var played = 0.0
        public var intervals = 0
        public var hitches = 0
        /// Milliseconds.
        public var longestFrame = 0
    }

    /// A photo that began farther than this share of the map's height from its middle did not land in the middle.
    public static let offMiddle = 0.05

    public init(stops: Int = 0, calm: Bool = false, length: Double = 0) {
        self.stops = stops
        self.calm = calm
        self.length = length
        loadingSeen = 0
        longestLoadingSeen = 0
        drawingSeen = 0
        longestDrawingSeen = 0
        loadFailures = 0
        landings = 0
        landingsOff = 0
        farthestLanding = 0
        landingsDrawing = 0
        largestPhotoStep = 0
    }

    private var lastFrame: Double?
    /// The screen's time of the last frame `map(at:seen:loading:drawing:)` was told of, and the stretches until then.
    private var lastMapFrame: Double?
    private var loadingStretch = 0.0
    private var drawingStretch = 0.0
    private var lastBridge: Double?

    enum CodingKeys: String, CodingKey, CaseIterable {
        case stops, calm, length, played, frames, intervals, slowFrames, hitches, longestFrame, waits, waited, waitsTimedOut
        case photosAsked, photosSharp, photosMissing, finished, warmUp, titleCard, preloadDrawn, preloadUndrawn, preloadSkipped, parts
        case allowedRate, lowPowerAtStart, lowPowerAtEnd, warmthAtStart, warmthAtEnd, photosNoAnswer
        case loadingSeen, longestLoadingSeen, drawingSeen, longestDrawingSeen, loadFailures
        case landings, landingsOff, farthestLanding, landingsDrawing, largestPhotoStep
        case edition, mapLook, pairs, pairsShown, memoryPeak
        case openingPhotos, fans, swings, swingSeconds, bridged, grounds, groundsReady, groundSeconds, lensOff
        case book, sound, waitedHidden, memory, work, line, bare, cards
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
    public mutating func paused() {
        lastFrame = nil
        lastMapFrame = nil
        loadingStretch = 0
        drawingStretch = 0
    }

    /// The map at the frame shown at `now` (the screen's clock, seconds): whether it showed, and whether Apple's map
    /// was still loading its data and had not drawn all it showed. The time since the frame before counts as it is now.
    public mutating func map(at now: Double, seen: Bool, loading: Bool, drawing: Bool) {
        defer { lastMapFrame = now }
        guard let last = lastMapFrame else { return }
        let gap = min(max(now - last, 0), 1)
        loadingStretch = seen && loading ? loadingStretch + gap : 0
        drawingStretch = seen && drawing ? drawingStretch + gap : 0
        if seen, loading { loadingSeen = (loadingSeen ?? 0) + gap }
        if seen, drawing { drawingSeen = (drawingSeen ?? 0) + gap }
        longestLoadingSeen = max(longestLoadingSeen ?? 0, loadingStretch)
        longestDrawingSeen = max(longestDrawingSeen ?? 0, drawingStretch)
    }

    /// Whether pictures of the ground lay over the map from the film's second `time` on.
    public mutating func bridge(at time: Double, shows: Bool) {
        if let lastBridge { bridged = (bridged ?? 0) + min(max(time - lastBridge, 0), 1) }
        lastBridge = shows ? time : nil
    }

    /// A photo began to grow out of its stop's marker `offset` points from the middle of a map `height` points high;
    /// `drawing`: the map had not drawn all it showed then. A marker the map does not show counts as off the middle.
    public mutating func landed(offset: Double?, height: Double, drawing: Bool) {
        landings = (landings ?? 0) + 1
        if drawing { landingsDrawing = (landingsDrawing ?? 0) + 1 }
        guard let offset, offset.isFinite else {
            landingsOff = (landingsOff ?? 0) + 1
            return
        }
        if offset > Self.offMiddle * height { landingsOff = (landingsOff ?? 0) + 1 }
        farthestLanding = max(farthestLanding ?? 0, Int(min(offset, 100_000).rounded()))
    }

    /// A growing or shrinking photo moved by `step` points from one frame to the next.
    public mutating func photoMoved(by step: Double) {
        guard step.isFinite else { return }
        largestPhotoStep = max(largestPhotoStep ?? 0, Int(min(step, 100_000).rounded()))
    }

    /// The waits of the film's clock (`FilmTimeline.waits`).
    public mutating func take(_ waits: [FilmTimeline.Wait]) {
        self.waits = waits.count
        waited = waits.reduce(0) { $0 + $1.seconds }
        waitsTimedOut = waits.filter { !$0.mapDrawn }.count
        let hidden = waits.reduce(0) { $0 + $1.hidden }
        if hidden > 0 { waitedHidden = hidden }
    }

    /// Its memory, its work, its light line and its bare map, and the most memory of it all in the line it has always had.
    public mutating func take(_ memory: FilmMemoryMeasurement, _ work: FilmWorkMeasurement, _ line: FilmLineMeasurement, _ bare: FilmBareMeasurement) {
        (self.memory, self.work, self.line, self.bare) = (memory, work, line, bare)
        if memory.most > 0 { memoryPeak = memory.most }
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
        // Kept on the iPhone: a damaged time gives "?", never a crash (`DiagnosticNumbers`, second review of Z84).
        let rate = played > 0 ? DiagnosticNumbers.whole(Double(intervals) / played) : "0"
        let end = finished ? "to the end" : frames == 0 ? "closed before it started" : "closed before the end"
        let allowed = allowedRate.map { " of \($0) allowed" } ?? ""
        var lines = [
            "map film last: stops \(stops), calm \(calm ? "yes" : "no"), length \(Self.seconds(length)) s, "
                + "played \(Self.seconds(played)) s, \(end)",
            "map film app frames \(frames) (the screen's ticks the app got, not the map's own drawing), \(rate) a second\(allowed), "
                + "late \(slowFrames), hitches \(hitches), longest \(longestFrame) ms",
            "map film iPhone at the start: low power \(Self.yesNo(lowPowerAtStart)), warmth \(warmthAtStart ?? "-"); "
                + "at the end: low power \(Self.yesNo(lowPowerAtEnd)), warmth \(warmthAtEnd ?? "-")",
            "map film title card \(Self.seconds(titleCard)) s (warm-up \(warmUp) ms); waits for the map \(waits) "
                + "(\(Self.seconds(waited)) s\(waitedHidden.map { ", \(Self.seconds($0)) s under the album" } ?? "")), "
                + "shown undrawn \(waitsTimedOut); photos \(photosSharp) sharp of \(photosAsked), "
                + "missing \(photosMissing), no answer at first \(photosNoAnswer.map(String.init) ?? "-"); "
                + "hidden map views drawn \(preloadDrawn), undrawn \(preloadUndrawn), skipped \(preloadSkipped)",
            "map film parts: " + FilmPart.allCases.map { part in
                guard let counts = parts[part.rawValue], counts.played > 0 else { return "\(part.rawValue) -" }
                let rate = DiagnosticNumbers.whole(Double(counts.intervals) / counts.played)
                return "\(part.rawValue) \(rate) a second, hitches \(counts.hitches), longest \(counts.longestFrame) ms"
            }.joined(separator: "; "),
            "map film map while seen: loading \(Self.seconds(loadingSeen)) s (longest \(Self.seconds(longestLoadingSeen)) s, "
                + "failed \(Self.count(loadFailures))), not all drawn \(Self.seconds(drawingSeen)) s (longest "
                + "\(Self.seconds(longestDrawingSeen)) s); landings \(Self.count(landings)), off the middle \(Self.count(landingsOff)) "
                + "(farthest \(Self.count(farthestLanding)) pt), map not all drawn \(Self.count(landingsDrawing)); "
                + "photo moved at most \(Self.count(largestPhotoStep)) pt a frame",
        ]
        // The new film's switch only (E30-42): no line for today's film, whose report stays as it was; the film that
        // played, today's calm version too.
        if let edition {
            lines.append("map film edition \(edition.rawValue), map \(mapLook?.rawValue ?? "-"); two photos at \(Self.count(pairs)) of "
                         + "\(stops) stops, shown \(Self.count(pairsShown)); memory at most \(Self.count(memoryPeak)) MB; opening photos "
                         + "\(Self.count(openingPhotos)), fans \(Self.count(fans)), photos swung \(Self.count(swings)), "
                         + "\(Self.seconds(swingSeconds)) s each; map bridged \(Self.seconds(bridged)) s; ground pictures "
                         + "\(Self.count(grounds)), there at the start \(Self.count(groundsReady)), \(Self.seconds(groundSeconds)) s each, "
                         + "\(Self.seconds(lensOff)) pt beside the map")
        }
        if let book { lines.append(book.line) }
        if let sound { lines.append(sound.line) }
        lines += (memory?.lines ?? []) + (work?.lines ?? []) + [line?.line, bare?.line, cards?.line].compactMap(\.self)
        return lines
    }

    static func seconds(_ value: Double) -> String {
        String((value * 10).rounded() / 10)
    }

    static func seconds(_ value: Double?) -> String {
        value.map { seconds($0) } ?? "-"
    }

    static func count(_ value: Int?) -> String {
        value.map(String.init) ?? "-"
    }

    static func yesNo(_ value: Bool?) -> String {
        value.map { $0 ? "yes" : "no" } ?? "-"
    }
}
