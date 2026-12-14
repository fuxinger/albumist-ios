import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// K6 (`UndoCampaignTests`): one change and its undo, step by step (`undoGivesTheUserTheirLibraryBack`).
extension UndoCampaignTests {
    /// The seed's library, decisions and the way the run goes, drawn in this order.
    static func scenario(seed: Int) async throws -> Scenario {
        var rng = Random(seed: seed)
        let (assets, before) = library(&rng)
        let items = decisions(&rng, assets: assets, before: before)
        let root = rng.chance(70) ? "" : "Albumist"
        let planner = OrganizationPlanner(rootFolderTitle: root, chunkSize: Int.random(in: 2...40, using: &rng))
        let modeRoll = Int.random(in: 0..<100, using: &rng)
        let mode: Mode = modeRoll < 60 ? .plain : modeRoll < 80 ? .interruptedApply : .interruptedUndo
        let declines = mode != .interruptedApply && rng.chance(20)
        let ignores = mode == .plain && !declines && rng.chance(10)
        let editCount = rng.chance(25) ? 0 : Int.random(in: 1...8, using: &rng)
        let lateEdit = mode == .plain && rng.chance(15)
        let endAt = Int.random(in: 0...30, using: &rng)
        let store = try AlbumistStore(url: nil)
        let photos = InMemoryPhotoLibrary(assets: Set(assets), collections: Array(before.collections.values))
        let plan = confirmed(planner.makePlan(from: items, inventory: before, overrides: OverrideSet(try await store.overrides())))
        let note = "seed \(seed) mode \(mode.rawValue) root \"\(root)\" steps \(plan.steps.count) assets \(assets.count) "
            + "collections \(before.collections.count)"
        return Scenario(seed: seed, rng: rng, assets: assets, before: before, mode: mode, declines: declines, ignores: ignores,
                        lateEdit: lateEdit, editCount: editCount, endAt: endAt, store: store, library: photos, plan: plan, note: note)
    }

    /// The change: whole and finalized, or cut off after `endAt` journal writes.
    static func change(_ run: inout Scenario) async throws {
        if run.mode == .interruptedApply {
            do {
                _ = try await ChangeExecutor(library: run.library, store: EndingJournal(run.store, saves: run.endAt)).execute(run.plan)
                run.executed = try await run.store.plan(run.plan.id)
            } catch is JournalEnded {
                run.executed = try await run.store.plan(run.plan.id)
            }
            run.note += " endAt \(run.endAt)"
        } else {
            let done = try await ChangeExecutor(library: run.library, store: run.store).execute(run.plan)
            #expect(done.status == .completed || done.status == .completedWithErrors, Comment(rawValue: run.note))
            try await finalize(done, in: run.store, library: run.library)
            run.executed = done
        }
        run.after = try await run.library.currentInventory()
    }

    /// The user in Photos (no album check after a cut-off change).
    static func userInPhotos(_ run: inout Scenario) async throws {
        let scene = UserScene(library: run.library, store: run.mode == .interruptedApply ? nil : run.store, assets: run.assets,
                              albumistAdded: albumistAdded(before: run.before, after: run.after))
        var rng = run.rng
        var model = run.model
        try await userEdits(&rng, count: run.editCount, scene: scene, model: &model)
        run.rng = rng
        run.model = model
        run.edited = try await run.library.currentInventory()
    }

    /// "Alles rückgängig machen" of the change the app left cut off.
    static func undoInterrupted(_ run: Scenario) async throws -> UndoOutcome {
        var outcome = UndoOutcome()
        guard let interrupted = run.executed, interrupted.steps.contains(where: { $0.state != .pending }) else { return outcome }
        let settled = try await ChangeExecutor(library: run.library, store: run.store).reconcileInterrupted(interrupted)
        let taking = InterruptedPlanUndo(settled: settled, current: try await run.library.currentInventory())
        outcome.remainder = taking.remainder
        if debugSeed == "\(run.seed)" {
            print("DEBUG settled\n" + settled.steps.map { "  \($0.operation) → \($0.state)" }.joined(separator: "\n")
                  + "\n  resolved \(settled.resolvedKeys) adopted \(settled.record?.adoptedKeys ?? [])\nDEBUG kept \(taking.kept.status)\nDEBUG undo\n"
                  + (taking.undo?.steps.map { "  \($0.operation)" }.joined(separator: "\n") ?? "  none"))
        }
        if let undo = taking.undo {
            outcome.steps = undo.steps.count
            let undone = try await ChangeExecutor(library: run.library, store: run.store).execute(undo)
            outcome.status = undone.status
            #expect(taking.cancelsPlan(after: undone) == (undone.status == .completed && outcome.remainder.isEmpty), Comment(rawValue: run.note))
        }
        outcome.remainder = UndoRemainder(plan: taking.kept, current: try await run.library.currentInventory())
        return outcome
    }

