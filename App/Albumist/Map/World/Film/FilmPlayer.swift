import MapKit
import QuartzCore
import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// Plays a trip film (`TripFlight`) on Apple's 3D map (`FilmMap`), frame by frame with the screen (a display link at
/// 60 frames a second): the film's clock and the hidden map's visits (`FilmPlayback`, tested on Linux with a slow
/// map) say what each frame shows, and the map and the layers over it (`TripFlightView`) show only that. While the
/// title card or a full-screen photo hides the map, the map visits the next flight's views until Apple has drawn each,
/// and the film waits at each reveal until the map has drawn its picture (Fuchs 2.12.2026: "3D baut sich nicht schnell
/// genug auf", "am Anfang ist noch nicht alles fertig geladen"). It measures how it played for the diagnostic report
/// (`FilmMeasurement`, each part on its own) and pauses in the background.
@MainActor @Observable
final class FilmPlayer {
    /// What a stop's photo says: the place and its day.
    struct Caption: Hashable, Sendable {
        var place: String
        var detail: String
        /// The combined film's lines under the place instead of its day (film review 4.12.2026, „Gesamtfilm“: at the high
        /// point „Hier hast du die meisten Fotos gemacht“, and „Dein längster Tag: 87 Fotos“ where that day was).
        var note: [String] = []

        /// What VoiceOver says: the place and its day, or the place alone (second check 2.12.2026, K2: not "Ort, ").
        var spoken: String { ([place, detail] + note).filter { !$0.isEmpty }.joined(separator: ", ") }
    }

    /// Under the title card the line that shows how far the map is comes after the film has waited this long.
    static let titleWaitShown = 0.6

    let title: String
    let when: String
    /// The trip's numbers on the title card and under the closing titles.
    let facts: FilmFacts
    let flight: TripFlight
    let captions: [Caption]
    /// The line in each time jump's veil (`FilmTexts.jump`), by jump.
    let jumpWords: [String]
    /// The small line in each flight (Fable's idea 8, `FilmTexts.leg`), by the stop it leaves; none without lines.
    let legWords: [String]
    /// The words under each side place's postcard (probe „Streiflicht“, `FilmTexts.postcard`), by stop, as VoiceOver
    /// hears them, and as the postcard shows them: the place over its day (`FilmTexts.postcardLines`).
    let postcardWords: [String]
    let postcardLines: [[String]]
    let pictures: FilmPictures
    @ObservationIgnored let map: FilmMap
    /// Fable's version 2, its finale: the photos on their way into the row above the closing titles (`FilmLineup`).
    @ObservationIgnored let lineup = FilmLineup()

