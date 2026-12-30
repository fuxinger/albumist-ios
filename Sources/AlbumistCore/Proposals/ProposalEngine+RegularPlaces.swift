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
        var albums = albums, visits: [StandIn] = [], joined = analysis.applied.union(analysis.chosen)
        let trips = analysis.trips.filter { Self.shortKinds.contains($0.kind) && analysis.airportStays[$0.id]?.isMostOfTheTrip != true }
        let byID = Dictionary(facts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        func day(_ id: AssetID) -> Int? { byID[id]?.wallClock(or: calendar.timeZone).map(LocalTime.day) }
        for place in analysis.recurringPlaces {
            guard let kept = place.keptTrips, let index = albums.firstIndex(where: { $0.id == RecurringPlaces.proposalID(for: place.id) }) else { continue }
            let beside = trips.indices.filter { index in
                let trip = trips[index]
                return !joined.contains(trip.id) && !kept.contains(where: trip.span.intersects) && isMostly(trip, at: place.center, facts: byID)
            }
            let first = beside.map { (trip: $0, day: trips[$0].geotaggedAssetIDs.compactMap(day).min() ?? 0) }
            // Those in its times count with them, under numbers no trip has.
            let habit = Self.habitualVisits(first + Self.shortVisits(on: place.assetIDs.compactMap(day)).enumerated().map { (-1 - $0.offset, $0.element) })
            var photos = Set<AssetID>(), maybe = Set<AssetID>()
            for trip in beside.filter(habit.contains).map({ trips[$0] }) {
                let visit = Set(trip.geotaggedAssetIDs.filter { byID[$0] != nil && !leftOut.byTheUser($0) })
                guard !visit.isEmpty else { continue }
                joined.insert(trip.id)
                photos.formUnion(visit)
                maybe.formUnion(trip.inferredAssetIDs)
                visits.append(StandIn(area: .trips, suggestion: albums[index].id, dropped: trip.id, assetIDs: visit, reason: .routineVisit))
            }
            guard !photos.isEmpty else { continue }
            let album = takingOver(photos, into: albums[index], facts: byID)
            let own = leftOut.split(maybe, beside: album.assetIDs.sorted(), in: album.id, facts: byID)
            albums[index] = album.offering(own.offered, unoffered: own.unoffered)
        }
        return (albums, visits)
    }

    /// One to three days.
    static let shortKinds: Set<TripKind> = [.dayTrip, .weekendTrip, .shortTrip]

    /// Whether most of its photos (`routineShare`) are of the place.
    private func isMostly(_ trip: Trip, at center: GeoCoordinate, facts: [AssetID: AssetFacts]) -> Bool {
        let located = trip.geotaggedAssetIDs.compactMap { facts[$0]?.asset.usableLocation }
        let there = located.count { GeoMath.distance($0, center) <= RegularPlaces.placeMeters }
        return there > 0 && Double(there) >= Double(located.count) * Self.routineShare
    }

    /// The first days of the visits of one to three days with photos on `days`; three days without one are between two visits.
    private static func shortVisits(on days: [Int]) -> [Int] {
        var visits: [ClosedRange<Int>] = []
        for day in Set(days).sorted() {
            if let last = visits.last, day - last.upperBound <= 3 { visits[visits.count - 1] = last.lowerBound...day } else { visits.append(day...day) }
        }
        return visits.filter { $0.count <= 3 }.map(\.lowerBound)
    }
}
