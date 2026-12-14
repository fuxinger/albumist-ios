import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// K6 (`UndoCampaignTests`): two changes taken back in a random order.
extension UndoCampaignTests {
    /// One seed of `twoChangesAreTakenBackInAnyOrder` and what it has seen so far.
    struct TwoChanges {
        let seed: Int
        let assets: [AssetID]
        let before: CollectionInventory
        let store: AlbumistStore
        let library: InMemoryPhotoLibrary
        var note: String
        var executed: [ChangePlan] = []
        /// The library right after both changes, right before the first undo, and right after it.
        var after = CollectionInventory()
        var edited = CollectionInventory()
        var middle = CollectionInventory()
        var model = UserModel()
    }

    /// Two changes, the second planned on the albums of the first (it may fill, rename or move them), then the user in
    /// Photos, then both taken back in a random order (review P2-09, E30-23). After the first undo, the photos the other
    /// change still wants stay where they are and nothing of the user's is gone; after the second, rules 1 to 4 hold as
    /// for one change.
    @Test(arguments: seeds)
    func twoChangesAreTakenBackInAnyOrder(seed: Int) async throws {
        var rng = Random(seed: seed &+ 1_000_003)
        var two = try await Self.twoChanges(seed: seed, &rng)
        let count = rng.chance(25) ? 0 : Int.random(in: 1...8, using: &rng)
        let scene = UserScene(library: two.library, store: two.store, assets: two.assets,
                              albumistAdded: Self.albumistAdded(before: two.before, after: two.after))
        try await Self.userEdits(&rng, count: count, scene: scene, model: &two.model)
        two.edited = try await two.library.currentInventory()
        let order = rng.chance(50) ? [0, 1] : [1, 0]
        two.note += " order \(order) edits \(two.model.edits)"

        // The first undo: the other change and the user keep what is theirs.
        let first = two.executed[order[0]], other = two.executed[order[1]]
        let one = try await Self.undo(first, two)
        two.middle = try await two.library.currentInventory()
        #expect(await two.library.assets == Set(two.assets), "rule 1 after the first undo. \(two.note)")
        #expect(one.undone.status == .completed, "first undo \(one.undone.status). \(two.note)")
        Self.checkFirstUndo(two, other: other)

        // The second undo: as if Albumist had never changed anything.
        let second = try await Self.undo(other, two)
        let problems = try await Self.checkBothUndone(two, undone: [one.undone, second.undone])
        if Self.log {
            let kept = one.undone.notes.compactMap { n -> Int? in if case .keptForOtherPlans(_, let c) = n { return c }; return nil }.reduce(0, +)
            print("K6two seed=\(seed) steps=\(two.executed[0].steps.count)+\(two.executed[1].steps.count) "
                  + "undo=\(one.undo.steps.count)+\(second.undo.steps.count) kept=\(kept) edits=\(two.model.edits.count) "
                  + "problems=\(problems) status=\(one.undone.status)/\(second.undone.status)")
        }
    }

    /// The seed's library and both changes, each planned after the album check like in the app.
    static func twoChanges(seed: Int, _ rng: inout Random) async throws -> TwoChanges {
        let (assets, before) = library(&rng)
        let root = rng.chance(70) ? "" : "Albumist"
        let planner = OrganizationPlanner(rootFolderTitle: root, chunkSize: Int.random(in: 2...40, using: &rng))
        let store = try AlbumistStore(url: nil)
        let photos = InMemoryPhotoLibrary(assets: Set(assets), collections: Array(before.collections.values))
        var two = TwoChanges(seed: seed, assets: assets, before: before, store: store, library: photos,
                             note: "two changes, seed \(seed) root \"\(root)\"")
        for change in 0..<2 {
            let checked = try await ManagedAlbumCheck(store: store, library: photos, pause: .zero).run(access: .full)
            let items = decisions(&rng, assets: assets, before: checked.inventory, prefix: "k6-c\(change)", renamesAndMoves: false)
            let plan = confirmed(planner.makePlan(from: items, inventory: checked.inventory, overrides: OverrideSet(try await store.overrides())))
            let done = try await ChangeExecutor(library: photos, store: store).execute(plan)
            #expect(done.status == .completed || done.status == .completedWithErrors, Comment(rawValue: two.note))
            try await finalize(done, in: store, library: photos)
            two.executed.append(done)
            two.note += " change\(change) steps \(plan.steps.count)"
        }
        two.after = try await photos.currentInventory()
        return two
    }

    /// "Rückgängig" of one of the changes, planned and finalized as the app does.
    static func undo(_ change: ChangePlan, _ two: TwoChanges) async throws -> (undo: ChangePlan, undone: ChangePlan) {
        let undo = try await appUndo(change, store: two.store, library: two.library)
        let undone = try await ChangeExecutor(library: two.library, store: two.store).execute(undo)
        try await finalize(undone, in: two.store, library: two.library)
        return (undo, undone)
    }

