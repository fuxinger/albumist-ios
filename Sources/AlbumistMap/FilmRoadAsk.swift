import Foundation
import AlbumistCore

/// A way by car the film asks Apple's map for (the app, `FilmRoads`): from one place of the trip to the next, or, where photos of the
/// way tell where the trip went, from one of them to the next. Only the two points go to Apple, never a photo; each is a place where a
/// photo was taken, and none is near a home (docs/PRIVACY.md).
public struct FilmRoadAsk: Hashable, Sendable {
    /// The leg by the stop it leaves.
    public let leg: Int
    public let from: GeoCoordinate
    public let to: GeoCoordinate

    /// At most so many questions for a film, all asked at once (Apple's map answers about 50 a minute).
    static let most = 24
    /// A leg asks through at most so many of the places it passes, none of them nearer than this to the one before (metres).
    static let mostThrough = 3
    static let nearestThrough = 5_000.0
    /// Farther than this from stop to stop nobody drove at one go: the line runs straight, as where the film jumps.
    static let farthest = 600_000.0
    /// Nothing this near a home, which is only known rounded, goes to Apple (metres): so nothing nearer to the real one than
    /// `MapHome.maximumRoundingMeters`, as the map draws no photo there (`DrawnPhotos`).
    static let nearHome = 2 * MapHome.maximumRoundingMeters
    /// Two points of two roads this near are the same one: where a way leads to a photo and back it only passes by (metres).
    static let same = 25.0

    /// What to ask for a trip with these `landings`, from where the line leaves one stop to where it ends at the next; `seen`: where
    /// photos were taken on the way of each leg (`FilmJourney.seenOnTheWay`), never the points of the smooth line drawn through them,
    /// which are no place of the trip (Z470); `homes`: the one of the trip's time and today's, both rounded (`MapSummary.homes(of:)`).
    /// A leg that begins or ends near one of them is not asked for and runs straight, one that passes it is asked for without what it
    /// saw there. Where one of the homes is not known (nil) nothing is asked: the trip could pass it (Z469).
    public static func all(_ landings: FilmLandings, seen: [[GeoCoordinate]] = [], homes: [GeoCoordinate]?) -> [FilmRoadAsk] {
        guard let homes else { return [] }
        let places = landings.stops.map(\.coordinate), jumps = TripFlight.jumpingLegs(landings.stops)
        func isHome(_ place: GeoCoordinate) -> Bool { homes.contains { GeoMath.distance(place, $0) <= nearHome } }
        let legs = places.indices.dropLast().filter { index in
            let straight = GeoMath.distance(places[index], places[index + 1])
            return !jumps.contains(index) && (FilmRoad.shortest...farthest).contains(straight) && !isHome(places[index]) && !isHome(places[index + 1])
        }
        func asks(through: Bool) -> [FilmRoadAsk] {
            legs.flatMap { index -> [FilmRoadAsk] in
                let away = through && seen.indices.contains(index) ? seen[index].filter { !isHome($0) } : []
                let passed = Self.through(away, from: places[index], to: places[index + 1])
                let corners = [places[index]] + passed + [places[index + 1]]
                return zip(corners, corners.dropFirst()).map { FilmRoadAsk(leg: index, from: $0, to: $1) }
            }
        }
        let exact = asks(through: true)
        return exact.count <= most ? exact : Array(asks(through: false).prefix(most))
    }

    /// Those of a leg's places it asks through, spread over the way.
    private static func through(_ seen: [GeoCoordinate], from: GeoCoordinate, to: GeoCoordinate) -> [GeoCoordinate] {
        var kept: [GeoCoordinate] = []
        for place in seen where GeoMath.distance(kept.last ?? from, place) >= nearestThrough && GeoMath.distance(place, to) >= nearestThrough {
            kept.append(place)
        }
        guard kept.count > mostThrough else { return kept }
        return (1...mostThrough).map { kept[$0 * (kept.count + 1) / (mostThrough + 1) - 1] }
    }

    /// The road of each leg from the `answers` to `asks`, for `TripFlight`: empty where Apple's map had none for a part of it.
    public static func roads(_ answers: [FilmRoadAsk: [GeoCoordinate]], to asks: [FilmRoadAsk]) -> [[GeoCoordinate]] {
        var roads: [[GeoCoordinate]] = Array(repeating: [], count: (asks.map(\.leg).max() ?? -1) + 1)
        for (leg, parts) in Dictionary(grouping: asks, by: \.leg) {
            // Grouped they keep their order.
            let found = parts.compactMap { ask in answers[ask].flatMap { FilmRoad($0, from: ask.from, to: ask.to) == nil ? nil : $0 } }
            if found.count == parts.count { roads[leg] = joined(found) }
        }
        return roads
    }

    /// One way out of several, each beginning where the one before ends: without the way to a photo beside the road and back.
    static func joined(_ parts: [[GeoCoordinate]]) -> [GeoCoordinate] {
        var way = parts.first ?? []
        for part in parts.dropFirst() {
            var next = part[...]
            while way.count > 1, let after = next.dropFirst().first, GeoMath.distance(way[way.count - 2], after) < same {
                way.removeLast()
                next.removeFirst()
            }
            if let last = way.last, let first = next.first, GeoMath.distance(last, first) < same { next.removeFirst() }
            way += next
        }
        return way
    }
}
