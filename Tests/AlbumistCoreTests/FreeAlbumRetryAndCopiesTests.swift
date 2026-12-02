import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// The free albums per album around "Erneut versuchen", "Rückgängig", two copies, older tester
/// builds and a refund (second review of the purchase core, Fable 2.12.2026, K1–K3, K7, K9).
@Suite("Free albums: retry, undo and copies (K1–K9)")
struct FreeAlbumRetryAndCopiesTests {
    typealias Plans = FreeAlbumPerAlbumTests

    /// One plan that makes "Rom" with ten photos and stops after `failAfter` writes (two: the
    /// album and the first five), its retry run to the end, and both counted as the app counts them.
    struct Interrupted {
        let library = InMemoryPhotoLibrary(assets: Set((0..<10).map { AssetID("a-\($0)") }))
        let store = InMemoryPlanStore()
        var failAfter = 2
        var first: ChangePlan!
        var retry: ChangePlan!
        var records: [ManagedAlbumState] = []
        var ledger = FreeAlbumLedger()
        var old = FreeAlbumLedger()

        static func confirmed(_ plan: ChangePlan) -> ChangePlan {
            var plan = plan
            plan.confirmedAt = Date()
            plan.status = .confirmed
            return plan
        }

        mutating func run() async throws {
            let assets = Set((0..<10).map { AssetID("a-\($0)") })
            let proposal = ConfirmedProposal(proposal: AlbumProposal(id: AlbumistID("rom"), kind: .trip, title: "Rom", folderPath: [],
                                                                     assetIDs: assets),
                                             decision: .createNew(title: nil, folderPath: nil))
            let plan = OrganizationPlanner(rootFolderTitle: "", chunkSize: 5)
                .makePlan(id: AlbumistID("first"), from: [proposal], inventory: CollectionInventory())
            await library.setFailAfterWrites(failAfter)
            first = try await ChangeExecutor(library: library, store: store).execute(Self.confirmed(plan))
            await library.setFailAfterWrites(nil)
            count(first)
            records = ManagedAlbumTracker().record(first, into: [], inventory: try await library.currentInventory())
            let draft = try #require(RetryPlanner().retryPlan(for: first, current: try await library.currentInventory(),
                                                              id: AlbumistID("retry")))
            #expect(ledger.cost(of: draft.freeAlbums(applied: false)) == 0)
            retry = try await ChangeExecutor(library: library, store: store).execute(Self.confirmed(draft))
            count(retry)
            records = ManagedAlbumTracker().record(retry, into: records, inventory: try await library.currentInventory())
        }

        mutating func count(_ plan: ChangePlan) {
            ledger.record(plan: plan.id, use: plan.freeAlbums(applied: true))
            old.record(plan: plan.id, albums: plan.freeAlbumUse(applied: true))
        }

        /// "Rückgängig" of `plan` as `AppModel.undo` plans it; once complete, its albums go back.
        mutating func undo(_ plan: ChangePlan) async throws {
            let keep = UndoPlanner.keptForOthers(undoing: plan, plans: [first, retry], undone: [])
            let draft = UndoPlanner().undoPlan(for: plan, albums: records, current: try await library.currentInventory(),
                                               keptForOthers: keep, earlierUndos: [], id: AlbumistID("undo-\(plan.id.rawValue)"))
            let undo = try await ChangeExecutor(library: library, store: store).execute(Self.confirmed(draft))
            #expect(undo.status == .completed)
            ledger.giveBack(plan: plan.id, albums: plan.freeAlbumUse(applied: true))
            old.giveBack(plan: plan.id, albums: plan.freeAlbumUse(applied: true))
            records = ManagedAlbumTracker().record(undo, into: records, inventory: try await library.currentInventory())
        }

        func albums() async throws -> [String: Int] {
            Dictionary(try await library.currentInventory().albums.map { ($0.title, $0.assetIDs.count) }, uniquingKeysWith: +)
        }
    }

    /// K1, with the real planner, executor and undo: the undo of the first run deletes the album
    /// the retry filled; it no longer counts, as with the count per plan.
    @Test func theUndoOfTheFirstRunAfterARetryGivesTheAlbumBack() async throws {
        var run = Interrupted()
        try await run.run()
        #expect(try await run.albums() == ["Rom": 10])
        #expect(run.ledger.used == 1 && run.old.used == 1)
        try await run.undo(run.first)
        #expect(try await run.albums().isEmpty)
        #expect(run.ledger.used == 0, "the album is gone: \(run.ledger.albums)")
        #expect(run.old.used == 0)
    }

    /// The other order: the retry first (the album keeps the first run's photos and counts), then
    /// the first run.
    @Test func theUndoOfTheRetryThenOfTheFirstRun() async throws {
        var run = Interrupted()
        try await run.run()
        try await run.undo(run.retry)
        #expect(try await run.albums() == ["Rom": 5])
        #expect(run.ledger.used == 1)
        try await run.undo(run.first)
        #expect(try await run.albums().isEmpty)
        #expect(run.ledger.used == 0 && run.old.used == 0)
    }

    /// N1 (second review, round 2), a known limit in the user's favour (`docs/KNOWN_LIMITATIONS.md`):
    /// the first run only made the album, the retry filled it. The undo of the first run takes
    /// none of the retry's photos (that run carried out nothing it wanted there), so the album
    /// stays, and it no longer counts: a retry never holds the albums of its first run (K1).
    @Test func anUndoOfAFirstRunThatOnlyMadeTheAlbumLeavesItUncounted() async throws {
        var run = Interrupted(failAfter: 1)
        try await run.run()
        #expect(try await run.albums() == ["Rom": 10])
        #expect(run.ledger.used == 1 && run.old.used == 1)
        try await run.undo(run.first)
        #expect(try await run.albums() == ["Rom": 10])
        #expect(run.ledger.used == 0 && run.old.used == 0, "known limit: the album stays and counts no more")
        try await run.undo(run.retry)
        #expect(try await run.albums().isEmpty)
        #expect(run.ledger.used == 0)
    }

    /// K2: the first run was counted per plan by an earlier build; its retry on this one costs
    /// nothing and counts the album no second time.
    @Test func aRetryOfAPlanCountedPerPlanCountsNothing() {
        let first = Plans.making("first", "rom")
        let retry = Plans.plan("retry", [PlanStep(id: "0", operation: .addAssets(album: .existing("rom"), assets: ["c"]), sourceID: nil,
                                                  state: Plans.done)], retried: ["rom"])
        var ledger = FreeAlbumLedger(byPlan: ["x": 9])
        ledger.record(plan: first.id, albums: first.freeAlbumUse(applied: true))
        #expect(ledger.cost(of: retry.freeAlbums(applied: false)) == 0)
        #expect(ledger.allows(retry.freeAlbums(applied: false), limit: 10, unlocked: false))
        ledger.record(plan: retry.id, use: retry.freeAlbums(applied: true))
        #expect(ledger.used == 10)
    }

    /// K3 (Schutz der Fotos): an album Photos made without telling its id counts under a number,
    /// never under its key, which holds the trip's title and folders.
    @Test func noStoredKeyHoldsATitle() throws {
        let proposal = ConfirmedProposal(
            proposal: AlbumProposal(id: AlbumistID("s"), kind: .trip, title: "Rom 2024", folderPath: ["Reisen", "Italien"], assetIDs: ["a"]),
            decision: .createNew(title: nil, folderPath: nil))
        var plan = OrganizationPlanner().makePlan(id: AlbumistID("plan-1"), from: [proposal], inventory: CollectionInventory())
        for index in plan.steps.indices { plan.steps[index].state = .succeeded(createdID: nil, verifiedAt: Date(timeIntervalSince1970: 1)) }
        #expect(plan.freeAlbums(applied: true) == FreeAlbumUse(albums: ["plan-1/made/0"]))
        var ledger = FreeAlbumLedger()
        ledger.record(plan: plan.id, use: plan.freeAlbums(applied: true))
        let stored = try #require(String(bytes: try JSONEncoder().encode(ledger), encoding: .utf8))
        for word in ["Rom", "2024", "Reisen", "Italien"] { #expect(!stored.contains(word), "\(word) in \(stored)") }
    }

    /// K3 with two albums: each album Photos made without telling its id counts on its own.
    @Test func twoAlbumsWithoutAnIdCountTwice() {
        let proposals = ["Rom", "Paris"].map { title in
            ConfirmedProposal(proposal: AlbumProposal(id: AlbumistID(title), kind: .trip, title: title, folderPath: [], assetIDs: [AssetID(title)]),
                              decision: .createNew(title: nil, folderPath: nil))
        }
        var plan = OrganizationPlanner().makePlan(id: AlbumistID("plan-2"), from: proposals, inventory: CollectionInventory())
        for index in plan.steps.indices { plan.steps[index].state = .succeeded(createdID: nil, verifiedAt: Date(timeIntervalSince1970: 1)) }
        #expect(plan.freeAlbums(applied: true) == FreeAlbumUse(albums: ["plan-2/made/0", "plan-2/made/1"]))
        #expect(FreeAlbumLedger().cost(of: plan.freeAlbums(applied: true)) == 2)
    }

    /// K7: one copy counted a plan per plan (an older build), the other per album: together the
    /// plan counts once, and its undo gives everything back.
    @Test func aPlanInBothFormsCountsOnceAndGoesBackWhole() {
        let both = FreeAlbumLedger(byPlan: ["p": 2]).merged(with: FreeAlbumLedger(albums: ["x": ["p"], "y": ["p"]]))
        #expect(both.used == 2)
        #expect(both == FreeAlbumLedger(albums: ["x": ["p"], "y": ["p"]]).merged(with: FreeAlbumLedger(byPlan: ["p": 2])))
        var given = both
        given.giveBack(plan: AlbumistID("p"), albums: 2)
        #expect(given.used == 0)
        var mixed = FreeAlbumLedger(byPlan: ["p": 1], albums: ["x": ["p", "q"]])
        mixed.giveBack(plan: AlbumistID("p"), albums: 1)
        #expect(mixed.used == 1 && mixed.albums == ["x": ["q"]])
    }

    /// A give-back per album never touches the older total, also when the plans are put together
    /// with a copy that gave the same plan back from that total (an older build that did not know
    /// the albums).
    @Test func aGiveBackPerAlbumLeavesTheOlderTotal() {
        var ledger = FreeAlbumLedger(legacyUsed: 3)
        ledger.record(plan: AlbumistID("p"), use: FreeAlbumUse(albums: ["x"]))
        #expect(ledger.used == 4)
        var given = ledger
        given.giveBack(plan: AlbumistID("p"), albums: 1)
        #expect(given.used == 3 && given.legacyLeft == 3 && given.legacyReturned.isEmpty)
        let olderBuild = FreeAlbumLedger(legacyUsed: 3, returned: ["p"], legacyReturned: ["p": 1])
        #expect(ledger.merged(with: olderBuild).used == 3)
        #expect(olderBuild.merged(with: ledger).used == 3)
    }

    /// An older tester build reads the value and writes it back without the albums: the count
    /// drops by them (in the user's favour, testers only; `docs/KNOWN_LIMITATIONS.md`), and a copy
    /// that kept them brings them back when the two are put together.
    @Test func anOlderBuildDropsTheAlbumsAndACopyBringsThemBack() throws {
        struct Older: Codable {
            var legacyUsed: Int
            var byPlan: [String: Int]
            var returned: Set<String>
            var legacyCounted: Int?
            var legacyReturned: [String: Int]?
        }
        var now = FreeAlbumLedger(legacyUsed: 3)
        now.record(plan: AlbumistID("p1"), use: FreeAlbumUse(albums: ["rom", "paris"]))
        now.record(plan: AlbumistID("p2"), use: FreeAlbumUse(albums: ["rom"]))
        #expect(now.used == 5)
        var older = try JSONDecoder().decode(Older.self, from: try JSONEncoder().encode(now))
        older.byPlan["old-build-plan"] = 2
        let written = try #require(FreeAlbumLedger.read(try JSONEncoder().encode(older)).value)
        #expect(written.used == 3 + 2 && written.albums.isEmpty, "Rom and Paris are gone, the older build's plan counts")
        #expect(written.merged(with: now).used == 7)
    }

    /// K9, decided by the purchase thread (in the user's favour, to be undone before the launch if
    /// Fuchs wants it otherwise): after a refund no new album is free, but every album counted
    /// before, also with the unlock, can still be filled.
    @Test func afterARefundCountedAlbumsCanStillBeFilled() {
        let made = (0..<50).map { Plans.making("p\($0)", "album-\($0)") }
        let ledger = Plans.counted(made)
        #expect(ledger.used == 50 && ledger.remaining(limit: 10) == 0)
        #expect(ledger.allows(Plans.extending("more", "album-37").freeAlbums(applied: false), limit: 10, unlocked: false))
        #expect(!ledger.allows(Plans.making("new", "album-new").freeAlbums(applied: false), limit: 10, unlocked: false))
    }
}
