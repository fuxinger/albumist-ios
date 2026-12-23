import Foundation
import AlbumistCore

/// Where the trips' photos stand on the globe of „Deine Welt“ in one picture (E30-111): each over its place, the trip in the middle
/// larger, and where they would cover each other one for all of them, with their number.
public struct EarthPins: Hashable, Sendable {
    public struct Pin: Hashable, Sendable, Identifiable {
        /// The trip whose photo it is.
        public var id: AlbumistID
        /// Its place on the screen, and how far over it the photo's middle stands.
        public var x: Double
        public var y: Double
        public var lift: Double
        public var side: Double
        /// Fades towards the edge of the earth.
        public var opacity: Double
        /// The trips it stands for, its own first.
        public var trips: [AlbumistID]
        public var isCurrent: Bool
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

    /// `current`: the trip whose card is in the middle. Only from `EarthFrame.photos` on: before, they would cover the colour.
    public init(trips: [EarthContent.Trip], current: AlbumistID?, home: GeoCoordinate?, view: EarthView, frame: EarthFrame, sizes: Sizes) {
        guard view.radius > frame.photos else { return }
        let order = trips.filter { $0.id == current } + trips.filter { $0.id != current }
        for trip in order {
            let isCurrent = trip.id == current, side = isCurrent ? sizes.current : sizes.other
            let (place, front) = view.point(of: trip.place), lift = side / 2 + (isCurrent ? 13 : 9), middle = place.y - lift
            let inside = middle - side / 2 > frame.top + 2 && place.y < frame.bottom + 10 && place.x > 12 && place.x < frame.width - 12
            let opacity = EarthView.smooth(0.04, 0.24, front)
            guard inside, opacity > 0 else { continue }
            let host = pins.firstIndex { pin in
                hypot(pin.x - place.x, pin.y - pin.lift - middle) < (pin.side + side) / 2 + 3 || hypot(pin.x - place.x, pin.y - place.y) < 20
            }
            if let host {
                pins[host].trips.append(trip.id)
            } else {
                pins.append(Pin(id: trip.id, x: place.x, y: place.y, lift: lift, side: side, opacity: opacity, trips: [trip.id], isCurrent: isCurrent))
            }
        }
        guard let home, !trips.isEmpty else { return }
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
