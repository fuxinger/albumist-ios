import Foundation

/// The albums Albumist made for a place (a town, a region, a lake, the visits to one, a frequent place) stay the place's (Fuchs
/// 22.12.2026, E30-116: „Bestehende Alben bleiben unberührt“): no trip is ever added to one, a trip with most of its photos
/// still gets an album of its own, and no other place goes on with it.
///
/// Known by the ID an album is recorded for. Which place an ID stands for comes from the photos (`places(in:)`), so neither
/// today's suggestions nor the switches matter, and is kept from then on: it holds when the photos no longer tell it (places
/// known by region only after "Analyse neu aufbauen"). While an ID stands for nothing known, only its name goes on with its album.
public struct PlaceAlbums: Sendable {
    public struct Place: Hashable, Sendable, Codable {
        /// Empty where only a trip's own place told the ID (suggestions of the version before).
        public var name: String
        public var level: PlaceLevel
    }

    /// The places with an album, by the IDs their albums are recorded for. To be kept for the next time (`before`).
    public private(set) var places: [AlbumistID: Place]
    private var records: [ManagedAlbumState]
    /// What the albums are called in Photos now.
    private var titles: [CollectionID: String]
    /// The IDs Albumist made an album for and knows nothing about: no suggestion has them, and they are no known place's. Not
    /// among them: an album made by hand (a random ID, no suggestion's) and a country's own (`countries`), which are matched
    /// like any, and the trips known from before (`leaveOut(trips:)`).
    public private(set) var unknown: Set<AlbumistID> = []

    /// - Parameters:
    ///   - records: every album Albumist made or extended.
    ///   - before: `places` as kept from the last time.
    ///   - found: `places(in:)`; without it, what `before` and the suggestions tell.
    ///   - proposals: every suggestion worked out, shown or not.
    public init(records: [ManagedAlbumState] = [], before: [AlbumistID: Place] = [:], found: [AlbumistID: Place] = [:],
                proposals: [AlbumProposal] = [], inventory: CollectionInventory = CollectionInventory()) {
        self.records = records
        places = before
        titles = records.reduce(into: [:]) { $0[$1.albumID] = inventory[$1.albumID]?.title }
        guard !records.isEmpty else { return }
        let told = Self.places(of: proposals), known = Set(proposals.map(\.id))
        for record in records {
            for id in record.allSourceIDs {
                if let place = found[id] ?? places[id] ?? told[id] {
                    places[id] = place
                } else if record.createdByAlbumist, !known.contains(id), !id.isRandom, !Self.countries.contains(id) {
                    unknown.insert(id)
                }
            }
        }
    }

    /// The trips Albumist remembers (`TripIdentity`), also those that became part of another one: their albums are matched like any.
    public mutating func leaveOut(trips: some Sequence<AlbumistID>) { unknown.subtract(trips) }

    /// The albums only some of `open` may go on with, each with those: to every other suggestion it is another suggestion's
    /// album (`AlbumMatcher.match(ofPlaces:)`).
    /// - The album of a place: the suggestion it is recorded for, and the place's own under another ID (the visits for the town,
    ///   a place of its name inside it).
    /// - The album of something `unknown` (the towns are not looked up yet, an ID of an early version): the suggestion it is
    ///   recorded for, and one of its name.
    public func users(among open: [AlbumProposal]) -> [CollectionID: Set<AlbumistID>] {
        let all = open.map { (id: $0.id, level: Self.level(of: $0), name: AlbumTitle.normalized($0.title), keys: Self.ids(of: $0.placeKeys)) }
        let shown = Set(open.map(\.id))
        return records.reduce(into: [:]) { result, record in
            let ids = record.allSourceIDs, its = ids.compactMap { places[$0] }, isUnknown = !ids.isDisjoint(with: unknown)
            guard !its.isEmpty || isUnknown else { return }
            let same = its.filter { !$0.name.isEmpty }.map { (name: AlbumTitle.normalized($0.name), level: $0.level) }
            let names = isUnknown ? [record.lastKnownTitle, titles[record.albumID] ?? record.lastKnownTitle].map(AlbumTitle.normalized) : []
            let own = all.filter { p in
                if names.contains(p.name) { return true }
                guard let level = p.level else { return false }
                return !p.keys.isDisjoint(with: ids) || same.contains { $0.name == p.name && $0.level <= level }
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

    /// The IDs of the countries' own albums. With one trip there a country is no suggestion, so its album is told by the code.
    private static let countries: Set<AlbumistID> = {
        let letters = "abcdefghijklmnopqrstuvwxyz"
        return Set(letters.flatMap { a in letters.map { b in id(ofPlace: PlaceKey(level: .country, path: "\(a)\(b)")) } })
    }()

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
                var keys = [key]
                // A town made of several (`TownKeys`): the album made for one of them stays this town's.
                if level == .locality, place.localityKey != nil {
                    var own = place
                    own.localityKey = nil
                    if let part = own.key(at: level) { keys.append(part) }
                }
                // One of two spellings, the same in every run.
                for id in ids(of: keys) { result[id] = Place(name: min(result[id]?.name ?? name, name), level: level) }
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
