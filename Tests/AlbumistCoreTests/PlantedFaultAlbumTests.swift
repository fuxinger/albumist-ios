import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Gaps found by planting faults on the Oracle server (A251): each of these faults in the code that makes and takes back
/// albums got past every test on 28.12.2026. A test names the fault it now catches.
@Suite("Planted faults: albums made and taken back")
struct PlantedFaultAlbumTests {
    let planner = OrganizationPlanner(rootFolderTitle: "Albumist")
    static let root = CollectionSnapshot(id: "root", title: "Albumist", kind: .folder)

    func confirmed(_ plan: ChangePlan) -> ChangePlan {
        var plan = plan
        (plan.confirmedAt, plan.status) = (Date(), .confirmed)
        return plan
    }

    /// The plan for "Italien" in "Albumist", as the app was closed in while the album was being made.
    func closedWhileMakingItaly(_ library: InMemoryPhotoLibrary) async throws -> ChangePlan {
        let italy = AlbumProposal(id: AlbumistID("italy"), kind: .trip, title: "Italien", folderPath: [], assetIDs: ["a"])
        var plan = confirmed(planner.makePlan(from: [ConfirmedProposal(proposal: italy, decision: .createNew(title: nil, folderPath: nil))],
                                              inventory: try await library.currentInventory()))
        let create = try #require(plan.steps.firstIndex { if case .createAlbum = $0.operation { true } else { false } })
        plan.steps[create].state = .running(startedAt: Date())
        plan.status = .running
        return plan
    }

    // MARK: After an interruption

    /// Faults: the album's place, or that it is an album at all, is no longer asked. An empty album "Italien" the user made elsewhere,
    /// or an empty folder of that name, is not what the interrupted step left behind: it stays empty, and the album is made.
    @Test(arguments: [CollectionSnapshot(id: "users", title: "Italien"),
                      CollectionSnapshot(id: "users", title: "Italien", kind: .folder, parentID: "root")])
    func onlyAnAlbumInItsPlaceIsTakenOver(_ users: CollectionSnapshot) async throws {
        let library = InMemoryPhotoLibrary(assets: ["a"], collections: [Self.root])
        let plan = try await closedWhileMakingItaly(library)
        await library.userEdit { $0.upsert(users) }
        let done = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(plan)
        let inventory = try await library.currentInventory()
        #expect(done.record?.adoptedKeys.isEmpty == true && !done.resolvedKeys.values.contains("users"))
        #expect(inventory["users"] == users, "\(String(describing: inventory["users"]))")
        let made = try #require(inventory.albums.first { $0.title == "Italien" && $0.id != "users" })
        #expect(made.parentID == "root" && made.assetIDs == ["a"] && done.status == .completed)
    }

    /// Fault: which album a step made or took over is not written down. The photos then have no album to go into.
    @Test func theAlbumTakenOverGetsItsPhotos() async throws {
        let library = InMemoryPhotoLibrary(assets: ["a"], collections: [Self.root])
        let plan = try await closedWhileMakingItaly(library)
        await library.userEdit { $0.upsert(CollectionSnapshot(id: "left", title: "Italien", parentID: "root")) }
        let done = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(plan)
        #expect(done.status == .completed && done.resolvedKeys.values.contains("left"), "\(done.steps.map(\.state))")
        #expect(try await library.currentInventory()["left"]?.assetIDs == ["a"])
    }

    // MARK: Taking back

    /// Fault: the undo of the later of two changes deletes the album both filled without saying what it may hold. A photo the user puts
    /// in after the undo was planned would lose its album.
    @Test func theLaterUndoKeepsAnAlbumWithAPhotoOfTheUsers() async throws {
        let pair = TwoPlansOneAlbumTests()
        let world = TwoPlansOneAlbumTests.World(library: InMemoryPhotoLibrary(assets: pair.allAssets))
        let first = try await world.run(pair.planner.makePlan(from: [pair.newAlbum("p", "Rom", ids("a", 0..<10))],
                                                              inventory: try await world.library.currentInventory()))
        let rome = try #require(world.states.first { $0.lastKnownTitle == "Rom" }).albumID
        let second = try await world.run(pair.planner.makePlan(from: [pair.extend("q", rome, ids("a", 0..<15))],
                                                               inventory: try await world.library.currentInventory()))
        _ = try await world.undo(first)
        let undo = try await world.undoPlan(second)
        #expect(undo.deleteGuards?[rome] == ids("a", 0..<15))
        await world.library.userEdit { inventory in
            guard var album = inventory[rome] else { return }
            album.assetIDs.insert("a-99")
            inventory.upsert(album)
        }
        _ = try await world.run(undo)
        #expect(try await world.members(rome) == ["a-99"])
    }

    /// Faults: an undo takes any empty folder of Albumist's with it, or forgets the one an album is moved back out of. Only a folder it
    /// empties itself goes: "Leer" was empty before.
    @Test func onlyAFolderTheUndoEmptiesGoes() {
        let folders = ["leer", "italien"].map { CollectionSnapshot(id: CollectionID($0), title: $0, kind: .folder) }
        let inventory = CollectionInventory(folders + [CollectionSnapshot(id: "rom", title: "Rom", parentID: "italien", assetIDs: ["a"])])
        var moved = ChangePlan(id: AlbumistID("move"), createdAt: Date(), confirmedAt: Date(), status: .completed, baseline: [:],
                               baselineCollectionIDs: [], steps: [], conflicts: [], notes: [], resolvedKeys: [:])
        moved.steps = [PlanStep(id: "m", operation: .moveCollection("rom", from: nil, to: .existing("italien")), sourceID: nil,
                                state: .succeeded(createdID: nil, verifiedAt: Date()))]
        let undo = UndoPlanner().undoPlan(for: moved, current: inventory, foldersByAlbumist: ["leer", "italien"])
        let deleted = undo.steps.compactMap { if case .deleteCollection(let id, _) = $0.operation { id } else { nil } }
        #expect(deleted == ["italien"], "\(undo.steps.map(\.operation))")
    }

