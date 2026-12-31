import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// A retry beside other changes, taken back in any order, and what it offers (BEFUNDE Z825, second check of 31.12.2026).
@Suite("Retries beside other changes (Z825)")
struct RetriesBesideOthersTests {
    let base = AlbumEverydayTests()
    let tracker = ManagedAlbumTracker()

    private struct World {
        let library: InMemoryPhotoLibrary, album: CollectionID, plans: [ChangePlan]
        var states: [ManagedAlbumState]
    }

    /// One change puts ten photos into the album. Another wants 15 there: its write fails, and its retry adds the other five.
    private func world(ownAlbum: Bool) async throws -> World {
        let own = ownAlbum ? [CollectionSnapshot(id: "sommer", title: "Sommer", assetIDs: ["own"])] : []
        let library = InMemoryPhotoLibrary(assets: base.all, collections: own)
        let ten = ids("a", 0..<10)
        let first = try await base.run(await base.plan([ownAlbum ? base.extend("b", "sommer", ten) : base.newAlbum("b", "Rom", ten)], library), library)
        var states = tracker.record(first, into: [], inventory: await library.inventory)
        let album = try #require(states.first).albumID
        let wanted = await base.plan([base.extend("a", album, ids("a", 0..<15))], library)
        await library.setFailAfterWrites(0)
        let failed = try await base.run(wanted, library)
        await library.setFailAfterWrites(nil)
        states = tracker.record(failed, into: states, inventory: await library.inventory)
        let retry = try await base.run(try #require(RetryPlanner().retryPlan(for: failed, current: await library.inventory)), library)
        states = tracker.record(retry, into: states, inventory: await library.inventory)
        try #require(await library.inventory[album]?.assetIDs == ids("a", 0..<15).union(ownAlbum ? ["own"] : []))
        return World(library: library, album: album, plans: [first, failed, retry], states: states)
    }

    /// All three taken back, in every order: nothing of Albumist's stays, and the user's own photo does. After each step only what is still
    /// wanted is there.
    @Test(arguments: [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]], [false, true])
    func everythingTakenBackLeavesNothing(order: [Int], ownAlbum: Bool) async throws {
        let start = try await world(ownAlbum: ownAlbum)
        let library = start.library, album = start.album, plans = start.plans
        var states = start.states
        let five = ids("a", 10..<15), ten = ids("a", 0..<10)
        var undone = Set<AlbumistID>()
        for index in order {
            let plan = plans[index], wishes = UndoPlanner.wishes(undoing: plan, plans: plans, undone: undone)
            let undo = UndoPlanner().undoPlan(for: plan, albums: states, current: await library.inventory, wishes: wishes, earlierUndos: [])
            let done = try await base.run(undo, library)
            #expect(done.status == .completed)
            undone.insert(plan.id)
            states = tracker.record(done, into: states, inventory: await library.inventory)
            let stands = Set(plans.indices.filter { !undone.contains(plans[$0].id) })
            // The first change wants its ten; the failed one with its retry all 15, alone nothing; the retry alone the five it added.
            var wanted: Set<AssetID> = stands.contains(0) ? ten : []
            if stands.contains(2) { wanted.formUnion(stands.contains(1) ? ten.union(five) : five) }
            #expect((await library.inventory[album]?.assetIDs ?? []).subtracting(["own"]) == wanted, "after \(index) of \(order)")
        }
        #expect(await library.inventory[album]?.assetIDs == (ownAlbum ? ["own"] : nil))
    }

