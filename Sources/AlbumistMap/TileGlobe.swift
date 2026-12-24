import Foundation
import AlbumistCore

/// The small globe on the start page's tile "Weltkugel" (A197, draft „Auf dem Tisch“, E30-145): where the eye stands, and what lies over
/// the drawn earth: the way from home to the newest trip, that trip's photo on a fine needle, and a small golden point for each trip
/// before it. Home is only ever the middle of the home country, never the home itself.
public struct TileGlobe: Hashable, Sendable, Codable {
    public typealias Point = EarthView.Point

    /// Up to here a trip is close to home: no way is drawn, and the eye stands beside the place.
    static let near = 14.0
    /// Up to here the eye stands halfway between home and the trip; farther away it turns to the trip, and the way comes over the horizon.
    static let far = 104.0
    /// How far beside a place close to home the eye stands, and how far in front of one far away.
    static let beside = 11.0, before = 26.0
    /// The photo's round paper, and how long its needle is from the place to the photo's middle, in units of the picture.
    public static let photo = 13.0
    static let needle = 25.5

    /// The place under the eye.
    public var middle: GeoCoordinate
    /// The newest trip's place; nil: no trip has one.
    public var trip: GeoCoordinate?
    /// The middle of the home country; nil when it is not known.
    public var home: GeoCoordinate?
    /// The places of the trips before, newest first.
    public var earlier: [GeoCoordinate]

    /// `trips`: the places, newest first.
    public init(home: GeoCoordinate?, trips: [GeoCoordinate]) {
        self.home = home
        trip = trips.first
        earlier = Array(trips.dropFirst())
        middle = Self.stand(home: home, trip: trips.first, before: trips.dropFirst().first)
    }

    /// The angle between home and the newest trip, in degrees; nil without one of them.
    public var degrees: Double? { home.flatMap { home in trip.map { Self.angle(home, $0) } } }
    /// A way from home is drawn.
    public var hasWay: Bool { degrees.map { $0 >= Self.near } ?? false }

    private static func angle(_ a: GeoCoordinate, _ b: GeoCoordinate) -> Double { GlobeVector(a).angle(to: GlobeVector(b)) * 180 / .pi }

    private static func stand(home: GeoCoordinate?, trip: GeoCoordinate?, before earlier: GeoCoordinate?) -> GeoCoordinate {
        // Europe and Africa, as `PassportGlobe`, when nothing is known.
        guard let trip else { return home.map { beside($0, toward: nil) } ?? GeoCoordinate(latitude: 25, longitude: 12) }
        guard let home, angle(home, trip) >= near else { return beside(trip, toward: earlier) }
        let wide = angle(home, trip), isSeen = wide <= far
        let there = EarthView.between(home, trip, at: isSeen ? 0.5 : 1 - before / wide), ends = isSeen ? [home, trip] : [trip]
        // Never tipped farther to a pole than both places need to be seen well.
        var stand = GeoCoordinate(latitude: min(48, max(-40, there.latitude)), longitude: there.longitude)
        while stand.latitude != there.latitude, ends.contains(where: { GlobeVector($0).dot(GlobeVector(stand)) < 0.34 }) {
            stand.latitude = stand.latitude < there.latitude ? min(there.latitude, stand.latitude + 1) : max(there.latitude, stand.latitude - 1)
        }
        return stand
    }

    /// Beside a place, on the way to the trip before; without one, or with one at the same place, on the way to the equator.
    private static func beside(_ place: GeoCoordinate, toward other: GeoCoordinate?) -> GeoCoordinate {
        let wide = other.map { angle(place, $0) } ?? 0
        var stand = place
        if let other, wide > 1 {
            stand = EarthView.between(place, other, at: min(0.5, beside / wide))
        } else {
            stand.latitude -= place.latitude < 0 ? max(-beside, place.latitude) : min(beside, place.latitude)
        }
        stand.latitude = min(45, max(-45, stand.latitude))
        return stand
    }

    // MARK: On the picture

