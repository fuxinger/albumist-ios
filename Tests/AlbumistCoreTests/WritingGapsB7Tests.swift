import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// A148 B7 (Fable test plan, point 12): 30 faults planted one at a time in creating albums, undo, purchase, local time
/// and matching (Research `kampagnen/mutanten/b7`, run 50039018103, 17.12.2026). All Linux tests let ten of them
/// through. Each test here catches one or two of them (named in its comment) and checks what the code's own comments
/// promise. B7-03 needs no test: `OverrideSet.mayAdd(_:toSource:)` already leaves out ignored photos, so taking out the
/// second check of them changes nothing.
@Suite("B7: what the mutation probe found in creating albums and undo")
struct WritingGapsB7Tests {
    let planner = OrganizationPlanner(rootFolderTitle: "Albumist", chunkSize: 50)

    func confirmed(_ plan: ChangePlan) -> ChangePlan {
        var p = plan
        p.confirmedAt = Date()
        p.status = .confirmed
        return p
    }

    func newAlbum(_ id: String, _ title: String, _ path: [String], _ assets: Set<AssetID>) -> ConfirmedProposal {
        ConfirmedProposal(proposal: AlbumProposal(id: AlbumistID(id), kind: .trip, title: title, folderPath: path, assetIDs: assets),
                          decision: .createNew(title: nil, folderPath: nil))
    }

    /// Photos doing a little less than asked: the album lands at the top level whatever folder was asked for, or the
    /// last photo of an add does not arrive.
    struct ShortchangingLibrary: PhotoLibraryWriting {
        let inner: InMemoryPhotoLibrary
        var albumsAtTopLevel = false
        var dropsLastPhoto = false
        func canWrite() async -> Bool { await inner.canWrite() }
        func currentInventory() async throws -> CollectionInventory { try await inner.currentInventory() }
        func availableAssets(_ ids: [AssetID]) async throws -> Set<AssetID> { try await inner.availableAssets(ids) }
        func collection(_ id: CollectionID) async throws -> CollectionSnapshot? { try await inner.collection(id) }
        func createFolder(title: String, parent: CollectionID?) async throws -> CollectionID {
            try await inner.createFolder(title: title, parent: parent)
        }
        func createAlbum(title: String, parent: CollectionID?) async throws -> CollectionID {
            try await inner.createAlbum(title: title, parent: albumsAtTopLevel ? nil : parent)
        }
        func addAssets(_ assets: [AssetID], to album: CollectionID) async throws {
            try await inner.addAssets(dropsLastPhoto ? Array(assets.dropLast()) : assets, to: album)
        }
        func removeAssets(_ assets: [AssetID], from album: CollectionID) async throws { try await inner.removeAssets(assets, from: album) }
        func renameCollection(_ id: CollectionID, to title: String) async throws { try await inner.renameCollection(id, to: title) }
        func moveCollection(_ id: CollectionID, from oldParent: CollectionID?, to newParent: CollectionID?) async throws {
            try await inner.moveCollection(id, from: oldParent, to: newParent)
        }
        func deleteCollection(_ id: CollectionID) async throws { try await inner.deleteCollection(id) }
        func deleteCollections(_ ids: [CollectionID]) async throws { try await inner.deleteCollections(ids) }
    }

    func run(_ library: ShortchangingLibrary) async throws -> ChangePlan {
        let plan = planner.makePlan(from: [newAlbum("r", "Rom", ["Reisen"], ids("a", 0..<20))], inventory: try await library.currentInventory())
        return try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(confirmed(plan))
    }

    /// B7-06: Photos made "Rom", but not in the folder "Reisen" asked for. The step is not done (if it is unclear
    /// whether a step worked, it counts as not done), so the app never says the album is where the plan put it.
    @Test func anAlbumMadeInAnotherPlaceIsNotDone() async throws {
        let library = ShortchangingLibrary(inner: InMemoryPhotoLibrary(assets: ids("a", 0..<20)), albumsAtTopLevel: true)
        let done = try await run(library)
        let create = try #require(done.steps.first { if case .createAlbum = $0.operation { true } else { false } })
        #expect(create.state == .failed(reason: "created collection could not be verified"))
        #expect(done.status != .completed)
    }

