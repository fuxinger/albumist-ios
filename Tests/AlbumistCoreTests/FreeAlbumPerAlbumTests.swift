import Foundation
import Testing
@testable import AlbumistCore

/// The free albums counted per album, not per plan (second review of the purchase plan, Fable
/// 2.12.2026, B7): an album that three plans extend used three of the ten free albums, so with
/// ten used no photo could go into a free album any more. With E30-23 (every trip an album of its
/// own, countries as folders) new photos extend trip albums again and again, so this is counted
/// once per album now.
@Suite("Free albums per album (B7, E30-23)")
struct FreeAlbumPerAlbumTests {
    static let done = StepState.succeeded(createdID: nil, verifiedAt: Date(timeIntervalSince1970: 1))

    static func plan(_ id: String, _ steps: [PlanStep], resolved: [String: CollectionID] = [:],
                     retried: Set<CollectionID>? = nil) -> ChangePlan {
        var plan = ChangePlan(id: AlbumistID(id), createdAt: Date(), confirmedAt: Date(), status: .completed, baseline: [:],
                              baselineCollectionIDs: [], steps: steps, conflicts: [], notes: [], resolvedKeys: resolved)
        plan.albumsFromRetriedPlan = retried
        return plan
    }

    /// A plan that makes `album` (its id once made) and fills it.
    static func making(_ id: String, _ album: String, state: StepState = done) -> ChangePlan {
        plan(id, [PlanStep(id: "\(id)-0", operation: .createAlbum(key: "k", title: "Rom 2024", parent: .topLevel), sourceID: nil,
                           state: .succeeded(createdID: CollectionID(album), verifiedAt: Date(timeIntervalSince1970: 1))),
                  PlanStep(id: "\(id)-1", operation: .addAssets(album: .planned("k"), assets: ["a", "b"]), sourceID: nil, state: state)])
    }

    /// A plan that adds photos to the existing `album`.
    static func extending(_ id: String, _ album: String, state: StepState = done) -> ChangePlan {
        plan(id, [PlanStep(id: "\(id)-0", operation: .addAssets(album: .existing(CollectionID(album)), assets: [AssetID("\(id)-x")]),
                           sourceID: nil, state: state)])
    }

    static func counted(_ plans: [ChangePlan]) -> FreeAlbumLedger {
        var ledger = FreeAlbumLedger()
        for plan in plans { ledger.record(plan: plan.id, use: plan.freeAlbums(applied: true)) }
        return ledger
    }

    @Test func theSameAlbumInThreePlansCountsOnce() {
        let plans = [Self.making("p1", "rom"), Self.extending("p2", "rom"), Self.extending("p3", "rom")]
        var ledger = FreeAlbumLedger()
        for plan in plans {
            #expect(ledger.cost(of: plan.freeAlbums(applied: false)) == (plan.id.rawValue == "p1" ? 1 : 0))
            ledger.record(plan: plan.id, use: plan.freeAlbums(applied: true))
            #expect(ledger.used == 1)
        }
        #expect(ledger.remaining(limit: 10) == 9)
        do {
            let result = ledger.record(plan: AlbumistID("p2"), use: plans[1].freeAlbums(applied: true))
            #expect(!result, "counting again changes nothing")
        }
    }

