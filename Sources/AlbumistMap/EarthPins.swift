import Foundation
import AlbumistCore

/// Where the trips' photos stand on the globe of „Deine Welt“ in one picture (E30-111): each over its place, the trip in the middle
/// larger, and where they would cover each other one for all of them, with their number. Near, on Apple's map, each place of a trip has
/// its own (`EarthFrame.places`).
public struct EarthPins: Hashable, Sendable {
    /// The trip whose photo it is, and near which of its other places; nil for the trip's own photo.
    public struct Subject: Hashable, Sendable {
        public var trip: AlbumistID
        public var place: Int?
    }

    public struct Pin: Hashable, Sendable, Identifiable {
        public var id: Subject
        public var trip: AlbumistID { id.trip }
        /// Which place of the trip it means, into `TripGeometry.places`; nil from far, where it means the whole trip.
        public var place: Int?
        public var coordinate: GeoCoordinate
        /// The place's own photo; nil for the trip's.
        public var cover: AssetID?
        /// Its place on the screen, and how far over it the photo's middle stands.
        public var x: Double
        public var y: Double
        public var lift: Double
        public var side: Double
        /// Fades towards the edge of the earth.
        public var opacity: Double
        /// The trips it stands for, its own first.
        public var trips: [AlbumistID]
        /// How many photos it stands for: from far one for each trip, near one for each of their places.
        public var count: Int
        public var isCurrent: Bool
        /// How large the earth has to be for the farthest it stands for to have a photo of its own; nil when it stands for itself alone.
        public var apart: Double?
    }

    /// What wants a photo: a trip, or near one of its places.
    private struct Spot {
        var id: Subject
        var place: Int?
        var coordinate: GeoCoordinate
        var cover: AssetID?

        static func all(of trip: EarthContent.Trip, isNear: Bool) -> [Spot] {
            guard isNear, !trip.places.isEmpty else { return [Spot(id: .init(trip: trip.id), coordinate: trip.place)] }
            return (trip.places.filter(\.isMain) + trip.places.filter { !$0.isMain }).map {
                Spot(id: .init(trip: trip.id, place: $0.isMain ? nil : $0.index), place: $0.index, coordinate: $0.coordinate, cover: $0.cover)
            }
        }
    }

    public struct Sizes: Hashable, Sendable {
        public var current: Double
        public var other: Double

        public init(current: Double, other: Double) {
            self.current = current
            self.other = other
        }

        public static let large = Sizes(current: 56, other: 38)
        /// On the iPhone SE.
        public static let small = Sizes(current: 50, other: 38)
    }

    /// The trip in the middle first.
    public var pins: [Pin] = []
    /// Where the house stands; nil while it is out of sight or under a photo.
    public var home: EarthView.Point?

    public init() {}

    /// `current`: the trip whose card is in the middle; `chosen`: the place of it that was tapped, whose photo is the large one instead of the
    /// main one's. Only from `EarthFrame.photos` on: before, they would cover the colour.
    public init(trips: [EarthContent.Trip], current: AlbumistID?, chosen: Int? = nil, home: GeoCoordinate?, view: EarthView, frame: EarthFrame,
                sizes: Sizes) {
        guard view.radius > frame.photos else { return }
        let isNear = view.radius > frame.places
        var order = (trips.filter { $0.id == current } + trips.filter { $0.id != current }).flatMap { Spot.all(of: $0, isNear: isNear) }
        // The large one first: it stands for those it would cover.
        if let chosen, let index = order.firstIndex(where: { $0.id.trip == current && $0.place == chosen }) { order.insert(order.remove(at: index), at: 0) }
        for (index, spot) in order.enumerated() {
            let isCurrent = index == 0 && spot.id.trip == current, side = isCurrent ? sizes.current : sizes.other
            let (place, front) = view.point(of: spot.coordinate), lift = side / 2 + (isCurrent ? 13 : 9), middle = place.y - lift
            let opacity = EarthView.smooth(0.04, 0.24, front)
            guard frame.holds(x: place.x, y: place.y, photo: middle, side: side, onMap: view.radius >= frame.landed), opacity > 0 else { continue }
            let host = pins.firstIndex { pin in
                hypot(pin.x - place.x, pin.y - pin.lift - middle) < (pin.side + side) / 2 + 3 || hypot(pin.x - place.x, pin.y - place.y) < 20
            }
            if let host {
                pins[host].count += 1
                if !pins[host].trips.contains(spot.id.trip) { pins[host].trips.append(spot.id.trip) }
                let away = hypot(pins[host].x - place.x, pins[host].y - place.y)
                pins[host].apart = min(pins[host].apart ?? .infinity, view.radius * ((pins[host].side + side) / 2 + 3) / max(away, 1e-9))
            } else {
                pins.append(Pin(id: spot.id, place: spot.place, coordinate: spot.coordinate, cover: spot.cover, x: place.x, y: place.y, lift: lift, side: side,
                                opacity: opacity, trips: [spot.id.trip], count: 1, isCurrent: isCurrent))
            }
        }
        // Home is rounded to its area and never stands in a street (`RoundedHome`).
        guard let home, !trips.isEmpty, view.radius < frame.radius(across: 300_000) else { return }
        let (house, front) = view.point(of: home)
        guard front > 0.2, house.y > frame.top, house.y < frame.bottom,
              pins.allSatisfy({ hypot($0.x - house.x, $0.y - $0.lift - house.y) > $0.side / 2 + 14 }) else { return }
        self.home = house
    }

    /// The pin a finger means: the nearest within reach, each at least 44 points wide.
    public func pin(atX x: Double, y: Double) -> Pin? {
        pins.map { (pin: $0, away: hypot($0.x - x, $0.y - $0.lift - y)) }
            .filter { $0.away <= max(22, $0.pin.side / 2 + 4) }
            .min { $0.away < $1.away }?.pin
    }
}

extension EarthFrame {
    /// Whether a photo is drawn whose middle stands at the height `photo` over its place: on the globe between the title and the buttons, on the
    /// map as long as any of it is in the picture, for there it moves with the ground, under the title's veil and the cards.
    func holds(x: Double, y: Double, photo: Double, side: Double, onMap: Bool) -> Bool {
        if onMap { return x > -side / 2 - 8 && x < width + side / 2 + 8 && y > 0 && photo - side / 2 < height }
        return x > 12 && x < width - 12 && photo - side / 2 > top + 2 && y < bottom + 10
    }

    /// Whether all of a photo and the foot of its pole can be seen between the title and what lies below.
    public func shows(_ pin: EarthPins.Pin) -> Bool {
        let photo = pin.y - pin.lift, half = pin.side / 2
        return pin.x > half + 4 && pin.x < width - half - 4 && photo - half > top + 4 && pin.y < bottom - 4
    }
}
