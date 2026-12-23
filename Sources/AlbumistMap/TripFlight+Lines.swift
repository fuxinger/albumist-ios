import Foundation
import AlbumistCore

extension TripFlight {
    /// How a leg's line grows during its flight: its end is the point the camera looks at, never ahead of it (Fuchs
    /// 2.12.2026: "Der Orange Strich sollte nie schneller als die Kamera sein"; in the fourth recording it ran on to the
    /// next stop from the top of each flight, ahead of the camera), so it reaches the next stop as the camera lands.
    static func legGrowth(_ flight: FilmFlight) -> LineGrowth {
        // About 120 a second, the last exactly at the landing, where the line ends at the stop.
        let count = max(Int((flight.duration * 120).rounded(.up)), 1)
        let step = max(flight.duration / Double(count), 1e-9)
        var tips: [Double] = []
        tips.reserveCapacity(count + 1)
        var tip = 0.0
        for index in 0..<count {
            tip = min(1, max(tip, flight.spot(at: flight.start + Double(index) * step).along))
            tips.append(tip)
        }
        tips.append(1)
        return .table(start: flight.start, step: step, tips: tips)
    }

    /// The way back home grows while the camera rises to the whole trip, never faster than it comes into view. When home
    /// is not in the last picture (`Finale.showsHome`), the way leaves the screen towards it: it grows to the edge, and
    /// the rest, out of view, is drawn at once (the camera rising shows more of it as it goes). `onGround`: the way
    /// starts at the last stop's height (the new film, E30-42); today's film reckons it at sea level, as on main.
    static func returnGrowth(_ flight: FilmFlight, leg: FilmRoute.Leg, lens: FilmLens, homeInView: Bool,
                             onGround: Bool = false) -> LineGrowth {
        let step = 1.0 / 120
        let count = Int((flight.duration / step).rounded(.up))
        let speed = 1 / max(flight.duration * 0.6, 0.5)
        // Home is in view at the end: the line is there 0.4 s before the camera stops, also when it had to wait.
        let finish = flight.end - 0.4
        let length = max(GeoMath.distance(leg.from, leg.to), 1)
        var tips: [Double] = []
        tips.reserveCapacity(count + 1)
        var tip = 0.0
        for index in 0...count {
            let t = flight.start + Double(index) * step
            if t >= flight.start + 0.3, tip < 1 {
                let camera = flight.camera(at: t)
                // Never faster over the screen than `lineViewsPerSecond`: low down, home is far away in views.
                let limit = lineViewsPerSecond * camera.distance * FilmLens.extentPerDistance * step / length
                let wanted = min(1, tip + min(limit, max(speed * step, (1 - tip) / max(finish - t, step) * step)))
                let shown = farthestShown(from: tip, to: wanted, leg: leg, camera: camera, lens: lens, margin: homeInView ? 0.04 : 0,
                                          heights: onGround ? (flight.fromHeight, 0) : (0, 0))
                tip = !homeInView && shown < wanted - 1e-9 ? 1 : max(tip, shown)
            }
            tips.append(tip)
        }
        return .table(start: flight.start, step: step, tips: tips)
    }

    /// The line's end moves at most this many screen heights a second.
    static let lineViewsPerSecond = 0.6

    /// The farthest share of the way between `from` and `to` whose point is on the screen, `margin` inside its edges
    /// (a negative margin: just beyond them). The line lies on Apple's ground, from `heights.from` at its start to
    /// `heights.to` at its end: at sea level the start of the way home from a stop 300 m high, 2 km from the camera
    /// (Fable's idea 2, 3.12.2026), lay 4 % of the screen off where the map draws it.
    static func farthestShown(from: Double, to: Double, leg: FilmRoute.Leg, camera: FilmCamera, lens: FilmLens,
                              margin: Double = 0.04, heights: (from: Double, to: Double) = (0, 0)) -> Double {
        func shows(_ along: Double) -> Bool {
            lens.shows(leg.point(along: along), height: heights.from + (heights.to - heights.from) * along, camera: camera, margin: margin)
        }
        if shows(to) { return to }
        var low = from, high = to
        for _ in 0..<12 {
            let middle = (low + high) / 2
            if shows(middle) { low = middle } else { high = middle }
        }
        return low
    }
}

extension TripFlight {
    /// The way from stop `stop` to the next in metres, as the words in its flight tell it (`FilmTexts.leg`, the new film's
    /// lines): along its road or the places its line runs through, straight without any (`FilmRoute.Leg.way`), so the
    /// lines of a film add up to the way its light runs and its closing titles count. Second check of #120 (12.12.2026):
    /// straight from stop to stop, a line through places said „38 km“ for 204 km of way, and the test trip's lines came
    /// to 135 of its 412 km.
    public func legMeters(from stop: Int) -> Double {
        guard stops.indices.contains(stop), stops.indices.contains(stop + 1) else { return 0 }
        // After the leg from home, when the film starts there (`FilmPlanner.routeLeg(from:)`).
        let leg = stop + (home == nil ? 0 : 1)
        guard route.legs.indices.contains(leg) else { return GeoMath.distance(stops[stop].coordinate, stops[stop + 1].coordinate) }
        return route.legs[leg].way
    }

    /// The trip's numbers for its closing titles: along roads its kilometres are those the words in its flights tell.
    public func counted(_ facts: FilmFacts) -> FilmFacts {
        guard facts.kilometers != nil, route.legs.contains(where: { $0.road != nil }) else { return facts }
        var facts = facts
        facts.kilometers = Int((stops.indices.dropLast().reduce(0) { $0 + legMeters(from: $1) } / 1_000).rounded())
        return facts
    }
}
