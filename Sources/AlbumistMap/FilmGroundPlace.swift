import Foundation
import AlbumistCore

/// Where a `FilmGroundShot` lies on the screen for the film's camera: from a point of the picture (from its top left corner)
/// to the screen, `x' = (a x + b y + c) / (g x + h y + 1)`, `y' = (d x + e y + f) / (g x + h y + 1)`.
public struct FilmGroundPlace: Hashable, Sendable {
    public var a, b, c, d, e, f, g, h: Double
    /// How much larger than taken the picture shows in the middle of the screen.
    public var scale: Double

    /// The strip at the picture's foot that is never shown: Apple draws its logo and legal link there.
    public static let foot = 44.0
    /// The picture fades out over this share of its half width and half height towards its edges, so a nearer one lies in the
    /// one of the ground around it without a border.
    public static let rim = 0.14

    /// How much of a picture shows this far from the middle to its edge (0 ... 1): all of it, then softly nothing.
    public static func opacity(towardsEdge share: Double) -> Double {
        let t = min(max((1 - share) / rim, 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// `shot`'s place for `camera`; nil where a corner of the screen lies more than `beyond` points outside of the part of the
    /// picture that shows whole (`rim`).
    public init?(shot: FilmCamera, taken: FilmLens, camera: FilmCamera, lens: FilmLens, beyond: Double = 0) {
        let corners = [(0.0, 0.0), (lens.width, 0.0), (lens.width, lens.height), (0.0, lens.height)]
        let shows = taken.height - Self.foot, rim = (x: taken.width / 2 * Self.rim, y: shows / 2 * Self.rim)
        var at: [(x: Double, y: Double)] = []
        for corner in corners {
            guard let ground = lens.ground(x: corner.0, y: corner.1, camera: camera),
                  let spot = taken.project(ground, height: camera.aim, camera: shot) else { break }
            guard spot.x >= rim.x - beyond, spot.x <= taken.width - rim.x + beyond, spot.y >= rim.y - beyond,
                  spot.y <= shows - rim.y + beyond else { return nil }
            at.append(spot)
        }
        // How much larger than taken: the picture's points around the middle of the screen, over the ground.
        let middle = (x: lens.width / 2, y: lens.height / 2)
        guard let one = Self.spot(of: middle, on: shot, taken: taken, camera: camera, lens: lens),
              let beside = Self.spot(of: (middle.x + 1, middle.y), on: shot, taken: taken, camera: camera, lens: lens) else { return nil }
        scale = 1 / max(hypot(beside.x - one.x, beside.y - one.y), 1e-9)
        let m: [Double]
        // By four points both show (the Earth is round: beside them the two differ a little): the picture's own corners where it
        // lies within the screen, else the screen's.
        if beyond == .infinity, scale < 1 || at.count < corners.count,
           let there = Self.corners(of: shot, taken: taken, camera: camera, lens: lens).flatMap(Self.square) {
            m = [there[0] / taken.width, there[1] / taken.height, there[2], there[3] / taken.width, there[4] / taken.height, there[5],
                 there[6] / taken.width, there[7] / taken.height]
        } else if at.count == corners.count, let there = Self.square(to: at) {
            // From the screen to the picture, then the other way round.
            let s = [there[0] / lens.width, there[1] / lens.height, there[2], there[3] / lens.width, there[4] / lens.height, there[5],
                     there[6] / lens.width, there[7] / lens.height]
            let one = s[0] * s[4] - s[1] * s[3]
            guard abs(one) > 1e-12 else { return nil }
            m = [(s[4] - s[5] * s[7]) / one, (s[2] * s[7] - s[1]) / one, (s[1] * s[5] - s[2] * s[4]) / one,
                 (s[5] * s[6] - s[3]) / one, (s[0] - s[2] * s[6]) / one, (s[2] * s[3] - s[0] * s[5]) / one,
                 (s[3] * s[7] - s[4] * s[6]) / one, (s[1] * s[6] - s[0] * s[7]) / one]
        } else {
            return nil
        }
        (a, b, c, d, e, f, g, h) = (m[0], m[1], m[2], m[3], m[4], m[5], m[6], m[7])
    }

    /// Where the picture's corners lie on the screen.
    private static func corners(of shot: FilmCamera, taken: FilmLens, camera: FilmCamera, lens: FilmLens) -> [(x: Double, y: Double)]? {
        var at: [(x: Double, y: Double)] = []
        for corner in [(0.0, 0.0), (taken.width, 0.0), (taken.width, taken.height), (0.0, taken.height)] {
            guard let ground = taken.ground(x: corner.0, y: corner.1, camera: shot, height: camera.aim),
                  let spot = lens.project(ground, height: camera.aim, camera: camera) else { return nil }
            at.append(spot)
        }
        return at
    }

    /// From the square of side 1 to four corners (clockwise from the top left one): the eight numbers of a `FilmGroundPlace`.
    private static func square(to at: [(x: Double, y: Double)]) -> [Double]? {
        let dx1 = at[1].x - at[2].x, dx2 = at[3].x - at[2].x, sx = at[0].x - at[1].x + at[2].x - at[3].x
        let dy1 = at[1].y - at[2].y, dy2 = at[3].y - at[2].y, sy = at[0].y - at[1].y + at[2].y - at[3].y
        let under = dx1 * dy2 - dx2 * dy1
        guard abs(under) > 1e-9 else { return nil }
        let gu = (sx * dy2 - dx2 * sy) / under, hv = (dx1 * sy - sx * dy1) / under
        return [at[1].x - at[0].x + gu * at[1].x, at[3].x - at[0].x + hv * at[3].x, at[0].x,
                at[1].y - at[0].y + gu * at[1].y, at[3].y - at[0].y + hv * at[3].y, at[0].y, gu, hv]
    }

    /// Where in `shot`'s picture the ground at the screen's `point` lies.
    private static func spot(of point: (Double, Double), on shot: FilmCamera, taken: FilmLens,
                             camera: FilmCamera, lens: FilmLens) -> (x: Double, y: Double)? {
        guard let ground = lens.ground(x: point.0, y: point.1, camera: camera) else { return nil }
        return taken.project(ground, height: camera.aim, camera: shot)
    }

    /// The same for a picture Apple took `zoom` times larger around its middle than the film's lens says, and that much
    /// beside it (`FilmSnapshotGround` measures both on the picture itself).
    public func adjusted(zoom: Double, beside: (x: Double, y: Double), taken: FilmLens) -> Self {
        guard zoom > 0 else { return self }
        let one = 1 / zoom
        let x = taken.width / 2 - (taken.width / 2 + beside.x) * one, y = taken.height / 2 - (taken.height / 2 + beside.y) * one
        let depth = g * x + h * y + 1
        guard depth > 0 else { return self }
        var place = self
        place.c = (a * x + b * y + c) / depth
        place.f = (d * x + e * y + f) / depth
        place.a = a * one / depth
        place.b = b * one / depth
        place.d = d * one / depth
        place.e = e * one / depth
        place.g = g * one / depth
        place.h = h * one / depth
        place.scale = scale * one
        return place
    }

    public func callAsFunction(x: Double, y: Double) -> (x: Double, y: Double) {
        let depth = g * x + h * y + 1
        return ((a * x + b * y + c) / depth, (d * x + e * y + f) / depth)
    }

    /// The point of the picture that shows at the screen's point; nil where none does.
    public func picture(x: Double, y: Double) -> (x: Double, y: Double)? {
        // (a - g x) u + (b - h x) v = x - c and the same with y.
        let p = a - g * x, q = b - h * x, r = d - g * y, s = e - h * y, one = p * s - q * r
        guard abs(one) > 1e-12 else { return nil }
        let u = ((x - c) * s - q * (y - f)) / one, v = (p * (y - f) - (x - c) * r) / one
        return g * u + h * v + 1 > 0 ? (u, v) : nil
    }

    /// How much of the picture (`taken`) shows at the screen's point: all of it inside, nothing beside it (`rim`).
    public func opacity(x: Double, y: Double, taken: FilmLens) -> Double {
        guard let spot = picture(x: x, y: y) else { return 0 }
        let across = abs(spot.x / (taken.width / 2) - 1), along = abs(spot.y / ((taken.height - Self.foot) / 2) - 1)
        return Self.opacity(towardsEdge: across) * Self.opacity(towardsEdge: along)
    }
}

extension FilmLens {
    /// The ground at the screen's point, `height` metres above sea level (else at the height the camera looks at); nil in the
    /// sky.
    public func ground(x: Double, y: Double, camera: FilmCamera, height ground: Double? = nil) -> GeoCoordinate? {
        let frame = self.frame(camera), focal = self.focal
        let ray = (frame.forward + frame.right * ((x - width / 2) / focal) + frame.up * ((height / 2 - y) / focal)).normalized
        let radius = GeoMath.earthRadiusMeters + (ground ?? camera.aim), along = frame.eye.dot(ray)
        // The square root's two parts as a product: from low above the ground their squares are nearly alike.
        let far = (frame.eye - ray * along).length
        guard along < 0, far < radius else { return nil }
        let p = frame.eye + ray * (-along - ((radius - far) * (radius + far)).squareRoot())
        return GeoCoordinate(latitude: asin(min(max(p.z / p.length, -1), 1)) * 180 / .pi, longitude: atan2(p.y, p.x) * 180 / .pi)
    }

    /// The camera for a still of Apple's map that shows exactly what the map on the screen shows for `camera`: a still has what it looks at in
    /// its middle, the map a little under it (`below`). Nil where the middle shows no ground.
    public func still(of camera: FilmCamera) -> FilmCamera? {
        let map = apple, frame = map.frame(camera)
        guard let middle = map.ground(x: width / 2, y: height / 2, camera: camera) else { return nil }
        let point = Vector3.onEarth(middle, height: camera.aim), normal = point.normalized
        let latitude = middle.latitude * .pi / 180, longitude = middle.longitude * .pi / 180
        let east = Vector3(x: -sin(longitude), y: cos(longitude), z: 0)
        let north = Vector3(x: -sin(latitude) * cos(longitude), y: -sin(latitude) * sin(longitude), z: cos(latitude))
        let heading = atan2(-frame.right.dot(north), frame.right.dot(east)) * 180 / .pi
        return FilmCamera(center: middle, distance: (point - frame.eye).length, pitch: acos(min(max(-frame.forward.dot(normal), -1), 1)) * 180 / .pi,
                          heading: heading < 0 ? heading + 360 : heading, aim: camera.aim)
    }
}
