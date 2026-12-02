import Foundation
import AlbumistCore

/// "Reise abspielen" as the film "Durch deine Augen" (Fuchs picked it on 1.12.2026; v2 "Viel besser" on 2.12.2026;
/// 2.12.2026 05:29: "Am besten dann gleich in die App"): Apple's 3D satellite map, the camera flying from stop to stop
/// of the trip (`TripFilm`'s stations), the line growing with it, and at each stop the best photo growing out of its
/// place until it fills the screen, then going back into it as a small round photo. At the end the whole trip from
/// above, north up, with its name and the buttons below it.
///
/// Worked out ahead, as a pure function of the film's time (`frame(at:)`), so it can be tested on Linux and paused,
/// and the app only draws what it says, frame by frame:
/// - The camera flies each leg along the path of van Wijk and Nuij (`FlightPath`), looking along the leg, high enough
///   that both ends are in view at the top (blind check 6, S1). It never turns while the map shows: turns happen under
///   the full-screen photos.
/// - The line's end is the point the camera looks at while it rises, and runs on to the next stop only near the top,
///   where that stop is in view (Fuchs 2.12.2026: "Der Orange Strich sollte nie schneller als die Kammera sein").
/// - While a photo fills the screen the hidden map visits the next leg's top and landing, so Apple's map has their
///   pictures before they show (Fuchs: "3D baut sich nicht schnell genug auf"); the app waits at `reveals` until the
///   map is drawn.
/// - With Reduce Motion (`calm`) the camera stays on the whole trip, the legs and photos fade in and out.
public struct TripFlight: Sendable {
    /// A stop of the film: where its photo grows out of the map.
    public struct Stop: Hashable, Sendable {
        public var coordinate: GeoCoordinate
        /// Metres above sea level of the ground there (its photos' altitude); 0 when unknown.
        public var height: Double

        public init(coordinate: GeoCoordinate, height: Double = 0) {
            self.coordinate = coordinate
            self.height = min(max(height, -450), 6_000)
        }
    }

    public let stops: [Stop]
    /// Where the film starts and ends, when it does (`homeLegRange`); never shown closer than the house allows.
    public let home: GeoCoordinate?
    public let lens: FilmLens
    public let calm: Bool
    /// The line: from home (if any) through every stop and back home.
    public let route: FilmRoute
    /// The film starts here, under the cover (negative: the map draws its first pictures before it shows).
    public let start: Double
    public let duration: Double
    /// When the map shows again after the cover or a full-screen photo: the app may wait there until it is drawn.
    public let reveals: [Double]
    /// When each stop's photo fills the screen and when it starts to go back.
    public let visits: [Visit]

    let shots: [TimedShot]
    let lines: [LineGrowth]
    let titleTimes: (fadeIn: Double, fadeOut: Double)
    let endCardTime: Double

    /// One stop's photo: grows (or fades) in from `open`, fills the screen from `full`, goes back from `shrink`, is
    /// back in its place at `closed`. Its dot shows from `dot`.
    public struct Visit: Hashable, Sendable {
        public var dot: Double
        public var arrival: Double
        public var open: Double
        public var full: Double
        public var shrink: Double
        public var closed: Double
        /// The map is dark under the photo from `dark` until `light` (it fades over `dimSeconds` before and after).
        public var dark: Double
        public var light: Double
    }

    public init(stops: [Stop], home: GeoCoordinate?, lens: FilmLens = .phone, calm: Bool = false) {
        self.stops = stops
        self.lens = lens
        self.calm = calm
        let kept = home.flatMap { Self.keepsHome($0, stops: stops, lens: lens) ? $0 : nil }
        self.home = kept
        var points = stops.map(\.coordinate)
        if let kept { points = [kept] + points + [kept] }
        route = FilmRoute(points)
        let plan = calm ? Self.calmPlan(stops: stops, home: kept, lens: lens, route: route)
            : Self.plan(stops: stops, home: kept, lens: lens, route: route)
        start = plan.start
        duration = plan.duration
        reveals = plan.reveals
        visits = plan.visits
        shots = plan.shots
        lines = plan.lines
        titleTimes = plan.title
        endCardTime = plan.endCard
    }

    // MARK: What shows