    /// Fault: albums that are gone already are asked for again. iOS would ask the user about deleting nothing.
    @Test func whatIsGoneAlreadyIsNotDeletedAgain() async throws {
        let library = InMemoryPhotoLibrary(assets: ["a"], collections: [Self.root])
        let italy = AlbumProposal(id: AlbumistID("italy"), kind: .trip, title: "Italien", folderPath: [], assetIDs: ["a"])
        let executor = ChangeExecutor(library: library, store: InMemoryPlanStore())
        let done = try await executor.execute(confirmed(planner.makePlan(
            from: [ConfirmedProposal(proposal: italy, decision: .createNew(title: nil, folderPath: nil))], inventory: try await library.currentInventory())))
        let undo = confirmed(UndoPlanner().undoPlan(for: done, current: try await library.currentInventory()))
        #expect(undo.deletesCollections)
        await library.userEdit { inventory in inventory.albums.forEach { inventory.remove($0.id) } }
        let undone = try await executor.execute(undo)
        #expect(await library.deleteRequests == 0)
        #expect(undone.status == .completed, "\(undone.steps.map(\.state))")
    }

    // MARK: What may be taken over unseen

    /// Faults: an album of the user's that holds much more, or a second album of a name, is no longer kept for the user to look at.
    @Test func aBroaderAlbumOrASecondOfItsNameIsNeverTakenUnseen() {
        let trip = AlbumProposal(id: AlbumistID("trip"), kind: .trip, title: "Rom", folderPath: [], assetIDs: ids("a", 0..<20), reliability: .certain)
        func match(_ status: MatchStatus, _ relation: AlbumRelation, reasons: [MatchReason] = []) -> MatchResult {
            let best = MatchCandidate(albumID: "users", albumTitle: "Rom", metrics: OverlapMetrics(proposalCount: 20, albumCount: 30, intersection: 20),
                                      relation: relation, nameSimilarity: 1, score: 1, isEditable: true)
            return MatchResult(proposalID: trip.id, status: status, best: best, alternatives: [], sameNameAlbums: [], reasons: reasons)
        }
        #expect(ProposalDecision.isSafeToAcceptUnseen(trip, match: match(.extendable, .partOfProposal)))
        #expect(!ProposalDecision.isSafeToAcceptUnseen(trip, match: match(.extendable, .broaderCollection)))
        #expect(!ProposalDecision.isSafeToAcceptUnseen(trip, match: match(.extendable, .partialOverlap)))
        #expect(!ProposalDecision.isSafeToAcceptUnseen(trip, match: match(.nameConflict, .partialOverlap,
                                                                          reasons: [.sameNameDifferentContent(album: "Rom", sharedItems: 3)])))
    }

    // MARK: What the result says

    /// Faults: what an earlier step of an album could not do is forgotten once a later one succeeds, and a step whose outcome Photos did not
    /// confirm is left out.
    @Test func theResultKeepsWhatFailedAndWhatIsOpen() throws {
        let now = Date()
        func receipt(_ steps: [(PlannedOperation, StepState, open: Bool)]) -> PlanReceipt {
            var plan = ChangePlan(id: AlbumistID("p"), createdAt: now, confirmedAt: now, status: .completedWithErrors, baseline: [:],
                                  baselineCollectionIDs: [], steps: [], conflicts: [], notes: [], resolvedKeys: [:])
            plan.steps = steps.enumerated().map { PlanStep(id: "s\($0)", operation: $1.0, sourceID: nil, state: $1.1) }
            var record = ExecutionRecord()
            for (index, step) in steps.enumerated() where step.open { record.unverified.insert("s\(index)") }
            plan.record = record
            return PlanReceipt(plan: plan, inventory: CollectionInventory([CollectionSnapshot(id: "x", title: "Rom")]))
        }
        let done = StepState.succeeded(createdID: nil, verifiedAt: now), failed = StepState.failed(reason: "no"), running = StepState.running(startedAt: now)
        for operation in [PlannedOperation.addAssets(album: .existing("x"), assets: ["a"]), .removeAssets(album: "x", assets: ["a"])] {
            let first = try #require(receipt([(operation, failed, false), (operation, done, false)]).albums.first)
            #expect(first.failed && !first.unconfirmed, "\(operation)")
            let open = try #require(receipt([(operation, running, true), (operation, done, false)]).albums.first)
            #expect(open.unconfirmed && !open.failed, "\(operation)")
        }
        for operation in [PlannedOperation.createAlbum(key: "k", title: "Rom", parent: .topLevel), .deleteCollection("x", title: "Rom")] {
            #expect(receipt([(operation, failed, false)]).albums.first?.failed == true, "\(operation)")
            #expect(receipt([(operation, running, true)]).albums.first?.unconfirmed == true, "\(operation)")
            #expect(receipt([(operation, .pending, false)]).albums.isEmpty, "\(operation)")
        }
        // Taking its photos out went wrong, taking the album away worked: one line, and it still says that something went wrong.
        let both = receipt([(.removeAssets(album: "x", assets: ["a"]), failed, false), (.deleteCollection("x", title: "Rom"), done, false)]).albums
        #expect(both.map(\.change) == [.deleted] && both.first?.failed == true)
    }
}
