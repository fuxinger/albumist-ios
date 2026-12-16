import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// E30-21 (decision Fuchs 1.12.2026): without the unlock the first three trips played as a film are
/// free, for good; the sample trips never count. The rules after the second review of the plan
/// (Fable 2.12.2026, B1–B11; `sortly-review/uebergabe/kauf.md`): a slot keeps the trip's id and
/// anchors, never its content; slots are never given back; three purchase states; one step to
/// decide and take. Which trip a slot frees: `FreeFilmRecognitionTests`; random sequences:
/// `FreeFilmHistoryTests`.
@Suite("Free films (E30-21)")
struct FreeFilmsTests: FilmFixtures {
    // MARK: The count

    @Test func theFirstFilmUsesAFreeOneAndPlayingItAgainNever() {
        let rome = Self.trip("rom")
        let shelf = FilmTrips([rome])
        var ledger = FreeFilmLedger()
        #expect(ledger.remaining(on: Self.here) == 3)
        let first = ledger.taps([rome], in: shelf)
        #expect(first == [.play(claims: true)])
        #expect(ledger.remaining(on: Self.here) == 2)
        let again = ledger.taps(Array(repeating: rome, count: 5), in: shelf)
        #expect(again == Self.each(.play(claims: false), 5))
        #expect(ledger.used(on: Self.here) == 1)
    }

    @Test func theFourthTripShowsThePurchaseSheetAndTheFirstThreeStillPlay() {
        let trips = ["a", "b", "c", "d"].map { Self.trip($0) }
        let shelf = FilmTrips(trips)
        var ledger = Self.played(Array(trips.prefix(3)), among: trips)
        #expect(ledger.remaining(on: Self.here) == 0)
        let fourth = ledger.taps([trips[3]], in: shelf)
        #expect(fourth == [.unlock])
        #expect(ledger.used(on: Self.here) == 3, "a refused film takes nothing")
        let firstThree = ledger.taps(Array(trips.prefix(3)), in: shelf)
        #expect(firstThree == Self.each(.play(claims: false), 3))
    }

    /// B5: sample trips play always and never count, also with no free film left.
    @Test func sampleTripsNeverCount() {
        let sample = Self.trip("beispiel", 14, sample: true)
        let trips = ["a", "b", "c"].map { Self.trip($0) } + [sample]
        let shelf = FilmTrips(trips)
        var ledger = FreeFilmLedger()
        let first = ledger.taps([sample], in: shelf)
        #expect(first == [.play(claims: false)])
        #expect(ledger.used(on: Self.here) == 0)
        let then = ledger.taps(Array(trips.prefix(3)) + [sample], in: shelf)
        #expect(then == Self.each(.play(claims: true), 3) + [.play(claims: false)])
        #expect(ledger.used(on: Self.here) == 3)
    }

    /// With the unlock nothing counts; a refund locks again all but the free ones, and the films
    /// played with the unlock took none (they count once played again without it).
    @Test func withTheUnlockNothingCountsAndARefundLocksAllButTheFreeOnes() {
        let trips = ["a", "b", "c", "d", "e"].map { Self.trip($0) }
        let shelf = FilmTrips(trips)
        var ledger = Self.played(Array(trips.prefix(2)), among: trips)
        let bought = ledger.taps(trips, in: shelf, purchase: .unlocked)
        #expect(bought == Self.each(.play(claims: false), 5))
        #expect(ledger.used(on: Self.here) == 2)
        // Refunded: a and b stay free, one free film is left, then the sheet.
        let refunded = ledger.taps([trips[0], trips[2], trips[3]], in: shelf)
        #expect(refunded == [.play(claims: false), .play(claims: true), .unlock])
    }

    /// B6: before the first read of the purchase every user looks locked; the sheet never shows
    /// then. A trip that is free or a free film left plays at once.
    @Test func anUnknownPurchaseNeverShowsTheSheet() {
        let trips = ["a", "b", "c", "d"].map { Self.trip($0) }
        let shelf = FilmTrips(trips)
        var ledger = Self.played(Array(trips.prefix(3)), among: trips)
        let unknown = ledger.taps([trips[3], trips[0]], in: shelf, purchase: .unknown)
        #expect(unknown == [.waitForPurchase, .play(claims: false)])
        var fresh = FreeFilmLedger()
        let first = fresh.taps([trips[3]], in: shelf, purchase: .unknown)
        #expect(first == [.play(claims: true)])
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
        let both = ledger.taps([trips[2], trips[3]], in: shelf)
        #expect(both == [.play(claims: true), .unlock])
        #expect(ledger.used(on: Self.here) == 3)
    }

    // MARK: The film offer after the first analysis (A92, B8 no. 1)