    /// Everything the film shows at `time` (clamped to `start ... duration`).
    public func frame(at time: Double) -> FilmFrame {
        let t = min(max(time, start), duration)
        let camera = camera(at: t)
        var tips: [Double] = []
        var opacities: [Double] = []
        var pen: GeoCoordinate?
        for (index, line) in lines.enumerated() {
            let (tip, opacity) = line.state(at: t)
            tips.append(tip)
            opacities.append(opacity)
            if !calm, tip > 0, tip < 1 { pen = route.legs[index].point(along: tip) }
        }
        return FilmFrame(camera: camera, lineTips: tips, lineOpacities: opacities, pen: pen, markers: markers(at: t),
                     house: houseOpacity(camera), photo: photo(at: t), mapDim: mapDim(at: t), cover: cover(at: t),
                     title: Self.fade(t, in: titleTimes.fadeIn, Self.titleFade, out: titleTimes.fadeOut, Self.titleFade),
                     endCard: Self.ramp(t, from: endCardTime, seconds: Self.endCardFade))
    }

    /// Where the camera is at `time`.
    public func camera(at time: Double) -> FilmCamera {
        let t = min(max(time, start), duration)
        // The shots are in time order; the last one whose start has come.
        var low = 0, high = shots.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if shots[middle].start <= t { low = middle } else { high = middle - 1 }
        }
        return shots[low].shot.camera(at: t)
    }

    /// The width of the ground across the screen at the camera's point: what the house rule asks.
    public func viewWidth(_ camera: FilmCamera) -> Double { camera.distance * lens.widthPerDistance }

    // MARK: Pieces of the frame

    func markers(at t: Double) -> [FilmMarker] {
        visits.map { visit in
            if t >= visit.closed { return FilmMarker(kind: .photo, opacity: 1) }
            if calm, t >= visit.shrink {
                return FilmMarker(kind: .photo, opacity: Self.ramp(t, from: visit.shrink, seconds: visit.closed - visit.shrink))
            }
            if t >= visit.open { return FilmMarker(kind: .dot, opacity: 0) }
            return FilmMarker(kind: .dot, opacity: Self.ramp(t, from: visit.dot, seconds: Self.dotFade))
        }
    }

    func photo(at t: Double) -> FilmPhoto? {
        guard let index = visits.firstIndex(where: { t >= $0.open && t < $0.closed }) else { return nil }
        let visit = visits[index]
        let push = Self.ramp(t, from: visit.full, seconds: visit.shrink - visit.full)
        let scale = calm ? 1 : 1 + Self.photoPush * push
        let caption = Self.fade(t, in: visit.open + Self.captionDelay, Self.captionFade, out: visit.shrink - Self.captionLead,
                                Self.captionLead)
        if calm {
            let opacity = t < visit.shrink ? Self.ramp(t, from: visit.open, seconds: visit.full - visit.open)
                : 1 - Self.ramp(t, from: visit.shrink, seconds: visit.closed - visit.shrink)
            return FilmPhoto(stop: index, growth: 1, opacity: opacity, scale: 1, caption: caption)
        }
        let growth = t < visit.shrink
            ? FlightPace.smootherstep((t - visit.open) / (visit.full - visit.open))
            : 1 - FlightPace.smoothstep((t - visit.shrink) / (visit.closed - visit.shrink))
        return FilmPhoto(stop: index, growth: growth, opacity: 1, scale: scale, caption: caption)
    }

    func mapDim(at t: Double) -> Double {
        for visit in visits where t >= visit.open && t < visit.closed {
            if calm { return photo(at: t)?.opacity ?? 0 }
            if t < visit.light { return Self.ramp(t, from: visit.dark - Self.dimSeconds, seconds: Self.dimSeconds) }
            return 1 - Self.ramp(t, from: visit.light, seconds: Self.dimSeconds)
        }
        return 0
    }

    func cover(at t: Double) -> Double { 1 - Self.ramp(t, from: 0, seconds: Self.coverFade) }

    func houseOpacity(_ camera: FilmCamera) -> Double {
        guard home != nil else { return 0 }
        let width = viewWidth(camera)
        let low = MapHome.houseMinimumWidthMeters, high = MapHome.houseMaximumWidthMeters
        guard MapHome.showsHouse(atWidth: width) else { return 0 }
        return FlightPace.smoothstep((width - low) / (low * 0.2)) * (1 - FlightPace.smoothstep((width - high * 0.9) / (high * 0.1)))
    }

    // MARK: Easing

    /// 0 before `from`, 1 after `seconds`, smooth in between.
    static func ramp(_ t: Double, from: Double, seconds: Double) -> Double {
        guard seconds > 0 else { return t >= from ? 1 : 0 }
        return FlightPace.smoothstep((t - from) / seconds)
    }

    /// In from `inStart` over `inSeconds`, out until `outEnd` over `outSeconds`.
    static func fade(_ t: Double, in inStart: Double, _ inSeconds: Double, out outEnd: Double, _ outSeconds: Double) -> Double {
        ramp(t, from: inStart, seconds: inSeconds) * (1 - ramp(t, from: outEnd - outSeconds, seconds: outSeconds))
    }
}

