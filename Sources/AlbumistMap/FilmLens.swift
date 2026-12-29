import Foundation
import AlbumistCore

/// Where the camera of the trip film (`TripFlight`) is: the point it looks at on the ground, its distance from that
/// point, its tilt from straight down and the compass direction it looks in, as Apple's 3D map takes a camera
/// (`MKMapCamera(lookingAtCenter:fromDistance:pitch:heading:)`).
public struct FilmCamera: Hashable, Sendable {
    public var center: GeoCoordinate
    /// Metres from the eye to the point it looks at.
    public var distance: Double
    /// Degrees from looking straight down (0) towards the horizon (90).
    public var pitch: Double
    /// Degrees clockwise from north, 0 ..< 360.
    public var heading: Double
    /// Metres above sea level of the point it looks at. Apple's 3D map puts that point on the ground under `center`
    /// (measured on the Mac, 2.12.2026); this is the film's estimate of that ground from its stops' heights, for its own
    /// view of the picture (`FilmLens`). Apple's map is given only the centre and finds the ground itself.
    public var aim: Double

    public init(center: GeoCoordinate, distance: Double, pitch: Double, heading: Double, aim: Double = 0) {
        self.center = center
        self.distance = distance
        self.pitch = pitch
        self.heading = FilmCamera.normalized(heading)
        self.aim = aim
    }

    /// `degrees` in 0 ..< 360.
    public static func normalized(_ degrees: Double) -> Double {
        let value = degrees.truncatingRemainder(dividingBy: 360)
        return value < 0 ? value + 360 : value
    }

    /// The signed turn from `a` to `b` in degrees, the short way (-180 ... 180).
    public static func turn(from a: Double, to b: Double) -> Double {
        var delta = normalized(b) - normalized(a)
        if delta > 180 { delta -= 360 } else if delta < -180 { delta += 360 }
        return delta
    }
}

/// Apple's 3D satellite map seen as a pinhole camera, measured on the Mac (Karte strand, 2.12.2026, `fit_fov.py`:
/// four marks of the second film's last picture on 3 points): 28.8° from the top to the bottom of the map's area,
/// whatever its width, the camera's `center` in the middle of that area. On an iPhone held upright the map shows
/// about 0.51 times its distance from top to bottom and 0.24 times across.
///
/// Used to plan the film (both ends of a leg in view at its highest point, the end of the line never out of view, the
/// whole trip above the end card) and to test it on Linux. Apple's map also caps the tilt by the distance
/// (`maximumPitch(at:)`, measured the same night).
///
/// What lies on Apple's map has to fit it to the point, and there the plan's lens is off (22.12.2026): Apple's sees 30° over
/// the whole view, also under the status bar and the home indicator (read as 28.8° over the 810 of 844 points above that
/// one), and shows the point its camera looks at in the middle of its safe area. `apple` is that lens.
public struct FilmLens: Hashable, Sendable {
    /// Degrees from the top to the bottom of the map's area, as the film is planned.
    public static let verticalFieldOfView = 28.8
    /// Apple's, of its map and of the pictures its snapshotter takes alike: the six stops of recording 51023099073 on the
    /// screen give 30.00°, to a tenth of a point.
    public static let appleFieldOfView = 30.0

    /// The map's area in points.
    public var width: Double
    public var height: Double
    /// How far under the area's middle Apple's map shows the point its camera looks at, in points: in the middle of its safe
    /// area, 14 on an iPhone 18 Pro. Only `apple` minds it, the plan has that point in the area's middle.
    public var below: Double
    /// Whether this is Apple's lens over the area (`apple`), not the plan's.
    public private(set) var isApple = false
    /// Degrees from top to bottom where a ground of the film's own is seen wider than Apple's map allows (`FilmWorldGround`); nil: Apple's.
    public private(set) var field: Double?

    /// An iPhone held upright (390 × 810 points above the home indicator, as measured).
    public static let phone = FilmLens(width: 390, height: 810)

    public init(width: Double, height: Double, below: Double = 0) {
        self.width = max(width, 1)
        self.height = max(height, 1)
        self.below = below
    }

    /// Apple's lens over the same area: where its map shows a place, for whatever has to lie on it.
    public var apple: FilmLens {
        var lens = self
        lens.isApple = true
        return lens
    }

