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
/// `tidyUp` removes it.
struct OwnerAlbumTrial: Sendable {
    /// Everything of the trial lies in it.
    static let folder = "Albumist Test"
    /// So many albums, and at most so many photos in each.
    static let albums = 3, photos = 600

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
        outcome.found[Rule.ended.rawValue] = outcome.end == .stopped || outcome.end == .unsafePlan || outcome.isLeft ? 1 : 0
        outcome.seconds = (begun.duration(to: .now) / .milliseconds(100)).rounded() / 10
        return outcome
    }

    private func tried(_ trips: [AlbumProposal], _ outcome: inout Outcome) async throws -> End {
        guard !trips.isEmpty else { return .noTrips }
        guard await library.canWrite() else { return .noAccess }
        // What an earlier trial left goes first.
        try await tidyUp()
        let before = try await library.currentInventory()
        guard !before.folders.contains(where: { AlbumTitle.normalized($0.title) == AlbumTitle.normalized(Self.folder) }) else { return .nameTaken }
        let photos = trips.reduce(into: Set<AssetID>()) { $0.formUnion($1.assetIDs) }
        let there = try await library.availableAssets(Array(photos))

        let wishes = trips.enumerated().map { index, trip in
            ConfirmedProposal(proposal: trip, decision: .createNew(title: "\(Self.folder) \(index + 1)", folderPath: []))
        }
        let plan = OrganizationPlanner(rootFolderTitle: Self.folder).makePlan(from: wishes, inventory: before, now: now())
        guard Self.onlyMakes(plan) else { return .unsafePlan }
        let executed = try await execute(plan)
        let after = try await library.currentInventory(), made = executed.collectionsMade
        (outcome.albums, outcome.photos) = (trips.count, there.count)
        outcome.found[Rule.made.rawValue] = Self.wrong(trips, made: made, there: there, in: after)
        outcome.found[Rule.others.rawValue] = Self.changed(before, after, but: made)

        let undo = UndoPlanner().undoPlan(for: executed, current: after, now: now())
        guard Self.onlyRemoves(undo, made) else { return .unsafePlan }
        let undone = try await execute(undo)
        let end = try await library.currentInventory()
        outcome.found[Rule.gone.rawValue] = made.count { end[$0] != nil }
        outcome.found[Rule.others.rawValue, default: 0] += Self.changed(before, end, but: made)
        outcome.found[Rule.photos.rawValue] = there.subtracting(try await library.availableAssets(Array(there))).count
        return executed.status == .completed && undone.status == .completed ? .whole : .stopped
    }

    /// Whether an album or folder of a trial is in Photos now. Not known counts as yes.
    func isLeft() async -> Bool {
        guard let plans = try? await trials() else { return true }
        guard !plans.isEmpty else { return false }
        guard let now = try? await library.currentInventory() else { return true }
        return plans.contains { plan in plan.collectionsMade.contains { now[$0] != nil } }
    }

    /// Removes what trials left in Photos; iOS asks before it does. A photo someone put into a test album meanwhile keeps that album.
    func tidyUp() async throws {
        for plan in try await trials() {
            var settled = plan
            if !plan.steps.allSatisfy(\.state.isFinished) {
                settled = try await executor.reconcileInterrupted(plan)
                try await journal.save(settled)
            }
            let current = try await library.currentInventory(), made = settled.collectionsMade
            guard made.contains(where: { current[$0] != nil }) else { continue }
            let undo = UndoPlanner().undoPlan(for: settled, current: current, now: now())
            guard Self.onlyRemoves(undo, made) else { continue }
            _ = try await execute(undo)
        }
    }

    private var executor: ChangeExecutor { ChangeExecutor(library: library, store: journal, clock: now) }

    private func execute(_ plan: ChangePlan) async throws -> ChangePlan {
        var plan = plan
        (plan.status, plan.confirmedAt) = (.confirmed, now())
        return try await executor.execute(plan)
    }

    private func trials() async throws -> [ChangePlan] { try await journal.planHistory(limit: 50).filter { $0.reverts == nil } }

    // MARK: What it may do and what it finds

    /// The smallest trip, the largest and one between, each with at most `photos` of its photos.
    static func chosen(_ trips: [AlbumProposal]) -> [AlbumProposal] {
        let sorted = trips.filter { !$0.assetIDs.isEmpty }.sorted { ($0.assetIDs.count, $0.id.rawValue) < ($1.assetIDs.count, $1.id.rawValue) }
        return Set([0, sorted.count / 2, sorted.count - 1]).sorted().filter(sorted.indices.contains).prefix(albums).map { index in
            var trip = sorted[index]
            trip.assetIDs = Set(trip.assetIDs.sorted().prefix(photos))
            trip.optionalAssetIDs = []
            return trip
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
