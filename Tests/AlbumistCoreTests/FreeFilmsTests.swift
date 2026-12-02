import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// E30-21 (decision Fuchs 1.12.2026): without the unlock the first three trips played as a film are
/// free, for good; the sample trips never count. The rules after the second review of the plan
/// (Fable 2.12.2026, B1–B11; `sortly-review/uebergabe/kauf.md`): a slot keeps the trip's id and
/// anchors, never its content; slots are never given back; three purchase states; one step to
/// decide and take.
@Suite("Free films (E30-21)")
struct FreeFilmsTests {
    static let here = "device-here"
    static let newPhone = "device-new"

    /// A trip of `count` photos named `name-0`, `name-1`, …; its id as the analysis makes it, the
    /// hash of its first photo (`TripDetector`).
    static func trip(_ name: String, _ count: Int = 20, sample: Bool = false) -> FilmTrip {
        trip(name, photos: (0..<count).map { "\(name)-\($0)" }, sample: sample)
    }

    static func trip(_ name: String, photos: [String], id: AlbumistID? = nil, sample: Bool = false) -> FilmTrip {
        FilmTrip(id: id ?? .stable("trip", photos[0]), assets: photos.map { AssetID($0) }, isSample: sample)
    }

    /// Plays `trips` one after the other on this iPhone without the unlock.
    static func played(_ trips: [FilmTrip], among all: [FilmTrip]? = nil) -> FreeFilmLedger {
        var ledger = FreeFilmLedger()
        let shelf = FilmTrips(all ?? trips)
        for trip in trips { ledger.admit(trip, in: shelf, device: here, purchase: .locked) }
        return ledger
    }

    // MARK: The count

    @Test func theFirstFilmUsesAFreeOneAndPlayingItAgainNever() {
        let rome = Self.trip("rom")
        let shelf = FilmTrips([rome])
        var ledger = FreeFilmLedger()
        #expect(ledger.remaining(on: Self.here) == 3)
        do {
            let result = ledger.admit(rome, in: shelf, device: Self.here, purchase: .locked)
            #expect(result == .play(claims: true))
        }
        #expect(ledger.remaining(on: Self.here) == 2)
        for _ in 0..<5 {
            do {
                let result = ledger.admit(rome, in: shelf, device: Self.here, purchase: .locked)
                #expect(result == .play(claims: false))
            }
        }
        #expect(ledger.used(on: Self.here) == 1)
    }

    @Test func theFourthTripShowsThePurchaseSheetAndTheFirstThreeStillPlay() {
        let trips = ["a", "b", "c", "d"].map { Self.trip($0) }
        let shelf = FilmTrips(trips)
        var ledger = Self.played(Array(trips.prefix(3)), among: trips)
        #expect(ledger.remaining(on: Self.here) == 0)
        do {
            let result = ledger.admit(trips[3], in: shelf, device: Self.here, purchase: .locked)
            #expect(result == .unlock)
        }
        #expect(ledger.used(on: Self.here) == 3, "a refused film takes nothing")
        for trip in trips.prefix(3) {
            do {
                let result = ledger.admit(trip, in: shelf, device: Self.here, purchase: .locked)
                #expect(result == .play(claims: false))
            }
        }
    }

    /// B5: sample trips play always and never count, also with no free film left.
    @Test func sampleTripsNeverCount() {
        let sample = Self.trip("beispiel", 14, sample: true)
        let trips = ["a", "b", "c"].map { Self.trip($0) } + [sample]
        var ledger = FreeFilmLedger()
        let shelf = FilmTrips(trips)
        do {
            let result = ledger.admit(sample, in: shelf, device: Self.here, purchase: .locked)
            #expect(result == .play(claims: false))
        }
        #expect(ledger.used(on: Self.here) == 0)
        for trip in trips.prefix(3) { ledger.admit(trip, in: shelf, device: Self.here, purchase: .locked) }
        do {
            let result = ledger.admit(sample, in: shelf, device: Self.here, purchase: .locked)
            #expect(result == .play(claims: false))
        }
        #expect(ledger.used(on: Self.here) == 3)
    }

