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
    /// The words under each side place's postcard (probe „Streiflicht“, `FilmTexts.postcard`), by stop.
    let postcardWords: [String]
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
    private(set) var photoOrigin: CGPoint?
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
    private(set) var postcard: FilmPostcard?
    private(set) var postcardOrigin: CGPoint?
    /// The combined film's name of the place it flies to (`FilmFrame.approach`), and where the map draws that place.
    private(set) var approach: FilmApproach?
    private(set) var approachOrigin: CGPoint?
    /// Beginning A while its paper shows (Fable's idea 7, `FilmFrame.opening`), and its route where the map draws it
    /// (`FilmMap.paperRoute`; the film's own view of it until the map has shown the paper's camera, then gliding there,
    /// `FilmPaperGlide`).
    private(set) var opening: FilmOpeningFrame?
    /// The combined film's first seconds (film review 4.12.2026, `FilmFrame.coldOpen`): its first photo, drawing back into
    /// the paper.
    private(set) var coldOpen: FilmColdOpen?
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

    @ObservationIgnored private var playback: FilmPlayback
    @ObservationIgnored private var measurement: FilmMeasurement
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var nextVisit = -1
    @ObservationIgnored private var announced = -1
    @ObservationIgnored private var announcedJump = -1
    @ObservationIgnored private var announcedLeg = -1
    @ObservationIgnored private var announcedPostcard = -1
    @ObservationIgnored private var recorded = false
    /// Called once when real playback reaches `FilmTimeline.claimAfter` (E30-28: pauses, background and map waits excluded).
    @ObservationIgnored var onClaimFreeFilm: (@MainActor () -> Void)?
    @ObservationIgnored private var claimedFreeFilm = false
    /// The stop whose photo the film measured as it began to grow (`FilmMeasurement.landed`).
    @ObservationIgnored private var landedStop = -1
    /// Per stop with two photos, whether the second shows: decided as it would begin to glide in, by whether its photo
    /// (and stacked the first one's whole photo) had come. One that had not leaves the first alone on the screen.
    @ObservationIgnored private var pairShows: [Int: Bool] = [:]
    /// When the memory was last measured (`FilmMemory`).
    @ObservationIgnored private var memoryMeasured = -1.0
    #if DEBUG
    /// What the film notes while it plays (the Mac proof: Apple's camera against the plan, where each photo starts,
    /// the waits for the map); nil in the app, and not in the app's release build at all (second check 2.12.2026, K9:
    /// it writes places, which must never reach a report).
    @ObservationIgnored var log: (@MainActor (String) -> Void)?
    @ObservationIgnored private var logged = (frames: 0, waits: 0, photo: -1, window: -1, view: -1, jump: -1, second: -1, opening: false, drawing: false,
                                              pops: 0, fade: false, leg: -1)
    /// Beginning A: where the paper's line lay as last noted (`FILM_PAPER_PLACED`, `FILM_PAPER_MOVED`).
    @ObservationIgnored private var loggedPaper: FilmPaperRoute?
    /// Beginning A: the farthest a stop on the paper's line lay from the map's while the paper went (`FILM_OPENING_FADE`).
    @ObservationIgnored private var fadeMost: FilmFadeMost?
    /// Beginning A: the film clock's `now` of the last frame, and when the light began to draw (`FILM_DRAWING`).
    @ObservationIgnored private var noteNow = 0.0
    @ObservationIgnored private var drawingSince: Double?
    /// The Mac proof plays the film at this share of the screen's pace, so the simulator's recording keeps up (it left out
    /// whole stretches at full pace, recording 2 of 3.12.2026); `onFrame` gets each frame's film time for a clock in the
    /// picture, by which the recording is set back to the film's own pace.
    static var proofSpeed = 1.0
    @ObservationIgnored var onFrame: (@MainActor (Double) -> Void)?
    @ObservationIgnored private var proofEpoch: Double?
    /// The marker the Mac proof follows (`noteMarker`).
    @ObservationIgnored private var marking: FilmMarking?
    #endif

    /// `titleSince`: when the title card appeared (`CACurrentMediaTime`); it stays at most `FilmTimeline.longestTitle`.
    /// `supports`: per leg, where the markers along the light line stand (`TripFlight.lightSupports`).
    init(title: String, when: String, facts: FilmFacts, flight: TripFlight, supports: [[Double]], captions: [Caption], jumpWords: [String],
         legWords: [String] = [], postcardWords: [String] = [], pictures: FilmPictures, size: CGSize, titleSince: Double) {
        self.title = title
        self.when = when
        self.facts = facts
        self.flight = flight
        self.captions = captions
        self.jumpWords = jumpWords
        self.legWords = legWords
        self.postcardWords = postcardWords
        self.pictures = pictures
        map = FilmMap(flight: flight, supports: supports, pictures: pictures, size: size)
        playback = FilmPlayback(flight, titleSince: titleSince)
        measurement = FilmMeasurement(stops: flight.stops.count, calm: flight.calm, length: flight.duration - flight.start)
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
        // Beginning A starts once the paper's line has its place on the map (`mayStart`).
        let frame = playback.frame(at: now, drawn: drawn, ready: mayStart)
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
        if !claimedFreeFilm, playback.shouldClaimFreeFilm {
            claimedFreeFilm = true
            onClaimFreeFilm?()
        }
        if playback.isFinished { finish() }
    }

    #if DEBUG

    /// The film's clock in the Mac proof: `proofSpeed` of the screen's, from the first frame on.
    private func proofTime(_ screen: Double) -> Double {
        guard Self.proofSpeed != 1 else { return screen }
        let epoch = proofEpoch ?? screen
        proofEpoch = epoch
        return epoch + (screen - epoch) * Self.proofSpeed
    }

    /// The Mac proof's note of a fine-tuned aim: which stop, by how many metres.
    private func noteAim(_ before: [Double], log: @MainActor (String) -> Void) {
        for (index, lift) in playback.aim.lifts.enumerated() where index < before.count && lift != before[index] {
            log(String(format: "FILM_AIM t=%.2f stop=%ld lift=%.0f was=%.0f measurements=%ld", playback.time, index, lift, before[index],
                       playback.aim.measurements[index]))
        }
    }

    /// The Mac proof's notes of the marker of the stop the hidden map looks at, for a second from when the map has drawn
    /// the view: at first, whenever it moves by half a point, and at the end (second check 2.12.2026, N2: whether the
    /// map keeps a marker at sea level after it has drawn, and how long).
    private func noteMarker(drawn: Bool, now: Double, log: @MainActor (String) -> Void) {
        guard let stop = playback.stopToAim else {
            marking = nil
            return
        }
        if marking?.stop != stop || marking?.move != map.shownMoves {
            marking = nil
            guard drawn else { return }
        }
        guard let below = map.below(ofStop: stop) else { return }
        var mark = marking ?? FilmMarking(stop: stop, since: now, move: map.shownMoves)
        let after = now - mark.since
        guard !mark.ended else { return }
        if mark.below == nil || abs(below - (mark.below ?? below)) >= 0.5 || after >= 1 {
            log(String(format: "FILM_MARK t=%.2f stop=%ld after=%.3f below=%.1f height=%.0f drawn=%d", playback.time, stop, after, below,
                       flight.stops[stop].height, drawn ? 1 : 0))
            mark.below = below
            mark.ended = after >= 1
        }
        marking = mark
    }

    /// The Mac proof's notes (`log`).
    private func note(_ frame: FilmFrame, time: Double, log: @MainActor (String) -> Void) {
        logged.frames += 1
        let t = String(format: "%.2f", time)
        if logged.frames == 1 {
            // Fable's test for idea 3: whether the map has drawn the approach when the veil goes (no FILM_WAIT at `reveal`).
            for (index, jump) in flight.jumps.enumerated() {
                log(String(format: "FILM_JUMP jump=%ld from=%ld to=%ld km=%.0f start=%.2f cut=%.2f reveal=%.2f end=%.2f words=%@", index,
                           jump.from, jump.to, jump.meters / 1_000, jump.start, jump.cut, jump.reveal, jump.end,
                           jumpWords.indices.contains(index) ? jumpWords[index] : "-"))
            }
            for (from, words) in legWords.enumerated() { log("FILM_LEG from=\(from) words=\(words)") }
        }
        // Beginning A: how long the light took to draw the route (Fable's 2 s; slower while the map still loads).
        if let window = flight.drawingWindow {
            if time >= window.lowerBound, drawingSince == nil { drawingSince = noteNow }
            if time >= window.upperBound, !logged.drawing, let since = drawingSince {
                logged.drawing = true
                log(String(format: "FILM_DRAWING t=%@ seconds=%.2f pace=%.2f", t, noteNow - since, playback.timeline.pace))
            }
        }
        notePlaces(frame, time: time, t: t, log: log)
        if let line = frame.legLine, line.opacity > 0.5, line.from != logged.leg {
            logged.leg = line.from
            log("FILM_LEGLINE t=\(t) from=\(line.from)")
        }
        if let line = frame.jumpLine, line.jump != logged.jump {
            logged.jump = line.jump
            log(String(format: "FILM_VEIL t=%@ jump=%ld soft=%d", t, line.jump,
                       pictures.soft[flight.jumps[line.jump].to] == nil ? 0 : 1))
        }
        if logged.frames % 6 == 1 {
            let notes = map.lightNotes
            let head = map.lightHead.map { String(format: "%.1f,%.1f", $0.x, $0.y) } ?? "none"
            log(String(format: "FILM_LIGHT t=%@ head=%@ read=%ld points=%ld ms=%.2f", t, head, notes.read, notes.points, notes.milliseconds))
            let plan = frame.camera, apple = map.view.camera
            log(String(format: "FILM_CAM t=%@ plan=%.5f,%.5f,%.0f,%.1f,%.1f apple=%.5f,%.5f,%.0f,%.1f,%.1f drawn=%d", t,
                       plan.center.latitude, plan.center.longitude, plan.distance, plan.pitch, plan.heading,
                       apple.centerCoordinate.latitude, apple.centerCoordinate.longitude, apple.centerCoordinateDistance,
                       Double(apple.pitch), apple.heading, map.isDrawn ? 1 : 0))
        }
        let waits = playback.timeline.waits
        if waits.count > logged.waits, let wait = waits.last {
            logged.waits = waits.count
            log(String(format: "FILM_WAIT t=%@ seconds=%.2f drawn=%d", t, wait.seconds, wait.mapDrawn ? 1 : 0))
        }
        // Each step of the hidden map: which view of which window, and whether the map had drawn the one before.
        let preloader = playback.preloader
        if let position = preloader.position, position.window != logged.window || position.visit != logged.view {
            logged.window = position.window
            logged.view = position.visit
            let views = flight.preloads[position.window].views.count
            log("FILM_PRELOAD t=\(t) window=\(position.window) view=\(position.view + 1)/\(views) visit=\(position.visit + 1)/\(position.visits) "
                + "mapDrawn=\(map.isDrawn ? 1 : 0) drawn=\(preloader.drawn) undrawn=\(preloader.timedOut) skipped=\(preloader.skipped)")
        }
        if let second = frame.second, second.stop != logged.second, let shows = pairShows[second.stop] {
            logged.second = second.stop
            log(String(format: "FILM_PAIR t=%@ stop=%ld form=%@ shows=%d second=%d whole=%d", t, second.stop,
                       second.pair.form == .stacked ? "stacked" : "print", shows ? 1 : 0, pictures.second[second.stop] == nil ? 0 : 1,
                       pictures.whole[second.stop] == nil ? 0 : 1))
        }
        if let photo = frame.photo, photo.stop != logged.photo {
            logged.photo = photo.stop
            let marker = map.point(ofStop: photo.stop).map { String(format: "%.1f,%.1f", $0.x, $0.y) } ?? "none"
            let ground = map.groundPoint(ofStop: photo.stop).map { String(format: "%.1f,%.1f", $0.x, $0.y) } ?? "none"
            let origin = photoOrigin.map { String(format: "%.1f,%.1f", $0.x, $0.y) } ?? "none"
            log("FILM_PHOTO t=\(t) stop=\(photo.stop) marker=\(marker) ground=\(ground) origin=\(origin) "
                + "growth=\(String(format: "%.3f", photo.growth)) mapDrawn=\(map.isDrawn ? 1 : 0) loading=\(map.isLoading ? 1 : 0)")
        }
        if frame.endCard > 0, logged.frames % 30 == 0 {
            log("FILM_LOGO t=\(t) \(map.logoFrames())")
        }
    }

    #endif

    private func finish() {
        isFinished = true
        link?.invalidate()
        link = nil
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
        measurement.pairs = flight.pairs.count
        measurement.pairsShown = pairShows.values.filter { $0 }.count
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

    // MARK: Each frame

    private func show(_ frame: FilmFrame, screenTime: Double?) {
        map.show(frame, camera: playback.appleCamera, time: playback.time)
        lineup.update(frame, flight: flight, map: map)
        if cover != frame.cover { cover = frame.cover }
        if titleShown != frame.title { titleShown = frame.title }
        if endCard != frame.endCard { endCard = frame.endCard }
        if endButtons != frame.endButtons { endButtons = frame.endButtons }
        if endRows != frame.endRows { endRows = frame.endRows }
        if mapDim != frame.mapDim { mapDim = frame.mapDim }
        if veil != frame.veil { veil = frame.veil }
        if jumpLine != frame.jumpLine { jumpLine = frame.jumpLine }
        if legLine != frame.legLine { legLine = frame.legLine }
        if opening != frame.opening { opening = frame.opening }
        if coldOpen != frame.coldOpen { coldOpen = frame.coldOpen }
        if midst != frame.midst { midst = frame.midst }
        if let opening = frame.opening, let route = map.paperRoute ?? flight.paperRoute {
            let shown = paperGlide.route(to: route, now: screenTime ?? 0, slowly: opening.paper >= 0.999)
            if shown != paperRoute { paperRoute = shown }
        }
        speakJump(frame.jumpLine)
        speakLeg(frame.legLine)
        showPostcard(frame.postcard)
        showApproach(frame.approach)
        // The photo grows out of its marker and goes back into it, frame by frame (`follow`); not while the map shows a
        // view of the hidden map under the photo.
        if let shown = frame.photo, shown.growth < 1, !playback.isVisiting { follow(shown) }
        let (first, next) = paired(frame.photo, frame.second)
        if first != photo { photo = first }
        if next != second { second = next }
        measureMemory()
        keepPictures()
        announce(frame.photo)
        let waits = screenTime.map { playback.waitsUnderTitle(at: $0) > Self.titleWaitShown } ?? false
        if waits != waitsForMap { waitsForMap = waits }
        let share = (playback.loaded * 20).rounded(.down) / 20
        if share != loaded { loaded = share }
    }

    /// The photos of a stop with two as they show: the second only once its photo has come (decided as it would begin
    /// to glide in, so it never pops up later); without it the first stays on the whole screen.
    private func paired(_ photo: FilmPhoto?, _ second: FilmSecondPhoto?) -> (FilmPhoto?, FilmSecondPhoto?) {
        guard var photo, let pair = flight.visits.indices.contains(photo.stop) ? flight.visits[photo.stop].pair : nil else {
            return (photo, nil)
        }
        let stop = photo.stop
        if pairShows[stop] == nil, second?.stop == stop {
            pairShows[stop] = pictures.second[stop] != nil && (pair.form == .print || pictures.whole[stop] != nil)
                && !pictures.showsOtherThanBest(stop)
        }
        guard pairShows[stop] == true else {
            photo.pair = 0
            return (photo, nil)
        }
        return (photo, second?.stop == stop ? second : nil)
    }

    /// VoiceOver says the place and day when its photo fills the screen.
    private func announce(_ photo: FilmPhoto?) {
        guard let photo, photo.caption > 0.5, photo.stop != announced, captions.indices.contains(photo.stop) else { return }
        announced = photo.stop
        guard UIAccessibility.isVoiceOverRunning else { return }
        UIAccessibility.post(notification: .announcement, argument: captions[photo.stop].spoken)
    }
}

