import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

@Suite("Planning and safe execution")
struct PlanningExecutionTests {
    let planner = OrganizationPlanner(rootFolderTitle: "Albumist", chunkSize: 50)
    let allAssets: Set<AssetID> = ids("a", 0..<300)

    func proposal(_ id: String, _ kind: ProposalKind, _ title: String, _ path: [String], _ assets: Set<AssetID>) -> AlbumProposal {
        AlbumProposal(id: AlbumistID(id), kind: kind, title: title, folderPath: path, assetIDs: assets)
    }

    func confirmed(_ plan: ChangePlan) -> ChangePlan {
        var p = plan
        p.confirmedAt = Date()
        p.status = .confirmed
        return p
    }

    @Test("Scenario I: one photo in four albums, no copies")
    func scenarioI() async throws {
        let photo: AssetID = "a-1"
        let items = [
            ConfirmedProposal(proposal: proposal("italy", .placeCollection(.country), "Italien", ["Länder"], [photo]), decision: .createNew(title: nil, folderPath: nil)),
            ConfirmedProposal(proposal: proposal("rome", .placeCollection(.locality), "Rom", ["Länder", "Italien"], [photo]), decision: .createNew(title: nil, folderPath: nil)),
            ConfirmedProposal(proposal: proposal("trip", .trip, "Rom · 12.05.–19.05.2024", ["Reisen"], [photo]), decision: .createNew(title: nil, folderPath: nil)),
            ConfirmedProposal(proposal: proposal("cars", .imageCategory("vehicle"), "Fahrzeuge", ["Themen"], [photo]), decision: .createNew(title: nil, folderPath: nil)),
        ]
        let library = InMemoryPhotoLibrary(assets: allAssets)
        let plan = planner.makePlan(from: items, inventory: try await library.currentInventory())
        #expect(plan.conflicts.isEmpty)
        #expect(plan.summary.newAlbums == 4)
        #expect(plan.summary.newFolders == 5) // Albumist, Länder, Italien, Reisen, Themen
        #expect(plan.summary.distinctAssets == 1)
        #expect(plan.summary.totalAssignments == 4)
        #expect(plan.summary.originalsDeleted == 0 && plan.summary.originalCopiesCreated == 0)

        let executor = ChangeExecutor(library: library, store: InMemoryPlanStore())
        let result = try await executor.execute(confirmed(plan))
        #expect(result.status == .completed)
        let inv = try await library.currentInventory()
        #expect(inv.albums.filter { $0.assetIDs.contains(photo) }.count == 4)
        #expect(await library.assets == allAssets) // Scenario O: originals unchanged
        let rome = try #require(inv.albums.first { $0.title == "Rom" })
        #expect(inv.path(of: rome.id) == ["Albumist", "Länder", "Italien"])
    }

    @Test("Scenario L: only the selected areas are created")
    func scenarioL() throws {
        let areas: [(ProposalKind, String)] = [
            (.placeCollection(.country), "Italien"), (.trip, "Rom"), (.screenshotCategory("order"), "Bestellungen"),
            (.imageCategory("animal.dog"), "Hunde"), (.chronology(.year), "2026"), (.mediaType("videos"), "Videos"),
        ]
        let wanted: Set<OrganizationArea> = [.places, .trips, .screenshots]
        let items = areas.enumerated().map { i, a in
            ConfirmedProposal(
                proposal: proposal("p\(i)", a.0, a.1, [], ids("a", (i * 10)..<(i * 10 + 10))),
                decision: wanted.contains(a.0.area) ? .createNew(title: nil, folderPath: nil) : .reject
            )
        }
        let plan = planner.makePlan(from: items, inventory: CollectionInventory())
        let titles = plan.steps.compactMap { step -> String? in
            if case .createAlbum(_, let t, _) = step.operation { return t }
            return nil
        }
        #expect(Set(titles) == ["Italien", "Rom", "Bestellungen"])
    }

    @Test func existingFoldersAreReusedAndExtensionAddsOnlyMissing() throws {
        let root = CollectionSnapshot(id: "f-root", title: "Albumist", kind: .folder)
        let countries = CollectionSnapshot(id: "f-c", title: "Länder", kind: .folder, parentID: "f-root")
        let sommer = CollectionSnapshot(id: "sommer", title: "Sommerurlaub", assetIDs: ids("a", 0..<248))
        let inv = CollectionInventory([root, countries, sommer])
        let items = [
            ConfirmedProposal(proposal: proposal("garda", .trip, "Gardasee", ["Reisen"], ids("a", 0..<286)), decision: .extendExisting("sommer")),
            ConfirmedProposal(proposal: proposal("it", .placeCollection(.country), "Italien", ["Länder"], ids("a", 0..<10)), decision: .createNew(title: nil, folderPath: nil)),
        ]
        let plan = planner.makePlan(from: items, inventory: inv)
        #expect(plan.summary.newFolders == 0)
        #expect(plan.summary.extendedAlbums == 1)
        let added = plan.steps.flatMap { step -> [AssetID] in
            if case .addAssets(.existing("sommer"), let a) = step.operation { return a }
            return []
        }
        #expect(Set(added) == ids("a", 248..<286))
        #expect(plan.baseline["sommer"] == sommer.fingerprint)
    }

