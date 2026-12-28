import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// A name of separators only is none, and an album without photos is not made (BEFUNDE Z644). From `sollwerte.md` (A250, 3.40 to 3.54).
@Suite("No album without a name, none without photos")
struct NoNameNoPhotosTests {
    static let blank = ["–", "/", " – / ", "···", "", "  ", "—|,", "-"]

    static func trip(_ id: String = "rom", _ title: String = "Rom, Mai 2024", in folders: [String] = ["Italien"],
                     _ photos: Set<AssetID> = ["a", "b"]) -> AlbumProposal {
        AlbumProposal(id: AlbumistID(id), kind: .trip, title: title, folderPath: folders, assetIDs: photos)
    }

    static func plan(_ items: [ConfirmedProposal], _ inventory: CollectionInventory = CollectionInventory(),
                     overrides: OverrideSet = OverrideSet()) -> ChangePlan {
        var plan = OrganizationPlanner(rootFolderTitle: "Reisen").makePlan(from: items, inventory: inventory, overrides: overrides)
        plan.confirmedAt = Date()
        plan.status = .confirmed
        return plan
    }

    @Test("3.40: a new album takes the suggestion's name, and the card says so", arguments: blank)
    func aNewAlbumWithoutAName(typed: String) {
        let trip = Self.trip(), decision = ProposalDecision.createNew(title: typed, folderPath: nil)
        let plan = Self.plan([ConfirmedProposal(proposal: trip, decision: decision)])
        #expect(plan.steps.contains { if case .createAlbum(_, "Rom, Mai 2024", _) = $0.operation { true } else { false } })
        let outcome = ProposalOutcome(proposal: trip, decision: decision, userTitle: typed, match: nil, inventory: CollectionInventory())
        #expect(outcome.newAlbumName == "Rom, Mai 2024")
        #expect(UserTitle.stored(typed) == nil)
    }