    // What the layers over the map show; each is set only when it changes.
    private(set) var photo: FilmPhoto?
    /// The second photo of a stop with two (Fable's idea 5, `PhotoPair`), while it shows.
    private(set) var second: FilmSecondPhoto?
    /// Where the photo grows out of and goes back into: its stop's marker on the map (growing, the middle while the map
    /// draws the marker far from it), in the map's points.
    var photoOrigin: CGPoint?
    private(set) var cover = 1.0
    private(set) var titleShown = 1.0
    private(set) var endCard = 0.0
    private(set) var endButtons = 0.0
    /// The closing titles' three lines (`FilmFrame.endRows`): one after the other at the end of Fable's idea 9.
    private(set) var endRows: [Double] = [1, 1, 1]
    private(set) var mapDim = 0.0
    /// A time jump's veil and the jump with its line (`FilmFrame.veil`, `FilmFrame.jumpLine`).
    private(set) var veil = 0.0
    private(set) var jumpLine: FilmJumpLine?
    /// The small line in a flight while it shows (`FilmFrame.legLine`).
    private(set) var legLine: FilmLegLine?
    /// A side place's postcard while the camera passes it (`FilmFrame.postcard`), and where the map draws its place.
    var postcard: FilmPostcard?
    var postcardOrigin: CGPoint?
    /// The combined film's name of the place it flies to (`FilmFrame.approach`), and where the map draws that place.
    var approach: FilmApproach?
    var approachOrigin: CGPoint?
    /// Beginning A while its paper shows (Fable's idea 7, `FilmFrame.opening`), and its route where the map draws it
    /// (`FilmMap.paperRoute`; the film's own view of it until the map has shown the paper's camera, then gliding there,
    /// `FilmPaperGlide`).
    private(set) var opening: FilmOpeningFrame?
    /// The combined film's first seconds (film review 4.12.2026, `FilmFrame.coldOpen`): its first photo, drawing back into
    /// the paper, faded in along the film's own clock (`coldOpenAppear`).
    private(set) var coldOpen: FilmColdOpen?
    var coldOpenAppear = 0.0
    private(set) var paperRoute: FilmPaperRoute?
    /// Beginning B while its paper, name and lines show (Fable's „Mitten hinein“, `FilmFrame.midst`).
    private(set) var midst: FilmMidstFrame?
    @ObservationIgnored private var paperGlide = FilmPaperGlide()
    private(set) var isRunning = true
    private(set) var isFinished = false
    /// The screen runs smoothly and the film has started (`FilmPlayback.isWarm`): the title card's numbers count up
    /// from then on, not while building the map holds the screen.
    private(set) var isWarm = false
    /// The film waits under the title card for the map longer than the card was planned: its thin line shows how far
    /// the hidden map is (`loaded`, in steps of 5 %).
    private(set) var waitsForMap = false
    private(set) var loaded = 0.0

    @ObservationIgnored private(set) var playback: FilmPlayback
    @ObservationIgnored var measurement: FilmMeasurement
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored var nextVisit = -1
    @ObservationIgnored private var announced = -1
    @ObservationIgnored var announcedJump = -1
    @ObservationIgnored var announcedLeg = -1
    @ObservationIgnored var announcedPostcard = -1
    @ObservationIgnored private var recorded = false
    /// The stop whose photo the film measured as it began to grow (`FilmMeasurement.landed`).
    @ObservationIgnored var landedStop = -1
    /// Per stop with two photos, whether the second shows: decided as it would begin to glide in, by whether its photo
    /// (and stacked the first one's whole photo) had come. One that had not leaves the first alone on the screen.
    @ObservationIgnored var pairShows: [Int: Bool] = [:]
    /// When the memory was last measured (`FilmMemory`).
    @ObservationIgnored var memoryMeasured = -1.0
    /// The switch asked for the new film (E30-42): only then the report counts its pairs and the memory.
    @ObservationIgnored let newFilm: Bool
    @ObservationIgnored var coldPhotoSince: Double?
    #if DEBUG
    /// What the film notes while it plays (the Mac proof: Apple's camera against the plan, where each photo starts,
    /// the waits for the map); nil in the app, and not in the app's release build at all (second check 2.12.2026, K9:
    /// it writes places, which must never reach a report).
    @ObservationIgnored var log: (@MainActor (String) -> Void)?
    @ObservationIgnored var logged = (frames: 0, waits: 0, photo: -1, window: -1, view: -1, jump: -1, second: -1, opening: false, drawing: false,
                                              pops: 0, fade: false, leg: -1)
    /// Beginning A: where the paper's line lay as last noted (`FILM_PAPER_PLACED`, `FILM_PAPER_MOVED`).
    @ObservationIgnored var loggedPaper: FilmPaperRoute?
    /// Beginning A: the farthest a stop on the paper's line lay from the map's while the paper went (`FILM_OPENING_FADE`).
    @ObservationIgnored var fadeMost: FilmFadeMost?
    /// Beginning A: the film clock's `now` of the last frame, and when the light began to draw (`FILM_DRAWING`).
    @ObservationIgnored private(set) var noteNow = 0.0
    @ObservationIgnored var drawingSince: Double?
    /// The Mac proof plays the film at this share of the screen's pace, so the simulator's recording keeps up (it left out
    /// whole stretches at full pace, recording 2 of 3.12.2026); `onFrame` gets each frame's film time for a clock in the
    /// picture, by which the recording is set back to the film's own pace.
    static var proofSpeed = 1.0
    @ObservationIgnored var onFrame: (@MainActor (Double) -> Void)?
    @ObservationIgnored var proofEpoch: Double?
    /// The marker the Mac proof follows (`noteMarker`).
    @ObservationIgnored var marking: FilmMarking?
    #endif

