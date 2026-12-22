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
    /// In the order the map visits them: the flight's start, its end, then along the flight, last the start again, the
    /// view at `reveal` (or, for the new film's final rise, monotonically from `end` through intermediate heights to `0`).
    public var views: [FilmCamera]
    /// How many of `views`, right before the last one, are of the film's later flights (`TripFlight.loadAhead`).
    public var ahead = 0

    public init(start: Double, reveal: Double, views: [FilmCamera], ahead: Int = 0) {
        self.start = start
        self.reveal = reveal
        self.views = views
        self.ahead = ahead
    }

    /// Whether the view at `index` is one of a later flight.
    func isAhead(_ index: Int) -> Bool { index < views.count - 1 && index >= views.count - 1 - ahead }
}

/// Takes the hidden map through each window's views (`TripFlight.preloads`) in the app: on to the next one as soon as
/// Apple's map says it has drawn everything of the one it shows, or after `longestView`. A view left undrawn comes once
/// more before the last one (on the Mac, 2.12.2026, the flight's top was not drawn in time under the title card and
/// showed grey at the edge on the way up). The last view, the one the map shows at the reveal, stays. When the film
/// has at most `lastViewTime` left to wait for the map (`FilmTimeline.waitLeft`), the hidden map goes to the last view
/// at once (`skipped`), so the picture at the reveal has that long to draw.
public struct FilmPreloader: Sendable {
    /// A view shows at least this long: right after the camera moved, the map may still report the last picture.
    public static let shortestView = 0.12
    /// It moves on after this, drawn or not: a view the network is slow for does not hold up the others.
    public static let longestView = 2.5
    /// What the last view, the picture at the reveal, has at least before the film's clock stops waiting.
    public static let lastViewTime = 2.5
    /// A frame later than this after the one before: the screen stood still, and that time does not count as a view's
    /// (the Mac proof, 2.12.2026: building the map held the screen 2.2 s, and the first view was left undrawn).
    public static let standstill = 0.25
    /// The time the map stays on a view for the aim (`FilmAim`: a marker settling, the map drawing the camera the aim
    /// changed) does not count as the view's, up to this much (second check 2.12.2026, N3: with a map taking 1.2 s a
    /// picture, views it had drawn timed out, and fewer of the next flight's views were loaded).
    public static let longestHold = 2.0
    /// After this many views of later flights left undrawn it leaves the others out: without a network, or with a very
    /// slow one, the film does not stand still for pictures that do not come.
    public static let mostUndrawnAhead = 2

    public let windows: [FilmPreload]
    /// Views the map had drawn when the hidden map moved on, views it left undrawn after `longestView`, and views it
    /// left because the film had to go on (`FilmMeasurement`).
    public private(set) var drawn = 0
    public private(set) var timedOut = 0
    public private(set) var skipped = 0

    private var window: Int?
    /// The current window's views in the order to visit them (indices into its `views`; the last one is the view at
    /// the reveal), and how far the hidden map is in it.
    private var order: [Int] = []
    private var step = 0
    private var since = 0.0
    private var lastNow: Double?
    /// How long the aim held the current view so far, of `longestHold`.
    private var heldFor = 0.0
    private var undrawnAhead = 0

    public init(_ windows: [FilmPreload]) {
        self.windows = windows.filter { !$0.views.isEmpty }
    }

    /// The camera the hidden map shows at the film's `time` and the screen's `now` instead of the film's own, or nil
    /// outside the windows. `drawn`: the map has drawn everything since the camera last moved. `left`: the most the
    /// film still waits for the map (`FilmTimeline.waitLeft`), nil while it does not wait yet. `hold`: the view the
    /// aim keeps the map on, if any (`FilmPlayback.measureAim`).
    public mutating func camera(at time: Double, now: Double, drawn mapDrawn: Bool, left: Double? = nil,
                                hold: FilmCamera? = nil) -> FilmCamera? {
        defer { lastNow = now }
        guard let current = windows.firstIndex(where: { time >= $0.start && time <= $0.reveal }) else {
            window = nil
            return nil
        }
        let views = windows[current].views
        if current != window {
            window = current
            order = Array(views.indices)
            step = 0
            since = now
            heldFor = 0
            undrawnAhead = 0
        } else {
            if let last = lastNow, now - last > Self.standstill {
                since += now - last
            } else if let last = lastNow, let hold, hold == views[order[step]], heldFor < Self.longestHold {
                let held = min(now - last, Self.longestHold - heldFor)
                heldFor += held
                since += held
            }
            move(now: now, drawn: mapDrawn, left: left, window: windows[current])
        }
        return views[order[step]]
    }

    /// On to the next view when the map has drawn this one or it had `longestView`, or to the last one at once when
    /// the film has `lastViewTime` left.
    private mutating func move(now: Double, drawn mapDrawn: Bool, left: Double?, window: FilmPreload) {
        let views = window.views, last = order.count - 1
        guard step < last else { return }
        let shown = now - since
        let isMonotoneRise = views.count >= 3
            && views[0].distance > views[1].distance
            && views[1].distance > views[views.count - 1].distance
        let reserveTime = isMonotoneRise ? 0.55 : Self.lastViewTime
        if let left, left <= reserveTime {
            skipped += last - step
            step = last
            since = now
            heldFor = 0
        } else if (mapDrawn && shown >= Self.shortestView) || shown >= Self.longestView {
            if mapDrawn {
                drawn += 1
            } else {
                timedOut += 1
                if window.isAhead(order[step]) {
                    undrawnAhead += 1
                } else if order.firstIndex(of: order[step]) == step, views[order[step]] != views[order[last]] {
                    // Once more before the last view (and those of later flights), if this was its first visit and it is
                    // not the last view itself.
                    order.insert(order[step], at: order.firstIndex(where: window.isAhead) ?? last)
                }
            }
            step += 1
            if undrawnAhead >= Self.mostUndrawnAhead, window.isAhead(order[step]) {
                skipped += order.count - 1 - step
                step = order.count - 1
            }
            since = now
            heldFor = 0
        }
    }

