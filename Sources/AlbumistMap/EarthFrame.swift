import Foundation
import AlbumistCore

/// How „Deine Welt“ frames the earth on a screen (E30-111): the sizes it takes, from the whole earth to one trip, and where it stands
/// between the title above and the trips' cards below.
public struct EarthFrame: Hashable, Sendable {
    public var width: Double
    public var height: Double
    /// Where the title ends and where the buttons over the cards begin.
    public var top: Double
    public var bottom: Double

    public init(width: Double, height: Double, top: Double, bottom: Double) {
        self.width = width
        self.height = height
        self.top = top
        self.bottom = bottom
    }

    /// The whole earth, a little air round it.
    public var whole: Double { max(40, min((width - 22) / 2, (bottom - top) / 2 - 6)) }
    /// The nearest the earth opens: its edge is still in sight, like a horizon under the title.
    public var start: Double { max(whole, width * 1.15) }
    /// From here on the trips show their photos: before, they would cover the colour.
    public var photos: Double { width * 1.36 }
    /// One trip.
    public var near: Double { width * 1.72 }
    /// The nearest the image is sharp; closer than that Apple's map comes over it (`EarthLanding.swift`), where it may be shown.
    public var closest: Double { width * 2.75 }
    /// The two fingers may make the earth a little smaller than whole; it comes back.
    public var smallest: Double { whole * 0.94 }

    public var middleY: Double { top + (bottom - top) / 2 }

    /// How far the cards end above the screen's lower edge: as far as from its sides (`margin`) where the screen has round corners, so that
    /// theirs run parallel to them (A205); `safe` is the room of the home indicator there, which stays below them. On a screen with square
    /// corners a little (`least`), and over a tab bar that has not gone yet above it.
    public static func foot(safe: Double, margin: Double, least: Double) -> Double {
        guard safe > 0 else { return least }
        return safe > 2 * margin ? safe : margin
    }

    /// The room while a trip's card is unfolded (E30-133): it covers the lower half of the screen, the earth stands above it.
    public var unfolded: EarthFrame {
        var frame = self
        frame.bottom = min(bottom, height / 2)
        return frame
    }

    /// The camera for `middle` in the middle of what is free and `radius`: between the whole earth and the photos the earth sinks
    /// behind the cards, so its edge stands under the title. `heading` is up.
    public func view(of middle: GeoCoordinate, radius: Double, heading: Double = 0) -> EarthView {
        let sink = sink(radius)
        // The earth sinks by that much, the place stays where it was: the camera looks at a place farther up.
        let tilt = asin(min(0.9, max(0, sink / max(radius, 1)))) * 180 / .pi
        var view = EarthView(middle: middle, radius: radius, centre: .init(x: width / 2, y: middleY + sink), heading: heading,
                             flat: flat(radius, at: middle))
        // Turned, or close to the South Pole, down the screen is not south.
        if heading != 0 || middle.latitude - tilt < -89 { return view.lowered(by: tilt) }
        view.middle.latitude -= tilt
        return view
    }

    /// How far below the middle the earth stands.
    public func sink(_ radius: Double) -> Double {
        max(0, radius + top + 22 - middleY) * (1 - EarthView.smooth(start * 1.04, max(start * 1.05, near), radius))
    }

    // MARK: What it shows

    /// Where the camera looks (its `middle` before the sinking), how large the earth is and which direction is up: north, unless two
    /// fingers turned it.
    public struct Aim: Hashable, Sendable {
        public var middle: GeoCoordinate
        public var radius: Double
        public var heading: Double

        public init(middle: GeoCoordinate, radius: Double, heading: Double = 0) {
            self.middle = middle
            self.radius = radius
            self.heading = heading
        }
    }

    /// The first picture: over the place where most trips lie together, near enough that their colour is the picture.
    /// Without a trip the whole earth over Europe and Africa.
    public func opening(over trips: [GeoCoordinate]) -> Aim {
        let nobody = Aim(middle: GeoCoordinate(latitude: 40, longitude: 10), radius: whole)
        let vectors = trips.map(GlobeVector.init)
        var most: [Int] = []
        for from in vectors {
            let near = vectors.indices.filter { vectors[$0].angle(to: from) < Self.togetherRadians }
            if near.count > most.count { most = near }
        }
        guard let middle = EarthView.middle(of: most.map { trips[$0] }) else { return nobody }
        let farthest = most.map { vectors[$0].angle(to: GlobeVector(middle)) }.max() ?? 0
        let radius = min(start, max(whole, width * 0.92 / (2 * farthest + 0.1)))
        return Aim(middle: GeoCoordinate(latitude: min(62, max(-55, middle.latitude)), longitude: middle.longitude), radius: radius)
    }

    /// One trip: its photo stands in the middle, its place a little lower. `radius`: how near, else as its card shows it.
    public func trip(at place: GeoCoordinate, radius: Double? = nil) -> Aim {
        let radius = radius ?? near
        return Aim(middle: GeoCoordinate(latitude: min(80, max(-80, place.latitude + 26 / radius * 180 / .pi)), longitude: place.longitude), radius: radius)
    }

    /// The whole earth, over the middle of the countries.
    public func all(over places: [GeoCoordinate]) -> Aim {
        let middle = EarthView.middle(of: places) ?? GeoCoordinate(latitude: 30, longitude: 10)
        return Aim(middle: GeoCoordinate(latitude: min(38, max(-20, middle.latitude - 5)), longitude: middle.longitude), radius: whole)
    }

    /// Countries of the story, near enough to see each one fill: `halfWidths` are theirs (`EarthStory.halfWidth`).
    public func countries(_ places: [(place: GeoCoordinate, halfWidth: Double)]) -> Aim {
        guard let middle = EarthView.middle(of: places.map(\.place)) else { return all(over: places.map(\.place)) }
        let from = GlobeVector(middle)
        let wide = places.map { from.angle(to: GlobeVector($0.place)) + $0.halfWidth }.max() ?? 1
        return Aim(middle: GeoCoordinate(latitude: min(62, max(-50, middle.latitude)), longitude: middle.longitude),
                   radius: min(width * 1.9, max(whole, width * 0.2 / max(wide, 0.01))))
    }

    /// Trips closer than this (about 2,700 km) lie together: one opening picture shows them.
    static let togetherRadians = 0.42
}