    /// Apple's lens, but `degrees` from the top to the bottom.
    public func seeing(_ degrees: Double) -> FilmLens {
        var lens = apple
        lens.field = min(max(degrees, 1), 120)
        return lens
    }

    /// The same lens for a picture `wide` times as wide and `tall` times as tall: the point it looks at is in its middle.
    func picture(_ wide: Double, _ tall: Double) -> FilmLens {
        var lens = FilmLens(width: width * wide, height: height * tall)
        lens.isApple = isApple
        return lens
    }

    /// The distance from the lens's centre to the picture, in points.
    var focal: Double { height / 2 / tan((field ?? (isApple ? Self.appleFieldOfView : Self.verticalFieldOfView)) / 2 * .pi / 180) }

    /// `camera`'s eye and directions as this lens shows it. In Apple's map the camera's tilt is the one of the line through the
    /// view's middle; the point it looks at lies under that, at the camera's distance (13 goings-over of the recording: so the
    /// pictures and the map fit up, down and across to a third of a hundredth, else half a hundredth off up and down).
    func frame(_ camera: FilmCamera) -> CameraFrame {
        CameraFrame(camera, below: isApple && below != 0 ? atan(below / focal) : 0)
    }

    /// Metres of ground from the top to the bottom of the map's area per metre of distance, looking straight down.
    public static var extentPerDistance: Double { 2 * tan(verticalFieldOfView / 2 * .pi / 180) }

    /// The same across the map's area.
    public var widthPerDistance: Double { Self.extentPerDistance * width / height }

    /// Farther than this Apple's 3D map draws the globe and keeps it north up, whatever heading it is given (measured on
    /// the Mac 2.12.2026, the app's film: heading kept at 1,108 km, ignored at 1,340 km; crossing the border the picture
    /// turned at once by 176° and the map loaded anew). The film looks north in every view and flight that gets there.
    public static let headingLimit = 1_000_000.0

    /// Far out Apple's 3D map shows the Earth straight from above, whatever tilt it is given. A map of 390 × 844 points kept
    /// 10° up to 14,000 km and was flat at 15,000 km; a map of half that size was flat already at 9,000 km (Mac proofs
    /// 2.12.2026, runs 46886846399 and 46894411639). The line comes closer on a smaller map; if in step with its height,
    /// it lies near 11,000 km on the smallest iPhone screen (375 × 667 points). Crossing it with a tilt the picture would
    /// turn flat at once, so the film's tilt fades out well before it (`tiltShare(at:)`) ...
    public static let tiltFadesFrom = 1_800_000.0
    /// ... and is gone from here on.
    public static let tiltGoneAt = 7_500_000.0

    /// The share of the film's tilt kept at `distance`: all of it up to `tiltFadesFrom`, none from `tiltGoneAt`, smooth
    /// in between (by the logarithm of the distance, as the camera climbs).
    public static func tiltShare(at distance: Double) -> Double {
        let x = (log(max(distance, 1)) - log(tiltFadesFrom)) / (log(tiltGoneAt) - log(tiltFadesFrom))
        return 1 - FlightPace.smoothstep(x)
    }

    /// The film's camera is never farther than this from the ground. Apple's map goes no farther than 38,953 km, on a
    /// map of 390 × 844 points and on one of half that size alike (Mac proofs 2.12.2026, runs 46886846399 and
    /// 46894411639; asked for 45,000 and 60,000 km); farther, the picture would stand while the film climbs on.
    public static let farthestDistance = 36_000_000.0

    /// The steepest tilt Apple's 3D satellite map allows at `distance` (measured 2.12.2026): 35° above about 2,620 m,
    /// 60° above about 1,290 m, 70° below that, 75° under about 320 m. A tilt above it makes the picture jump.
    public static func maximumPitch(at distance: Double) -> Double {
        if distance > 2_620 { return 35 }
        if distance > 1_290 { return 60 }
        if distance > 320 { return 70 }
        return 75
    }

