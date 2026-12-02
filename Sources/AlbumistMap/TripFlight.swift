import Foundation
import AlbumistCore

/// "Reise abspielen" as the film "Durch deine Augen" (Fuchs picked it on 1.12.2026; v2 "Viel besser" on 2.12.2026;
/// 2.12.2026 05:29: "Am besten dann gleich in die App"): Apple's 3D satellite map, the camera flying from stop to stop
/// of the trip (`TripFilm`'s stations), the line growing with it, and at each stop the best photo growing out of its
/// place until it fills the screen, then going back into it as a small round photo.
///
/// After the first recording from the app (Fuchs 2.12.2026, 07:39–07:51: "ruckelt definitiv noch", "am Anfang ist noch
/// nicht alles fertig geladen", "Da fehlt ein richtig schönes Ende", "Der Anfang war nicht 3d und sollte evtl unten von
/// zuhause starten. Dann erst hochgehen", "Evtl mit ein paar coolen Start Infos"): it opens on a title card with the
/// trip's numbers while the hidden map loads the first flight, starts low over home, tilted, and rises to the first
/// stop; it ends on the whole trip, big and tilted, the camera gliding on under the closing titles.
///
/// Worked out ahead, as a pure function of the film's time (`frame(at:)`), so it can be tested on Linux and paused,
/// and the app only draws what it says, frame by frame:
/// - The camera flies each leg along the path of van Wijk and Nuij (`FlightPath`), looking along the leg, high enough
///   that both ends are in view at the top (blind check 6, S1). The big turns happen under the full-screen photos;
///   while the map shows, it turns only a little and slowly as it comes down to a stop, towards where the trip goes on
///   (`landingTurn`, Fuchs 2.12.2026: "bei einem stop etwas schräg Richtung Wegstrecke blicken"). A flight that gets
///   farther than Apple's globe border looks north all the way (`FilmLens.headingLimit`): Apple turns the picture there
///   at once.
/// - The line's end is the point the camera looks at while it rises, and runs on to the next stop only near the top,
///   where that stop is in view (Fuchs 2.12.2026: "Der Orange Strich sollte nie schneller als die Kammera sein").
/// - While the cover or a photo hides the map, the app takes the hidden map through the next flight's views
///   (`preloads`) until Apple has drawn each (Fuchs: "3D baut sich nicht schnell genug auf"), and waits at `reveals`
///   until the map is drawn.
/// - With Reduce Motion (`calm`) the camera stays on the whole trip, the legs and photos fade in and out.
public struct TripFlight: Sendable {
    /// A stop of the film: where its photo grows out of the map.
    public struct Stop: Hashable, Sendable {
        public var coordinate: GeoCoordinate
        /// Metres above sea level of the ground there (its photos' altitude); 0 when unknown.
        public var height: Double
        /// The compass direction its first photo looks in (the photo's own direction, if it has one): the camera turns
        /// there before the landscape becomes the photo ("Durch deine Augen"); nil: towards where the trip goes on.
        public var heading: Double?
        /// How many of its photos the film shows, one after the other (1 ... `TripFlight.mostShots`).
        public var photos: Int

        public init(coordinate: GeoCoordinate, height: Double = 0, heading: Double? = nil, photos: Int = 1) {
            self.coordinate = coordinate
            self.height = min(max(height, -450), 6_000)
            self.heading = heading.flatMap { $0.isFinite ? FilmCamera.normalized($0) : nil }
            self.photos = min(max(photos, 1), TripFlight.mostShots)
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
    /// What the hidden map visits before each reveal, one window per reveal.
    public let preloads: [FilmPreload]
    /// When each stop's photo fills the screen and when it starts to go back.
    public let visits: [Visit]
    /// When the closing titles come, and the buttons under them.
    public let endCardTime: Double
    public let endButtonsTime: Double

    let shots: [TimedShot]
    let lines: [LineGrowth]
    /// Wow draft 3: when the light starts to run over the whole route at the end (infinity: never), the share of its
    /// run each leg of `route` takes, and when it passes each stop.
    public let lightTime: Double
    let lightShares: [ClosedRange<Double>]
    let lightPasses: [Double]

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
        preloads = plan.preloads
        visits = plan.visits
        shots = plan.shots
        lines = plan.lines
        endCardTime = plan.endCard
        endButtonsTime = plan.endButtons
        lightTime = plan.light
        lightShares = Self.lightShares(route)
        let shares = lightShares
        lightPasses = stops.indices.map { index in
            let point = kept == nil ? index : index + 1
            let share = point < shares.count ? shares[point].lowerBound : 1
            return plan.light + Self.lightSeconds * Self.inverse(Self.evenEase, share)
        }
    }

