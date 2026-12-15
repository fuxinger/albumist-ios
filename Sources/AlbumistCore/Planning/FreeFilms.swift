import Foundation

// The free films (E30-21, decision Fuchs 1.12.2026): without the unlock, the first three trips
// played as a film are free, for good; the sample trips never count. The rules live here, free of
// StoreKit and Photos, so every case is tested on Linux (plan `uebergabe/kauf.md`, second review
// Fable 2.12.2026, B1–B11). The app keeps the count as a value of its own in the user defaults and
// a copy in the keychain (never inside the album count, B10). Every way a film starts asks
// `FilmGate.decide` first; the film takes its free one with `FreeFilmLedger.admit` only after about
// ten seconds of playing (E30-28 (1), `FilmWatchClock`). The film offer after the first analysis
// asks `FilmGate.offer`.

/// What the App Store says about the unlock right now (Fable B6, 2.12.2026). `unknown` until
/// StoreKit's list of entitlements was read once since launch: before that read every user looks
/// locked, so a gate that took it for "locked" showed a buyer the purchase sheet right after the
/// launch, or on a flight after a new install.
public enum PurchaseState: Hashable, Sendable {
    case unknown, locked, unlocked

    /// `isUnlocked` as the app knows it; `hasRead`: StoreKit's list was read once. An unlock the
    /// app was handed before that read (a purchase, an approval) counts at once.
    public init(isUnlocked: Bool, hasRead: Bool) {
        self = isUnlocked ? .unlocked : (hasRead ? .locked : .unknown)
    }
}

/// A trip as the free films see it: its id, its photos and whether it is a sample trip.
/// Nothing of what is in it (days, places, names) ever goes into the count (Fable B1).
public struct FilmTrip: Hashable, Sendable {
    public var id: AlbumistID
    /// Its photos in the order they were taken: the anchors are spread evenly over this order,
    /// so each half of a trip that is split in two keeps half of them. The app passes them
    /// always, also for a trip changed after the analysis: a trip without photos that `FilmTrips`
    /// does not know either plays without a free film (round 2, N2; the app's tests hold it).
    public var assets: [AssetID]
    /// Every photo of it is one of Albumist's sample photos (`SampleLibrary.isSampleTrip`, B5).
    public var isSample: Bool

    public init(id: AlbumistID, assets: [AssetID], isSample: Bool = false) {
        self.id = id
        self.assets = assets
        self.isSample = isSample
    }
}

/// The trips of one analysis as the free films see them, worked out once per analysis (the hash
/// of every photo in a trip). A slot's anchor "is still there" while a photo of some trip has it.
public struct FilmTrips: Sendable {
    public let trips: [FilmTrip]
    /// The hashes of all photos in all trips.
    let present: Set<String>
    /// Trip id → its place in `trips` (the first, should two trips share an id).
    private let places: [AlbumistID: Int]

    public init(_ trips: [FilmTrip]) {
        self.trips = trips
        present = Set(trips.flatMap { $0.assets.map(FreeFilmLedger.anchor) })
        var places: [AlbumistID: Int] = [:]
        for (index, trip) in trips.enumerated() where places[trip.id] == nil { places[trip.id] = index }
        self.places = places
    }

    public func trip(_ id: AlbumistID) -> FilmTrip? { places[id].map { trips[$0] } }

    /// The trips of the analysis as the free films see them (round 2, N2): every trip of `facts` with all its photos in
    /// the order they were taken (as the film has them, `TripPhotos.all`: by date, then by id, photos without a date
    /// last), also a trip split or put together after the analysis, and a sample trip marked as one
    /// (`SampleLibrary.isSampleTrip`, B5). A photo's file name comes from its facts (kept since its first read);
    /// `name` asks Photos only for a trip whose every photo may be a sample photo by its date
    /// (`SampleLibrary.mayBeSample`), and only for a photo whose facts lack it.
    public static func analysed(_ facts: [AssetFacts], name: (AssetID) -> String? = { _ in nil }) -> FilmTrips {
        var byTrip: [AlbumistID: [AssetFacts]] = [:]
        for fact in facts {
            if let trip = fact.tripID { byTrip[trip, default: []].append(fact) }
        }
        let trips = byTrip.keys.sorted { $0.rawValue < $1.rawValue }.map { id in
            let own = (byTrip[id] ?? []).sorted { a, b in
                let (da, db) = (a.asset.creationDate ?? .distantFuture, b.asset.creationDate ?? .distantFuture)
                return da != db ? da < db : a.asset.id.rawValue < b.asset.id.rawValue
            }
            let maySample = own.allSatisfy { SampleLibrary.mayBeSample(created: $0.asset.creationDate) }
            let sample = maySample && SampleLibrary.isSampleTrip(own.map {
                SampleLibrary.Seen(filename: $0.asset.originalFilename ?? name($0.asset.id), created: $0.asset.creationDate)
            })
            return FilmTrip(id: id, assets: own.map(\.asset.id), isSample: sample)
        }
        return FilmTrips(trips)
    }