    /// "Rückgängig" of a change that ran: the iOS question declined or ignored once, a photo put in while iOS asks, the
    /// undo cut off and continued at the next launch, then "Rest rückgängig machen" when something is left.
    static func undoApplied(_ run: inout Scenario, _ executed: ChangePlan) async throws -> UndoOutcome {
        if run.declines { await run.library.setDeletionBehavior(.declined, times: 1) }
        if run.ignores { await run.library.setDeletionBehavior(.silentlyIgnored, times: 1) }
        let undo = try await appUndo(executed, store: run.store, library: run.library)
        if run.lateEdit { try await putPhotoInWhileIOSAsks(&run, undo: undo) }
        var undone = try await runUndo(&run, undo, of: executed)
        try await finalize(undone, in: run.store, library: run.library)
        undone = try await undoTheRest(&run, after: undone, of: executed)
        var outcome = UndoOutcome()
        outcome.steps = undo.steps.count
        outcome.status = undone.status
        outcome.lines = undone.steps.map { "  \($0.operation) → \($0.state)" }
        let failedFolders = undone.steps.compactMap { step -> CollectionID? in
            guard case .deleteCollection(let id, _) = step.operation, case .failed(let reason) = step.state,
                  reason == "folder is not empty" else { return nil }
            return id
        }
        outcome.failedFolders = failedFolders
        outcome.allFailedAreFolders = undone.steps.allSatisfy { step in
            guard case .failed = step.state else { return true }
            if case .deleteCollection(let id, _) = step.operation { return failedFolders.contains(id) }
            return false
        }
        outcome.remainder = UndoRemainder(plan: executed, current: try await run.library.currentInventory())
        let kept = undone.notes.filter { if case .keptForOtherPlans = $0 { true } else { false } }
        #expect(kept.isEmpty, "kept for others in a single change. \(run.note)")
        return outcome
    }

    /// The user puts a photo into an album the undo is about to delete, while iOS asks (P2-08): it stays.
    static func putPhotoInWhileIOSAsks(_ run: inout Scenario, undo: ChangePlan) async throws {
        var inv = try await run.library.currentInventory()
        let targets = undo.steps.compactMap { step -> CollectionID? in
            if case .deleteCollection(let id, _) = step.operation, inv[id]?.kind == .userAlbum { return id }
            return nil
        }
        guard let id = run.rng.pick(targets), var album = inv[id],
              let photo = run.rng.pick(run.assets.filter({ !album.assetIDs.contains($0) })) else { return }
        album.assetIDs.insert(photo)
        inv.upsert(album)
        run.model.choice[id, default: [:]][photo] = true
        run.model.edits.append("late in \(id.rawValue) [\(photo.rawValue)]")
        let changed = inv
        await run.library.userEdit { $0 = changed }
        run.edited = changed
    }

    /// The undo, whole or cut off after `endAt` journal writes and continued at the next launch.
    static func runUndo(_ run: inout Scenario, _ undo: ChangePlan, of executed: ChangePlan) async throws -> ChangePlan {
        guard run.mode == .interruptedUndo else { return try await ChangeExecutor(library: run.library, store: run.store).execute(undo) }
        let undone: ChangePlan
        do {
            undone = try await ChangeExecutor(library: run.library, store: EndingJournal(run.store, saves: run.endAt)).execute(undo)
        } catch is JournalEnded {
            undone = try await continueUndo(run, undo, of: executed)
        }
        run.note += " endAt \(run.endAt)"
        return undone
    }

    /// The next launch: "Fortsetzen" of the undo the app left running. Never stored: nothing of it ran, and the user taps
    /// "Rückgängig" again.
    static func continueUndo(_ run: Scenario, _ undo: ChangePlan, of executed: ChangePlan) async throws -> ChangePlan {
        if let journal = try await run.store.plan(undo.id) {
            return journal.status == .completed ? journal : try await ChangeExecutor(library: run.library, store: run.store).execute(journal)
        }
        #expect(try await run.library.currentInventory() == run.edited, "an undo that was never stored changed Photos. \(run.note)")
        return try await ChangeExecutor(library: run.library, store: run.store)
            .execute(try await appUndo(executed, store: run.store, library: run.library))
    }

    /// Rule 5: an undo whose deletion did not happen (declined, or Photos did nothing) is not "completed". Nothing
    /// changes between its planning and its run here, so everything it was to delete must be gone otherwise. An album the
    /// user put a photo into before the deletion ran stays on purpose (P2-08). Then "Rest rückgängig machen".
    static func undoTheRest(_ run: inout Scenario, after undone: ChangePlan, of executed: ChangePlan) async throws -> ChangePlan {
        let afterFirst = try await run.library.currentInventory()
        let staying = expected(before: run.before, after: run.after, edited: run.edited, model: run.model).present
        let stillThere = undone.steps.compactMap { step -> CollectionID? in
            if case .deleteCollection(let id, _) = step.operation, afterFirst[id] != nil, staying[id] == nil { return id }
            return nil
        }
        guard !stillThere.isEmpty else { return undone }
        #expect(undone.status != .completed, "undo completed although \(stillThere) are still there. \(run.note)")
        let rest = try await appUndo(executed, store: run.store, library: run.library)
        let again = try await ChangeExecutor(library: run.library, store: run.store).execute(rest)
        try await finalize(again, in: run.store, library: run.library)
        run.note += " rest \(rest.steps.count)"
        return again
    }

