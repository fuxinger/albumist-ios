import Foundation
import AlbumistCore

/// Two fingers on the earth of „Deine Welt“ (E30-133, Fuchs 23.12.2026: „Die Erde kann man mit zwei Finger nicht drehen“): they make it
/// larger, turn it and pull it along at once, and the place between them stays between them, as on Apple's maps.
public struct EarthGrip: Hashable, Sendable {
    /// Turning begins only here, in degrees: two fingers that only zoom always turn a little too.
    static let threshold = 12.0

    /// The earth as the fingers took hold of it, and the point between them.
    private(set) var start: EarthFrame.Aim
    private(set) var point: EarthView.Point
    /// The place under that point; nil beside the earth.
    private(set) var place: GeoCoordinate?
    private var scale = 1.0
    /// How far the fingers turned, clockwise in degrees, and which part of it went by before the earth began to turn with them.
    private var rotation = 0.0
    private var ignored: Double?
    /// How far apart they were already when the hold began anew (`renew`).
    private var scaleBefore = 1.0
    /// How far the earth was turned; nothing once the fingers were between globe and map, where north is up (`EarthFrame.turning`).
    private var heading: Double

    public init(_ motion: EarthMotion, at point: EarthView.Point) {
        (start, self.point, place, heading) = (motion.aim, point, motion.view.place(at: point), motion.aim.heading)
    }

    /// Whether the fingers turn the earth.
    public var turns: Bool { ignored != nil }
    /// Whether they bring it nearer than it was when they took hold.
    public var isDown: Bool { scale > scaleBefore }

    /// The same fingers hold the earth from here on: it may go nearer now, or no longer, and does not jump to where it would be then.
    public mutating func renew(_ motion: EarthMotion, at point: EarthView.Point) {
        let held = self
        self = EarthGrip(motion, at: point)
        (scale, scaleBefore, rotation, ignored) = (held.scale, held.scale, held.rotation, held.ignored.map { _ in held.rotation })
    }

    /// The fingers moved: how much farther apart than at the start, and turned clockwise since then, in radians.
    public mutating func move(scale: Double, rotation radians: Double, on motion: EarthMotion) {
        if scale.isFinite, scale > 0 { self.scale = scale }
        if radians.isFinite {
            // A recognizer may count half a turn on as half a turn back.
            rotation += EarthView.wrapped(radians * 180 / .pi - rotation)
            if ignored == nil, abs(rotation) > Self.threshold { ignored = rotation > 0 ? Self.threshold : -Self.threshold }
        }
        // Once upright between globe and map it stays so until the fingers turn on.
        if motion.turning(radius(on: motion)) == 0 { (heading, ignored) = (0, ignored.map { _ in rotation }) }
    }

    private func radius(on motion: EarthMotion) -> Double {
        min(motion.nearest, max(motion.frame.smallest, start.radius * scale / scaleBefore))
    }

    /// Where the earth stands with the fingers now at `finger`. The search for it begins where it stood just before.
    func aim(at finger: EarthView.Point, on motion: EarthMotion) -> EarthFrame.Aim {
        let frame = motion.frame, last = motion.aim
        var free = start
        free.radius = radius(on: motion)
        let turned = ignored.map { rotation - $0 } ?? 0
        free.heading = EarthView.wrapped(heading * motion.release(of: start.radius, at: free.radius) - turned * motion.turning(free.radius))
        let way = EarthView.Point(x: finger.x - point.x, y: finger.y - point.y)
        guard let place else {
            // Beside the earth there is no place to hold: it grows and turns round its middle.
            free.middle = EarthView(middle: free.middle, radius: free.radius, heading: free.heading).turned(byX: way.x, y: way.y).middle
            return free
        }
        // The whole earth is a ball that grows round its middle; near, the place stays between the fingers.
        let isNear = start.radius >= frame.start, isOver = isNear && abs(EarthView.wrapped(place.longitude - start.middle.longitude)) > 90
        // From here on the place is held. Taken hold of just below `start` it comes there a little later, not at once.
        let holds = isNear ? frame.start : max(frame.start, start.radius * 1.25)
        guard free.radius < holds else {
            free.middle = last.middle
            if free.radius <= frame.near || last.radius < holds {
                let end = frame.stand(of: place, at: finger, on: free, overThePole: isOver)
                free.middle = GeoCoordinate(latitude: end.latitude, longitude: EarthView.wrapped(place.longitude - end.west))
            }
            return free.radius <= frame.near ? free : frame.aim(free, holding: place, at: finger)
        }
        // Between the two it goes evenly from its own middle to there. Held there all the way, a place at the edge of the whole earth took it
        // over the North Pole, or it jumped round to the place within one picture (finding Z656). Latitude and longitude for themselves,
        // so it never spins close to a pole.
        let near = EarthView.smooth(isNear ? frame.whole : max(frame.whole, start.radius), holds, free.radius)
        let own = EarthView(middle: free.middle, radius: free.radius, heading: free.heading).turned(byX: way.x, y: way.y).middle
        var there = free
        there.radius = max(free.radius, frame.start)
        let end = frame.stand(of: place, at: finger, on: there, overThePole: isOver)
        // Both counted from where it stood at the start: a place seen over the pole is nearly half a round away and must not change sides.
        let round = EarthView.wrapped(place.longitude - start.middle.longitude), pulled = EarthView.wrapped(own.longitude - start.middle.longitude)
        let east = round - pulled - end.west
        free.middle = GeoCoordinate(latitude: own.latitude + (end.latitude - own.latitude) * near, longitude: EarthView.wrapped(own.longitude + east * near))
        return free
    }
}

