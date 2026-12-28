import Foundation

/// The free-album count (the app keeps it in UserDefaults and a copy in the keychain, outside
/// the database, so rebuilding the analysis or installing again does not hand out new free
/// albums). Counted per album since 2.12.2026 (second review Fable, B7; E30-23 makes every trip
/// an album of its own that new photos extend again and again): each album counts once while a
/// plan that created or extended it stands, so adding photos to a counted album costs nothing,
/// and "die ersten 10 Alben" are ten albums. Plans counted by earlier versions keep their number
/// per plan (`byPlan`, never raised). Every change is idempotent per plan id, because the
/// finalization that calls it runs again after a crash:
/// - a plan is counted once, from what it really changed;
/// - a completed undo gives that plan's albums back once (audit 2, 6.3), also a plan of the
///   older total: what it gave back is kept per plan, so putting the two copies together
///   never takes a give-back away or makes one twice;
/// - an album a change let go of, as "Rückgängig machen" on that album alone does, gives its place back whatever plans held it
///   (`letGo`, BEFUNDE Z641), and counts again once a change brings it back or adds to it;
/// - at launch, plans the store shows as taken back are settled again.
/// The app stores it as one value (Codable), so an app ended between two writes can never
/// keep half of a change (a plan neither counted nor marked as given back).
public struct FreeAlbumLedger: Hashable, Sendable, Codable {
    /// Albums counted as one total by versions before the per-plan count, as they counted
    /// them. A give-back never lowers it; it is kept in `legacyReturned`.
    public var legacyUsed: Int
    /// Plan id → albums that plan created or extended, as versions before the count per album
    /// counted them (plans counted since are in `albums`). Never raised, only given back.
    public var byPlan: [String: Int]
    /// Plans whose albums were given back after an undo.
    public var returned: Set<String>
    /// Plan id → albums given back from `legacyUsed` (plans counted by an older version).
    public var legacyReturned: [String: Int]
    /// Album (its id in Photos) → the plans that hold it: plans that created it or added photos
    /// to it, none given back. An album counts once while a plan holds it; an undo takes out
    /// only its own plan. Never an empty set.
    public var albums: [String: Set<String>]
    /// Album → the plans that held it when a change let go of it (`letGo(of:by:)`), and that change: they hold it no more.
    public private(set) var letGo: [String: Set<String>] = [:]

    /// What reading this value from a stored copy showed (BEFUNDE Z212): never stored, compared or
    /// carried into `merged`; only `looksDamaged` asks it, for the copies as read.
    var readMark = ReadMark()

    /// The stored form: 2 since the count per album. A value of a later version is never read
    /// (Fable B10; `read`).
    public static let version = 2

    /// The `byPlan` entry of a set start (`init(startingWithUsed:)`); no plan has this id.
    static let setStartKey = "albumist.set-start"

    public init(legacyUsed: Int = 0, byPlan: [String: Int] = [:], returned: Set<String> = [], legacyReturned: [String: Int] = [:],
                albums: [String: Set<String>] = [:]) {
        self.legacyUsed = legacyUsed
        self.byPlan = byPlan
        self.returned = returned
        self.legacyReturned = legacyReturned
        self.albums = albums.filter { !$0.value.isEmpty }
    }

    /// A count that starts with `used` albums no plan can give back (UI runs start with a set
    /// number of free albums left, in a count of their own that begins empty at every launch:
    /// plans of earlier runs were never counted in it, so taking them back gives nothing).
    public init(startingWithUsed used: Int) {
        self.init(byPlan: used > 0 ? [Self.setStartKey: used] : [:])
    }

    /// What is left of the older total after its give-backs, never below zero.
    public var legacyLeft: Int { max(0, max(0, legacyUsed) - Self.total(legacyReturned.values)) }

    public var used: Int { Self.total([legacyLeft, Self.total(byPlan.values), albums.count]) }