extension FilmPlayer {
    /// Beginning A starts once the paper's line has its place on the map (`FilmTimeline.longestReady`); the combined film
    /// (film review 4.12.2026) also once its first photo has come, or is known not to come, since it opens on it.
    fileprivate var mayStart: Bool {
        (flight.paperRoute == nil || map.paperRoute != nil) && (!flight.opensOnPhoto || pictures.large[0] != nil || pictures.missing.contains(0))
    }

    /// VoiceOver says the line of a time jump's veil once it shows („Zwei Tage später · 310 km“).
    fileprivate func speakJump(_ line: FilmJumpLine?) {
        guard let line, line.opacity > 0.5, line.jump != announcedJump, jumpWords.indices.contains(line.jump) else { return }
        announcedJump = line.jump
        guard UIAccessibility.isVoiceOverRunning else { return }
        UIAccessibility.post(notification: .announcement, argument: jumpWords[line.jump])
    }

    /// A side place's postcard and where the map draws its place, frame by frame; VoiceOver says the place and its day as
    /// its words come, as at a landing (probe „Streiflicht“: „VoiceOver sagt den Ort an“).
    fileprivate func showPostcard(_ card: FilmPostcard?) {
        if card != postcard { postcard = card }
        let origin = card.flatMap { map.point(ofStop: $0.stop) }
        if origin != postcardOrigin { postcardOrigin = origin }
        guard let card, card.caption > 0.5, card.stop != announcedPostcard, postcardWords.indices.contains(card.stop) else { return }
        announcedPostcard = card.stop
        guard UIAccessibility.isVoiceOverRunning else { return }
        UIAccessibility.post(notification: .announcement, argument: postcardWords[card.stop])
    }