    /// `titleSince`: when the title card appeared (`CACurrentMediaTime`); it stays at most `FilmTimeline.longestTitle`.
    /// `supports`: per leg, where the markers along the light line stand (`TripFlight.lightSupports`). `asked`: the film
    /// the switch asked for (E30-42), and `mapLook` the map it plays on: where the switch asked for the new film, the
    /// report names the film that plays (`flight.edition`: with Reduce Motion today's calm version) and that map.
    init(title: String, when: String, facts: FilmFacts, flight: TripFlight, supports: [[Double]], captions: [Caption], jumpWords: [String],
         legWords: [String] = [], postcardWords: [String] = [], postcardLines: [[String]] = [], pictures: FilmPictures, size: CGSize,
         titleSince: Double, asked: FilmEdition = .today, mapLook: FilmMapLook = .satellite) {
        self.title = title
        self.when = when
        self.facts = facts
        self.flight = flight
        self.captions = captions
        self.jumpWords = jumpWords
        self.legWords = legWords
        self.postcardWords = postcardWords
        self.postcardLines = postcardLines
        self.pictures = pictures
        map = FilmMap(flight: flight, supports: supports, pictures: pictures, size: size, mapLook: mapLook)
        playback = FilmPlayback(flight, titleSince: titleSince)
        measurement = FilmMeasurement(stops: flight.stops.count, calm: flight.calm, length: flight.duration - flight.start)
        // The new film's switch only: which film really plays and on which map (second check of #120, K4: with Reduce
        // Motion today's calm version, never „journey“); today's film's report stays as main's.
        newFilm = asked == .journey
        if asked == .journey {
            measurement.edition = flight.edition
            measurement.mapLook = mapLook
        }
        // Both slow the screen down: the report names them (second check 2.12.2026, M1).
        measurement.lowPowerAtStart = ProcessInfo.processInfo.isLowPowerModeEnabled
        measurement.warmthAtStart = Self.warmth()
        pictures.arrived = { [weak map = self.map] stop in map?.photoArrived(stop) }
        show(flight.frame(at: flight.start), screenTime: nil)
    }

    // MARK: Playing

