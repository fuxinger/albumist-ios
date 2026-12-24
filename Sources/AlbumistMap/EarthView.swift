import Foundation
import AlbumistCore

/// The camera of „Deine Welt“ (E30-111, Fuchs 22.12.2026 „So bauen“): the earth seen from far away, so on the screen it is a
/// circle of `radius` points round `centre` with `middle` in its middle, turned so that `heading` is up. Near, where Apple's flat map comes
/// over it (`EarthFrame.landing`), it is rolled out as flat as that (`flat`). The shader, the photos above it, the finger and the flights all
/// read this one value, so they agree on every point.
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
    /// How far the ground round `middle` is rolled out: 0 the globe, 1 the flat map (Mercator, `sheet`), in between on the way.
    public var flat: Double

    public init(middle: GeoCoordinate, radius: Double, centre: Point = Point(x: 0, y: 0), heading: Double = 0, flat: Double = 0) {
        self.middle = middle
        self.radius = radius
        self.centre = centre
        self.heading = heading
        self.flat = flat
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
        let vector = GlobeVector(place), axes = axes, front = vector.dot(axes.back)
        let ball = Point(x: vector.dot(axes.right), y: vector.dot(axes.up))
        let seen = flat > 0 && front > 0 ? rolledOut(place, ball, axes) : ball
        return (Point(x: centre.x + radius * seen.x, y: centre.y - radius * seen.y), front)
    }

    /// The place under a point of the screen; nil beside the earth.
    public func place(at point: Point) -> GeoCoordinate? {
        guard radius > 0 else { return nil }
        let axes = axes, seen = Point(x: (point.x - centre.x) / radius, y: (centre.y - point.y) / radius)
        let ball = flat > 0 ? onBall(seen, axes) : seen, square = ball.x * ball.x + ball.y * ball.y
        guard square < 1 else { return nil }
        return (axes.right * ball.x + axes.up * ball.y + axes.back * (1 - square).squareRoot()).coordinate
    }

    // MARK: Rolled out

    /// The flat map round `middle`: as large as the globe there, Mercator as Apple's flat map is (measured in the Mac proof 51449028313: at
    /// the edge of the screen the globe alone was up to 73 points off).
    public struct Sheet: Hashable, Sendable {
        /// How wide a radian of longitude is, in radii of the earth.
        public var wide: Double
        /// How far up `middle` lies on the map of the whole earth.
        public var north: Double
    }

    /// The earth never looks nearer to a pole than 80 degrees (`EarthFrame.aim`), Mercator goes to 85.
    public var sheet: Sheet {
        let latitude = min(85, max(-85, middle.latitude)) * .pi / 180
        return Sheet(wide: cos(latitude), north: atanh(sin(latitude)))
    }

    /// Where the ball shows what the sheet, as far as it is rolled out, shows at `seen`; both from the middle in radii of the earth, y up.
    /// The shader does the same for each pixel (`EarthShader`).
    private func onBall(_ seen: Point, _ axes: Axes) -> Point {
        let turn = heading * .pi / 180, sheet = sheet
        let east = (seen.x * cos(turn) + seen.y * sin(turn)) / sheet.wide + middle.longitude * .pi / 180
        let north = (seen.y * cos(turn) - seen.x * sin(turn)) / sheet.wide + sheet.north
        let place = GlobeVector(sin(east) / cosh(north), tanh(north), cos(east) / cosh(north))
        return Point(x: seen.x + flat * (place.dot(axes.right) - seen.x), y: seen.y + flat * (place.dot(axes.up) - seen.y))
    }

    /// The other way: where a place stands that the ball shows at `ball`. Newton's search, begun between the two; it always gets there, for
    /// what is rolled out never folds (`EarthLandingTests`).
    private func rolledOut(_ place: GeoCoordinate, _ ball: Point, _ axes: Axes) -> Point {
        let turn = heading * .pi / 180, sheet = sheet, latitude = min(89.9, max(-89.9, place.latitude)) * .pi / 180
        let east = Self.wrapped(place.longitude - middle.longitude) * .pi / 180 * sheet.wide, north = (atanh(sin(latitude)) - sheet.north) * sheet.wide
        let map = Point(x: east * cos(turn) - north * sin(turn), y: north * cos(turn) + east * sin(turn))
        guard flat < 1 else { return map }
        func away(_ seen: Point) -> Point {
            let there = onBall(seen, axes)
            return Point(x: there.x - ball.x, y: there.y - ball.y)
        }
        var seen = Point(x: ball.x + flat * (map.x - ball.x), y: ball.y + flat * (map.y - ball.y)), now = away(seen)
        for _ in 0..<20 {
            guard hypot(now.x, now.y) * radius > 1e-6 else { break }
            // How it moves on the ball with a small step to the right and up.
            let step = 1e-6, right = away(Point(x: seen.x + step, y: seen.y)), up = away(Point(x: seen.x, y: seen.y + step))
            let a = (right.x - now.x) / step, b = (up.x - now.x) / step, c = (right.y - now.y) / step, d = (up.y - now.y) / step, area = a * d - b * c
            guard abs(area) > 1e-9 else { break }
            var way = Point(x: (b * now.y - d * now.x) / area, y: (c * now.x - a * now.y) / area), better: (Point, Point)?
            for _ in 0..<8 {
                let next = Point(x: seen.x + way.x, y: seen.y + way.y), left = away(next)
                if hypot(left.x, left.y) < hypot(now.x, now.y) { better = (next, left); break }
                way = Point(x: way.x / 2, y: way.y / 2)
            }
            guard let better else { break }
            (seen, now) = better
        }
        return seen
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
