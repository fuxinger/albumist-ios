import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// A148 F6/F8: what applying and undoing really does in a random library, written down for ChatGPT's independent comparison
/// (Research `kampagnen/referenz-v2/lifecycle_compare.py`, contract in `LIFECYCLE-COMPARE.md`). Runs only with
/// `ALBUMIST_LIFECYCLE_OUT` (a folder), `ALBUMIST_LIFECYCLE_PHASE`, `ALBUMIST_LIFECYCLE_SEEDS` (e.g. `1,2,3`) and
/// `ALBUMIST_LIFECYCLE_APP_COMMIT` set; it adds no rule of its own (those are rules 6 and 7 of `RandomLibraryTests` and
/// F6/F8 of `LibraryRuleTests`). Synthetic data only.
///
/// Two phases, so the plan is pinned before anything is carried out. `plan`: the random library of a seed
/// (`RandomLibraryTests.library(seed:)`) is analysed, and the test writes `fixture/<seed>.json` (every photo and album)
/// and `picks/<seed>.json`: what "Dein Startpaket" would apply without its limit of 10, every open suggestion that may be
/// accepted unseen (`ProposalDecision.isSafeToAcceptUnseen`, as `AppModel.starterSet`) with its recommended decision.
/// The harness hashes the fixture, writes the plan from the picks and pins both (`plan/`, `pins/`). `run`: the same
/// analysis again; the fixture must be the same bytes and the pinned plan the same decisions, or the test stops. Then the
/// app's own steps (`AppModel.buildPlan`, `run`, `finalize`, `undo`): apply, match again, analyse again, undo with the
/// folders it made, match again, analyse again. Five moments are observed as the app shows them (its album check, then
/// `derivedRefresh`: ring, list "Sortiert", suggestions) and written as `trace/<seed>.json`; what the run did (each
/// analysis complete, the plans, the album check, the history) goes to `evidence/<seed>.json`. Which flags that proves
/// decides the harness, not this test.
@Suite("Lifecycle export (A148 F6/F8)")
struct LifecycleExportTests {
    static let environment = ProcessInfo.processInfo.environment
    static let output = environment["ALBUMIST_LIFECYCLE_OUT"].map { URL(fileURLWithPath: $0) }
    static let phase = environment["ALBUMIST_LIFECYCLE_PHASE"]
    static let seeds = (environment["ALBUMIST_LIFECYCLE_SEEDS"] ?? "").split(separator: ",").compactMap { Int($0) }

    enum ExportError: Error, CustomStringConvertible {
        case stopped(String)
        var description: String {
            switch self {
            case .stopped(let why): why
            }
        }
    }

    /// One random library in a fresh store, set up like `RandomLibraryTests.everyRuleHoldsForARandomLibrary`; its settings
    /// are the app's (German titles, no root folder: `OrganizationSettings.rootFolderTitle`, the whole library).
    struct World {
        var library: RandomLibraryTests.Library
        var settings: OrganizationSettings
        var store: AlbumistStore
        var reader: InMemoryLibraryReader
        var photos: InMemoryPhotoLibrary
        var pipeline: AnalysisPipeline
    }

    /// One moment as the app shows it.
    struct Stage {
        var snapshot: ProposalSnapshot?
        /// Photos as it is (albums and folders).
        var inventory: CollectionInventory
        var progress: OrganizationStatusResolver.Progress
        /// The list "Sortiert".
        var sorted: [AssetID]
        /// What "Dein Startpaket" without its limit would plan now: the suggestions it changes something for, and its plan.
        var picks: [ConfirmedProposal]
        var plan: ChangePlan
        /// Open suggestions that may be accepted unseen, also those whose plan would change nothing.
        var safeOpen: Int
        var remembered: [ManagedAlbumState]
        var foundChanges: Bool
        var overrides: Int
    }

    @Test(.enabled(if: output != nil && ["plan", "run"].contains(phase ?? "")), arguments: seeds.isEmpty ? [0] : seeds)
    func export(seed: Int) async throws {
        let out = try #require(Self.output)
        let commit = try #require(Self.environment["ALBUMIST_LIFECYCLE_APP_COMMIT"])
        try #require(commit.count == 40 && commit.allSatisfy(\.isHexDigit), "ALBUMIST_LIFECYCLE_APP_COMMIT: a full commit")
        try #require(!Self.seeds.isEmpty, "ALBUMIST_LIFECYCLE_SEEDS: seeds of RandomLibraryTests.library(seed:), e.g. 1,2,3")
        if Self.phase == "plan" {
            try await Self.planPhase(seed: seed, out: out, commit: commit)
        } else {
            try await Self.runPhase(seed: seed, out: out, commit: commit)
        }
    }

