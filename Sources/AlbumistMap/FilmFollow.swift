import Foundation

/// Keeps the point the trip film's camera looks at (`TripFlight`: the end of the line while a leg grows, the stop after
/// a landing) in the middle of Apple's map while the map shows, frame by frame (Fuchs 2.12.2026, 16:09: "Die zweite
/// Station ist sich zu weit oben. Sollte schon immer mittig sein"; earlier: "Der Orange Strich sollte nie schneller als
/// die Kamera sein").
///
/// Apple's 3D map aims its camera at a height it works out under the centre it is given, and while the camera flies
/// that height can be far from the ground it draws: in the seventh Mac proof (run 46913002680) the map had drawn
/// everything at each landing, and still each stop showed 102 to 368 points above the middle, Apple aiming about
/// 400 to 1,160 m under the ground it drew; the fifth recording showed the line's end running from the middle to 3 %
/// under the top of the screen on the way down to a lake. Under the cover the film measures each stop (`FilmAim`), but
/// on the way the height Apple aims at is another one again.
///
/// So while the map shows the film's own camera, the app reads every frame where the map draws that point (a marker on
/// its ground: `measured`), works out how far Apple aims above that ground beyond what `FilmAim` already corrects
/// (`FilmAim.reading`), and moves the camera it gives Apple (`FilmAim.apple(_:lift:)`) towards that: smoothly, as a
/// spring that never overshoots (`response`), and never faster on the screen than `fastestSlide`. The film's own
/// camera, the plan, stays as it is: Apple's picture comes out as planned. Over a ridge the point the camera looks at
/// rises and falls with the ground, and the camera follows it as softly. Without readings (no marker drawn) the camera
/// stays as `FilmAim` has it.
///
/// High up a point on the screen stands for hundreds of metres of Apple's height, and a reading there is noise: at the
/// Mac proof of the third wow draft (run 46964459803, 2.12.2026) the point showed 2.5 to 15.8 points off the middle 53 to
/// 157 km away, which read as Apple aiming over 1,400 m under its ground. The correction took that and ran to
/// `largestExtra`; from then on every true reading lay about the stop's height above the last one taken, so `atSea`
/// left each out until the landing, and each of the three stops (1,494 to 2,518 m high) landed about 2 km off, its
/// marker up to 390 points from the middle and then off the screen. So a reading counts only where a point stands for
/// at most `coarsest` metres (`isFine`); after a while without any reading the last one no longer tells a marker at sea
/// level (`memory`); and where readings could come but none is taken for `patience`, the correction goes back to
/// `FilmAim`'s and the next reading counts as it is.
public struct FilmFollow: Sendable {
    /// The metres Apple's map aims above the ground drawn at the point the film's camera looks at, beyond what `FilmAim`
    /// corrects: added to the camera given to the map.
    public private(set) var extra = 0.0
    /// Whether the map showed the film's own camera in the last frame (not the cover, a photo or the hidden map).
    public private(set) var isFollowing = false
    /// Readings taken, and the farthest the point was seen from the middle, in points (the Mac proof notes them).
    public private(set) var readings = 0
    public private(set) var farthestOff = 0.0
    /// Readings left out because a point on the screen stood for more than `coarsest` metres, and the times the
    /// correction went back to `FilmAim`'s after `patience` (the Mac proof notes them).
    public private(set) var coarse = 0
    public private(set) var releases = 0

    /// Metres a second `extra` changes now.
    private var speed = 0.0
    /// The `extra` the correction moves towards: from the last reading.
    private var wanted: Double?
    /// The last reading taken (`FilmAim.reading`), to tell a marker still at sea level (`atSea`).
    private var taken: Double?
    /// The film's camera the map was given for the frame it shows now, with `FilmAim`'s lift and `extra` then.
    private var shown: Given?
    private var lastNow: Double?
    /// Whether a reading came since the last frame (taken or not); the seconds since one came, and the seconds since one
    /// was taken while one could come (`isFine`).
    private var heard = false
    private var unheard = 0.0
    private var unconfirmed = 0.0