    /// What is drawn over the earth, in the units of the picture (`TileTable.Picture`).
    public struct Drawing: Hashable, Sendable {
        /// The way from home as far as it is in sight, up to the trip; empty when none is drawn.
        public var way: [Point] = []
        public var home: Point?
        public var earlier: [Point] = []
        /// The trip's place, and the middle of its photo over it.
        public var foot: Point?
        public var head: Point?
        /// While the globe turns to a new trip (`TileGlobe.drawing(turning:)`): how much of all this is seen, and how large its photo is.
        public var opacity = 1.0
        public var grown = 1.0
    }

    /// The earth on its picture, the eye over `middle`.
    public func view(wide: Bool) -> EarthView {
        let globe = TileTable.globe(wide: wide)
        return EarthView(middle: middle, radius: globe.radius, centre: globe.middle)
    }

    public func drawing(wide: Bool) -> Drawing { drawing(on: view(wide: wide), wide: wide, leaning: nil) }

    /// `leaning`: from the trip's place to its photo; nil: where it stands best.
    func drawing(on view: EarthView, wide: Bool, leaning: Point?) -> Drawing {
        var drawing = Drawing()
        if hasWay, let home, let trip {
            drawing.way = Self.way(from: home, to: trip, on: view)
            let (point, front) = view.point(of: home)
            if front > 0.05 { drawing.home = point }
        }
        guard let trip else { return drawing }
        let foot = view.point(of: trip).point
        let head = leaning.map { Point(x: foot.x + $0.x, y: foot.y + $0.y) } ?? head(over: foot, on: view, wide: wide)
        (drawing.foot, drawing.head) = (foot, head)
        for place in earlier {
            let (point, front) = view.point(of: place)
            // Clear of the edge, of the newest trip, of its photo and of the points there already.
            guard front > 0.1, point.distance(to: foot) > 4, point.distance(to: head) > Self.photo + 1.5,
                  drawing.earlier.allSatisfy({ $0.distance(to: point) > 3 }) else { continue }
            drawing.earlier.append(point)
        }
        return drawing
    }

    /// The shortest way over the earth, lifted off it in its middle; what lies behind the earth is left out.
    private static func way(from home: GeoCoordinate, to trip: GeoCoordinate, on view: EarthView) -> [Point] {
        let wide = GlobeVector(home).angle(to: GlobeVector(trip)), lift = min(0.3 * wide, 0.13), lean = min(1, max(0, 1.5 - wide)), steps = 90
        // Opposite each other there is no one shortest way.
        guard .pi - wide > 1e-3 else { return [] }
        var way: [Point] = []
        for step in 0...steps {
            let part = Double(step) / Double(steps), height = 1 + lift * sin(.pi * part)
            let (point, front) = view.point(of: EarthView.between(home, trip, at: part))
            let out = height * (max(0, 1 - front * front)).squareRoot()
            // Lifted it can be seen over the edge of the earth.
            guard height < 1.055 ? front > 0.02 : front >= 0 || out > 1.004 else {
                way = []
                continue
            }
            way.append(Point(x: view.centre.x + (point.x - view.centre.x) * height,
                             y: view.centre.y + (point.y - view.centre.y) * height - view.radius * (height - 1) * lean * 0.8))
        }
        return way.count > 1 ? way : []
    }

    /// The photo leans to the side the way does not come from, and stays whole on the picture.
    private func head(over foot: Point, on view: EarthView, wide: Bool) -> Point {
        let size = TileTable.Picture(globe: true, wide: wide).size, room = Self.photo + 2
        func head(_ degrees: Double) -> Point {
            Point(x: foot.x + sin(degrees * .pi / 180) * Self.needle, y: foot.y - cos(degrees * .pi / 180) * Self.needle)
        }
        func fits(_ point: Point) -> Bool { point.x >= room && point.x <= size.width - room && point.y >= room && point.y <= size.height - room }
        let sides = [25.0, -25, 62, -62, 118, -118, 155, -155].filter { fits(head($0)) }
        guard hasWay, let home, let trip else { return head(sides.first ?? 25) }
        let near = view.point(of: EarthView.between(home, trip, at: 0.85)).point
        let comes = atan2(near.x - foot.x, foot.y - near.y) * 180 / .pi
        return head(sides.first { abs(EarthView.wrapped($0 - comes)) > 46 } ?? sides.first ?? 25)
    }
}