    /// Two names the user gave block each other. Without a name of the user's the second one gets another (A178).
    @Test func duplicatePlannedTitlesAreAConflict() {
        func plan(_ title: String?) -> ChangePlan {
            let items = [("t1", 0..<5), ("t2", 5..<10)].map { id, photos in
                ConfirmedProposal(proposal: proposal(id, .trip, "Rom", ["Reisen"], ids("a", photos)), decision: .createNew(title: title, folderPath: nil))
            }
            return planner.makePlan(from: items, inventory: CollectionInventory())
        }
        #expect(plan("Rom").conflicts.contains { if case .duplicatePlannedTitle(let t, _, _) = $0 { t == "Rom" } else { false } })
        #expect(plan(nil).conflicts.isEmpty)
        #expect(plan(nil).steps.compactMap { if case .createAlbum(_, let title, _) = $0.operation { title } else { nil } } == ["Rom", "Rom (2)"])
    }

    @Test func plannerRespectsOverridesAndDeletedAlbums() {
        let source = AlbumistID("t1")
        let overrides = OverrideSet([
            UserOverride(scope: .assetInSource("a-1", source), decision: .neverAdd),
            UserOverride(scope: .source(AlbumistID("t2")), decision: .doNotRecreateAlbum),
        ])
        let items = [
            ConfirmedProposal(proposal: proposal("t1", .trip, "Rom", [], ids("a", 0..<5)), decision: .createNew(title: nil, folderPath: nil)),
            ConfirmedProposal(proposal: proposal("t2", .trip, "Paris", [], ids("a", 5..<10)), decision: .createNew(title: nil, folderPath: nil)),
        ]
        let plan = planner.makePlan(from: items, inventory: CollectionInventory(), overrides: overrides)
        #expect(plan.summary.distinctAssets == 4)
        #expect(plan.notes.contains(.skippedDeletedByUser(AlbumistID("t2"))))
    }

    @Test("Scenario J: interrupted execution resumes without duplicate albums", arguments: [false, true])
    func scenarioJ(crashAfterApplying: Bool) async throws {
        let items = (0..<3).map { i in
            ConfirmedProposal(proposal: proposal("t\(i)", .trip, "Reise \(i)", ["Reisen"], ids("a", (i * 100)..<(i * 100 + 100))), decision: .createNew(title: nil, folderPath: nil))
        }
        let library = InMemoryPhotoLibrary(assets: allAssets)
        let store = InMemoryPlanStore()
        let plan = confirmed(planner.makePlan(from: items, inventory: try await library.currentInventory()))

        // Writes: 1 folder Albumist, 2 folder Reisen, 3 album 0, 4+5 add, 6 album 1 ← crash here.
        await library.setFailAfterWrites(5, afterApplying: crashAfterApplying)
        _ = try await ChangeExecutor(library: library, store: store).execute(plan)

        // The process "died" while that step was running: take the journal snapshot that
        // was persisted right before the failing step touched the library.
        let journal = await store.saved
        let failedIndex = try #require(journal.last?.steps.firstIndex { if case .failed = $0.state { true } else { false } })
        let crashed = try #require(journal.first { p in if case .running = p.steps[failedIndex].state { true } else { false } })
        await library.setFailAfterWrites(nil)

        let final = try await ChangeExecutor(library: library, store: store).execute(crashed)
        #expect(final.status == .completed)
        let inv = try await library.currentInventory()
        #expect(inv.albums.count == 3)
        #expect(inv.folders.count == 2)
        for i in 0..<3 {
            let album = try #require(inv.albums.first { $0.title == "Reise \(i)" })
            #expect(album.assetIDs.count == 100)
        }
    }

