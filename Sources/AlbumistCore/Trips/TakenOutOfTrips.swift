import Foundation

/// A photo the user took out of a trip („Aus Vorschlag entfernen“) stays out of the trips until they put it back, also when the
/// trips are others by then (Z594): a trip split in the workshop, two merged, either taken back, or found anew with other photos.
/// Stored with the trip it was taken out of (`UserOverride.Scope.assetInSource`), it held for that trip's ID alone: the photos came
/// back into the trip, its album's suggestion, the count, the map and the film, without a word.
///
/// Said of the trip a photo is in now, and kept for those it was in before: what the user takes back is taken back of all of them
/// (`puttingBack`), so an entry for an earlier trip never holds against them.
public enum TakenOutOfTrips {
    /// The entries to add, so that each photo taken out of a trip is out of the one it is in now.
    /// - Parameters:
    ///   - trips: as they are found now.
    ///   - known: the IDs of the trips before (`TripIdentity`). An entry for another suggestion, a town or a theme, says nothing of
    ///     a trip.
    public static func goingOn(_ overrides: [UserOverride], trips: [Trip], known: Set<AlbumistID>) -> [UserOverride] {
        let tripIDs = known.union(trips.map(\.id))
        var takenOut: [AssetID: UserOverride] = [:], ofTrip: [AlbumistID: Set<AssetID>] = [:]
        for override in overrides where override.decision == .neverAdd {
            guard case .assetInSource(let photo, let source) = override.scope, tripIDs.contains(source) else { continue }
            if takenOut[photo] == nil { takenOut[photo] = override }
            ofTrip[source, default: []].insert(photo)
        }
        guard !takenOut.isEmpty else { return [] }
        let photosOut = trips.map { trip in trip.allAssetIDs.filter { takenOut[$0] != nil } }
        // Still in the trip it was taken out of: a photo without a place between two trips is offered in both, and stays in the other.
        let still = zip(trips, photosOut).reduce(into: Set<AssetID>()) { result, now in
            result.formUnion(now.1.filter { ofTrip[now.0.id]?.contains($0) == true })
        }
        return zip(trips, photosOut).flatMap { trip, photos in
            photos.filter { !still.contains($0) }.compactMap { photo in
                takenOut[photo].map {
                    UserOverride(scope: .assetInSource(photo, trip.id), decision: .neverAdd, ruleID: $0.ruleID, createdAt: $0.createdAt)
                }
            }
        }
    }

    /// What holds against a plan made before the trips became others (cut off before its album was made, or refused by Photos): a photo
    /// that is no longer in the plan's trip, but in another one the user took it out of, is not to come into the old one's album either.
    /// One still in the plan's trip follows what is said of that trip alone: a photo without a place is offered in two.
    /// - Returns: entries for `ChangePlan.respecting` alone, not to be stored.
    public static func heldAgainst(_ plan: ChangePlan, _ overrides: [UserOverride], trips: [Trip], known: Set<AlbumistID>) -> [UserOverride] {
        let tripIDs = known.union(trips.map(\.id)), planned = Set(plan.steps.compactMap(\.sourceID)).intersection(tripIDs)
        guard !planned.isEmpty else { return [] }
        let now = trips.filter { planned.contains($0.id) }.reduce(into: [AlbumistID: Set<AssetID>]()) { $0[$1.id, default: []].formUnion($1.allAssetIDs) }
        return overrides.flatMap { override -> [UserOverride] in
            guard override.decision == .neverAdd, case .assetInSource(let photo, let source) = override.scope, tripIDs.contains(source) else { return [] }
            return planned.filter { $0 != source && now[$0]?.contains(photo) != true }
                .map { UserOverride(scope: .assetInSource(photo, $0), decision: .neverAdd) }
        }
    }

    /// The entries to remove when the user puts `photos` back into a trip: what is said of them in any trip, or they would be out
    /// again after the next split or merge. Not where a photo without a place is offered in another trip as well, and out of that one.
    /// - Parameter trip: the ID of the trip, and those it had since it was shown.
    public static func puttingBack(_ photos: Set<AssetID>, into trip: Set<AlbumistID>, _ overrides: [UserOverride], trips: [Trip],
                                   known: Set<AlbumistID>) -> [AlbumistID] {
        let tripIDs = known.union(trips.map(\.id)).union(trip)
        var isIn: [AssetID: Set<AlbumistID>] = [:]
        for now in trips { for photo in now.allAssetIDs where photos.contains(photo) { isIn[photo, default: []].insert(now.id) } }
        return overrides.compactMap { override in
            guard override.decision == .neverAdd, case .assetInSource(let photo, let source) = override.scope,
                  photos.contains(photo), tripIDs.contains(source) else { return nil }
            let now = isIn[photo] ?? []
            let ofAnother = !now.isDisjoint(with: trip) && now.contains(source) && !trip.contains(source)
            return ofAnother ? nil : override.id
        }
    }
}
