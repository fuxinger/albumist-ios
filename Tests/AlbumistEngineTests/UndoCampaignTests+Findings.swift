import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// K6 (`UndoCampaignTests`): the findings in their smallest form (K6-1 to K6-3), known issues until fixed.
extension UndoCampaignTests {
    static func ids(_ range: Range<Int>) -> Set<AssetID> { Set(range.map { AssetID("k6-\($0)") }) }

    static func trip(_ id: String, _ title: String, _ path: [String], _ assets: Set<AssetID>,
                     _ decision: ProposalDecision = .createNew(title: nil, folderPath: nil)) -> ConfirmedProposal {
        ConfirmedProposal(proposal: AlbumProposal(id: AlbumistID(id), kind: .trip, title: title, folderPath: path, assetIDs: assets), decision: decision)
    }

    /// K6-1: the app ends while Photos makes "Rom" and the journal could not write its id down (a full disk); the user then
    /// renames the empty album in Photos. "Alles rückgängig machen" leaves "Rom mit Oma" and the folder "Reisen" without a
    /// word: no album of that name is found to take over, and none is named (`UndoRemainder`).
    @Test func k6Finding1AnAlbumWithoutItsIdStaysUnnamed() async throws {
        let store = try AlbumistStore(url: nil)
        let library = InMemoryPhotoLibrary(assets: Self.ids(0..<20))
        let plan = Self.confirmed(OrganizationPlanner(rootFolderTitle: "", chunkSize: 50)
            .makePlan(from: [Self.trip("rom", "Rom", ["Reisen"], Self.ids(0..<10))], inventory: CollectionInventory()))
        // Saves: start, folder running, its id, folder made, folder done, album running; the 7th (the album's id) fails.
        await #expect(throws: JournalEnded.self) {
            _ = try await ChangeExecutor(library: library, store: EndingJournal(store, saves: 6)).execute(plan)
        }
        let journal = try #require(try await store.plan(plan.id))
        var inv = try await library.currentInventory()
        let rom = try #require(inv.albums.first { $0.title == "Rom" })
        #expect(journal.record?.maybeCreated.values.contains(rom.id) != true)
        var renamed = rom
        renamed.title = "Rom mit Oma"
        inv.upsert(renamed)
        let changed = inv
        await library.userEdit { $0 = changed }

        let settled = try await ChangeExecutor(library: library, store: store).reconcileInterrupted(journal)
        let taking = InterruptedPlanUndo(settled: settled, current: try await library.currentInventory())
        if let undo = taking.undo { _ = try await ChangeExecutor(library: library, store: store).execute(undo) }
        let final = try await library.currentInventory()
        let remainder = UndoRemainder(plan: taking.kept, current: final)
        withKnownIssue("K6-1") {
            #expect(final.collections.isEmpty || !remainder.isEmpty, "left without a word: \(final.collections.values.map(\.title).sorted())")
        }
    }

    /// K6-2: the undo is about to delete "Rom" and its folder "Reisen"; while iOS asks, the user puts a photo of their own
    /// into "Rom". "Rom" stays with that photo and "Reisen" stays around it, as they should, yet the folder's step counts as
    /// failed ("folder is not empty"), and the undo ends "completedWithErrors": the app offers "Rest rückgängig machen"
    /// for nothing.
    @Test func k6Finding2AFolderKeptOnPurposeCountsAsFailed() async throws {
        let store = try AlbumistStore(url: nil)
        let library = InMemoryPhotoLibrary(assets: Self.ids(0..<20))
        let plan = Self.confirmed(OrganizationPlanner(rootFolderTitle: "", chunkSize: 50)
            .makePlan(from: [Self.trip("rom", "Rom", ["Reisen"], Self.ids(0..<10))], inventory: CollectionInventory()))
        let done = try await ChangeExecutor(library: library, store: store).execute(plan)
        try await Self.finalize(done, in: store, library: library)
        let undo = try await Self.appUndo(done, store: store, library: library)
        var inv = try await library.currentInventory()
        var rom = try #require(inv.albums.first { $0.title == "Rom" })
        rom.assetIDs.insert(AssetID("k6-15"))
        inv.upsert(rom)
        let changed = inv
        await library.userEdit { $0 = changed }
        let undone = try await ChangeExecutor(library: library, store: store).execute(undo)
        let final = try await library.currentInventory()
        #expect(final[rom.id]?.assetIDs == [AssetID("k6-15")])
        #expect(final.folders.map(\.title) == ["Reisen"])
        withKnownIssue("K6-2") {
            #expect(undone.status == .completed, "\(undone.steps.map(\.state))")
        }
    }

    /// K6-3 (latent: the screens of 1.0 make no "rename"): two changes rename the user's "Paris", one after the other.
    /// Taken back oldest first, the first undo finds a name it did not give and leaves it, the second puts back the first
    /// change's name: "Paris 2024" instead of "Paris". The same with "move" (the album ends in the first change's folder).
    @Test func k6Finding3TwoRenamesTakenBackOldestFirst() async throws {
        let store = try AlbumistStore(url: nil)
        let paris = CollectionSnapshot(id: "paris", title: "Paris", assetIDs: Self.ids(0..<5))
        let library = InMemoryPhotoLibrary(assets: Self.ids(0..<20), collections: [paris])
        let planner = OrganizationPlanner(rootFolderTitle: "", chunkSize: 50)
        var changes: [ChangePlan] = []
        for (n, title) in ["Paris 2024", "Paris, Mai 2024"].enumerated() {
            let item = Self.trip("c\(n)", title, [], Self.ids(0..<5), .renameExisting("paris", newTitle: title, extend: false))
            let plan = Self.confirmed(planner.makePlan(from: [item], inventory: try await library.currentInventory()))
            let done = try await ChangeExecutor(library: library, store: store).execute(plan)
            try await Self.finalize(done, in: store, library: library)
            changes.append(done)
        }
        for change in changes {
            let undone = try await ChangeExecutor(library: library, store: store).execute(try await Self.appUndo(change, store: store, library: library))
            try await Self.finalize(undone, in: store, library: library)
        }
        let title = try await library.currentInventory()["paris"]?.title
        withKnownIssue("K6-3") {
            #expect(title == "Paris")
        }
    }
}
