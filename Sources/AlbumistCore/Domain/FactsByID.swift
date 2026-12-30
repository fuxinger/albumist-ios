import Foundation

/// The facts by photo id, for the photo view and the search hits (`AppModel.factsByID`): each
/// id's place in the facts, made off the main thread with them (`DerivedLibrary`). Review P4-09:
/// a dictionary of all facts was made on the main thread at the first lookup after every refresh
/// (97 ms at 50,000 photos, 267 ms at 100,000). Review P4-06: that dictionary was a second copy
/// of every fact (600 bytes each); this holds the facts themselves (the same storage as the
/// model's) and an index per photo. The first photo with an id wins, as in the dictionary.
public struct FactsByID: Sendable {
    public let facts: [AssetFacts]
    private let positions: [AssetID: Int]
    /// Per trip (`AssetFacts.tripID`) the first and the last day of its dated photos, each on its own clock
    /// (`LocalTime.day` of `AssetFacts.wallClock`): the start page and a trip's page say its months and days by them until
    /// the map is made, and without it (second check 22.12.2026, M5: by the iPhone's clock a trip to New York that ended on
    /// 31 August at 20:30 was one in "August – September", a day longer than in its film).
    public let tripDays: [AlbumistID: ClosedRange<Int>]
    /// The user's favourites, once for the whole library: every cover of a suggestion prefers them (`SuggestionCovers`).
    public let favorites: Set<AssetID>
    /// Another number when what a cover's choice takes of the photos besides their dates and ranks changed (`look`): what is kept of
    /// the covers is made anew (`CoverCandidatesCache`). Only for comparing within this launch.
    public let looksMark: Int

    public init() {
        facts = []
        positions = [:]
        tripDays = [:]
        favorites = []
        looksMark = 0
    }

    /// `zone`: the clock of photos whose facts were made without one.
    public init(_ facts: [AssetFacts], zone: TimeZone = .current) {
        var positions: [AssetID: Int] = [:]
        var tripDays: [AlbumistID: ClosedRange<Int>] = [:]
        var favorites = Set<AssetID>()
        var looksMark = 0
        positions.reserveCapacity(facts.count)
        for (index, f) in facts.enumerated() where positions[f.id] == nil {
            positions[f.id] = index
            if f.asset.isFavorite { favorites.insert(f.id) }
            if f.aestheticsScore != nil || f.tripID != nil {
                var look = Hasher()
                look.combine(f.id)
                look.combine(CoverLook(f).step)
                look.combine(f.tripID)
                looksMark &+= look.finalize() // a sum: the order of the facts says nothing
            }
            guard let trip = f.tripID, let day = Self.day(of: f, zone: zone) else { continue }
            tripDays[trip] = Self.joined(tripDays[trip], day)
        }
        self.facts = facts
        self.positions = positions
        self.tripDays = tripDays
        self.favorites = favorites
        self.looksMark = looksMark
    }

    /// The first and the last day of these photos, as `tripDays` has them for all of a trip's: for a trip the user took photos out
    /// of (Z350).
    public func days(of photos: some Sequence<AssetID>, zone: TimeZone = .current) -> ClosedRange<Int>? {
        var days: ClosedRange<Int>?
        for id in photos {
            if let day = self[id].flatMap({ Self.day(of: $0, zone: zone) }) { days = Self.joined(days, day) }
        }
        return days
    }

    /// The first and the last day of a trip as the user has it, without the photos they took out of it (`takenOut`): what the start page,
    /// the reminders and Siri say of it (BEFUNDE Z598, B5). Nil when no photo with a date is left.
    public func days(of trip: AlbumProposal, leavingOut takenOut: Set<AssetID>, zone: TimeZone = .current) -> ClosedRange<Int>? {
        takenOut.isEmpty ? tripDays[trip.id] : days(of: trip.assetIDs.subtracting(takenOut), zone: zone)
    }

    /// The photos taken at home, for "Deine Reise ist fertig" (`TripReady`). A walk over all photos: off the main thread.
    public func photosAtHome(zone: TimeZone = .current) -> [TripReady.HomePhoto] {
        facts.compactMap { fact in
            guard fact.atHome, !SampleLibrary.mayBeSample(created: fact.asset.creationDate), let place = fact.asset.usableLocation,
                  let day = Self.day(of: fact, zone: zone) else { return nil }
            return TripReady.HomePhoto(day: day, place: place)
        }
    }

    /// The day of a photo on its own clock; none without a date.
    private static func day(of fact: AssetFacts, zone: TimeZone) -> Int? { fact.wallClock(or: zone).map { LocalTime.day($0) } }

    private static func joined(_ days: ClosedRange<Int>?, _ day: Int) -> ClosedRange<Int> {
        days.map { min($0.lowerBound, day)...max($0.upperBound, day) } ?? day...day
    }

    public subscript(id: AssetID) -> AssetFacts? {
        positions[id].map { facts[$0] }
    }

    /// What the choice of a cover needs of a photo (`BeautifulCovers`), without a copy of all its facts.
    public func look(_ id: AssetID) -> CoverLook {
        guard let position = positions[id] else { return CoverLook() }
        return CoverLook(isFavorite: facts[position].asset.isFavorite, beauty: facts[position].aestheticsScore, trip: facts[position].tripID)
    }

    /// Photos with facts (each id once).
    public var count: Int { positions.count }
}