    /// An undo takes out only its own plan; the album counts until no plan holds it, in every order.
    @Test(arguments: [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]])
    func undoInEveryOrder(order: [Int]) {
        let plans = [Self.making("p1", "rom"), Self.extending("p2", "rom"), Self.extending("p3", "rom")]
        var ledger = Self.counted(plans)
        for (step, index) in order.enumerated() {
            do {
                let result = ledger.giveBack(plan: plans[index].id, albums: plans[index].freeAlbumUse(applied: true))
                #expect(result)
            }
            #expect(ledger.used == (step == 2 ? 0 : 1))
            do {
                let result = ledger.giveBack(plan: plans[index].id, albums: 1)
                #expect(!result, "once per plan")
            }
        }
        #expect(ledger.albums.isEmpty)
        do {
            let result = ledger.record(plan: plans[0].id, use: plans[0].freeAlbums(applied: true))
            #expect(!result, "a plan given back never counts again")
        }
    }

    /// E30-23: a country is a folder, every trip an album of its own. Folders never count; each
    /// trip album counts once; new photos in a counted trip album cost nothing.
    @Test func foldersNeverCountAndEachTripAlbumOnce() {
        let first = Self.plan("first", [
            PlanStep(id: "0", operation: .createFolder(key: "italien", title: "Italien", parent: .topLevel), sourceID: nil,
                     state: .succeeded(createdID: "folder-italien", verifiedAt: Date())),
            PlanStep(id: "1", operation: .createAlbum(key: "rom", title: "Rom 2024", parent: .planned("italien")), sourceID: nil,
                     state: .succeeded(createdID: "album-rom", verifiedAt: Date())),
            PlanStep(id: "2", operation: .createAlbum(key: "florenz", title: "Florenz 2025", parent: .planned("italien")), sourceID: nil,
                     state: .succeeded(createdID: "album-florenz", verifiedAt: Date())),
            PlanStep(id: "3", operation: .addAssets(album: .planned("rom"), assets: ["r1"]), sourceID: nil, state: Self.done),
            PlanStep(id: "4", operation: .addAssets(album: .planned("florenz"), assets: ["f1"]), sourceID: nil, state: Self.done),
            PlanStep(id: "5", operation: .moveCollection("album-alt", from: nil, to: .planned("italien")), sourceID: nil, state: Self.done),
            PlanStep(id: "6", operation: .renameCollection("album-alt", from: "Alt", to: "Italien alt"), sourceID: nil, state: Self.done),
        ], resolved: ["italien": "folder-italien", "rom": "album-rom", "florenz": "album-florenz"])
        #expect(first.freeAlbums(applied: false) == FreeAlbumUse(albums: [], new: 2))
        #expect(first.freeAlbums(applied: true) == FreeAlbumUse(albums: ["album-rom", "album-florenz"]))
        var ledger = FreeAlbumLedger()
        ledger.record(plan: first.id, use: first.freeAlbums(applied: true))
        #expect(ledger.used == 2)
        let newPhotos = Self.extending("later", "album-rom")
        #expect(ledger.cost(of: newPhotos.freeAlbums(applied: false)) == 0)
        ledger.record(plan: newPhotos.id, use: newPhotos.freeAlbums(applied: true))
        #expect(ledger.used == 2)
    }

    /// At the limit: adding to a counted album still runs, a new album or an uncounted one not.
    @Test func atTheLimitOnlyCountedAlbumsCanBeFilled() {
        let plans = (0..<10).map { Self.making("p\($0)", "album-\($0)") }
        let ledger = Self.counted(plans)
        #expect(ledger.used == 10)
        #expect(ledger.allows(Self.extending("more", "album-3").freeAlbums(applied: false), limit: 10, unlocked: false))
        #expect(!ledger.allows(Self.extending("other", "users-own").freeAlbums(applied: false), limit: 10, unlocked: false))
        #expect(!ledger.allows(Self.making("new", "x").freeAlbums(applied: false), limit: 10, unlocked: false))
        #expect(ledger.allows(Self.making("new", "x").freeAlbums(applied: false), limit: 10, unlocked: true))
        let nine = Self.counted(Array(plans.prefix(9)))
        let mixed = FreeAlbumUse(albums: ["album-0", "album-1"], new: 1)
        #expect(nine.cost(of: mixed) == 1)
        #expect(nine.allows(mixed, limit: 10, unlocked: false), "exactly at the limit")
        #expect(!nine.allows(FreeAlbumUse(albums: ["album-0"], new: 2), limit: 10, unlocked: false))
        #expect(nine.allows(FreeAlbumUse(), limit: 10, unlocked: false), "a plan that costs nothing always runs")
    }

    /// The user defaults and the keychain copy put together: in any order, twice is once, a
    /// plan given back in either copy stays given back.
    @Test func twoCopiesPutTogether() {
        var one = Self.counted([Self.making("p1", "rom"), Self.extending("p2", "rom")])
        let other = Self.counted([Self.making("p1", "rom"), Self.extending("p3", "rom"), Self.making("p4", "paris")])
        one.giveBack(plan: AlbumistID("p1"), albums: 1)
        let merged = one.merged(with: other)
        #expect(merged == other.merged(with: one))
        #expect(merged.merged(with: merged) == merged)
        #expect(merged.merged(with: one) == merged)
        #expect(merged.albums == ["rom": ["p2", "p3"], "paris": ["p4"]])
        #expect(merged.used == 2)
        #expect(merged.returned == ["p1"])
        var everything = merged
        for plan in ["p2", "p3", "p4"] { everything.giveBack(plan: AlbumistID(plan), albums: 1) }
        #expect(everything.used == 0)
        #expect(everything.merged(with: other).used == 0, "a copy that still counts them brings nothing back")
    }

    /// The value as the version before wrote it reads as it was: its plans keep their number per
    /// plan, are never counted again per album, and are given back per plan.
    @Test func aValueOfTheVersionBeforeReadsAsItWas() throws {
        let before = #"{"legacyUsed":1,"byPlan":{"old":3},"returned":[],"legacyCounted":2,"legacyReturned":{"x":1}}"#
        var ledger = try JSONDecoder().decode(FreeAlbumLedger.self, from: Data(before.utf8))
        #expect(ledger.used == 4)
        #expect(ledger.albums.isEmpty)
        do {
            let result = ledger.record(plan: AlbumistID("old"), use: FreeAlbumUse(albums: ["rom"]))
            #expect(!result, "never raised")
        }
        #expect(ledger.used == 4)
        ledger.record(plan: AlbumistID("new"), use: FreeAlbumUse(albums: ["rom"]))
        #expect(ledger.used == 5)
        do {
            let result = ledger.giveBack(plan: AlbumistID("old"), albums: 3)
            #expect(result)
        }
        #expect(ledger.used == 2)
        #expect(FreeAlbumLedger.read(Data(before.utf8)).value?.used == 4)
    }

    @Test func theStoredFormReadsBackAndALaterOneIsKept() throws {
        var ledger = Self.counted([Self.making("p1", "rom"), Self.extending("p2", "rom"), Self.making("p3", "paris")])
        ledger.giveBack(plan: AlbumistID("p3"), albums: 1)
        let data = try JSONEncoder().encode(ledger)
        #expect(FreeAlbumLedger.read(data) == .readable(ledger))
        let text = try #require(String(bytes: data, encoding: .utf8))
        #expect(text.contains(#""version":2"#), "\(text)")
        // A later version is kept as it is (Fable B10): no copy, never written over.
        let later = text.replacingOccurrences(of: #""version":2"#, with: #""version":3"#)
        #expect(FreeAlbumLedger.read(Data(later.utf8)) == .laterVersion)
        #expect(!FreeAlbumLedger.read(Data(later.utf8)).mayBeWritten)
        #expect(FreeAlbumLedger.read(Data("[]".utf8)) == .unreadable)
        #expect(FreeAlbumLedger.read(nil) == .none)
    }

    /// "Erneut versuchen": the albums of the first run were counted with it, and the retry never
    /// holds them (Fable K1: the undo of the first run deletes the album the retry filled too, as
    /// the same change). An album the retry makes itself is its own.
    @Test func aRetryNeverHoldsTheAlbumsOfItsFirstRun() {
        let first = Self.making("first", "rom")
        let retry = Self.plan("retry", [
            PlanStep(id: "0", operation: .addAssets(album: .existing("rom"), assets: ["c"]), sourceID: nil, state: Self.done),
            PlanStep(id: "1", operation: .createAlbum(key: "p", title: "Paris", parent: .topLevel), sourceID: nil,
                     state: .succeeded(createdID: "paris", verifiedAt: Date(timeIntervalSince1970: 1))),
        ], retried: ["rom"])
        var ledger = Self.counted([first])
        #expect(retry.freeAlbums(applied: false) == FreeAlbumUse(new: 1))
        #expect(retry.freeAlbums(applied: true) == FreeAlbumUse(albums: ["paris"]))
        ledger.record(plan: retry.id, use: retry.freeAlbums(applied: true))
        #expect(ledger.used == 2)
        ledger.giveBack(plan: first.id, albums: 1)
        #expect(ledger.used == 1, "Rom is gone with the undo of the first run")
        ledger.giveBack(plan: retry.id, albums: 1)
        #expect(ledger.used == 0)
    }

    /// At launch, plans the store shows as taken back leave their albums, also per album.
    @Test func theLaunchSettlesUndonePlansPerAlbum() {
        var ledger = Self.counted([Self.making("p1", "rom"), Self.extending("p2", "rom"), Self.making("p3", "paris")])
        do {
            let result = ledger.settleUndone([AlbumistID("p1"), AlbumistID("p3"), AlbumistID("never")])
            #expect(result)
        }
        #expect(ledger.used == 1)
        #expect(ledger.returned == ["p1", "p3"])
        do {
            let result = ledger.settleUndone([AlbumistID("p1")])
            #expect(!result)
        }
    }

    /// An interrupted plan holds its albums back until it is counted; once counted per album its
    /// reservation holds nothing.
    @Test func aReservationOfACountedPlanHoldsNothing() {
        var ledger = FreeAlbumLedger()
        #expect(ledger.remaining(limit: 10, reserved: [AlbumistID("p1"): 2]) == 8)
        ledger.record(plan: AlbumistID("p1"), use: FreeAlbumUse(albums: ["a", "b"]))
        #expect(ledger.remaining(limit: 10, reserved: [AlbumistID("p1"): 2]) == 8)
        ledger.giveBack(plan: AlbumistID("p1"), albums: 2)
        #expect(ledger.remaining(limit: 10, reserved: [AlbumistID("p1"): 2]) == 10)
    }

    /// What a plan touches is what the count per plan counted: the per-album count changes only
    /// what is counted twice.
    @Test func aPlanTouchesWhatItCountedPerPlan() {
        var record = ExecutionRecord()
        record.media["e0"] = ["x"]
        var partly = Self.plan("partly", [
            PlanStep(id: "e0", operation: .addAssets(album: .existing("users"), assets: ["x", "y"]), sourceID: nil,
                     state: .failed(reason: "y missing")),
            PlanStep(id: "e1", operation: .addAssets(album: .existing("other"), assets: ["z"]), sourceID: nil, state: .failed(reason: "z")),
            PlanStep(id: "n0", operation: .createAlbum(key: "n", title: "Neu", parent: .topLevel), sourceID: nil,
                     state: .failed(reason: "checked later")),
        ], resolved: ["n": "made-but-unchecked"])
        partly.record = record
        let plans = [Self.making("p1", "rom"), Self.extending("p2", "rom"), partly,
                     Self.plan("none", [PlanStep(id: "0", operation: .createAlbum(key: "k", title: "X", parent: .topLevel), sourceID: nil,
                                                 state: .failed(reason: "no"))])]
        for plan in plans {
            for applied in [false, true] {
                #expect(plan.freeAlbums(applied: applied).count == plan.freeAlbumUse(applied: applied), "\(plan.id) \(applied)")
            }
        }
        #expect(partly.freeAlbums(applied: true).albums == ["users", "made-but-unchecked"])
    }
}

