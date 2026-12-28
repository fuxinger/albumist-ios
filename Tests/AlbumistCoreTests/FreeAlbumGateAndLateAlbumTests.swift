import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Audit 9.12.2026 (BEFUNDE Z127), with the purchase screens of E30-21: the album gate never shows the purchase sheet
/// while the purchase is not read yet (KAUF-02), an album that landed late counts exactly once (KAUF-05), and a refund
/// takes one rule everywhere, with "Kauf wiederherstellen" asking afresh (KAUF-01).
@Suite("Free albums: gate, late album, restore (audit 9.12.)")
struct FreeAlbumGateAndLateAlbumTests {
    let unlock = "app.albumist.ios.unlock"
    let done = StepState.succeeded(createdID: nil, verifiedAt: Date())

    // MARK: KAUF-02: the gate waits for the purchase read

    @Test func aPlanThatFitsRunsWhateverThePurchaseState() {
        let ledger = FreeAlbumLedger(startingWithUsed: 8)
        let two = FreeAlbumUse(new: 2)
        for state in [PurchaseState.unknown, .locked, .unlocked] {
            #expect(ledger.decide(two, limit: 10, purchase: state) == .runs, "\(state)")
        }
    }

    @Test func aPlanThatDoesNotFitWaitsWhileThePurchaseIsUnknownNeverTheSheet() {
        let ledger = FreeAlbumLedger(startingWithUsed: 9)
        let two = FreeAlbumUse(new: 2)
        #expect(ledger.decide(two, limit: 10, purchase: .unknown) == .waitForPurchase)
        #expect(ledger.decide(two, limit: 10, purchase: .locked) == .unlock)
        #expect(ledger.decide(two, limit: 10, purchase: .unlocked) == .runs)
    }

    @Test func addingToCountedAlbumsCostsNothingAndNeverWaits() {
        var full = FreeAlbumLedger()
        let rome = full.record(plan: AlbumistID("first"), use: FreeAlbumUse(albums: ["rom"]))
        let more = full.record(plan: AlbumistID("more"), use: FreeAlbumUse(albums: Set((1...9).map { "album-\($0)" })))
        #expect(rome && more)
        #expect(full.used == 10)
        let fillRome = FreeAlbumUse(albums: ["rom"])
        #expect(full.cost(of: fillRome) == 0)
        for state in [PurchaseState.unknown, .locked] {
            #expect(full.decide(fillRome, limit: 10, purchase: state) == .runs, "\(state)")
        }
        #expect(full.decide(FreeAlbumUse(new: 1), limit: 10, purchase: .locked) == .unlock)
    }

    @Test func theSameAlbumExtendedByTwoPlansCountsOnce() {
        var ledger = FreeAlbumLedger()
        let first = ledger.record(plan: AlbumistID("plan-1"), use: FreeAlbumUse(albums: ["rom"]))
        let second = ledger.record(plan: AlbumistID("plan-2"), use: FreeAlbumUse(albums: ["rom"]))
        #expect(first && second)
        #expect(ledger.used == 1)
        #expect(ledger.remaining(limit: 10) == 9)
    }

    // MARK: KAUF-05: an album that landed late counts once

    /// "So lassen" after Photos gave no answer to a create: the album's id is on record and the album lands later.
    func keptWithALateAlbum(resolved: [String: CollectionID] = [:]) -> ChangePlan {
        let left = StepState.skipped(reason: StepState.leftByUserReason)
        var plan = ChangePlan(id: AlbumistID("first"), createdAt: Date(), confirmedAt: Date(), status: .completedWithErrors,
                              baseline: [:], baselineCollectionIDs: [], steps: [
                                  PlanStep(id: "0", operation: .createAlbum(key: "A", title: "Reise", parent: .topLevel),
                                           sourceID: AlbumistID("r"), state: left),
                                  PlanStep(id: "1", operation: .addAssets(album: .planned("A"), assets: ["x", "y"]),
                                           sourceID: AlbumistID("r"), state: left),
                              ], conflicts: [], notes: [], resolvedKeys: resolved)
        plan.record = ExecutionRecord()
        plan.record?.maybeCreated["A"] = "late-1"
        plan.record?.maybeCreatedAt["A"] = Date().addingTimeInterval(-60)
        return plan
    }