    /// Each leg's share of the light's run, by the square root of its length: short legs between places near each other
    /// still show, the long way home does not drag.
    static func lightShares(_ route: FilmRoute) -> [ClosedRange<Double>] {
        let weights = route.legs.map { max(sqrt(FilmRoute.meters($0.from, $0.to)), 1) }
        let total = weights.reduce(0, +)
        var share = 0.0
        return weights.map { weight in
            let next = min(share + weight / total, 1)
            defer { share = next }
            return share...next
        }
    }

    /// 0 ... 1 at an even pace, starting and stopping softly over the first and last `soft` share.
    static func evenEase(_ u: Double) -> Double {
        let soft = 0.15, x = min(max(u, 0), 1), top = 1 / (1 - soft)
        if x < soft { return top * x * x / (2 * soft) }
        if x > 1 - soft { return 1 - top * (1 - x) * (1 - x) / (2 * soft) }
        return top * (x - soft / 2)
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
        var frame = FilmFrame(camera: camera, lineTips: tips, lineOpacities: opacities, pen: pen, markers: markers(at: t),
                              house: houseOpacity(camera), photo: photo(at: t), mapDim: mapDim(at: t), cover: cover(at: t),
                              title: 1 - Self.ramp(t, from: 0, seconds: Self.titleFade),
                              endCard: Self.ramp(t, from: endCardTime, seconds: Self.endCardFade),
                              endButtons: Self.ramp(t, from: endButtonsTime, seconds: Self.endButtonsFade))
        // Wow draft 3: the light over the whole route at the end, its spark, and the closing numbers counting with it.
        if lightTime.isFinite, !calm {
            let u = (t - lightTime) / Self.lightSeconds
            let share = Self.evenEase(u)
            frame.endCount = share
            if u > 0 {
                frame.lightTips = lightShares.map { min(max((share - $0.lowerBound) / max($0.upperBound - $0.lowerBound, 1e-9), 0), 1) }
                if u < 1, let leg = lightShares.firstIndex(where: { share <= $0.upperBound }) {
                    frame.lightPen = route.legs[leg].point(along: frame.lightTips[leg])
                }
            }
        }
        return frame
    }

