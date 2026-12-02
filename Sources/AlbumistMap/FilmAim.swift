import Foundation
import AlbumistCore

/// Where Apple's 3D map looks near each stop of the trip film (`TripFlight`), fine-tuned while the map is hidden.
///
/// Apple's map puts the point its camera looks at on the ground under the centre it is given, at a height it smooths
/// over the terrain (Mac proof, 2.12.2026, `FilmAimProofTests`): aimed at three places in the Dolomites from 6.8 km, the
/// one on a summit showed in the middle of the picture, the one in a lake basin 41 points lower, the one on a cliff
/// 41 points higher; Apple's height there lay about 320 m above and below the ground it draws. The stop's marker sits on
/// the drawn ground (acceptance list point 9: "Jeder Ort ist beim Ankommen in der Bildmitte").
///
/// So while the hidden map shows a view that looks at a stop (`FilmPreload`), the app measures how far below the
/// middle the stop's marker is (`measured`), and from then on gives Apple's map a camera that looks along the line
/// through the stop as drawn, from the same distance (`apple(_:)`); the correction fades out as the camera looks away
/// from the stop, so the picture never jumps.
///
/// The map may draw a marker at sea level before it lifts it onto its ground (second check 2.12.2026, N2): read then,
/// the marker gives Apple's height plus the stop's, and taken, the stop would land far off. So a reading counts only
/// where Apple's error can be that large (`largestLift`), and one that could also come from a marker at sea level
/// only where taking it cannot do worse than leaving the stop as it is, or once the marker was seen to rise by about
/// the stop's height (`takes`). How long markers stay low after the map has drawn is noted by the Mac proof
/// (`FILM_MARK`).
public struct FilmAim: Sendable {
    public let stops: [GeoCoordinate]
    /// Per stop, metres above sea level of its ground as the trip knows it (its photos' altitude, 0 when unknown).
    public let heights: [Double]
    /// Per stop, the metres Apple aims above the ground it draws there (negative: below), as measured; 0 until then.
    public private(set) var lifts: [Double]
    /// Measurements taken per stop: each refines the one before, until the stop is in the middle.
    public private(set) var measurements: [Int]
    /// Per stop, the last reading that stood still but was not taken as it could be a marker still at sea level.
    private var lowReadings: [Double?]
    /// The marker seen last, since when it stands there, and since when the map waits on it.
    private var pending: Pending?

    private struct Pending {
        var stop: Int
        var below: Double
        var since: Double
        var first: Double
    }

    /// The correction is whole while the camera's centre is within this share of its picture's height of a stop ...
    static let fadeStart = 0.05
    /// ... and gone from this share on.
    static let fadeEnd = 0.5
    /// A measurement counts once the marker stood this long within `steady` points: the map lifts its markers onto the
    /// mountains only once it has drawn them.
    static let settle = 0.15
    static let steady = 1.5
    /// The hidden map waits at most this long on a marker that keeps moving or does not stand on the ground yet.
    static let longestSettle = 1.0
    /// A stop this close to the middle (points) needs nothing more.
    static let closeEnough = 1.5
    /// Apple's height is off by at most this much (metres): measured up to 334 m above and 301 m below in the Dolomites
    /// (Mac proof 2.12.2026), with room. A reading beyond it is a marker not on the ground yet, or not a marker.
    static let largestLift = 450.0
    /// A marker is seen to rise from sea level onto its ground when two readings differ by its height, within a quarter,
    /// for a stop at least this high (metres; below it, a stop at sea level and on its ground look nearly the same).
    static let risesFrom = 200.0
    static let mostMeasurements = 4
    /// Less tilted than this, a height hardly moves a stop on the screen: nothing to measure.
    static let steepEnough = 15.0

    public init(stops: [TripFlight.Stop]) {
        self.stops = stops.map(\.coordinate)
        heights = stops.map(\.height)
        lifts = Array(repeating: 0, count: stops.count)
        measurements = Array(repeating: 0, count: stops.count)
        lowReadings = Array(repeating: nil, count: stops.count)
    }

