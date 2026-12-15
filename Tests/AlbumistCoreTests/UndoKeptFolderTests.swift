import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Z204 (K6-2 of the undo campaign, `UndoCampaignTests`): an undo leaves a folder of the change because an album in it
/// is kept for the user's photo. That is no failure: the folder's step is skipped like the kept album, and the undo
/// counts as complete, so the app offers no "Rest rückgängig machen" that has nothing to do, and the free albums come
/// back at once (`AppModel.finalize` gives them back for a completed undo only). A folder that holds an album of the
/// user's own, only what failed to go, or nothing any more still failed: a retry can take it once that is out.
@Suite("Undo: a folder kept on purpose (Z204)")
struct UndoKeptFolderTests {
    let planner = OrganizationPlanner(rootFolderTitle: "Albumist", chunkSize: 50)
    let allAssets: Set<AssetID> = ids("a", 0..<300)
    static let keptAlbum = StepState.skipped(reason: "kept: the album holds photos added meanwhile; only Albumist's photos were taken out")
    static let keptFolder = StepState.skipped(reason: "folder is not empty")

    func confirmed(_ plan: ChangePlan) -> ChangePlan {
        var p = plan
        p.confirmedAt = Date()
        p.status = .confirmed
        return p
    }

    /// The change that made "Rom", its undo (planned, not run yet) and the album.
    struct RomAndItsUndo {
        var executed: ChangePlan
        var undo: ChangePlan
        var rom: CollectionID
    }

    /// "Rom" in "Albumist" › "Reisen", made, and its undo planned (not run yet).
    func romAndItsUndo(_ library: InMemoryPhotoLibrary) async throws -> RomAndItsUndo {
        let rom = ConfirmedProposal(proposal: AlbumProposal(id: AlbumistID("r"), kind: .trip, title: "Rom", folderPath: ["Reisen"],
                                                            assetIDs: ids("a", 0..<10)),
                                    decision: .createNew(title: nil, folderPath: nil))
        let plan = confirmed(planner.makePlan(from: [rom], inventory: try await library.currentInventory()))
        let executed = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(plan)
        let id = try #require(try await library.currentInventory().albums.first { $0.title == "Rom" }?.id)
        let undo = confirmed(UndoPlanner().undoPlan(for: executed, current: try await library.currentInventory()))
        return RomAndItsUndo(executed: executed, undo: undo, rom: id)
    }

    func state(_ title: String, in plan: ChangePlan) -> StepState? {
        plan.steps.first { if case .deleteCollection(_, title) = $0.operation { true } else { false } }?.state
    }

    func folder(_ title: String, in library: InMemoryPhotoLibrary) async throws -> CollectionID {
        try #require(try await library.currentInventory().folders.first { $0.title == title }?.id)
    }

    /// The campaign's case: while iOS asks about deleting, the user puts a photo of their own into "Rom". "Rom" stays with
    /// it, and so do "Reisen" and "Albumist" around it, all three on purpose.
    @Test func aPhotoComingInWhileIOSAsksKeepsTheFoldersWithoutAFailure() async throws {
        let library = InMemoryPhotoLibrary(assets: allAssets)
        let made = try await romAndItsUndo(library)
        let undo = made.undo, rom = made.rom
        let hooked = UndoHardeningTests.HookedLibrary(inner: library) { inv in
            guard var album = inv[rom] else { return }
            album.assetIDs.insert("a-299")
            inv.upsert(album)
        }
        let undone = try await ChangeExecutor(library: hooked, store: InMemoryPlanStore()).execute(undo)
        #expect(state("Rom", in: undone) == Self.keptAlbum)
        #expect(state("Reisen", in: undone) == Self.keptFolder)
        #expect(state("Albumist", in: undone) == Self.keptFolder)
        #expect(undone.status == .completed, "\(undone.steps.map(\.state))")
        let inv = try await library.currentInventory()
        #expect(inv[rom]?.assetIDs == ["a-299"])
        #expect(inv.path(of: rom) == ["Albumist", "Reisen"])
        #expect(await library.assets == allAssets)
    }