    /// The sum of stored counts (BEFUNDE Z197): the count is the app's own value in UserDefaults and the keychain, but a
    /// damaged one (`Int.max`, below 0) must neither end the app, as an overflowing `+` or `-` would (Swift ends the app
    /// at an overflow, on the start page and in the diagnostic report), nor give free albums beyond the limit. A count
    /// below 0 counts as 0, and the sum stops at `Int.max`. For every count the app writes, it is the plain sum.
    static func total(_ counts: some Sequence<Int>) -> Int {
        counts.reduce(0) { sum, count in
            let (result, overflow) = sum.addingReportingOverflow(max(0, count))
            return overflow ? Int.max : result
        }
    }

    /// Whether a stored count is damaged (BEFUNDE Z198): a count below 0, or counts that add up to `Int.max` (also with
    /// the albums, as `used` does). `used` reads such a count as 0 or stops at `Int.max` (`total`, Z197), so the number
    /// alone looks like any other; the diagnostic report names it. The counts the app writes are never damaged. The app
    /// asks the count it uses, both copies put together (`merged`): an older total below 0 in one copy is already
    /// repaired there (the larger one counts) and is not named.
    /// The rule for `Int.max` (BEFUNDE Z213): Albumist counts only albums it made, and no library holds anywhere near
    /// `Int.max` of them, so a stored `Int.max`, or counts that add up to exactly that, cannot be the app's. They are
    /// damaged like a true overflow, which `total` cannot tell from them (it stops at `Int.max`). A large count below
    /// that is not (paid use can pass the 10 free albums). `docs/KNOWN_LIMITATIONS.md`, "Kostenlose Filme und Alben".
    /// A value read from a stored copy is also damaged when the copy's two keys of the older total disagree (Z212,
    /// `readMark`). So the report asks each copy as read as well, before the two are put together
    /// (`diagnosticText(limit:copies:)`): a damage that putting them together repaired is named all the same.
    public var looksDamaged: Bool {
        let stored = [legacyUsed] + byPlan.values + legacyReturned.values
        return stored.contains { $0 < 0 } || Self.total(stored) == Int.max || used == Int.max || readMark.olderTotalKeysDisagree
    }

    /// Whether a plan is counted, per plan or per album.
    func counts(plan: String) -> Bool {
        byPlan[plan] != nil || albums.values.contains { $0.contains(plan) }
    }

    /// Free albums left of `limit`. `reserved`: plans that started but are not counted yet
    /// (an interrupted plan can be continued without a new check, so its albums are held
    /// back; otherwise a second plan could use them first and the total would pass the
    /// limit). A reservation of a plan that is already counted or given back holds nothing.
    public func remaining(limit: Int, reserved: [AlbumistID: Int] = [:]) -> Int {
        let held = Self.total(reserved.compactMap { entry in
            counts(plan: entry.key.rawValue) || returned.contains(entry.key.rawValue) ? nil : entry.value
        })
        // Both at most `Int.max`, never below 0 (`total`): the difference cannot overflow.
        let taken = Self.total([used, held])
        return limit > taken ? limit - taken : 0
    }

    /// Whether a plan that uses `albums` free albums may run: always once unlocked; without
    /// the unlock only while it fits into what is left, exactly at the limit included. A plan
    /// that creates or extends no album (removing, taking back) always may.
    public func allows(albums: Int, limit: Int, unlocked: Bool, reserved: [AlbumistID: Int] = [:]) -> Bool {
        unlocked || albums <= 0 || albums <= remaining(limit: limit, reserved: reserved)
    }

    /// Returns whether anything changed. The count as versions before the count per album kept
    /// it, one number per plan; the app counts per album (`record(plan:use:)`).
    @discardableResult
    public mutating func record(plan: AlbumistID, albums: Int) -> Bool {
        guard albums > 0, !counts(plan: plan.rawValue), !returned.contains(plan.rawValue) else { return false }
        byPlan[plan.rawValue] = albums
        return true
    }

    // MARK: Per album (Fable B7, 2.12.2026)

    /// Free albums a plan would use now: its new albums and the albums it adds to that are not
    /// counted yet. Extending a counted album costs nothing; a folder never counts.
    public func cost(of use: FreeAlbumUse) -> Int {
        use.new + held(by: use).filter { albums[$0] == nil }.count
    }

