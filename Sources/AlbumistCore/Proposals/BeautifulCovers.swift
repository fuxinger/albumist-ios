import Foundation

/// What a cover's choice needs to know of a photo (`BeautifulCovers`).
public struct CoverLook: Hashable, Sendable {
    public var isFavorite: Bool
    /// Vision's aesthetics score (`AssetFacts.aestheticsScore`); nil: not known, it counts as the middle.
    public var beauty: Double?
    /// The trip it was taken on.
    public var trip: AlbumistID?

    public init(isFavorite: Bool = false, beauty: Double? = nil, trip: AlbumistID? = nil) {
        self.isFavorite = isFavorite
        self.beauty = beauty
        self.trip = trip
    }

    public init(_ facts: AssetFacts) {
        self.init(isFavorite: facts.asset.isFavorite, beauty: facts.aestheticsScore, trip: facts.tripID)
    }

    /// How beautiful it is, in steps of a tenth (−10…10). Photos of one step count as equally beautiful, so that a cover gives way
    /// only to a photo that is clearly better.
    public var step: Int {
        guard let beauty, beauty.isFinite else { return 0 }
        return Int((min(max(beauty, -1), 1) * 10).rounded())
    }
}

/// The photos the cover of a suggestion tries, the most beautiful first (Fuchs 23.12.2026, E30-132; finding Z257): the user's
/// favourites, then by Vision's rating. Until then a suggestion showed one of its photos drawn by lot, fixed for each suggestion, and
/// the newest ones after it; any harmless motif could be the picture of a trip.
///
/// Measured on 300 real trips with Vision's scores (A180, 23.12.2026): the photo drawn by lot was below the middle in 6 of 100 trips, the
/// most beautiful one in none that had another; side by side and without knowing which was which, the new one was the better picture
/// of 27 of 40 trips, the old one of 5.
///
/// Calm: of photos of the same step (`CoverLook.step`) the first one taken leads, so a new photo becomes the cover only when it is
/// clearly more beautiful. While a trip grows to 1,000 photos that happens about 3 times, with the exact score 6 times, as often
/// as with the lot; the newest photo would change it every time.
public enum BeautifulCovers {
    /// A suggestion that is no trip shows one of so many of its best photos, its own (`own`).
    static let among = 12

    /// A photo with what decides its place, read once.
    private struct Entry {
        var id: AssetID, look: CoverLook, step: Int, taken: Date?

        /// Whether it may be a cover before photos that are not analysed yet get their turn as the newest one, or by lot.
        var isGood: Bool { look.isFavorite || step >= 0 }

        /// Favourites first, then the more beautiful, then the one taken first, undated last, ties by the smaller id.
        func precedes(_ other: Entry) -> Bool {
            if look.isFavorite != other.look.isFavorite { return look.isFavorite }
            if step != other.step { return step > other.step }
            switch (taken, other.taken) {
            case let (a?, b?): return a == b ? id < other.id : a < b
            case (.some, nil): return true
            case (nil, .some): return false
            case (nil, nil): return id < other.id
            }
        }

        /// As an album's cover: the newest, undated last, ties by the smaller id.
        func isNewer(than other: Entry) -> Bool {
            switch (taken, other.taken) {
            case let (a?, b?): a == b ? id < other.id : a > b
            case (.some, nil): true
            case (nil, .some): false
            case (nil, nil): id < other.id
            }
        }
    }

    /// The best `room` of many, best first, each once.
    private struct Best {
        let room: Int
        let before: (Entry, Entry) -> Bool
        var kept: [Entry] = []

        mutating func offer(_ entry: Entry) {
            if kept.count == room, let last = kept.last, !before(entry, last) { return }
            guard room > 0, !kept.contains(where: { $0.id == entry.id }) else { return }
            kept.insert(entry, at: kept.firstIndex { before(entry, $0) } ?? kept.endIndex)
            if kept.count > room { kept.removeLast() }
        }
    }

    /// All photos of a suggestion, sorted into what may lead and what only comes when there is nothing else.
    private struct Choice {
        /// Given for a suggestion that is no trip: then the most beautiful photo of each trip is kept apart (`ofTrips`).
        let own: AlbumistID?
        var best: Best
        var unseen: Best
        var unfit: Best
        var forwarded: Best
        var ofTrips: [AlbumistID: Entry] = [:]
        /// The newest good one.
        var newest: Entry?