    @Test func anAlbumThatLandedAfterSoLassenCountsOnceWithTheRetryThatFillsIt() async throws {
        let kept = keptWithALateAlbum()
        // The first run counted nothing: Photos confirmed no album.
        #expect(kept.freeAlbums(applied: true) == FreeAlbumUse())
        let lib = InMemoryPhotoLibrary(assets: ["x", "y"], collections: [CollectionSnapshot(id: "late-1", title: "Reise")])
        var retry = try #require(RetryPlanner().retryPlan(for: kept, current: try await lib.currentInventory(), id: AlbumistID("retry")))
        #expect(retry.steps.map(\.operation) == [.addAssets(album: .existing("late-1"), assets: ["x", "y"])])
        #expect(retry.freeAlbumUse(applied: false) == 1, "filling an album no plan counted uses one free album")
        retry.status = .confirmed
        retry.confirmedAt = Date()
        let ran = try await ChangeExecutor(library: lib, store: InMemoryPlanStore()).execute(retry)
        #expect(ran.status == .completed)
        #expect(ran.freeAlbums(applied: true) == FreeAlbumUse(albums: ["late-1"]))
        var ledger = FreeAlbumLedger()
        _ = ledger.record(plan: kept.id, use: kept.freeAlbums(applied: true))
        _ = ledger.record(plan: ran.id, use: ran.freeAlbums(applied: true))
        #expect(ledger.used == 1, "once, never twice, never not at all")
        // The older count per plan says the same.
        #expect(ran.freeAlbumUse(applied: true) == 1)
    }

    @Test func anAlbumTheFirstRunAlreadyHadCountsOnlyWithTheFirstRun() async throws {
        // The album landed before "So lassen" and the first run has it written down: it counted it.
        let kept = keptWithALateAlbum(resolved: ["A": "late-1"])
        #expect(kept.freeAlbums(applied: true) == FreeAlbumUse(albums: ["late-1"]))
        let lib = InMemoryPhotoLibrary(assets: ["x", "y"], collections: [CollectionSnapshot(id: "late-1", title: "Reise")])
        let retry = try #require(RetryPlanner().retryPlan(for: kept, current: try await lib.currentInventory(), id: AlbumistID("retry")))
        #expect(retry.albumsFromRetriedPlan?.contains("late-1") == true)
        #expect(retry.freeAlbumUse(applied: false) == 0)
        #expect(retry.freeAlbums(applied: false).count == 0)
        #expect(FreeAlbumLedger().cost(of: retry.freeAlbums(applied: false)) == 0, "until the first run gives it back")
    }

    // MARK: KAUF-01: one rule for a refund, "Kauf wiederherstellen" asks afresh

    @Test func anUpdateWithoutTheRefundNeverUnlocksARefundedPurchaseAgain() {
        var known = PurchaseRules.SessionKnowledge()
        let bought = known.saw(transactionID: 7, productID: unlock, isRevoked: false, unlockProductID: unlock)
        let refunded = known.saw(transactionID: 7, productID: unlock, isRevoked: true, unlockProductID: unlock)
        // Apple does not say in which order the updates come: a late one without the refund does not unlock.
        let late = known.saw(transactionID: 7, productID: unlock, isRevoked: false, unlockProductID: unlock)
        #expect(bought)
        #expect(!refunded)
        #expect(!late)
        let other = known.saw(transactionID: 8, productID: "app.albumist.ios.other", isRevoked: false, unlockProductID: unlock)
        #expect(!other)
        let newPurchase = known.saw(transactionID: 9, productID: unlock, isRevoked: false, unlockProductID: unlock)
        #expect(newPurchase, "a new purchase of the unlock always unlocks")
    }

    @Test func restoreUnlocksARefundAppleTookBackAndLocksOneStillInForce() {
        typealias Entry = PurchaseRules.Entitlement
        var known = PurchaseRules.SessionKnowledge()
        known.saw(transactionID: 7, productID: unlock, isRevoked: false, unlockProductID: unlock)
        known.saw(transactionID: 7, productID: unlock, isRevoked: true, unlockProductID: unlock)
        // Apple took the refund back: StoreKit lists the purchase again, but this run still knows the refund.
        let before = known.isUnlocked(listed: [Entry(productID: unlock, transactionID: 7)], productID: unlock)
        #expect(!before, "until \"Kauf wiederherstellen\" or the next start")
        var restored = known
        restored.forgetRevoked()
        let latestAgain = restored.saw(latest: Entry(productID: unlock, transactionID: 7), unlockProductID: unlock)
        let after = restored.isUnlocked(listed: [Entry(productID: unlock, transactionID: 7)], productID: unlock)
        #expect(!latestAgain)
        #expect(after)
        // The refund is still in force: StoreKit lists nothing and its latest transaction carries the refund.
        var stillRefunded = known
        stillRefunded.forgetRevoked()
        let seenAgain = stillRefunded.saw(latest: Entry(productID: unlock, isRevoked: true, transactionID: 7), unlockProductID: unlock)
        let locked = stillRefunded.isUnlocked(listed: [], productID: unlock)
        #expect(seenAgain)
        #expect(!locked)
    }
}

// MARK: KAUF-05 with "Rückgängig": the late album counts while it is there, never after