    /// The photos the count goes by: the trip's own, or, when it came without them, those of the
    /// trip with its id in this analysis (Fable K5: a trip handed over by its id alone would take
    /// a free film without anchors, lost at its next new id).
    func photos(of trip: FilmTrip) -> [AssetID] {
        trip.assets.isEmpty ? (self.trip(trip.id)?.assets ?? []) : trip.assets
    }
}

/// What tapping "Abspielen" does (`FilmGate.decide`).
public enum FilmDecision: Hashable, Sendable {
    /// The film plays; `claims`: it takes one of the free films first (a trip played for the first
    /// time without the unlock, while one is left).
    case play(claims: Bool)
    /// No free film is left and the unlock is not bought: the purchase sheet (reason "film").
    case unlock
    /// The purchase is not read yet and no free film is left: wait for the read. Never the
    /// purchase sheet while the state is unknown (B6).
    case waitForPurchase

    public var plays: Bool {
        if case .play = self { true } else { false }
    }
}

/// The one rule for every way a film starts (Fable's proposal 1: one rule, one gate).
public enum FilmGate {
    /// - Parameters:
    ///   - trip: the trip to play; `trips` should hold it (one that is missing still gets its
    ///     own photos counted as there).
    ///   - device: this iPhone's mark (`FreeFilmLedger.Slot.device`); nil when it cannot be read.
    public static func decide(_ trip: FilmTrip, in trips: FilmTrips, ledger: FreeFilmLedger, device: String?,
                              purchase: PurchaseState) -> FilmDecision {
        // Sample trips never count (B5), a bought unlock counts nothing (a refund later locks
        // only what was never free), and a trip that holds a slot plays again and again. A trip
        // without a photo shows nothing and takes nothing (K5: never a slot without anchors).
        if trip.isSample || purchase == .unlocked || trips.photos(of: trip).isEmpty || ledger.frees(trip, in: trips) {
            return .play(claims: false)
        }
        // With the purchase not read yet a free film is still used: the app waited for the read
        // first, a buyer loses nothing by it, and nobody waits in front of a trip that may play.
        if ledger.remaining(on: device) > 0 { return .play(claims: true) }
        return purchase == .unknown ? .waitForPurchase : .unlock
    }

    /// Whether the film offer may show at all (A92; the offer is never locked): with the unlock, or while a free film is
    /// left on this iPhone. A new install that found the three free films used in the keychain shows no offer; the big
    /// trip is then the newest (`TravelHero`). The purchase not read yet counts as not bought.
    public static func mayOffer(ledger: FreeFilmLedger, device: String?, purchase: PurchaseState) -> Bool {
        purchase == .unlocked || ledger.remaining(on: device) > 0
    }

    /// The trip the film offer after the first analysis shows (A92): the first of `candidates`
    /// (the app's order) that plays. Never one that would show the purchase sheet or wait: no
    /// purchase sheet is ever the first thing after the analysis. Never one without photos.
    public static func offer(_ candidates: [FilmTrip], in trips: FilmTrips, ledger: FreeFilmLedger, device: String?,
                             purchase: PurchaseState) -> FilmTrip? {
        candidates.first {
            !trips.photos(of: $0).isEmpty && decide($0, in: trips, ledger: ledger, device: device, purchase: purchase).plays
        }
    }
}

/// The count of free films: one slot per trip played as a film without the unlock. Slots are
/// never given back (Fable B3: a trip can be made to vanish, by a selection of photos or day
/// trips switched off, and freeing its slot would hand out new free films again and again);
/// a trip that comes back plays again. A trip holds a slot by its id, or by at least half of the
/// slot's anchors that are still there (B2): that keeps a trip free across a new analysis, a new
/// install (the id is worked out again from its first photo), a split (each part with half of
/// them) and a merge (no second slot). Each slot keeps the mark of the iPhone it was used on
/// (B4): a new iPhone set up from a backup gets three free films again, since photo ids are
/// only valid on one device and the old slots find no trip there.
public struct FreeFilmLedger: Hashable, Sendable {
    /// Trips that play as a film without the unlock. Change here only.
    public static let limit = 3
    /// Anchors a slot keeps: enough that half of them survive a split or deleted photos, few
    /// enough to stay a small value.
    public static let anchorCount = 8
    /// The stored form. A value of a later version is never read nor written over (B10).
    public static let version = 1