    /// The same with the photo put in after the undo was planned and before it ran (the album is kept at the first read).
    @Test func aPhotoAddedBeforeTheUndoRanKeepsTheFoldersWithoutAFailure() async throws {
        let library = InMemoryPhotoLibrary(assets: allAssets)
        let made = try await romAndItsUndo(library)
        let undo = made.undo, rom = made.rom
        await library.userEdit { inv in
            guard var album = inv[rom] else { return }
            album.assetIDs.insert("a-299")
            inv.upsert(album)
        }
        let undone = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(undo)
        #expect(state("Rom", in: undone) == Self.keptAlbum)
        #expect(state("Reisen", in: undone) == Self.keptFolder)
        #expect(state("Albumist", in: undone) == Self.keptFolder)
        #expect(undone.status == .completed, "\(undone.steps.map(\.state))")
        #expect(try await library.currentInventory()[rom]?.assetIDs == ["a-299"])
    }

    /// While iOS asks, the user moves an album of their own into "Reisen". "Rom" goes; "Reisen" and "Albumist" stay around
    /// the user's album. Unchanged: both failed as not empty, so a retry can take them once the album is out. New: the
    /// folder above says so too ("Albumist" read "Photos did not carry out the deletion", its child folder was not looked
    /// into).
    @Test func theUsersOwnAlbumMovedInWhileIOSAsksLeavesTheFoldersNotEmpty() async throws {
        let library = InMemoryPhotoLibrary(assets: allAssets)
        await library.userEdit { $0.upsert(CollectionSnapshot(id: "mine", title: "Meins", assetIDs: ["a-298"])) }
        let made = try await romAndItsUndo(library)
        let undo = made.undo, rom = made.rom
        let reisen = try await folder("Reisen", in: library)
        let hooked = UndoHardeningTests.HookedLibrary(inner: library) { inv in
            guard var mine = inv["mine"] else { return }
            mine.parentID = reisen
            inv.upsert(mine)
        }
        let undone = try await ChangeExecutor(library: hooked, store: InMemoryPlanStore()).execute(undo)
        #expect(succeeded(state("Rom", in: undone)), "\(undone.steps.map(\.state))")
        #expect(state("Reisen", in: undone) == .failed(reason: "folder is not empty"))
        #expect(state("Albumist", in: undone) == .failed(reason: "folder is not empty"))
        #expect(undone.status == .completedWithErrors)
        let inv = try await library.currentInventory()
        #expect(inv[rom] == nil)
        #expect(inv["mine"]?.assetIDs == ["a-298"])
        #expect(inv.path(of: "mine") == ["Albumist", "Reisen"])
    }

    /// The user's album was in "Reisen" when the undo started, and they move it out while iOS asks. "Reisen" is empty now
    /// but was not sent to Photos: it failed, so "Rest rückgängig machen" can still take it, and then nothing is left.
    @Test func aFolderEmptiedWhileIOSAsksFailsSoTheRestCanTakeIt() async throws {
        let library = InMemoryPhotoLibrary(assets: allAssets)
        await library.userEdit { $0.upsert(CollectionSnapshot(id: "mine", title: "Meins", assetIDs: ["a-298"])) }
        let made = try await romAndItsUndo(library)
        let executed = made.executed, undo = made.undo
        let reisen = try await folder("Reisen", in: library)
        await library.userEdit { inv in
            guard var mine = inv["mine"] else { return }
            mine.parentID = reisen
            inv.upsert(mine)
        }
        let hooked = UndoHardeningTests.HookedLibrary(inner: library) { inv in
            guard var mine = inv["mine"] else { return }
            mine.parentID = nil
            inv.upsert(mine)
        }
        let executor = ChangeExecutor(library: hooked, store: InMemoryPlanStore())
        let undone = try await executor.execute(undo)
        #expect(state("Reisen", in: undone) == .failed(reason: "folder is not empty"))
        #expect(state("Albumist", in: undone) == .failed(reason: "folder is not empty"))
        #expect(undone.status == .completedWithErrors)

        let rest = confirmed(UndoPlanner().undoPlan(for: executed, current: try await library.currentInventory()))
        let second = try await executor.execute(rest)
        #expect(second.status == .completed, "\(second.steps.map(\.state))")
        let inv = try await library.currentInventory()
        #expect(inv.folders.isEmpty)
        #expect(inv.albums.map(\.title) == ["Meins"])
    }