    // MARK: The rules

    /// Rules 1 to 5 once the undo is done.
    static func checkRules(_ run: Scenario, _ outcome: UndoOutcome) async throws -> Differences {
        let final = try await run.library.currentInventory()
        if debugSeed == "\(run.seed)" { printSeed(run, outcome, final: final) }
        #expect(await run.library.assets == Set(run.assets), "rule 1 after the undo. \(run.note)")
        let want = expected(before: run.before, after: run.after, edited: run.edited, model: run.model)
        let found = differences(final, want, remainder: outcome.remainder, unnoted: unnoted(run))
        let detail = "\(run.note) edits \(run.model.edits) undo steps \(outcome.steps) status \(outcome.status.map { "\($0)" } ?? "-")"
        #expect(found.unexplained.isEmpty, "rules 2-4: \(found.unexplained). \(detail)")
        if !found.known.isEmpty {
            withKnownIssue("K6-1: an album or folder whose id the journal lacks stays after the undo without a word") {
                Issue.record("\(found.known). \(detail)")
            }
        }
        if run.mode != .interruptedApply {
            #expect(outcome.remainder.isEmpty, "remainder after an undo of a change that was not cut off. \(detail)")
        }
        if found.unexplained.isEmpty, let status = outcome.status, status != .completed {
            nothingLeftYetNotCompleted(run, outcome, want: want, status: status, detail: detail)
        }
        return found
    }

    /// Rule 5 the other way round: nothing left, yet not completed (the user is asked to tap again for nothing).
    static func nothingLeftYetNotCompleted(_ run: Scenario, _ outcome: UndoOutcome, want: Expected, status: PlanStatus, detail: String) {
        let lateEditDone = run.model.edits.contains { $0.hasPrefix("late in") }
        let folders = outcome.failedFolders
        if lateEditDone, outcome.allFailedAreFolders, !folders.isEmpty, folders.allSatisfy({ want.present[$0] != nil }) {
            withKnownIssue("K6-2: a folder that stays on purpose (it holds an album kept for the user's photo) counts as failed") {
                Issue.record("undo ended \(status) with nothing left: \(folders). \(detail)")
            }
        } else {
            Issue.record("undo ended \(status) with nothing left. \(detail)")
        }
    }

    /// Albums and folders the cut-off change made whose id its journal lacks.
    static func unnoted(_ run: Scenario) -> Set<CollectionID> {
        guard run.mode == .interruptedApply, let journal = run.executed else { return [] }
        let record = journal.record ?? ExecutionRecord()
        let noted = Set(journal.resolvedKeys.values).union(record.maybeCreated.values).union(record.earlierMaybeCreated)
        return Set(run.after.collections.keys).subtracting(run.before.collections.keys).subtracting(noted)
    }

    // MARK: Printing

    static func shown(_ inv: CollectionInventory) -> String {
        inv.collections.values.sorted { $0.id < $1.id }.map { c in
            "  \(c.id.rawValue) \"\(c.title)\" \(c.kind.rawValue) in \(c.parentID?.rawValue ?? "top") \(c.assetIDs.count) photos"
        }.joined(separator: "\n")
    }

    /// `ALBUMIST_UNDO_DEBUG=<seed>`: the libraries and steps of one seed.
    static func printSeed(_ run: Scenario, _ outcome: UndoOutcome, final: CollectionInventory) {
        print("DEBUG before\n\(shown(run.before))\nDEBUG plan\n" + run.plan.steps.map { "  \($0.operation)" }.joined(separator: "\n"))
        if let executed = run.executed {
            print("DEBUG executed/journal\n" + executed.steps.map { "  \($0.operation) → \($0.state)" }.joined(separator: "\n")
                  + "\n  resolved \(executed.resolvedKeys) maybe \(executed.record?.maybeCreated ?? [:])")
        }
        print("DEBUG undone\n" + outcome.lines.joined(separator: "\n"))
        print("DEBUG after\n\(shown(run.after))\nDEBUG edits \(run.model.edits)\nDEBUG edited\n\(shown(run.edited))\nDEBUG final\n\(shown(final))")
    }

    /// `ALBUMIST_UNDO_LOG=1`: one line per seed.
    static func printLine(_ run: Scenario, _ outcome: UndoOutcome, _ found: Differences, millis: Int64) {
        print("K6 seed=\(run.seed) mode=\(run.mode.rawValue) steps=\(run.plan.steps.count) undo=\(outcome.steps) edits=\(run.model.edits.count) "
              + "declines=\(run.declines) ignores=\(run.ignores) named=\(found.named) "
              + "remainder=\(outcome.remainder.collections.count)/\(outcome.remainder.photos.count) "
              + "problems=\(found.unexplained.count) known=\(found.known.count) failedFolders=\(outcome.failedFolders.count) "
              + "status=\(outcome.status.map { "\($0)" } ?? "-") ms=\(millis)")
    }
}