    /// The stop `camera` (the film's) looks at, if any: its centre right on the stop (as at each landing and before each
    /// flight on), tilted enough to measure.
    public func stop(lookedAtBy camera: FilmCamera) -> Int? {
        stops.indices.first { looks(at: $0, camera: camera) }
    }

    /// Whether `camera`'s centre lies on stop `index` (within a five-hundredth of its picture's height), tilted enough:
    /// then the stop's marker shows only how far Apple's height is off there.
    func looks(at index: Int, camera: FilmCamera) -> Bool {
        let picture = max(camera.distance * FilmLens.extentPerDistance, 1)
        return camera.pitch >= Self.steepEnough && GeoMath.distance(camera.center, stops[index]) <= 0.002 * picture
    }

    /// How much of stop `index`'s lift applies to `camera`: all while it looks at the stop, none from `fadeEnd` on.
    func weight(_ index: Int, camera: FilmCamera) -> Double {
        let picture = max(camera.distance * FilmLens.extentPerDistance, 1)
        let share = GeoMath.distance(camera.center, stops[index]) / picture
        if share <= Self.fadeStart { return 1 }
        if share >= Self.fadeEnd { return 0 }
        return 1 - FlightPace.smoothstep((share - Self.fadeStart) / (Self.fadeEnd - Self.fadeStart))
    }

    /// The lift that applies to `camera`: of the stops it looks towards, by how much.
    func lift(for camera: FilmCamera) -> Double {
        var weights = 0.0, sum = 0.0
        for index in stops.indices where lifts[index] != 0 {
            let weight = weight(index, camera: camera)
            weights += weight
            sum += weight * lifts[index]
        }
        return weights > 1 ? sum / weights : sum
    }

    /// The camera to give Apple's map for the film's `camera`: near a stop Apple aims above (below) its ground, the
    /// point it looks at moves towards (away from) the eye by lift × tan(pitch) and the distance shrinks (grows) by
    /// lift / cos(pitch), so the line of sight passes through the stop as drawn, the same distance from the eye.
    public func apple(_ camera: FilmCamera) -> FilmCamera {
        Self.apple(camera, lift: lift(for: camera))
    }

    /// The camera to give Apple's map for the film's `camera` where Apple aims `lift` metres above the ground it draws
    /// at the point the camera looks at (`apple(_:)`; while the map shows, `FilmFollow` reads the lift every frame).
    public static func apple(_ camera: FilmCamera, lift: Double) -> FilmCamera {
        guard abs(lift) > 0.01 else { return camera }
        let pitch = camera.pitch * .pi / 180, heading = camera.heading * .pi / 180
        let shift = -lift * tan(pitch)
        var apple = camera
        apple.center = AzimuthalEquidistantProjection(center: camera.center).unproject(x: shift * sin(heading), y: shift * cos(heading))
        // Never so far that Apple would tilt the picture less than the film does: it would jump.
        apple.distance = min(max(camera.distance - lift / cos(pitch), 50), Self.farthest(forPitch: camera.pitch))
        apple.aim = camera.aim + lift
        return apple
    }

    /// The farthest distance at which Apple's map allows `pitch` with the film's margin (`FilmLens.maximumPitch(at:)`).
    static func farthest(forPitch pitch: Double) -> Double {
        let margin = TripFlight.pitchBelowApple
        if pitch <= 35 - margin { return .infinity }
        if pitch <= 60 - margin { return 2_620 }
        if pitch <= 70 - margin { return 1_290 }
        return 320
    }

    /// What a look at a stop's marker gave (`measured`).
    public enum Look: Hashable, Sendable {
        /// Nothing to do: no stop to measure, it is in the middle, or its marker would not stand still.
        case done
        /// The marker may still move: the hidden map stays on this view a moment.
        case settling
        /// The stop's lift changed: the map draws the new camera before the film goes on.
        case changed
    }