    /// „Rom“ and „Paris“ failed. The first retry made „Paris“, the second „Rom“, and the first was taken back: tried again from the first
    /// receipt, „Rom“ is not made a second time.
    @Test func aRetryTakenBackInTheMiddleMakesNoSecondAlbum() async throws {
        let library = InMemoryPhotoLibrary(assets: base.all)
        func attempt(_ plan: ChangePlan, writes: Int?) async throws -> ChangePlan {
            await library.setFailAfterWrites(writes)
            let done = try await base.run(plan, library)
            await library.setFailAfterWrites(nil)
            return done
        }
        let open = await base.plan([base.newAlbum("p", "Paris", ids("a", 0..<10)), base.newAlbum("r", "Rom", ids("a", 10..<20))], library)
        let first = try await attempt(open, writes: 0)
        #expect(await library.inventory.albums.isEmpty)
        // The folder, one album and its photos; the next write fails.
        let one = try await attempt(try #require(RetryPlanner().retryPlan(for: first, current: await library.inventory)), writes: 3)
        try #require(await library.inventory.albums.count == 1)
        let two = try await attempt(try #require(RetryPlanner().retryPlan(for: one, current: await library.inventory)), writes: nil)
        try #require(await library.inventory.albums.count == 2)
        var states = [ManagedAlbumState]()
        for plan in [first, one, two] { states = tracker.record(plan, into: states, inventory: await library.inventory) }
        let wishes = UndoPlanner.wishes(undoing: one, plans: [first, one, two], undone: [])
        _ = try await base.run(UndoPlanner().undoPlan(for: one, albums: states, current: await library.inventory, wishes: wishes, earlierUndos: []), library)
        let left = await library.inventory.albums.map(\.title)
        try #require(left.count == 1)

        let again = RetryPlanner.standing(for: first, plans: [first, one, two], undone: [one.id])
        #expect(again.id == two.id)
        if let retry = RetryPlanner().retryPlan(for: again, current: await library.inventory) { _ = try await base.run(retry, library) }
        #expect(await library.inventory.albums.map(\.title) == left)
        // Both taken back: all is open again.
        #expect(RetryPlanner.standing(for: first, plans: [first, one, two], undone: [one.id, two.id]).id == first.id)
        #expect(RetryPlanner.standing(for: first, plans: [first, one, two], undone: [two.id]).id == one.id)
    }

    /// The first try made „Rom“ and did not fill it. „Rom“ is gone since: tried again, nothing is put into an album that is not there.
    @Test func aRetryPutsNothingIntoAnAlbumThatIsGone() async throws {
        let library = InMemoryPhotoLibrary(assets: base.all, collections: [CollectionSnapshot(id: "sommer", title: "Sommer", assetIDs: ["own"])])
        let wanted = await base.plan([base.extend("e", "sommer", ["X", "Y"])], library)
        await library.setFailAfterWrites(0)
        let failed = try await base.run(wanted, library)
        await library.setFailAfterWrites(nil)
        #expect(RetryPlanner().retryPlan(for: failed, current: await library.inventory) != nil)
        await library.userEdit { $0.remove("sommer") }
        #expect(RetryPlanner().retryPlan(for: failed, current: await library.inventory) == nil)
    }

    /// Every photo of „Rom“ ignored since: the retry does not offer „1 neues Album, 0 Fotos“, nor the folder around it. Beside „Bern“ it is
    /// left out, and a change in an album that went from the retry does not stop it.
    @Test(arguments: [false, true]) func anAlbumWithoutAPhotoIsNotOffered(withBern: Bool) async throws {
        let sommer = CollectionSnapshot(id: "sommer", title: "Sommer", assetIDs: ["own"])
        let library = InMemoryPhotoLibrary(assets: base.all, collections: [sommer])
        let rome = ids("a", 0..<10).union(["X"])
        var items = [base.newAlbum("r", "Rom", ids("a", 0..<10), in: ["Italien"]), base.extend("e", "sommer", ["X"])]
        if withBern { items.append(base.newAlbum("b", "Bern", ids("a", 10..<20), in: ["Schweiz"])) }
        let wanted = await base.plan(items, library)
        await library.setFailAfterWrites(0)
        let failed = try await base.run(wanted, library)
        await library.setFailAfterWrites(nil)
        let retry = try #require(RetryPlanner().retryPlan(for: failed, current: await library.inventory))
        #expect(retry.baseline["sommer"] != nil)
        let ignored = OverrideSet(rome.map { UserOverride(scope: .asset($0), decision: .ignoreAsset) })
        let offered = RetryPlanner.offered(retry, of: failed, respecting: ignored)
        guard withBern else {
            #expect(offered == nil)
            return
        }
        let plan = try #require(offered), facts = PlanReviewFacts(plan: plan, inventory: await library.inventory, order: [])
        #expect(facts.summary.newAlbums == 1 && facts.summary.distinctAssets == 10 && plan.freeAlbums(applied: false).new == 1)
        #expect(!plan.steps.contains { if case .createFolder(_, "Italien", _) = $0.operation { true } else { false } })
        await library.userEdit { inventory in
            var album = inventory["sommer"]!
            album.assetIDs.insert("Y")
            inventory.upsert(album)
        }
        #expect(try await base.run(plan, library).status == .completed)
        #expect(await library.inventory.albums.map(\.title).sorted() == ["Bern", "Sommer"])
    }

    /// „Passt nicht“ said after the change was confirmed: „Rest anlegen“ neither renames the user's album nor moves it, nor makes the folder
    /// it was to go to.
    @Test(arguments: [true, false]) func anAlbumThatDoesNotFitKeepsItsNameAndPlace(renames: Bool) async throws {
        let library = InMemoryPhotoLibrary(assets: base.all, collections: [CollectionSnapshot(id: "sommer", title: "Sommer", assetIDs: ["own"])])
        let proposal = AlbumProposal(id: AlbumistID("e"), kind: .trip, title: "Italien", folderPath: [], assetIDs: ["X"])
        let decision: ProposalDecision = renames ? .renameExisting("sommer", newTitle: "Italien", extend: true)
            : .moveExisting("sommer", folderPath: ["Reisen"], extend: true)
        let open = base.confirmed(await base.plan([ConfirmedProposal(proposal: proposal, decision: decision)], library))
        try #require(open.steps.count >= 2)
        let when = try #require(open.confirmedAt)
        func refused(_ seconds: Double) -> OverrideSet {
            OverrideSet([UserOverride(scope: .albumForSource("sommer", AlbumistID("e")), decision: .notMatchingAlbum,
                                      createdAt: when.addingTimeInterval(seconds))])
        }
        #expect(open.respecting(refused(-60)).steps == open.steps)
        let before = await library.inventory
        let rest = open.respecting(refused(60))
        #expect(rest.steps.allSatisfy { $0.state != .pending })
        _ = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(rest)
        #expect(await library.inventory["sommer"] == before["sommer"])
        #expect(await library.inventory.collections.count == before.collections.count)
    }
}