    /// Whether the hidden map still has views to visit before the one it shows at the reveal.
    public var isBusy: Bool { window != nil && step < order.count - 1 }

    /// How far the current window is (0 ... 1): the views left behind, of all; the last one counts once the film goes
    /// on (`FilmPlayback.loaded`). The title card's line grows with it.
    public var progress: Double {
        guard window != nil, !order.isEmpty else { return 0 }
        return Double(step) / Double(order.count)
    }

    /// Where the hidden map is (the Mac proof notes each step).
    public var position: Position? {
        window.map { Position(window: $0, view: order[step], visit: step, visits: order.count) }
    }

    public struct Position: Hashable, Sendable {
        public var window: Int
        /// An index into the window's `views`.
        public var view: Int
        /// The visit (from 0) of all the window has now: a view left undrawn comes once more.
        public var visit: Int
        public var visits: Int
    }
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
    /// In the new film (`FilmEdition.journey`), the rise to the overview steps more finely through every integer raster
    /// zoom level (`log2(1.8) ≈ 0.85` octaves) and visits up to 12 views monotonically from the overview down to `0`.
    static let risePreloadStep = 1.9
    static let risePreloadMostViews = 12

    /// The views the hidden map visits before `flight` shows (`FilmPreload`), in that order: its start, its end, then
    /// along the flight about `preloadStep` times nearer or farther each (or `preloadAlong` of a view along) and its
    /// top, each exactly the flight's camera there; last its start again, the picture at the reveal. In `.journey`, a
    /// `.rise` flight steps at `risePreloadStep` (up to `risePreloadMostViews`) monotonically from `end` down to `0`.
    /// Only the part from `from` to `to` (the film's times; the whole flight without them), at most `most` views.
    static func preloadViews(_ flight: FilmFlight, from: Double? = nil, to: Double? = nil, most: Int? = nil,
                             edition: FilmEdition = .today) -> [FilmCamera] {
        let isJourneyRise = edition == .journey && flight.role == .rise
        let first = max(from ?? flight.start, flight.start), last = min(to ?? flight.end, flight.end)
        // The whole flight exactly as on main (today's film, E30-42): its duration, not `end - start`, which can differ
        // in the last bit.
        let span = from == nil && to == nil ? flight.duration : max(last - first, 0)
        let samples = max(Int((span * 30).rounded(.up)), 2)
        let cameras = (0...samples).map { flight.camera(at: first + span * Double($0) / Double(samples)) }
        let startsClose3D = isJourneyRise && (cameras.first?.distance ?? 2_000) < 900
        let limit = most ?? (startsClose3D ? 15 : (isJourneyRise ? risePreloadMostViews : preloadMostViews))
        var step = startsClose3D ? 1.68 : (isJourneyRise ? risePreloadStep : preloadStep), along = preloadAlong
        var picked = picks(cameras, step: step, along: along, monotoneFromEnd: isJourneyRise)
        // Fewer views: farther apart in distance, and once that spans the whole flight, farther along too. A low flight
        // (Fable's idea 2, a cruise) goes many views along its way: spacing only the distance never brought it under
        // the limit, and the loop ran on for ever (3.12.2026).
        let nearest = cameras.map(\.distance).min() ?? 1, farthest = cameras.map(\.distance).max() ?? 1
        // Start, end, top and (unless monotone top-down) the start again stay: never fewer than four.
        while picked.count > max(limit, 4) {
            if step < farthest / max(nearest, 1) { step *= 1.25 } else { along *= 1.25 }
            picked = picks(cameras, step: step, along: along, monotoneFromEnd: isJourneyRise)
        }
        return picked
    }

    /// `cameras` (one flight, in time order) thinned to the views to visit, in the order to visit them: one about each
    /// `step` times nearer or farther, or `along` of a view's height along. When `monotoneFromEnd` is true (`.journey`
    /// `.rise`), visits start at `end`, descend monotonically through intermediate altitudes, and finish at `0`.
    static func picks(_ cameras: [FilmCamera], step: Double, along preloadAlong: Double = preloadAlong,
                      monotoneFromEnd: Bool = false) -> [FilmCamera] {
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
        if monotoneFromEnd {
            return chosen.reversed().map { cameras[$0] }
        }
        // In the order to visit them: first the start, the picture the map shows already (while Apple's map is still
        // being built, the first view it is given stays undrawn longest); then the end, where the camera lands (the
        // most detailed picture, and where the app fine-tunes the aim at the stop: `FilmAim`); then along the flight
        // from the start; last the start again, the picture at the reveal. Short of time, the hidden map leaves out
        // the views it has not reached: those of the way down, which the map has the most time to load on the way.
        // (The fourth recording: in the order from the end back it left out the climb from home, whose edges showed
        // blurred for 0.2 s.)
        return ([0, end] + chosen.dropFirst().dropLast() + [0]).map { cameras[$0] }
    }
}
