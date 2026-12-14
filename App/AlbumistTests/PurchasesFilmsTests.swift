import Foundation
import Testing
import AlbumistCore
@testable import Albumist

/// The free films in the app (E30-21, E30-28): the count in the user defaults and in a keychain copy of its own, this
/// iPhone's mark, and the gates waiting for the purchase read (audit 9.12.2026, KAUF-02, KAUF-04, N-01). The rules
/// themselves (`FilmGate`, `FreeFilmLedger`, `FilmWatchClock`) are tested on Linux; here what the app keeps and when.
@Suite("Free films: count, copies and the purchase read")
@MainActor
struct PurchasesFilmsTests {
    /// A stand-in keychain item of the free films, thread-safe (the copy's queue calls it).
    final class FilmKeychainStandIn: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: StoredCopy<FreeFilmLedger>
        private var written: [FreeFilmLedger] = []

        init(holding copy: StoredCopy<FreeFilmLedger>) {
            stored = copy
        }

        private(set) lazy var copy = FilmKeychain.Copy(
            queue: DispatchQueue(label: "albumist.tests.filmKeychain"),
            read: { [self] in lock.withLock { stored } },
            write: { [self] ledger in
                lock.withLock {
                    stored = .readable(ledger)
                    written.append(ledger)
                }
            },
            merge: { $0.merged(with: $1) })

        func drained() async {
            await withCheckedContinuation { done in copy.queue.async { done.resume() } }
        }