    /// The albums of a plan's own, and for a retry those of the retried plan, or of the one that retried, that were given back since
    /// ("Rückgängig machen" on one album): filled again, they count again (Z641).
    private func held(by use: FreeAlbumUse) -> Set<String> {
        guard use.retries != nil else { return use.albums }
        return use.albums.union(use.fromRetried.filter { letGo[$0] != nil && albums[$0] == nil })
    }

    /// Whether a plan with this use may run: always once unlocked; without the unlock only while
    /// what it costs fits into what is left, exactly at the limit included. A plan that costs
    /// nothing (removing, taking back, adding to counted albums) always may.
    public func allows(_ use: FreeAlbumUse, limit: Int, unlocked: Bool, reserved: [AlbumistID: Int] = [:]) -> Bool {
        let cost = cost(of: use)
        return unlocked || cost <= 0 || cost <= remaining(limit: limit, reserved: reserved)
    }

    /// What the free albums let a plan do (KAUF-02, audit 9.12.2026; Fable B6 for the films): it runs once the unlock
    /// is bought or while what it costs fits into what is left; else the purchase sheet, but never while the purchase
    /// is not read yet: right after the launch every buyer looks locked. The app waits for the read before it asks
    /// (`Purchases.ready()`) and, if the read still does not come, says so instead of selling the unlock again.
    public func decide(_ use: FreeAlbumUse, limit: Int, purchase: PurchaseState, reserved: [AlbumistID: Int] = [:]) -> FreeAlbumDecision {
        if allows(use, limit: limit, unlocked: purchase == .unlocked, reserved: reserved) { return .runs }
        return purchase == .unknown ? .waitForPurchase : .unlock
    }

    /// Counts a finished plan per album (`ChangePlan.freeAlbums(applied: true)`): it now holds
    /// each album it created or extended. Once per plan: a plan given back, or counted per plan
    /// by an earlier version, is not counted again. New albums without an id (none once a plan
    /// ran) count under a key of their own. Returns whether anything changed.
    @discardableResult
    public mutating func record(plan: AlbumistID, use: FreeAlbumUse) -> Bool {
        guard byPlan[plan.rawValue] == nil, !returned.contains(plan.rawValue) else { return false }
        let keys = held(by: use).union((0..<max(0, use.new)).map { "\(plan.rawValue)/new/\($0)" })
        var changed = false
        for album in keys where letGo[album]?.contains(plan.rawValue) != true && albums[album, default: []].insert(plan.rawValue).inserted {
            changed = true
        }
        return changed
    }

    /// The finished `plan` left nothing of Albumist's in these albums or deleted them (`ManagedAlbumTracker.ended`): no plan
    /// holds them any more. Doing it again changes nothing, also after a later plan added to one of them.
    @discardableResult
    public mutating func letGo(of gone: Set<CollectionID>, by plan: AlbumistID) -> Bool {
        var changed = false
        for album in gone.map(\.rawValue) where !letsGo(plan, of: album) {
            guard let plans = albums.removeValue(forKey: album) else { continue }
            letGo[album, default: []].formUnion(plans.union([plan.rawValue]))
            changed = true
        }
        return changed
    }

    /// Whether `plan` gave places back with `letGo(of:by:)`: what its undo brings back takes them again.
    public func letsGo(_ plan: AlbumistID) -> Bool { letGo.keys.contains { letsGo(plan, of: $0) } }

    /// The finished `undo` took back `original`: where that had let go of albums, those it brought back count for the undo.
    @discardableResult
    public mutating func takeAgain(_ undo: ChangePlan, undoing original: AlbumistID) -> Bool {
        letsGo(original) && record(plan: undo.id, use: undo.freeAlbums(applied: true))
    }

    private func letsGo(_ plan: AlbumistID, of album: String) -> Bool { letGo[album]?.contains(plan.rawValue) == true }

    /// Takes a plan out of every album it held; an album no plan holds any more stops counting.
    private mutating func release(plan: String) -> Bool {
        var changed = false
        for (album, plans) in albums where plans.contains(plan) {
            var rest = plans
            rest.remove(plan)
            albums[album] = rest.isEmpty ? nil : rest
            changed = true
        }
        return changed
    }