    /// Where `point` (`height` metres above sea level) lands on the map's area, in points from its top left corner;
    /// `nil` behind the camera or on the far side of the Earth.
    public func project(_ point: GeoCoordinate, height: Double = 0, camera: FilmCamera) -> (x: Double, y: Double)? {
        let frame = self.frame(camera), focal = self.focal
        let p = Vector3.onEarth(point, height: height)
        let q = p - frame.eye
        let depth = q.dot(frame.forward)
        guard depth > 1e-6 else { return nil }
        // The far side of the Earth: the ground there faces away from the eye.
        if (frame.eye - p).dot(p.normalized) < -1e-9 * p.length { return nil }
        return (width / 2 + focal * q.dot(frame.right) / depth, self.height / 2 - focal * q.dot(frame.up) / depth)
    }

    /// True when `point` sits safely ahead of the tilted camera's near plane, preventing horizon streak projection bursts.
    public func isAheadOfNearPlane(_ point: GeoCoordinate, height: Double = 0, camera: FilmCamera) -> Bool {
        let frame = CameraFrame(camera)
        let p = Vector3.onEarth(point, height: height)
        let q = p - frame.eye
        let minDepth = max(camera.distance * 0.14, 24.0)
        guard q.dot(frame.forward) >= minDepth else { return false }
        return (frame.eye - p).dot(p.normalized) >= -1e-9 * p.length
    }

    /// Whether `point` is on the map's area with `margin` (a share of the width and of the height) to every edge.
    public func shows(_ point: GeoCoordinate, height: Double = 0, camera: FilmCamera, margin: Double) -> Bool {
        guard let spot = project(point, height: height, camera: camera) else { return false }
        return spot.x >= width * margin && spot.x <= width * (1 - margin)
            && spot.y >= self.height * margin && spot.y <= self.height * (1 - margin)
    }
}

/// The camera's eye and its three directions on the Earth as a sphere, in metres from the Earth's centre.
struct CameraFrame {
    var eye: Vector3
    /// Where it looks.
    var forward: Vector3
    /// To the right of the picture and to its top.
    var right: Vector3
    var up: Vector3

    /// `below`: how far under the line it looks along the camera has the point it looks at, as an angle (`FilmLens.below`).
    init(_ camera: FilmCamera, below: Double = 0) {
        let center = Vector3.onEarth(camera.center, height: camera.aim)
        let normal = center.normalized
        let latitude = camera.center.latitude * .pi / 180, longitude = camera.center.longitude * .pi / 180
        let east = Vector3(x: -sin(longitude), y: cos(longitude), z: 0)
        let north = Vector3(x: -sin(latitude) * cos(longitude), y: -sin(latitude) * sin(longitude), z: cos(latitude))
        let heading = camera.heading * .pi / 180, pitch = camera.pitch * .pi / 180
        let ahead = north * cos(heading) + east * sin(heading)
        forward = ahead * sin(pitch) - normal * cos(pitch)
        right = east * cos(heading) - north * sin(heading)
        up = right.cross(forward)
        eye = center - (forward * cos(below) - up * sin(below)) * camera.distance
    }
}

struct Vector3: Hashable {
    var x: Double
    var y: Double
    var z: Double

    static func onEarth(_ point: GeoCoordinate, height: Double) -> Vector3 {
        let latitude = point.latitude * .pi / 180, longitude = point.longitude * .pi / 180
        let radius = GeoMath.earthRadiusMeters + height
        return Vector3(x: radius * cos(latitude) * cos(longitude), y: radius * cos(latitude) * sin(longitude), z: radius * sin(latitude))
    }

    var length: Double { (x * x + y * y + z * z).squareRoot() }
    var normalized: Vector3 { self * (1 / max(length, 1e-12)) }

    func dot(_ other: Vector3) -> Double { x * other.x + y * other.y + z * other.z }
    func cross(_ o: Vector3) -> Vector3 { Vector3(x: y * o.z - z * o.y, y: z * o.x - x * o.z, z: x * o.y - y * o.x) }

    static func + (a: Vector3, b: Vector3) -> Vector3 { Vector3(x: a.x + b.x, y: a.y + b.y, z: a.z + b.z) }
    static func - (a: Vector3, b: Vector3) -> Vector3 { Vector3(x: a.x - b.x, y: a.y - b.y, z: a.z - b.z) }
    static func * (a: Vector3, s: Double) -> Vector3 { Vector3(x: a.x * s, y: a.y * s, z: a.z * s) }
    static func += (a: inout Vector3, b: Vector3) { a = a + b }
}
