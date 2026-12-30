import Foundation

/// The visits to a place Albumist found the user to be regularly at (`RegularPlace`, A274) that lie outside its times.
///
/// Short visits that are a habit get no albums of their own: their photos are in the album of the place (E30-50, `regularDestinations`). Those
/// in the place's times are no trips any more, and without them the few beside them were no habit: they came up as new trips.
/// So they are counted together, and the one album of the place takes them.
extension ProposalEngine {
    /// The suggestions of the trips, those of the places the user is often at, and which album stands for which routine visit.
    struct TripSuggestions { var trips: [AlbumProposal] = [], places: [AlbumProposal] = [], visits: [StandIn] = [] }

    /// A place the user is often at gets one album instead of its trips, so it comes with either area (Trips/RecurringPlaces.swift).
    func tripSuggestions(_ analysis: AnalysisSnapshot, facts: [AssetFacts], profile: LibraryProfile, home: HomeContext,
                         overrides: OverrideSet) -> TripSuggestions {
        let hasTrips = settings.enabledAreas.contains(.trips)
        guard hasTrips || settings.enabledAreas.contains(.frequentPlaces) else { return TripSuggestions() }
        var all = TripSuggestions(places: recurringPlaceProposals(analysis.recurringPlaces, facts: facts))
        guard hasTrips else { return all }
        let leftOut = LeftOut(forwarded: analysis.forwarded, overrides: overrides)
        if settings.trips.placeCollectionForRepeatedTrips, analysis.recurringPlaces.contains(where: { $0.keptTrips != nil }) {
            (all.places, all.visits) = visitsJoiningTheirPlace(analysis, albums: all.places, facts: facts, leftOut: leftOut)
        }
        let joined = Set(all.visits.compactMap(\.dropped)), others = joined.isEmpty ? analysis.trips : analysis.trips.filter { !joined.contains($0.id) }
        all.trips = tripProposals(others, facts: facts, profile: profile, home: home, leftOut: leftOut, airportStays: analysis.airportStays,
                                  routineVisits: &all.visits)
        return all
    }

    /// - Parameter albums: the suggestions of the places.
    /// - Returns: the albums with those visits, and which album stands for which visit. A trip that is the user's (chosen or with its album) stays
    ///   one, like those of `RegularPlace.trips`; one mostly at an airport is no visit.
    private func visitsJoiningTheirPlace(_ analysis: AnalysisSnapshot, albums: [AlbumProposal], facts: [AssetFacts],
                                         leftOut: LeftOut) -> (albums: [AlbumProposal], visits: [StandIn]) {
        var albums = albums, standIns: [StandIn] = [], joined = analysis.applied.union(analysis.chosen)
        let trips = analysis.trips.filter { $0.kind.isShort && analysis.airportStays[$0.id]?.isMostOfTheTrip != true }
        let byID = Dictionary(facts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // As in `tripProposals`.
        var awayFromAirports = byID
        for id in analysis.airportStays.values.flatMap(\.photos) { awayFromAirports[id] = nil }
        for place in analysis.recurringPlaces {
            guard let kept = place.keptTrips, let index = albums.firstIndex(where: { $0.id == RecurringPlaces.proposalID(for: place.id) }) else { continue }
            let beside = trips.filter { trip in
                !joined.contains(trip.id) && !kept.contains(where: trip.span.intersects) && trip.geotaggedAssetIDs.contains { id in
                    byID[id]?.asset.usableLocation.map { GeoMath.distance($0, place.center) <= settings.trips.advanced.homeRadiusMeters } ?? false
                }
            }
            var photos = Set<AssetID>(), maybe = Set<AssetID>()
            for trip in routineVisits(among: beside, at: place, facts: awayFromAirports) {
                let visit = Set(trip.geotaggedAssetIDs.filter { byID[$0] != nil && !leftOut.byTheUser($0) })
                guard !visit.isEmpty else { continue }
                joined.insert(trip.id)
                photos.formUnion(visit)
                maybe.formUnion(trip.inferredAssetIDs)
                standIns.append(StandIn(area: .trips, suggestion: albums[index].id, dropped: trip.id, assetIDs: visit, reason: .routineVisit))
            }
            guard !photos.isEmpty else { continue }
            let album = takingOver(photos, into: albums[index], facts: byID)
            let own = leftOut.split(maybe, beside: album.assetIDs.sorted(), in: album.id, facts: byID)
            albums[index] = album.offering(own.offered, unoffered: own.unoffered)
        }
        return (albums, standIns)
    }

    /// Those of `trips` that are routine visits (`regularDestinations`) among all the visits to `place`, counted as if it had not been found, to
    /// a destination they share with visits in its times. A weekend in the next town 11 km away is none of them.
    private func routineVisits(among trips: [Trip], at place: RecurringPlace, facts: [AssetID: AssetFacts]) -> [Trip] {
        guard !trips.isEmpty, let all = place.visits else { return [] }
        let photos = Set(place.assetIDs), inItsTimes = Set(all.filter { !photos.isDisjoint(with: $0.geotaggedAssetIDs) }.map(\.id))
        var regular = regularDestinations(all, facts: facts)
        regular.destinations.removeAll { inItsTimes.isDisjoint(with: $0.trips) }
        regular.outings = []
        regular.markOutings(facts: facts)
        let routine = Set(all.filter { regular.outings.contains($0.id) }.flatMap(\.geotaggedAssetIDs))
        return trips.filter { !routine.isDisjoint(with: $0.geotaggedAssetIDs) }
    }
}