    /// After an undo the albums are gone again. Plans counted by an older version give back
    /// `albums` from the old total, at most what is left of it, kept per plan together with
    /// the plan marked as given back (one value, one write). Once per plan.
    /// A plan counted per album leaves its albums (an album another plan still holds keeps
    /// counting: an undo deletes no album that holds photos another change wants; a retry is
    /// the same change and holds none of the first run's albums, `ChangePlan.freeAlbums`).
    /// Both forms are given back: two copies put together can hold a plan in both (K7).
    @discardableResult
    public mutating func giveBack(plan: AlbumistID, albums: Int) -> Bool {
        guard returned.insert(plan.rawValue).inserted else { return false }
        let perPlan = byPlan.removeValue(forKey: plan.rawValue) != nil
        let perAlbum = release(plan: plan.rawValue)
        // Its albums gave their places back one by one (`letGo`): nothing of it is in the older total.
        if !perPlan, !perAlbum, !letsGo(plan) {
            let fromOlderTotal = min(albums, legacyLeft)
            if fromOlderTotal > 0 { legacyReturned[plan.rawValue] = fromOlderTotal }
        }
        return true
    }

    /// The two copies of the count put together (plugin review N4: the count lived only in the
    /// user defaults, so deleting and installing Albumist again handed out new free albums;
    /// the app now keeps a second copy in the keychain, which survives that). Nothing used is
    /// ever lost: every plan either copy counted stays counted, a plan given back in either
    /// copy stays given back, and the old total is the larger one, less what either copy gave
    /// back from it (per plan, so a give-back neither gets lost nor counts twice).
    /// Per album: an album holds every plan either copy has for it, less the plans given back and
    /// the plans a copy counted per plan (they keep that number and count no album twice, K7).
    public func merged(with other: FreeAlbumLedger) -> FreeAlbumLedger {
        let returned = returned.union(other.returned)
        var byPlan = byPlan.merging(other.byPlan) { max($0, $1) }
        let albums = albums.merging(other.albums) { $0.union($1) }
        // A plan either copy counted per plan or per album was never part of the older total, so
        // its give-back is that one only (second review 18.11.: never twice).
        let countedPerPlan = Set(byPlan.keys).union(albums.values.joined()).union(letGo.values.joined()).union(other.letGo.values.joined())
        for plan in returned { byPlan[plan] = nil }
        let legacyReturned = legacyReturned.merging(other.legacyReturned) { max($0, $1) }
            .filter { !countedPerPlan.contains($0.key) }
        let perPlan = Set(byPlan.keys)
        let letGo = letGo.merging(other.letGo) { $0.union($1) }
        var merged = FreeAlbumLedger(
            legacyUsed: max(legacyUsed, other.legacyUsed), byPlan: byPlan, returned: returned, legacyReturned: legacyReturned,
            albums: Dictionary(uniqueKeysWithValues: albums.map { ($0, $1.subtracting(returned).subtracting(perPlan).subtracting(letGo[$0] ?? [])) }))
        merged.letGo = letGo
        return merged
    }

    /// Plans the store shows as taken back never count, even if the app ended between the
    /// undo and giving back. Only per-plan counts are touched: whether the old total already
    /// gave a plan back cannot be known, so it stays as it is.
    @discardableResult
    public mutating func settleUndone(_ plans: Set<AlbumistID>) -> Bool {
        var changed = false
        for id in plans {
            let perPlan = byPlan.removeValue(forKey: id.rawValue) != nil
            guard release(plan: id.rawValue) || perPlan else { continue }
            returned.insert(id.rawValue)
            changed = true
        }
        return changed
    }

    // MARK: Stored form

