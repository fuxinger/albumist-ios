import Foundation

/// The albums Albumist made for a town, a region or the visits to one stay the place's (Fuchs 22.12.2026, E30-116: „Bestehende
/// Alben bleiben unberührt“): no trip is ever added to one, and a trip with most of its photos still gets an album of its own.
/// Only a suggestion for a place goes on with one, under the usual rules: there the name decides (`AlbumMatcher.isPart`).
///
/// Known by the ID an album is recorded for. A place's ID comes from the photos alone (`names(in:)`), so it does not matter
/// which suggestions there are today, which levels have albums or what the user switched since. An album whose record names
/// nothing known (IDs of an early version) is a place's when Albumist made it, it has a place's name and holds photos of more
/// than one trip.
public struct PlaceAlbums: Sendable {
    /// The places in the photos, by the IDs of their albums (`names(in:)`).
    public var names: [AlbumistID: String]
    public var records: [ManagedAlbumState]

    public init(names: [AlbumistID: String] = [:], records: [ManagedAlbumState] = []) {
        self.names = names
        self.records = records
    }

    /// The ID of the album of a town, a region or a country.
    static func id(ofPlace key: PlaceKey) -> AlbumistID { .stable("place", key.description) }
    /// The ID of the album of the visits to a place.
    static func id(ofVisitsTo key: PlaceKey) -> AlbumistID { .stable("trip-place", key.description) }

    /// Every town, region and lake in the photos, by the ID of its own album and by that of the visits to it, with its name.
    /// Not the countries: their albums are the user's switch. Each distinct place once (`PlaceComponents.key(at:)` is slow).
    public static func names(in facts: [AssetFacts]) -> [AlbumistID: String] {
        var result: [AlbumistID: String] = [:]
        for place in Set(facts.compactMap(\.gpsPlace)) {
            // A lake names an album only as a lake, never as a sight (`ProposalEngine.primaryPlaceName`).
            for level in [.administrativeArea, .subAdministrativeArea, .locality, .pointOfInterest] as [PlaceLevel] {
                guard let name = level == .pointOfInterest ? place.inlandWater : place.name(at: level), let key = place.key(at: level) else { continue }
                // One of two spellings, the same in every run.
                for id in [id(ofPlace: key), id(ofVisitsTo: key)] { result[id] = min(result[id] ?? name, name) }
            }
        }
        return result
    }

    /// Which albums are a place's: to every suggestion that is not for a place they are another suggestion's album
    /// (`AlbumMatcher.match(ofPlaces:)`).
    /// - Parameters:
    ///   - proposals: every suggestion worked out, shown or not.
    ///   - trips: the photos of every detected trip.
    public func albums(beside proposals: [AlbumProposal], in inventory: CollectionInventory, trips: [Set<AssetID>]) -> Set<CollectionID> {
        guard !records.isEmpty else { return [] }
        // Suggestions stored by the version before come without `names`: what they are about names its places too.
        var places = Set(names.keys)
        for key in Set(proposals.flatMap(\.placeKeys)) where key.level > .country {
            places.formUnion([Self.id(ofPlace: key), Self.id(ofVisitsTo: key)])
        }
        let known = Set(proposals.map(\.id))
        lazy var placeNames = Set(names.values.map(AlbumTitle.normalized))
        return Set(records.filter { record in
            let ids = record.allSourceIDs
            guard ids.isDisjoint(with: places) else { return true }
            guard record.createdByAlbumist, ids.isDisjoint(with: known), let album = inventory[record.albumID],
                  placeNames.contains(AlbumTitle.normalized(album.title)) else { return false }
            return trips.lazy.filter { !$0.isDisjoint(with: album.assetIDs) }.prefix(2).count == 2
        }.map(\.albumID))
    }
}