    /// About the time the correction takes to settle on a new reading (a critically damped spring, ω = 1 / response),
    /// as far as Build 58 landed (`responseDistance`, at its 33°) and farther. Nearer, a metre of Apple's height moves the
    /// picture more, and the spring settles faster in step (`responseTime`), so its lag behind a height Apple changes as
    /// the camera flies stays as small on the screen as at Build 58's landing: landing at 2 km (Fable 2.12.2026, idea 2)
    /// the stops lay up to 1.6 % of the screen off the middle with the same spring (Linux, 3.12.2026).
    static let response = 0.16
    static let responseDistance = 3_800.0
    /// The spring never settles faster than this share of `response`.
    static let quickestResponse = 0.4

    /// The spring's time for a frame through `camera`: `response` times the share of `responseDistance` it is away (as
    /// it looks down there, `perMetre`), never under `quickestResponse` of it.
    static func responseTime(_ camera: FilmCamera) -> Double {
        let here = sin(max(camera.pitch, steepEnough) * .pi / 180) / max(camera.distance, 1)
        let there = sin(33 * .pi / 180) / responseDistance
        return response * min(max(there / here, quickestResponse), 1)
    }
    /// The correction never moves the picture faster than this many screen heights a second.
    static let fastestSlide = 0.24
    /// Tilted less than this, a point a hundred metres up or down hardly moves on the screen: no reading.
    static let steepEnough = 10.0
    /// A reading counts only where a point on the screen stands for at most this many metres of Apple's height: up to
    /// about 25 km away as the film tilts there (22°); at a landing a point is about 4.5 m. The third wow draft's
    /// readings were off by 2.5 to 15.8 points where a point stood for 130 to 700 m, and read as up to several
    /// kilometres; here 16 points read as at most 640 m, and at a landing as 70 m. Farther up the correction stays as it
    /// is, and there it moves the picture little: 1,200 m of Apple's are 30 points where readings begin, fewer above.
    static let coarsest = 40.0
    /// A reading beyond this many metres cannot be Apple's height against its own ground (the highest stop the film
    /// takes is 6,000 m, `TripFlight.Stop`): it is not taken.
    static let largestReading = 7_000.0
    /// The correction goes no further than this many metres (Apple aimed up to 1,160 m under its ground at the seventh
    /// proof's landings). Moving the point Apple looks at along the line of sight moves it over other ground: where that
    /// ground climbs towards the camera steeper than the line of sight (a cliff), each step asks for a larger one, and
    /// the correction would run away.
    static let largestExtra = 1_500.0
    /// A frame later than this after the one before counts as this long: after a hitch the spring goes on calmly.
    static let longestStep = 1.0 / 30
    /// Under this many metres of ground a marker at sea level cannot be told from Apple's own changes: from one frame to
    /// the next a reading changed by up to about 260 m as a leg began (eighth and ninth recordings, 2.12.2026: the point
    /// 91 points under the middle from 4.1 km), and `atSea` counts a change as the marker's from half the ground on.
    static let toldFrom = 800.0
    /// After this many seconds without any reading (high up, or the point not drawn), the last reading taken no longer
    /// tells a marker at sea level: Apple's height may have changed by more than half the ground since, flying from one
    /// stop to the next, and the first reading again counts as it is (as when the map begins to show the film's camera).
    static let memory = 0.5
    /// Where readings could come (`isFine`) and none is taken for this many seconds (each left out by `atSea`, or the
    /// point not drawn at all), the correction is not trusted any more: it goes back to `FilmAim`'s within about
    /// `relaxation` seconds, and the next reading counts as it is. Longer than a marker stays at sea level in the tests
    /// (1.5 s before a landing, `aMarkerAtSeaLevelIsNotTaken`); the Mac proofs drew none that long close up.
    static let patience = 2.0
    static let relaxation = 0.8

    /// A camera given to the map: the film's, and the lift added for it by `FilmAim` and by the correction.
    private struct Given: Sendable {
        var camera: FilmCamera
        var aim: Double
        var extra: Double
    }

    /// Whether the spring settles faster nearer the ground (`responseTime`): the new film (E30-42) lands at 2 km. Today's
    /// film keeps one `response` everywhere, as on main.
    public let scalesResponse: Bool

    public init(scalesResponse: Bool = false) {
        self.scalesResponse = scalesResponse
    }

    /// The map no longer shows the film's own camera (the cover, a photo, the hidden map's views): readings stop, and
    /// the next time it shows it, the camera starts from what `FilmAim` measured (`begin`).
    public mutating func hide() {
        isFollowing = false
        shown = nil
        wanted = nil
        taken = nil
        speed = 0
        extra = 0
        lastNow = nil
        heard = false
        unheard = 0
        unconfirmed = 0
    }

