import Foundation

/// The trip film's clock (`FilmTimeline`) and the hidden map's visits (`FilmPreloader`) together, frame by frame, as
/// the app plays them (`FilmPlayer`), so the two can be tested on Linux with a map that takes its time to draw:
///
/// - The film and the hidden map start once the screen runs smoothly (`isWarm`); until then the map shows the film's
///   first picture.
/// - At each reveal the film waits until the hidden map has visited its views and drawn the last one, the picture at
///   the reveal (at most `FilmTimeline.longestWait`; the title card stays at most `FilmTimeline.longestTitle`).
/// - While the title card or a full-screen photo hides the map, the map shows the view the hidden map visits; else
///   always the film's own camera, with the point it looks at kept in the middle as the map draws it (`FilmFollow`),
///   the correction standing still under a time jump's veil (`FilmJump`).
/// - While a stop's photos lie over the map without hiding it (the photo fan, `openAt`), the map stays with the film: no
///   hidden visits, no wait at the reveal, and the camera passes on without a cut (`TripFlight.openCamera`).
public struct FilmPlayback: Sendable {
    public let flight: TripFlight
    public private(set) var timeline: FilmTimeline
    public private(set) var preloader: FilmPreloader
    /// Whether the last frame's camera was a view of the hidden map, not the film's own.
    public private(set) var isVisiting = false
    /// Where Apple's map looks near each stop, fine-tuned under the cover (`measureAim`); the map is given
    /// `aim.apple(frame.camera)`, while it shows the film's camera with `follow`'s correction on top (`appleCamera`).
    public private(set) var aim: FilmAim
    /// Keeps the point the film's camera looks at in the middle while the map shows that camera.
    public private(set) var follow: FilmFollow
    /// The camera to give Apple's map for the last frame: the film's (or the hidden map's view), moved where Apple
    /// aims above or below the ground it draws (`FilmAim` under the cover, `FilmFollow` while the map shows).
    public private(set) var appleCamera: FilmCamera
    /// The last frame's camera (the film's).
    private var lastCamera: FilmCamera?
    /// The view the hidden map stays on for the aim: its marker settling, or the map drawing the camera the aim just
    /// changed (`FilmPreloader.longestHold`).
    private var heldView: FilmCamera?
    /// The last stop whose photos left the map in sight: its turn to the next flight can go on after them.
    private var openStop: Int?

    /// `titleSince`: the screen's time the title card appeared (`FilmTimeline`).
    public init(_ flight: TripFlight, titleSince: Double? = nil, longestLoad: Double = FilmTimeline.longestLoad) {
        self.flight = flight
        timeline = FilmTimeline(flight, titleSince: titleSince, longestLoad: longestLoad)
        preloader = FilmPreloader(flight.preloads)
        aim = FilmAim(stops: flight.stops)
        follow = FilmFollow(scalesResponse: flight.edition == .journey)
        appleCamera = flight.camera(at: flight.start)
    }

    /// The film's time of the last frame.
    public var time: Double { timeline.time }
    public var isFinished: Bool { timeline.isFinished }
    /// Whether the screen runs smoothly and the film has started (`FilmTimeline.isWarm`).
    public var isWarm: Bool { timeline.isWarm }

    /// The frame shown at `now` (the screen's clock, seconds). `drawn`: the map has drawn everything of the camera it
    /// was given last. `ready`: the film may start (beginning A: the paper's line has its place on the map,
    /// `FilmTimeline.longestReady`). `openAt`: the stop whose photos leave the map in sight now, if any. `grounds`: the
    /// flights' pictures of the ground are taken; the film waits for them all under its title, so none is taken while it plays
    /// (it stuttered in its first second and a half while the last six came, recording 50961707574), but no longer than
    /// `FilmTimeline.longestLoad`: where an iPhone needs more, the later flights' come while it plays.
    /// `isHeld`: the album still hides the map (`FilmTimeline`). `ownGround`: a ground of the film's own instead of Apple's map
    /// (`FilmWorldGround`): while it is awaited the hidden map visits nothing, and once it shows there is nothing left to load.
    public mutating func frame(at now: Double, drawn: Bool, ready: Bool = true, openAt: Int? = nil, grounds: Bool = true,
                               isHeld: Bool = false, ownGround: FilmOwnGround? = nil) -> FilmFrame {
        if ownGround == .awaited { timeline.load(for: FilmOwnGround.longestLoad) }
        let isLoaded = ownGround.map { $0 == .shows } ?? (drawn && !preloader.isBusy && (grounds || !timeline.isUnderTitle))
        let time = timeline.advance(to: now, mapDrawn: openAt != nil || isLoaded, ready: ready, isHeld: isHeld)
        var frame = flight.frame(at: time)
        if let openAt {
            openStop = openAt
            frame.mapDim = 0
        }
        if let openStop, let view = flight.openCamera(after: openStop, at: time) { frame.camera = view }
        if openAt != nil || ownGround != nil {
            isVisiting = false
        } else if timeline.isWarm,
           let view = preloader.camera(at: time, now: now, drawn: drawn, left: timeline.waitLeft(at: now), hold: heldView) {
            frame.camera = view
            isVisiting = true
        } else {
            isVisiting = false
        }
        if !isVisiting || heldView != frame.camera { heldView = nil }
        lastCamera = frame.camera
        // Under a time jump's veil the map draws the picture where the approach shows again (`FilmJump`): it is given
        // one camera there, the correction standing as it was, so the map can say it has drawn it. Corrected in every
        // frame it never did, and at each of the 11 jumps of the Mac proof of 3.12.2026 (run 47019949987) the film
        // waited the longest, 4 s, under the veil. The map's readings still tell the correction where Apple aims there,
        // and it moves on as the map shows.
        let veiled = frame.veil >= 0.999 && frame.cover < 0.999 && frame.mapDim < 0.999
        if isVisiting || (!frame.mapShows && !veiled) || flight.calm || ownGround == .shows {
            follow.hide()
            appleCamera = ownGround == .shows ? frame.camera : aim.apple(frame.camera)
        } else {
            // What the hidden map measured at the stops (`FilmAim`), and beyond it what the map draws now.
            if !follow.isFollowing { follow.begin() }
            let known = aim.lift(for: frame.camera)
            let extra = veiled ? follow.extra : follow.advance(to: now, camera: frame.camera, height: flight.lens.height)
            appleCamera = FilmAim.apple(frame.camera, lift: known + extra)
            follow.gave(frame.camera, aim: known, extra: extra)
        }
        return frame
    }