    func start() {
        guard link == nil, !isFinished else { return }
        let link = CADisplayLink(target: FilmTick(player: self), selector: #selector(FilmTick.tick(_:)))
        // 60 frames a second, as the app's other animations (no `CADisableMinimumFrameDurationOnPhone`, see
        // `PhotoGridTicker`); 30 only when the system asks for it (Low Power Mode, heat).
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    /// Stands still; `now` is when it was asked to, before the film was ready (`TripFlightView`).
    func pause(at now: Double = CACurrentMediaTime()) {
        guard isRunning, !isFinished else { return }
        isRunning = false
        playback.pause(at: now)
        measurement.paused()
        link?.isPaused = true
    }

    func resume() {
        guard !isRunning, !isFinished else { return }
        isRunning = true
        playback.resume(at: CACurrentMediaTime())
        link?.isPaused = false
    }

    /// The film closes (or plays again): the frame clock stops, the photos go, the report keeps how it played.
    func stop() {
        link?.invalidate()
        link = nil
        pictures.stopAll()
        record()
        map.end()
    }

    fileprivate func tick(_ link: CADisplayLink) {
        let screen = link.targetTimestamp
        #if DEBUG
        let now = proofTime(screen)
        #else
        let now = screen
        #endif
        var drawn = map.isDrawnForView
        #if DEBUG
        if let log { noteMarker(drawn: drawn, now: now, log: log) }
        #endif
        // Under the cover: where the map draws the stop the hidden map looks at, so it lands in the middle (`FilmAim`).
        if drawn, let stop = playback.stopToAim, let below = map.below(ofStop: stop) {
            #if DEBUG
            let lifts = playback.aim.lifts
            #endif
            if playback.measureAim(stop: stop, below: below, height: Double(map.view.bounds.height), at: now) {
                drawn = false
                #if DEBUG
                if let log, playback.aim.lifts != lifts { noteAim(lifts, log: log) }
                #endif
            }
        }
        // While the map shows the film's camera: where it draws the point the camera looks at, so the next frame keeps
        // it in the middle (`FilmFollow`; the fifth recording: the line's end ran to the top of the screen, a lake
        // arrived 368 points above the middle).
        let focus = map.focusBelow()
        if let focus { playback.measureFocus(below: focus, height: Double(map.view.bounds.height)) }
        // Beginning A starts once the paper's line has its place on the map (`mayStart`); today's film at once, as main.
        let frame = playback.frame(at: now, drawn: drawn, ready: flight.edition == .today || mayStart)
        if playback.isWarm {
            if !isWarm {
                isWarm = true
                #if DEBUG
                log?(String(format: "FILM_WARM warmUp=%.2f title=%.2f", playback.timeline.warmUp, playback.timeline.titleSeconds))
                #endif
            }
            measurement.frame(at: screen, part: flight.part(at: playback.time), period: link.targetTimestamp - link.timestamp)
            measurement.map(at: screen, seen: frame.mapShows, loading: map.isLoading, drawing: !map.isDrawn)
        }
        show(frame, screenTime: now)
        #if DEBUG
        onFrame?(playback.time)
        noteNow = now
        if let log {
            note(frame, time: playback.time, log: log)
            noteFollow(focus, log: log)
        }
        #endif
        if playback.isFinished { finish() }
    }

    private func finish() {
        isFinished = true
        link?.invalidate()
        link = nil
        pictures.releaseFinished(keepingLarge: flight.lineupPhotos ? flight.visits.indices.last : nil)
        measurement.finished = true
        record()
    }

    /// Also when closed before its first frame: else the report named the film before it (second check 2.12.2026, M1).
    private func record() {
        guard !recorded else { return }
        recorded = true
        measurement.take(playback)
        measurement.photosAsked = pictures.asked
        measurement.photosSharp = pictures.sharp
        if newFilm {
            measurement.pairs = flight.pairs.count
            measurement.pairsShown = pairShows.values.filter { $0 }.count
        }
        measurement.photosMissing = pictures.missing.count
        measurement.photosNoAnswer = pictures.unanswered.count
        measurement.loadFailures = map.loadFailures
        measurement.lowPowerAtEnd = ProcessInfo.processInfo.isLowPowerModeEnabled
        measurement.warmthAtEnd = Self.warmth()
        WorldMapDiagnostics.store(film: measurement)
        #if DEBUG
        let notes = map.lightNotes
        log?(String(format: "FILM_LIGHT_SUM growing=%ld missing=%ld underMarker=%ld slowest=%.1f largestLiftStep=%.1f misread=%ld",
                    notes.growing, notes.missing, notes.underMarker, notes.slowest, map.largestLiftStep, map.misreadLifts))
        for line in measurement.lines { log?("FILM_REPORT \(line)") }
        #endif
    }

    /// The iPhone's warmth in the report's words (`ProcessInfo.ThermalState`).
    private static func warmth() -> String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: "nominal"
        case .fair: "fair"
        case .serious: "serious"
        case .critical: "critical"
        @unknown default: "unknown"
        }
    }
}

// MARK: - Each frame