        var current: StoredCopy<FreeFilmLedger> { lock.withLock { stored } }
        var writes: [FreeFilmLedger] { lock.withLock { written } }
    }

    static let filmsKey = "purchases.films"

    func freshDefaults() -> UserDefaults {
        let suite = "albumist.tests.films.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    static func trip(_ name: String, _ count: Int = 12) -> FilmTrip {
        let photos = (0..<count).map { AssetID("\(name)-\($0)") }
        return FilmTrip(id: .stable("trip", photos[0].rawValue), assets: photos)
    }

    /// A purchase whose list was read and showed nothing bought, on the iPhone "here".
    func purchases(_ defaults: UserDefaults, keychain: FilmKeychainStandIn? = nil, mark: String? = "here") -> Purchases {
        let purchases = Purchases(defaults: defaults, filmKeychain: keychain?.copy, deviceMark: { mark })
        purchases.assumeEntitlementsRead()
        return purchases
    }

    @Test func aFilmIsTakenOnlyWhenItCountsAndThenSavedInBothCopies() async {
        let defaults = freshDefaults()
        let keychain = FilmKeychainStandIn(holding: .none)
        let purchases = purchases(defaults, keychain: keychain)
        await purchases.ready()
        let rome = Self.trip("rom")
        let shelf = FilmTrips([rome])
        #expect(purchases.device == "here")
        // The tap decides, the ten seconds take (E30-28 (1)): the decision takes nothing.
        #expect(purchases.filmDecision(rome, in: shelf) == .play(claims: true))
        #expect(purchases.remainingFreeFilms == FreeFilmLedger.limit)
        #expect(defaults.data(forKey: Self.filmsKey) == nil)
        #expect(purchases.claimFilm(rome, in: shelf) == .play(claims: true))
        #expect(purchases.remainingFreeFilms == FreeFilmLedger.limit - 1)
        // Played again: free for good, nothing more taken.
        #expect(purchases.claimFilm(rome, in: shelf) == .play(claims: false))
        #expect(purchases.remainingFreeFilms == FreeFilmLedger.limit - 1)
        await keychain.drained()
        #expect(FreeFilmLedger.read(defaults.data(forKey: Self.filmsKey)).value == purchases.films)
        #expect(keychain.current.value == purchases.films)
    }

    /// Deleted and installed again: the defaults are empty, the keychain knows the three films of this iPhone.
    @Test func aNewInstallKnowsTheFilmsOnceTheKeychainWasRead() async {
        var played = FreeFilmLedger()
        let trips = ["a", "b", "c", "d"].map { Self.trip($0) }
        let shelf = FilmTrips(trips)
        for trip in trips.prefix(3) { played.admit(trip, in: shelf, device: "here", purchase: .locked) }
        let keychain = FilmKeychainStandIn(holding: .readable(played))
        let purchases = purchases(freshDefaults(), keychain: keychain)
        await purchases.ready()
        #expect(purchases.remainingFreeFilms == 0)
        #expect(purchases.filmDecision(trips[3], in: shelf) == .unlock)
        #expect(purchases.filmDecision(trips[0], in: shelf) == .play(claims: false), "a film played free stays free")
        await keychain.drained()
    }

    /// A new iPhone (E30-28 (3)): the slots of another iPhone do not count here; without this iPhone's mark every slot
    /// counts, never three new films.
    @Test func aNewIPhoneGetsItsOwnFilmsButAnUnreadMarkCountsEverySlot() async {
        var elsewhere = FreeFilmLedger()
        let trips = ["a", "b", "c"].map { Self.trip($0) }
        for trip in trips { elsewhere.admit(trip, in: FilmTrips(trips), device: "old-iphone", purchase: .locked) }
        let newPhone = purchases(freshDefaults(), keychain: FilmKeychainStandIn(holding: .readable(elsewhere)))
        await newPhone.ready()
        #expect(newPhone.remainingFreeFilms == FreeFilmLedger.limit)
        let unmarked = purchases(freshDefaults(), keychain: FilmKeychainStandIn(holding: .readable(elsewhere)), mark: nil)
        await unmarked.ready()
        #expect(unmarked.device == nil)
        #expect(unmarked.remainingFreeFilms == 0)
    }

    /// KAUF-04 (Fable B10): a stored count this version cannot read is never written over, neither in the defaults
    /// nor in the keychain; counting goes on in the other copy.
    @Test func anUnreadableStoredCountIsNeverWrittenOver() async {
        let defaults = freshDefaults()
        let damaged = Data("{\"version\": 99, \"slots\": []}".utf8)
        defaults.set(damaged, forKey: Self.filmsKey)
        let keychain = FilmKeychainStandIn(holding: .unreadable)
        let purchases = purchases(defaults, keychain: keychain)
        await purchases.ready()
        let rome = Self.trip("rom")
        purchases.claimFilm(rome, in: FilmTrips([rome]))
        await keychain.drained()
        #expect(defaults.data(forKey: Self.filmsKey) == damaged)
        #expect(keychain.writes.isEmpty)
        #expect(purchases.remainingFreeFilms == FreeFilmLedger.limit - 1, "counted in this run all the same")
    }

    /// KAUF-02 (Fable B6): until StoreKit's list was read the purchase is unknown; with nothing free left the gates
    /// wait, at most `readyTimeLimit`, and then show no purchase sheet (films and albums).
    @Test func withThePurchaseNotReadTheGatesWaitAndNeverShowTheSheet() async {
        let purchases = Purchases(defaults: freshDefaults(), deviceMark: { "here" })
        purchases.readyTimeLimit = .milliseconds(300)
        #expect(purchases.purchaseState == .unknown)
        let started = ContinuousClock.now
        await purchases.ready()
        #expect(ContinuousClock.now - started >= .milliseconds(250), "it waited for the read")
        #expect(purchases.purchaseState == .unknown)
        let trips = ["a", "b", "c", "d"].map { Self.trip($0) }
        let shelf = FilmTrips(trips)
        for trip in trips.prefix(3) { purchases.claimFilm(trip, in: shelf) }
        #expect(purchases.filmDecision(trips[3], in: shelf) == .waitForPurchase)
        let over = FreeAlbumUse(new: Purchases.freeAlbumLimit + 1)
        #expect(purchases.decide(over) == .waitForPurchase)
        purchases.assumeEntitlementsRead()
        #expect(purchases.filmDecision(trips[3], in: shelf) == .unlock)
        #expect(purchases.decide(over) == .unlock)
    }

    /// N-01: a gate decides on the counts as the keychain has them, never on the defaults alone.
    @Test func theGateDecidesOnTheKeychainCount() async {
        let albums = PurchasesKeychainTests.Keychain(holding: FreeAlbumLedger(startingWithUsed: Purchases.freeAlbumLimit))
        let purchases = Purchases(defaults: freshDefaults(), keychain: albums.copy)
        purchases.assumeEntitlementsRead()
        await purchases.ready()
        #expect(purchases.decide(FreeAlbumUse(new: 1)) == .unlock)
        await albums.drained()
    }

    /// The diagnosis report says numbers only: no trip, album or mark.
    @Test func theReportLineHoldsNoIds() async {
        let purchases = purchases(freshDefaults(), mark: "secret-mark")
        await purchases.ready()
        let rome = Self.trip("rom")
        purchases.claimFilm(rome, in: FilmTrips([rome]))
        let line = purchases.diagnosticLine
        #expect(line.contains("free films used here 1 of 3"))
        #expect(line.contains("purchase not bought"))
        #expect(!line.contains("secret-mark"))
        #expect(!line.contains("rom-"))
        #expect(!line.contains("damaged"))
    }

    /// BEFUNDE Z198: a damaged stored count (here one that adds up past `Int.max`) is named in the line, numbers only.
    @Test func theReportLineNamesADamagedCount() async {
        let albums = PurchasesKeychainTests.Keychain(holding: FreeAlbumLedger(byPlan: ["a": Int.max, "b": 1]))
        let purchases = Purchases(defaults: freshDefaults(), keychain: albums.copy)
        await purchases.keychainRead()
        let line = purchases.diagnosticLine
        #expect(line.contains("free albums used \(Int.max) of \(Purchases.freeAlbumLimit) (stored count damaged), "))
        await albums.drained()
    }
}