    /// For every state the offer never picks a trip that would show the purchase sheet or wait.
    @Test func theOfferNeverPicksALockedTrip() {
        let real = ["a", "b", "c", "d", "e"].map { Self.trip($0) }
        let samples = ["s1", "s2"].map { Self.trip($0, 14, sample: true) }
        let candidateSets: [[FilmTrip]] = [[], samples, real, real.reversed() + samples, samples + real]
        let shelf = FilmTrips(real + samples)
        for used in 0...3 {
            let ledger = Self.played(Array(real.prefix(used)), among: real + samples)
            for purchase in [PurchaseState.unknown, .locked, .unlocked] {
                func plays(_ trip: FilmTrip) -> Bool {
                    FilmGate.decide(trip, in: shelf, ledger: ledger, device: Self.here, purchase: purchase).plays
                }
                for candidates in candidateSets {
                    let offered = FilmGate.offer(candidates, in: shelf, ledger: ledger, device: Self.here, purchase: purchase)
                    #expect(offered == candidates.first(where: plays), "the first trip that plays, or none")
                    #expect(offered.map(plays) ?? true)
                }
            }
        }
        // Written out. No free film left, nothing bought: only a trip that is free already, a
        // sample trip, or none; unknown: no offer that would wait; bought: the first.
        let full = Self.played(Array(real.prefix(3)), among: real)
        func offer(_ candidates: [FilmTrip], _ ledger: FreeFilmLedger, _ purchase: PurchaseState = .locked) -> FilmTrip? {
            FilmGate.offer(candidates, in: shelf, ledger: ledger, device: Self.here, purchase: purchase)
        }
        #expect(offer(Array(real.suffix(2)), full) == nil)
        #expect(offer([real[4], real[1]], full) == real[1])
        #expect(offer([real[4]] + samples, full) == samples[0])
        #expect(offer([real[4]], full, .unknown) == nil)
        #expect(offer([real[4]], full, .unlocked) == real[4])
        #expect(offer([real[4]], Self.played([real[0]], among: real)) == real[4])
        #expect(offer([], FreeFilmLedger()) == nil)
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
        let all = check.taps(trips, in: FilmTrips(trips))
        #expect(all == Self.each(.play(claims: false), 5))
    }

    /// The same slot in both copies keeps the anchors of both.
    @Test func theSameSlotInTwoCopiesKeepsTheAnchorsOfBoth() {
        let one = FreeFilmLedger(slots: [.init(trip: "t", anchors: ["a", "b"], device: Self.here)])
        let other = FreeFilmLedger(slots: [.init(trip: "t", anchors: ["c"], device: Self.here)])
        #expect(one.merged(with: other).slots == [.init(trip: "t", anchors: ["a", "b", "c"], device: Self.here)])
    }

    /// K6: a copy written while the mark could not be read has the trip without a mark; put
    /// together with the copy that has it with a mark, the trip uses one free film, in any order.
    @Test func aSlotWithoutAMarkAndTheSameWithAMarkCountOnce() {
        let rome = Self.trip("rom")
        var unmarked = FreeFilmLedger()
        unmarked.admit(rome, in: FilmTrips([rome]), device: nil, purchase: .locked)
        let marked = Self.played([rome])
        let merged = unmarked.merged(with: marked)
        #expect(merged == marked.merged(with: unmarked))
        #expect(merged.slots.count == 1 && merged.slots.first?.device == nil)
        #expect(merged.used(on: Self.here) == 1 && merged.used(on: Self.newPhone) == 1)
        let slots: [FreeFilmLedger.Slot] = [.init(trip: "t", anchors: ["a"], device: nil), .init(trip: "t", anchors: ["b"], device: ""),
                                            .init(trip: "t", anchors: ["c"], device: "d")]
        #expect(FreeFilmLedger(slots: slots) == FreeFilmLedger(slots: slots.reversed()))
        #expect(FreeFilmLedger(slots: slots).slots == [.init(trip: "t", anchors: ["a", "b", "c"], device: nil)])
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
        #expect(later == .laterVersion, "a value of a later version is kept as it is")
        let empty = try #require(FreeFilmLedger.read(Data(#"{"version":1,"slots":[]}"#.utf8)).value)
        #expect(empty.remaining(on: Self.here) == 3)
        let unsorted = #"{"version":1,"slots":[{"trip":"t","anchors":["b","a","a"],"device":"d"}]}"#
        #expect(FreeFilmLedger.read(Data(unsorted.utf8)).value?.slots.first?.anchors == ["a", "b"], "read in the same form as made")
    }

    // MARK: Big libraries

    /// "Noch N" and the decision without a wait also with 3,000, 10,000 and 50,000 photos in trips.
    @Test(arguments: [3_000, 10_000, 50_000])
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
