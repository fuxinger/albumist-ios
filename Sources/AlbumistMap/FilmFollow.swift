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
public struct FilmFollow: Sendable {
    /// The metres Apple's map aims above the ground drawn at the point the film's camera looks at, beyond what `FilmAim`
    /// corrects there: added to the camera given to the map.
    public private(set) var extra = 0.0
    /// Whether the map showed the film's own camera in the last frame (not the cover, a photo or the hidden map).
    public private(set) var isFollowing = false
    /// Readings taken, and the farthest the point was seen from the middle, in points (the Mac proof notes them).
    public private(set) var readings = 0
    public private(set) var farthestOff = 0.0

    /// Metres a second `extra` changes now.
    private var speed = 0.0
    /// The `extra` the correction moves towards: from the last reading.
    private var wanted: Double?
    /// The last reading taken (`FilmAim.reading`), to tell a marker still at sea level (`atSea`).
    private var taken: Double?
    /// The film's camera the map was given for the frame it shows now, with `FilmAim`'s lift and `extra` then.
    private var shown: Given?
    private var lastNow: Double?

    /// About the time the correction takes to settle on a new reading (a critically damped spring, ω = 1 / response).
    static let response = 0.16
    /// The correction never moves the picture faster than this many screen heights a second.
    static let fastestSlide = 0.24
    /// Farther than this, or tilted less, a point a hundred metres up or down hardly moves on the screen: the
    /// correction stays as it is.
    static let farthest = 150_000.0
    static let steepEnough = 10.0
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

    /// A camera given to the map: the film's, and the lift added for it by `FilmAim` and by the correction.
    private struct Given: Sendable {
        var camera: FilmCamera
        var aim: Double
        var extra: Double
    }

    public init() {}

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
        guard let wanted, step > 0 else { return extra }
        let omega = 1 / Self.response
        speed += (omega * omega * (wanted - extra) - 2 * omega * speed) * step
        // On the screen a metre of lift moves the point by about focal × sin(pitch) / distance points.
        let perMetre = Self.focal(height) * sin(camera.pitch * .pi / 180) / max(camera.distance, 1)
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
        guard camera.distance <= Self.farthest, camera.pitch >= Self.steepEnough,
              let reading = FilmAim.reading(below: below, camera: camera, height: height, lift: shown.aim + shown.extra),
              abs(reading) <= Self.largestReading, !Self.atSea(reading, after: taken, ground: camera.aim) else { return }
        taken = reading
        wanted = min(max(reading - shown.aim, -Self.largestExtra), Self.largestExtra)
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

    /// The distance from the lens's centre to the picture on a map `height` points tall, in points.
    static func focal(_ height: Double) -> Double {
        height / 2 / tan(FilmLens.verticalFieldOfView / 2 * .pi / 180)
    }
}