    /// B7-02: one photo of the add did not arrive. The add is not done, and only the 19 that arrived are written down
    /// as Albumist's (the rest is offered again, never taken for done).
    @Test func anAddOfWhichPartArrivedIsNotDone() async throws {
        let library = ShortchangingLibrary(inner: InMemoryPhotoLibrary(assets: ids("a", 0..<20)), dropsLastPhoto: true)
        let done = try await run(library)
        let add = try #require(done.steps.first { if case .addAssets = $0.operation { true } else { false } })
        #expect(add.state == .failed(reason: "added media could not be verified"))
        #expect(done.status != .completed)
        #expect(done.record?.media[add.id]?.count == 19)
    }

    /// B7-09, B7-10: the albums a plan made itself, the only ones where what is in them after an interruption is
    /// Albumist's (`ChangePlan.createdVerifiably`, audit 2, 1.1 and 1.7): one it made, also when only the check
    /// afterwards failed; never one found by its name after an interruption (adopted), one not made yet, or the user's.
    @Test func onlyAnAlbumThePlanMadeItselfIsItsOwn() {
        func create(_ key: String, _ state: StepState) -> PlanStep {
            PlanStep(id: key, operation: .createAlbum(key: key, title: key, parent: .topLevel), sourceID: nil, state: state)
        }
        var record = ExecutionRecord()
        record.adoptedKeys = ["found"]
        var plan = ChangePlan(id: AlbumistID("b7"), createdAt: Date(), confirmedAt: Date(), status: .running, baseline: [:],
                              baselineCollectionIDs: [], steps: [
                                  create("made", .succeeded(createdID: "made-id", verifiedAt: Date())),
                                  create("checkFailed", .failed(reason: "created collection could not be verified")),
                                  create("found", .succeeded(createdID: "found-id", verifiedAt: Date())),
                                  create("open", .pending),
                              ], conflicts: [], notes: [],
                              resolvedKeys: ["made": "made-id", "checkFailed": "failed-id", "found": "found-id", "open": "open-id"])
        plan.record = record
        #expect(plan.createdVerifiably("made-id"))
        #expect(plan.createdVerifiably("failed-id"))
        #expect(!plan.createdVerifiably("found-id"))
        #expect(!plan.createdVerifiably("open-id"))
        #expect(!plan.createdVerifiably("sommer"))
    }

    /// B7-05: a folder of the same name somewhere else is not the folder the plan wants. The user's "Familie/Reisen"
    /// is not "Reisen" at the top, and a "Reisen" at the top is not "Albumist/Reisen": the new album goes into a new
    /// folder in the right place, never into the user's folder.
    @Test func aFolderOfTheSameNameElsewhereIsNotTaken() {
        func folders(_ plan: ChangePlan) -> [String: FolderRef] {
            var made: [String: FolderRef] = [:]
            for step in plan.steps { if case .createFolder(_, let title, let parent) = step.operation { made[title] = parent } }
            return made
        }
        func albumParent(_ plan: ChangePlan) -> FolderRef? {
            plan.steps.lazy.compactMap { step -> FolderRef? in
                if case .createAlbum(_, "Rom", let parent) = step.operation { parent } else { nil }
            }.first
        }
        let nested = CollectionInventory([
            CollectionSnapshot(id: "familie", title: "Familie", kind: .folder, childIDs: ["reisen-familie"]),
            CollectionSnapshot(id: "reisen-familie", title: "Reisen", kind: .folder, parentID: "familie"),
        ])
        let flat = OrganizationPlanner(rootFolderTitle: "", chunkSize: 50).makePlan(
            from: [newAlbum("r", "Rom", ["Reisen"], ids("a", 0..<5))], inventory: nested)
        #expect(folders(flat) == ["Reisen": .topLevel])
        #expect(albumParent(flat) == .planned("folder:Reisen"))

        let beside = CollectionInventory([
            CollectionSnapshot(id: "albumist", title: "Albumist", kind: .folder),
            CollectionSnapshot(id: "reisen-oben", title: "Reisen", kind: .folder),
        ])
        let inRoot = planner.makePlan(from: [newAlbum("r", "Rom", ["Reisen"], ids("a", 0..<5))], inventory: beside)
        #expect(folders(inRoot) == ["Reisen": .existing("albumist")])
        #expect(albumParent(inRoot) != .existing("reisen-oben"))
    }
}
