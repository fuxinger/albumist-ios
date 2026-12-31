import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Albums in everyday use, from the code check of 31.12.2026: tried again, taken back, cut off, counted (BEFUNDE Z825 to Z827).
/// Each was red before its fix.
@Suite("Albums in everyday use (Z825 to Z827)")
struct AlbumEverydayTests {
    let planner = OrganizationPlanner(rootFolderTitle: "Albumist")
    let tracker = ManagedAlbumTracker()
    let all = ids("a", 0..<60).union(["X", "Y", "Z", "own"])

    func confirmed(_ plan: ChangePlan) -> ChangePlan {
        var p = plan
        p.confirmedAt = Date()
        p.status = .confirmed
        return p
    }
    func newAlbum(_ id: String, _ title: String, _ assets: Set<AssetID>, in path: [String] = []) -> ConfirmedProposal {
        ConfirmedProposal(proposal: AlbumProposal(id: AlbumistID(id), kind: .trip, title: title, folderPath: path, assetIDs: assets),
                          decision: .createNew(title: nil, folderPath: nil))
    }
    func extend(_ id: String, _ album: CollectionID, _ assets: Set<AssetID>) -> ConfirmedProposal {
        ConfirmedProposal(proposal: AlbumProposal(id: AlbumistID(id), kind: .trip, title: "T", folderPath: [], assetIDs: assets),
                          decision: .extendExisting(album))
    }
    func plan(_ items: [ConfirmedProposal], _ library: InMemoryPhotoLibrary) async -> ChangePlan {
        planner.makePlan(from: items, inventory: await library.inventory)
    }
    func run(_ plan: ChangePlan, _ library: any PhotoLibraryWriting) async throws -> ChangePlan {
        try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(confirmed(plan))
    }
    func album(_ title: String, _ library: InMemoryPhotoLibrary) async -> CollectionSnapshot? {
        await library.inventory.albums.first { $0.title == title }
    }
    /// „Rom“ and „Paris“, cut off after the first of them is filled, then „Nur Erledigtes behalten“.
    func cutOff(_ items: [ConfirmedProposal], _ library: InMemoryPhotoLibrary) async throws -> ChangePlan {
        let life = AppLife(), store = EndingStore(life) { _, plan in
            let filled = plan.steps.contains { if case .addAssets = $0.operation, case .succeeded = $0.state { true } else { false } }
            if filled, plan.steps.contains(where: { if case .running = $0.state { true } else { false } }) { await life.end() }
        }
        _ = try? await ChangeExecutor(library: SteppedLibrary(inner: library, life: life), store: store).execute(confirmed(await plan(items, library)))
        let cut = try #require(await store.saved.last)
        let settled = try await ChangeExecutor(library: library, store: store).reconcileInterrupted(cut, keeping: true)
        return settled.keptAsIs(current: await library.inventory)
    }

    // MARK: Tried again (Z825)