    /// With the unlock nothing counts; a refund locks again all but the free ones, and the films
    /// played with the unlock took none (they count once played again without it).
    @Test func withTheUnlockNothingCountsAndARefundLocksAllButTheFreeOnes() {
        let trips = ["a", "b", "c", "d", "e"].map { Self.trip($0) }
        let shelf = FilmTrips(trips)
        var ledger = Self.played(Array(trips.prefix(2)), among: trips)
        for trip in trips {
            do {
                let result = ledger.admit(trip, in: shelf, device: Self.here, purchase: .unlocked)
                #expect(result == .play(claims: false))
            }
        }
        #expect(ledger.used(on: Self.here) == 2)
        // Refunded: a and b stay free, one free film is left, then the sheet.
        do {
            let result = ledger.admit(trips[0], in: shelf, device: Self.here, purchase: .locked)
            #expect(result == .play(claims: false))
        }
        do {
            let result = ledger.admit(trips[2], in: shelf, device: Self.here, purchase: .locked)
            #expect(result == .play(claims: true))
        }
        do {
            let result = ledger.admit(trips[3], in: shelf, device: Self.here, purchase: .locked)
            #expect(result == .unlock)
        }
    }

    /// B6: before the first read of the purchase every user looks locked; the sheet never shows
    /// then. A trip that is free or a free film left plays at once.
    @Test func anUnknownPurchaseNeverShowsTheSheet() {
        let trips = ["a", "b", "c", "d"].map { Self.trip($0) }
        let shelf = FilmTrips(trips)
        var ledger = Self.played(Array(trips.prefix(3)), among: trips)
        do {
            let result = ledger.admit(trips[3], in: shelf, device: Self.here, purchase: .unknown)
            #expect(result == .waitForPurchase)
        }
        do {
            let result = ledger.admit(trips[0], in: shelf, device: Self.here, purchase: .unknown)
            #expect(result == .play(claims: false))
        }
        var fresh = FreeFilmLedger()
        do {
            let result = fresh.admit(trips[3], in: shelf, device: Self.here, purchase: .unknown)
            #expect(result == .play(claims: true))
        }
        #expect(PurchaseState(isUnlocked: false, hasRead: false) == .unknown)
        #expect(PurchaseState(isUnlocked: false, hasRead: true) == .locked)
        #expect(PurchaseState(isUnlocked: true, hasRead: false) == .unlocked, "a purchase the app was handed counts at once")
        #expect(PurchaseState(isUnlocked: true, hasRead: true) == .unlocked)
    }

    /// B11: one free film left, two trips started right after each other: only one gets it.
    @Test func twoTripsAtOnceWithOneFreeFilmLeft() {
        let trips = ["a", "b", "c", "d"].map { Self.trip($0) }
        let shelf = FilmTrips(trips)
        var ledger = Self.played(Array(trips.prefix(2)), among: trips)
        let first = ledger.admit(trips[2], in: shelf, device: Self.here, purchase: .locked)
        let second = ledger.admit(trips[3], in: shelf, device: Self.here, purchase: .locked)
        #expect(first == .play(claims: true))
        #expect(second == .unlock)
        #expect(ledger.used(on: Self.here) == 3)
    }

    // MARK: The film offer after the first analysis (A92, B8 no. 1)