extension FilmPlayer {
    private func show(_ frame: FilmFrame, screenTime: Double?) {
        map.show(frame, camera: playback.appleCamera, time: playback.time)
        showCards(frame)
        // The new film's parts (E30-42); today's film has none of them, as main.
        if flight.edition == .journey { showJourney(frame, screenTime: screenTime) }
        // The photo grows out of its marker and goes back into it, frame by frame (`follow`); not while the map shows a
        // view of the hidden map under the photo.
        if let shown = frame.photo, shown.growth < 1, !playback.isVisiting { follow(shown) }
        let (first, next) = paired(frame.photo, frame.second)
        if first != photo { photo = first }
        if next != second { second = next }
        if newFilm { measureMemory() }
        keepPictures()
        announce(frame.photo)
        let waits = screenTime.map { playback.waitsUnderTitle(at: $0) > Self.titleWaitShown } ?? false
        if waits != waitsForMap { waitsForMap = waits }
        let share = (playback.loaded * 20).rounded(.down) / 20
        if share != loaded { loaded = share }
    }

    /// The cover, the title card, the closing titles and how far the map is hidden in `frame`, each set only when it
    /// changes.
    private func showCards(_ frame: FilmFrame) {
        if cover != frame.cover { cover = frame.cover }
        if titleShown != frame.title { titleShown = frame.title }
        if endCard != frame.endCard { endCard = frame.endCard }
        if endButtons != frame.endButtons { endButtons = frame.endButtons }
        if endRows != frame.endRows { endRows = frame.endRows }
        if mapDim != frame.mapDim { mapDim = frame.mapDim }
    }

    /// What only the new film shows in `frame` (E30-42): the row at the end, the lines and cards, the paper's route, the
    /// postcards and the names on the way in, and what VoiceOver says of them.
    private func showJourney(_ frame: FilmFrame, screenTime: Double?) {
        lineup.update(frame, flight: flight, map: map)
        showLines(frame)
        updateColdOpenAppear()
        if let opening = frame.opening, let route = map.paperRoute ?? flight.paperRoute {
            let shown = paperGlide.route(to: route, now: screenTime ?? 0, slowly: opening.paper >= 0.999)
            if shown != paperRoute { paperRoute = shown }
        }
        speakJump(frame.jumpLine)
        speakLeg(frame.legLine)
        showPostcard(frame.postcard)
        showApproach(frame.approach)
    }

    /// A time jump's veil and its line, the small line in a flight and the beginnings' cards in `frame`, each set only
    /// when it changes.
    private func showLines(_ frame: FilmFrame) {
        if veil != frame.veil { veil = frame.veil }
        if jumpLine != frame.jumpLine { jumpLine = frame.jumpLine }
        if legLine != frame.legLine { legLine = frame.legLine }
        if opening != frame.opening { opening = frame.opening }
        if coldOpen != frame.coldOpen { coldOpen = frame.coldOpen }
        if midst != frame.midst { midst = frame.midst }
    }

    /// VoiceOver says the place and day when its photo fills the screen.
    private func announce(_ photo: FilmPhoto?) {
        guard let photo, photo.caption > 0.5, photo.stop != announced, captions.indices.contains(photo.stop) else { return }
        announced = photo.stop
        guard UIAccessibility.isVoiceOverRunning else { return }
        UIAccessibility.post(notification: .announcement, argument: captions[photo.stop].spoken)
    }
}

/// The display link's target: a display link keeps its target alive, so it holds the player weakly, and a player
/// that went away without `stop()` ends its display link at the next frame (as `DisplayLinkTarget`).
@MainActor private final class FilmTick: NSObject {
    weak var player: FilmPlayer?

    init(player: FilmPlayer) {
        self.player = player
        super.init()
    }

    @objc func tick(_ link: CADisplayLink) {
        guard let player else {
            link.invalidate()
            return
        }
        player.tick(link)
    }
}
