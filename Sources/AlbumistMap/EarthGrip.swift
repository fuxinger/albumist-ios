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
    /// Where north would be without the way between globe and map, on which it is up (`EarthFrame.turning`).
    private var heading: Double

    public init(_ motion: EarthMotion, at point: EarthView.Point) {
        (start, self.point, place) = (motion.aim, point, motion.view.place(at: point))
        heading = Self.heading(of: motion)
    }

    private static func heading(of motion: EarthMotion) -> Double {
        let turning = motion.turning(motion.aim.radius)
        return turning > 0.01 ? motion.aim.heading / turning : 0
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
        free.heading = EarthView.wrapped((heading - (ignored.map { rotation - $0 } ?? 0)) * motion.turning(free.radius))
        let way = EarthView.Point(x: finger.x - point.x, y: finger.y - point.y)
        guard let place else {
            // Beside the earth there is no place to hold: it grows and turns round its middle.
            free.middle = EarthView(middle: free.middle, radius: free.radius, heading: free.heading).turned(byX: way.x, y: way.y).middle
            return free
        }
        // The whole earth is a ball that grows round its middle; near, the place stays between the fingers.
        let near = EarthView.smooth(frame.whole, frame.start, free.radius)
        let own = frame.view(of: free.middle, radius: free.radius, heading: free.heading).point(of: place).point
        let target = EarthView.Point(x: (own.x + way.x) * (1 - near) + finger.x * near, y: (own.y + way.y) * (1 - near) + finger.y * near)
        free.middle = last.middle
        return frame.aim(free, holding: place, at: target)
    }
}

extension EarthFrame {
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