    /// The part of the film `time` lies in, for the measurement of how smoothly each part played.
    public func part(at time: Double) -> FilmPart {
        if visits.contains(where: { time >= $0.open && time < $0.closed }) { return .photo }
        if time < 0 { return .intro }
        if time >= endCardTime { return .ending }
        return .flight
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
        visits.indices.map { index in
            let visit = visits[index]
            if t >= visit.closed {
                // Wow draft 3: as the light at the end passes it, the round photo springs up.
                let since = index < lightPasses.count ? t - lightPasses[index] : -1
                let scale = since > 0 ? 1 + Self.popGrowth * (1 - exp(-7 * since) * cos(13 * since)) : 1
                return FilmMarker(kind: .photo, opacity: 1, scale: scale)
            }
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
        if calm {
            let caption = Self.fade(t, in: visit.open + Self.captionDelay, Self.captionFade, out: visit.shrink - Self.captionLead,
                                    Self.captionLead)
            let opacity = t < visit.shrink ? Self.ramp(t, from: visit.open, seconds: visit.full - visit.open)
                : 1 - Self.ramp(t, from: visit.shrink, seconds: visit.closed - visit.shrink)
            return FilmPhoto(stop: index, growth: 1, opacity: opacity, scale: 1, caption: caption)
        }
        // Wow draft 3: the landscape becomes the photo (it dissolves in over the whole screen, the bottom kept clear for
        // Apple's logo until the map is covered), the place's other photos follow, each moving slowly, and the last goes
        // back into its place.
        let caption = Self.fade(t, in: visit.full + Self.captionDelay, Self.captionFade, out: visit.shrink - Self.captionLead,
                                Self.captionLead)
        let count = stops[index].photos
        let growth = t < visit.shrink ? 1 : 1 - FlightPace.smoothstep((t - visit.shrink) / (visit.closed - visit.shrink))
        var photo = FilmPhoto(stop: index, growth: growth, opacity: FlightPace.smoothstep((t - visit.open) / (visit.full - visit.open)),
                              scale: 1, caption: caption)
        func motion(_ shot: Int) -> Double {
            let begin = shot == 0 ? visit.open : visit.full + Double(shot) * Self.shotSeconds - Self.crossfadeSeconds
            let end = shot == count - 1 ? visit.closed : visit.full + Double(shot + 1) * Self.shotSeconds
            return min(max((t - begin) / (end - begin), 0), 1)
        }
        let shot = max(0, min(Int(floor((t - visit.full) / Self.shotSeconds)), count - 1))
        photo.shot = shot
        photo.motion = motion(shot)
        let next = visit.full + Double(shot + 1) * Self.shotSeconds
        if shot + 1 < count, t > next - Self.crossfadeSeconds {
            photo.incoming = shot + 1
            photo.incomingOpacity = FlightPace.smoothstep((t - next + Self.crossfadeSeconds) / Self.crossfadeSeconds)
            photo.incomingMotion = motion(shot + 1)
        }
        photo.clearBottom = 1 - Self.ramp(t, from: visit.full, seconds: Self.clearSeconds)
        return photo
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

/// One piece of the camera's way: a still view, a flight, the slow glide after a landing, or the last glide under the
/// closing titles.
enum Shot: Sendable {
    case still(FilmCamera)
    case flight(FilmFlight)
    case drift(Drift)
    case glide(Glide)

    func camera(at t: Double) -> FilmCamera {
        switch self {
        case .still(let camera): camera
        case .flight(let flight): flight.camera(at: t)
        case .drift(let drift): drift.camera(at: t)
        case .glide(let glide): glide.camera(at: t)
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
    /// Below `TripFlight.steepFrom` the tilt rises on to this by `TripFlight.steepAt` (wow draft 3); nil: it stays.
    var steep: Double?

    func pitch(at distance: Double) -> Double {
        let x = (log(max(distance, 1)) - log(lowDistance)) / (log(highDistance) - log(lowDistance))
        let base = low + (high - low) * FlightPace.smoothstep(x)
        guard let steep, distance < TripFlight.steepFrom else { return base }
        let from = log(TripFlight.steepFrom), at = log(TripFlight.steepAt)
        return base + (steep - base) * FlightPace.smoothstep((from - log(max(distance, 1))) / (from - at))
    }
}

struct FilmFlight: Sendable {
    /// Which flight of the film it is.
    enum Role: Sendable {
        /// From home to the first stop, or gliding in to it without home.
        case first
        /// From one stop to the next.
        case leg
        /// From the last stop up to the whole trip.
        case rise
    }

    var role: Role
    var path: FlightPath
    var pace: FlightPace
    var start: Double
    var duration: Double
    var fromHeight: Double
    var toHeight: Double
    /// A fixed compass direction, or `nil`: along the way.
    var heading: Double?
    var pitch: PitchPlan
    /// The turn off the way as the camera comes down to the stop it lands at (`TripFlight.landingTurn`), if any.
    var turn: HeadingTurn?
    /// The circle around the stop it lands at, which begins just before the landing (wow draft 3), if any.
    var orbit: HeadingTurn?

    var end: Double { start + duration }

    func spot(at t: Double) -> FlightPath.Spot {
        path.at(pace.share(at: timeShare(t)))
    }

    func timeShare(_ t: Double) -> Double { duration > 0 ? min(max((t - start) / duration, 0), 1) : 1 }

    func camera(at t: Double) -> FilmCamera {
        camera(for: spot(at: t), at: t)
    }

    /// Where the camera looks at `t`: along the way (`baseHeading(at:)`), turned off it as it comes down to the stop
    /// (`turn`).
    func heading(at t: Double) -> Double {
        FilmCamera.normalized(baseHeading(at: t) + (turn?.angle(at: t) ?? 0) + (orbit?.angle(at: t) ?? 0))
    }

    /// Along the way, the camera turns from the way's direction at the start to the one at the end evenly over the
    /// flight: on a long leg the great circle turns most near its middle, where the camera passes it fastest
    /// (3,000 km: 20° a second), so following it there would spin the globe.
    func baseHeading(at t: Double) -> Double {
        if let heading { return heading }
        let start = path.bearing(along: 0)
        return FilmCamera.normalized(start + FilmCamera.turn(from: start, to: path.bearing(along: 1)) * FlightPace.smoothstep(timeShare(t)))
    }

    /// The fastest the way's own direction turns the camera (`baseHeading(at:)`), in degrees a second.
    var fastestBaseTurn: Double {
        guard heading == nil, duration > 0 else { return 0 }
        return 1.5 * abs(FilmCamera.turn(from: path.bearing(along: 0), to: path.bearing(along: 1))) / duration
    }

    func camera(for spot: FlightPath.Spot, at t: Double) -> FilmCamera {
        let distance = spot.width / FilmLens.extentPerDistance
        let height = fromHeight + (toHeight - fromHeight) * spot.along
        return TripFlight.camera(looking: spot.center, height: height, distance: distance, pitch: pitch.pitch(at: distance),
                                 heading: heading(at: t))
    }
}

/// After a landing the camera keeps coming closer, slower and slower, while the photo grows (blind check 6, M4: no
/// stop at the landing), and goes on turning as it came down (`HeadingTurn`).
struct Drift: Sendable {
    var start: Double
    var target: GeoCoordinate
    var height: Double
    var distance: Double
    var pitch: Double
    /// The way's direction at the landing; the camera looks this far turned by `turn` and `orbit`.
    var heading: Double
    /// How fast it comes closer at the start (share of the distance per second).
    var rate: Double
    var turn: HeadingTurn?
    /// Wow draft 3: the circle around the place, the tilt following the distance (`pitchPlan`), the zoom slowing over
    /// `settle` seconds.
    var orbit: HeadingTurn?
    var pitchPlan: PitchPlan?
    var settle = Drift.seconds

    static let seconds = 1.2

    func camera(at t: Double) -> FilmCamera {
        let elapsed = max(t - start, 0)
        let closer = rate * settle * (1 - exp(-elapsed / settle))
        let near = distance * exp(-closer)
        return TripFlight.camera(looking: target, height: height, distance: near, pitch: pitchPlan?.pitch(at: near) ?? pitch,
                                 heading: heading + (turn?.angle(at: t) ?? 0) + (orbit?.angle(at: t) ?? 0))
    }
}

/// Under the closing titles the camera glides on the way it came, slower and slower, and turns a little (Fuchs
/// 2.12.2026: "Da fehlt ein richtig schönes Ende"): the picture stays alive and never stops hard.
struct Glide: Sendable {
    var start: Double
    var target: GeoCoordinate
    var distance: Double
    var pitch: Double
    var heading: Double
    /// How fast it moved away (positive) or closer at the start: d ln(distance) per second.
    var rate: Double
    /// Degrees it turns in all, evenly eased over `TripFlight.endGlideSeconds`.
    var turn: Double

    /// The time over which its speed falls to a third.
    static let slowing = 3.0

    func camera(at t: Double) -> FilmCamera {
        let elapsed = max(t - start, 0)
        let away = rate * Self.slowing * (1 - exp(-elapsed / Self.slowing))
        let turned = turn * FlightPace.smoothstep(elapsed / TripFlight.endGlideSeconds)
        return TripFlight.camera(looking: target, height: 0, distance: distance * exp(away), pitch: pitch, heading: heading + turned)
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
            guard x < Double(tips.count - 1) - 1e-6 else { return (tips[tips.count - 1], 1) }
            let index = Int(x)
            // The way home drawn at once out of view (`TripFlight.returnGrowth`): no end in between.
            if tips[index + 1] == 1, 1 - tips[index] > 0.05 { return (tips[index], 1) }
            let fraction = x - Double(index)
            return (tips[index] + (tips[index + 1] - tips[index]) * fraction, 1)
        }
    }
}