    public struct Slot: Hashable, Sendable, Codable, Comparable {
        /// The hash of the trip's id when it was first played (`FreeFilmLedger.tripKey`; the id
        /// itself is a hash of its first photo's id, kept over new analyses by `TripIdentity`):
        /// nothing of its content, and not even the id as it is (Fable K4). One slot per key and
        /// iPhone; a key never stands for two trips (`admit`).
        public var trip: String
        /// Hashes of up to `anchorCount` of its photos' ids (`FreeFilmLedger.anchor`), sorted.
        public var anchors: [String]
        /// The random mark of the iPhone it was used on; nil when the mark could not be read.
        public var device: String?

        public init(trip: String, anchors: [String], device: String?) {
            self.trip = trip
            self.anchors = Array(Set(anchors)).sorted()
            self.device = device
        }

        /// Read as written, but in the same form as made here (anchors sorted, each once).
        public init(from decoder: any Decoder) throws {
            let stored = try StoredSlot(from: decoder)
            self.init(trip: stored.trip, anchors: stored.anchors, device: stored.device)
        }

        /// By trip, then the slot without a mark, then by mark (K6: nil and "" are two marks).
        public static func < (lhs: Slot, rhs: Slot) -> Bool {
            (lhs.trip, lhs.device == nil ? 0 : 1, lhs.device ?? "") < (rhs.trip, rhs.device == nil ? 0 : 1, rhs.device ?? "")
        }
    }

    /// Sorted, one slot per trip id and iPhone.
    public private(set) var slots: [Slot]

    public init(slots: [Slot] = []) {
        self.slots = []
        for slot in slots { insert(slot) }
    }

    /// A count that starts with `used` free films taken on every iPhone (UI runs start with a set number left, in a
    /// count of their own that begins empty at every launch). Its slots hold no anchors and a key no trip has, so
    /// they never free a trip.
    public init(startingWithUsed used: Int) {
        self.init(slots: (0..<max(0, used)).map { index in
            Slot(trip: Self.tripKey(AlbumistID("albumist.set-start.\(index)")), anchors: [], device: nil)
        })
    }

    /// Free films used on this iPhone: its own slots and those without a mark. With the mark
    /// unknown every slot counts (a passing read error; nothing can be won by it).
    public func used(on device: String?) -> Int {
        guard let device else { return slots.count }
        return slots.filter { $0.device == device || $0.device == nil }.count
    }

    /// "Noch N Reisen als Film": never below zero, also with more slots than the limit (two
    /// copies put together).
    public func remaining(on device: String?) -> Int { max(0, Self.limit - used(on: device)) }

    /// Whether a slot frees this trip: by at least half (and at least one) of a slot's anchors
    /// that are still in some trip (or in this one), or by its id while it holds one of them or
    /// none of them is left (Fable K4: an id can pass to a part of a merged and split trip that
    /// holds none of the played photos, which then played free beside the two halves the anchors
    /// free). Slots of every iPhone count here: on another iPhone they find no trip, unless the
    /// photos kept their ids (then it is the same trip).
    public func frees(_ trip: FilmTrip, in trips: FilmTrips) -> Bool {
        let key = Self.tripKey(trip.id)
        let mine = Set(trips.photos(of: trip).map(Self.anchor))
        for slot in slots {
            let there = slot.anchors.filter { trips.present.contains($0) || mine.contains($0) }
            let held = there.filter { mine.contains($0) }.count
            if slot.trip == key && (held > 0 || there.isEmpty) { return true }
            if held > 0 && held * 2 >= there.count { return true }
        }
        return false
    }

    /// Decides and, when the film takes a free one, takes it, in one step without a pause between
    /// (B11): two trips started at once with one free film left never both get it. The app waits
    /// for the keychain copy and the purchase read before, then calls this and saves.
    @discardableResult
    public mutating func admit(_ trip: FilmTrip, in trips: FilmTrips, device: String?, purchase: PurchaseState) -> FilmDecision {
        let decision = FilmGate.decide(trip, in: trips, ledger: self, device: device, purchase: purchase)
        if decision == .play(claims: true) {
            // A trip that takes a slot while a slot of another trip has its id (K4: it holds none
            // of that slot's anchors) gets a key of its own: one slot never stands for two trips,
            // and every free film taken counts.
            var salt = 0
            while slots.contains(where: { $0.trip == Self.tripKey(trip.id, salt: salt) }) { salt += 1 }
            insert(Slot(trip: Self.tripKey(trip.id, salt: salt), anchors: Self.anchors(of: trips.photos(of: trip)), device: device))
        }
        return decision
    }

    /// The two copies put together (user defaults and keychain): every slot of either, so the
    /// order does not matter, twice is once, and nothing used is ever lost.
    public func merged(with other: FreeFilmLedger) -> FreeFilmLedger {
        var merged = self
        for slot in other.slots { merged.insert(slot) }
        return merged
    }