    /// The map shows the film's camera again.
    mutating func begin() {
        hide()
        isFollowing = true
    }

    /// The correction for the frame at the screen's `now`, whose film camera is `camera`, on a map `height` points tall:
    /// the spring moved on towards the last reading.
    mutating func advance(to now: Double, camera: FilmCamera, height: Double) -> Double {
        let step = lastNow.map { min(max(now - $0, 0), Self.longestStep) } ?? 0
        lastNow = now
        unheard = heard ? 0 : unheard + step
        heard = false
        if Self.isFine(camera, height: height) { unconfirmed += step }
        if unconfirmed > Self.patience, let last = wanted {
            if taken != nil { releases += 1 }
            taken = nil
            wanted = last * exp(-step / Self.relaxation)
        }
        guard let wanted, step > 0 else { return extra }
        let omega = 1 / (scalesResponse ? Self.responseTime(camera) : Self.response)
        speed += (omega * omega * (wanted - extra) - 2 * omega * speed) * step
        let perMetre = Self.perMetre(camera, height: height)
        if perMetre > 1e-12 {
            let fastest = Self.fastestSlide * height / perMetre
            speed = min(max(speed, -fastest), fastest)
        }
        extra += speed * step
        return extra
    }

    /// The map was given the film's `camera` with `FilmAim`'s lift `aim` and `extra`, for the frame it draws next.
    mutating func gave(_ camera: FilmCamera, aim: Double, extra: Double) {
        shown = Given(camera: camera, aim: aim, extra: extra)
    }

    /// In the frame the map shows now, it draws the point the film's camera looks at `below` points under the middle
    /// (the point Apple's camera looks at) of a map `height` points tall.
    public mutating func measured(below: Double, height: Double) {
        guard isFollowing, let shown, below.isFinite, height > 0 else { return }
        let camera = shown.camera
        guard Self.isFine(camera, height: height) else {
            coarse += 1
            return
        }
        guard let reading = FilmAim.reading(below: below, camera: camera, height: height, lift: shown.aim + shown.extra),
              abs(reading) <= Self.largestReading else { return }
        if unheard > Self.memory { taken = nil }
        heard = true
        guard !Self.atSea(reading, after: taken, ground: camera.aim) else { return }
        taken = reading
        wanted = min(max(reading - shown.aim, -Self.largestExtra), Self.largestExtra)
        unconfirmed = 0
        readings += 1
        farthestOff = max(farthestOff, abs(below))
    }

    /// Whether `reading` is rather the point's marker still at sea level than on its ground (second check of the follow,
    /// 2.12.2026, M1). The map may draw a marker at sea level before it lifts it onto the ground it loaded (`FilmAim`,
    /// N2); read then, the marker gives Apple's height plus the ground's. So after a reading taken (`last`), one that
    /// lies nearer to that plus the `ground` the film estimates under the point (`FilmCamera.aim`) than to it is not
    /// taken: the correction stays as it was until the marker stands on its ground again. Where the ground is lower than
    /// `toldFrom`, or before the first reading, every reading counts.
    static func atSea(_ reading: Double, after last: Double?, ground: Double) -> Bool {
        guard let last, abs(ground) >= toldFrom else { return false }
        return abs(reading - last - ground) < abs(reading - last)
    }

    /// Whether a reading through `camera` on a map `height` points tall counts: tilted at least `steepEnough`, and a
    /// point on the screen standing for at most `coarsest` metres of Apple's height.
    static func isFine(_ camera: FilmCamera, height: Double) -> Bool {
        camera.pitch >= steepEnough && perMetre(camera, height: height) * coarsest >= 1
    }

    /// About how many points a metre of lift moves the point the camera looks at, on a map `height` points tall.
    static func perMetre(_ camera: FilmCamera, height: Double) -> Double {
        focal(height) * sin(camera.pitch * .pi / 180) / max(camera.distance, 1)
    }

    /// The distance from the lens's centre to the picture on a map `height` points tall, in points.
    static func focal(_ height: Double) -> Double {
        height / 2 / tan(FilmLens.verticalFieldOfView / 2 * .pi / 180)
    }
}