        init(count: Int, own: AlbumistID?) {
            self.own = own
            best = Best(room: own == nil ? count : max(count, BeautifulCovers.among), before: { $0.precedes($1) })
            unseen = Best(room: count) { a, b in a.look.isFavorite != b.look.isFavorite ? a.look.isFavorite : a.isNewer(than: b) }
            unfit = Best(room: count, before: { $0.precedes($1) })
            forwarded = unfit
        }

        mutating func offer(_ entry: Entry, _ rank: PreviewRank) {
            switch rank {
            case .photo:
                if entry.isGood, newest.map({ entry.isNewer(than: $0) }) ?? true { newest = entry }
                offerOrdinary(entry)
            case .unknown: unseen.offer(entry)
            case .unfit: unfit.offer(entry)
            case .forwarded: forwarded.offer(entry)
            default: break
            }
        }

        private mutating func offerOrdinary(_ entry: Entry) {
            guard own != nil, let trip = entry.look.trip else { return best.offer(entry) }
            guard let known = ofTrips[trip] else { return ofTrips[trip] = entry }
            if known.id == entry.id { return }
            let better = entry.precedes(known)
            if better { ofTrips[trip] = entry }
            best.offer(better ? known : entry)
        }

        /// The ordinary ones: for a suggestion that is no trip its own among the good ones first, the trips' pictures only where it
        /// has no other.
        func ordinary() -> [Entry] {
            guard let own else { return best.kept }
            let trips = ofTrips.values.sorted { $0.precedes($1) }
            var photos = best.kept + trips
            let good = [best.kept, trips].lazy.map { $0.filter(\.isGood).prefix(BeautifulCovers.among) }.first { !$0.isEmpty }
            if let good, let drawn = AlbumProposal.cover(for: own, from: Set(good.map(\.id))), let entry = good.first(where: { $0.id == drawn }) {
                BeautifulCovers.put(entry, first: &photos)
            }
            return photos
        }
    }

    /// At most `count` of `ids`, best first; `CoverPhoto` shows the first one that is sharp on this iPhone.
    /// 1. Analysed ordinary photos: favourites, then the most beautiful. The last of them is the newest good one: Photos keeps the
    ///    newest photos on the iPhone the longest.
    /// 2. Photos the analysis has not looked at yet, favourites first, then the newest.
    /// 3. Unfit ones (`PreviewRank.unfit`, E30-117) only when there is nothing else at all, the least bad first.
    /// 4. Forwarded ones (`PreviewRank.forwarded`, E30-187) only when all are.
    /// Never a screenshot, a document or a sensitive photo. The same whatever the order of `ids`.
    ///
    /// - Parameters:
    ///   - lead: leads the photos of its kind: the picture another screen showed already, or a hit the search is surest of. Not when
    ///     Vision rates it below the middle and there are others, nor when it is not in `ids`.
    ///   - own: for a suggestion that is no trip, its id. A country, its towns and the trips there hold the same photos and would all
    ///     show the same one (first test on Fuchs' iPhone, 15.11.2026): it shows one of its best photos drawn by its id, none
    ///     that is the most beautiful one of a trip, which that trip shows.
    public static func candidates(_ ids: some Collection<AssetID>, lead: AssetID? = nil, own: AlbumistID? = nil, dates: [AssetID: Date],
                                  ranks: [AssetID: PreviewRank], count: Int = 4, look: (AssetID) -> CoverLook) -> [AssetID] {
        guard count > 0, !ids.isEmpty else { return [] }
        func entry(_ id: AssetID) -> Entry {
            let look = look(id)
            return Entry(id: id, look: look, step: look.step, taken: dates[id])
        }
        var choice = Choice(count: count, own: own)
        for id in ids {
            let rank = ranks[id] ?? .photo
            if rank < .document { choice.offer(entry(id), rank) }
        }
        var photos = choice.ordinary()
        if let lead, ids.contains(lead) {
            let first = entry(lead), rank = ranks[lead] ?? .photo
            if rank == .photo, first.isGood { put(first, first: &photos) }
            if rank == .unknown { put(first, first: &choice.unseen.kept) }
        }
        // After `lead`, which would push it out of the few (Z524, K1).
        if let newest = choice.newest, count > 2, photos.count >= count, !photos.prefix(count).contains(where: { $0.id == newest.id }) {
            photos.insert(newest, at: count - 1)
        }
        let found = (photos + choice.unseen.kept).prefix(count).map(\.id)
        return found.isEmpty ? (choice.unfit.kept.isEmpty ? choice.forwarded : choice.unfit).kept.map(\.id) : found
    }

    private static func put(_ entry: Entry, first entries: inout [Entry]) {
        entries.removeAll { $0.id == entry.id }
        entries.insert(entry, at: 0)
    }
}
