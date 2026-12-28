#if ALBUMIST_OWNER
import Foundation
import AlbumistCore
import AlbumistStore

/// Real albums in Photos, made, looked at, taken back and looked at again (E30-164): only when Fuchs taps for it, never by itself. The app's own
/// planner, executor and undo do it, as for every album, but in a folder of its own at the top level and with a journal of its own: the app's
/// history, its albums and its suggestions know nothing of it. Photos are only listed in the test albums and never touched.
///
/// Before each of the two changes the plan is read once more: the first may only make new albums and fill them, the second may only remove what
/// the first one made. Anything else stops the trial before Photos hears of it. What an interruption leaves behind stands in the journal, and
/// `tidyUp` removes it: a trial is over only once each of its albums was asked for by itself and is gone (`isGone`); not known is not over.
struct OwnerAlbumTrial: Sendable {
    /// Everything of the trial lies in it.
    static let folder = "Albumist Test"
    /// At most so many photos in each of its albums.
    static let sizes = [8, 60, 600]

    var library: any PhotoLibraryWriting
    /// A database only for this, never the app's.
    var journal: AlbumistStore
    var now: @Sendable () -> Date = { Date() }

    enum End: String, Codable, Sendable {
        case whole
        /// Nothing to put into an album.
        case noTrips = "no trips"
        /// Photos allows only some photos, or none.
        case noAccess = "no access"
        /// There is a folder of this name that is not the trial's.
        case nameTaken = "a folder of that name was there"
        /// Something of an earlier trial is there and does not go.
        case leftBehind = "an earlier trial is still there"
        /// The plan would have touched something else: nothing was done.
        case unsafePlan = "the plan touched something else"
        /// Something failed, or iOS was told not to delete: albums of the trial may be left.
        case stopped = "it stopped"
    }

    enum Rule: String, CaseIterable, Sendable {
        case made = "R1 the test albums hold what they should"
        case others = "R2 the other albums stay as they are"
        case gone = "R3 all test albums are gone again"
        case photos = "R4 every photo is still there"
        case ended = "R5 the trial ended"
    }

    /// Numbers only.
    struct Outcome: Codable, Equatable, Sendable {
        var made: Date
        var build: String
        var end: End
        var albums = 0, photos = 0
        /// How many things broke a rule, by the rule; a rule that is missing was not looked at.
        var found: [String: Int] = [:]
        var seconds = 0.0
        /// Whether something of the trial is still in Photos.
        var isLeft = false
    }

    // MARK: The trial

    /// `trips`: those with the photos the user left in them. Nothing is in Photos afterwards unless `Outcome.isLeft`.
    func run(_ trips: [AlbumProposal], build: String) async -> Outcome {
        var outcome = Outcome(made: now(), build: build, end: .stopped)
        let begun = ContinuousClock.now
        do {
            outcome.end = try await tried(Self.chosen(trips), &outcome)
        } catch {
            outcome.end = .stopped
        }
        outcome.isLeft = await isLeft()
        outcome.found[Rule.ended.rawValue] = [.stopped, .unsafePlan, .leftBehind].contains(outcome.end) || outcome.isLeft ? 1 : 0
        outcome.seconds = (begun.duration(to: .now) / .milliseconds(100)).rounded() / 10
        return outcome
    }