    /// The combined film's name of the place it flies to, and where the map draws that place, frame by frame.
    fileprivate func showApproach(_ name: FilmApproach?) {
        if name != approach { approach = name }
        let origin = name.flatMap { map.point(ofStop: $0.stop) }
        if origin != approachOrigin { approachOrigin = origin }
    }

    /// VoiceOver says the small line in a flight once it shows (Fable's idea 8: „VoiceOver spricht dieselbe Zeile“).
    fileprivate func speakLeg(_ line: FilmLegLine?) {
        guard let line, line.opacity > 0.5, line.from != announcedLeg, legWords.indices.contains(line.from) else { return }
        announcedLeg = line.from
        guard UIAccessibility.isVoiceOverRunning else { return }
        UIAccessibility.post(notification: .announcement, argument: legWords[line.from])
    }

    /// The app's memory at its largest while the film plays, twice a second (Fable's test for idea 5: two large photos
    /// and the next one's at a time; „Speicherspitze im Diagnosebericht“).
    fileprivate func measureMemory() {
        let now = playback.time
        guard now - memoryMeasured >= 0.5 || now < memoryMeasured else { return }
        memoryMeasured = now
        if let megabytes = FilmMemory.megabytes() { measurement.memoryPeak = max(measurement.memoryPeak ?? 0, megabytes) }
    }

