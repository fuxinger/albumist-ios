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
                // Of the days with photos, in the order of time: one without any between two far away says nothing of having been back.
                let away = days.map { GeoMath.distance(points[$0].point, place.center) > RegularPlaces.awayMeters }
                guard !zip(away, away.dropFirst()).contains(where: { $0 && $1 }) else { continue }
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

    /// `suggestions` with the album of each such place whole: a frequent place nobody named that gave way to it as the same photos (curation, rule 3)
    /// hands over the few it has more. They were taken there too, on visits that were no trips; nothing else would offer them.
    func wholeRegularPlaces(_ suggestions: Suggestions, of analysis: AnalysisSnapshot, overrides: OverrideSet) -> Suggestions {
        guard !analysis.regularVisits.isEmpty else { return suggestions }
        var result = suggestions, facts: [AssetID: AssetFacts] = [:]
        let albums = Set(result.standIns.lazy.filter { $0.isVisit(among: analysis.regularVisits) }.map(\.suggestion))
        for i in result.standIns.indices where result.standIns[i].reason == .samePhotos && albums.contains(result.standIns[i].suggestion) {
            guard let place = analysis.frequentPlaces.first(where: { $0.id == result.standIns[i].dropped }),
                  let album = result.open.firstIndex(where: { $0.id == result.standIns[i].suggestion }) else { continue }
            if facts.isEmpty { facts = Dictionary(analysis.facts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }) }
            let usable = place.assetIDs.filter { facts[$0] != nil && overrides.mayAdd($0, toSource: place.id) }
            let more = Set(usable).subtracting(result.open[album].assetIDs)
            guard !more.isEmpty else { continue }
            result.open[album] = takingOver(more, into: result.open[album], facts: facts)
            result.standIns[i].assetIDs.formUnion(more)
        }
        return result
    }
}

extension StandIn {
    /// Whether it stands for one of `visits` (`AnalysisSnapshot.regularVisits`).
    public func isVisit(among visits: [AlbumistID: [RegularPlace]]) -> Bool { reason == .routineVisit && dropped.map { visits[$0] != nil } ?? false }
}

extension Suggestions {
    /// The visits to a place the user is regularly at with a photo that no open suggestion has, for whatever reason: the album that would stand for
    /// them is not wanted („Nicht jetzt“, deleted in Photos, or what was said of its old name goes on), or it is held as it was chosen. Not for photos
    /// that a trip would not have either, nor for those the user took out of that album.
    public func regularVisitsNotOffered(of analysis: AnalysisSnapshot, overrides: OverrideSet) -> [AlbumistID] {
        guard !analysis.regularVisits.isEmpty else { return [] }
        let visits = standIns.filter { $0.isVisit(among: analysis.regularVisits) }
        guard !visits.isEmpty else { return [] }
        let offered = open.reduce(into: analysis.forwarded) { $0.formUnion($1.assetIDs) }
        let photos = Dictionary(analysis.trips.map { ($0.id, $0.albumAssetIDs) }, uniquingKeysWith: { first, _ in first })
        return visits.filter { visit in
            visit.dropped.flatMap { photos[$0] }?.contains { !offered.contains($0) && overrides.mayAdd($0, toSource: visit.suggestion) } ?? false
        }.compactMap(\.dropped)
    }

    /// The albums of `visits` the user themselves put aside: they stay known as such when the visits are trips again, so „Abgelehnte Vorschläge wieder
    /// zeigen“ finds them, and what was said of them goes on to no other suggestion.
    public func albumsPutAside(for visits: [AlbumistID], overrides: OverrideSet) -> [AlbumProposal] {
        let visits = Set(visits), albums = Set(standIns.lazy.filter { $0.dropped.map(visits.contains) ?? false }.map(\.suggestion))
        return dismissed.filter { albums.contains($0.id) && (overrides.isRejected($0.id) || overrides.mustNotRecreate($0.id)) }
    }

    /// `albums` are among those put aside, unless they are suggestions of their own.
    public mutating func putAside(_ albums: [AlbumProposal]) {
        guard !albums.isEmpty else { return }
        let there = Set((open + dismissed).map(\.id))
        dismissed += albums.filter { !there.contains($0.id) }
        withheld.removeAll { p in albums.contains { $0.id == p.id } }
    }
}

extension AnalysisSnapshot {
    /// These visits are trips, as without the place. false: there are none.
    public mutating func keepAsTrips(_ visits: [AlbumistID]) -> Bool {
        for visit in visits { regularVisits[visit] = nil }
        return !visits.isEmpty
    }
}
