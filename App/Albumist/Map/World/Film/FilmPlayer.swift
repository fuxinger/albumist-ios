import MapKit
import QuartzCore
import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// Plays a trip film (`TripFlight`) on Apple's 3D map (`FilmMap`) at 60 fps (`CADisplayLink`), separating 60-Hz motion
/// streams (`FilmMotion`, `H3`) from low-frequency scene state and recording `FilmMeasurement`.
@MainActor @Observable
final class FilmPlayer {
    /// What a stop's photo says: the place and its day.
    struct Caption: Hashable, Sendable {
        var place: String
        var detail: String
        var note: [String] = []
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
    @ObservationIgnored let lineup = FilmLineup()
    @ObservationIgnored let motion = FilmMotion()

    private(set) var activePhotoStop: Int?
    var photo: FilmPhoto? { get { motion.photo } set { if motion.photo != newValue { motion.photo = newValue } } }
    var second: FilmSecondPhoto? { get { motion.second } set { if motion.second != newValue { motion.second = newValue } } }
    var photoOrigin: CGPoint? { get { motion.photoOrigin } set { if motion.photoOrigin != newValue { motion.photoOrigin = newValue } } }
    var cover: Double { get { motion.cover } set { if motion.cover != newValue { motion.cover = newValue } } }
    private(set) var titleShown = 1.0
    private(set) var endCard = 0.0
    private(set) var endButtons = 0.0
    private(set) var endRows: [Double] = [1, 1, 1]
    var mapDim: Double { get { motion.mapDim } set { if motion.mapDim != newValue { motion.mapDim = newValue } } }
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

    @ObservationIgnored var playback: FilmPlayback
    @ObservationIgnored var measurement: FilmMeasurement
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored var nextVisit = -1
    @ObservationIgnored private var announced = -1
    @ObservationIgnored var announcedJump = -1
    @ObservationIgnored var announcedLeg = -1
    @ObservationIgnored var announcedPostcard = -1
    @ObservationIgnored private var recorded = false
    @ObservationIgnored private var stopped = false
    /// The stop whose photo the film measured as it began to grow (`FilmMeasurement.landed`).
    @ObservationIgnored var landedStop = -1
    /// Per stop with two photos, whether the second shows: decided as it would begin to glide in, by whether its photo
    /// (and stacked the first one's whole photo) had come. One that had not leaves the first alone on the screen.
    @ObservationIgnored var pairShows: [Int: Bool] = [:]
    /// Per landing, once as it begins: whether its photos fan out (`decideFan`), and where one that takes its time shows them.
    @ObservationIgnored var fanShows: [Int: Bool] = [:]
    @ObservationIgnored var showcases: [Int: FilmShowcaseStage] = [:]
    /// ... and whether its first photo swings there (`decideSwing`).
    @ObservationIgnored var swingShows: [Int: Bool] = [:]
    @ObservationIgnored lazy var swingRenderer = FilmSwingRenderer(gauge: gauge)
    /// The memory and the work it takes, for the report.
    @ObservationIgnored let gauge = FilmGauge()
    /// The switch asked for the new film (E30-42): only then the report counts its pairs and the memory.
    @ObservationIgnored let newFilm: Bool
    @ObservationIgnored var coldPhotoSince: Double?
    /// The album that opens the film, and the one that closes it (A185); nil in a film without them. The closing one shows (`isInAlbum`).
    @ObservationIgnored var book: TravelBookPlayer?
    @ObservationIgnored var farewell: TravelBookFarewellPlayer?
    var isInAlbum = false
    /// What it sounds like (E30-146); nil in a film without sound.
    @ObservationIgnored var sound: FilmSoundPlayer?
    @ObservationIgnored var hasNoFarewell = false
    #if ALBUMIST_OWNER
    /// Our own landscape in place of Apple's map (A244): only in the sample film of Fuchs' own builds.
    @ObservationIgnored var own: OwnWorld?
    #endif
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
    @ObservationIgnored var proofClock: FilmProofClock?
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
        playback = FilmPlayback(flight, titleSince: titleSince, longestLoad: Self.longestLoad)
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
        if flight.opensOnPhoto { pictures.loadColdOpenIfNeeded() }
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
        guard newFilm else { return }
        gauge.start()
        map.light.waited = { [weak gauge] in gauge?.lineDrawn(waited: $0) }
    }

    /// Stands still; `now` is when it was asked to, before the film was ready (`TripFlightView`).
    func pause(at now: Double = CACurrentMediaTime()) {
        guard isRunning, !isFinished else { return }
        isRunning = false
        playback.pause(at: now)
        #if ALBUMIST_OWNER
        holdOwnWorld(now: now)
        #endif
        measurement.paused()
        gauge.paused()
        link?.isPaused = true
        book?.pause()
    }

    func resume() {
        guard !isRunning, !isFinished else { return }
        isRunning = true
        playback.resume(at: CACurrentMediaTime())
        link?.isPaused = false
        book?.resume()
    }

    /// The film closes (or plays again): the frame clock stops, the photos go, the report keeps how it played.
    func stop() {
        guard !stopped else { return }
        stopped = true
        link?.invalidate()
        link = nil
        pictures.stopAll()
        record()
        book?.close()
        farewell?.close()
        #if ALBUMIST_OWNER
        closeOwnWorld()
        #endif
        map.end()
    }