    /// Twice „Fehlendes erneut versuchen“ on the same receipt: the first made „Paris“, the second offers nothing. Taken back, it offers it again;
    /// an album the user deleted by hand after it does not come back (DECISIONS, „gelöschte Alben kommen nicht wieder“).
    @Test func triedAgainTwiceMakesNoSecondAlbum() async throws {
        let library = InMemoryPhotoLibrary(assets: all)
        let kept = try await cutOff([newAlbum("r", "Rom", ids("a", 0..<10)), newAlbum("p", "Paris", ids("a", 10..<20))], library)
        #expect(await library.inventory.albums.count == 1)
        let first = RetryPlanner.standing(for: kept, plans: [kept], undone: [])
        #expect(first.id == kept.id)
        let retry = try await run(try #require(RetryPlanner().retryPlan(for: first, current: await library.inventory)), library)
        #expect(await library.inventory.albums.map(\.title).sorted() == ["Paris", "Rom"])

        let again = RetryPlanner.standing(for: kept, plans: [kept, retry], undone: [])
        #expect(again.id == retry.id)
        #expect(RetryPlanner().retryPlan(for: again, current: await library.inventory) == nil)
        // Its album deleted by hand: nothing either.
        let made = try #require(retry.collectionsMade.first { id in
            retry.steps.contains { $0.operation.plannedKey.map { retry.resolvedKeys[$0] == id } ?? false }
        })
        await library.userEdit { $0.remove(made) }
        #expect(RetryPlanner().retryPlan(for: again, current: await library.inventory) == nil)
        // Taken back: what was open then is open again.
        #expect(RetryPlanner.standing(for: kept, plans: [kept, retry], undone: [retry.id]).id == kept.id)
        #expect(RetryPlanner().retryPlan(for: kept, current: await library.inventory) != nil)
    }

    /// A removal that failed and is tried again takes out only what is Albumist's now: a photo the user took out and put back is theirs.
    @Test func aRemovalTriedAgainLeavesWhatTheUserPutBack() async throws {
        let library = InMemoryPhotoLibrary(assets: all, collections: [CollectionSnapshot(id: "sommer", title: "Sommer", assetIDs: ["own"])])
        let done = try await run(await plan([extend("e", "sommer", ["X", "Y"])], library), library)
        var states = tracker.record(done, into: [], inventory: await library.inventory)
        await library.setFailAfterWrites(0)
        let failed = try await run(tracker.removalPlan(for: try #require(states.first), current: await library.inventory), library)
        await library.setFailAfterWrites(nil)
        states = tracker.record(failed, into: states, inventory: await library.inventory)
        for photos in [["own", "Y"], ["own", "X", "Y"]] as [Set<AssetID>] {
            await library.userEdit { inventory in
                var album = inventory["sommer"]!
                album.assetIDs = photos
                inventory.upsert(album)
            }
            states = tracker.reconcile(states, with: await library.inventory).updatedStates
        }
        let owned = Dictionary(uniqueKeysWithValues: states.map { ($0.albumID, $0.addedByAlbumist) })
        #expect(owned["sommer"] == ["Y"])
        _ = try await run(try #require(RetryPlanner().retryPlan(for: failed, current: await library.inventory, owned: owned)), library)
        #expect(await library.inventory["sommer"]?.assetIDs == ["own", "X"])
    }

    /// The same where the whole album was to go and iOS was answered „Nicht erlauben“: the album stays with the user's photo, and so does
    /// its folder. Without such a photo both go, as before.
    @Test(arguments: [true, false]) func aDeletionTriedAgainKeepsTheAlbumForTheUsersPhoto(putBack: Bool) async throws {
        let library = InMemoryPhotoLibrary(assets: all)
        let done = try await run(await plan([newAlbum("r", "Rom", ids("a", 0..<10), in: ["Reisen"])], library), library)
        var states = tracker.record(done, into: [], inventory: await library.inventory)
        let rom = try #require(states.first).albumID
        await library.setDeletionBehavior(.declined, times: 1)
        let removal = tracker.removalPlan(for: try #require(states.first), current: await library.inventory,
                                          foldersByAlbumist: done.collectionsMade, madeIn: done.folder(madeIn: rom))
        let declined = try await run(removal, library)
        states = tracker.record(declined, into: states, inventory: await library.inventory)
        for isIn in putBack ? [false, true] : [] {
            await library.userEdit { inventory in
                var album = inventory[rom]!
                if isIn { album.assetIDs.insert("a-3") } else { album.assetIDs.remove("a-3") }
                inventory.upsert(album)
            }
            states = tracker.reconcile(states, with: await library.inventory).updatedStates
        }
        let owned = Dictionary(uniqueKeysWithValues: states.map { ($0.albumID, $0.addedByAlbumist) })
        let retry = try #require(RetryPlanner().retryPlan(for: declined, current: await library.inventory, owned: owned))
        let end = try await run(retry, library)
        #expect(end.status == .completed)
        #expect(await library.inventory[rom]?.assetIDs == (putBack ? ["a-3"] : nil))
        #expect(await library.inventory.collections.values.contains { $0.kind == .folder } == putBack)
    }

    /// „Passt nicht“ said after the change was confirmed: „Rest anlegen“ adds nothing to that album. Said before it, and the album picked
    /// again by hand, it is filled.
    @Test func anAlbumThatDoesNotFitGetsNothingFromTheRest() async throws {
        let library = InMemoryPhotoLibrary(assets: all, collections: [CollectionSnapshot(id: "sommer", title: "Sommer", assetIDs: ["own"])])
        let open = confirmed(await plan([extend("e", "sommer", ["X", "Y"])], library)), when = try #require(open.confirmedAt)
        func refused(_ date: Date) -> OverrideSet {
            OverrideSet([UserOverride(scope: .albumForSource("sommer", AlbumistID("e")), decision: .notMatchingAlbum, createdAt: date)])
        }
        let before = open.respecting(refused(when.addingTimeInterval(-60)))
        #expect(before.steps == open.steps)
        let rest = open.respecting(refused(when.addingTimeInterval(60)))
        #expect(rest.steps.allSatisfy { $0.state == .skipped(reason: StepState.doesNotFitReason) })
        _ = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(rest)
        #expect(await library.inventory["sommer"]?.assetIDs == ["own"])
        // The last word counts.
        let twice = OverrideSet([-60, 60].map { UserOverride(scope: .albumForSource("sommer", AlbumistID("e")), decision: .notMatchingAlbum,
                                                             createdAt: when.addingTimeInterval($0)) })
        #expect(open.respecting(twice).steps.allSatisfy { $0.state != .pending })
        #expect(PlanDiagnostics.knownReasons.contains(StepState.doesNotFitReason))
    }

    /// An album deleted by hand since is left out of what the retry offers, with its photos and its free album: „1 neues Album, 6 Fotos“, not
    /// two with 14. Nothing left: no preview.
    @Test func whatIsLeftOutOfARetryCountsNowhere() async throws {
        let library = InMemoryPhotoLibrary(assets: all)
        let items = [newAlbum("w", "Wien", ids("a", 0..<10)), newAlbum("r", "Rom", ids("a", 10..<18)), newAlbum("b", "Bern", ids("a", 18..<24))]
        let kept = try await cutOff(items, library)
        let made = await library.inventory.albums.map(\.title), open = ["Wien": "w", "Rom": "r", "Bern": "b"].filter { !made.contains($0.key) }
        try #require(open.count == 2)
        let retry = try #require(RetryPlanner().retryPlan(for: kept, current: await library.inventory))
        func deleted(_ sources: some Sequence<String>) -> OverrideSet {
            OverrideSet(sources.map { UserOverride(scope: .source(AlbumistID($0)), decision: .doNotRecreateAlbum) })
        }
        let offered = try #require(RetryPlanner.offered(retry, of: kept, respecting: deleted(open.values.sorted().prefix(1))))
        let facts = PlanReviewFacts(plan: offered, inventory: await library.inventory, order: [])
        #expect(offered.freeAlbums(applied: false).new == 1 && facts.summary.newAlbums == 1 && facts.albums.count == 1)
        #expect(facts.summary.distinctAssets == facts.albums.first?.addedCount)
        #expect(RetryPlanner.offered(retry, of: kept, respecting: deleted(open.values)) == nil)
    }

    /// A second change wants 15 photos in „Rom“, its write fails and its retry works: the first change taken back leaves all 15.
    @Test func theRetryOfAChangeStillWantsItsPhotos() async throws {
        let library = InMemoryPhotoLibrary(assets: all)
        let first = try await run(await plan([newAlbum("r", "Rom", ids("a", 0..<10))], library), library)
        var states = tracker.record(first, into: [], inventory: await library.inventory)
        let rom = try #require(states.first).albumID
        let wanted = await plan([extend("q", rom, ids("a", 0..<15))], library)
        await library.setFailAfterWrites(0)
        let second = try await run(wanted, library)
        await library.setFailAfterWrites(nil)
        states = tracker.record(second, into: states, inventory: await library.inventory)
        let retry = try await run(try #require(RetryPlanner().retryPlan(for: second, current: await library.inventory)), library)
        states = tracker.record(retry, into: states, inventory: await library.inventory)
        #expect(await library.inventory[rom]?.assetIDs.count == 15)
        // With the retry taken back too, nobody wants them.
        let left = UndoPlanner.keptForOthers(undoing: first, plans: [first, second, retry], undone: [retry.id])
        #expect(left.values.reduce(0) { $0 + $1.count } == 0)
        let wishes = UndoPlanner.wishes(undoing: first, plans: [first, second, retry], undone: [])
        let undo = UndoPlanner().undoPlan(for: first, albums: states, current: await library.inventory, wishes: wishes, earlierUndos: [])
        _ = try await run(undo, library)
        #expect(await library.inventory[rom]?.assetIDs == ids("a", 0..<15))
    }

    // MARK: Chosen unseen (Z827)

    /// „Empfohlene auswählen“ takes an album of the user's with other photos of theirs only once they looked at it, however few these are.
    @Test(arguments: [(180, 20), (199, 1), (200, 0)]) func anAlbumWithOtherPhotosIsNeverChosenUnseen(theirs: Int, others: Int) throws {
        let country = AlbumProposal(id: AlbumistID("country-it"), kind: .placeCollection(.country), title: "Italien", folderPath: ["Länder"],
                                    assetIDs: ids("it", 0..<300), reliability: .certain)
        let album = CollectionSnapshot(id: "it", title: "Italien", assetIDs: ids("it", 0..<theirs).union(ids("at", 0..<others)))
        let match = try #require(AlbumMatcher().match([country], against: CollectionInventory([album]))[country.id])
        #expect(ProposalDecision.recommended(for: country, match: match) == .extendExisting("it"))
        #expect(ProposalDecision.isSafeToAcceptUnseen(country, match: match) == (others == 0))
    }

    // MARK: Counted (Z826)

    /// Two suggestions for one album name six photos of both: 16 photos go in, in every number of the preview.
    @Test func aPhotoTwoSuggestionsBringIntoOneAlbumCountsOnce() throws {
        let inventory = CollectionInventory([CollectionSnapshot(id: "best", title: "Beste", assetIDs: ["own"])])
        let plan = planner.makePlan(from: [extend("x", "best", ids("a", 0..<12)), extend("y", "best", ids("a", 6..<16))], inventory: inventory)
        let facts = PlanReviewFacts(plan: plan, inventory: inventory, order: [])
        #expect(facts.summary.totalAssignments == 16 && facts.summary.distinctAssets == 16)
        #expect(facts.albums.map(\.addedCount) == [16])
        #expect(facts.filledAlbums.map(\.assets.count) == [16])
        // One photo in two albums is two assignments, as before.
        let two = planner.makePlan(from: [newAlbum("r", "Rom", ids("a", 0..<3)), newAlbum("s", "Sommer", ids("a", 0..<3))], inventory: CollectionInventory())
        #expect(two.summary.totalAssignments == 6 && two.summary.distinctAssets == 3)
    }

    /// One album in two folders of Albumist's, removed: one album, not three, and „Rückgängig“ brings back one.
    @Test func anAlbumRemovedWithItsFoldersIsOneAlbum() async throws {
        let library = InMemoryPhotoLibrary(assets: all)
        let done = try await run(await plan([newAlbum("r", "Rom", ids("a", 0..<12), in: ["Reisen", "Italien"])], library), library)
        let state = try #require(tracker.record(done, into: [], inventory: await library.inventory).first)
        let gone = try await run(tracker.removalPlan(for: state, current: await library.inventory, foldersByAlbumist: done.collectionsMade,
                                                     madeIn: done.folder(madeIn: state.albumID)), library)
        #expect(await library.inventory.collections.isEmpty)
        let headline = ResultHeadline(plan: gone)
        #expect(headline.lead == .removedAlbums(1) && headline.undoNote == .bringsBackAlbums(1))
    }

    /// An undo keeps „Rom“ for a photo that came in meanwhile and takes Albumist's ten out: the receipt counts them with the other three.
    @Test func theReceiptCountsWhatLeftAnAlbumThatWasKept() async throws {
        let library = InMemoryPhotoLibrary(assets: all, collections: [CollectionSnapshot(id: "sommer", title: "Sommer", assetIDs: ["own"])])
        let done = try await run(await plan([newAlbum("r", "Rom", ids("a", 0..<10)), extend("e", "sommer", ids("a", 20..<23))], library), library)
        let rom = try #require(await album("Rom", library)).id
        let undo = UndoPlanner().undoPlan(for: done, current: await library.inventory)
        await library.userEdit { inventory in
            var album = inventory[rom]!
            album.assetIDs.insert("Z")
            inventory.upsert(album)
        }
        let undone = try await run(undo, library)
        let receipt = PlanReceipt(plan: undone, inventory: await library.inventory)
        #expect(await library.inventory[rom]?.assetIDs == ["Z"])
        #expect(receipt.membershipsRemoved == 13 && receipt.albums.first { $0.kept }?.removed == 10)
        #expect(HistoryLine.photosTakenOut(by: undone) == 13)
    }

    /// One photo of four new albums is deleted before they are made: one photo is missing, not four. A plan an older version stored has only
    /// the numbers, and keeps them.
    @Test func aMissingPhotoOfSeveralAlbumsIsOnePhoto() async throws {
        let library = InMemoryPhotoLibrary(assets: all)
        let open = await plan((0..<4).map { newAlbum("t\($0)", "T\($0)", ids("a", ($0 * 9)..<($0 * 9 + 9)).union(["X"])) }, library)
        await library.userDeletesAssets(["X"])
        var done = try await run(open, library)
        let receipt = PlanReceipt(plan: done, inventory: await library.inventory)
        #expect(receipt.unavailablePhotos == 1 && receipt.albums.map(\.unavailable) == [1, 1, 1, 1])
        #expect(PlanSummary(applied: done).unavailableAssets == 1)
        #expect(try JSONDecoder().decode(ChangePlan.self, from: JSONEncoder().encode(done)) == done)
        done.record?.gone = [:]
        #expect(PlanReceipt(plan: done, inventory: await library.inventory).unavailablePhotos == 4)
        let old = try JSONSerialization.jsonObject(with: JSONEncoder().encode(try #require(done.record))) as? [String: Any]
        let stored = try JSONSerialization.data(withJSONObject: try #require(old).filter { $0.key != "gone" })
        #expect(try JSONDecoder().decode(ExecutionRecord.self, from: stored) == done.record)
    }

    /// „Zu Album“ with ignored photos: no plan takes them, so the sheet says so before the preview.
    @Test func ignoredPhotosGoIntoNoAlbumAndTheSheetKnows() {
        let ignored = OverrideSet(["X", "Y"].map { UserOverride(scope: .asset(AssetID($0)), decision: .ignoreAsset) })
        let inventory = CollectionInventory([CollectionSnapshot(id: "x", title: "Familie", assetIDs: ["own"])])
        for photos in [["X", "Y"], ["X", "Z"], ["Z"]] as [[AssetID]] {
            let pick = AlbumPick(photos, ignored: ["X", "Y"])
            #expect(pick.ignored == photos.filter { $0 != "Z" })
            let plan = planner.makePlan(from: [extend("m", "x", Set(photos))], inventory: inventory, overrides: ignored)
            #expect(pick.canAdd == !plan.steps.isEmpty)
        }
        #expect(!AlbumPick([], ignored: ["X"]).canAdd)
    }
}
