import Foundation
import Observation
import StoreKit
import AlbumistCore
import UIKit

/// One-time unlock (decision 2026-11-13, E30-21 on 1.12.2026): free download; the first three trips played as a film
/// and the first ten albums are free, then a single non-consumable purchase unlocks all films and unlimited albums. No
/// subscription, no tracking. The price always comes from StoreKit (`product.displayPrice`), never from the code: the
/// launch-week price and the regular price are set in App Store Connect and show as they are (E30-28 (2): no strike
/// price). Only a locked UI run of a debug build shows a price it was handed (`UITestSupport.price`, U-06), and only
/// shows it: buying needs StoreKit's product (`purchase()`).
///
/// Every gate (a film's start, a plan's run, "Anlegen" on a card, the preview) first waits for `ready()`: the counts
/// read from the keychain and StoreKit's list read once (audit 9.12.2026, KAUF-02, N-01). The rules are in the core
/// and tested on Linux: `FilmGate` and `FreeFilmLedger` for the films, `FreeAlbumLedger` for the albums.
@MainActor
@Observable
final class Purchases {
    static let shared: Purchases = {
        // UI runs with `-AlbumistUITestLocked` count free albums and films in a domain of their own that starts empty
        // at every launch, so the count never reaches the next run. The set start is used by no plan: taking back a
        // plan of an earlier run (never counted here) gives nothing back, also when its undo is finalized again after
        // a relaunch. StoreKit's test session does not reach these runs (`UITestSupport.price`): their purchase
        // counts as read and not bought, so the purchase sheet shows as in the shipped app.
        if let defaults = UITestSupport.lockedPurchaseDefaults() {
            let purchases = Purchases(defaults: defaults)
            if let left = UITestSupport.freeAlbumsLeft {
                purchases.ledger = FreeAlbumLedger(startingWithUsed: max(0, Purchases.freeAlbumLimit - left))
            }
            if let left = UITestSupport.freeFilmsLeft {
                purchases.films = FreeFilmLedger(startingWithUsed: max(0, FreeFilmLedger.limit - left))
            }
            purchases.hasReadEntitlements = true
            return purchases
        }
        // E30-86: the switch „Vollversion (Test)“ of Fuchs' own builds (`TestUnlockStore`, on from the start); UI runs have none.
        let purchases = Purchases(keychain: .device, filmKeychain: .films, deviceMark: { DeviceMark.loadOrMake() },
                                  testUnlock: { TestUnlockStore.shared.isOn })
        // The unit tests' host never asks StoreKit (`start()`): its purchase counts as read, as before.
        if hostsUnitTests { purchases.hasReadEntitlements = true }
        return purchases
    }()

    /// Albums Albumist may create or extend before the unlock is needed. Change here only.
    static let freeAlbumLimit = 10
    static let unlockProductID = "app.albumist.ios.unlock"
    /// The ledger as one value (see `saveLedger`).
    private static let ledgerKey = "purchases.ledger"
    // Before the ledger was one value it lived in three keys; read once to carry it over.
    private static let usedKey = "purchases.albumsUsed"
    private static let byPlanKey = "purchases.albumsByPlan"
    private static let returnedKey = "purchases.returnedPlans"
    /// The free films, a value of their own (never inside the album count, Fable B10).
    private static let filmsKey = "purchases.films"

    let productID: String
    private let defaults: UserDefaults
    /// The shipped app keeps a second copy in the keychain, which survives deleting and
    /// installing Albumist again (plugin review N4). Tests and UI runs keep only their defaults
    /// (unit tests pass a stand-in).
    private let keychain: LedgerKeychain.Copy?
    /// Reads the keychain copy and merges it in; `keychainRead()` waits for it.
    @ObservationIgnored private var keychainMerge: Task<Void, Never>?
    /// False when the stored album count could not be read (damaged, or written by a later version): it is never
    /// written over (Fable B10, KAUF-04), the keychain copy keeps counting.
    @ObservationIgnored private var ledgerDefaultsWritable = true

    private(set) var isUnlocked = false
    /// Whether StoreKit's list of entitlements was read once since launch (`PurchaseState`, KAUF-02): before that
    /// every buyer looks locked.
    private(set) var hasReadEntitlements = false
    private(set) var product: Product?
    /// The price the purchase button shows, from StoreKit (`product.displayPrice`); in a UI run
    /// with `-AlbumistUITestPrice` that price instead (`UITestSupport.price`, U-06).
    var displayPrice: String? { UITestSupport.price ?? product?.displayPrice }
    /// A purchase or a restore is in progress (buttons are disabled, the button shows progress).
    private(set) var isPurchasing = false
    var lastError: String? {
        didSet {
            let next = ErrorAnnouncement.afterSet(errorEvents, new: lastError)
            if next != errorEvents { errorEvents = next }
        }
    }
    /// For VoiceOver only (senior review 4, V-04; Fable round 1, M2): one more each time an error
    /// is set, the same words again too, so an error note says each error once (`ErrorNote`).
    /// Read by nothing that buys, restores or unlocks.
    private(set) var errorEvents = 0