    func tick(_ link: CADisplayLink) {
        let screen = link.targetTimestamp
        gauge.frame(at: screen, period: link.targetTimestamp - link.timestamp, scale: Double(map.view.traitCollection.displayScale))
        #if DEBUG
        let now = proofTime(screen)
        #else
        let now = screen
        #endif
        var drawn = map.isDrawnForView
        #if DEBUG
        if let log { noteMarker(drawn: drawn, now: now, log: log) }
        #endif
        if drawn, readsMap(at: now) { drawn = false }
        // While the map shows the film's camera: where it draws the point the camera looks at, so the next frame keeps
        // it in the middle (`FilmFollow`; the fifth recording: the line's end ran to the top of the screen, a lake
        // arrived 368 points above the middle).
        let focus = map.focusBelow()
        if let focus { playback.measureFocus(below: focus, height: Double(map.view.bounds.height)) }
        // Beginning A starts once the paper's line has its place on the map (`mayStart`); today's film at once, as main.
        let frame = playback.frame(at: now, drawn: drawn, ready: flight.edition == .today || mayStart, openAt: openFan,
                                   grounds: flight.edition == .today || FilmSnapshotGround.shared.isComplete,
                                   isHeld: book.map { !$0.isAtCut } ?? false, ownGround: ownGround)
        if let book, !book.filmIsReady, playback.isLoaded { book.filmIsReady = true }
        if playback.isWarm {
            if !isWarm {
                isWarm = true
                noteBecameWarm()
                #if DEBUG
                log?(String(format: "FILM_WARM warmUp=%.2f title=%.2f", playback.timeline.warmUp, playback.timeline.titleSeconds))
                #endif
            }
            measurement.frame(at: screen, part: flight.part(at: playback.time), period: link.targetTimestamp - link.timestamp)
            measurement.map(at: screen, seen: frame.mapShows, loading: !map.isOwn && map.isLoading, drawing: !map.isOwn && !map.isDrawn)
        }
        show(frame, screenTime: now)
        #if ALBUMIST_OWNER
        leadOwnWorld(now: now)
        #endif
        sayGoodbye()
        noteForReport(frame, at: screen)
        #if DEBUG
        // While the album covers the map, the recording's clock is the album's (`TripFlightView.openBook`).
        if book?.isAtCut ?? true { onFrame?(playback.time) }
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
        let keepLast = flight.lineupPhotos && !map.editorialFinale.keepsMapVisible ? flight.visits.indices.last : nil
        pictures.releaseFinished(keepingLarge: keepLast)
        measurement.finished = true
        if isInAlbum { farewell?.goOn(from: playback.time - (flight.farewell ?? 0)) }
        record()
    }

    /// Also when closed before its first frame: else the report named the film before it (second check 2.12.2026, M1).
    private func record() {
        guard !recorded else { return }
        recorded = true
        gauge.stop()
        gauge.looksAway()
        measurement.take(playback)
        measurement.photosAsked = pictures.asked
        measurement.photosSharp = pictures.sharp
        if newFilm {
            measurement.pairs = flight.pairs.count
            measurement.pairsShown = pairShows.values.filter { $0 }.count
            measurement.take(gauge.memory, gauge.work.measured, gauge.line.measured, gauge.bare.measured)
        }
        if let book {
            var line = book.measurement
            farewell?.report(into: &line, isShown: isInAlbum)
            measurement.book = line
        }
        if let sound { measurement.sound = sound.measurement }
        measurement.photosMissing = pictures.missing.count
        measurement.photosNoAnswer = pictures.unanswered.count
        measurement.cards = pictures.arrivals.measured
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
}

// MARK: - Each frame

extension FilmPlayer {
    /// The picture of this moment once more: what lies under a film that stands still has changed.
    func showAgain() { show(flight.frame(at: playback.time), screenTime: nil) }

    private func show(_ film: FilmFrame, screenTime: Double?) {
        var frame = film
        // The new film's parts (E30-42); today's film has none of them, as main.
        if flight.edition == .journey { syncMapDrawBridge(frame) }
        #if ALBUMIST_OWNER
        standOnOwnWorld(&frame, at: playback.time)
        #endif
        map.show(frame, camera: map.isOwn ? frame.camera : playback.appleCamera, time: playback.time)
        showCards(frame)
        if flight.edition == .journey { showJourney(frame, screenTime: screenTime) }
        // The photo grows out of its marker and goes back into it, frame by frame (`follow`); not while the map shows a
        // view of the hidden map under the photo.
        if let shown = frame.photo, shown.growth < 1, !playback.isVisiting { follow(shown) }
        decideFan(frame.photo)
        let (first, next) = paired(frame.photo, frame.second)
        if first?.stop != activePhotoStop { activePhotoStop = first?.stop }
        photo = first
        second = next
        showWords(first)
        let nextParallax = flight.photoParallax(at: playback.time, photo: first)
        if motion.parallax != nextParallax { motion.parallax = nextParallax }
        updateHighlightMontage(first)
        keepPictures()
        announce(frame.photo)
        let waits = screenTime.map { playback.waitsUnderTitle(at: $0) > Self.titleWaitShown } ?? false
        if waits != waitsForMap { waitsForMap = waits }
        let share = ((ownProgress ?? playback.loaded(grounds: FilmSnapshotGround.shared.share)) * 20).rounded(.down) / 20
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
        lineup.update(frame, flight: flight, map: map, time: playback.time)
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
