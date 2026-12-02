import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Random sequences with fixed promises (E30-21, Fable B8 no. 5): plays, new analyses, splits,
/// merges, deleted photos, trips gone and back, purchase, refund and new installs in random
/// order. The promises: a played trip whose remaining photos are all in one trip (and one anchor
/// is still there) always plays; without the unlock never more than three slots; every free film
/// taken counts; one slot frees at most two trips (the halves of a split, Fable K4); with the
/// unlock, never a sheet; unknown, never a sheet; samples change nothing; the count never goes
/// down.
@Suite("Free films in random sequences (B8)")
struct FreeFilmHistoryTests {
    @Test(arguments: 0..<40)
    func randomSequencesKeepThePromises(seed: Int) throws {
        var history = FilmHistory(seed: seed)
        for _ in 0..<80 {
            try history.step()
            history.checkPromises()
        }
    }
}

/// One random history of trips, taps and purchases on this iPhone, one method per step.
struct FilmHistory: FilmFixtures {
    let seed: Int
    var random: SeededRandom
    var trips: [FilmTrip] = []
    var hidden: [FilmTrip] = []
    var photosMade = 0
    var ledger = FreeFilmLedger()
    var bought = false
    var purchase = PurchaseState.locked
    /// The photos of every trip that took a free film, as they were when it was played.
    var playedPhotos: [[String]] = []
    var lastUsed = 0

    /// The steps, each as likely as its number of entries: a play three times as likely as the
    /// rest.
    static let steps: [@Sendable (inout FilmHistory) throws -> Void] = [
        { $0.play() }, { $0.play() }, { $0.play() },
        { $0.newAnalysis() }, { $0.split() }, { $0.merge() }, { $0.deletePhoto() }, { $0.hideOrBringBack() },
        { $0.buyOrRefund() }, { try $0.reinstall() }, { $0.readPurchase() }, { $0.addTrip() },
    ]

    init(seed: Int) {
        self.seed = seed
        random = SeededRandom(seed: UInt64(seed) &* 0x9E37_79B9 &+ 17)
        for _ in 0..<6 { trips.append(newTrip()) }
        trips.append(newTrip(sample: true))
    }

    mutating func step() throws {
        try Self.steps[random.int(0, Self.steps.count - 1)](&self)
        keepIDsUnique()
    }

    /// Ids stay unique within an analysis, as `TripIdentity.carryOver` keeps them: a later trip
    /// with an id already taken gets a salted one.
    mutating func keepIDsUnique() {
        var seen = Set<AlbumistID>()
        for index in trips.indices {
            var salt = 0
            while seen.contains(trips[index].id) {
                salt += 1
                trips[index].id = .stable("trip", trips[index].assets[0].rawValue, "\(salt)")
            }
            seen.insert(trips[index].id)
        }
    }

    mutating func addTrip() {
        let trip = newTrip()
        trips.append(trip)
    }

    mutating func newTrip(sample: Bool = false) -> FilmTrip {
        let first = photosMade + 1
        photosMade += random.int(1, 30)
        return Self.trip("t", photos: (first...photosMade).map { "p\($0)" }, sample: sample)
    }

    // MARK: Steps

