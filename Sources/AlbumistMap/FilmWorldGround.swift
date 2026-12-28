import Foundation
import AlbumistCore

/// A ground the film draws itself instead of Apple's map, as far as its clock minds it (`FilmPlayback.frame`).
public enum FilmOwnGround: Sendable {
    /// It still loads: the film waits for it (`longestLoad`).
    case awaited
    case shows

    /// At most so long, from the film's first frame (seconds): longer than for Apple's map (`FilmTimeline.longestLoad`), which plays the film
    /// where the ground does not come. On an iPhone 18 Pro the page was there after 7.5 s; it takes longer where the iPhone is warm or
    /// WebKit starts for the first time, and who asks for the film's own ground wants to see it.
    static let longestLoad = 40.0
}

/// How high a ground lies that the film draws itself in place of Apple's map (A244, Fuchs 28.12.2026, E30-186: „Ich kann den Film auch
/// auf alte Weise abspielen“; only in his own builds): at every stop, where the film lands there, at home and along each leg. Asked once
/// before the film starts; without it the light line and the markers slip on every slope, for they are put where the ground shows.
public struct FilmWorldGround: Hashable, Sendable {
    /// A leg has a height about every so many metres of its way, and never more than so many.
    public static let step = 5.0
    public static let mostSamples = 2_048
    static let fewestSamples = 8

    private let stops: [Double]
    private let landings: [Double]
    private let home: Double?
    /// Per leg, evenly along its way from its beginning to its end.
    private let legs: [[Double]]

    /// The places whose heights the ground is asked for, in the order `init` takes them back.
    public static func places(_ flight: TripFlight) -> [GeoCoordinate] {
        flight.stops.map(\.coordinate) + flight.stops.indices.map { flight.landing(at: $0) } + [flight.home].compactMap { $0 }
            + flight.route.legs.flatMap { leg in
                let count = samples(leg)
                return (0...count).map { leg.point(along: Double($0) / Double(count)) }
            }
    }

    /// `heights`: metres above the sea at `places(flight)`; nil where one is missing or is no height.
    public init?(_ flight: TripFlight, heights: [Double]) {
        let counts = flight.route.legs.map { Self.samples($0) + 1 }, count = flight.stops.count, homes = flight.home == nil ? 0 : 1
        guard heights.count == 2 * count + homes + counts.reduce(0, +), heights.allSatisfy({ $0.isFinite && abs($0) < 10_000 }) else { return nil }
        var rest = heights[...]
        func take(_ number: Int) -> [Double] {
            defer { rest = rest.dropFirst(number) }
            return Array(rest.prefix(number))
        }
        stops = take(count)
        landings = take(count)
        home = take(homes).first
        legs = counts.map(take)
    }

    /// `place` as `FilmLens` has to be given it: the film reckons on a sphere, the ground's maps on the earth as it is, whose degrees are up
    /// to 0.6 % longer or shorter. Measured on Bora Bora: up to 4 points at the edge of the screen, none in its middle.
    static func onSphere(_ place: GeoCoordinate, around centre: GeoCoordinate) -> GeoCoordinate {
        let major = 6_378_137.0, flat = 1 / 298.257223563, e = flat * (2 - flat), radius = GeoMath.earthRadiusMeters
        func bend(_ degrees: Double) -> Double { 1 - e * pow(sin(degrees * .pi / 180), 2) }
        let north = major * (1 - e) / pow(bend((place.latitude + centre.latitude) / 2), 1.5), east = major / bend(place.latitude).squareRoot()
        let latitude = centre.latitude + (place.latitude - centre.latitude) * north / radius
        let wide = east * cos(place.latitude * .pi / 180) / max(radius * cos(latitude * .pi / 180), 1)
        let turn = (place.longitude - centre.longitude).remainder(dividingBy: 360)
        return GeoCoordinate(latitude: latitude, longitude: centre.longitude + turn * wide)
    }

    /// At stop `index`, at home without one.
    public func height(stop index: Int?) -> Double? {
        guard let index else { return home }
        return stops.indices.contains(index) ? stops[index] : nil
    }

    /// Where the film lands at stop `index` (`TripFlight.landing(at:)`).
    public func height(landing index: Int) -> Double? { landings.indices.contains(index) ? landings[index] : nil }

    /// At the share `along` (0 ... 1) of the way of leg `index`.
    public func height(leg index: Int, along: Double) -> Double? {
        guard legs.indices.contains(index), along.isFinite else { return nil }
        let heights = legs[index], at = min(max(along, 0), 1) * Double(heights.count - 1)
        let low = min(Int(at), heights.count - 2)
        return heights[low] + (heights[low + 1] - heights[low]) * (at - Double(low))
    }

    /// The same where the line runs through the middle of the way up to `soft` (a share of it) before and after `along`
    /// (`FilmRoute.Leg.shown(along:scale:)`): the middle of the heights there, the nearer ones counting more.
    public func height(leg index: Int, along: Double, soft: Double) -> Double? {
        // As far as `FilmRoad.line(_:soft:)` goes, less towards the way's ends.
        let near = soft > 0 ? min(max(min(along, 1 - along), 0) / (2 * soft), 1) : 0, reach = soft * near * (2 - near)
        guard reach > 0, let middle = height(leg: index, along: along) else { return height(leg: index, along: along) }
        var sum = middle, weights = 1.0
        for step in 1..<Self.softSteps {
            let away = Double(step) / Double(Self.softSteps), weight = 1 - away
            guard let before = height(leg: index, along: along - away * reach), let after = height(leg: index, along: along + away * reach) else { continue }
            sum += (before + after) * weight
            weights += 2 * weight
        }
        return sum / weights
    }

    private static let softSteps = 6

    /// The shares of the way of leg `index` between `start` and `end` at which its line is drawn: the heights in between, so it goes up and
    /// down with them, but never closer together than `spacing` metres.
    public func shares(leg index: Int, of way: Double, from start: Double, to end: Double, spacing: Double) -> [Double] {
        guard legs.indices.contains(index), end > start else { return [start, max(start, end)] }
        let all = legs[index].count - 1, each = max(way, 1) / Double(all)
        // Halved again and again: a point once drawn stays one as the camera comes closer.
        var skip = 1
        while skip < all, Double(skip) * each < spacing { skip *= 2 }
        let first = Int((start * Double(all) / Double(skip)).rounded(.down)) + 1, last = Int((end * Double(all) / Double(skip)).rounded(.up))
        return [start] + (first..<max(last, first)).map { Double($0 * skip) / Double(all) }.filter { $0 > start && $0 < end } + [end]
    }

    private static func samples(_ leg: FilmRoute.Leg) -> Int {
        let wanted = Int((leg.way / step).rounded(.up))
        // A power of two, so `shares` can halve them.
        var count = fewestSamples
        while count < min(wanted, mostSamples) { count *= 2 }
        return count
    }
}