    /// Unchanged: the user declined the deletion in the iOS question. "Reisen" and "Albumist" hold only what failed to go:
    /// they failed with the same reason, and the undo ends with errors.
    @Test func foldersHoldingOnlyWhatFailedToGoStillFail() async throws {
        let library = InMemoryPhotoLibrary(assets: allAssets)
        let undo = try await romAndItsUndo(library).undo
        await library.setDeletionBehavior(.declined, times: 1)
        let undone = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(undo)
        #expect(state("Rom", in: undone) == .failed(reason: StepState.deletionDeclinedReason))
        #expect(state("Reisen", in: undone) == .failed(reason: StepState.deletionDeclinedReason))
        #expect(state("Albumist", in: undone) == .failed(reason: StepState.deletionDeclinedReason))
        #expect(undone.status == .completedWithErrors)
    }

    /// The rule on its own, at any depth.
    @Test func foldersThatStay() {
        let after = CollectionInventory([
            CollectionSnapshot(id: "albumist", title: "Albumist", kind: .folder),
            CollectionSnapshot(id: "reisen", title: "Reisen", kind: .folder, parentID: "albumist"),
            CollectionSnapshot(id: "rom", title: "Rom", parentID: "reisen", assetIDs: ["a-299"]),
            CollectionSnapshot(id: "staedte", title: "Städte", kind: .folder, parentID: "albumist"),
            CollectionSnapshot(id: "paris", title: "Paris", parentID: "staedte", assetIDs: ["a-1"]),
            CollectionSnapshot(id: "leer", title: "Leer", kind: .folder),
            CollectionSnapshot(id: "eigen", title: "Eigen", kind: .folder),
            CollectionSnapshot(id: "meins", title: "Meins", parentID: "eigen"),
        ])
        func deleting(_ ids: [CollectionID], skipped: Set<CollectionID> = []) -> ChangePlan {
            let steps = ids.enumerated().map { i, id in
                PlanStep(id: "\(i)", operation: .deleteCollection(id, title: id.rawValue), sourceID: nil,
                         state: skipped.contains(id) ? Self.keptAlbum : .running(startedAt: Date()))
            }
            return ChangePlan(id: AlbumistID("undo"), createdAt: Date(), confirmedAt: Date(), status: .running, baseline: [:],
                              baselineCollectionIDs: [], steps: steps, conflicts: [], notes: [], resolvedKeys: [:])
        }
        let plan = deleting(["rom", "reisen", "paris", "staedte", "albumist", "leer"])
        let going: Set<CollectionID> = ["rom", "reisen", "paris", "staedte", "albumist", "leer"]
        // "Rom" kept in this batch: "Reisen" and "Albumist" stay on purpose. "Paris" failed to go: "Städte" holds only
        // that. "Meins" is the user's: "Eigen" holds something that was not to go (and is no target here anyway).
        var stay = ChangeExecutor.foldersThatStay(after: after, plan: plan, kept: ["rom"], allowed: going)
        #expect(stay.kept == ["reisen", "albumist"])
        #expect(stay.holdingOther == ["eigen"])
        // "Rom" kept in an earlier batch (skipped there) counts the same.
        stay = ChangeExecutor.foldersThatStay(after: after, plan: deleting(Array(going), skipped: ["rom"]), kept: [], allowed: going)
        #expect(stay.kept == ["reisen", "albumist"])
        // Nothing kept, and "Paris" came into "Städte" meanwhile (not allowed): "Städte" and "Albumist" above it hold
        // something that was not to go.
        stay = ChangeExecutor.foldersThatStay(after: after, plan: plan, kept: [], allowed: going.subtracting(["paris"]))
        #expect(stay.kept.isEmpty)
        #expect(stay.holdingOther == ["staedte", "albumist", "eigen"])
    }