    private func tried(_ trips: [AlbumProposal], _ outcome: inout Outcome) async throws -> End {
        guard !trips.isEmpty else { return .noTrips }
        guard await library.canWrite() else { return .noAccess }
        // What an earlier trial left goes first.
        await tidyUp()
        guard await !isLeft() else { return .leftBehind }
        let before = try await library.currentInventory()
        guard !before.folders.contains(where: { AlbumTitle.normalized($0.title) == AlbumTitle.normalized(Self.folder) }) else { return .nameTaken }
        let photos = trips.reduce(into: Set<AssetID>()) { $0.formUnion($1.assetIDs) }
        let there = try await library.availableAssets(Array(photos))

        let wishes = trips.enumerated().map { index, trip in
            ConfirmedProposal(proposal: trip, decision: .createNew(title: "\(Self.folder) \(index + 1)", folderPath: []))
        }
        let plan = OrganizationPlanner(rootFolderTitle: Self.folder).makePlan(from: wishes, inventory: before, now: now())
        guard Self.onlyMakes(plan) else { return .unsafePlan }
        let executed = try await execute(plan), made = executed.collectionsMade
        guard !made.isEmpty else { return .stopped }
        let after = try await listed(like: before)
        (outcome.albums, outcome.photos) = (trips.count, there.count)
        outcome.found[Rule.made.rawValue] = Self.wrong(trips, made: made, there: there, in: after)
        outcome.found[Rule.others.rawValue] = Self.changed(before, after, but: made)

        let undo = UndoPlanner().undoPlan(for: executed, current: after, now: now())
        guard Self.onlyRemoves(undo, made) else { return .unsafePlan }
        let undone = try await execute(undo)
        let end = try await listed(like: before)
        var left = 0
        for id in made where try await library.collection(id) != nil { left += 1 }
        outcome.found[Rule.gone.rawValue] = left
        outcome.found[Rule.others.rawValue, default: 0] += Self.changed(before, end, but: made)
        outcome.found[Rule.photos.rawValue] = there.subtracting(try await library.availableAssets(Array(there))).count
        await endIfGone(executed)
        return executed.status == .completed && undone.status == .completed ? .whole : .stopped
    }

    /// The albums of Photos, read once more if some that were there are missing: while iCloud syncs a list may be cut short.
    private func listed(like before: CollectionInventory) async throws -> CollectionInventory {
        let now = try await library.currentInventory()
        return before.collections.keys.allSatisfy { now[$0] != nil } ? now : try await library.currentInventory()
    }

    // MARK: What is left

    /// Whether something of a trial may be in Photos now. Not known counts as yes.
    func isLeft() async -> Bool {
        guard let trials = try? await open() else { return true }
        for trial in trials where await !isGone(trial) { return true }
        return false
    }

    /// Removes what trials left in Photos; iOS asks before it does. A photo someone put into a test album meanwhile keeps that album. One trial
    /// that cannot be settled now, as Photos may still make its album (`ChangeExecutor.lateCreateWait`), does not hold up the others.
    func tidyUp() async {
        // With only some photos allowed Photos lists neither the albums nor what else is in them.
        guard await library.canWrite(), let trials = try? await open() else { return }
        for trial in trials { try? await tidyUp(trial) }
    }

    private func tidyUp(_ trial: ChangePlan) async throws {
        var settled = trial
        if trial.status != .completed, trial.status != .completedWithErrors {
            // Cut off: what it really did, read in Photos, and then kept as a plan that can be taken back.
            settled = try await executor.reconcileInterrupted(trial).keptAsIs(current: library.currentInventory())
            try await journal.save(settled)
        }
        let undo = UndoPlanner().undoPlan(for: settled, current: try await library.currentInventory(), now: now())
        if Self.onlyRemoves(undo, settled.collectionsMade) { _ = try await execute(undo) }
        await endIfGone(settled)
    }

    /// Nothing of the trial is in Photos any more, each album and folder asked for by itself: a whole list is no proof, as it may be empty for
    /// a moment. Also one that only has the trial's name counts, if the app ended before its identifier was written down: it stays, and he
    /// removes it himself.
    private func isGone(_ trial: ChangePlan) async -> Bool {
        guard trial.steps.allSatisfy(\.state.isFinished), await library.canWrite(), await !library.hasUnansweredWrites() else { return false }
        do {
            for id in trial.collectionsMade.union(trial.resolvedKeys.values) where try await library.collection(id) != nil { return false }
            return true
        } catch {
            return false
        }
    }

    /// A trial that is gone is over: it is not read again.
    private func endIfGone(_ trial: ChangePlan) async {
        guard await isGone(trial) else { return }
        var ended = trial
        ended.status = .cancelled
        try? await journal.save(ended)
    }

    /// The trials that are not over: finished ones that were not seen to be gone, and those that were cut off.
    private func open() async throws -> [ChangePlan] {
        try await (journal.planHistory(limit: 1_000) + journal.unfinishedPlans()).filter { $0.reverts == nil }
    }

    private var executor: ChangeExecutor { ChangeExecutor(library: library, store: journal, clock: now) }

    private func execute(_ plan: ChangePlan) async throws -> ChangePlan {
        var plan = plan
        (plan.status, plan.confirmedAt) = (.confirmed, now())
        return try await executor.execute(plan)
    }

