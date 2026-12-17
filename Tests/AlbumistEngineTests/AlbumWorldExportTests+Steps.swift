import Foundation
@testable import AlbumistEngine
import AlbumistCore
import AlbumistTestSupport

/// The moments of an album trace: Photos as it is, what the preview showed, and the app's own steps to carry a plan out,
/// plan again and undo it, as the app runs them (`AppModel`).
extension AlbumWorldExportTests {
    static func nullable(_ text: String?) -> Any {
        text.map { $0 as Any } ?? NSNull()
    }

    /// Photos at one moment: every album and folder with its name and place, and the photos.
    static func moment(_ step: String, _ w: World, _ sha: String) async throws -> [String: Any] {
        let inventory = try await w.photos.currentInventory()
        let photos = await w.photos.assets.map(\.rawValue).sorted()
        var albums: [String: Any] = [:], folders: [String: Any] = [:]
        for c in inventory.collections.values {
            let parent = nullable(c.parentID?.rawValue)
            if c.kind == .folder {
                folders[c.id.rawValue] = [c.title, parent]
            } else {
                albums[c.id.rawValue] = ["title": c.title, "folder": parent, "kind": c.kind.rawValue,
                                         "members": c.assetIDs.map(\.rawValue).sorted()]
            }
        }
        return ["step": step, "fixture_sha256": sha, "albums": albums, "folders": folders, "all_ids": photos]
    }

    /// The ids Photos gave the plan's new albums and folders, by their key in the plan.
    static func created(_ executed: ChangePlan) -> [String: String] {
        var made: [String: String] = [:]
        for step in executed.steps {
            guard case .succeeded(let created?, _) = step.state else { continue }
            switch step.operation {
            case .createAlbum(let key, _, _), .createFolder(let key, _, _): made[key] = created.rawValue
            default: break
            }
        }
        return made
    }

    static func folderID(_ ref: FolderRef, made: [String: String]) -> Any {
        switch ref {
        case .topLevel: NSNull()
        case .existing(let id): id.rawValue
        case .planned(let key): made[key] ?? "planned:\(key)"
        }
    }

    /// What the preview showed, with the ids Photos gave the new album and folders once carried out.
    static func operation(_ plan: ChangePlan, executed: ChangePlan, selection: Selection, inventory: CollectionInventory) -> [String: Any] {
        let made = created(executed)
        var shown: [String: Any] = ["kind": "none", "album": nullable(selection.album), "title": NSNull(), "folder": NSNull()]
        if let id = selection.album, let existing = inventory[CollectionID(id)] {
            shown["title"] = existing.title
            shown["folder"] = nullable(existing.parentID?.rawValue)
        }
        var members: [String] = [], others: [String] = []
        for step in plan.steps {
            switch step.operation {
            case .createAlbum(let key, let name, let parent):
                shown.merge(["kind": "create", "album": made[key] ?? "planned:\(key)", "title": name,
                             "folder": folderID(parent, made: made)]) { _, new in new }
            case .addAssets(let ref, let assets):
                members += assets.map(\.rawValue)
                if case .existing(let id) = ref, shown["kind"] as? String == "none" { shown.merge(["kind": "add", "album": id.rawValue]) { _, new in new } }
            case .createFolder(let key, let name, _):
                others.append("createFolder \(name) -> \(made[key] ?? key)")
            default:
                others.append(String(describing: step.operation))
            }
        }
        shown["members"] = members.sorted()
        shown["other_steps"] = others
        return shown
    }

    /// What the app would plan for the same trip after a second analysis: its own recommendation for the suggestion that
    /// holds the trip now (`ProposalDecision.recommended`), planned on the album check's inventory like "Übernehmen".
    static func secondPlan(target: Set<AssetID>, in w: World) async throws -> (operations: [String], match: Any) {
        let snapshot = try await w.pipeline.latestProposals()
        guard let proposal = snapshot?.proposals.first(where: { $0.assetIDs == target }) else {
            return (["the trip is no suggestion any more"], NSNull())
        }
        let match = snapshot?.matches[proposal.id]
        let check = try await ManagedAlbumCheck(store: w.store, library: w.photos).run(access: .full)
        let plan = OrganizationPlanner(rootFolderTitle: w.settings.rootFolderTitle)
            .makePlan(from: [ConfirmedProposal(proposal: proposal, decision: .recommended(for: proposal, match: match))],
                      inventory: check.inventory, overrides: OverrideSet(try await w.store.overrides()))
        return (plan.steps.map { String(describing: $0.operation) }, nullable(match?.status.rawValue))
    }

    /// `AppModel.run` and `finalize`, as `LifecycleExportTests.carryOut`: the plan confirmed and carried out with the store
    /// as its record, Photos read and stored, Albumist's albums recorded, the plan finalized and the suggestions matched again.
    static func carryOut(_ plan: ChangePlan, in w: World) async throws -> ChangePlan {
        var confirmed = plan
        if confirmed.status == .draft { confirmed.status = .confirmed }
        if confirmed.confirmedAt == nil { confirmed.confirmedAt = Date() }
        let result = try await ChangeExecutor(library: w.photos, store: w.store).execute(confirmed)
        guard result.status == .completed || result.status == .completedWithErrors else {
            throw Refused(reason: "the plan ended \(result.status), the app would not finalize it")
        }
        let after = try await w.photos.currentInventory()
        try await w.store.saveInventory(after)
        let states = ManagedAlbumTracker().record(result, into: try await w.store.managedAlbums(), inventory: after)
        var done = result
        done.finalizedAt = Date()
        try await w.store.finalize(done, managedAlbums: states, values: [:])
        await w.reader.set(inventory: after)
        _ = try await w.pipeline.rematch()
        return done
    }

    /// `AppModel.undo`, as `LifecycleExportTests.undo`.
    static func undo(_ executed: ChangePlan, in w: World) async throws -> ChangePlan {
        let check = try await ManagedAlbumCheck(store: w.store, library: w.photos).run(access: .full)
        guard let stored = try await w.store.plan(executed.id) else { throw Refused(reason: "the applied plan is not in the history") }
        let plan = UndoPlanner().undoPlan(for: stored, albums: check.managedAlbums, current: check.inventory,
                                          foldersByAlbumist: try await w.store.collectionsMadeByAlbumist(),
                                          keptForOthers: try await w.store.keptForOthers(undoing: stored),
                                          earlierUndos: try await w.store.reverts(of: stored.id))
        if let refusal = PlanGate.refusal(for: plan, interrupted: try await w.store.openInterruptedPlan()) {
            throw Refused(reason: "PlanGate refused the undo: \(refusal)")
        }
        return try await carryOut(plan, in: w)
    }
}
