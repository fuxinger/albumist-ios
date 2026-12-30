import Foundation

/// Visits to the places the user is regularly at (`RegularPlace`, A274): which trips are routine visits there, long ones too.
extension ProposalEngine {
    /// One day of a trip: where most of it was spent.
    struct DayPoint { var trip: Int; var day: Int; var short: Bool; var members: [AssetID]; var point: GeoCoordinate }

    /// The days of `points` spent at the very spot of a place their trip visited (`visits`, `AnalysisSnapshot.regularVisits`), with that place. Not
    /// those of someone who went on from there and stayed elsewhere: they were on a journey, however long they were there before.
    static func placesRegularlyVisited(_ points: [DayPoint], by trips: [Trip], among visits: [AlbumistID: [RegularPlace]]) -> [Int: RegularPlace] {
        guard !visits.isEmpty else { return [:] }
        var result: [Int: RegularPlace] = [:]
        for (trip, days) in Dictionary(grouping: points.indices, by: { points[$0].trip }) {
            for place in visits[trips[trip].id] ?? [] {
                let away = Set(days.lazy.filter { GeoMath.distance(points[$0].point, place.center) > RegularPlaces.awayMeters }.map { points[$0].day })
                guard !away.contains(where: { away.contains($0 + 1) }) else { continue }
                for day in days where GeoMath.distance(points[day].point, place.center) <= destinationRadius { result[day] = place }
            }
        }
        return result
    }

    /// The photos of `day`, and if it was spent at `place` those of its whole trip around it: out and about around a home nobody is on a trip, and
    /// around such a place neither.
    static func photos(on day: DayPoint, of trips: [Trip], around place: RegularPlace?, facts: [AssetID: AssetFacts]) -> [AssetID] {
        guard let place else { return day.members }
        return day.members + trips[day.trip].geotaggedAssetIDs.filter { id in
            facts[id]?.asset.usableLocation.map { GeoMath.distance($0, place.center) <= RegularPlaces.awayMeters } ?? false
        }
    }
}
