import MapKit
import QuartzCore
import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// Plays a trip film (`TripFlight`) on Apple's 3D map (`FilmMap`), frame by frame with the screen (a display link at
/// 60 frames a second): the film's clock (`FilmTimeline`) says the time of each frame, the film what it shows then,
/// and the map and the layers over it (`TripFlightView`) show only that. Waits at each reveal until the map has
/// drawn its picture (Fuchs 2.12.2026: "3D baut sich nicht schnell genug auf"), measures how it played for the
/// diagnostic report (`FilmMeasurement`), and pauses in the background.
@MainActor @Observable
final class FilmPlayer {
    /// What a stop's photo says: the place and its day.
    struct Caption: Hashable, Sendable {
        var place: String
        var detail: String
    }

    let title: String
    let when: String
    let flight: TripFlight
    let captions: [Caption]
    let pictures: FilmPictures
    @ObservationIgnored let map: FilmMap

    // What the layers over the map show; each is set only when it changes.
    private(set) var photo: FilmPhoto?
    /// Where the photo grows out of: its stop's marker on the map, in the map's points.
    private(set) var photoOrigin: CGPoint?
    private(set) var cover = 1.0
    private(set) var titleShown = 0.0
    private(set) var endCard = 0.0
    private(set) var mapDim = 0.0
    private(set) var isRunning = true
    private(set) var isFinished = false
    /// The film has waited a while for the map under the cover: the cover says that the map loads.
    private(set) var waitsForMap = false

    @ObservationIgnored private var timeline: FilmTimeline
    @ObservationIgnored private var measurement: FilmMeasurement
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var nextVisit = -1
    @ObservationIgnored private var announced = -1
    @ObservationIgnored private var recorded = false
    /// What the film notes while it plays (the Mac proof: Apple's camera against the plan, where each photo starts,
    /// the waits for the map); nil in the app.
    @ObservationIgnored var log: (@MainActor (String) -> Void)?
    @ObservationIgnored private var logged = (frames: 0, waits: 0, photo: -1)

    init(title: String, when: String, flight: TripFlight, captions: [Caption], pictures: FilmPictures, size: CGSize) {
        self.title = title
        self.when = when
        self.flight = flight
        self.captions = captions
        self.pictures = pictures
        map = FilmMap(flight: flight, pictures: pictures, size: size)
        timeline = FilmTimeline(flight)
        measurement = FilmMeasurement(stops: flight.stops.count, calm: flight.calm, length: flight.duration - flight.start)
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

    func pause() {
        guard isRunning, !isFinished else { return }
        isRunning = false
        timeline.pause()
        measurement.paused()
        link?.isPaused = true
    }

    func resume() {
        guard !isRunning, !isFinished else { return }
        isRunning = true
        timeline.resume()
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
        let now = link.targetTimestamp
        measurement.frame(at: now)
        let time = timeline.advance(to: now, mapDrawn: map.isDrawn)
        let frame = flight.frame(at: time)
        show(frame, screenTime: now)
        if let log { note(frame, time: time, log: log) }
        if timeline.isFinished { finish() }
    }

    /// The Mac proof's notes (`log`).
    private func note(_ frame: FilmFrame, time: Double, log: @MainActor (String) -> Void) {
        logged.frames += 1
        let t = String(format: "%.2f", time)
        if logged.frames % 6 == 1 {
            let plan = frame.camera, apple = map.view.camera
            log(String(format: "FILM_CAM t=%@ plan=%.5f,%.5f,%.0f,%.1f,%.1f apple=%.5f,%.5f,%.0f,%.1f,%.1f drawn=%d", t,
                       plan.center.latitude, plan.center.longitude, plan.distance, plan.pitch, plan.heading,
                       apple.centerCoordinate.latitude, apple.centerCoordinate.longitude, apple.centerCoordinateDistance,
                       Double(apple.pitch), apple.heading, map.isDrawn ? 1 : 0))
        }
        if timeline.waits.count > logged.waits, let wait = timeline.waits.last {
            logged.waits = timeline.waits.count
            log(String(format: "FILM_WAIT t=%@ seconds=%.2f drawn=%d", t, wait.seconds, wait.mapDrawn ? 1 : 0))
        }
        if let photo = frame.photo, photo.stop != logged.photo {
            logged.photo = photo.stop
            let marker = map.point(ofStop: photo.stop).map { String(format: "%.1f,%.1f", $0.x, $0.y) } ?? "none"
            let ground = map.groundPoint(ofStop: photo.stop).map { String(format: "%.1f,%.1f", $0.x, $0.y) } ?? "none"
            log("FILM_PHOTO t=\(t) stop=\(photo.stop) marker=\(marker) ground=\(ground) growth=\(String(format: "%.3f", photo.growth))")
        }
        if frame.endCard > 0, logged.frames % 30 == 0 {
            log("FILM_LOGO t=\(t) \(map.logoFrames())")
        }
    }

    private func finish() {
        isFinished = true
        link?.invalidate()
        link = nil
        measurement.finished = true
        record()
    }

    private func record() {
        guard !recorded, measurement.frames > 0 else { return }
        recorded = true
        measurement.take(timeline.waits)
        measurement.photosAsked = pictures.asked
        measurement.photosSharp = pictures.sharp
        measurement.photosMissing = pictures.missing.count
        WorldMapDiagnostics.store(film: measurement)
        for line in measurement.lines { log?("FILM_REPORT \(line)") }
    }

    // MARK: Each frame

    private func show(_ frame: FilmFrame, screenTime: Double?) {
        map.show(frame)
        if cover != frame.cover { cover = frame.cover }
        if titleShown != frame.title { titleShown = frame.title }
        if endCard != frame.endCard { endCard = frame.endCard }
        if mapDim != frame.mapDim { mapDim = frame.mapDim }
        // The photo grows out of its marker and goes back into it: where the map draws it, frame by frame.
        if let shown = frame.photo, shown.growth < 1 {
            let origin = map.point(ofStop: shown.stop)
            if origin != photoOrigin { photoOrigin = origin }
        }
        if frame.photo != photo { photo = frame.photo }
        keepPictures()
        announce(frame.photo)
        let waits = screenTime.map { timeline.isWaiting && cover > 0.5 && timeline.waited(at: $0) > 0.8 } ?? false
        if waits != waitsForMap { waitsForMap = waits }
    }

    /// The large photos of the stop whose photo comes next (or shows now) and of the one after it.
    private func keepPictures() {
        let time = timeline.time
        let next = flight.visits.firstIndex { time < $0.closed } ?? flight.visits.count
        guard next != nextVisit else { return }
        nextVisit = next
        pictures.keep([next, next + 1])
    }

    /// VoiceOver says the place and day when its photo fills the screen.
    private func announce(_ photo: FilmPhoto?) {
        guard let photo, photo.caption > 0.5, photo.stop != announced, captions.indices.contains(photo.stop) else { return }
        announced = photo.stop
        guard UIAccessibility.isVoiceOverRunning else { return }
        let caption = captions[photo.stop]
        UIAccessibility.post(notification: .announcement, argument: "\(caption.place), \(caption.detail)")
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
