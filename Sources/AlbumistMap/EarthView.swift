import Foundation
import AlbumistCore

/// The camera of „Deine Welt“ (E30-111, Fuchs 22.12.2026 „So bauen“): the earth seen from far away, so on the screen it is a
/// circle of `radius` points round `centre` with `middle` in its middle, turned so that `heading` is up. Near, where Apple's map comes
/// over it (`EarthFrame.landing`), it is seen from an `eye` as near as that map's. The shader, the photos above it, the finger and the
/// flights all read this one value, so they agree on every point.
public struct EarthView: Hashable, Sendable {
    /// A point of the screen, in points, y down.
    public struct Point: Hashable, Sendable {
        public var x: Double
        public var y: Double

        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }

        public func distance(to other: Point) -> Double { hypot(x - other.x, y - other.y) }
    }

    public var middle: GeoCoordinate
    public var radius: Double
    public var centre: Point
    /// The compass direction at the top of the screen, in degrees from north towards east, -180 to 180 (E30-133): 0 is north,
    /// 90 is east, as `MKMapCamera.heading` counts.
    public var heading: Double
    public var eye: Eye

    /// Where the earth is seen from.
    public struct Eye: Hashable, Sendable {
        /// How far over the screen's middle the earth's middle stands, in points: what stands there is seen a little from the side.
        public var over: Double
        /// One divided by how many points the eye is away from the ground; 0: from far away, every line of sight is parallel.
        public var closeness: Double

        public static let far = Eye(over: 0, closeness: 0)

        public init(over: Double, closeness: Double) {
            self.over = over
            self.closeness = closeness
        }
    }

    public init(middle: GeoCoordinate, radius: Double, centre: Point = Point(x: 0, y: 0), heading: Double = 0, eye: Eye = .far) {
        self.middle = middle
        self.radius = radius
        self.centre = centre
        self.heading = heading
        self.eye = eye
    }

    /// The directions of the globe's space (`GlobeVector`) that point to the right, up and out of the screen.
    public struct Axes: Hashable, Sendable {
        public var right: GlobeVector
        public var up: GlobeVector
        public var back: GlobeVector
    }

    public var axes: Axes {
        let longitude = middle.longitude * .pi / 180
        let back = GlobeVector(middle), east = GlobeVector(cos(longitude), 0, -sin(longitude)), north = back.cross(east)
        guard heading != 0 else { return Axes(right: east, up: north, back: back) }
        let turn = heading * .pi / 180
        return Axes(right: east * cos(turn) - north * sin(turn), up: north * cos(turn) + east * sin(turn), back: back)
    }

    /// The same earth, the camera moved down the screen by an angle, whichever way that is on the earth, also over a pole.
    func lowered(by degrees: Double) -> EarthView {
        let axes = axes, angle = degrees * .pi / 180
        let back = axes.back * cos(angle) - axes.up * sin(angle), up = axes.up * cos(angle) + axes.back * sin(angle)
        var lowered = self
        lowered.middle = back.coordinate
        lowered.heading = 0
        let straight = lowered.axes
        lowered.heading = atan2(up.dot(straight.right), up.dot(straight.up)) * 180 / .pi
        return lowered
    }

    /// Where a place stands on the screen, and how far in front: 1 in the middle of the earth, 0 at its edge, below 0 behind.
    public func point(of place: GeoCoordinate) -> (point: Point, front: Double) {
        let vector = GlobeVector(place), axes = axes
        let x = radius * vector.dot(axes.right), y = radius * vector.dot(axes.up), back = vector.dot(axes.back)
        guard eye.closeness > 0 else { return (Point(x: centre.x + x, y: centre.y - y), back) }
        // The line of sight meets the ground's plane at the earth's middle in a point of the screen; the place lies this deep under it.
        let deep = (1 - back) * radius * eye.closeness, seen = Point(x: x / (1 + deep), y: (y - deep * eye.over) / (1 + deep))
        let toEye = sight(x: seen.x, y: seen.y)
        let front = (vector.dot(axes.right) * toEye.x + vector.dot(axes.up) * toEye.y + back) / (toEye.x * toEye.x + toEye.y * toEye.y + 1).squareRoot()
        return (Point(x: centre.x + seen.x, y: centre.y - seen.y), front)
    }

    /// From a point of the screen (from the earth's middle, y up) towards the eye, one point nearer to it.
    private func sight(x: Double, y: Double) -> Point { Point(x: -x * eye.closeness, y: -(y + eye.over) * eye.closeness) }

    /// The place under a point of the screen; nil beside the earth.
    public func place(at point: Point) -> GeoCoordinate? {
        guard radius > 0 else { return nil }
        let x = (point.x - centre.x) / radius, y = (centre.y - point.y) / radius, square = x * x + y * y
        let axes = axes
        guard eye.closeness > 0 else {
            guard square < 1 else { return nil }
            return (axes.right * x + axes.up * y + axes.back * (1 - square).squareRoot()).coordinate
        }
        // Where the line of sight first meets the earth, in its radii.
        let toEye = sight(x: x * radius, y: y * radius)
        let along = x * toEye.x + y * toEye.y + 1, reach = along * along - (toEye.x * toEye.x + toEye.y * toEye.y + 1) * square
        guard along > 0, reach > 0 else { return nil }
        let way = -square / (along + reach.squareRoot())
        return (axes.right * (x + way * toEye.x) + axes.up * (y + way * toEye.y) + axes.back * (1 + way)).coordinate
    }

    // MARK: On the way

    /// How far a flight rises on its way between two places far apart, so that both ends are in sight.
    public static let rise = 0.95
    /// The flights of „2011 bis heute“ rise less: they go from country to country.
    public static let storyRise = 0.55

    /// The view at `t` (0 to 1) of the way to `other`: the shortest way round the earth, the size in even steps, and between
    /// places far apart a rise in the middle.
    public func toward(_ other: EarthView, at t: Double, rise: Double = 0) -> EarthView {
        guard t > 0 else { return self }
        guard t < 1 else { return other }
        let wide = angle(to: other.middle)
        let dip = rise * sin(.pi * t) * Self.smooth(0.12, 1.2, wide)
        return EarthView(middle: Self.between(middle, other.middle, at: t),
                         radius: exp(log(radius) + (log(other.radius) - log(radius)) * t - dip),
                         centre: Point(x: centre.x + (other.centre.x - centre.x) * t, y: centre.y + (other.centre.y - centre.y) * t),
                         heading: Self.wrapped(heading + Self.wrapped(other.heading - heading) * t))
    }

    /// How long a flight to `other` takes: longer the farther it turns and the more the size changes, never long to wait for.
    public func seconds(to other: EarthView) -> Double {
        let turn = abs(Self.wrapped(other.heading - heading)) / 180
        return min(1.7, max(0.62, 0.62 + angle(to: other.middle) * 0.9 + abs(log(radius / other.radius)) * 0.26 + turn * 0.5))
    }

    /// The angle at the middle of the earth between here and `place`, in radians.
    public func angle(to place: GeoCoordinate) -> Double { GlobeVector(middle).angle(to: GlobeVector(place)) }

    /// The view turned by a finger's way in points: the place under the finger stays under it, near enough in the middle of the earth.
    /// What is up stays up. Never over a pole.
    public func turned(byX x: Double, y: Double) -> EarthView {
        let degrees = 180 / Double.pi / max(radius, 1), turn = heading * .pi / 180
        let (x, y) = heading == 0 ? (x, y) : (x * cos(turn) - y * sin(turn), y * cos(turn) + x * sin(turn))
        var turned = self
        // Close to a pole a far earth would spin; near it the ground goes with the finger there too.
        let wide = max(min(0.35, 250 / max(radius, 1)), cos(middle.latitude * .pi / 180))
        turned.middle.latitude = min(80, max(-80, middle.latitude + y * degrees))
        turned.middle.longitude = Self.wrapped(middle.longitude - x * degrees / wide)
        return turned
    }

    /// The point at `t` of the shortest way between two places.
    public static func between(_ start: GeoCoordinate, _ end: GeoCoordinate, at t: Double) -> GeoCoordinate {
        let a = GlobeVector(start), b = GlobeVector(end), wide = a.angle(to: b)
        // Opposite each other there is no shortest way, and next to each other it is a straight line.
        guard wide > 1e-6, .pi - wide > 1e-6 else { return t < 0.5 ? start : end }
        return (a * (sin((1 - t) * wide) / sin(wide)) + b * (sin(t * wide) / sin(wide))).coordinate
    }

    /// The middle of places on the earth; nil without places, or where they lie all around it and have none.
    public static func middle(of places: [GeoCoordinate]) -> GeoCoordinate? {
        let sum = places.reduce(GlobeVector.zero) { $0 + GlobeVector($1) }
        return sum.length > 0.05 * Double(places.count) ? sum.coordinate : nil
    }

    /// A longitude or a direction, from -180 to 180.
    static func wrapped(_ degrees: Double) -> Double {
        let turned = (degrees + 180).truncatingRemainder(dividingBy: 360)
        return (turned < 0 ? turned + 360 : turned) - 180
    }

    /// 0 below `low`, 1 above `high`, a soft step between them.
    public static func smooth(_ low: Double, _ high: Double, _ value: Double) -> Double {
        let t = min(1, max(0, (value - low) / (high - low)))
        return t * t * (3 - 2 * t)
    }
}