    /// After the first undo: nothing of the user's is gone, the other change keeps the photos it wants, the user's own
    /// photos (put in by hand) stay in every album.
    static func checkFirstUndo(_ two: TwoChanges, other: ChangePlan) {
        let model = two.model, edited = two.edited, middle = two.middle, note = two.note
        for (id, b) in two.before.collections where !model.deleted.contains(id) && middle[id] == nil {
            Issue.record("the user's \(id.rawValue) \"\(b.title)\" is gone after the first undo. \(note)")
        }
        for id in model.made where !model.deleted.contains(id) {
            #expect(middle[id]?.assetIDs == edited[id]?.assetIDs, "the user's new \(id.rawValue) changed in the first undo. \(note)")
        }
        for (albumID, wish) in other.wantedMembers() {
            guard let was = edited[albumID] else { continue }
            let should = wish.intersection(was.assetIDs).subtracting(model.unclear[albumID] ?? [])
            let lost = should.subtracting(middle[albumID]?.assetIDs ?? [])
            #expect(lost.isEmpty, "the other change lost \(lost.count) photos in \(albumID.rawValue) after the first undo. \(note)")
        }
        for (albumID, choices) in model.choice {
            let own = Set(choices.filter { $0.value }.keys).subtracting(model.unclear[albumID] ?? [])
            guard middle[albumID] != nil || !model.deleted.contains(albumID) else { continue }
            let lost = own.intersection(edited[albumID]?.assetIDs ?? []).subtracting(middle[albumID]?.assetIDs ?? [])
            #expect(lost.isEmpty, "the user's own photos left \(albumID.rawValue) in the first undo: \(lost.map(\.rawValue)). \(note)")
        }
    }

    /// After both undos: rules 1 to 4 as for one change (K6-3 known), both completed, nothing left to name. Returns the
    /// number of problems for the log line.
    static func checkBothUndone(_ two: TwoChanges, undone: [ChangePlan]) async throws -> Int {
        let final = try await two.library.currentInventory()
        #expect(await two.library.assets == Set(two.assets), "rule 1 after both undos. \(two.note)")
        let want = expected(before: two.before, after: two.after, edited: two.edited, model: two.model)
        if debugSeed == "two\(two.seed)" { printTwoChanges(two, undone: undone, final: final) }
        let all = differences(final, want, remainder: UndoRemainder()).unexplained
        let problems = all.filter { !isFinding3($0, in: two.executed) }
        #expect(problems.isEmpty, "rules 2-4 after both undos: \(problems). \(two.note)")
        if all.count > problems.count {
            withKnownIssue("K6-3: an album of the user's that both changes renamed or moved keeps the first change's name or place") {
                Issue.record("\(all.filter { isFinding3($0, in: two.executed) }). \(two.note)")
            }
        }
        #expect(undone[1].status == .completed, "second undo \(undone[1].status). \(two.note)")
        for plan in two.executed { #expect(UndoRemainder(plan: plan, current: final).isEmpty, "remainder. \(two.note)") }
        return problems.count
    }

    /// K6-3: both changes renamed (or moved) the same album of the user's; taken back oldest first, the first undo sees a
    /// name (place) it did not give and leaves it, the second puts back the first change's name (place), not the user's.
    static func isFinding3(_ problem: String, in executed: [ChangePlan]) -> Bool {
        var renamed: [CollectionID: Int] = [:], moved: [CollectionID: Int] = [:]
        for plan in executed {
            for step in plan.steps {
                if case .renameCollection(let id, _, _) = step.operation { renamed[id, default: 0] += 1 }
                if case .moveCollection(let id, _, _) = step.operation { moved[id, default: 0] += 1 }
            }
        }
        let id = CollectionID(String(problem.split(separator: " ").dropFirst().first?.dropLast() ?? ""))
        return problem.hasPrefix("title ") && renamed[id, default: 0] >= 2 || problem.hasPrefix("folder ") && moved[id, default: 0] >= 2
    }

    /// `ALBUMIST_UNDO_DEBUG=two<seed>`: the libraries and steps of one seed of two changes.
    static func printTwoChanges(_ two: TwoChanges, undone: [ChangePlan], final: CollectionInventory) {
        for (n, plan) in two.executed.enumerated() {
            print("DEBUG change\(n)\n" + plan.steps.map { "  \($0.operation) → \($0.state)" }.joined(separator: "\n")
                  + "\n  resolved \(plan.resolvedKeys)")
        }
        for (n, plan) in undone.enumerated() {
            print("DEBUG undo\(n)\n" + plan.steps.map { "  \($0.operation) → \($0.state)" }.joined(separator: "\n"))
        }
        print("DEBUG before\n\(shown(two.before))\nDEBUG after\n\(shown(two.after))\nDEBUG edited\n\(shown(two.edited))"
              + "\nDEBUG middle\n\(shown(two.middle))\nDEBUG final\n\(shown(final))")
    }
}