    @Test("Scenario N: external change after preview blocks execution")
    func scenarioN() async throws {
        let sommer = CollectionSnapshot(id: "sommer", title: "Sommerurlaub", assetIDs: ids("a", 0..<10))
        let library = InMemoryPhotoLibrary(assets: allAssets, collections: [sommer])
        let items = [ConfirmedProposal(proposal: proposal("g", .trip, "Garda", [], ids("a", 0..<20)), decision: .extendExisting("sommer"))]
        let plan = confirmed(planner.makePlan(from: items, inventory: try await library.currentInventory()))
        await library.userEdit { inv in
            var a = inv["sommer"]!
            a.assetIDs.remove("a-3")
            inv.upsert(a)
        }
        await #expect(throws: ChangeExecutor.ExecutionError.blocked([.albumChangedSincePreview("sommer")])) {
            _ = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(plan)
        }
    }

    @Test func draftPlansNeverRun() async throws {
        let library = InMemoryPhotoLibrary(assets: allAssets)
        let plan = planner.makePlan(from: [], inventory: CollectionInventory())
        await #expect(throws: ChangeExecutor.ExecutionError.notConfirmed) {
            _ = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(plan)
        }
    }

    @Test func missingWriteAccessBlocks() async throws {
        let library = InMemoryPhotoLibrary(assets: allAssets)
        await library.setWriteAllowed(false)
        let items = [ConfirmedProposal(proposal: proposal("t", .trip, "Rom", [], ids("a", 0..<3)), decision: .createNew(title: nil, folderPath: nil))]
        let plan = confirmed(planner.makePlan(from: items, inventory: CollectionInventory()))
        await #expect(throws: ChangeExecutor.ExecutionError.blocked([.writeAccessMissing])) {
            _ = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(plan)
        }
    }

    @Test func mergeAndRenameAndMove() async throws {
        let a = CollectionSnapshot(id: "a", title: "Italien Urlaub", assetIDs: ids("a", 0..<20))
        let b = CollectionSnapshot(id: "b", title: "Gardasee", assetIDs: ids("a", 10..<40))
        let c = CollectionSnapshot(id: "c", title: "Alt", assetIDs: ids("a", 50..<55))
        let library = InMemoryPhotoLibrary(assets: allAssets, collections: [a, b, c])
        let items = [
            ConfirmedProposal(proposal: proposal("m", .trip, "Gardasee · 2026", ["Reisen"], ids("a", 0..<40)),
                              decision: .merge(target: "a", sources: ["a", "b"], title: "Gardasee · 2026", folderPath: nil)),
            ConfirmedProposal(proposal: proposal("r", .trip, "Neu", [], ids("a", 50..<55)), decision: .moveExisting("c", folderPath: ["Archiv"], extend: false)),
        ]
        let plan = confirmed(planner.makePlan(from: items, inventory: try await library.currentInventory()))
        let result = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(plan)
        #expect(result.status == .completed)
        let inv = try await library.currentInventory()
        #expect(inv["a"]?.title == "Gardasee · 2026")
        #expect(inv["a"]?.assetIDs == ids("a", 0..<40))
        #expect(inv["b"]?.assetIDs == ids("a", 10..<40)) // the source album stays as it was (P2-06)
        #expect(inv.path(of: "c") == ["Albumist", "Archiv"])
        #expect(await library.assets == allAssets)
    }

    /// Review P2-06: no plan the planner makes deletes an album without a delete guard (an
    /// album is deleted only while it holds nothing but the media its guard allows). Before,
    /// "merge and remove the source albums" deleted the user's own albums unguarded, even when
    /// a photo came into them while the plan ran.
    /// Taken into the suggestion, then ignored: it goes into no album, also not when albums are put together (second check of A180, K-5).
    @Test func aPhotoIgnoredAfterItWasAcceptedGoesIntoNoAlbum() throws {
        let trip = AlbumProposal(id: AlbumistID("trip"), kind: .trip, title: "Kreta", assetIDs: ["sure"], optionalAssetIDs: ["maybe"],
                                 unofferedAssetIDs: ["ignored", "sent"])
        let inventory = CollectionInventory([CollectionSnapshot(id: "a", title: "Kreta", assetIDs: ["old"]),
                                             CollectionSnapshot(id: "b", title: "Kreta 2", assetIDs: ["older"])])
        let overrides = OverrideSet([UserOverride(scope: .asset("ignored"), decision: .ignoreAsset)])
        for decision in [ProposalDecision.merge(target: "a", sources: ["a", "b"], title: nil, folderPath: nil), .extendExisting("a"),
                         .createNew(title: "Neu", folderPath: nil)] {
            let item = ConfirmedProposal(proposal: trip, decision: decision, acceptedOptional: ["maybe", "ignored", "sent"])
            let plan = OrganizationPlanner().makePlan(from: [item], inventory: inventory, overrides: overrides)
            let added = plan.steps.reduce(into: Set<AssetID>()) { if case .addAssets(_, let ids) = $1.operation { $0.formUnion(ids) } }
            #expect(added.isSuperset(of: ["sure", "maybe", "sent"]) && !added.contains("ignored"), "\(decision)")
        }
    }

    @Test func noPlanDeletesAnAlbumWithoutADeleteGuard() async throws {
        let a = CollectionSnapshot(id: "a", title: "Sommer", assetIDs: ids("a", 0..<5))
        let b = CollectionSnapshot(id: "b", title: "Sommer 2", assetIDs: ids("a", 5..<8))
        let inventory = CollectionInventory([a, b])
        let decisions: [ProposalDecision] = [
            .createNew(title: nil, folderPath: nil), .extendExisting("a"), .keepExisting("a"),
            .renameExisting("a", newTitle: "Neu", extend: true), .moveExisting("a", folderPath: ["Archiv"], extend: true),
            .merge(target: "a", sources: ["a", "b"], title: nil, folderPath: nil),
            .merge(target: nil, sources: ["a", "b"], title: "Alle", folderPath: nil),
        ]
        for decision in decisions {
            let plan = planner.makePlan(from: [ConfirmedProposal(proposal: proposal("m", .trip, "Sommer", [], ids("a", 0..<10)), decision: decision)],
                                        inventory: inventory)
            for step in plan.steps {
                guard case .deleteCollection(let id, _) = step.operation else { continue }
                #expect(plan.deleteGuards?[id] != nil, "\(decision): deletes \(id) without a guard")
            }
        }
        // A decision stored by an older version with "remove the source albums" still loads,
        // and only merges.
        let old = Data(#"{"merge":{"target":"a","sources":["a","b"],"removeSourceAlbums":true}}"#.utf8)
        let decoded = try JSONDecoder().decode(ProposalDecision.self, from: old)
        #expect(decoded == .merge(target: "a", sources: ["a", "b"], title: nil, folderPath: nil))
        let merged = planner.makePlan(from: [ConfirmedProposal(proposal: proposal("m", .trip, "Sommer", [], ids("a", 0..<10)), decision: decoded)],
                                      inventory: inventory)
        #expect(!merged.steps.contains { if case .deleteCollection = $0.operation { true } else { false } })
    }

    @Test func undoRevertsOnlyOwnChanges() async throws {
        let existing = CollectionSnapshot(id: "sommer", title: "Sommerurlaub", assetIDs: ids("a", 0..<5))
        let library = InMemoryPhotoLibrary(assets: allAssets, collections: [existing])
        let items = [
            ConfirmedProposal(proposal: proposal("g", .trip, "Garda", [], ids("a", 0..<10)), decision: .renameExisting("sommer", newTitle: "Gardasee", extend: true)),
            ConfirmedProposal(proposal: proposal("r", .trip, "Rom", ["Reisen"], ids("a", 100..<110)), decision: .createNew(title: nil, folderPath: nil)),
            ConfirmedProposal(proposal: proposal("p", .trip, "Paris", ["Reisen"], ids("a", 200..<210)), decision: .createNew(title: nil, folderPath: nil)),
        ]
        let plan = confirmed(planner.makePlan(from: items, inventory: try await library.currentInventory()))
        let executed = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(plan)

        // The user adds an own photo to the new "Paris" album in the meantime.
        let parisID = try #require(try await library.currentInventory().albums.first { $0.title == "Paris" }?.id)
        await library.userEdit { inv in
            var p = inv[parisID]!
            p.assetIDs.insert("a-299")
            inv.upsert(p)
        }

        let undo = confirmed(UndoPlanner().undoPlan(for: executed, current: try await library.currentInventory()))
        let undone = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(undo)
        #expect(undone.status == .completed)
        // The undo run remembers which plan it took back (history shows it as undone).
        #expect(undone.reverts == executed.id)
        #expect(executed.reverts == nil)
        let inv = try await library.currentInventory()
        #expect(inv["sommer"]?.title == "Sommerurlaub")
        #expect(inv["sommer"]?.assetIDs == ids("a", 0..<5))
        #expect(inv.albums.first { $0.title == "Rom" } == nil)
        #expect(inv[parisID]?.assetIDs == ["a-299"]) // user content kept
        #expect(await library.assets == allAssets)
    }

    /// Undo of an older plan must never delete a folder that still holds other albums: in
    /// Photos, deleting a folder deletes everything inside it (review finding, 14.11.2026).
    @Test func undoKeepsFoldersThatStillHoldOtherAlbums() async throws {
        let library = InMemoryPhotoLibrary(assets: allAssets)
        let first = [ConfirmedProposal(proposal: proposal("i", .trip, "Italien 2024", ["Reisen"], ids("a", 0..<10)), decision: .createNew(title: nil, folderPath: nil))]
        let plan1 = confirmed(planner.makePlan(from: first, inventory: try await library.currentInventory()))
        let executed1 = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(plan1)
        // A later plan puts another trip into the same "Reisen" folder …
        let second = [ConfirmedProposal(proposal: proposal("f", .trip, "Frankreich 2025", ["Reisen"], ids("a", 20..<30)), decision: .createNew(title: nil, folderPath: nil))]
        let plan2 = confirmed(planner.makePlan(from: second, inventory: try await library.currentInventory()))
        _ = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(plan2)
        // … and the user moves an own album into it.
        let reisen = try #require(try await library.currentInventory().collections.values.first { $0.title == "Reisen" }?.id)
        await library.userEdit { inv in
            inv.upsert(CollectionSnapshot(id: "familie", title: "Familie", parentID: reisen, assetIDs: ids("a", 50..<55)))
        }

        let undo = confirmed(UndoPlanner().undoPlan(for: executed1, current: try await library.currentInventory()))
        let undone = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(undo)
        #expect(undone.status == .completed)
        let inv = try await library.currentInventory()
        #expect(inv.albums.first { $0.title == "Italien 2024" } == nil)
        #expect(inv["familie"]?.assetIDs == ids("a", 50..<55))
        #expect(inv.albums.contains { $0.title == "Frankreich 2025" })
        #expect(inv[reisen] != nil)
        #expect(inv.collections.values.contains { $0.title == "Albumist" && $0.kind == .folder })
    }

    /// Photos asks before it deletes albums, once per request. Undo of a big plan must ask
    /// once, not once per album (UI test 14.11.2026: 37 questions for 37 albums).
    @Test func undoDeletesAllAlbumsAndFoldersInOneRequest() async throws {
        let library = InMemoryPhotoLibrary(assets: allAssets)
        let items = (0..<12).map { n in
            ConfirmedProposal(proposal: proposal("t\(n)", .trip, "Reise \(n)", ["Reisen", "20\(10 + n % 3)"], ids("a", (n * 10)..<(n * 10 + 10))),
                              decision: .createNew(title: nil, folderPath: nil))
        } + [ConfirmedProposal(proposal: proposal("l", .placeCollection(.country), "Italien", ["Länder"], ids("a", 200..<220)), decision: .createNew(title: nil, folderPath: nil))]
        let plan = confirmed(planner.makePlan(from: items, inventory: try await library.currentInventory()))
        let executed = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(plan)
        #expect(executed.status == .completed)
        #expect(try await library.currentInventory().albums.count == 13)

        let undo = confirmed(UndoPlanner().undoPlan(for: executed, current: try await library.currentInventory()))
        let undone = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(undo)
        #expect(undone.status == .completed)
        #expect(await library.deleteRequests == 1)
        let left = try await library.currentInventory().collections.count
        #expect(left == 0)
        #expect(await library.assets == allAssets)
    }

    /// First iPhone test (15.11.): undo ran three times, Photos raised no error, and the album
    /// and both folders were still there. Each step must say why, in a way the user can act
    /// on, nothing may be counted as removed, and trying again later must take it all back.
    @Test(arguments: [InMemoryPhotoLibrary.DeletionBehavior.silentlyIgnored, .declined])
    func undoThatPhotosDidNotCarryOutSaysWhyAndCanBeRepeated(_ behavior: InMemoryPhotoLibrary.DeletionBehavior) async throws {
        let library = InMemoryPhotoLibrary(assets: allAssets)
        let items = [ConfirmedProposal(proposal: proposal("m", .trip, "Marokko", ["Reisen"], ids("a", 0..<40)), decision: .createNew(title: nil, folderPath: nil))]
        let plan = confirmed(planner.makePlan(from: items, inventory: try await library.currentInventory()))
        let executed = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(plan)
        let before = try await library.currentInventory()

        await library.setDeletionBehavior(behavior, times: 1)
        let undo = confirmed(UndoPlanner().undoPlan(for: executed, current: before))
        let failed = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(undo)
        #expect(failed.status == .completedWithErrors)
        let reason = behavior == .declined ? StepState.deletionDeclinedReason : StepState.deletionNotAppliedReason
        let deletions = failed.steps.filter { if case .deleteCollection = $0.operation { true } else { false } }
        #expect(!deletions.isEmpty)
        #expect(deletions.allSatisfy { $0.state == .failed(reason: reason) })
        #expect(failed.record?.deletedAlbums.isEmpty ?? true)
        #expect(PlanDiagnostics.reasonCode(reason) == reason)
        #expect(try await library.currentInventory() == before)

        // "Rest rückgängig machen" a few minutes later.
        let again = confirmed(UndoPlanner().undoPlan(for: executed, current: try await library.currentInventory()))
        let done = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(again)
        #expect(done.status == .completed)
        #expect(try await library.currentInventory().albums.contains { $0.title == "Marokko" } == false)
        #expect(await library.assets == allAssets)
    }

    /// The undo plan was made, then the user put an own album into one of our folders: the
    /// batch still deletes our albums but keeps that folder and every folder above it.
    @Test func batchDeletionKeepsAFolderThatGotAnOwnAlbumMeanwhile() async throws {
        let library = InMemoryPhotoLibrary(assets: allAssets)
        let items = [
            ConfirmedProposal(proposal: proposal("r", .trip, "Rom", ["Reisen"], ids("a", 0..<10)), decision: .createNew(title: nil, folderPath: nil)),
            ConfirmedProposal(proposal: proposal("p", .trip, "Paris", ["Reisen"], ids("a", 10..<20)), decision: .createNew(title: nil, folderPath: nil)),
        ]
        let plan = confirmed(planner.makePlan(from: items, inventory: try await library.currentInventory()))
        let executed = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(plan)
        let undo = confirmed(UndoPlanner().undoPlan(for: executed, current: try await library.currentInventory()))
        let reisen = try #require(try await library.currentInventory().collections.values.first { $0.title == "Reisen" }?.id)
        await library.userEdit { inv in
            inv.upsert(CollectionSnapshot(id: "familie", title: "Familie", parentID: reisen, assetIDs: ids("a", 50..<55)))
        }
        let undone = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(undo)
        #expect(undone.status == .completedWithErrors)
        let inv = try await library.currentInventory()
        #expect(inv.albums.first { $0.title == "Rom" } == nil)
        #expect(inv.albums.first { $0.title == "Paris" } == nil)
        #expect(inv["familie"]?.assetIDs == ids("a", 50..<55))
        #expect(inv[reisen] != nil)
        #expect(inv.collections.values.contains { $0.title == "Albumist" && $0.kind == .folder })
    }

    @Test func executionChecksSingleAlbumsNotTheWholeList() async throws {
        let assets: [AssetID] = (0..<30).map { AssetID("x\($0)") }
        let library = InMemoryPhotoLibrary(assets: Set(assets))
        let items = (0..<3).map { i in
            ConfirmedProposal(proposal: AlbumProposal(id: AlbumistID("p\(i)"), kind: .trip, title: "Reise \(i)", assetIDs: Set(assets[(i * 10)..<(i * 10 + 10)])),
                              decision: .createNew(title: nil, folderPath: nil))
        }
        var plan = OrganizationPlanner().makePlan(from: items, inventory: CollectionInventory())
        plan.confirmedAt = Date()
        plan.status = .confirmed
        let done = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(plan)
        #expect(done.status == .completed)
        #expect(plan.steps.count >= 6)
        #expect(await library.inventoryReads == 1) // once before the first step, never per step
    }

    @Test func albumIsNotCreatedAtTheTopWhenItsFolderWasDeleted() async throws {
        let library = InMemoryPhotoLibrary(assets: ["a", "b"], collections: [
            CollectionSnapshot(id: "f", title: "Reisen", kind: .folder),
        ])
        let item = ConfirmedProposal(proposal: AlbumProposal(id: AlbumistID("p"), kind: .trip, title: "Rom", assetIDs: ["a", "b"]),
                                     decision: .createNew(title: nil, folderPath: nil))
        var plan = OrganizationPlanner().makePlan(from: [item], inventory: try await library.currentInventory())
        // Point the new album at the existing folder, then delete that folder (another device).
        plan.steps = plan.steps.map { step in
            var step = step
            if case .createAlbum(let key, let title, _) = step.operation { step.operation = .createAlbum(key: key, title: title, parent: .existing("f")) }
            return step
        }
        plan.steps.removeAll { if case .createFolder = $0.operation { true } else { false } }
        plan.baseline = [:]
        plan.confirmedAt = Date()
        plan.status = .confirmed
        await library.userEdit { $0.remove("f") }
        let done = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(plan)
        #expect(done.status == .completedWithErrors)
        #expect(try await library.currentInventory().albums.isEmpty) // nothing at the top level
    }

    @Test func executorRefusesToDeleteAFolderThatIsNotEmpty() async throws {
        let folder = CollectionSnapshot(id: "f", title: "Ordner", kind: .folder)
        let inside = CollectionSnapshot(id: "x", title: "Eigenes Album", parentID: "f", assetIDs: ids("a", 0..<3))
        let library = InMemoryPhotoLibrary(assets: allAssets, collections: [folder, inside])
        var plan = ChangePlan(id: AlbumistID("del"), createdAt: Date(), confirmedAt: Date(), status: .confirmed, baseline: [:],
                              baselineCollectionIDs: ["f", "x"],
                              steps: [PlanStep(id: "d", operation: .deleteCollection("f", title: "Ordner"), sourceID: nil)],
                              conflicts: [], notes: [], resolvedKeys: [:])
        plan.status = .confirmed
        let result = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(plan)
        #expect(result.status != PlanStatus.completed)
        #expect(try await library.currentInventory()["x"] != nil)
    }

    @Test func managedAlbumsAreRecordedAndCanBeRemovedAgain() async throws {
        let existing = CollectionSnapshot(id: "sommer", title: "Sommerurlaub", assetIDs: ids("a", 0..<5))
        let library = InMemoryPhotoLibrary(assets: allAssets, collections: [existing])
        let items = [
            ConfirmedProposal(proposal: proposal("g", .trip, "Garda", [], ids("a", 0..<10)), decision: .extendExisting("sommer")),
            ConfirmedProposal(proposal: proposal("r", .trip, "Rom", ["Reisen"], ids("a", 100..<110)), decision: .createNew(title: nil, folderPath: nil)),
        ]
        let plan = confirmed(planner.makePlan(from: items, inventory: try await library.currentInventory()))
        let executed = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(plan)
        let tracker = ManagedAlbumTracker()
        var states = tracker.record(executed, into: [], inventory: try await library.currentInventory())
        #expect(states.count == 2)
        let sommer = try #require(states.first { $0.albumID == "sommer" })
        #expect(!sommer.createdByAlbumist)
        #expect(sommer.addedByAlbumist == ids("a", 5..<10))
        #expect(sommer.sourceID == AlbumistID("g"))
        let rom = try #require(states.first { $0.createdByAlbumist })
        #expect(rom.lastKnownTitle == "Rom")
        #expect(rom.addedByAlbumist == ids("a", 100..<110))

        // Nothing changed by hand: reconciliation reports nothing.
        #expect(tracker.reconcile(states, with: try await library.currentInventory()).changes.isEmpty)

        // Removing both: the extended album keeps the user's photos, the created one is deleted.
        for state in states {
            let removal = confirmed(tracker.removalPlan(for: state, current: try await library.currentInventory()))
            let done = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(removal)
            #expect(done.status == .completed)
            states = tracker.record(done, into: states, inventory: try await library.currentInventory())
        }
        let inv = try await library.currentInventory()
        #expect(inv["sommer"]?.assetIDs == ids("a", 0..<5))
        #expect(inv["sommer"]?.title == "Sommerurlaub")
        #expect(inv[rom.albumID] == nil)
        #expect(states.isEmpty)
        #expect(await library.assets == allAssets)
    }

    @Test func removalKeepsPhotosTheUserAddedToACreatedAlbum() async throws {
        let library = InMemoryPhotoLibrary(assets: allAssets, collections: [])
        let items = [ConfirmedProposal(proposal: proposal("p", .trip, "Paris", [], ids("a", 200..<210)), decision: .createNew(title: nil, folderPath: nil))]
        let plan = confirmed(planner.makePlan(from: items, inventory: try await library.currentInventory()))
        let executed = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(plan)
        let tracker = ManagedAlbumTracker()
        let states = tracker.record(executed, into: [], inventory: try await library.currentInventory())
        let paris = try #require(states.first)
        await library.userEdit { inv in
            var p = inv[paris.albumID]!
            p.assetIDs.insert("a-299")
            inv.upsert(p)
        }
        let removal = confirmed(tracker.removalPlan(for: paris, current: try await library.currentInventory()))
        _ = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(removal)
        #expect(try await library.currentInventory()[paris.albumID]?.assetIDs == ["a-299"])
    }

    @Test func twoSuggestionsInOneAlbumAreBothRemembered() async throws {
        let existing = CollectionSnapshot(id: "best", title: "Beste Fotos", assetIDs: ids("a", 0..<5))
        let library = InMemoryPhotoLibrary(assets: allAssets, collections: [existing])
        let items = [
            ConfirmedProposal(proposal: proposal("x", .trip, "Rom", [], ids("a", 10..<15)), decision: .extendExisting("best")),
            ConfirmedProposal(proposal: proposal("y", .trip, "Paris", [], ids("a", 20..<25)), decision: .extendExisting("best")),
        ]
        let plan = confirmed(planner.makePlan(from: items, inventory: try await library.currentInventory()))
        let executed = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(plan)
        let states = ManagedAlbumTracker().record(executed, into: [], inventory: try await library.currentInventory())
        let state = try #require(states.first)
        #expect(state.allSourceIDs == [AlbumistID("x"), AlbumistID("y")])
        // Deleting that album keeps both suggestions from coming back.
        let overrides = OverrideSet(ManagedAlbumTracker().reconcile(states, with: CollectionInventory([])).newOverrides)
        #expect(overrides.mustNotRecreate(AlbumistID("x")) && overrides.mustNotRecreate(AlbumistID("y")))
    }

    @Test func managedAlbumRecordsFromOlderVersionsStillLoad() throws {
        let old = #"{"albumID":"a1","sourceID":"s1","lastKnownTitle":"Rom","lastKnownMembers":["a-1"],"addedBySortly":["a-1"],"createdBySortly":true}"#
        let state = try JSONDecoder().decode(ManagedAlbumState.self, from: Data(old.utf8))
        #expect(state.allSourceIDs == [AlbumistID("s1")])
        let roundTrip = try JSONDecoder().decode(ManagedAlbumState.self, from: JSONEncoder().encode(state))
        #expect(roundTrip == state)
    }

    @Test func aManagedAlbumRecordOfAnEarlierBuildLoadsWithWhatAlbumistAdded() throws {
        // As this build stores it today (keys sorted, as AlbumistStore encodes): the read direction
        // of the rename, the record must come back whole, not only load.
        let stored = #"{"addedBySortly":["a-1","a-2"],"albumID":"a1","createdBySortly":false,"lastKnownMembers":["a-1","a-2","mine"],"lastKnownTitle":"Rom","otherSourceIDs":["s2"],"sourceID":"s1"}"#
        let state = try JSONDecoder().decode(ManagedAlbumState.self, from: Data(stored.utf8))
        #expect(state == ManagedAlbumState(albumID: "a1", sourceID: AlbumistID("s1"), lastKnownTitle: "Rom", lastKnownParentID: nil,
                                           lastKnownMembers: ["a-1", "a-2", "mine"], addedByAlbumist: ["a-1", "a-2"], createdByAlbumist: false)
            .with(otherSourceIDs: [AlbumistID("s2")]))
    }

    @Test func managedAlbumRecordsKeepTheirStoredKeys() throws {
        // The stored names stay when the code's names change (rename to Albumist): a record
        // written by an older build must load, and a new one must load in an older build.
        let state = ManagedAlbumState(albumID: "a1", sourceID: AlbumistID("s1"), lastKnownTitle: "Rom", lastKnownParentID: nil,
                                      lastKnownMembers: ["a-1", "a-2"], addedByAlbumist: ["a-1"], createdByAlbumist: true)
        let json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as? [String: Any])
        #expect(Set(json.keys) == ["albumID", "sourceID", "lastKnownTitle", "lastKnownMembers", "addedBySortly", "createdBySortly", "otherSourceIDs"])
        #expect(json["addedBySortly"] as? [String] == ["a-1"])
        #expect(json["createdBySortly"] as? Bool == true)
    }

    @Test func deletedManagedAlbumIsNotSuggestedAgain() async throws {
        let state = ManagedAlbumState(albumID: "gone", sourceID: AlbumistID("trip-1"), lastKnownTitle: "Rom", lastKnownParentID: nil,
                                      lastKnownMembers: ids("a", 0..<3), addedByAlbumist: ids("a", 0..<3), createdByAlbumist: true)
        let result = ManagedAlbumTracker().reconcile([state], with: CollectionInventory([]))
        let overrides = OverrideSet(result.newOverrides)
        #expect(overrides.mustNotRecreate(AlbumistID("trip-1")))
    }
}

