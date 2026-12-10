import Foundation
import Testing
@testable import AlbumistCore

/// The free films on a trip's "Film abspielen" on the start page (draft 1 of A95, E30-21; `FilmGate.badge`): the line
/// under the big trip's button, and the lock exactly where a tap shows the purchase sheet; nothing for a buyer, nothing
/// while the purchase is not read.
@Suite("Free films: the lock and the line on the start page")
struct FilmBadgeTests: FilmFixtures {
    static let trips = ["a", "b", "c", "d"].map { trip($0) }
    static let shelf = FilmTrips(trips)

    static func badge(_ trip: FilmTrip, _ ledger: FreeFilmLedger, purchase: PurchaseState = .locked, offer: Bool = false,
                      device: String? = FilmDevice.here) -> FilmBadge {
        FilmGate.badge(trip, in: shelf, ledger: ledger, device: device, purchase: purchase, offer: offer)
    }

    @Test func theLineSaysHowManyFilmsAreLeftAndTheOfferThatTheFirstThreeAreFree() {
        let fresh = FreeFilmLedger()
        #expect(Self.badge(Self.trips[0], fresh, offer: true) == .firstFilmsFree)
        #expect(Self.badge(Self.trips[0], fresh) == .freeLeft(3))
        let one = Self.played([Self.trips[0]], among: Self.trips)
        #expect(Self.badge(Self.trips[1], one) == .freeLeft(2))
        // A new install that found a film used in the keychain: the offer says how many are left, not "the first 3".
        #expect(Self.badge(Self.trips[1], one, offer: true) == .freeLeft(2))
        #expect(Self.badge(Self.trips[0], one) == .freeLeft(2), "a trip that played free still says how many are left")
    }

    @Test func theLockShowsExactlyWhereATapShowsThePurchaseSheet() {
        let used = Self.played(Array(Self.trips.prefix(3)), among: Self.trips)
        let sample = Self.trip("beispiel", 14, sample: true)
        for trip in Self.trips + [sample] {
            let badge = Self.badge(trip, used)
            let tap = FilmGate.decide(trip, in: Self.shelf, ledger: used, device: Self.here, purchase: .locked)
            #expect(badge.isLocked == (tap == .unlock), "\(trip.id.rawValue): \(badge) \(tap)")
        }
        #expect(Self.badge(Self.trips[3], used) == .locked)
        #expect(Self.badge(Self.trips[0], used) == .nothing, "played free before: no lock, no line")
        #expect(Self.badge(sample, used) == .nothing, "a sample trip never counts")
        // The offer never shows with no free film left (`FilmGate.mayOffer`); should it, the lock still holds.
        #expect(Self.badge(Self.trips[3], used, offer: true) == .locked)
    }

    @Test func aBuyerAndAPurchaseNotReadSeeNothing() {
        let used = Self.played(Array(Self.trips.prefix(3)), among: Self.trips)
        for purchase in [PurchaseState.unlocked, .unknown] {
            for ledger in [FreeFilmLedger(), used] {
                for trip in Self.trips {
                    #expect(Self.badge(trip, ledger, purchase: purchase) == .nothing)
                    #expect(Self.badge(trip, ledger, purchase: purchase, offer: true) == .nothing)
                }
            }
        }
    }

    /// A new iPhone has three free films of its own (E30-28 (3)); an unread mark counts every iPhone's films (K6).
    @Test func aNewIPhoneHasItsOwnLineAndAnUnreadMarkTheLock() {
        let used = Self.played(Array(Self.trips.prefix(3)), among: Self.trips)
        #expect(Self.badge(Self.trips[3], used, device: Self.newPhone) == .freeLeft(3))
        #expect(Self.badge(Self.trips[3], used, device: nil) == .locked)
    }
}
