import Foundation

// The free films (E30-21, decision Fuchs 1.12.2026): without the unlock, the first three trips
// played as a film are free, for good; the sample trips never count. The rules live here, free of
// StoreKit and Photos, so every case is tested on Linux (plan `uebergabe/kauf.md`, second review
// Fable 2.12.2026, B1–B11). The app keeps the count as a value of its own in the user defaults and
// a copy in the keychain (never inside the album count, B10), asks `FreeFilmLedger.admit` at the
// one place a film starts, and the film offer after the first analysis asks `FilmGate.offer`.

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
    /// so each half of a trip that is split in two keeps half of them.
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
    /// Trip id → the hashes of its photos.
    let hashes: [AlbumistID: Set<String>]
    /// The hashes of all photos in all trips.
    let present: Set<String>

    public init(_ trips: [FilmTrip]) {
        self.trips = trips
        var hashes: [AlbumistID: Set<String>] = [:]
        for trip in trips {
            hashes[trip.id, default: []].formUnion(trip.assets.map(FreeFilmLedger.anchor))
        }
        self.hashes = hashes
        present = hashes.values.reduce(into: Set<String>()) { $0.formUnion($1) }
    }

    public func trip(_ id: AlbumistID) -> FilmTrip? { trips.first { $0.id == id } }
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
        // only what was never free), and a trip that holds a slot plays again and again.
        if trip.isSample || purchase == .unlocked || ledger.frees(trip, in: trips) { return .play(claims: false) }
        // With the purchase not read yet a free film is still used: the app waited for the read
        // first, a buyer loses nothing by it, and nobody waits in front of a trip that may play.
        if ledger.remaining(on: device) > 0 { return .play(claims: true) }
        return purchase == .unknown ? .waitForPurchase : .unlock
    }

    /// The trip the film offer after the first analysis shows (A92): the first of `candidates`
    /// (the app's order) that plays. Never one that would show the purchase sheet or wait: no
    /// purchase sheet is ever the first thing after the analysis.
    public static func offer(_ candidates: [FilmTrip], in trips: FilmTrips, ledger: FreeFilmLedger, device: String?,
                             purchase: PurchaseState) -> FilmTrip? {
        candidates.first { decide($0, in: trips, ledger: ledger, device: device, purchase: purchase).plays }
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
        /// The trip's id when it was first played: a hash (of its first photo's id, kept over
        /// new analyses by `TripIdentity`), nothing of its content.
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

        public static func < (lhs: Slot, rhs: Slot) -> Bool {
            (lhs.trip, lhs.device ?? "") < (rhs.trip, rhs.device ?? "")
        }
    }

    /// Sorted, one slot per trip id and iPhone.
    public private(set) var slots: [Slot]

    public init(slots: [Slot] = []) {
        self.slots = []
        for slot in slots { insert(slot) }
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

    /// Whether a slot frees this trip: by its id, or by at least half (and at least one) of a
    /// slot's anchors that are still in some trip. Slots of every iPhone count here: on another
    /// iPhone they find no trip, unless the photos kept their ids (then it is the same trip).
    public func frees(_ trip: FilmTrip, in trips: FilmTrips) -> Bool {
        if slots.contains(where: { $0.trip == trip.id.rawValue }) { return true }
        let mine = trips.hashes[trip.id] ?? Set(trip.assets.map(Self.anchor))
        for slot in slots {
            let there = slot.anchors.filter { trips.present.contains($0) || mine.contains($0) }
            let held = there.filter { mine.contains($0) }.count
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
            insert(Slot(trip: trip.id.rawValue, anchors: Self.anchors(of: trip.assets), device: device))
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
        let hex = String(StableHash.fnv1a64("film\u{1F}" + asset.rawValue), radix: 16)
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

    private mutating func insert(_ slot: Slot) {
        if let index = slots.firstIndex(where: { $0.trip == slot.trip && $0.device == slot.device }) {
            slots[index] = Slot(trip: slot.trip, anchors: slots[index].anchors + slot.anchors, device: slot.device)
        } else {
            slots.append(slot)
            slots.sort()
        }
    }
}

// MARK: Stored form

/// One stored copy of a count as it was read (Fable B10, 2.12.2026). A copy the code cannot read,
/// damaged or written by a later version, counts as no copy (in the user's favour, never a
/// lock) and is never written over: the version that wrote it keeps what it knows.
public enum StoredCopy<Value: Hashable & Sendable>: Hashable, Sendable {
    case none
    case readable(Value)
    case unreadable

    public var value: Value? {
        if case .readable(let value) = self { value } else { nil }
    }

    /// Whether the app may write its count in this copy's place.
    public var mayBeWritten: Bool {
        if case .unreadable = self { false } else { true }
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

    /// A stored value as read: nothing there, readable, or one this code cannot read.
    public static func read(_ data: Data?) -> StoredCopy<FreeFilmLedger> {
        guard let data else { return .none }
        guard let ledger = try? JSONDecoder().decode(FreeFilmLedger.self, from: data) else { return .unreadable }
        return .readable(ledger)
    }
}