    mutating func play() {
        guard !trips.isEmpty else { return }
        let trip = trips[random.int(0, trips.count - 1)]
        let before = ledger.used(on: Self.here)
        let decision = ledger.admit(trip, in: FilmTrips(trips), device: Self.here, purchase: purchase)
        if trip.isSample { #expect(decision == .play(claims: false) && ledger.used(on: Self.here) == before) }
        if purchase == .unlocked { #expect(decision == .play(claims: false)) }
        if purchase == .unknown { #expect(decision != .unlock) }
        if decision == .play(claims: true) {
            playedPhotos.append(trip.assets.map(\.rawValue))
            #expect(ledger.used(on: Self.here) == before + 1, "every free film taken counts (seed \(seed))")
        }
    }

    /// A new analysis gives some trips the id of their first photo.
    mutating func newAnalysis() {
        trips = trips.map { random.chance(0.5) ? Self.trip("t", photos: $0.assets.map(\.rawValue), sample: $0.isSample) : $0 }
    }

    /// Split, the first part keeps the id.
    mutating func split() {
        guard let index = trips.indices.randomElement(using: &random), trips[index].assets.count > 1,
              !trips[index].isSample else { return }
        let photos = trips[index].assets.map(\.rawValue)
        let cut = random.int(1, photos.count - 1)
        trips[index] = Self.trip("t", photos: Array(photos[..<cut]), id: trips[index].id)
        trips.append(Self.trip("t", photos: Array(photos[cut...])))
    }

    /// Two trips merged, keeping the id of one.
    mutating func merge() {
        guard trips.count > 2 else { return }
        let a = random.int(0, trips.count - 1)
        var b = random.int(0, trips.count - 1)
        if a == b { b = (b + 1) % trips.count }
        guard !trips[a].isSample, !trips[b].isSample else { return }
        let merged = Self.trip("t", photos: (trips[a].assets + trips[b].assets).map(\.rawValue), id: trips[b].id)
        trips = trips.enumerated().filter { $0.offset != a && $0.offset != b }.map(\.element) + [merged]
    }

    /// A photo deleted; the trip keeps its id or gets a new one.
    mutating func deletePhoto() {
        guard let index = trips.indices.randomElement(using: &random), trips[index].assets.count > 1 else { return }
        var photos = trips[index].assets.map(\.rawValue)
        photos.remove(at: random.int(0, photos.count - 1))
        let id = random.chance(0.5) ? trips[index].id : nil
        trips[index] = Self.trip("t", photos: photos, id: id, sample: trips[index].isSample)
    }

    /// A trip gone for a while (a selection of photos, day trips off), or one back.
    mutating func hideOrBringBack() {
        if !hidden.isEmpty, random.chance(0.6) {
            trips.append(hidden.removeLast())
        } else if let index = trips.indices.randomElement(using: &random) {
            hidden.append(trips.remove(at: index))
        }
    }

    mutating func buyOrRefund() {
        bought.toggle()
        purchase = bought ? .unlocked : .locked
    }

    /// A new install: the keychain copy, ids from the first photo, the purchase unread.
    mutating func reinstall() throws {
        ledger = try #require(FreeFilmLedger.read(try ledger.stored()).value)
        trips = trips.map { Self.trip("t", photos: $0.assets.map(\.rawValue), sample: $0.isSample) }
        purchase = .unknown
    }

    mutating func readPurchase() {
        purchase = bought ? .unlocked : .locked
    }

    // MARK: Promises

    mutating func checkPromises() {
        let used = ledger.used(on: Self.here)
        #expect(used >= lastUsed, "the count never goes down (seed \(seed))")
        lastUsed = used
        #expect(used <= FreeFilmLedger.limit, "never more than three free films (seed \(seed))")
        let shelf = FilmTrips(trips)
        checkPlayedTripsPlay(in: shelf)
        let free = trips.filter { !$0.isSample && ledger.frees($0, in: shelf) }.count
        #expect(free <= 2 * ledger.slots.count, "at most two trips per free film (seed \(seed))")
        for trip in trips {
            let decision = FilmGate.decide(trip, in: shelf, ledger: ledger, device: Self.here, purchase: purchase)
            if purchase == .unlocked || trip.isSample { #expect(decision == .play(claims: false), "seed \(seed)") }
            if purchase == .unknown { #expect(decision != .unlock, "seed \(seed)") }
        }
    }

    /// A played trip whose photos still there are all in one trip, one of its anchors among them,
    /// plays.
    func checkPlayedTripsPlay(in shelf: FilmTrips) {
        let visible = Set(trips.flatMap { $0.assets.map(\.rawValue) })
        for played in playedPhotos {
            let anchors = Set(FreeFilmLedger.anchors(of: played.map { AssetID($0) }))
            let left = played.filter { visible.contains($0) }
            guard left.contains(where: { anchors.contains(FreeFilmLedger.anchor(AssetID($0))) }) else { continue }
            for trip in trips where Set(trip.assets.map(\.rawValue)).isSuperset(of: left) {
                #expect(FilmGate.decide(trip, in: shelf, ledger: ledger, device: Self.here, purchase: purchase).plays,
                        "a played trip always plays (seed \(seed))")
            }
        }
    }
}
