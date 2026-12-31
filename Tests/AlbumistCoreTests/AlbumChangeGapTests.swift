import Foundation
import Testing
@testable import AlbumistCore

/// Mistakes in albums, undo and retry that no test noticed before: found by ChatGPT (Research PR 251, 31.12.2026),
/// each one proven with the mistake built in.
@Suite("Gaps in album changes (part 30)")
struct AlbumChangeGapTests {
    @Test func anUncertainUndoNamesBothWritesToTheSameAlbum() throws {
        let steps = [
            PlanStep(id: "first-add", operation: .addAssets(album: .existing("own"), assets: ["a", "missing"]),
                     sourceID: nil),
            PlanStep(id: "second-add", operation: .addAssets(album: .existing("own"), assets: ["b"]),
                     sourceID: nil),
        ]
        var record = ExecutionRecord()
        record.unclear["first-add"] = ["a", "missing"]
        record.media["second-add"] = ["b"]
        record.unverified = ["second-add"]
        let plan = DeleteQuestionNoteTests.plan(steps, record: record)
        let inventory = CollectionInventory([
            CollectionSnapshot(id: "own", title: "Eigenes Album", assetIDs: ["a", "b", "own-photo"])
        ])
        let remainder = UndoRemainder(plan: plan, current: inventory)
        #expect(remainder.collections.isEmpty)
        #expect(remainder.photos.map(\.album) == [CollectionID("own")])
        let row = try #require(remainder.photos.first)
        let uncertain: Set<AssetID> = ["a", "b"]
        #expect(row.assets == uncertain)
    }

    @Test func keepingAnInterruptedPlanFindsAllItsNowEmptyAncestorFolders() {
        let verified = Date(timeIntervalSince1970: 1)
        let steps = [
            PlanStep(id: "outer", operation: .createFolder(key: "outer", title: "Reisen", parent: .topLevel),
                     sourceID: nil, state: .succeeded(createdID: "f1", verifiedAt: verified)),
            PlanStep(id: "inner", operation: .createFolder(key: "inner", title: "Italien", parent: .planned("outer")),
                     sourceID: nil, state: .succeeded(createdID: "f2", verifiedAt: verified)),
            PlanStep(id: "album", operation: .createAlbum(key: "album", title: "Rom", parent: .planned("inner")),
                     sourceID: nil, state: .succeeded(createdID: "a1", verifiedAt: verified)),
            PlanStep(id: "fill", operation: .addAssets(album: .planned("album"), assets: ["p"]),
                     sourceID: nil, state: .skipped(reason: StepState.leftByUserReason)),
        ]
        let plan = DeleteQuestionNoteTests.plan(steps, resolved: ["outer": "f1", "inner": "f2", "album": "a1"])
        let outer = CollectionSnapshot(id: "f1", title: "Reisen", kind: .folder, childIDs: ["f2"])
        let inner = CollectionSnapshot(id: "f2", title: "Italien", kind: .folder, parentID: "f1", childIDs: ["a1"])
        let rome = CollectionSnapshot(id: "a1", title: "Rom", parentID: "f2")
        let emptyBranch: Set<CollectionID> = ["a1", "f2", "f1"]
        #expect(plan.leftEmptyWithFolders(in: CollectionInventory([outer, inner, rome])) == emptyBranch)

        let own = CollectionSnapshot(id: "own", title: "Eigene Fotos", parentID: "f1", assetIDs: ["mine"])
        var withOwn = outer
        withOwn.childIDs.append(own.id)
        let onlyInner: Set<CollectionID> = ["a1", "f2"]
        #expect(plan.leftEmptyWithFolders(in: CollectionInventory([withOwn, inner, rome, own])) == onlyInner)
    }

    @Test func aNewPreviewAfterHandoverCanBecomeStaleAgain() {
        var freshness = PlanFreshness()
        freshness.made(after: 2)
        freshness.handOver()
        #expect(!freshness.isStale(changes: 3))
        freshness.made(after: 3)
        #expect(!freshness.isStale(changes: 3))
        #expect(freshness.isStale(changes: 4))
    }

    @Test func unfinishedRetriesDoNotHideTheLastSettledResult() {
        var first = DeleteQuestionNoteTests.plan([])
        first.id = AlbumistID("first")
        var settled = DeleteQuestionNoteTests.plan([])
        settled.id = AlbumistID("settled")
        settled.retries = first.id
        settled.status = .completedWithErrors
        var pending = DeleteQuestionNoteTests.plan([])
        pending.id = AlbumistID("pending")
        pending.retries = settled.id
        pending.status = .running

        #expect(RetryPlanner.standing(for: first, plans: [first, settled, pending], undone: []).id == settled.id)
        pending.status = .completed
        #expect(RetryPlanner.standing(for: first, plans: [first, settled, pending], undone: []).id == pending.id)
    }
}