@Suite("Plan preview lists every album")
struct PlanPreviewTests {
    let planner = OrganizationPlanner(rootFolderTitle: "Albumist", chunkSize: 5)

    @Test func newAndExtendedAlbumsWithFolders() {
        let italy = AlbumProposal(id: AlbumistID("it"), kind: .placeCollection(.country), title: "Italien", folderPath: ["Länder"], assetIDs: ids("a", 0..<12))
        let trip = AlbumProposal(id: AlbumistID("t"), kind: .trip, title: "Rom · 10.05.–14.05.2024", folderPath: ["Reisen", "2024"], assetIDs: ids("a", 0..<8))
        let summer = AlbumProposal(id: AlbumistID("s"), kind: .trip, title: "Gardasee", assetIDs: ids("b", 0..<10))
        let existing = CollectionSnapshot(id: "sommer", title: "Sommer", assetIDs: ids("b", 0..<6))
        let plan = planner.makePlan(from: [
            ConfirmedProposal(proposal: italy, decision: .createNew(title: nil, folderPath: nil)),
            ConfirmedProposal(proposal: trip, decision: .createNew(title: nil, folderPath: nil)),
            ConfirmedProposal(proposal: summer, decision: .extendExisting("sommer")),
        ], inventory: CollectionInventory([existing]))
        let preview = plan.albumPreview(inventory: CollectionInventory([existing]))
        #expect(preview.count == 3)
        let it = preview.first { $0.title == "Italien" }
        #expect(it?.folderPath == ["Albumist", "Länder"])
        #expect(it?.addedCount == 12)   // several chunks count once
        #expect(it?.isNew == true)
        let rome = preview.first { $0.title.hasPrefix("Rom") }
        #expect(rome?.folderPath == ["Albumist", "Reisen", "2024"])
        let sommer = preview.first { $0.title == "Sommer" }
        #expect(sommer?.isNew == false)
        #expect(sommer?.addedCount == 4)
        #expect(sommer?.folderPath == [])
    }

