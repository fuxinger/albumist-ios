import Foundation

/// The albums Albumist made for a place (a town, a region, a lake, the visits to one, a frequent place) stay the place's (Fuchs
/// 22.12.2026, E30-116: „Bestehende Alben bleiben unberührt“): no trip is ever added to one, a trip with most of its photos
/// still gets an album of its own, and no other place goes on with it.
///
/// Known by the ID an album is recorded for. Which place an ID stands for comes from the photos (`places(in:)`), so neither
/// today's suggestions nor the switches matter, and is kept from then on: it holds when the photos no longer tell it (places
/// known by region only after "Analyse neu aufbauen").
public struct PlaceAlbums: Sendable {
    public struct Place: Hashable, Sendable, Codable {
        /// Empty where only a trip's own place told the ID (suggestions of the version before).
        public var name: String
        public var level: PlaceLevel
    }

    /// The places with an album, by the IDs their albums are recorded for. To be kept for the next time (`before`).
    public private(set) var places: [AlbumistID: Place]
    private var records: [ManagedAlbumState]

    /// - Parameters:
    ///   - records: every album Albumist made or extended.
    ///   - before: `places` as kept from the last time.
    ///   - found: `places(in:)`; without it, what `before` and the suggestions tell.
    ///   - proposals: every suggestion worked out, shown or not.
    ///   - trips: the photos of every detected trip.
    public init(records: [ManagedAlbumState] = [], before: [AlbumistID: Place] = [:], found: [AlbumistID: Place] = [:],
                proposals: [AlbumProposal] = [], inventory: CollectionInventory = CollectionInventory(), trips: [Set<AssetID>] = []) {
        self.records = records
        places = before
        guard !records.isEmpty else { return }
        let told = Self.places(of: proposals), known = Set(proposals.map(\.id))
        lazy var levels = found.values.reduce(into: [String: PlaceLevel]()) { levels, place in
            let name = AlbumTitle.normalized(place.name)
            levels[name] = min(levels[name] ?? place.level, place.level)
        }
        for record in records {
            let ids = record.allSourceIDs
            for id in ids { if let place = found[id] ?? places[id] ?? told[id] { places[id] = place } }
            // A record that names nothing known (IDs of an early version) is a place's when Albumist made the album, it has a
            // place's name and holds photos of more than one trip.
            guard record.createdByAlbumist, ids.allSatisfy({ places[$0] == nil && !known.contains($0) }),
                  let album = inventory[record.albumID], let level = levels[AlbumTitle.normalized(album.title)],
                  trips.lazy.filter({ !$0.isDisjoint(with: album.assetIDs) }).prefix(2).count == 2 else { continue }
            for id in ids { places[id] = Place(name: album.title, level: level) }
        }
    }

    /// The albums of places, each with the suggestions of `open` that go on with it: the ones it is recorded for, and the
    /// place's own under another ID (the visits for the town, a place of its name inside it). To every other suggestion it is
    /// another suggestion's album (`AlbumMatcher.match(ofPlaces:)`).
    public func users(among open: [AlbumProposal]) -> [CollectionID: Set<AlbumistID>] {
        let candidates = open.compactMap { p in
            Self.level(of: p).map { (id: p.id, level: $0, name: AlbumTitle.normalized(p.title), keys: Self.ids(of: p.placeKeys)) }
        }
        let shown = Set(open.map(\.id))
        return records.reduce(into: [:]) { result, record in
            let ids = record.allSourceIDs, its = ids.compactMap { places[$0] }
            guard !its.isEmpty else { return }
            let same = its.filter { !$0.name.isEmpty }.map { (name: AlbumTitle.normalized($0.name), level: $0.level) }
            let own = candidates.filter { p in
                !p.keys.isDisjoint(with: ids) || same.contains { $0.name == p.name && $0.level <= p.level }
            }
            result[record.albumID] = ids.intersection(shown).union(own.map(\.id))
        }
    }

    // MARK: IDs

    /// The ID of the album of a town, a region or a country.
    static func id(ofPlace key: PlaceKey) -> AlbumistID { .stable("place", key.description) }
    /// The ID of the album of the visits to a place.
    static func id(ofVisitsTo key: PlaceKey) -> AlbumistID { .stable("trip-place", key.description) }

    /// A country's own album is the user's switch and no place's in this sense; the visits to one are.
    private static func ids(of keys: [PlaceKey]) -> Set<AlbumistID> {
        Set(keys.flatMap { $0.level > .country ? [id(ofPlace: $0), id(ofVisitsTo: $0)] : [id(ofVisitsTo: $0)] })
    }

    /// Nil: no suggestion for a place.
    private static func level(of p: AlbumProposal) -> PlaceLevel? {
        switch p.kind {
        case .placeCollection(let level): level
        // The user's own names one town ("Bist du hier öfter?"); any other is a spot.
        case .frequentPlace: p.placeKeys.first?.level ?? .pointOfInterest
        default: nil
        }
    }

    /// Every country, region, town and lake in the photos, by the IDs its albums have.
    public static func places(in facts: [AssetFacts]) -> [AlbumistID: Place] {
        // Each distinct place once, streets and sights aside: `PlaceComponents.key(at:)` is slow.
        let distinct = Set(facts.lazy.compactMap(\.gpsPlace).map { place in
            guard place.inlandWater == nil else { return place }
            var town = place
            (town.subLocality, town.thoroughfare, town.areaOfInterest, town.ocean, town.timeZoneIdentifier) = (nil, nil, nil, nil, nil)
            return town
        })
        var result: [AlbumistID: Place] = [:]
        for place in distinct {
            for level in [.country, .administrativeArea, .subAdministrativeArea, .locality, .pointOfInterest] as [PlaceLevel] {
                // A lake names an album only as a lake, never as a sight (`ProposalEngine.primaryPlaceName`).
                guard let name = level == .pointOfInterest ? place.inlandWater : place.name(at: level), let key = place.key(at: level) else { continue }
                // One of two spellings, the same in every run.
                for id in ids(of: [key]) { result[id] = Place(name: min(result[id]?.name ?? name, name), level: level) }
            }
        }
        return result
    }

    /// The places suggestions are for, and those trips are named after.
    private static func places(of proposals: [AlbumProposal]) -> [AlbumistID: Place] {
        var result: [AlbumistID: Place] = [:]
        for p in proposals {
            let level = level(of: p)
            for key in p.placeKeys {
                for id in ids(of: [key]) where (result[id]?.name ?? "").isEmpty { result[id] = Place(name: level == nil ? "" : p.title, level: key.level) }
            }
            if let level, level > .country || p.madeOfTrips == true { result[p.id] = Place(name: p.title, level: level) }
        }
        return result
    }
}
