import Foundation

/// The trip film's clock (`FilmTimeline`) and the hidden map's visits (`FilmPreloader`) together, frame by frame, as
/// the app plays them (`FilmPlayer`), so the two can be tested on Linux with a map that takes its time to draw:
///
/// - At each reveal the film waits until the hidden map has visited its views and drawn the last one, the picture at
///   the reveal (at most `FilmTimeline.longestWait`, under the title card `FilmTimeline.longestIntroWait`).
/// - While the title card or a full-screen photo hides the map, the map shows the view the hidden map visits; else
///   always the film's own camera.
public struct FilmPlayback: Sendable {
    public let flight: TripFlight
    public private(set) var timeline: FilmTimeline
    public private(set) var preloader: FilmPreloader
    /// Whether the last frame's camera was a view of the hidden map, not the film's own.
    public private(set) var isVisiting = false

    public init(_ flight: TripFlight) {
        self.flight = flight
        timeline = FilmTimeline(flight)
        preloader = FilmPreloader(flight.preloads)
    }

    /// The film's time of the last frame.
    public var time: Double { timeline.time }
    public var isFinished: Bool { timeline.isFinished }

    /// The frame shown at `now` (the screen's clock, seconds). `drawn`: the map has drawn everything of the camera it
    /// was given last.
    public mutating func frame(at now: Double, drawn: Bool) -> FilmFrame {
        let time = timeline.advance(to: now, mapDrawn: drawn && !preloader.isBusy)
        var frame = flight.frame(at: time)
        if let view = preloader.camera(at: time, now: now, drawn: drawn) {
            frame.camera = view
            isVisiting = true
        } else {
            isVisiting = false
        }
        return frame
    }

    public mutating func pause() { timeline.pause() }

    public mutating func resume() { timeline.resume() }

    /// Whether the film stands under the title card waiting for the hidden map, and for how long at `now`.
    public func waitsUnderTitle(at now: Double) -> Double {
        timeline.isWaiting && time <= 0 ? timeline.waited(at: now) : 0
    }

    /// How far the hidden map is under the title card (0 ... 1), for the title card's line; 1 once the film goes on.
    public var loaded: Double { time > 0 ? 1 : preloader.progress }
}