    /// The kept album next to an album of the user's own in the same folder (Fable round 1, B2): the kept album counts, so
    /// the folders are skipped and the undo is complete. A retry could not take them either: both albums stay in them.
    /// Known limit: if the user takes both out later, the empty folders stay until the user deletes them
    /// (`docs/KNOWN_LIMITATIONS.md`).
    @Test func aKeptAlbumNextToTheUsersOwnAlbumKeepsTheFoldersOnPurpose() async throws {
        let library = InMemoryPhotoLibrary(assets: allAssets)
        await library.userEdit { $0.upsert(CollectionSnapshot(id: "mine", title: "Meins", assetIDs: ["a-298"])) }
        let made = try await romAndItsUndo(library)
        let undo = made.undo, rom = made.rom
        let reisen = try await folder("Reisen", in: library)
        let hooked = UndoHardeningTests.HookedLibrary(inner: library) { inv in
            guard var mine = inv["mine"], var album = inv[rom] else { return }
            mine.parentID = reisen
            inv.upsert(mine)
            album.assetIDs.insert("a-299")
            inv.upsert(album)
        }
        let undone = try await ChangeExecutor(library: hooked, store: InMemoryPlanStore()).execute(undo)
        #expect(state("Rom", in: undone) == Self.keptAlbum)
        #expect(state("Reisen", in: undone) == Self.keptFolder)
        #expect(state("Albumist", in: undone) == Self.keptFolder)
        #expect(undone.status == .completed, "\(undone.steps.map(\.state))")
        let inv = try await library.currentInventory()
        #expect(inv[rom]?.assetIDs == ["a-299"])
        #expect(inv["mine"]?.assetIDs == ["a-298"])
        #expect(inv.path(of: "mine") == ["Albumist", "Reisen"])
        #expect(await library.assets == allAssets)
    }

    /// The walk upwards needs no stack per folder level (Fable round 1, B3): on a thread with the stack of Swift's worker
    /// threads on iOS (512 kB), the recursive walk before overflowed from about 1,000 nested folders. 20,000 here.
    @Test func aDeepChainOfFoldersNeedsNoDeepStack() async {
        let depth = 20_000
        var collections = (0..<depth).map { i in
            CollectionSnapshot(id: CollectionID("f\(i)"), title: "F\(i)", kind: .folder, parentID: i == 0 ? nil : CollectionID("f\(i - 1)"))
        }
        collections.append(CollectionSnapshot(id: "rom", title: "Rom", parentID: CollectionID("f\(depth - 1)"), assetIDs: ["a-299"]))
        let after = CollectionInventory(collections)
        let plan = ChangePlan(id: AlbumistID("undo"), createdAt: Date(), confirmedAt: Date(), status: .running, baseline: [:],
                              baselineCollectionIDs: [], steps: [], conflicts: [], notes: [], resolvedKeys: [:])
        let counts: [Int] = await withCheckedContinuation { done in
            let thread = Thread {
                let stay = ChangeExecutor.foldersThatStay(after: after, plan: plan, kept: ["rom"], allowed: [])
                done.resume(returning: [stay.kept.count, stay.holdingOther.count])
            }
            thread.stackSize = 512 * 1024
            thread.start()
        }
        #expect(counts == [depth, depth])
    }

    func succeeded(_ state: StepState?) -> Bool {
        if case .succeeded? = state { return true }
        return false
    }
}
