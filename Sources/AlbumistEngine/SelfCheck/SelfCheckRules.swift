import Foundation
import AlbumistCore

/// The rules on the suggestions of one analysis (A157, S1 to S4): one version for the tests (`LibraryRuleTests`, F1, F7 and
/// F12) and the self-check on the iPhone. Each returns what breaks it as values; only the tests make texts with titles and
/// dates of them, the iPhone counts.
///
/// None of them needs to know what the library really holds. They only ask whether the analysis agrees with itself.
public enum SelfCheckRules {
    // MARK: S1 every trip has an album

    /// A trip the analysis found that is big enough for an album, and whose photos are not all in one.
    public struct TripGap: Hashable, Sendable {
        public var trip: Trip
        /// Its photos that belong into an album, and how many of them are in one.
        public var photos: Int
        public var held: Int
        /// It is a suggestion of its own, open or turned down.
        public var isSuggestion: Bool
        /// One of its photos has a place with a name.
        public var hasPlaceName: Bool
        /// Its suggestion, or the album that stands for it, if there is one.
        public var album: AlbumistID?
    }

    /// Every trip with enough shots for an album (`TripSettings.minShots`, a burst is one, without the photos the user
    /// ignored or excluded; day trips only when they are on) is a suggestion of its own, open or turned down, with every
    /// photo of it that has a place, or albums stand for it (`StandIn`: a routine visit in the album of its place) and hold
    /// them all. Photo by photo since Z330: the photos of repeated weekends in a village next to the town were in no album,
    /// and every trip had one. `kept`: suggestions that stay as the user chose them, a trip of its own or the album of its place.
    public static func tripsWithoutAlbum(_ snapshot: ProposalSnapshot, trips: [Trip], facts: [AssetFacts], settings: TripSettings,
                                         overrides: OverrideSet = OverrideSet(), kept: Set<AlbumistID> = []) -> [TripGap] {
        let known = Dictionary((snapshot.proposals + snapshot.dismissed).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let standIns = Dictionary(grouping: snapshot.standIns.filter { $0.dropped != nil }) { $0.dropped }
        let onTrips = trips.reduce(into: Set<AssetID>()) { $0.formUnion($1.albumAssetIDs) }
        var bursts: [AssetID: String?] = [:], named = Set<AssetID>()
        for f in facts where onTrips.contains(f.id) {
            bursts[f.id] = .some(f.asset.burstIdentifier)
            if f.gpsPlace?.name(at: .country) != nil { named.insert(f.id) }
        }
        return trips.sorted { $0.start < $1.start }.compactMap { trip in
            if trip.kind == .dayTrip && !settings.includeDayTrips { return nil }
            let counted = trip.geotaggedAssetIDs.filter { !overrides.isExcluded($0) && !overrides.isIgnored($0) }
            guard shots(counted.map { bursts[$0] ?? nil }) >= settings.minShots, !kept.contains(trip.id) else { return nil }
            let gap = { (members: Set<AssetID>, held: Int, album: AlbumistID?, isSuggestion: Bool) -> TripGap? in
                held == members.count ? nil : TripGap(trip: trip, photos: members.count, held: held, isSuggestion: isSuggestion,
                                                      hasPlaceName: !named.isDisjoint(with: members), album: album)
            }
            if let own = known[trip.id] {
                let members = Set(trip.albumAssetIDs)
                return gap(members, members.intersection(own.assetIDs).count, own.id, true)
            }
            // The photos at the airport near home are part of a trip's own album only (E30-91 R4), and so are the ones the user
            // ignored or excluded: the album of a place takes none of them (`giveVisitsWhole`).
            let members = Set(counted), albums = standIns[trip.id] ?? []
            guard !albums.contains(where: { kept.contains($0.suggestion) }) else { return nil }
            let held = albums.reduce(into: Set<AssetID>()) { held, standIn in
                if let album = known[standIn.suggestion] { held.formUnion(album.assetIDs.intersection(members)) }
            }
            return gap(members, held.count, albums.first { known[$0.suggestion] != nil }?.suggestion, false)
        }
    }

    /// How many shots photos with these burst ids are: a burst counts once (E30-58, R2).
    private static func shots(_ bursts: [String?]) -> Int {
        bursts.filter { $0 == nil }.count + Set(bursts.compactMap { $0 }).count
    }

    // MARK: S2 photos of the suggestions

    /// The trip suggestions that share a photo with another one. Not those `kept` as the user chose them.
    public static func tripsSharingPhotos(_ snapshot: ProposalSnapshot, kept: Set<AlbumistID> = []) -> [AlbumistID] {
        var holder: [AssetID: AlbumistID] = [:], shared = Set<AlbumistID>()
        let trips = snapshot.proposals.filter { $0.kind == .trip && !kept.contains($0.id) }
        for trip in trips {
            for id in trip.assetIDs {
                if let other = holder[id] { shared.formUnion([other, trip.id]) } else { holder[id] = trip.id }
            }
        }
        return trips.map(\.id).filter(shared.contains)
    }

    public static func suggestionsWithoutPhotos(_ snapshot: ProposalSnapshot) -> [AlbumistID] {
        snapshot.proposals.filter { $0.assetIDs.isEmpty && $0.optionalAssetIDs.isEmpty }.map(\.id)
    }

    /// The suggestions with a photo that is not in the library.
    public static func suggestionsWithUnknownPhotos(_ snapshot: ProposalSnapshot, library: Set<AssetID>) -> [AlbumistID] {
        snapshot.proposals.filter { !$0.assetIDs.isSubset(of: library) || !$0.optionalAssetIDs.isSubset(of: library) }.map(\.id)
    }

    // MARK: S3 albums

    /// The suggestions matched with an album that does not exist: the best fit, another one or one of the same name.
    public static func matchesWithUnknownAlbums(_ snapshot: ProposalSnapshot, inventory: CollectionInventory) -> [AlbumistID] {
        snapshot.matches.compactMap { suggestion, match -> AlbumistID? in
            let named = [match.best?.albumID].compactMap { $0 } + match.alternatives.map(\.albumID) + match.sameNameAlbums
            return named.allSatisfy { id in inventory[id].map { $0.kind != .folder } ?? false } ? nil : suggestion
        }.sorted { $0.rawValue < $1.rawValue }
    }

    /// An album that stands for photos (`StandIn`) and lacks some of them, or is no suggestion at all (`album` nil).
    public struct StandInGap: Hashable, Sendable {
        public var standIn: StandIn
        public var album: AlbumProposal?
        public var missing: Int
    }

    /// An album that stands for photos without an album of their own (`StandIn`) is among the suggestions, open, turned down
    /// or held back, and holds these photos (F7: the ring counts them as sorted through it; Z229, M10). Not one `kept` as the user
    /// chose it: what it stands for was worked out for the suggestion of today.
    public static func standInsLackingPhotos(_ snapshot: ProposalSnapshot, kept: Set<AlbumistID> = []) -> [StandInGap] {
        let albums = snapshot.proposals + snapshot.dismissed + snapshot.withheld
        let known = Dictionary(albums.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return snapshot.standIns.filter { !kept.contains($0.suggestion) }.sorted { $0.assetIDs.count < $1.assetIDs.count }.compactMap { standIn in
            guard let album = known[standIn.suggestion] else { return StandInGap(standIn: standIn, album: nil, missing: standIn.assetIDs.count) }
            // Those it only knows and does not offer (forwarded ones, E30-117) are held too, as in `ProposalCuration.resolved`.
            let outside = standIn.assetIDs.subtracting(album.assetIDs).subtracting(album.optionalAssetIDs).subtracting(album.unofferedAssetIDs ?? [])
            return outside.isEmpty ? nil : StandInGap(standIn: standIn, album: album, missing: outside.count)
        }
    }

    // MARK: S4 names, dates and numbers

    /// The groups of suggestions with one name in one folder.
    public static func sameNames(_ snapshot: ProposalSnapshot) -> [[AlbumProposal]] {
        Dictionary(grouping: snapshot.proposals) { $0.folderPath + [$0.title] }.values.filter { $0.count > 1 }
            .sorted { ($0[0].folderPath + [$0[0].title]).lexicographicallyPrecedes($1[0].folderPath + [$1[0].title]) }
    }

    /// What does not fit the photos of a trip suggestion.
    public enum Misfit: Hashable, Sendable {
        /// Not in „Reisen › country“; a trip whose photos name no country lies directly in „Reisen“.
        case folder
        case noDatedPhoto
        /// Its dates are not those of its first and last photo.
        case dates(first: Date, last: Date)
        case cover
        /// A reason names another number of photos, or other dates.
        case period(count: Int, start: Date, end: Date, first: Date, last: Date)
        case withoutPlace(count: Int)

        public var kind: SelfCheckKind {
            switch self {
            case .folder: .folderDoesNotFit
            case .noDatedPhoto, .dates: .datesDoNotFit
            case .cover: .coverIsNoneOfItsPhotos
            case .period, .withoutPlace: .numbersDoNotFit
            }
        }
    }

    /// Two dates are the same within this time: dates pass through the database as seconds since 1970, which can move the
    /// last bit (`AssetSnapshot.sameModification`).
    static let sameMoment: TimeInterval = 0.001

    /// Folder, dates, cover and reasons of a trip suggestion (F12, E30-23; the mutation probe moved the end a day, M05, and
    /// every test stayed green). `dates`: when each photo was taken; `namesCountry`: one of its photos has a country.
    public static func misfits(_ trip: AlbumProposal, dates: [AssetID: Date], namesCountry: Bool, tripsFolder: String) -> [Misfit] {
        var found: [Misfit] = []
        let path = trip.folderPath
        if path.first != tripsFolder || path.contains("") || path.count > 2 || (namesCountry && path.count != 2) { found.append(.folder) }
        if let cover = trip.coverAssetID, !trip.assetIDs.contains(cover) { found.append(.cover) }
        let taken = trip.assetIDs.compactMap { dates[$0] }
        guard let first = taken.min(), let last = taken.max() else { return found + [.noDatedPhoto] }
        let same = { (a: Date, b: Date) in abs(a.timeIntervalSince(b)) < sameMoment }
        if !(trip.dateRange.map { same($0.start, first) && same($0.end, last) } ?? false) { found.append(.dates(first: first, last: last)) }
        for reason in trip.reasons {
            switch reason {
            case let .photosInPlaceDuringPeriod(count, _, start, end) where count != trip.assetIDs.count || !same(start, first) || !same(end, last):
                found.append(.period(count: count, start: start, end: end, first: first, last: last))
            case let .inferredWithoutLocation(count) where count != trip.optionalAssetIDs.count:
                found.append(.withoutPlace(count: count))
            default:
                continue
            }
        }
        return found
    }
}
