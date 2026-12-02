import Foundation
import AlbumistCore

/// What the hidden map of the trip film (`TripFlight`) visits while the title card or a full-screen photo covers it:
/// the views of the flight that comes next, so Apple's 3D map has its pictures and mountains before they show (Fuchs
/// 2.12.2026: "am Anfang ist noch nicht alles fertig geladen"; the first recording from the app showed the map grey for
/// 4 s on the way down from home, never visited before).
public struct FilmPreload: Hashable, Sendable {
    /// From when the map is hidden ...
    public var start: Double
    /// ... until it shows again (one of `TripFlight.reveals`).
    public var reveal: Double
    /// In the order the map visits them: the flight's end, its top, the views between, last the view at `reveal`.
    public var views: [FilmCamera]

    public init(start: Double, reveal: Double, views: [FilmCamera]) {
        self.start = start
        self.reveal = reveal
        self.views = views
    }
}

/// Takes the hidden map through each window's views (`TripFlight.preloads`) in the app: on to the next one as soon as
/// Apple's map says it has drawn everything of the one it shows, or after `longestView`. The last view, the one the
/// map shows at the reveal, stays. If the film reaches the reveal first, it waits there (`FilmTimeline`) and the hidden
/// map visits on for `hold(_:)`, then goes to the last view at once (`skipped`), which then has `lastViewTime` to draw.
public struct FilmPreloader: Sendable {
    /// A view shows at least this long: right after the camera moved, the map may still report the last picture.
    public static let shortestView = 0.12
    /// It moves on after this, drawn or not: a view the network is slow for does not hold up the others.
    public static let longestView = 2.5
    /// What the last view, the picture at the reveal, has at least before the film's clock stops waiting.
    public static let lastViewTime = 2.5

    public let windows: [FilmPreload]
    /// Views the map had drawn, and views it left because the film reached its reveal first.
    public private(set) var drawn = 0
    public private(set) var skipped = 0

    private var window: Int?
    private var index = 0
    private var since = 0.0
    /// When the film reached the current window's reveal (the screen's clock).
    private var reachedReveal: Double?

    public init(_ windows: [FilmPreload]) {
        self.windows = windows.filter { !$0.views.isEmpty }
    }

    /// The camera the hidden map shows at the film's `time` and the screen's `now` instead of the film's own, or nil
    /// outside the windows. `drawn`: the map has drawn everything since the camera last moved.
    public mutating func camera(at time: Double, now: Double, drawn mapDrawn: Bool) -> FilmCamera? {
        guard let current = windows.firstIndex(where: { time >= $0.start && time <= $0.reveal }) else {
            window = nil
            return nil
        }
        let views = windows[current].views
        if current != window {
            window = current
            index = 0
            since = now
            reachedReveal = nil
            return views[0]
        }
        if time >= windows[current].reveal, reachedReveal == nil { reachedReveal = now }
        let last = views.count - 1
        if index < last {
            let shown = now - since
            if let reached = reachedReveal, now - reached >= Self.hold(windows[current]) {
                skipped += last - index
                index = last
                since = now
            } else if (mapDrawn && shown >= Self.shortestView) || shown >= Self.longestView {
                if mapDrawn { drawn += 1 }
                index += 1
                since = now
            }
        }
        return views[index]
    }

    /// How long the hidden map visits on while the film waits at `window`'s reveal: until `lastViewTime` before the
    /// film's clock stops waiting (4 s at a photo, 10 s under the title card).
    public static func hold(_ window: FilmPreload) -> Double {
        let longest = window.reveal <= 0 ? FilmTimeline.longestIntroWait : FilmTimeline.longestWait
        return max(longest - lastViewTime, 0)
    }

    /// Whether the hidden map still has views to visit before the one it shows at the reveal.
    public var isBusy: Bool {
        guard let window else { return false }
        return index < windows[window].views.count - 1
    }

    /// How far the current window is (0 ... 1): the views left behind, of all; the last one counts once the film goes
    /// on (`FilmPlayback.loaded`). The title card's line grows with it.
    public var progress: Double {
        guard let window else { return 0 }
        return Double(index) / Double(windows[window].views.count)
    }

    /// Where the hidden map is: the window and its view (the Mac proof notes each step).
    public var position: (window: Int, view: Int)? { window.map { ($0, index) } }
}

/// The parts of the film, each measured on its own (`FilmMeasurement`): where it stutters, if it does.
public enum FilmPart: String, CaseIterable, Codable, Hashable, Sendable {
    /// The title card, until the map shows.
    case intro
    /// The camera flying over the map.
    case flight
    /// A stop's photo growing, filling the screen and going back.
    case photo
    /// The whole trip under the closing titles.
    case ending
}

extension TripFlight {
    /// A view is visited for about each this factor nearer or farther along a flight, and for each view's width along.
    static let preloadStep = 2.6
    static let preloadAlong = 0.75
    /// At most this many views per window: on the iPhone each takes about half a second to draw (estimated, not yet
    /// measured on an iPhone), and a photo fills the screen 4.5 s; a flight across a continent needs about ten.
    static let preloadMostViews = 10

    /// The views the hidden map visits before `flight` shows (`FilmPreload`), in that order: its end, its top, the views
    /// between them from the end back, about `preloadStep` times nearer or farther each (or `preloadAlong` of a view
    /// along), each exactly the flight's camera there; last its start, the picture at the reveal.
    static func preloadViews(_ flight: FilmFlight) -> [FilmCamera] {
        let samples = max(Int((flight.duration * 30).rounded(.up)), 2)
        let cameras = (0...samples).map { flight.camera(at: flight.start + flight.duration * Double($0) / Double(samples)) }
        var step = preloadStep
        var picked = picks(cameras, step: step)
        while picked.count > preloadMostViews {
            step *= 1.25
            picked = picks(cameras, step: step)
        }
        return picked
    }

    /// `cameras` (one flight, in time order) thinned to the views to visit, in the order to visit them.
    static func picks(_ cameras: [FilmCamera], step: Double) -> [FilmCamera] {
        guard let first = cameras.first else { return [] }
        let end = cameras.count - 1
        var chosen = [0]
        for index in cameras.indices.dropFirst() {
            let previous = cameras[chosen[chosen.count - 1]], camera = cameras[index]
            let zoom = abs(log(camera.distance / previous.distance))
            let along = GeoMath.distance(camera.center, previous.center) / (previous.distance * FilmLens.extentPerDistance)
            if zoom >= log(step) || along >= preloadAlong { chosen.append(index) }
        }
        // The end itself, not a view just before it.
        if chosen.count > 1, chosen[chosen.count - 1] != end, end - chosen[chosen.count - 1] < max(cameras.count / 20, 1) {
            chosen.removeLast()
        }
        if chosen[chosen.count - 1] != end { chosen.append(end) }
        // The top, where both ends of a leg show.
        let top = cameras.indices.max { cameras[$0].distance < cameras[$1].distance } ?? end
        if !chosen.contains(where: { abs(log(cameras[$0].distance / cameras[top].distance)) < log(1.3) }) {
            chosen.append(top)
            chosen.sort()
        }
        guard chosen.count > 1 else { return [first] }
        // In the order to visit them: the end, the top, the others from the end back, the start last.
        let middle = chosen.dropFirst().dropLast().filter { $0 != top }
        var order = [end]
        if top != end && top != 0 { order.append(top) }
        order += middle.reversed()
        order.append(0)
        return order.map { cameras[$0] }
    }
}