    // MARK: What it may do and what it finds

    /// What the test albums hold: a small one, a middle one and a large one, filled from the trips by turns, with at most a fifth of each trip
    /// and only while three of them have photos left to give. So no trip of the app finds itself in one of them, neither its photos nor most of
    /// the album's (`AlbumMatcher.Thresholds`), should an analysis read Photos while they are there.
    static func chosen(_ trips: [AlbumProposal]) -> [AlbumProposal] {
        var turns = trips.filter { !$0.assetIDs.isEmpty }.sorted { $0.id.rawValue < $1.id.rawValue }
            .map { Array($0.assetIDs.sorted().prefix(max($0.assetIDs.count / 5, 1)))[...] }
        var pool: [AssetID] = [], seen = Set<AssetID>()
        while pool.isEmpty && !turns.isEmpty || turns.count > 2 && pool.count < sizes.reduce(0, +) {
            for index in turns.indices { if let photo = turns[index].popFirst(), seen.insert(photo).inserted { pool.append(photo) } }
            turns.removeAll(where: \.isEmpty)
        }
        var rest = pool[...]
        return sizes.enumerated().compactMap { index, size in
            defer { rest = rest.dropFirst(size) }
            return rest.isEmpty ? nil : AlbumProposal(id: AlbumistID("test-album-\(index + 1)"), kind: .trip, title: folder, assetIDs: Set(rest.prefix(size)))
        }
    }

    /// Only new folders and albums, and photos only into those.
    static func onlyMakes(_ plan: ChangePlan) -> Bool {
        var folders = Set<String>(), albums = Set<String>()
        for step in plan.steps {
            switch step.operation {
            case .createFolder(let key, let title, .topLevel) where title == folder && folders.isEmpty: folders.insert(key)
            case .createAlbum(let key, _, .planned(let parent)) where folders.contains(parent): albums.insert(key)
            case .addAssets(.planned(let key), _) where albums.contains(key): continue
            default: return false
            }
        }
        return !albums.isEmpty && plan.conflicts.isEmpty
    }

    /// Only what the trial made goes, albums and their folder, and photos only out of those albums.
    static func onlyRemoves(_ undo: ChangePlan, _ made: Set<CollectionID>) -> Bool {
        !undo.steps.isEmpty && undo.steps.allSatisfy { step in
            switch step.operation {
            case .deleteCollection(let id, _), .removeAssets(let id, _): made.contains(id)
            case .createFolder, .createAlbum, .addAssets, .renameCollection, .moveCollection: false
            }
        }
    }

    /// How many of the trial's albums are not as they should be: missing, elsewhere, or with other photos.
    static func wrong(_ trips: [AlbumProposal], made: Set<CollectionID>, there: Set<AssetID>, in now: CollectionInventory) -> Int {
        let folders = made.compactMap { now[$0] }.filter { $0.kind == .folder && $0.title == folder && $0.parentID == nil }
        return trips.enumerated().count { index, trip in
            !made.compactMap { now[$0] }.contains { album in
                album.kind != .folder && album.title == "\(folder) \(index + 1)" && album.parentID == folders.first?.id
                    && album.assetIDs == trip.assetIDs.intersection(there)
            }
        } + (folders.count == 1 ? 0 : 1) + max(made.count - trips.count - 1, 0)
    }

    /// How many albums and folders besides the trial's are new, gone or changed.
    static func changed(_ before: CollectionInventory, _ now: CollectionInventory, but made: Set<CollectionID>) -> Int {
        Set(before.collections.keys).union(now.collections.keys).subtracting(made).count { before[$0] != now[$0] }
    }
}

extension OwnerAlbumTrial.Outcome {
    var isSound: Bool { end == .whole && !isLeft && found.values.allSatisfy { $0 == 0 } }

    var checks: [OwnerReport.CheckResult] {
        OwnerAlbumTrial.Rule.allCases.map { rule in
            let count = found[rule.rawValue]
            return .init(code: rule.rawValue, isFault: true, count: count, why: count == nil ? end.rawValue : nil, suggestions: [],
                         seconds: rule == .ended ? seconds : nil, how: count ?? 0 > 0 ? ["\(end.rawValue)" + (isLeft ? ", test albums are left" : "")] : nil,
                         tried: "\(albums) albums, \(photos) photos")
        }
    }
}
#endif
