import Foundation
import AlbumistCore
import AlbumistMap

/// The rule of the photos the user takes out of a trip (Z594): out of its page, its album's suggestion, the count of trips, the map
/// and the film until they put them back, whatever they do to the trips meanwhile; and no other photo goes with them.
///
/// Here and not with the tests, so that a check on the iPhone's own library can say it by the same rule (E30-164). Reads what the
/// app shows (`DerivedLibrary`, the stored suggestions) and changes nothing.
public enum TakenOutCheck {
    public enum Place: String, Sendable, CaseIterable { case page, album, map, count }

    /// A place in the app that shows a trip otherwise than the user left it. Counts only: no name, place or date.
    public struct Difference: Hashable, Sendable, CustomStringConvertible {
        public var place: Place
        public var trip: AlbumistID
        /// Photos taken out that it shows, and photos it lacks though nobody took them out.
        public var back = 0, missing = 0
        public var description: String { "\(place.rawValue) of \(trip.rawValue): \(back) back, \(missing) missing" }
    }

    /// What the app reads besides what it shows.
    public struct Surroundings: Sendable {
        /// The albums in Photos.
        public var albums: CollectionInventory
        /// Where home is. A trip whose last photos are next to it (at its airport) is none to count; nil: none known, every photo is away.
        public var home: GeoCoordinate?
        public var calendar: Calendar

        public init(albums: CollectionInventory, home: GeoCoordinate?, calendar: Calendar) {
            (self.albums, self.home, self.calendar) = (albums, home, calendar)
        }
    }

    /// `out`: the photos the user took out of a trip and did not put back, as they said it, not as it is stored.
    public static func differences(out: Set<AssetID>, in derived: DerivedLibrary, _ snapshot: ProposalSnapshot,
                                   with surroundings: Surroundings) -> [Difference] {
        let input = MapInput(facts: derived.facts, trips: derived.trips, calendar: surroundings.calendar, takenOut: derived.removed)
        // What the map and the film draw of each trip.
        let drawn = MapSummary.factsByTrip(MapSummary.uniqueFacts(input.facts), takenOut: input.takenOut)
        var differences: [Difference] = []
        func compare(_ place: Place, _ trip: AlbumistID, _ shown: Set<AssetID>, of photos: Set<AssetID>) {
            let difference = Difference(place: place, trip: trip, back: shown.intersection(out).count,
                                        missing: photos.subtracting(out).subtracting(shown).count)
            if difference.back + difference.missing > 0 { differences.append(difference) }
        }
        for trip in snapshot.proposals + snapshot.dismissed + snapshot.withheld where trip.kind == .trip {
            compare(.page, trip.id, trip.assetIDs.subtracting(derived.removed[trip.id] ?? []), of: trip.assetIDs)
            // „Nicht jetzt“, or its album deleted in Photos, makes no album until the user takes that back: then it is this one. An ignored
            // photo is in none.
            let isWanted = !derived.overrides.isRejected(trip.id) && !derived.overrides.mustNotRecreate(trip.id)
            let decided = isWanted ? derived.overrides
                : OverrideSet((derived.removed[trip.id] ?? []).map { UserOverride(scope: .assetInSource($0, trip.id), decision: .neverAdd) })
            let new = ConfirmedProposal(proposal: trip, decision: .createNew(title: nil, folderPath: nil))
            let plan = OrganizationPlanner().makePlan(from: [new], inventory: surroundings.albums, overrides: decided)
            compare(.album, trip.id, added(by: plan), of: trip.assetIDs.filter { !derived.overrides.isIgnored($0) && !derived.overrides.isExcluded($0) })
        }
        // Judged from all photos of the library, as the count does: a photo's neighbours tell whether it was taken in flight.
        lazy var flights = AirborneFilter.judge(MapSummary.uniqueFacts(input.facts).map(\.asset))
        // A trip the app shows as none, only as visits to a place, is not counted.
        let suggested = MapInput.countedTrips(shown: snapshot.proposals, dismissed: snapshot.dismissed)
        for trip in derived.trips {
            let photos = Set(trip.geotaggedAssetIDs), all = Set(trip.albumAssetIDs)
            compare(.map, trip.id, Set((drawn[trip.id] ?? []).map(\.id)).intersection(photos), of: photos)
            guard suggested.contains(trip.id) else { continue }
            let trips = derived.travelCount.trips.filter { $0.id == trip.id }, counted = trips.first?.photoCount ?? 0, left = all.subtracting(out).count
            // Nor is one with nothing left from the ground away from home, but photos from the plane (E30-106: they are no visit).
            lazy var isAway = (drawn[trip.id] ?? []).contains { photo in
                guard let place = photo.asset.usableLocation, photo.asset.creationDate != nil, !photo.asset.isScreenshotLike, !photo.atHome,
                      flights.isOnTheGround(photo.id) else { return false }
                return surroundings.home.map { GeoMath.distance($0, place) > MapHome.maximumRoundingMeters } ?? true
            }
            if counted != left, !trips.isEmpty || isAway {
                differences.append(Difference(place: .count, trip: trip.id, back: max(0, counted - left), missing: max(0, left - counted)))
            }
        }
        return differences
    }

    /// The photos `plan` puts into albums.
    public static func added(by plan: ChangePlan) -> Set<AssetID> {
        plan.steps.reduce(into: []) { result, step in
            if case .addAssets(_, let photos) = step.operation { result.formUnion(photos) }
        }
    }
}
