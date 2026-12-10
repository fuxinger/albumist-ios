import Foundation
import Testing
@testable import AlbumistCore

/// E30-28 (1), Fuchs 2.12.2026: a free film counts after about ten seconds of real playing, not at the tap. The film
/// decides at its start (`FilmGate.decide`) and takes its slot only once `FilmWatchClock` is due
/// (`FreeFilmLedger.admit`). Pauses and the background do not count; closing, an app switch, locking or a crash before
/// then use nothing; a film played again never takes a second slot.
@Suite("Free film counts after ten seconds (E30-28)")
struct FilmWatchClockTests: FilmFixtures {
    // MARK: The clock

    @Test func aFilmIsDueAfterTenSecondsOfPlayingNotBefore() {
        var clock = FilmWatchClock()
        clock.play(at: 100)
        #expect(!clock.isDue(at: 109.9))
        #expect(clock.isDue(at: 110))
        #expect(clock.played(at: 104) == 4)
        #expect(clock.remaining(at: 104) == 6)
        #expect(clock.remaining(at: 130) == 0)
    }

    @Test func pausesAndTheBackgroundDoNotCount() {
        var clock = FilmWatchClock()
        clock.play(at: 0)
        clock.stop(at: 4) // paused
        #expect(!clock.isDue(at: 500), "standing still for minutes adds nothing")
        clock.play(at: 500)
        clock.stop(at: 503) // the app went to the background
        clock.play(at: 900) // back on screen, the user plays on
        #expect(clock.played(at: 902) == 9)
        #expect(!clock.isDue(at: 902.9))
        #expect(clock.isDue(at: 903))
    }

    @Test func aFilmClosedOrLeftBeforeTenSecondsIsNeverDue() {
        var clock = FilmWatchClock()
        clock.play(at: 10)
        clock.stop(at: 19.5) // closed, another app, the iPhone locked
        #expect(!clock.isDue(at: 10_000))
        #expect(clock.played(at: 10_000) == 9.5)
        #expect(!clock.isPlaying)
    }

    @Test func aClockThatNeverPlayedIsNeverDue() {
        let clock = FilmWatchClock()
        #expect(!clock.isDue(at: 1_000_000))
        #expect(clock.played(at: 50) == 0)
        #expect(clock.remaining(at: 50) == FilmWatchClock.claimAfter)
    }

    @Test func playOrStopTwiceInARowChangesNothing() {
        var clock = FilmWatchClock()
        clock.play(at: 0)
        clock.play(at: 5) // a second "plays" keeps the first start
        #expect(clock.played(at: 6) == 6)
        clock.stop(at: 6)
        clock.stop(at: 8) // a second "stands still" adds nothing
        #expect(clock.playedBefore == 6)
        #expect(clock.played(at: 100) == 6)
    }

    @Test func aClockThatGoesBackTakesNothingAwayAndAddsNothing() {
        var clock = FilmWatchClock()
        clock.play(at: 50)
        #expect(clock.played(at: 40) == 0)
        clock.stop(at: 30)
        #expect(clock.playedBefore == 0)
        clock.play(at: 60)
        clock.stop(at: 66)
        #expect(clock.playedBefore == 6)
        clock.play(at: 70)
        #expect(clock.played(at: 65) == 6, "never less than before")
    }

    @Test func aFilmPlayedToItsEndBeforeTenSecondsCountsToo() {
        var clock = FilmWatchClock()
        clock.play(at: 0)
        clock.stop(at: 7)
        #expect(!clock.isDue(at: 7))
        #expect(clock.isDue(at: 7, finished: true))
    }

    @Test func aRestartBeginsWithANewClockSoNothingCarriesOver() {
        var before = FilmWatchClock()
        before.play(at: 0)
        // The app is ended at 9 s (a crash, swiped away): nothing was saved, the next start has a clock of its own.
        let after = FilmWatchClock()
        #expect(!after.isDue(at: 9))
        #expect(after.played(at: 9) == 0)
        #expect(before.isDue(at: 10), "only the film that kept playing gets there")
    }

    // MARK: Decided at the start, taken after ten seconds