    @Test("3.41: an album that is there keeps its name", arguments: blank)
    func anAlbumKeepsItsName(typed: String) {
        let album = CollectionSnapshot(id: "album", title: "Rom", assetIDs: ["a"]), inventory = CollectionInventory([album])
        for extend in [true, false] {
            let decision = ProposalDecision.renameExisting("album", newTitle: typed, extend: extend)
            let plan = Self.plan([ConfirmedProposal(proposal: Self.trip(), decision: decision)], inventory)
            #expect(plan.steps.map(\.operation) == (extend ? [.addAssets(album: .existing("album"), assets: ["b"])] : []))
            let outcome = ProposalOutcome(proposal: Self.trip(), decision: decision, userTitle: nil, match: nil, inventory: inventory)
            #expect(outcome == (extend ? .addsTo(album: "album", title: "Rom", newPhotos: 1) : .alreadyIn(album: "album", title: "Rom")))
        }
        let merge = ProposalDecision.merge(target: "album", sources: [], title: typed, folderPath: nil)
        #expect(Self.plan([ConfirmedProposal(proposal: Self.trip(), decision: merge)], inventory).steps.map(\.operation)
            == [.addAssets(album: .existing("album"), assets: ["b"])])
    }

    @Test("3.40, 3.42: photos put by hand into a new album without a name, whose suggestion has none either: nothing is made", arguments: blank)
    func anAlbumByHandWithoutAName(typed: String) {
        let byHand = AlbumProposal(id: AlbumistID("hand"), kind: .rule, title: typed, assetIDs: ["a", "b"], reliability: .certain)
        for decision: ProposalDecision in [.createNew(title: typed, folderPath: nil), .createNew(title: nil, folderPath: nil),
                                           .merge(target: nil, sources: [], title: typed, folderPath: nil)] {
            #expect(Self.plan([ConfirmedProposal(proposal: byHand, decision: decision)]).steps.isEmpty)
        }
        #expect(Self.plan([ConfirmedProposal(proposal: byHand, decision: .createNew(title: "Fest", folderPath: []))]).summary.newAlbums == 1)
    }

    @Test("3.43: the name is taken by an album, so it gets its days like any suggestion's")
    func aTakenName() {
        let trip = Self.trip(), there = CollectionInventory([CollectionSnapshot(id: "other", title: "Rom, Mai 2024", assetIDs: ["z"])])
        func names(_ title: String?) -> [String] {
            Self.plan([ConfirmedProposal(proposal: trip, decision: .createNew(title: title, folderPath: []))], there).steps.compactMap { step in
                if case .createAlbum(_, let title, _) = step.operation { title } else { nil }
            }
        }
        #expect(names("–") == names(nil) && names("–").count == 1)
    }

    @Test("A name with something in it stays", arguments: [("– Rom –", "Rom"), ("Rom/Florenz", "Rom/Florenz"), ("2024–2025", "2024–2025"), ("7", "7"),
                                                             ("?", "?"), ("🏝️", "🏝️")])
    func aNameStays(typed: String, name: String) {
        let plan = Self.plan([ConfirmedProposal(proposal: Self.trip(), decision: .createNew(title: typed, folderPath: nil))])
        #expect(plan.steps.contains { if case .createAlbum(_, name, _) = $0.operation { true } else { false } })
    }

    // MARK: Without photos

    @Test("3.50, 3.51, 3.53: all photos taken out: no album, no folder; one brought back: as before")
    func withoutPhotosNothingIsPlanned() {
        let empty = Self.trip("leer", "Oslo", in: ["Norwegen"], ["c"]), decision = ProposalDecision.createNew(title: nil, folderPath: nil)
        let out = OverrideSet([UserOverride(scope: .assetInSource("c", AlbumistID("leer")), decision: .neverAdd)])
        let item = ConfirmedProposal(proposal: empty, decision: decision)
        #expect(Self.plan([item], overrides: out).steps.isEmpty)
        #expect(Self.plan([ConfirmedProposal(proposal: empty, decision: decision, excluded: ["c"])]).steps.isEmpty)
        #expect(Self.plan([item]).summary.newAlbums == 1)
        let others: [ConfirmedProposal] = [Self.trip(), Self.trip("wien", "Wien", in: ["Österreich"], ["d"])].map {
            ConfirmedProposal(proposal: $0, decision: decision)
        }
        let plan = Self.plan(others + [item], overrides: out)
        #expect(plan.steps.map(\.operation) == Self.plan(others, overrides: out).steps.map(\.operation))
        #expect(plan.summary.newAlbums == 2 && plan.summary.newFolders == 3)
    }

    @Test("3.52: the photos leave the library after the preview: no empty album and no empty folder", arguments: [false, true])
    func photosGoneBeforeTheRun(someStay: Bool) async throws {
        let decision = ProposalDecision.createNew(title: nil, folderPath: nil)
        let trips = [Self.trip(), Self.trip("wien", "Wien", in: ["Österreich"], ["c", "d"])]
        let library = InMemoryPhotoLibrary(assets: someStay ? ["c"] : [])
        let done = try await ChangeExecutor(library: library, store: InMemoryPlanStore())
            .execute(Self.plan(trips.map { ConfirmedProposal(proposal: $0, decision: decision) }))
        let inventory = try await library.currentInventory()
        #expect(inventory.albums.map(\.title) == (someStay ? ["Wien"] : []))
        #expect(inventory.folders.map(\.title).sorted() == (someStay ? ["Reisen", "Österreich"] : []))
        #expect(done.freeAlbums(applied: true).albums.count == (someStay ? 1 : 0))
        let receipt = PlanReceipt(plan: done, inventory: inventory)
        #expect(!receipt.isComplete && receipt.problems == [StepState.photosGoneReason])
        // Nothing to make again: the photos are gone.
        #expect(RetryPlanner().retryPlan(for: done, current: inventory) == nil)
    }

    @Test("3.52: the app stopped while it made the folder or the album, and the photos have left the library since", arguments: [0, 1, 2])
    func photosGoneWhileCutOff(at cut: Int) async throws {
        for someStay in [false, true] {
            let library = InMemoryPhotoLibrary(assets: someStay ? ["a"] : [])
            var plan = Self.plan([ConfirmedProposal(proposal: Self.trip(), decision: .createNew(title: nil, folderPath: nil))])
            plan.status = .running
            var parent: CollectionID?
            for index in 0..<cut {
                guard case .createFolder(let key, let title, _) = plan.steps[index].operation else { Issue.record("no folder"); return }
                parent = try await library.createFolder(title: title, parent: parent, noted: { _ in })
                plan.resolvedKeys[key] = parent
                plan.steps[index].state = .succeeded(createdID: parent, verifiedAt: Date())
            }
            plan.steps[cut].state = .running(startedAt: Date())
            _ = try await ChangeExecutor(library: library, store: InMemoryPlanStore()).execute(plan)
            let inventory = try await library.currentInventory()
            #expect(inventory.albums.map(\.title) == (someStay ? ["Rom, Mai 2024"] : []))
            // What was made before the app stopped is there; nothing new without a photo.
            #expect(inventory.folders.count == (someStay ? 2 : cut))
        }
    }
}