    /// The free albums used, counted per album (and per plan by versions before, see `FreeAlbumLedger`). Kept in the
    /// user defaults, outside the database, so rebuilding the analysis does not hand out new ones.
    private(set) var ledger: FreeAlbumLedger
    /// Free albums held back for a plan that started but is not counted yet.
    private(set) var reserved: [AlbumistID: Int] = [:]

    /// The free films used, one slot per trip and iPhone (`FreeFilmLedger`), in the user defaults and a copy in the
    /// keychain of its own (`FilmKeychain`).
    private(set) var films: FreeFilmLedger
    /// False when the stored film count could not be read: it is never written over (B10).
    @ObservationIgnored private var filmsDefaultsWritable = true
    @ObservationIgnored private let filmKeychain: FilmKeychain.Copy?
    /// The test unlock of Fuchs' own builds (E30-86, `TestUnlockStore`), asked by the gates only (`purchaseState`): nil in
    /// UI runs and unit tests unless a test hands one in. It buys nothing and leaves `isUnlocked` alone; a finished plan
    /// still counts its albums (`recordUsage`), as after the purchase, and films take no free film.
    @ObservationIgnored private let testUnlock: (@MainActor () -> Bool)?
    /// This iPhone's mark (`DeviceMark`): nil until it is read, or when it cannot be read (then every slot counts).
    private(set) var device: String?
    /// Reads this iPhone's mark and the films' keychain copy and merges it in; `ready()` waits for it.
    @ObservationIgnored private var filmsMerge: Task<Void, Never>?
    /// The longest `ready()` waits for StoreKit's first answer.
    @ObservationIgnored var readyTimeLimit: Duration = .seconds(5)
    /// How each copy of the two counts looked when it was read (BEFUNDE Z210, Z212), for the diagnosis report only: no
    /// count, gate or write depends on it.
    @ObservationIgnored private var albumCopies = StoredCopies(settings: .missing, keychain: .noCopy)
    @ObservationIgnored private var filmCopies = StoredCopies(settings: .missing, keychain: .noCopy)

    /// `defaults`, `productID`, the keychain copies, `deviceMark` and `testUnlock` are for tests; the app uses the standard
    /// ones.
    init(defaults: UserDefaults = .standard, productID: String = Purchases.unlockProductID, keychain: LedgerKeychain.Copy? = nil,
         filmKeychain: FilmKeychain.Copy? = nil, deviceMark: (@Sendable () -> String?)? = nil,
         testUnlock: (@MainActor () -> Bool)? = nil) {
        self.defaults = defaults
        self.productID = productID
        self.keychain = keychain
        self.filmKeychain = filmKeychain
        self.testUnlock = testUnlock
        let albums = Self.loadLedger(from: defaults)
        ledger = albums.ledger
        ledgerDefaultsWritable = albums.writable
        albumCopies = StoredCopies(settings: Self.ledgerState(in: defaults), keychain: keychain == nil ? .noCopy : .notReadYet)
        let storedFilms = FreeFilmLedger.read(defaults.data(forKey: Self.filmsKey))
        films = storedFilms.value ?? FreeFilmLedger()
        filmsDefaultsWritable = storedFilms.mayBeWritten
        filmCopies = StoredCopies(settings: storedFilms.state(), keychain: filmKeychain == nil ? .noCopy : .notReadYet)
        if let keychain {
            // After a new install the defaults are empty and the keychain still knows the count.
            // Read off the main thread: in UI run 45589509156 this read held the main thread for
            // 2.3 s at launch (the keychain answers through another process). The read is queued
            // here, before any write of this object, and the copy's queue runs them in order: a
            // count made while the read waits is never what it sees, and the merge writes both back.
            let answer = keychain.beginLoad()
            keychainMerge = Task { [weak self] in
                let saved = await answer()
                self?.merge(keychainCopy: saved)
            }
        }
        // The films' copy and this iPhone's mark, the same way: off the main thread, the read queued before any write.
        let filmAnswer = filmKeychain?.beginLoad()
        if filmAnswer != nil || deviceMark != nil {
            filmsMerge = Task { [weak self] in
                let mark = await Task.detached(priority: .userInitiated) { deviceMark?() }.value
                let saved = await filmAnswer?()
                self?.merge(filmsCopy: saved, device: mark)
            }
        }
    }

