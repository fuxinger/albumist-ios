import Foundation

/// The regular destinations whose albums stand for the routine visits there, and what those albums hold.
///
/// Three short trips to one place within a year get no albums of their own: „ihre Fotos kommen ins Ortsalbum“ (Fuchs
/// 14.12.2026, E30-50), and that is every photo of the visits, also one taken in the next town or on the way (BEFUNDE Z330:
/// 12 of 60 photos of three weekends in Mailand, taken in Sesto San Giovanni, were in no suggestion; the album took
/// only what lies within `ProposalEngine.destinationRadius` of the days there). Where that next town has an album of its
/// own, the photo is in it too, as a photo of any trip is in the trip's album and in its town's.
struct RoutinePlaces {
    struct Place {
        var destination: ProposalEngine.RegularDestinations.Destination
        var name: String
        var key: PlaceKey?
        /// What its album holds: every photo taken there, and the rest of the visits it stands for.
        var members: [AssetID] = []
    }

    let regular: ProposalEngine.RegularDestinations
    /// The destinations with a name. Without one there is no album (E30-69).
    var named: [Place] = []
    /// Trips with days at a destination without a name.
    var nameless: Set<AlbumistID> = []
    /// The routine visits the albums of `named` stand for; every other trip keeps its own album.
    private(set) var held: Set<AlbumistID> = []

    init(_ regular: ProposalEngine.RegularDestinations) { self.regular = regular }

    /// Gives each visit's remaining photos to the album of its destination, the nearest when it has several, and leaves
    /// out the destinations whose album would still hold too few (`enough`): their visits are trips again, unless another
    /// destination's album stands for them, which then takes their photos too.
    /// - Parameter skipping: the photos the user excluded or ignored; like those taken at the place, they stay out.
    mutating func giveVisitsWhole(facts: [AssetID: AssetFacts], skipping: (AssetID) -> Bool, enough: ([AssetID]) -> Bool) {
        while true {
            let placesOf = placesOfTrips()
            held = heldVisits(placesOf)
            let there = named.map { Set($0.destination.members) }
            for i in named.indices { named[i].members = named[i].destination.members }
            for trip in regular.trips where held.contains(trip.id) {
                let own = placesOf[trip.id] ?? []
                for id in regular.photos(of: trip) where !skipping(id) && !own.contains(where: { there[$0].contains(id) }) {
                    let at = facts[id]?.asset.usableLocation ?? trip.centroid
                    guard let nearest = own.min(by: { distance(at, $0) < distance(at, $1) }) else { continue }
                    named[nearest].members.append(id)
                }
            }
            let kept = named.filter { enough($0.members) }
            if kept.count == named.count { return }
            named = kept
        }
    }

    private func distance(_ at: GeoCoordinate, _ place: Int) -> Double { GeoMath.distance(at, named[place].destination.center) }

    /// Per trip with days at places of `named`, these places.
    private func placesOfTrips() -> [AlbumistID: [Int]] {
        var result: [AlbumistID: [Int]] = [:]
        for (i, place) in named.enumerated() { for trip in place.destination.trips { result[trip, default: []].append(i) } }
        return result
    }

    /// A visit with days at a place without a name stays a routine visit only where the albums of its other destinations
    /// hold most of it, as for any routine visit (`ProposalEngine.routineShare`): a weekend at the anchorage and in the
    /// harbour town is a trip with both days; a weekend in the harbour town with two photos from the ferry stays in the
    /// town's album (second check of E30-69, M1).
    private func heldVisits(_ placesOf: [AlbumistID: [Int]]) -> Set<AlbumistID> {
        regular.outings.filter { trip in
            guard let own = placesOf[trip] else { return false }
            guard nameless.contains(trip) else { return true }
            let inAlbums = own.reduce(into: Set<AssetID>()) { $0.formUnion(named[$1].destination.routinePhotos[trip] ?? []) }
            return Double(inAlbums.count) >= Double(regular.locatedPhotos[trip] ?? 0) * ProposalEngine.routineShare
        }
    }
}

extension AlbumProposal {
    /// This album with `photos` offered beside its own (`optionalAssetIDs`): the ones without a location from the days of
    /// the visits it stands for, as a trip offers its own (BEFUNDE Z367). Never in the album by themselves; it says how many.
    /// `unoffered`: those of these days it does not offer, only known (`unofferedAssetIDs`).
    func offering(_ photos: Set<AssetID>, unoffered: Set<AssetID> = []) -> AlbumProposal {
        let offered = optionalAssetIDs.union(photos).subtracting(assetIDs)
        let known = (unofferedAssetIDs ?? []).union(unoffered).subtracting(assetIDs)
        guard offered != optionalAssetIDs || known != unofferedAssetIDs ?? [] else { return self }
        var result = self
        if offered != optionalAssetIDs { result.offer(offered) }
        result.unofferedAssetIDs = known.isEmpty ? nil : known
        return result
    }

    /// Offers only those of its photos that are in `photos` (some are deleted or not shared), and says how many are left.
    public mutating func offerOnly(_ photos: Set<AssetID>) {
        let offered = optionalAssetIDs.intersection(photos)
        if offered != optionalAssetIDs { offer(offered) }
        if let known = unofferedAssetIDs?.intersection(photos) { unofferedAssetIDs = known.isEmpty ? nil : known }
    }

    private mutating func offer(_ photos: Set<AssetID>) {
        optionalAssetIDs = photos
        let sentence: [ProposalReason] = photos.isEmpty ? [] : [.inferredWithoutLocation(count: photos.count)]
        let said = reasons.firstIndex { if case .inferredWithoutLocation = $0 { true } else { false } }
        if let said { reasons.replaceSubrange(said...said, with: sentence) } else { reasons += sentence }
    }
}

extension ProposalEngine {
    /// `album` with `photos` of the visits to its place, which it takes over from their album: its count, its days and
    /// its time say so. Its name, folder and cover stay.
    func takingOver(_ photos: Set<AssetID>, into album: AlbumProposal, facts: [AssetID: AssetFacts]) -> AlbumProposal {
        let new = photos.subtracting(album.assetIDs)
        guard !new.isEmpty else { return album }
        // Days on the photos' own clocks (review P1-15).
        func days(_ ids: Set<AssetID>) -> Set<Int> { Set(ids.compactMap { facts[$0]?.wallClock(or: calendar.timeZone).map(LocalTime.day) }) }
        let dates = new.compactMap { facts[$0]?.asset.creationDate }.sorted()
        func from(_ start: Date) -> Date { min(start, dates.first ?? start) }
        func until(_ end: Date) -> Date { max(end, dates.last ?? end) }
        var result = album
        result.assetIDs.formUnion(new)
        result.optionalAssetIDs.subtract(new)
        if let known = album.unofferedAssetIDs?.subtracting(new) { result.unofferedAssetIDs = known.isEmpty ? nil : known }
        result.reasons = album.reasons.map { reason in
            switch reason {
            case .photosInPlace(_, let place): .photosInPlace(count: result.assetIDs.count, place: place)
            case .photosInPlaceDuringPeriod(_, let place, let start, let end):
                .photosInPlaceDuringPeriod(count: result.assetIDs.count, place: place, start: from(start), end: until(end))
            case .recurringPlace(_, let before):
                .recurringPlace(count: result.assetIDs.count, days: before + days(new).subtracting(days(album.assetIDs)).count)
            default: reason
            }
        }
        if let range = album.dateRange { result.dateRange = DateInterval(start: from(range.start), end: until(range.end)) }
        return result
    }
}