    @Test func theSlotIsTakenOnlyWhenTheClockIsDue() {
        let rome = Self.trip("rom")
        let shelf = FilmTrips([rome])
        var ledger = FreeFilmLedger()
        // The tap: the film plays and will take a free one; nothing is taken yet.
        #expect(FilmGate.decide(rome, in: shelf, ledger: ledger, device: Self.here, purchase: .locked) == .play(claims: true))
        #expect(ledger.used(on: Self.here) == 0)
        var clock = FilmWatchClock()
        clock.play(at: 0)
        #expect(!clock.isDue(at: 9))
        #expect(ledger.remaining(on: Self.here) == 3, "a mis-tap closed at 9 s costs nothing")
        // Ten seconds of playing: now the slot is taken (and saved by the app at once).
        #expect(clock.isDue(at: 10))
        let taken = ledger.admit(rome, in: shelf, device: Self.here, purchase: .locked)
        #expect(taken == .play(claims: true))
        #expect(ledger.remaining(on: Self.here) == 2)
        // Played again, even for minutes: the trip holds its slot and takes no second one.
        let again = ledger.admit(rome, in: shelf, device: Self.here, purchase: .locked)
        #expect(again == .play(claims: false))
        #expect(ledger.used(on: Self.here) == 1)
    }

    @Test func manyMisTapsBelowTenSecondsLeaveAllThreeFreeFilms() {
        let trips = ["a", "b", "c", "d", "e"].map { Self.trip($0) }
        let shelf = FilmTrips(trips)
        let ledger = FreeFilmLedger()
        for trip in trips {
            // Each one starts and is closed after a few seconds: decided, never taken.
            #expect(FilmGate.decide(trip, in: shelf, ledger: ledger, device: Self.here, purchase: .locked) == .play(claims: true))
        }
        #expect(ledger.remaining(on: Self.here) == 3)
    }

    @Test func aFilmWhoseSlotIsGoneByTenSecondsPlaysOnWithoutTakingOne() {
        // Started with one free film left; meanwhile a copy from the keychain brought three used slots of this
        // iPhone (another install wrote them). At ten seconds `admit` takes nothing: the film plays to its end,
        // without the purchase sheet (decided 2.12.2026, in the user's favour); the next tap decides as usual.
        let trips = ["a", "b", "c", "d"].map { Self.trip($0) }
        let shelf = FilmTrips(trips)
        var ledger = Self.played(Array(trips.prefix(2)), among: trips)
        #expect(FilmGate.decide(trips[3], in: shelf, ledger: ledger, device: Self.here, purchase: .locked) == .play(claims: true))
        ledger = ledger.merged(with: Self.played([trips[2]], among: trips))
        let atTen = ledger.admit(trips[3], in: shelf, device: Self.here, purchase: .locked)
        #expect(atTen == .unlock)
        #expect(ledger.used(on: Self.here) == 3, "nothing taken")
        let next = ledger.admit(trips[3], in: shelf, device: Self.here, purchase: .locked)
        #expect(next == .unlock)
    }

    @Test func withTheUnlockOrASampleTripTheClockTakesNothing() {
        let rome = Self.trip("rom")
        let sample = Self.trip("sample", sample: true)
        let shelf = FilmTrips([rome, sample])
        var ledger = FreeFilmLedger()
        let bought = ledger.admit(rome, in: shelf, device: Self.here, purchase: .unlocked)
        let samplePlayed = ledger.admit(sample, in: shelf, device: Self.here, purchase: .locked)
        #expect(bought == .play(claims: false))
        #expect(samplePlayed == .play(claims: false))
        #expect(ledger.used(on: Self.here) == 0)
    }

    @Test func aSetStartUsesFilmsOnEveryIPhoneAndFreesNoTrip() {
        // UI runs with `-AlbumistUITestFreeFilmsLeft 1` start with two free films used (`init(startingWithUsed:)`).
        let trips = ["a", "b"].map { Self.trip($0) }
        let shelf = FilmTrips(trips)
        var ledger = FreeFilmLedger(startingWithUsed: 2)
        #expect(ledger.remaining(on: Self.here) == 1)
        #expect(ledger.remaining(on: Self.newPhone) == 1, "counted on every iPhone")
        #expect(ledger.remaining(on: nil) == 1)
        #expect(!ledger.frees(trips[0], in: shelf), "no anchors and a key no trip has")
        let taps = ledger.taps(trips, in: shelf)
        #expect(taps == [.play(claims: true), .unlock])
        #expect(FreeFilmLedger(startingWithUsed: 0) == FreeFilmLedger())
        #expect(FreeFilmLedger(startingWithUsed: -1) == FreeFilmLedger())
        #expect(FreeFilmLedger(startingWithUsed: 5).remaining(on: Self.here) == 0)
    }
}