/// A101 I-13: "Preis wird geladen …" stood for good when the App Store handed out no product.
@Suite("Unlock button without a price for long (I-13)")
struct UnlockButtonFallbackTests {
    @Test func afterTheWaitTheButtonSaysItIsNotAvailableAndATapLoadsAgain() {
        let limit = Double(PurchaseRules.priceWaitLimit)
        #expect(limit < 10, "no display stands still for more than 10 seconds")
        #expect(PurchaseRules.unlockButton(hasPrice: false, isPurchasing: false, waitedForPrice: limit - 0.1) == .loadingPrice)
        let fallback = PurchaseRules.unlockButton(hasPrice: false, isPurchasing: false, waitedForPrice: limit)
        #expect(fallback == .unavailable)
        #expect(fallback.isEnabled)
        #expect(fallback.tapLoadsPrice)
        #expect(!PurchaseRules.UnlockButton.buy.tapLoadsPrice)
        #expect(!PurchaseRules.UnlockButton.loadingPrice.tapLoadsPrice)
        // A price that comes late buys; a purchase in progress stays a purchase in progress.
        #expect(PurchaseRules.unlockButton(hasPrice: true, isPurchasing: false, waitedForPrice: 600) == .buy)
        #expect(PurchaseRules.unlockButton(hasPrice: false, isPurchasing: true, waitedForPrice: 600) == .purchasing)
        #expect(PurchaseRules.unlockButton(hasPrice: false, isPurchasing: false) == .loadingPrice)
    }
}