    /// The preview lists albums like the list the user chose from, not in planner order
    /// (the planner sorts by id, so the order looked random).
    @Test func previewFollowsTheGivenOrder() {
        let a = AlbumProposal(id: AlbumistID("a"), kind: .placeCollection(.country), title: "Spanien", folderPath: ["Länder"], assetIDs: ids("a", 0..<3))
        let b = AlbumProposal(id: AlbumistID("b"), kind: .placeCollection(.country), title: "Deutschland", folderPath: ["Länder"], assetIDs: ids("b", 0..<9))
        let c = AlbumProposal(id: AlbumistID("c"), kind: .trip, title: "Kyoto", folderPath: ["Reisen"], assetIDs: ids("c", 0..<5))
        let plan = planner.makePlan(from: [a, b, c].map { ConfirmedProposal(proposal: $0, decision: .createNew(title: nil, folderPath: nil)) },
                                    inventory: CollectionInventory([]))
        let ordered = plan.albumPreview(inventory: CollectionInventory([]), order: [AlbumistID("b"), AlbumistID("c"), AlbumistID("a")])
        #expect(ordered.map(\.title) == ["Deutschland", "Kyoto", "Spanien"])
        #expect(ordered.map(\.sourceID) == [AlbumistID("b"), AlbumistID("c"), AlbumistID("a")])
        // Albums missing from the order keep plan order at the end.
        let partly = plan.albumPreview(inventory: CollectionInventory([]), order: [AlbumistID("c")])
        #expect(partly.first?.title == "Kyoto")
        #expect(partly.count == 3)
    }
}