    /// Waits until the keychain copy is read and merged (at once without one). Every check that
    /// lets a plan use free albums waits for it (`ready()`), so a new install never gets
    /// the albums the keychain already counted.
    func keychainRead() async {
        await keychainMerge?.value
    }

    /// Waits until everything a gate needs is known (KAUF-02, N-01, B11): both counts merged with their keychain copies,
    /// this iPhone's mark, and StoreKit's list read once, the list at most `readyTimeLimit`. After that a purchase still
    /// not read stays `.unknown`, and the gates never show the purchase sheet for it.
    func ready() async {
        await keychainRead()
        await filmsMerge?.value
        let deadline = ContinuousClock.now.advanced(by: readyTimeLimit)
        while purchaseState == .unknown, ContinuousClock.now < deadline, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    /// Waits until both keychain copies were read, at most `limit` (BEFUNDE Z210): the diagnosis report says how they
    /// read, and "not read yet" for a copy whose answer has not come by then, never a state it assumed.
    func copiesRead(within limit: Duration) async {
        let deadline = ContinuousClock.now.advanced(by: limit)
        while albumCopies.keychain == .notReadYet || filmCopies.keychain == .notReadYet, ContinuousClock.now < deadline,
              !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    /// What the App Store says about the unlock as the gates see it (`PurchaseState`): unknown until StoreKit's list
    /// was read once, unless the unlock was bought or approved meanwhile. Unlocked while the test unlock is on (E30-86).
    var purchaseState: PurchaseState {
        if Self.unlockedForUITests || testUnlocked { return .unlocked }
        return PurchaseState(isUnlocked: isUnlocked, hasRead: hasReadEntitlements)
    }

    /// The switch „Vollversion (Test)“ is on (E30-86, `TestUnlockStore`): the gates open as after the purchase.
    var testUnlocked: Bool { testUnlock?() ?? false }

    private func merge(keychainCopy saved: StoredCopy<FreeAlbumLedger>) {
        albumCopies.keychain = saved.state { $0.looksDamaged }
        let before = ledger
        ledger = before.merged(with: saved.value ?? FreeAlbumLedger())
        if ledger != before || saved.value != ledger { saveLedger() }
    }

    /// Albums created or extended so far. A completed undo gives its albums back.
    var albumsUsed: Int { ledger.used }

    var remainingFreeAlbums: Int { ledger.remaining(limit: Self.freeAlbumLimit, reserved: reserved) }

    /// True if a plan touching `albums` albums may run without the unlock, counted per plan as versions before the
    /// count per album did (the unit tests' older cases; the app's gates use `decide(_:)`).
    func allows(albums: Int) -> Bool {
        ledger.allows(albums: albums, limit: Self.freeAlbumLimit, unlocked: isUnlocked || Self.unlockedForUITests || testUnlocked,
                      reserved: reserved)
    }

    /// Free albums a plan would use now (`FreeAlbumLedger.cost(of:)`): its new albums and the albums it adds to that
    /// are not counted yet; extending a counted album costs nothing (KAUF-03).
    func cost(of use: FreeAlbumUse) -> Int { ledger.cost(of: use) }

    /// What the free albums let a plan do now (`FreeAlbumLedger.decide`, KAUF-02): run, the purchase sheet, or wait for
    /// the purchase read. The gates ask after `ready()`.
    func decide(_ use: FreeAlbumUse) -> FreeAlbumDecision {
        ledger.decide(use, limit: Self.freeAlbumLimit, purchase: purchaseState, reserved: reserved)
    }

    /// Whether a plan with this use may run now (`decide(_:)` says it runs).
    func allows(_ use: FreeAlbumUse) -> Bool { decide(use) == .runs }

    /// Debug builds only: the end-to-end UI test runs without the purchase sheet, except the
    /// run that tests the locked path (`-AlbumistUITestLocked`).
    static var unlockedForUITests: Bool { UITestSupport.isRunning && !UITestSupport.locksPurchase }

    /// A finished plan counted per plan, as versions before the count per album did (unit tests of the older form).
    func recordUsage(plan: AlbumistID, albums: Int) {
        if ledger.record(plan: plan, albums: albums) { saveLedger() }
    }

    /// A finished plan counted per album (`ChangePlan.freeAlbums(applied: true)`, KAUF-03): an album counts once,
    /// however many plans add to it.
    func recordUsage(plan: AlbumistID, use: FreeAlbumUse) {
        if ledger.record(plan: plan, use: use) { saveLedger() }
    }

    /// After an undo the albums are gone again, so they do not count as used. Once per plan.
    func returnUsage(plan: AlbumistID, albums: Int) {
        if ledger.giveBack(plan: plan, albums: albums) { saveLedger() }
    }

    /// The finished `plan` let go of these albums: they give their places back (`FreeAlbumLedger.letGo(of:by:)`).
    func letGo(of albums: Set<CollectionID>, by plan: AlbumistID) {
        if ledger.letGo(of: albums, by: plan) { saveLedger() }
    }

    /// `undo` took back `original`, "Rückgängig machen" on one album: what it brought back counts again.
    func takeAgain(_ undo: ChangePlan, undoing original: AlbumistID) {
        if ledger.takeAgain(undo, undoing: original) { saveLedger() }
    }

    /// Self-repair at launch: a plan the store shows as taken back never counts.
    func settleUndone(_ plans: Set<AlbumistID>) {
        if ledger.settleUndone(plans) { saveLedger() }
    }

    /// An interrupted plan continues without a new check, so its albums are held back until
    /// it is continued (then counted), kept as it is (counted) or taken back. Undo plans never
    /// use free albums. It holds what it would cost now: albums already counted cost nothing.
    func reserve(for plan: ChangePlan?) {
        guard let plan, plan.reverts == nil else {
            reserved = [:]
            return
        }
        reserved = [plan.id: ledger.cost(of: plan.freeAlbums(applied: false))]
    }

    /// The stored album count and whether it may be written over: a value this version cannot read counts as none
    /// and is kept (B10); before the count was one value it lived in three keys, read once to carry it over.
    private static func loadLedger(from defaults: UserDefaults) -> (ledger: FreeAlbumLedger, writable: Bool) {
        switch FreeAlbumLedger.read(defaults.data(forKey: ledgerKey)) {
        case .readable(let ledger):
            return (ledger, true)
        case .unreadable, .laterVersion, .inaccessible:
            return (FreeAlbumLedger(), false)
        case .none:
            let carried = FreeAlbumLedger(
                legacyUsed: defaults.integer(forKey: usedKey),
                byPlan: defaults.dictionary(forKey: byPlanKey) as? [String: Int] ?? [:],
                returned: Set(defaults.stringArray(forKey: returnedKey) ?? [])
            )
            return (carried, true)
        }
    }

    /// How the settings copy of the free albums looked when it was read (`StoredCopyState`, BEFUNDE Z210, Z212): the
    /// stored value, or the count carried over from the three keys of versions before it was one value.
    private static func ledgerState(in defaults: UserDefaults) -> StoredCopyState {
        let copy = FreeAlbumLedger.read(defaults.data(forKey: ledgerKey))
        let olderKeys = [usedKey, byPlanKey, returnedKey].contains { defaults.object(forKey: $0) != nil }
        return FreeAlbumLedger.settingsState(of: copy, carried: olderKeys ? loadLedger(from: defaults).ledger : nil)
    }

    /// One value, written at once. With three separate keys an app ended between two writes
    /// could keep a plan that is neither counted nor marked as given back, and the next
    /// finalization would give its albums back a second time.
    private func saveLedger() {
        if ledgerDefaultsWritable, let data = try? JSONEncoder().encode(ledger) {
            defaults.set(data, forKey: Self.ledgerKey)
        }
        keychain?.save(ledger)
    }

    // MARK: Free films (E30-21, E30-28)

    /// "Kostenlos: noch N Reisen als Film" on this iPhone (a new iPhone gets three of its own, E30-28 (3)).
    var remainingFreeFilms: Int { films.remaining(on: device) }

    /// What tapping "Film abspielen" does now (`FilmGate.decide`); takes nothing. The caller waited for `ready()`.
    func filmDecision(_ trip: FilmTrip, in trips: FilmTrips) -> FilmDecision {
        FilmGate.decide(trip, in: trips, ledger: films, device: device, purchase: purchaseState)
    }

    /// After about ten seconds of playing (`FilmWatchClock`, E30-28 (1)): takes the trip's free film if it needs one and
    /// saves it at once, decided and taken in one step on the main actor (B11). A film that finds no free film left by
    /// then plays on to its end without the purchase sheet; the next tap decides as usual.
    @discardableResult
    func claimFilm(_ trip: FilmTrip, in trips: FilmTrips) -> FilmDecision {
        var counted = films
        let decision = counted.admit(trip, in: trips, device: device, purchase: purchaseState)
        if counted != films {
            films = counted
            saveFilms()
        }
        return decision
    }

    private func merge(filmsCopy saved: StoredCopy<FreeFilmLedger>?, device mark: String?) {
        device = mark
        guard let saved else { return }
        filmCopies.keychain = saved.state()
        switch saved {
        case .readable(let copy):
            let before = films
            films = before.merged(with: copy)
            if films != before || copy != films { saveFilms() }
        case .none:
            // A count from before the keychain copy (or this launch's first film): written there too.
            if !films.slots.isEmpty { saveFilms() }
        case .unreadable, .laterVersion, .inaccessible:
            break
        }
    }

    private func saveFilms() {
        if filmsDefaultsWritable, let data = try? films.stored() {
            defaults.set(data, forKey: Self.filmsKey)
        }
        filmKeychain?.save(films)
    }

    // MARK: Diagnosis report

    /// The diagnosis report's line (E30-21): whether the purchase is read and bought, the free films used on this iPhone
    /// and in all, whether this iPhone's mark was read, the free albums used, each count with a word when it or one of
    /// its copies is damaged or a copy could not be read (BEFUNDE Z198, Z210, Z212, `StoredCopies.words`), and how each
    /// stored copy looked when it was read (`StoredCopyState`). Numbers and states only: no trip, album or mark. The test
    /// unlock (E30-86) adds its words to the real state: it is on from the start in Fuchs' builds, so the line still says
    /// whether the purchase was read and bought (Fable 17.12.2026, M3).
    var diagnosticLine: String {
        let real = Self.unlockedForUITests ? PurchaseState.unlocked : PurchaseState(isUnlocked: isUnlocked, hasRead: hasReadEntitlements)
        let state = switch real {
        case .unknown: "not read"
        case .locked: "not bought"
        case .unlocked: "unlocked"
        }
        let test = testUnlocked ? ", test switch on (gates open)" : ""
        return "purchase \(state)\(test), free films used here \(films.used(on: device)) of \(FreeFilmLedger.limit)\(filmCopies.words()) "
            + "(slots \(films.slots.count), device mark \(device != nil ? "read" : "none")), "
            + ledger.diagnosticText(limit: Self.freeAlbumLimit, copies: albumCopies)
            + ", stored copies as read: albums \(albumCopies.description); films \(filmCopies.description)"
    }

    // MARK: StoreKit

    @ObservationIgnored private var updates: Task<Void, Never>?

    /// What this run of the app was told about the unlock's transactions, merged with every
    /// read of StoreKit's list (see `PurchaseRules.SessionKnowledge`).
    @ObservationIgnored private var known = PurchaseRules.SessionKnowledge()

    /// A purchase or restore that never returns would keep Buy and Restore disabled until the
    /// next launch; after this time they work again (the late answer is still handled).
    @ObservationIgnored var purchaseTimeLimit: Duration = .seconds(120)
    @ObservationIgnored private var attempt = 0

    #if DEBUG
    /// Unit tests only (release builds cannot replace the sheet): the StoreKit test session in
    /// place of Apple's purchase sheet. In the test host the sheet never appears and
    /// `Product.purchase()` never returns (CI runs 43763150106 and 43764929910, also with the
    /// window scene named), so the tests buy through the session and everything around this
    /// one call stays the app's code.
    @ObservationIgnored var confirmPurchase: (@MainActor (Product) async throws -> Product.PurchaseResult)?
    #endif

    /// Apple's purchase sheet, shown in the window scene on screen (Apple's guidance since
    /// iOS 17 is to name the scene instead of leaving StoreKit to look for one).
    private func confirm(_ product: Product) async throws -> Product.PurchaseResult {
        #if DEBUG
        if let confirmPurchase { return try await confirmPurchase(product) }
        #endif
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        if let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first {
            return try await product.purchase(confirmIn: scene)
        }
        return try await product.purchase()
    }

    /// Marks a purchase or restore as running, with the time limit above. Returns the
    /// attempt's number for `endAttempt`.
    private func beginAttempt() -> Int {
        attempt += 1
        let mine = attempt
        isPurchasing = true
        let limit = purchaseTimeLimit
        Task { [weak self] in
            try? await Task.sleep(for: limit)
            self?.endAttempt(mine)
        }
        return mine
    }

    /// Only the attempt still running ends it: a late end of an older one never re-enables
    /// the buttons during a newer purchase.
    private func endAttempt(_ mine: Int) {
        if attempt == mine { isPurchasing = false }
    }

    /// Unit tests: stops the transaction listener (each test's own Purchases object).
    func stop() {
        updates?.cancel()
        updates = nil
        pendingWatch?.cancel()
        pendingWatch = nil
    }

    #if DEBUG
    /// Unit tests: every transaction update the listener received, in order.
    @ObservationIgnored private(set) var heardUpdates: [String] = []
    /// Unit tests: StoreKit's list and latest transaction of the unlock in place of StoreKit's
    /// own, to test the decisions of the re-reads with any answer (an empty list, a refund
    /// the listener missed). Release builds always ask StoreKit.
    @ObservationIgnored var entitlementsReader: (@MainActor () async -> [PurchaseRules.Entitlement])?
    @ObservationIgnored var latestReader: (@MainActor () async -> PurchaseRules.Entitlement?)?
    /// Unit tests: how often StoreKit's list was read (the pending re-reads stop in time).
    @ObservationIgnored private(set) var entitlementReads = 0

    /// Unit tests: StoreKit's list counts as read, as after `start()` on an iPhone that did not buy, so a gate shows
    /// the purchase sheet instead of waiting for the read (`purchaseState`).
    func assumeEntitlementsRead() { hasReadEntitlements = true }
    #endif

    // MARK: Second paths besides the listener

    /// `Transaction.updates` is the way an approval (Ask to Buy), a purchase on another device
    /// or a refund reaches the running app, but its delivery is not guaranteed: in the Xcode
    /// test environment some updates never reached the listener (CI runs 43804944398 and
    /// 43808888243), and on a device one can come while the listener is not yet listening.
    /// Two cheap re-reads of StoreKit's entitlements close that gap; merged with `known`,
    /// they never undo anything.
    @ObservationIgnored private var pendingWatch: Task<Void, Never>?
    /// While a purchase waits for approval: how often, and for how long, the list is re-read.
    @ObservationIgnored var pendingCheckInterval: Duration = .seconds(5)
    @ObservationIgnored var pendingCheckCount = 120

    /// The app came back on screen: an approval or a purchase elsewhere shows now at the
    /// latest, without a restart.
    ///
    /// This read may only unlock: a purchase known only from StoreKit's list is not in `known`,
    /// so one empty or lagging read would otherwise lock a paying user. Locking is left to
    /// the listener, the launch read and "Kauf wiederherstellen", and to an explicit
    /// revocation: StoreKit's latest transaction of the unlock, refunded while the listener
    /// missed it, locks here too.
    func becameActive() async {
        guard !staysAwayFromStoreKit else { return }
        let refunded = known.saw(latest: await latestEntitlement(), unlockProductID: productID)
        await mergeList(mayLock: refunded)
        if isUnlocked {
            lastError = nil
            await finishUnfinished()
        }
    }

    /// Transactions of the unlock that the re-read found but nobody finished (their update
    /// never reached the listener): finished now, so StoreKit stops handing them out.
    private func finishUnfinished() async {
        #if DEBUG
        if entitlementsReader != nil { return }
        #endif
        for await result in Transaction.unfinished where result.unsafePayloadValue.productID == productID {
            if case .verified(let transaction) = result { Self.finishLater(transaction) }
        }
    }

    /// After a pending answer (Ask to Buy): the list is re-read for a while, so the approval
    /// unlocks even when its update does not reach the listener.
    private func watchPending() {
        pendingWatch?.cancel()
        let interval = pendingCheckInterval
        let count = pendingCheckCount
        pendingWatch = Task { [weak self] in
            for _ in 0..<count {
                try? await Task.sleep(for: interval)
                guard let self, !Task.isCancelled, !self.isUnlocked else { return }
                await self.refreshEntitlements(mayLock: false)
                if self.isUnlocked {
                    self.lastError = nil
                    return
                }
            }
        }
    }

    /// Debug builds hosting the unit tests: the app's own instance stays away from the App
    /// Store, so the StoreKit tests (PurchaseStoreKitTests) talk to their test session only
    /// and nothing the host asked the real App Store at launch gets in between.
    static var hostsUnitTests: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        #else
        false
        #endif
    }

    /// The unit tests' host: also a page that opens there asks nothing. A test process whose first question went to the App Store gets no
    /// answer from the test session any more (Mac proof 52301634833: the settings, opened by a test, cost the 15 purchase tests after it).
    private var staysAwayFromStoreKit: Bool { Self.hostsUnitTests && self === Purchases.shared }

    func start() {
        guard updates == nil, !staysAwayFromStoreKit else { return }
        updates = Task { [weak self] in
            // A purchase approved later (Ask to Buy), made on another device, refunded or no
            // longer shared by the family arrives here and is applied (see `apply(update:)`);
            // the transaction is finished afterwards (see `finishLater`).
            for await result in Transaction.updates {
                guard let self else { return }
                #if DEBUG
                let update = result.unsafePayloadValue
                self.heardUpdates.append("#\(update.id) \(update.productID) revoked \(update.revocationDate != nil)")
                #endif
                if case .verified(let transaction) = result { await self.apply(update: transaction) }
                Self.finishLater(result.unsafePayloadValue)
            }
        }
        Task {
            await refreshEntitlements()
            await loadProduct()
        }
    }

    /// Name and price from StoreKit. Loaded again whenever the unlock is shown or bought, so
    /// a start without network does not leave the button without a price for good.
    func loadProduct() async {
        guard !staysAwayFromStoreKit else { return }
        do {
            if let loaded = try await Product.products(for: [productID]).first { product = loaded }
        } catch {
            // Offline or App Store not reachable: tried again when the unlock is shown.
        }
    }

    func loadProductIfNeeded() async {
        if product == nil { await loadProduct() }
    }

    /// Loads the price until there is one, with growing pauses (`PurchaseRules.priceRetryDelay`):
    /// offline when a price button appears, it says the price once the App Store answers. For the
    /// views that show it in a `.task` (the purchase button, the unlock card of a plan).
    func loadPriceUntilShown() async {
        var attempt = 0
        while displayPrice == nil, !Task.isCancelled {
            await loadProductIfNeeded()
            guard displayPrice == nil else { break }
            try? await Task.sleep(for: .seconds(PurchaseRules.priceRetryDelay(attempt: attempt)))
            attempt += 1
        }
    }

    /// A transaction that changed (approved, bought elsewhere, refunded, sharing ended). The
    /// update itself decides: right after it StoreKit may not list the change in
    /// `currentEntitlements` yet (in the Xcode test environment a purchase was missing there
    /// right after it was made, CI run 43772050228), so reading the list alone could miss an
    /// approval or keep a refunded purchase unlocked.
    func apply(update transaction: Transaction) async {
        guard transaction.productID == productID else { return }
        let revoked = transaction.revocationDate != nil
        // One rule for a purchase, an update and a list read (KAUF-01): an update without the refund that comes after
        // the refund in this run does not unlock again (Apple does not say in which order they arrive).
        if known.saw(transactionID: transaction.id, productID: transaction.productID, isRevoked: revoked, unlockProductID: productID) {
            isUnlocked = true
            lastError = nil
        } else if revoked {
            // Revoked: another entitlement (bought by the user and shared) may still unlock.
            await refreshEntitlements()
        }
    }

    /// StoreKit's list, merged with what this run was told (`known`): a read that started
    /// before a purchase, approval or refund cannot undo it.
    /// `mayLock` false: the read may only unlock (re-reads on screen, while pending, after a
    /// redeemed offer code); see `becameActive()`.
    /// A read that may lock also asks for StoreKit's latest transaction of the unlock: a refund
    /// the listener missed is gone from the list, and only the latest transaction tells that
    /// apart from a list that lags behind a purchase (`SessionKnowledge.saw(latest:)`).
    /// The list is read first: a paying user is unlocked without waiting for the latest transaction.
    func refreshEntitlements(mayLock: Bool = true) async {
        guard !staysAwayFromStoreKit else { return }
        guard mayLock else { return await mergeList(mayLock: false) }
        await mergeList(mayLock: false)
        known.saw(latest: await latestEntitlement(), unlockProductID: productID)
        await mergeList(mayLock: true)
    }

    private func mergeList(mayLock: Bool) async {
        let listed = await listedEntitlements()
        // From now on a locked purchase is known as locked (`purchaseState`, KAUF-02): the gates may show the sheet.
        hasReadEntitlements = true
        let merged = known.isUnlocked(listed: listed, productID: productID)
        if mayLock {
            isUnlocked = merged
        } else if merged {
            isUnlocked = true
        }
    }

    private func listedEntitlements() async -> [PurchaseRules.Entitlement] {
        #if DEBUG
        entitlementReads += 1
        if let entitlementsReader { return await entitlementsReader() }
        #endif
        var entitlements: [PurchaseRules.Entitlement] = []
        for await result in Transaction.currentEntitlements {
            switch result {
            case .verified(let transaction):
                entitlements.append(PurchaseRules.Entitlement(
                    productID: transaction.productID, isVerified: true, isRevoked: transaction.revocationDate != nil,
                    isFamilyShared: transaction.ownershipType == .familyShared, transactionID: transaction.id))
            case .unverified(let transaction, _):
                entitlements.append(PurchaseRules.Entitlement(productID: transaction.productID, isVerified: false,
                                                              transactionID: transaction.id))
            }
        }
        return entitlements
    }

    /// StoreKit's latest transaction of the unlock (it carries a refund as `revocationDate`).
    private func latestEntitlement() async -> PurchaseRules.Entitlement? {
        #if DEBUG
        if let latestReader { return await latestReader() }
        // A test that answers for the list alone answers for the latest transaction too (none).
        if entitlementsReader != nil { return nil }
        #endif
        guard let result = await Transaction.latest(for: productID) else { return nil }
        let transaction = result.unsafePayloadValue
        var verified = false
        if case .verified = result { verified = true }
        return PurchaseRules.Entitlement(productID: transaction.productID, isVerified: verified,
                                         isRevoked: transaction.revocationDate != nil,
                                         isFamilyShared: transaction.ownershipType == .familyShared, transactionID: transaction.id)
    }

    func purchase() async {
        guard !isPurchasing else { return }
        let mine = beginAttempt()
        defer { endAttempt(mine) }
        await loadProductIfNeeded()
        guard let product else {
            lastError = String(localized: "Der Kauf ist gerade nicht verfügbar. Bitte versuche es später noch einmal.")
            return
        }
        do {
            await handle(try await confirm(product))
        } catch {
            handle(error)
        }
    }

    /// What a purchase ended with (separate from `purchase()` so every outcome is tested).
    func handle(_ result: Product.PurchaseResult) async {
        switch result {
        case .success(let verification):
            switch verification {
            case .verified(let transaction):
                if transaction.productID == productID, transaction.revocationDate == nil,
                   known.saw(transactionID: transaction.id, productID: transaction.productID, isRevoked: false, unlockProductID: productID) {
                    isUnlocked = true
                }
                lastError = nil
                Self.finishLater(transaction)
            case .unverified(let transaction, _):
                // Never unlock on an unverified receipt, but close the transaction so
                // it does not come back on every launch.
                Self.finishLater(transaction)
                lastError = String(localized: "Der Kauf konnte nicht bestätigt werden. Tippe auf „Kauf wiederherstellen“ oder versuche es später noch einmal.")
            }
        case .pending:
            lastError = String(localized: "Der Kauf muss noch bestätigt werden, zum Beispiel über eine Kaufanfrage in der Familienfreigabe. Danach schaltet sich Albumist von selbst frei.")
            watchPending()
        case .userCancelled:
            // The user decided against it: an older message would only confuse.
            lastError = nil
        @unknown default:
            break
        }
    }

    /// Apple's order: deliver what was bought, then finish the transaction. The finish runs on
    /// its own so it never holds up the unlock or the purchase call: StoreKit may take long
    /// or fail with it (the Xcode test environment logged "Error finishing transaction ...
    /// StoreKitInternalError.unknown", CI run 43770704675). An unfinished transaction only
    /// comes back through `Transaction.updates` at the next start and is finished then.
    private static func finishLater(_ transaction: Transaction) {
        Task.detached { await transaction.finish() }
    }

    /// A purchase or restore that threw.
    func handle(_ error: any Error) {
        if let storeError = error as? StoreKitError {
            switch storeError {
            case .userCancelled:
                lastError = nil
                return
            case .networkError:
                lastError = Self.offlineMessage
                return
            default:
                break
            }
        }
        if error is URLError {
            lastError = Self.offlineMessage
            return
        }
        lastError = error.localizedDescription
    }

    private static var offlineMessage: String {
        String(localized: "Keine Verbindung zum App Store. Bitte prüfe deine Internetverbindung und versuche es noch einmal.")
    }

    /// "Kauf wiederherstellen": also on a second device or after a new install. StoreKit
    /// usually knows the purchase without it; the sync asks the App Store when it does not.
    func restore() async {
        guard !isPurchasing else { return }
        let mine = beginAttempt()
        defer { endAttempt(mine) }
        // Asks afresh (KAUF-01): a refund Apple took back unlocks now, one still in force is StoreKit's latest
        // transaction and locks again with the read below.
        known.forgetRevoked()
        var syncError: (any Error)?
        do { try await AppStore.sync() } catch { syncError = error }
        await refreshEntitlements()
        if isUnlocked {
            lastError = nil
        } else if let syncError {
            handle(syncError)
        } else {
            // Without a word the button would seem to do nothing.
            lastError = String(localized: "Kein Kauf gefunden. Wenn du die Vollversion mit einem anderen Apple Account gekauft hast, melde dich damit im App Store an.")
        }
    }
}

extension AppMessage {
    /// A gate found nothing free left while the purchase was still not read after `Purchases.ready()` (KAUF-02, B6):
    /// never the purchase sheet then, and never a free film or album for it.
    static var purchaseNotRead: AppMessage {
        AppMessage(title: String(localized: "Gerade nicht möglich"),
                   text: String(localized: "Albumist fragt den App Store noch, ob du die Vollversion hast. Versuch es gleich noch einmal."))
    }
}