extension EarthFrame {
    /// Where the globe looks when `place` stands at `finger`: its latitude, never over a pole, and how far `west` of the place it is.
    /// `overThePole`: the place is seen on the other side of the pole. One answer for each, and it moves on evenly with the finger; where a
    /// place close to a pole cannot stand so far to the side, as near to it as it goes.
    func stand(of place: GeoCoordinate, at finger: EarthView.Point, on aim: Aim, overThePole: Bool) -> (latitude: Double, west: Double) {
        let view = view(of: aim.middle, radius: aim.radius, heading: aim.heading), centre = view.centre
        // Beside the earth its edge counts.
        let out = max(1, finger.distance(to: centre) / (view.radius * 0.9995))
        let point = EarthView.Point(x: centre.x + (finger.x - centre.x) / out, y: centre.y + (finger.y - centre.y) / out)
        guard let under = view.place(at: point) else { return (aim.middle.latitude, EarthView.wrapped(place.longitude - aim.middle.longitude)) }
        // The point under the finger as the globe's middle sees it: how far east, north and in front.
        let seen = GlobeVector(under), axes = EarthView(middle: aim.middle, radius: 1).axes
        let east = seen.dot(axes.right), north = seen.dot(axes.up), front = seen.dot(axes.back)
        let up = place.latitude * .pi / 180, high = asin(min(1, max(-1, sin(up) / max(hypot(north, front), 1e-9))))
        let west = asin(min(1, max(-1, east / max(cos(up), 1e-9)))), half = up < 0 ? -Double.pi : Double.pi
        let latitude = (overThePole ? half - high : high) - atan2(north, front)
        return (min(80, max(-80, latitude * 180 / .pi)), (overThePole ? half - west : west) * 180 / .pi)
    }

    /// `aim` moved until `place` stands at `point`, or as near to it as the earth lets it: never over a pole, never round the edge.
    func aim(_ aim: Aim, holding place: GeoCoordinate, at point: EarthView.Point) -> Aim {
        func away(_ middle: GeoCoordinate) -> EarthView.Point? {
            let (seen, front) = view(of: middle, radius: aim.radius, heading: aim.heading).point(of: place)
            return front > 0.02 ? .init(x: seen.x - point.x, y: seen.y - point.y) : nil
        }
        var aim = aim
        if away(aim.middle) == nil { aim.middle = GeoCoordinate(latitude: min(80, max(-80, place.latitude)), longitude: place.longitude) }
        for _ in 0..<12 {
            guard let now = away(aim.middle), hypot(now.x, now.y) > 0.02 else { break }
            // How the place moves on the screen with a hundredth of a degree north and east.
            let step = 0.01, middle = aim.middle
            guard let north = away(.init(latitude: middle.latitude + step, longitude: middle.longitude)),
                  let east = away(.init(latitude: middle.latitude, longitude: middle.longitude + step)) else { break }
            let a = (north.x - now.x) / step, b = (east.x - now.x) / step, c = (north.y - now.y) / step, d = (east.y - now.y) / step
            let area = a * d - b * c
            guard abs(area) > 1e-9 else { break }
            var latitude = -(d * now.x - b * now.y) / area, longitude = -(a * now.y - c * now.x) / area
            let long = max(1, max(abs(latitude), abs(longitude)) / 25)
            (latitude, longitude) = (latitude / long, longitude / long)
            var better: GeoCoordinate?
            for _ in 0..<6 {
                let next = GeoCoordinate(latitude: min(80, max(-80, middle.latitude + latitude)), longitude: EarthView.wrapped(middle.longitude + longitude))
                if let left = away(next), hypot(left.x, left.y) < hypot(now.x, now.y) { better = next; break }
                (latitude, longitude) = (latitude / 2, longitude / 2)
            }
            guard let better else { break }
            aim.middle = better
        }
        return aim
    }
}