struct ProposalDisplayOrderTests {
    @Test func areasThenTripsNewestFirstThenBiggest() {
        func day(_ d: Int) -> DateInterval {
            let start = Date(timeIntervalSince1970: TimeInterval(d) * 86_400)
            return DateInterval(start: start, duration: 86_400)
        }
        let small = AlbumProposal(id: AlbumistID("p1"), kind: .placeCollection(.country), title: "Dänemark", assetIDs: ids("p", 0..<2))
        let big = AlbumProposal(id: AlbumistID("p2"), kind: .placeCollection(.country), title: "Deutschland", assetIDs: ids("q", 0..<9))
        let oldTrip = AlbumProposal(id: AlbumistID("t1"), kind: .trip, title: "Island", assetIDs: ids("r", 0..<20), dateRange: day(100))
        let newTrip = AlbumProposal(id: AlbumistID("t2"), kind: .trip, title: "Kyoto", assetIDs: ids("s", 0..<3), dateRange: day(900))
        let ordered = [newTrip, small, oldTrip, big].inDisplayOrder()
        #expect(ordered.map(\.title) == ["Deutschland", "Dänemark", "Kyoto", "Island"])
        // Same input in another order gives the same result (stable for the card and the preview).
        #expect([big, oldTrip, small, newTrip].inDisplayOrder().map(\.id) == ordered.map(\.id))
    }
}

private extension ManagedAlbumState {
    func with(otherSourceIDs: Set<AlbumistID>) -> ManagedAlbumState {
        var copy = self
        copy.otherSourceIDs = otherSourceIDs
        return copy
    }
}