    /// The large photos of the stop whose photo comes next (or shows now) and of the one after it.
    fileprivate func keepPictures() {
        let time = playback.time
        let next = flight.visits.firstIndex { time < $0.closed } ?? flight.visits.count
        guard next != nextVisit else { return }
        nextVisit = next
        // Fable's version 2: the last photo lies behind the row at the end (`FilmFinalPhotoLayer`).
        pictures.keep(next == flight.visits.count && flight.lineupPhotos ? [next - 1] : [next, next + 1])
    }

    /// The photo grows out of its marker and goes back into it, where the map draws it. Growing, it starts at the middle,
    /// where the camera put the stop, while the map draws the marker far from it (`FilmPhoto.growthOrigin`). The report
    /// notes where each photo began and its largest step (`FilmMeasurement`).
    fileprivate func follow(_ shown: FilmPhoto) {
        let marker = map.point(ofStop: shown.stop)
        let size = map.view.bounds.size
        let growing = flight.visits.indices.contains(shown.stop) && playback.time < flight.visits[shown.stop].full
        var origin = marker
        if growing {
            let start = FilmPhoto.growthOrigin(marker: marker.map { (x: Double($0.x), y: Double($0.y)) }, width: Double(size.width),
                                               height: Double(size.height))
            origin = CGPoint(x: start.x, y: start.y)
        }
        if shown.stop != landedStop {
            landedStop = shown.stop
            let offset = marker.map { hypot(Double($0.x - size.width / 2), Double($0.y - size.height / 2)) }
            if growing { measurement.landed(offset: offset, height: Double(size.height), drawing: !map.isDrawn) }
        } else if let origin, let before = photoOrigin {
            measurement.photoMoved(by: hypot(Double(origin.x - before.x), Double(origin.y - before.y)) * (1 - shown.growth))
        }
        if origin != photoOrigin { photoOrigin = origin }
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

#if DEBUG
extension FilmPlayer {
    /// The Mac proof's notes of the camera following the point it looks at (`FilmFollow`), every sixth frame it follows:
    /// where the map drew that point (points under the middle), the lift given beyond `FilmAim`'s now, the camera given
    /// (the third wow draft's notes had no tilt), and the readings left out as too coarse and the times it let go.
    fileprivate func noteFollow(_ focus: Double?, log: @MainActor (String) -> Void) {
        let follow = playback.follow
        guard follow.isFollowing, logged.frames % 6 == 1 else { return }
        let below = focus.map { String(format: "%.1f", $0) } ?? "none"
        log(String(format: "FILM_FOLLOW t=%.2f below=%@ extra=%.0f readings=%ld farthest=%.0f distance=%.0f pitch=%.1f coarse=%ld released=%ld",
                   playback.time, below, follow.extra, follow.readings, follow.farthestOff, playback.appleCamera.distance,
                   playback.appleCamera.pitch, follow.coarse, follow.releases))
    }

    /// Where the map draws the stops as beginning A's paper begins to go (from where the paper's line has them), and where
    /// the light is as each photo springs up at the end (Fable's idea 9: at its stop, if all goes well).
    fileprivate func notePlaces(_ frame: FilmFrame, time: Double, t: String, log: @MainActor (String) -> Void) {
        // When the paper's line came to lie where the map draws the route, and how far it moved from the film's own view;
        // then each time it moved after the map (how far).
        if let placed = map.paperRoute, let lens = flight.paperRoute, placed != loggedPaper {
            let drawn = frame.opening.map { String(format: "%.2f", $0.drawn) } ?? "none"
            if let before = loggedPaper {
                log(String(format: "FILM_PAPER_MOVED t=%@ drawn=%@ by=%.1f", t, drawn, placed.farthest(from: before)))
            } else {
                log(String(format: "FILM_PAPER_PLACED t=%@ drawn=%@ moved=%.1f", t, drawn, placed.farthest(from: lens)))
            }
            loggedPaper = placed
        }
        if let opening = frame.opening, opening.paper < 1, !logged.opening, let route = paperRoute {
            logged.opening = true
            log(String(format: "FILM_PAPER t=%@ placed=%d", t, map.paperRoute == nil ? 0 : 1))
            for (stop, index) in route.stops.enumerated() {
                let drawn = route.points[index]
                let marker = map.point(ofStop: stop).map { map.view.convert($0, to: nil) }
                let off = marker.map { hypot(Double($0.x) - drawn.x, Double($0.y) - drawn.y) } ?? -1
                let shown = marker.map { String(format: "%.1f,%.1f", $0.x, $0.y) } ?? "none"
                log(String(format: "FILM_OPENING t=%@ stop=%ld paper=%.1f,%.1f map=%@ off=%.1f mapDrawn=%d", t, stop, drawn.x, drawn.y, shown,
                           off, map.isDrawn ? 1 : 0))
            }
        }
        // And over the whole time the paper goes, not only as it begins (blind check of beginning A: the two lines showed
        // from 0.2 to 0.8 s): the farthest a stop on the paper's line lies from the map's, noted once the paper is gone.
        if let opening = frame.opening, opening.paper > 0, opening.paper < 1, let route = paperRoute {
            var most = fadeMost ?? FilmFadeMost(at: t)
            most.frames += 1
            for (stop, index) in route.stops.enumerated() {
                guard let marker = map.point(ofStop: stop).map({ map.view.convert($0, to: nil) }) else { continue }
                let off = hypot(Double(marker.x) - route.points[index].x, Double(marker.y) - route.points[index].y)
                if off > most.off { (most.off, most.stop, most.at) = (off, stop, t) }
                most.seen = max(most.seen, off * opening.paper)
            }
            fadeMost = most
        } else if let most = fadeMost, !logged.fade {
            logged.fade = true
            log(String(format: "FILM_OPENING_FADE t=%@ most=%.1f stop=%ld at=%@ frames=%ld seen=%.1f", t, most.off, most.stop, most.at, most.frames,
                       most.seen))
        }
        while logged.pops < flight.pops.count, time >= flight.pops[logged.pops] {
            let stop = logged.pops
            logged.pops += 1
            let place = map.point(ofStop: stop), light = map.lightHead
            let off = place.flatMap { place in light.map { hypot(Double(place.x - $0.x), Double(place.y - $0.y)) } } ?? -1
            log(String(format: "FILM_POP t=%@ stop=%ld place=%@ light=%@ off=%.1f side=%.1f lean=%.0f titles=%.1f", t, stop,
                       place.map { String(format: "%.1f,%.1f", $0.x, $0.y) } ?? "none", light.map { String(format: "%.1f,%.1f", $0.x, $0.y) } ?? "none",
                       off, flight.standingSide, flight.leans.indices.contains(stop) ? flight.leans[stop] * 180 / .pi : 0, flight.titles ?? -1))
        }
    }
}

/// A stop's marker as the Mac proof follows it for a second (`FilmPlayer.noteMarker`): from when the map had drawn the
/// view looking at it, for which move of the camera, and the offset noted last.
private struct FilmMarking {
    let stop: Int
    let since: Double
    let move: Int
    var below: Double?
    var ended = false
}

/// Beginning A in the Mac proof (`FILM_OPENING_FADE`): the farthest a stop on the paper's line lay from the map's while the
/// paper went, at which stop and film time, over how many frames; and how much of that was seen at most: how far apart
/// times how much the paper still showed, in points (`TripFlightCombinedTests.oneLine`: at most 1).
private struct FilmFadeMost {
    var off = 0.0
    var stop = -1
    var at: String
    var frames = 0
    var seen = 0.0
}
#endif

/// The app's memory as the system counts it against its limit (`phys_footprint`), in megabytes.
enum FilmMemory {
    static func megabytes() -> Int? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        guard result == KERN_SUCCESS else { return nil }
        return Int(info.phys_footprint / 1_048_576)
    }
}