/// BEFUNDE Z144 (Fable, purchase screens round 1, F9): an album that landed after "So lassen" is held by the retry
/// that filled it (KAUF-05). Taking back either run keeps the count right: the album that stays counts once, the
/// album that goes counts no more, and one that was never counted is never given back. As Fable's probe found it.
extension FreeAlbumGateAndLateAlbumTests {
    /// The retry of `kept` run on `lib`, which holds the late album.
    func filledByARetry(_ kept: ChangePlan, in lib: InMemoryPhotoLibrary) async throws -> ChangePlan {
        var retry = try #require(RetryPlanner().retryPlan(for: kept, current: try await lib.currentInventory(), id: AlbumistID("retry")))
        retry.status = .confirmed
        retry.confirmedAt = Date()
        let ran = try await ChangeExecutor(library: lib, store: InMemoryPlanStore()).execute(retry)
        #expect(ran.status == .completed)
        return ran
    }

    func undo(_ plan: ChangePlan, in lib: InMemoryPhotoLibrary, owned: [CollectionID: Set<AssetID>]? = nil) async throws -> ChangePlan {
        var undo = UndoPlanner().undoPlan(for: plan, current: try await lib.currentInventory(), owned: owned, createdByAlbumist: ["late-1"])
        undo.status = .confirmed
        undo.confirmedAt = Date()
        return undo
    }

    @Test func undoingTheFirstRunKeepsTheAlbumTheRetryFilledCountedOnce() async throws {
        let kept = keptWithALateAlbum()
        let lib = InMemoryPhotoLibrary(assets: ["x", "y"], collections: [CollectionSnapshot(id: "late-1", title: "Reise")])
        let ran = try await filledByARetry(kept, in: lib)
        var ledger = FreeAlbumLedger()
        _ = ledger.record(plan: kept.id, use: kept.freeAlbums(applied: true))
        _ = ledger.record(plan: ran.id, use: ran.freeAlbums(applied: true))
        #expect(ledger.used == 1)
        // The first run wrote nothing into the album: its undo has nothing to take back, the album stays.
        let undo = try await undo(kept, in: lib, owned: ["late-1": ["x", "y"]])
        #expect(undo.steps.isEmpty, "\(undo.steps.map(\.operation))")
        _ = try await ChangeExecutor(library: lib, store: InMemoryPlanStore()).execute(undo)
        #expect(try await lib.currentInventory().collections.keys.contains("late-1"))
        ledger.giveBack(plan: kept.id, albums: kept.freeAlbumUse(applied: true))
        #expect(ledger.used == 1, "the album is still there and still counted once, with the retry")
        // The repair at the next launch says the same.
        ledger.settleUndone([kept.id])
        #expect(ledger.used == 1)
    }

    @Test func undoingTheRetryRemovesTheLateAlbumAndItCountsNoMore() async throws {
        let kept = keptWithALateAlbum()
        let lib = InMemoryPhotoLibrary(assets: ["x", "y"], collections: [CollectionSnapshot(id: "late-1", title: "Reise")])
        let ran = try await filledByARetry(kept, in: lib)
        var ledger = FreeAlbumLedger()
        _ = ledger.record(plan: ran.id, use: ran.freeAlbums(applied: true))
        #expect(ledger.used == 1)
        let undo = try await undo(ran, in: lib, owned: ["late-1": ["x", "y"]])
        #expect(undo.steps.map(\.operation) == [.deleteCollection("late-1", title: "Reise")])
        let undone = try await ChangeExecutor(library: lib, store: InMemoryPlanStore()).execute(undo)
        #expect(undone.status == .completed)
        #expect(try await !lib.currentInventory().collections.keys.contains("late-1"))
        ledger.giveBack(plan: ran.id, albums: ran.freeAlbumUse(applied: true))
        #expect(ledger.used == 0)
        #expect(ledger.albums.isEmpty)
    }

    @Test func undoingAFirstRunWhoseAlbumLandedEmptyRemovesItAndNothingWasCounted() async throws {
        let kept = keptWithALateAlbum()
        let lib = InMemoryPhotoLibrary(assets: ["x", "y"], collections: [CollectionSnapshot(id: "late-1", title: "Reise")])
        var ledger = FreeAlbumLedger()
        _ = ledger.record(plan: kept.id, use: kept.freeAlbums(applied: true))
        #expect(ledger.used == 0, "Photos confirmed no album: nothing counted")
        let undo = try await undo(kept, in: lib)
        #expect(undo.steps.map(\.operation) == [.deleteCollection("late-1", title: "Reise")])
        _ = try await ChangeExecutor(library: lib, store: InMemoryPlanStore()).execute(undo)
        #expect(try await !lib.currentInventory().collections.keys.contains("late-1"))
        ledger.giveBack(plan: kept.id, albums: kept.freeAlbumUse(applied: true))
        #expect(ledger.used == 0, "never below what was counted")
    }
}