    /// For every state the offer never picks a trip that would show the purchase sheet or wait.
    @Test func theOfferNeverPicksALockedTrip() {
        let real = ["a", "b", "c", "d", "e"].map { Self.trip($0) }
        let samples = ["s1", "s2"].map { Self.trip($0, 14, sample: true) }
        let candidateSets: [[FilmTrip]] = [[], samples, real, real.reversed() + samples, samples + real]
        for used in 0...3 {
            let ledger = Self.played(Array(real.prefix(used)), among: real + samples)
            for purchase in [PurchaseState.unknown, .locked, .unlocked] {
                for candidates in candidateSets {
                    let shelf = FilmTrips(real + samples)
                    let offered = FilmGate.offer(candidates, in: shelf, ledger: ledger, device: Self.here, purchase: purchase)
                    if let offered {
                        #expect(FilmGate.decide(offered, in: shelf, ledger: ledger, device: Self.here, purchase: purchase).plays)
                        #expect(offered == candidates.first { FilmGate.decide($0, in: shelf, ledger: ledger, device: Self.here,
                                                                              purchase: purchase).plays })
                    } else {
                        #expect(candidates.allSatisfy { !FilmGate.decide($0, in: shelf, ledger: ledger, device: Self.here,
                                                                          purchase: purchase).plays })
                    }
                }
            }
        }
        // No free film left, nothing bought: only a trip that is free already, or none.
        let full = Self.played(Array(real.prefix(3)), among: real)
        let shelf = FilmTrips(real)
        #expect(FilmGate.offer(Array(real.suffix(2)), in: shelf, ledger: full, device: Self.here, purchase: .locked) == nil)
        #expect(FilmGate.offer([real[4], real[1]], in: shelf, ledger: full, device: Self.here, purchase: .locked) == real[1])
        #expect(FilmGate.offer([], in: shelf, ledger: FreeFilmLedger(), device: Self.here, purchase: .locked) == nil)
    }

    // MARK: Which trip a slot frees (B1, B2)

    /// A slot keeps nothing of the content: the trip's id (a hash) and hashes of photo ids.
    @Test func aSlotKeepsOnlyHashes() throws {
        let rome = Self.trip("rom", 30)
        let ledger = Self.played([rome])
        let slot = try #require(ledger.slots.first)
        #expect(slot.trip == rome.id.rawValue)
        #expect(slot.anchors.count == FreeFilmLedger.anchorCount)
        #expect(slot.anchors.allSatisfy { $0.count == 16 && $0.allSatisfy(\.isHexDigit) })
        let stored = String(decoding: try ledger.stored(), as: UTF8.self)
        #expect(!stored.contains("rom-"), "no photo id in the stored value: \(stored)")
        #expect(slot.device == Self.here)
    }

    /// The anchors are spread evenly over the trip, first and last photo included.
    @Test func theAnchorsAreSpreadOverTheTrip() {
        let photos = (0..<20).map { AssetID("p-\($0)") }
        let picked = FreeFilmLedger.anchors(of: photos)
        #expect(picked == [0, 3, 5, 8, 11, 14, 16, 19].map { FreeFilmLedger.anchor(photos[$0]) })
        #expect(FreeFilmLedger.anchors(of: Array(photos.prefix(3))) == photos.prefix(3).map(FreeFilmLedger.anchor))
        #expect(FreeFilmLedger.anchors(of: [photos[0]]) == [FreeFilmLedger.anchor(photos[0])])
        #expect(FreeFilmLedger.anchors(of: []).isEmpty)
        #expect(Set(FreeFilmLedger.anchors(of: Array(photos.prefix(9)))).count == 8)
    }

    /// A new analysis gives the trip another id (a photo before its first one came in, its first
    /// photo was deleted): the anchors find it, no second film is used.
    @Test func aNewIdAfterANewAnalysisStillPlays() {
        let rome = Self.trip("rom")
        var ledger = Self.played([rome])
        let later = Self.trip("rom", photos: ["rom-early"] + rome.assets.map(\.rawValue))
        #expect(later.id != rome.id)
        do {
            let result = ledger.admit(later, in: FilmTrips([later]), device: Self.here, purchase: .locked)
            #expect(result == .play(claims: false))
        }
        let firstGone = Self.trip("rom", photos: rome.assets.dropFirst().map(\.rawValue))
        do {
            let result = ledger.admit(firstGone, in: FilmTrips([firstGone]), device: Self.here, purchase: .locked)
            #expect(result == .play(claims: false))
        }
        #expect(ledger.used(on: Self.here) == 1)
    }

    /// A new install: only the keychain copy is left, the analysis starts from nothing and gives
    /// every trip the id of its first photo again, also one that carried an older id.
    @Test func aNewInstallFindsThePlayedTripsAgain() throws {
        let rome = Self.trip("rom")
        let carried = Self.trip("lissabon", photos: (0..<12).map { "lis-\($0)" }, id: AlbumistID("carried-over"))
        let played = Self.played([rome, carried])
        var copy = try #require(FreeFilmLedger.read(try played.stored()).value)
        let again = [Self.trip("rom"), Self.trip("lissabon", photos: (0..<12).map { "lis-\($0)" })]
        #expect(again[1].id != carried.id)
        for trip in again {
            do {
                let result = copy.admit(trip, in: FilmTrips(again), device: Self.here, purchase: .locked)
                #expect(result == .play(claims: false))
            }
        }
        #expect(copy.remaining(on: Self.here) == 1)
    }

    /// Split in two halves: both keep half of the anchors and stay free. A small piece that lost
    /// the id and most anchors is a trip of its own.
    @Test func aSplitTripKeepsItsHalvesFree() {
        let trip = Self.trip("reise")
        let names = trip.assets.map(\.rawValue)
        var ledger = Self.played([trip])
        let halves = [Self.trip("x", photos: Array(names[..<10]), id: trip.id), Self.trip("x", photos: Array(names[10...]))]
        for half in halves {
            do {
                let result = ledger.admit(half, in: FilmTrips(halves), device: Self.here, purchase: .locked)
                #expect(result == .play(claims: false))
            }
        }
        let pieces = [Self.trip("x", photos: Array(names[..<15]), id: trip.id), Self.trip("x", photos: Array(names[15...]))]
        do {
            let result = ledger.admit(pieces[0], in: FilmTrips(pieces), device: Self.here, purchase: .locked)
            #expect(result == .play(claims: false))
        }
        do {
            let result = ledger.admit(pieces[1], in: FilmTrips(pieces), device: Self.here, purchase: .locked)
            #expect(result == .play(claims: true))
        }
        #expect(ledger.used(on: Self.here) == 2)
    }

    /// Two trips merged: the new trip holds the played one's anchors and plays, no second film.
    @Test func aMergedTripStaysFreeWithoutASecondFilm() {
        let rome = Self.trip("rom")
        let florence = Self.trip("florenz")
        var ledger = Self.played([rome], among: [rome, florence])
        let merged = Self.trip("x", photos: (rome.assets + florence.assets).map(\.rawValue), id: florence.id)
        do {
            let result = ledger.admit(merged, in: FilmTrips([merged]), device: Self.here, purchase: .locked)
            #expect(result == .play(claims: false))
        }
        #expect(ledger.used(on: Self.here) == 1)
    }

    /// Deleted photos: only the anchors still there count. With every anchor photo deleted the
    /// trip is found by its id alone (a known limit: a new id then makes it a new trip).
    @Test func deletedPhotosCountOnlyTheAnchorsStillThere() {
        let trip = Self.trip("reise")
        let names = trip.assets.map(\.rawValue)
        var ledger = Self.played([trip])
        let rest = Self.trip("x", photos: Array(names[10...]))
        #expect(rest.id != trip.id)
        do {
            let result = ledger.admit(rest, in: FilmTrips([rest]), device: Self.here, purchase: .locked)
            #expect(result == .play(claims: false))
        }
        let anchorPhotos: Set = [0, 3, 5, 8, 11, 14, 16, 19]
        let noAnchors = names.indices.filter { !anchorPhotos.contains($0) }.map { names[$0] }
        let sameID = Self.trip("x", photos: noAnchors, id: trip.id)
        do {
            let result = ledger.admit(sameID, in: FilmTrips([sameID]), device: Self.here, purchase: .locked)
            #expect(result == .play(claims: false))
        }
        let newID = Self.trip("x", photos: noAnchors)
        do {
            let result = ledger.admit(newID, in: FilmTrips([newID]), device: Self.here, purchase: .locked)
            #expect(result == .play(claims: true))
        }
    }

    // MARK: Slots are never given back (B3)

    /// A trip that is gone for a while (another selection of photos, day trips off, access taken
    /// away, an analysis that stopped) keeps its slot used, and plays again when it is back.
    @Test func aTripThatIsGoneForAWhileKeepsItsSlotAndPlaysWhenBack() {
        let trips = ["a", "b", "c", "d"].map { Self.trip($0) }
        var ledger = Self.played([trips[0]], among: trips)
        let without = FilmTrips(Array(trips.dropFirst()))
        #expect(ledger.remaining(on: Self.here) == 2)
        ledger.admit(trips[1], in: without, device: Self.here, purchase: .locked)
        ledger.admit(trips[2], in: without, device: Self.here, purchase: .locked)
        do {
            let result = ledger.admit(trips[3], in: without, device: Self.here, purchase: .locked)
            #expect(result == .unlock)
        }
        do {
            let result = ledger.admit(trips[0], in: FilmTrips(trips), device: Self.here, purchase: .locked)
            #expect(result == .play(claims: false))
        }
        ledger.admit(trips[0], in: FilmTrips([]), device: Self.here, purchase: .locked)
        #expect(ledger.remaining(on: Self.here) == 0, "an empty analysis frees nothing")
    }

    // MARK: A new iPhone (B4)

    /// Set up from a backup, the new iPhone has the count but none of the photo ids: three free
    /// films again. Should the photos keep their ids, the trips played before stay free.
    @Test func aNewIPhoneGetsThreeFreeFilmsAgain() {
        let old = ["a", "b", "c"].map { Self.trip($0) }
        var ledger = Self.played(old)
        #expect(ledger.remaining(on: Self.newPhone) == 3)
        let new = ["x", "y", "z", "w"].map { Self.trip($0) }
        let shelf = FilmTrips(new + old)
        for trip in new.prefix(3) {
            do {
                let result = ledger.admit(trip, in: shelf, device: Self.newPhone, purchase: .locked)
                #expect(result == .play(claims: true))
            }
        }
        do {
            let result = ledger.admit(new[3], in: shelf, device: Self.newPhone, purchase: .locked)
            #expect(result == .unlock)
        }
        do {
            let result = ledger.admit(old[0], in: shelf, device: Self.newPhone, purchase: .locked)
            #expect(result == .play(claims: false))
        }
        #expect(ledger.remaining(on: Self.here) == 0, "the old iPhone's count is unchanged")
        // Its mark unreadable for a moment: every slot counts, nothing is won by it.
        #expect(ledger.used(on: nil) == 6)
        var unmarked = FreeFilmLedger()
        unmarked.admit(new[0], in: shelf, device: nil, purchase: .locked)
        #expect(unmarked.used(on: Self.here) == 1)
        #expect(unmarked.used(on: Self.newPhone) == 1)
    }

    // MARK: Two copies (B8 no. 2)

    @Test func twoCopiesPutTogetherLoseNothingInAnyOrder() {
        let trips = ["a", "b", "c", "d", "e"].map { Self.trip($0) }
        let one = Self.played([trips[0], trips[1]], among: trips)
        let other = Self.played([trips[2], trips[3], trips[4]], among: trips)
        let merged = one.merged(with: other)
        #expect(merged == other.merged(with: one))
        #expect(merged.merged(with: other) == merged)
        #expect(merged.merged(with: merged) == merged)
        #expect(one.merged(with: FreeFilmLedger()) == one)
        #expect(merged.used(on: Self.here) == 5)
        #expect(merged.remaining(on: Self.here) == 0, "more slots than the limit: none left, never below zero")
        var check = merged
        for trip in trips {
            do {
                let result = check.admit(trip, in: FilmTrips(trips), device: Self.here, purchase: .locked)
                #expect(result == .play(claims: false))
            }
        }
    }

    // MARK: Stored form (B8 no. 3, B10)

    @Test func theStoredFormReadsBackAndAnUnreadableOneIsNeverWrittenOver() throws {
        let ledger = Self.played(["a", "b"].map { Self.trip($0) })
        #expect(FreeFilmLedger.read(try ledger.stored()) == .readable(ledger))
        #expect(FreeFilmLedger.read(nil) == .none)
        #expect(FreeFilmLedger.read(nil).mayBeWritten)
        #expect(FreeFilmLedger.read(nil).value == nil)
        let damaged = FreeFilmLedger.read(Data("{\"slots\":".utf8))
        #expect(damaged == .unreadable)
        #expect(!damaged.mayBeWritten)
        #expect(damaged.value == nil, "unreadable counts as no copy, never as a lock")
        let later = FreeFilmLedger.read(Data(#"{"version":2,"slots":[]}"#.utf8))
        #expect(later == .unreadable, "a value of a later version is kept as it is")
        let empty = try #require(FreeFilmLedger.read(Data(#"{"version":1,"slots":[]}"#.utf8)).value)
        #expect(empty.remaining(on: Self.here) == 3)
    }

    // MARK: Random sequences with fixed promises (B8 no. 5)

    /// Plays, new analyses, splits, merges, deleted photos, trips gone and back, purchase, refund
    /// and new installs in random order. The promises: a played trip whose remaining photos are
    /// all in one trip (and one anchor is still there) always plays; without the unlock never more
    /// than three slots; with it, never a sheet; unknown, never a sheet; samples change nothing;
    /// the count never goes down.
    @Test(arguments: 0..<40)
    func randomSequencesKeepThePromises(seed: Int) throws {
        var random = SeededRandom(seed: UInt64(seed) &* 0x9E37_79B9 &+ 17)
        var trips: [FilmTrip] = []
        var hidden: [FilmTrip] = []
        var next = 0
        func newTrip(sample: Bool = false) -> FilmTrip {
            let count = random.int(1, 30)
            let photos = (0..<count).map { _ -> String in
                next += 1
                return "p\(next)"
            }
            return Self.trip("t", photos: photos, sample: sample)
        }
        for _ in 0..<6 { trips.append(newTrip()) }
        trips.append(newTrip(sample: true))
        var ledger = FreeFilmLedger()
        var bought = false
        var purchase = PurchaseState.locked
        var playedPhotos: [[String]] = []
        var lastUsed = 0

        for _ in 0..<80 {
            switch random.int(0, 11) {
            case 0, 1, 2: // play
                guard !trips.isEmpty else { break }
                let trip = trips[random.int(0, trips.count - 1)]
                let before = ledger.used(on: Self.here)
                let decision = ledger.admit(trip, in: FilmTrips(trips), device: Self.here, purchase: purchase)
                if trip.isSample { #expect(decision == .play(claims: false) && ledger.used(on: Self.here) == before) }
                if purchase == .unlocked { #expect(decision == .play(claims: false)) }
                if purchase == .unknown { #expect(decision != .unlock) }
                if decision == .play(claims: true) { playedPhotos.append(trip.assets.map(\.rawValue)) }
            case 3: // a new analysis gives some trips the id of their first photo
                trips = trips.map { random.chance(0.5) ? Self.trip("t", photos: $0.assets.map(\.rawValue), sample: $0.isSample) : $0 }
            case 4: // split, the first part keeps the id
                guard let index = trips.indices.randomElement(using: &random), trips[index].assets.count > 1, !trips[index].isSample else { break }
                let photos = trips[index].assets.map(\.rawValue)
                let cut = random.int(1, photos.count - 1)
                let first = Self.trip("t", photos: Array(photos[..<cut]), id: trips[index].id)
                trips[index] = first
                trips.append(Self.trip("t", photos: Array(photos[cut...])))
            case 5: // merge two trips, keeping the id of one
                guard trips.count > 2 else { break }
                let a = random.int(0, trips.count - 1)
                var b = random.int(0, trips.count - 1)
                if a == b { b = (b + 1) % trips.count }
                guard !trips[a].isSample, !trips[b].isSample else { break }
                let merged = Self.trip("t", photos: (trips[a].assets + trips[b].assets).map(\.rawValue), id: trips[b].id)
                trips = trips.enumerated().filter { $0.offset != a && $0.offset != b }.map(\.element) + [merged]
            case 6: // a photo deleted
                guard let index = trips.indices.randomElement(using: &random), trips[index].assets.count > 1 else { break }
                var photos = trips[index].assets.map(\.rawValue)
                photos.remove(at: random.int(0, photos.count - 1))
                trips[index] = Self.trip("t", photos: photos, id: random.chance(0.5) ? trips[index].id : nil, sample: trips[index].isSample)
            case 7: // gone for a while, or back
                if !hidden.isEmpty, random.chance(0.6) {
                    trips.append(hidden.removeLast())
                } else if let index = trips.indices.randomElement(using: &random) {
                    hidden.append(trips.remove(at: index))
                }
            case 8: // bought, or refunded
                bought.toggle()
                purchase = bought ? .unlocked : .locked
            case 9: // a new install: the keychain copy, ids from the first photo, the purchase unread
                ledger = try #require(FreeFilmLedger.read(try ledger.stored()).value)
                trips = trips.map { Self.trip("t", photos: $0.assets.map(\.rawValue), sample: $0.isSample) }
                purchase = .unknown
            case 10: // the purchase is read
                purchase = bought ? .unlocked : .locked
            default: // a new trip
                trips.append(newTrip())
            }

            let shelf = FilmTrips(trips)
            let used = ledger.used(on: Self.here)
            #expect(used >= lastUsed, "the count never goes down")
            lastUsed = used
            #expect(used <= FreeFilmLedger.limit, "never more than three free films")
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
            for trip in trips {
                let decision = FilmGate.decide(trip, in: shelf, ledger: ledger, device: Self.here, purchase: purchase)
                if purchase == .unlocked || trip.isSample { #expect(decision == .play(claims: false)) }
                if purchase == .unknown { #expect(decision != .unlock) }
            }
        }
    }

    // MARK: Big libraries

    /// "Noch N" and the decision without a wait also with 3,000 and 10,000 photos in trips.
    @Test(arguments: [3_000, 10_000])
    func aBigLibraryDecidesWithoutAWait(photos: Int) {
        let trips = (0..<(photos / 50)).map { index in Self.trip("t\(index)", photos: (0..<50).map { "t\(index)-\($0)" }) }
        var ledger = Self.played(Array(trips.prefix(2)), among: trips)
        let clock = ContinuousClock()
        let took = clock.measure {
            let shelf = FilmTrips(trips)
            for trip in trips { _ = FilmGate.decide(trip, in: shelf, ledger: ledger, device: Self.here, purchase: .locked) }
            _ = FilmGate.offer(trips.reversed(), in: shelf, ledger: ledger, device: Self.here, purchase: .locked)
            ledger.admit(trips[trips.count - 1], in: shelf, device: Self.here, purchase: .locked)
        }
        #expect(ledger.remaining(on: Self.here) == 0)
        #expect(TimingLimit.holds(took, under: .milliseconds(500), "free films for \(photos) photos"))
    }
}

/// B5: what makes a trip a sample trip.
@Suite("Sample trips never use a free film (B5)")
struct SampleTripTests {
    static let specs = SampleLibrary.specs()

    @Test func aTripOfSamplePhotosIsASampleTripWithoutTheWrittenDownList() throws {
        let rome = Self.specs.prefix(14).map { SampleLibrary.Seen(filename: $0.filename, created: $0.date) }
        #expect(SampleLibrary.isSampleTrip(rome))
        #expect(!SampleLibrary.isSampleTrip([]))
    }

    @Test func oneOwnPhotoMakesItTheUsersTrip() throws {
        let spec = try #require(Self.specs.first)
        let sample = SampleLibrary.Seen(filename: spec.filename, created: spec.date)
        let own = SampleLibrary.Seen(filename: "IMG_0001.HEIC", created: spec.date)
        #expect(!SampleLibrary.isSampleTrip([sample, own]))
        let similarName = SampleLibrary.Seen(filename: spec.filename.replacingOccurrences(of: ".jpg", with: " 2.jpg"), created: spec.date)
        #expect(!SampleLibrary.isSampleTrip([sample, similarName]))
        let otherDate = SampleLibrary.Seen(filename: spec.filename, created: spec.date.addingTimeInterval(60))
        #expect(!SampleLibrary.isSampleTrip([otherDate]))
        #expect(!SampleLibrary.isSampleTrip([SampleLibrary.Seen(filename: nil, created: spec.date)]))
    }

    /// The quick test by date: a sample photo's date within the second passes, anything else not.
    @Test func theQuickTestByDate() throws {
        for spec in Self.specs {
            #expect(SampleLibrary.mayBeSample(created: spec.date))
            #expect(SampleLibrary.mayBeSample(created: spec.date.addingTimeInterval(0.6)))
            #expect(SampleLibrary.mayBeSample(created: spec.date.addingTimeInterval(-0.6)))
        }
        let spec = try #require(Self.specs.first)
        #expect(!SampleLibrary.mayBeSample(created: nil))
        #expect(!SampleLibrary.mayBeSample(created: Date(timeIntervalSince1970: 0)))
        let times = Set(Self.specs.map { $0.date.timeIntervalSinceReferenceDate })
        let off = spec.date.addingTimeInterval(1.5)
        #expect(SampleLibrary.mayBeSample(created: off) == times.contains { abs($0 - off.timeIntervalSinceReferenceDate) < 1 })
        // Every sample photo passes the quick test; a photo that fails it is never a sample photo.
        for spec in Self.specs {
            let seen = SampleLibrary.Seen(filename: spec.filename, created: spec.date)
            #expect(!SampleLibrary.isSample(seen) || SampleLibrary.mayBeSample(created: seen.created))
        }
    }
}