    static func world(seed: Int) throws -> World {
        let library = RandomLibraryTests.library(seed: seed)
        var settings = OrganizationSettings()
        settings.titleLanguage = .german
        let store = try AlbumistStore(url: nil)
        let reader = InMemoryLibraryReader(assets: library.assets, inventory: CollectionInventory(library.albums))
        let pipeline = AnalysisPipeline(
            store: store, reader: reader, analyzer: FakeContentAnalyzer(labels: { _ in [] }, text: { _ in "" }),
            geocoder: FakeGeocoder(), map: DecisionLifecycleTests.map, conditions: FakeConditions(pauseAfterChecks: nil),
            settings: settings, calendar: Fixture.calendar, time: ManualTime().source, batchSize: 200
        )
        let photos = InMemoryPhotoLibrary(assets: Set(library.assets.map(\.id)), collections: library.albums)
        return World(library: library, settings: settings, store: store, reader: reader, photos: photos, pipeline: pipeline)
    }

    /// The app at this moment (`AppModel.refreshDerived`): its album check (`ManagedAlbumCheck`), one refresh of everything
    /// (`derivedRefresh`), the list "Sortiert" over the same states, and what "Dein Startpaket" would plan now
    /// (`AppModel.buildPlan`: the album check's inventory, the stored overrides).
    static func observe(_ w: World) async throws -> Stage {
        let check = try await ManagedAlbumCheck(store: w.store, library: w.photos).run(access: .full)
        let refresh = try await w.pipeline.derivedRefresh(settings: w.settings, managed: check.managedAlbums, scope: .all,
                                                          historyLimit: 20, once: .nothing)
        let status = refresh.library.status
        let resolver = OrganizationStatusResolver(primaryAreas: w.settings.primaryAreas)
        let lists = try #require(LibraryBuckets.make(facts: refresh.library.facts, states: status.states, resolver: resolver,
                                                     scope: .all, calendar: Fixture.calendar))
        let overrides = try await w.store.overrides()
        let safe = safeOpen(refresh.snapshot)
        let plan = OrganizationPlanner(rootFolderTitle: w.settings.rootFolderTitle)
            .makePlan(from: safe, inventory: check.inventory, overrides: OverrideSet(overrides))
        let changed = changedSources(plan)
        return Stage(snapshot: refresh.snapshot, inventory: try await w.photos.currentInventory(), progress: status.progress,
                     sorted: lists[.organized].map(\.id), picks: safe.filter { changed.contains($0.proposal.id) }, plan: plan,
                     safeOpen: safe.count, remembered: try await w.store.managedAlbums(), foundChanges: check.foundChanges,
                     overrides: overrides.count)
    }

    /// `AppModel.starterSet` without its limit: open suggestions (no decision, not complete in an album) that may be
    /// accepted unseen, each with the decision "Übernehmen" gives it.
    static func safeOpen(_ snapshot: ProposalSnapshot?) -> [ConfirmedProposal] {
        guard let snapshot else { return [] }
        return snapshot.proposals.compactMap { proposal in
            let match = snapshot.matches[proposal.id]
            guard match?.status != .alreadyComplete, ProposalDecision.isSafeToAcceptUnseen(proposal, match: match) else { return nil }
            return ConfirmedProposal(proposal: proposal, decision: .recommended(for: proposal, match: match))
        }
    }

    /// The suggestions a plan changes something for (a folder alone carries out none, as `ChangePlan.appliedSources`).
    static func changedSources(_ plan: ChangePlan) -> Set<AlbumistID> {
        Set(plan.steps.compactMap { step in
            if case .createFolder = step.operation { return nil }
            return step.sourceID
        })
    }

    /// `AppModel.run` and `finalize`: the plan confirmed and carried out with the store as its record; then Photos read
    /// and stored, Albumist's albums recorded, the plan finalized, the reader shown Photos as it is now (Photos itself in
    /// the app) and the suggestions matched again (`rematch`). Free albums and the decisions the app keeps are left out:
    /// neither changes Photos or what is matched.
    static func carryOut(_ plan: ChangePlan, in w: World) async throws -> ChangePlan {
        var confirmed = plan
        if confirmed.status == .draft { confirmed.status = .confirmed }
        if confirmed.confirmedAt == nil { confirmed.confirmedAt = Date() }
        let result = try await ChangeExecutor(library: w.photos, store: w.store).execute(confirmed)
        guard result.status == .completed || result.status == .completedWithErrors else {
            throw ExportError.stopped("the plan ended \(result.status), the app would not finalize it")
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

    /// `AppModel.undo`: the album check, then the undo from Albumist's records with the folders Albumist made, the earlier
    /// undos and what other changes still want; refused while another plan is cut off (`PlanGate`); run like any plan.
    static func undo(_ executed: ChangePlan, in w: World) async throws -> ChangePlan {
        let check = try await ManagedAlbumCheck(store: w.store, library: w.photos).run(access: .full)
        let stored = try #require(try await w.store.plan(executed.id), "the applied plan is in the history")
        let plan = UndoPlanner().undoPlan(for: stored, albums: check.managedAlbums, current: check.inventory,
                                          foldersByAlbumist: try await w.store.collectionsMadeByAlbumist(),
                                          keptForOthers: try await w.store.keptForOthers(undoing: stored),
                                          earlierUndos: try await w.store.reverts(of: stored.id))
        if let refusal = PlanGate.refusal(for: plan, interrupted: try await w.store.openInterruptedPlan()) {
            throw ExportError.stopped("PlanGate refused the undo: \(refusal)")
        }
        return try await carryOut(plan, in: w)
    }

    /// Phase `plan`: the input and the picks, nothing carried out.
    static func planPhase(seed: Int, out: URL, commit: String) async throws {
        let w = try world(seed: seed)
        let complete = try await w.pipeline.run().isComplete
        let before = try await observe(w)
        let picks = Picks(seed: seed, commit: commit, world: w, stage: before, complete: complete)
        try write(try fixture(w, seed: seed), to: out, "fixture", seed)
        try write(try picks.json(), to: out, "picks", seed)
    }

    /// Phase `run`: only for a seed the harness pinned; the five moments.
    static func runPhase(seed: Int, out: URL, commit: String) async throws {
        let pins = out.appendingPathComponent("pins/\(seed).json")
        guard FileManager.default.fileExists(atPath: pins.path) else { return }
        let pinned = try Pins(Data(contentsOf: pins))
        let w = try world(seed: seed)
        var complete = [try await w.pipeline.run().isComplete]
        let before = try await observe(w)
        let plan = try PinnedPlan(Data(contentsOf: out.appendingPathComponent("plan/\(seed).json")))
        guard try fixture(w, seed: seed) == Data(contentsOf: out.appendingPathComponent("fixture/\(seed).json")),
              plan.assetIDs == w.library.assets.map(\.id.rawValue).sorted() else {
            throw ExportError.stopped("seed \(seed): the synthetic input is not the one pinned")
        }
        guard plan.actions == Action.of(before.picks), plan.appCommit == commit, plan.fixtureSha256 == pinned.fixture else {
            throw ExportError.stopped("seed \(seed): the pinned plan is not what the app chooses now, or its pins do not fit")
        }
        // "Übernehmen" in the preview: the album check, the plan, run and finalized.
        let check = try await ManagedAlbumCheck(store: w.store, library: w.photos).run(access: .full)
        let apply = OrganizationPlanner(rootFolderTitle: w.settings.rootFolderTitle)
            .makePlan(from: before.picks, inventory: check.inventory, overrides: OverrideSet(try await w.store.overrides()))
        let applied = try await carryOut(apply, in: w)
        let afterApply = try await observe(w)
        complete.append(try await w.pipeline.run().isComplete)
        let reanalyzed = try await observe(w)
        let undone = try await undo(applied, in: w)
        let afterUndo = try await observe(w)
        complete.append(try await w.pipeline.run().isComplete)
        let final = try await observe(w)
        let stages = [("before", before), ("applied", afterApply), ("reanalyzed", reanalyzed), ("undone", afterUndo), ("final", final)]
        let trace = Trace(commit: commit, pins: pinned, stages: stages, root: w.settings.rootFolderTitle)
        try write(try trace.json(), to: out, "trace", seed)
        let evidence = Evidence(seed: seed, commit: commit, world: w, complete: complete, plans: (applied, undone), stages: stages)
        try write(try await evidence.json(), to: out, "evidence", seed)
    }

    /// A new file in `<out>/<folder>/<seed>.json`, never one written over.
    static func write(_ data: Data, to out: URL, _ folder: String, _ seed: Int) throws {
        let directory = out.appendingPathComponent(folder)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: directory.appendingPathComponent("\(seed).json"), options: .withoutOverwriting)
    }
}