// MARK: - Camera shots

/// One piece of the camera's way: a still view, a flight, or the slow glide after a landing.
enum Shot: Sendable {
    case still(FilmCamera)
    case flight(FilmFlight)
    case drift(Drift)

    func camera(at t: Double) -> FilmCamera {
        switch self {
        case .still(let camera): camera
        case .flight(let flight): flight.camera(at: t)
        case .drift(let drift): drift.camera(at: t)
        }
    }
}

struct TimedShot: Sendable {
    var start: Double
    var shot: Shot
}

/// How steep the camera looks at a distance: `low` near the ground (under `lowDistance`), `high` far up (over
/// `highDistance`), smooth in between.
struct PitchPlan: Sendable {
    var low: Double
    var high: Double
    var lowDistance = TripFlight.pitchLowDistance
    var highDistance = TripFlight.pitchHighDistance

    func pitch(at distance: Double) -> Double {
        let x = (log(max(distance, 1)) - log(lowDistance)) / (log(highDistance) - log(lowDistance))
        return low + (high - low) * FlightPace.smoothstep(x)
    }
}

struct FilmFlight: Sendable {
    var path: FlightPath
    var pace: FlightPace
    var start: Double
    var duration: Double
    var fromHeight: Double
    var toHeight: Double
    /// A fixed compass direction, or `nil`: along the way.
    var heading: Double?
    var pitch: PitchPlan

    var end: Double { start + duration }

    func spot(at t: Double) -> FlightPath.Spot {
        path.at(pace.share(at: timeShare(t)))
    }

    func timeShare(_ t: Double) -> Double { duration > 0 ? min(max((t - start) / duration, 0), 1) : 1 }

    func camera(at t: Double) -> FilmCamera {
        camera(for: spot(at: t), at: t)
    }

    /// Along the way, the camera turns from the way's direction at the start to the one at the end evenly over the
    /// flight: on a long leg the great circle turns most near its middle, where the camera passes it fastest
    /// (3,000 km: 20° a second), so following it there would spin the globe.
    func heading(at t: Double) -> Double {
        if let heading { return heading }
        let start = path.bearing(along: 0)
        return FilmCamera.normalized(start + FilmCamera.turn(from: start, to: path.bearing(along: 1)) * FlightPace.smoothstep(timeShare(t)))
    }

    func camera(for spot: FlightPath.Spot, at t: Double) -> FilmCamera {
        let distance = spot.width / FilmLens.extentPerDistance
        let height = fromHeight + (toHeight - fromHeight) * spot.along
        return TripFlight.camera(looking: spot.center, height: height, distance: distance, pitch: pitch.pitch(at: distance),
                                 heading: heading(at: t))
    }
}

/// After a landing the camera keeps coming closer, slower and slower, while the photo grows (blind check 6, M4: no
/// stop at the landing).
struct Drift: Sendable {
    var start: Double
    var target: GeoCoordinate
    var height: Double
    var distance: Double
    var pitch: Double
    var heading: Double
    /// How fast it comes closer at the start (share of the distance per second).
    var rate: Double

    static let seconds = 1.2

    func camera(at t: Double) -> FilmCamera {
        let elapsed = max(t - start, 0)
        let closer = rate * Self.seconds * (1 - exp(-elapsed / Self.seconds))
        return TripFlight.camera(looking: target, height: height, distance: distance * exp(-closer), pitch: pitch, heading: heading)
    }
}

/// How far a leg of the line is drawn over time.
enum LineGrowth: Sendable {
    /// The share of the way at `start + i * step` (the film's own version).
    case table(start: Double, step: Double, tips: [Double])
    /// The whole leg fading in from `start` (the calm version).
    case fade(start: Double, seconds: Double)

    func state(at t: Double) -> (tip: Double, opacity: Double) {
        switch self {
        case .fade(let start, let seconds):
            let opacity = TripFlight.ramp(t, from: start, seconds: seconds)
            return (opacity > 0 ? 1 : 0, opacity)
        case .table(let start, let step, let tips):
            guard t > start, !tips.isEmpty else { return (0, 1) }
            let x = (t - start) / step
            let index = Int(x)
            guard index < tips.count - 1 else { return (tips[tips.count - 1], 1) }
            let fraction = x - Double(index)
            return (tips[index] + (tips[index + 1] - tips[index]) * fraction, 1)
        }
    }
}