    /// The hash an anchor keeps of a photo's id (a seed of its own, so it never equals another
    /// hash of the app). A photo id says nothing about the photo; its hash says even less.
    public static func anchor(_ asset: AssetID) -> String {
        hash("film\u{1F}" + asset.rawValue)
    }

    /// The hash a slot keeps of the trip's id (a seed of its own, K4). `salt` > 0: the key of a
    /// trip whose id another trip's slot has (`admit`); the id never finds that slot, its anchors do.
    public static func tripKey(_ id: AlbumistID, salt: Int = 0) -> String {
        hash("film-trip\u{1F}" + id.rawValue + (salt > 0 ? "\u{1F}\(salt)" : ""))
    }

    private static func hash(_ text: String) -> String {
        let hex = String(StableHash.fnv1a64(text), radix: 16)
        return String(repeating: "0", count: 16 - hex.count) + hex
    }

    /// Up to `anchorCount` photos spread evenly over the trip, first and last included.
    static func anchors(of assets: [AssetID]) -> [String] {
        let count = assets.count
        let picked = min(Self.anchorCount, count)
        guard picked > 1 else { return assets.prefix(picked).map(anchor) }
        return (0..<picked).map { step in
            anchor(assets[(step * (count - 1) + (picked - 1) / 2) / (picked - 1)])
        }
    }

    /// One slot per trip and iPhone, its anchors those of every copy. A slot without a mark counts
    /// on every iPhone, so it takes in the slots of the same trip with a mark, and a slot with a
    /// mark joins one without (Fable K6: two copies, one written while the mark could not be
    /// read, never make one trip use two free films). Nothing used on any iPhone is lost by it.
    private mutating func insert(_ slot: Slot) {
        let same = slots.indices.filter { index in
            slots[index].trip == slot.trip
                && (slots[index].device == slot.device || slots[index].device == nil || slot.device == nil)
        }
        let unmarked = slot.device == nil || same.contains { slots[$0].device == nil }
        let anchors = same.flatMap { slots[$0].anchors } + slot.anchors
        for index in same.reversed() { slots.remove(at: index) }
        slots.append(Slot(trip: slot.trip, anchors: anchors, device: unmarked ? nil : slot.device))
        slots.sort()
    }
}

// MARK: Stored form

/// A slot as stored (`FreeFilmLedger.Slot.init(from:)`).
private struct StoredSlot: Decodable {
    var trip: String
    var anchors: [String]
    var device: String?
}

/// One stored copy of a count as it was read (Fable B10, 2.12.2026). A copy the code cannot read,
/// damaged or written by a later version, counts as no copy (in the user's favour, never a
/// lock) and is never written over: the version that wrote it keeps what it knows. The same
/// holds for a keychain item the keychain did not hand out. The cases that count alike are told
/// apart for the diagnostic report only (BEFUNDE Z210, `StoredCopyState`).
public enum StoredCopy<Value: Hashable & Sendable>: Hashable, Sendable {
    case none
    case readable(Value)
    /// Stored, but no value of this kind: damaged (no version writes such bytes).
    case unreadable
    /// Stored by a later version than this code knows (a tester build put back over a later one).
    case laterVersion
    /// The keychain did not answer with the item (locked before the first unlock, or an error of
    /// the keychain): nothing read and nothing known about it.
    case inaccessible

    public var value: Value? {
        if case .readable(let value) = self { value } else { nil }
    }

    /// Whether the app may write its count in this copy's place.
    public var mayBeWritten: Bool {
        switch self {
        case .none, .readable: true
        case .unreadable, .laterVersion, .inaccessible: false
        }
    }
}

extension StoredCopy where Value: Decodable {
    /// `data` as stored: nothing there, readable, of a later version (`StoredVersionTooNew`), or unreadable.
    static func decoding(_ data: Data?) -> Self {
        guard let data else { return .none }
        do {
            return .readable(try JSONDecoder().decode(Value.self, from: data))
        } catch is StoredVersionTooNew {
            return .laterVersion
        } catch {
            return .unreadable
        }
    }
}

/// A stored value of a later version than this code knows.
public struct StoredVersionTooNew: Error, Hashable, Sendable {
    public var version: Int
}

extension FreeFilmLedger: Codable {
    private enum CodingKeys: String, CodingKey {
        case version, slots
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let version = try c.decode(Int.self, forKey: .version)
        guard version <= Self.version else { throw StoredVersionTooNew(version: version) }
        self.init(slots: try c.decode([Slot].self, forKey: .slots))
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(Self.version, forKey: .version)
        try c.encode(slots, forKey: .slots)
    }

    /// The value as the app stores it.
    public func stored() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }

    /// A stored value as read: nothing there, readable, or one this code cannot read (`StoredCopy`).
    public static func read(_ data: Data?) -> StoredCopy<FreeFilmLedger> {
        .decoding(data)
    }
}
