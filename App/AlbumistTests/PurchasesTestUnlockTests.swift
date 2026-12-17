import Foundation
import Testing
import AlbumistCore
@testable import Albumist

/// The test unlock of Fuchs' own builds (Fuchs 17.12.2026, E30-86, `TestUnlockStore`): while its switch is on, every gate of
/// `Purchases` lets films and albums through as after the purchase; it buys nothing and `isUnlocked` stays what StoreKit
/// said; films take no free film, albums made meanwhile count as after the purchase; switched off, the gates are as before,
/// at once, and the diagnosis report names the real purchase state beside the switch. Where the switch sits and that UI
/// runs and this host never read it: `TestUnlockSourceTests` (Linux); that no build for testers holds it:
/// `test_hidden_switches.py`. A break it catches: a gate that does not ask the switch (the purchase sheet in Fuchs' build),
/// or a switch that stays on after he switched it off.
@Suite("Test unlock: the gates open while the switch is on, and only then")
@MainActor
struct PurchasesTestUnlockTests {
    /// The switch as a test sets it.
    final class Switch {
        var isOn: Bool

        init(_ isOn: Bool) {
            self.isOn = isOn
        }
    }

    func freshDefaults() -> UserDefaults {
        let suite = "albumist.tests.testUnlock.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    /// A purchase read as not bought on the iPhone "here", the ten free albums used, asking `the` switch.
    func purchases(_ the: Switch) -> Purchases {
        let purchases = Purchases(defaults: freshDefaults(), deviceMark: { "here" }, testUnlock: { the.isOn })
        purchases.assumeEntitlementsRead()
        purchases.recordUsage(plan: AlbumistID("earlier"), albums: Purchases.freeAlbumLimit)
        return purchases
    }

    static func trip(_ name: String) -> FilmTrip {
        let photos = (0..<12).map { AssetID("\(name)-\($0)") }
        return FilmTrip(id: .stable("trip", photos[0].rawValue), assets: photos)
    }

    @Test func onEveryGateOpensAndNothingIsBought() async {
        let the = Switch(true)
        let purchases = purchases(the)
        await purchases.ready()
        #expect(purchases.purchaseState == .unlocked)
        #expect(purchases.testUnlocked && !purchases.isUnlocked)
        let use = FreeAlbumUse(new: 3)
        #expect(purchases.decide(use) == .runs && purchases.allows(use) && purchases.allows(albums: 3))
        #expect(purchases.remainingFreeAlbums == 0 && purchases.albumsUsed == Purchases.freeAlbumLimit)
        // Four trips, more than the three free films: each plays, and none takes a free film.
        let trips = (1...4).map { Self.trip("trip\($0)") }
        let shelf = FilmTrips(trips)
        for trip in trips {
            #expect(purchases.filmDecision(trip, in: shelf) == .play(claims: false))
            #expect(purchases.claimFilm(trip, in: shelf) == .play(claims: false))
        }
        #expect(purchases.remainingFreeFilms == FreeFilmLedger.limit)
        // The report keeps the real state (Fable 17.12.2026, M3): read, not bought, and the switch beside it.
        #expect(purchases.diagnosticLine.hasPrefix("purchase not bought, test switch on (gates open), "), "\(purchases.diagnosticLine)")
    }

    @Test func offTheGatesAreAsBeforeAtOnce() async {
        let the = Switch(false)
        let purchases = purchases(the)
        await purchases.ready()
        let use = FreeAlbumUse(new: 1)
        #expect(purchases.purchaseState == .locked && !purchases.testUnlocked)
        #expect(purchases.decide(use) == .unlock && !purchases.allows(albums: 1))
        #expect(purchases.diagnosticLine.hasPrefix("purchase not bought, "), "\(purchases.diagnosticLine)")
        the.isOn = true
        #expect(purchases.purchaseState == .unlocked && purchases.decide(use) == .runs)
        #expect(purchases.diagnosticLine.hasPrefix("purchase not bought, test switch on (gates open), "), "\(purchases.diagnosticLine)")
        the.isOn = false
        #expect(purchases.purchaseState == .locked && purchases.decide(use) == .unlock && !purchases.allows(albums: 1))
    }

    @Test func albumsMadeWithTheSwitchOnCountAsAfterThePurchase() async {
        // A finished plan counts its albums whatever the gates said (Fable 17.12.2026, M2): made while the switch is on,
        // they count as after the purchase. Switched off, no free album is left for a new one, the counted albums still
        // take photos for free, and their undo gives them back.
        let the = Switch(true)
        let purchases = Purchases(defaults: freshDefaults(), deviceMark: { "here" }, testUnlock: { the.isOn })
        purchases.assumeEntitlementsRead()
        purchases.recordUsage(plan: AlbumistID("earlier"), albums: 4)
        await purchases.ready()
        let made = FreeAlbumUse(albums: Set((1...20).map { "album\($0)" }))
        #expect(purchases.decide(made) == .runs)
        purchases.recordUsage(plan: AlbumistID("switch"), use: made)
        #expect(purchases.albumsUsed == 24)
        the.isOn = false
        #expect(purchases.remainingFreeAlbums == 0 && purchases.decide(FreeAlbumUse(new: 1)) == .unlock)
        #expect(purchases.decide(FreeAlbumUse(albums: ["album1"])) == .runs)
        purchases.returnUsage(plan: AlbumistID("switch"), albums: 20)
        #expect(purchases.albumsUsed == 4 && purchases.remainingFreeAlbums == Purchases.freeAlbumLimit - 4)
    }

    @Test func withoutASwitchNothingChanges() async {
        // The UI runs' and the unit tests' purchases have none: as before E30-86.
        let purchases = Purchases(defaults: freshDefaults(), deviceMark: { "here" })
        purchases.assumeEntitlementsRead()
        purchases.recordUsage(plan: AlbumistID("earlier"), albums: Purchases.freeAlbumLimit)
        await purchases.ready()
        #expect(!purchases.testUnlocked && purchases.purchaseState == .locked)
        #expect(purchases.decide(FreeAlbumUse(new: 1)) == .unlock)
    }

    @Test func theHostOfTheseTestsNeverReadsTheStoredSwitch() {
        // The unit tests' host (and every UI run) keeps the switch off and never writes it (`TestUnlockStore`).
        #expect(Purchases.hostsUnitTests)
        #expect(!TestUnlockStore.shared.isOn)
        // Whatever a normal start on this simulator once kept stays as it was (Fable 17.12.2026, K3).
        let kept = UserDefaults.standard.object(forKey: TestUnlockStore.key) as? Bool
        TestUnlockStore.shared.isOn = true
        #expect(UserDefaults.standard.object(forKey: TestUnlockStore.key) as? Bool == kept)
        TestUnlockStore.shared.isOn = false
    }
}