    // `legacyUsed` is written as what is left of the older total, as versions before the
    // per-plan give-backs read it (they lowered it themselves); the total as counted is
    // `legacyCounted`. A value without it (an earlier version wrote it) is that version's
    // total, its give-backs already taken off. `albums` (since version 2) is new to earlier
    // versions: they read the rest, and a tester build put back over a later one writes the
    // value without it, which lowers the count (in the user's favour; testers only, an App
    // Store app cannot go back).
    private enum CodingKeys: String, CodingKey {
        case version, legacyUsed, byPlan, returned, legacyCounted, legacyReturned, albums, letGo
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        guard version <= Self.version else { throw StoredVersionTooNew(version: version) }
        albums = (try c.decodeIfPresent([String: [String]].self, forKey: .albums) ?? [:])
            .mapValues(Set.init).filter { !$0.value.isEmpty }
        letGo = (try c.decodeIfPresent([String: [String]].self, forKey: .letGo) ?? [:]).mapValues(Set.init)
        byPlan = try c.decode([String: Int].self, forKey: .byPlan)
        returned = try c.decode(Set<String>.self, forKey: .returned)
        if let counted = try c.decodeIfPresent(Int.self, forKey: .legacyCounted) {
            legacyUsed = counted
            legacyReturned = try c.decodeIfPresent([String: Int].self, forKey: .legacyReturned) ?? [:]
            // `encode` writes `legacyUsed` as what is left of the counted total. Counting never reads it; a copy where it
            // says something else, or is missing or no whole number, was not written by the app (Z212, report only).
            readMark.olderTotalKeysDisagree = (try? c.decodeIfPresent(Int.self, forKey: .legacyUsed)) != legacyLeft
        } else {
            legacyUsed = try c.decode(Int.self, forKey: .legacyUsed)
            legacyReturned = [:]
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(Self.version, forKey: .version)
        try c.encode(albums.mapValues { $0.sorted() }, forKey: .albums)
        if !letGo.isEmpty { try c.encode(letGo.mapValues { $0.sorted() }, forKey: .letGo) }
        try c.encode(legacyLeft, forKey: .legacyUsed)
        try c.encode(byPlan, forKey: .byPlan)
        try c.encode(returned, forKey: .returned)
        try c.encode(legacyUsed, forKey: .legacyCounted)
        try c.encode(legacyReturned, forKey: .legacyReturned)
    }

    /// A stored value as read: nothing there, readable, or one this code cannot read (damaged, or
    /// written by a later version), which counts as no copy and is never written over (B10).
    public static func read(_ data: Data?) -> StoredCopy<FreeAlbumLedger> {
        .decoding(data)
    }
}

/// What tapping "Anlegen" or "Jetzt anlegen" does with the free albums (`FreeAlbumLedger.decide`).
public enum FreeAlbumDecision: Hashable, Sendable {
    /// The plan runs: the unlock is bought, or what it costs fits into the free albums left.
    case runs
    /// It costs more than is left and the unlock is not bought: the purchase sheet or the unlock card.
    case unlock
    /// It costs more than is left and the purchase is not read yet: never the purchase sheet (KAUF-02).
    case waitForPurchase
}

/// The albums a plan uses from the free allowance, per album (Fable B7, 2.12.2026;
/// `ChangePlan.freeAlbums(applied:)`, `FreeAlbumLedger.cost(of:)`).
public struct FreeAlbumUse: Hashable, Sendable {
    /// Albums by their id in Photos: the ones the plan made (once made) and the existing ones it
    /// adds photos to.
    public var albums: Set<String>
    /// New albums of a plan that has not run yet: they have no id in Photos yet.
    public var new: Int
    /// For a retry: the plan it goes on with, and the albums it fills that count with that one.
    var retries: AlbumistID?, fromRetried: Set<String> = []

    public init(albums: Set<String> = [], new: Int = 0) {
        self.albums = albums
        self.new = new
    }

    /// Albums it touches, counted or not.
    public var count: Int { albums.count + new }

    /// Those of the plan it goes on with count with that one.
    mutating func leaveOut(_ retried: Set<String>, countedWith plan: AlbumistID?) {
        let its = albums.intersection(retried)
        if let plan, !its.isEmpty { (retries, fromRetried) = (plan, its) }
        albums.subtract(retried)
    }
}

/// What reading a stored value showed, outside its equality, hash and stored form (`FreeAlbumLedger.readMark`): two
/// values with the same counts are the same count, however they were read, so nothing the app counts, compares or
/// writes depends on it.
struct ReadMark: Hashable, Sendable {
    /// The copy's two keys of the older total disagree (`FreeAlbumLedger.init(from:)`).
    var olderTotalKeysDisagree = false

    static func == (lhs: ReadMark, rhs: ReadMark) -> Bool { true }
    func hash(into hasher: inout Hasher) {}
}
