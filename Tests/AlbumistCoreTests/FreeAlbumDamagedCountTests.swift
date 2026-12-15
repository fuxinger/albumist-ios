import Foundation
import Testing
@testable import AlbumistCore

/// BEFUNDE Z197 (second review of Z195): the free-album count is the app's own value (UserDefaults and a copy in the
/// keychain, put together with `merged`), but a damaged count in it (`Int.max`, below 0) neither ends the app, as an
/// overflowing `+` or `-` did wherever the count was read (start page, settings, before a plan, diagnostic report), nor
/// frees albums beyond the limit. The counts the app writes add up as before (the other free-album tests).
@Suite("Free albums: a damaged count")
struct FreeAlbumDamagedCountTests {
    static let limit = 10

    /// As the app reads it from its storage (`FreeAlbumLedger.read`).
    static func stored(_ json: String) throws -> FreeAlbumLedger {
        try #require(FreeAlbumLedger.read(Data(json.utf8)).value, "\(json)")
    }

    /// A huge count is used up, as one up to `Int.max` was before: the unlock is needed for a new album, extending a
    /// counted album still costs nothing, and nothing overflows.
    @Test func aHugeCountIsUsedUpAndEndsNothing() throws {
        let ledger = try Self.stored(#"{"version":2,"byPlan":{"a":\#(Int.max),"b":1},"returned":[],"legacyUsed":0,"albums":{"rom":["p1"]}}"#)
        #expect(ledger.used == Int.max)
        #expect(ledger.remaining(limit: Self.limit) == 0)
        #expect(!ledger.allows(FreeAlbumUse(new: 1), limit: Self.limit, unlocked: false))
        #expect(ledger.allows(FreeAlbumUse(new: 1), limit: Self.limit, unlocked: true))
        #expect(ledger.decide(FreeAlbumUse(new: 1), limit: Self.limit, purchase: .locked) == .unlock)
        #expect(ledger.decide(FreeAlbumUse(new: 1), limit: Self.limit, purchase: .unknown) == .waitForPurchase)
        #expect(ledger.allows(FreeAlbumUse(albums: ["rom"]), limit: Self.limit, unlocked: false))
        #expect(!ledger.allows(albums: 1, limit: Self.limit, unlocked: false))
    }

    /// The older total (counted before the count per album) and its give-backs: below 0, past `Int.max` or given back
    /// past it, nothing overflows, and what is left of it is never below 0.
    @Test func aDamagedOlderTotalEndsNothing() throws {
        let low = try Self.stored(#"{"byPlan":{},"returned":[],"legacyUsed":0,"legacyCounted":\#(Int.min),"legacyReturned":{"x":1}}"#)
        #expect(low.legacyLeft == 0 && low.used == 0)
        #expect(low.remaining(limit: Self.limit) == Self.limit)
        let givenBack = try Self.stored(#"{"byPlan":{},"returned":[],"legacyUsed":0,"legacyCounted":3,"legacyReturned":{"x":\#(Int.max),"y":5}}"#)
        #expect(givenBack.legacyLeft == 0 && givenBack.used == 0)
        let high = try Self.stored(#"{"byPlan":{"a":2},"returned":[],"legacyUsed":0,"legacyCounted":\#(Int.max),"legacyReturned":{}}"#)
        #expect(high.legacyLeft == Int.max && high.used == Int.max)
        #expect(high.remaining(limit: Self.limit) == 0)
    }

    /// A count below 0 counts as 0: it never frees albums beyond the limit (before, a stored -5 gave five more).
    @Test func aCountBelowZeroNeverFreesMoreThanTheLimit() throws {
        let ledger = try Self.stored(#"{"byPlan":{"a":-5,"b":2},"returned":[],"legacyUsed":-3}"#)
        #expect(ledger.legacyLeft == 0)
        #expect(ledger.used == 2)
        #expect(ledger.remaining(limit: Self.limit) == 8)
        #expect(ledger.remaining(limit: Self.limit, reserved: [AlbumistID("p"): -4]) == 8)
        #expect(ledger.allows(albums: 8, limit: Self.limit, unlocked: false))
        #expect(!ledger.allows(albums: 9, limit: Self.limit, unlocked: false))
    }

    /// What an interrupted plan holds back is part of the same sum: a huge one ends nothing, a valid one counts as before.
    @Test func aHugeReservationEndsNothing() throws {
        let ledger = try Self.stored(#"{"byPlan":{"a":3},"returned":[],"legacyUsed":0}"#)
        #expect(ledger.remaining(limit: Self.limit, reserved: [AlbumistID("p"): Int.max, AlbumistID("q"): 5]) == 0)
        #expect(ledger.remaining(limit: Self.limit, reserved: [AlbumistID("p"): 4]) == 3)
        #expect(ledger.remaining(limit: Self.limit, reserved: [AlbumistID("a"): Int.max]) == 7, "a counted plan holds nothing")
    }

    /// A damaged copy put together with a valid one, a give-back, written and read again: nothing overflows on the way.
    @Test func aDamagedCopyPutTogetherAndWrittenBackEndsNothing() throws {
        let damaged = try Self.stored(#"{"byPlan":{"a":\#(Int.max)},"returned":[],"legacyUsed":0,"legacyCounted":\#(Int.min),"legacyReturned":{"x":1}}"#)
        let valid = try Self.stored(#"{"version":2,"byPlan":{},"returned":[],"legacyUsed":0,"albums":{"rom":["p1"]}}"#)
        var both = damaged.merged(with: valid)
        #expect(both.used == Int.max)
        let gaveBack = both.giveBack(plan: AlbumistID("p1"), albums: 1)
        #expect(gaveBack)
        #expect(both.used == Int.max)
        let back = try #require(FreeAlbumLedger.read(JSONEncoder().encode(both)).value)
        #expect(back == both)
        #expect(back.used == Int.max)
    }

    /// The second run right after (a finalization runs again after a crash, second review Fable M1): on a damaged count
    /// a second give-back or record changes nothing, and a give-back below 0 gives nothing back and takes nothing.
    @Test func aSecondRunOnADamagedCountChangesNothing() throws {
        let damaged = #"{"byPlan":{"a":\#(Int.max)},"returned":[],"legacyUsed":0,"legacyCounted":\#(Int.max),"legacyReturned":{"x":-2}}"#
        var ledger = try Self.stored(damaged)
        #expect(ledger.legacyLeft == Int.max && ledger.used == Int.max)
        let first = ledger.giveBack(plan: AlbumistID("old"), albums: 3)
        let second = ledger.giveBack(plan: AlbumistID("old"), albums: 3)
        #expect(first && !second)
        #expect(ledger.legacyReturned["old"] == 3 && ledger.legacyLeft == Int.max - 3)
        let counted = ledger.record(plan: AlbumistID("p"), use: FreeAlbumUse(new: 2))
        let countedAgain = ledger.record(plan: AlbumistID("p"), use: FreeAlbumUse(new: 2))
        #expect(counted && !countedAgain)
        #expect(ledger.used == Int.max)
        #expect(ledger.remaining(limit: Self.limit) == 0)
        let lowGiveBack = try Self.stored(#"{"byPlan":{},"returned":[],"legacyUsed":0,"legacyCounted":5,"legacyReturned":{"x":-2,"y":3}}"#)
        #expect(lowGiveBack.legacyLeft == 2)
    }

    /// The counts the app writes add up as before: the sum of plain counts is the plain sum.
    @Test func theCountsTheAppWritesAddUpAsBefore() {
        #expect(FreeAlbumLedger.total([]) == 0)
        #expect(FreeAlbumLedger.total([3, 4, 0]) == 7)
        #expect(FreeAlbumLedger.total([-2, 4]) == 4)
        #expect(FreeAlbumLedger.total([Int.max, 1]) == Int.max)
        let ledger = FreeAlbumLedger(legacyUsed: 4, byPlan: ["old": 3], legacyReturned: ["x": 1], albums: ["rom": ["p1"], "paris": ["p2"]])
        #expect(ledger.legacyLeft == 3 && ledger.used == 8)
        #expect(ledger.remaining(limit: Self.limit) == 2)
        #expect(ledger.remaining(limit: Self.limit, reserved: [AlbumistID("p9"): 1]) == 1)
        #expect(ledger.remaining(limit: Self.limit, reserved: [AlbumistID("p9"): 5]) == 0)
    }

    /// BEFUNDE Z213: the rule for the largest number, at its edges. `Int.max` stored, or counts that add up to exactly
    /// `Int.max` (also with the albums), cannot be the app's: damaged, like a true overflow. One below is not, and neither
    /// is a large count a paid user can reach. The numbers the app counts with stay as they were.
    @Test func theRuleForTheLargestNumberAtItsEdges() {
        #expect(FreeAlbumLedger(legacyUsed: Int.max).looksDamaged)
        #expect(FreeAlbumLedger(byPlan: ["a": Int.max - 2, "b": 2]).looksDamaged)
        #expect(FreeAlbumLedger(byPlan: ["a": Int.max, "b": 1]).looksDamaged)
        #expect(FreeAlbumLedger(byPlan: ["a": Int.max - 1], albums: ["x": ["p"]]).looksDamaged)

        #expect(!FreeAlbumLedger(legacyUsed: Int.max - 1).looksDamaged)
        #expect(!FreeAlbumLedger(byPlan: ["a": Int.max - 3, "b": 2]).looksDamaged)
        #expect(!FreeAlbumLedger(byPlan: ["a": Int.max - 2], albums: ["x": ["p"]]).looksDamaged)
        #expect(!FreeAlbumLedger(startingWithUsed: 1_000_000).looksDamaged)

        #expect(FreeAlbumLedger(byPlan: ["a": Int.max - 2, "b": 2]).used == Int.max)
        #expect(FreeAlbumLedger(byPlan: ["a": Int.max - 3, "b": 2]).used == Int.max - 1)
        #expect(FreeAlbumLedger(byPlan: ["a": Int.max - 2, "b": 2]).remaining(limit: Self.limit) == 0)
    }

    /// BEFUNDE Z198: `used` shows a damaged count as 0 or as `Int.max`, like any other number, so the diagnostic report
    /// names it (`looksDamaged`, `Purchases.diagnosticLine`): a count below 0 or counts adding up to `Int.max`, in any
    /// part of the count the app uses. The counts the app writes (counted, given back, a set start) never look damaged.
    /// Put together with a valid copy, an older total below 0 is repaired (the larger one counts) and no longer named
    /// (second check of Z198, K1).
    @Test func aDamagedCountIsToldApart() throws {
        #expect(FreeAlbumLedger(byPlan: ["a": -5, "b": 2]).looksDamaged)
        #expect(FreeAlbumLedger(byPlan: ["a": Int.max - 1], albums: ["x": ["p"], "y": ["p"]]).looksDamaged)
        #expect(!FreeAlbumLedger(legacyUsed: -3).merged(with: FreeAlbumLedger()).looksDamaged)
        #expect(FreeAlbumLedger(byPlan: ["a": -5]).merged(with: FreeAlbumLedger()).looksDamaged)
        #expect(FreeAlbumLedger(legacyUsed: -3).looksDamaged)
        #expect(FreeAlbumLedger(legacyUsed: 3, legacyReturned: ["x": -1]).looksDamaged)
        #expect(FreeAlbumLedger(byPlan: ["a": Int.max]).looksDamaged)
        #expect(FreeAlbumLedger(byPlan: ["a": Int.max - 1, "b": 1]).looksDamaged)
        #expect(FreeAlbumLedger(legacyUsed: 3, legacyReturned: ["x": Int.max]).looksDamaged)
        #expect(try Self.stored(#"{"byPlan":{"a":\#(Int.max),"b":1},"returned":[],"legacyUsed":0}"#).looksDamaged)
        #expect(try Self.stored(#"{"byPlan":{},"returned":[],"legacyUsed":0,"legacyCounted":\#(Int.min),"legacyReturned":{}}"#).looksDamaged)

        #expect(!FreeAlbumLedger().looksDamaged)
        #expect(!FreeAlbumLedger(startingWithUsed: Self.limit).looksDamaged)
        #expect(!FreeAlbumLedger(legacyUsed: 4, byPlan: ["old": 3], legacyReturned: ["x": 1], albums: ["rom": ["p1"]]).looksDamaged)
        var written = FreeAlbumLedger(legacyUsed: 3)
        written.record(plan: AlbumistID("p1"), use: FreeAlbumUse(new: 2))
        written.record(plan: AlbumistID("p2"), albums: 1)
        written.giveBack(plan: AlbumistID("p1"), albums: 2)
        #expect(!written.looksDamaged)
        #expect(!written.merged(with: FreeAlbumLedger(startingWithUsed: 2)).looksDamaged)
    }
}
