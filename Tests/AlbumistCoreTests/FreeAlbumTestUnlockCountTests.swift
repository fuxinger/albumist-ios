import Foundation
import Testing
@testable import AlbumistCore

/// Albums made while the gates are open count as after the purchase (Fuchs' test unlock, E30-86; Fable 17.12.2026, M2):
/// a finished plan counts its albums whatever the gates said, so the switch „Vollversion (Test)“ does not leave the free
/// albums as they were. That is the safe way round: an album counted then can be added to later for free, and its undo
/// gives it back; switched off, a new album asks for the purchase once the free ones are used. The gate's side
/// (`Purchases` with the switch) is `PurchasesTestUnlockTests` on the Mac.
@Suite("Test unlock: albums made with the gates open count as after the purchase")
struct FreeAlbumTestUnlockCountTests {
    static let limit = 10

    @Test func albumsMadeWhileUnlockedCountAndStayFreeToExtend() {
        var ledger = FreeAlbumLedger()
        ledger.record(plan: AlbumistID("earlier"), albums: 4)
        #expect(ledger.remaining(limit: Self.limit) == 6)
        let made = FreeAlbumUse(albums: Set((1...20).map { "album\($0)" }))
        // The switch on: the purchase reads unlocked, so twenty albums run although six are left, and they count.
        #expect(ledger.decide(made, limit: Self.limit, purchase: .unlocked) == .runs)
        let counted = ledger.record(plan: AlbumistID("switch"), use: made)
        #expect(counted)
        #expect(ledger.used == 24)
        // The switch off: nothing is left for a new album, a counted one still takes photos for free.
        #expect(ledger.remaining(limit: Self.limit) == 0)
        #expect(ledger.decide(FreeAlbumUse(new: 1), limit: Self.limit, purchase: .locked) == .unlock)
        #expect(ledger.decide(FreeAlbumUse(albums: ["album1"]), limit: Self.limit, purchase: .locked) == .runs)
        // Their undo gives them back: the six free albums are there again.
        let givenBack = ledger.giveBack(plan: AlbumistID("switch"), albums: 20)
        #expect(givenBack)
        #expect(ledger.used == 4 && ledger.remaining(limit: Self.limit) == 6)
    }
}
