import Foundation
import AlbumistCore

extension TripFlight {
    /// How a leg's line grows during its flight: its end is the point the camera looks at, and near the top, where the
    /// next stop is in view, it runs on to it. Never out of view (Fuchs 2.12.2026).
    static func legGrowth(_ flight: FilmFlight, leg: FilmRoute.Leg, lens: FilmLens) -> LineGrowth {
        let step = 1.0 / 120
        let count = Int((flight.duration / step).rounded(.up))
        let apexTime = flight.path.apexShare.map { flight.start + flight.pace.time(atShare: $0) * flight.duration }
        var tips: [Double] = []
        tips.reserveCapacity(count + 1)
        var tip = 0.0
        for index in 0...count {
            let t = flight.start + Double(index) * step
            let spot = flight.spot(at: t)
            var wanted = spot.along
            if let apexTime {
                let completion = FlightPace.smootherstep((t - apexTime + 0.3) / 1.5)
                wanted = spot.along + (1 - spot.along) * completion
            }
            if wanted > spot.along + 1e-6 {
                wanted = farthestShown(from: spot.along, to: wanted, leg: leg, camera: flight.camera(for: spot, at: t), lens: lens)
            }
            tip = min(1, max(tip, wanted))
            tips.append(tip)
        }
        return .table(start: flight.start, step: step, tips: tips)
    }

    /// The way back home grows while the camera rises to the whole trip, never faster than it comes into view. When home
    /// is not in the last picture (`Finale.showsHome`), the way leaves the screen towards it: it grows to the edge, and
    /// the rest, out of view, is drawn at once (the camera rising shows more of it as it goes).
    static func returnGrowth(_ flight: FilmFlight, leg: FilmRoute.Leg, lens: FilmLens, homeInView: Bool) -> LineGrowth {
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
                let shown = farthestShown(from: tip, to: wanted, leg: leg, camera: camera, lens: lens, margin: homeInView ? 0.04 : 0)
                tip = !homeInView && shown < wanted - 1e-9 ? 1 : max(tip, shown)
            }
            tips.append(tip)
        }
        return .table(start: flight.start, step: step, tips: tips)
    }

    /// The line's end moves at most this many screen heights a second.
    static let lineViewsPerSecond = 0.6

    /// The farthest share of the way between `from` and `to` whose point is on the screen, `margin` inside its edges
    /// (a negative margin: just beyond them).
    static func farthestShown(from: Double, to: Double, leg: FilmRoute.Leg, camera: FilmCamera, lens: FilmLens,
                              margin: Double = 0.04) -> Double {
        if lens.shows(leg.point(along: to), camera: camera, margin: margin) { return to }
        var low = from, high = to
        for _ in 0..<12 {
            let middle = (low + high) / 2
            if lens.shows(leg.point(along: middle), camera: camera, margin: margin) { low = middle } else { high = middle }
        }
        return low
    }
}