    /// In the frame the map shows now, it draws the point the film's camera looks at `below` points under the point
    /// Apple's camera looks at, on a map `height` points tall (`FilmFollow`; nothing while the map does not show the
    /// film's own camera).
    public mutating func measureFocus(below: Double, height: Double) {
        follow.measured(below: below, height: height)
    }

    /// The stop whose marker the app measures before the next frame, once the map has drawn: the one the hidden map's
    /// view looks at, if any (`FilmAim`).
    public var stopToAim: Int? {
        guard isVisiting, let shown = lastCamera else { return nil }
        return aim.stop(lookedAtBy: shown)
    }

    /// The map has drawn the last frame and shows `stop`'s marker `below` points under the point the camera looks at, on
    /// a map `height` points tall, at the screen's time `now`. Returns whether the map is to stay on this view, so the
    /// next frame is to be asked for as not drawn: the aim changed and the map draws the new camera, or the marker may
    /// still move.
    public mutating func measureAim(stop: Int, below: Double, height: Double, at now: Double) -> Bool {
        guard isVisiting, let shown = lastCamera else { return false }
        let holds = aim.measured(stop: stop, below: below, camera: shown, height: height, at: now) != .done
        heldView = holds ? shown : nil
        return holds
    }

    /// The app still reads the map in the view it visits (how high the ground lies along the roads, `FilmRelief`): it stays there, as
    /// long as an aim may hold it (`FilmPreloader.longestHold`).
    public mutating func keepView() {
        if isVisiting { heldView = lastCamera }
    }

    /// Stands still (`now`: the screen's time, for a pause before the first frame; `FilmTimeline.pause(at:)`).
    public mutating func pause(at now: Double? = nil) { timeline.pause(at: now) }

    public mutating func resume(at now: Double? = nil) { timeline.resume(at: now) }

    /// Whether the map is there, so the album's clouds may open (`FilmOpening.album`).
    public var isLoaded: Bool { timeline.isLoaded }

    /// From the next frame on the film goes no further than right before `moment`, until it is called with nil or `longest` is over:
    /// the album that closes it still waits for the film's last picture (`TravelBookFarewellPlayer.isWaiting`). The camera stands still there.
    public mutating func stand(before moment: Double?, longest: Double = FilmTimeline.longestStand) {
        (timeline.barrier, timeline.stand) = (moment, longest)
    }

    /// Runs on to the film's end while the album closes; before that a tap does nothing here.
    public mutating func hurry() {
        if let farewell = flight.farewell, time >= farewell { timeline.hurry() }
    }

    /// How fast the film's time runs now against the screen's.
    public var rate: Double { timeline.rate }

    /// Whether the film stands under the title card waiting for the hidden map, and for how long at `now`.
    public func waitsUnderTitle(at now: Double) -> Double {
        timeline.isWaiting && timeline.isUnderTitle ? timeline.waited(at: now) : 0
    }

    /// How far the film has loaded under the title card (0 ... 1), for the title card's line; 1 once the film goes on.
    /// `grounds`: the share of the flights' pictures of the ground that is there; the line moves on with whichever is slower,
    /// so it never stands still while the film still waits for the other.
    public func loaded(grounds: Double = 1) -> Double { time > 0 ? 1 : min(preloader.progress, grounds) }
}