    /// After Apple's map has drawn the film's `camera` (given to it as `apple(camera)`), stop `index`'s marker showed
    /// `below` points under the point the camera looks at, on a map `height` points tall, at the screen's time `now`.
    public mutating func measured(stop index: Int, below: Double, camera: FilmCamera, height: Double, at now: Double) -> Look {
        guard stops.indices.contains(index), measurements[index] < Self.mostMeasurements, looks(at: index, camera: camera),
              below.isFinite else {
            pending = nil
            return .done
        }
        let reading = Self.reading(below: below, camera: camera, height: height, lift: lifts[index])
        // A marker that can only be one still at sea level is noted at once: its rise is seen even when quick.
        if let reading, abs(reading) > Self.largestLift { noteLow(reading, stop: index) }
        // The marker has to stand still a moment: the map lifts it onto the mountains only after it drew them.
        let first = pending.flatMap { $0.stop == index ? $0.first : nil } ?? now
        guard let seen = pending, seen.stop == index, abs(seen.below - below) <= Self.steady else {
            pending = Pending(stop: index, below: below, since: now, first: first)
            return now - first < Self.longestSettle ? .settling : .done
        }
        guard now - seen.since >= Self.settle else { return .settling }
        guard abs(below) >= Self.closeEnough else {
            pending = nil
            measurements[index] = Self.mostMeasurements
            return .done
        }
        guard let lift = reading, takes(lift, stop: index) else {
            // Not on the ground as far as the marker shows: the map stays on the view a moment, and a later look may
            // see the marker rise.
            if let reading { noteLow(reading, stop: index) }
            return now - first < Self.longestSettle ? .settling : .done
        }
        pending = nil
        lifts[index] = lift
        measurements[index] += 1
        return .changed
    }

    /// Notes `reading` of stop `index` as one of its marker still at sea level, if it can be one.
    private mutating func noteLow(_ reading: Double, stop index: Int) {
        if abs(reading - heights[index]) <= Self.largestLift { lowReadings[index] = reading }
    }

    /// The metres Apple aims above stop `index`'s marker, read from the marker `below` points under the middle of a map
    /// `height` points tall, the map given a camera with `lift` already: the stop as drawn lies `residual` metres under
    /// the point Apple looks at, along the vertical, so on the screen
    /// below = focal × residual × sin(pitch) / (distance + residual × cos(pitch)).
    static func reading(below: Double, camera: FilmCamera, height: Double, lift: Double) -> Double? {
        guard abs(below) < 0.5 * height else { return nil }
        let pitch = camera.pitch * .pi / 180
        let focal = height / 2 / tan(FilmLens.verticalFieldOfView / 2 * .pi / 180)
        let denominator = focal * sin(pitch) - below * cos(pitch)
        guard denominator > 1e-6 else { return nil }
        return lift + below * camera.distance / denominator
    }

    /// Whether a reading `lift` of stop `index` is taken. A marker on its ground reads Apple's error, at most
    /// `largestLift`; a marker still at sea level reads that plus the stop's height. A reading that fits both is taken
    /// only where taking it cannot do worse than leaving the stop as it is (taken, a marker at sea level puts the stop
    /// its height off; left, Apple's error stays), or once the marker was seen lower by about the stop's height: it has
    /// risen onto its ground since. A later reading refines the one taken, unless it lies nearer to a marker back at
    /// sea level.
    func takes(_ lift: Double, stop index: Int) -> Bool {
        guard abs(lift) <= Self.largestLift else { return false }
        let ground = heights[index]
        if measurements[index] > 0 { return abs(lift - lifts[index]) <= abs(lift - lifts[index] - ground) }
        let atSea = lift - ground
        if abs(atSea) > Self.largestLift || abs(atSea) >= abs(ground) { return true }
        guard let low = lowReadings[index], abs(ground) >= Self.risesFrom else { return false }
        return abs(low - lift - ground) <= 0.25 * abs(ground)
    }
}
