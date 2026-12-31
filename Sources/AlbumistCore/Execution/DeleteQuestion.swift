import Foundation
import Synchronization

/// Whether a change Albumist is about to make deletes albums or folders in Photos, said on the
/// screen before it runs: iOS asks then ("delete 15 albums and 9 folders"), and Albumist
/// announces it (review 18.11., P3-07). Albumist itself asks only before "Alles rückgängig machen"
/// (E30-118).
public struct DeleteQuestion: Sendable {
    /// The album list, read from Photos.
    public var listAlbums: @Sendable () async throws -> CollectionInventory
    /// One album or folder, read on its own.
    public var lookUp: @Sendable (CollectionID) async throws -> CollectionSnapshot?
    /// How long the screen waits for Photos.
    public var limit: Duration

    public init(listAlbums: @escaping @Sendable () async throws -> CollectionInventory,
                lookUp: @escaping @Sendable (CollectionID) async throws -> CollectionSnapshot?,
                limit: Duration = .seconds(3)) {
        self.listAlbums = listAlbums
        self.lookUp = lookUp
        self.limit = limit
    }

    public init(library: any PhotoLibraryWriting, limit: Duration = .seconds(3)) {
        self.init(listAlbums: { try await library.currentInventory() },
                  lookUp: { try await library.collection($0) },
                  limit: limit)
    }

    /// "Rückgängig machen" of `executed`, planned as `AppModel.undo` plans it: from Albumist's
    /// album records `albums`, with the results of plans still waiting to be stored (`waiting`,
    /// oldest first) folded in, as the undo stores them before it plans (third review,
    /// SHOULD-1), from the album list read now.
    /// `wishes`: the photos other changes still want (P2-09), an album holding any stays, and those nobody wants after it.
    /// `foldersByAlbumist`: the folders Albumist's changes made; one the undo empties goes too (E30-23).
    public func undo(_ executed: ChangePlan, albums: [ManagedAlbumState], waiting: [ChangePlan], earlierUndos: [ChangePlan],
                     foldersByAlbumist: Set<CollectionID> = [], wishes: UndoPlanner.Wishes = .init(),
                     cached: CollectionInventory) async -> Bool {
        let made = executed.collectionsMade
        func deletes(_ current: CollectionInventory) -> Bool {
            let records = waiting.reduce(albums) { ManagedAlbumTracker().record($1, into: $0, inventory: current) }
            return UndoPlanner().undoPlan(for: executed, albums: records, current: current, foldersByAlbumist: foldersByAlbumist,
                                          wishes: wishes, earlierUndos: earlierUndos).deletesCollections
        }
        // Every album Albumist keeps a record of is looked up when the list lacks it, as the
        // undo's own check completes the list (fourth review, NIT-2: an album an earlier plan
        // made that this undo empties and deletes).
        let recorded = Set(albums.map(\.albumID)).union(waiting.flatMap(\.collectionsMade))
        if let current = await read(adding: made.union(recorded)) { return deletes(current) }
        return deletes(cached) || !made.isEmpty
    }

    /// "Alles rückgängig machen" of the interrupted plan `interrupted`.
    public func interruptedUndo(_ interrupted: ChangePlan, cached: CollectionInventory) async -> Bool {
        let made = interrupted.collectionsMade
        if let current = await read(adding: made) {
            return InterruptedPlanUndo.deletesCollections(interrupted: interrupted, current: current)
        }
        return InterruptedPlanUndo.deletesCollections(interrupted: interrupted, current: cached) || !made.isEmpty
    }

    /// The album list now, with every album or folder of `made` it lacks looked up on its own
    /// (W3, as `ManagedAlbumCheck` does: a list that lacks albums for a while hides none the
    /// change deletes, and one that is really gone, deleted by the user or a removal, or a
    /// create that never landed, is not counted, NIT-1). Nil when Photos does not answer, or
    /// not within `limit` (SHOULD-2: the button does not wait for a slow or hanging
    /// Photos); the caller then answers on the safe side.
    private func read(adding made: Set<CollectionID>) async -> CollectionInventory? {
        let listAlbums = listAlbums, lookUp = lookUp
        return await Self.within(limit) {
            guard var current = try? await listAlbums() else { return nil }
            for id in made.sorted() where current[id] == nil {
                // A look-up that fails is no answer: the safe side (fourth review, NIT-1).
                let found: CollectionSnapshot?
                do { found = try await lookUp(id) } catch { return nil }
                if Task.isCancelled { return nil }
                if let found { current.upsert(found) }
            }
            return Task.isCancelled ? nil : current
        }
    }

    /// What `work` gives within `limit`, or nil: the work is cancelled then and not waited for.
    private static func within<T: Sendable>(_ limit: Duration, _ work: @escaping @Sendable () async -> T?) async -> T? {
        await withCheckedContinuation { continuation in
            let once = Once(continuation)
            let worker = Task { once.finish(await work()) }
            once.timer = Task {
                try? await Task.sleep(for: limit)
                guard !Task.isCancelled else { return }
                worker.cancel()
                once.finish(nil)
            }
        }
    }
}

/// Resumes its continuation once, with whichever answer comes first, and stops the timer.
private final class Once<T: Sendable>: Sendable {
    private struct State {
        var continuation: CheckedContinuation<T?, Never>?
        var timer: Task<Void, Never>?
        var done = false
    }
    private let state: Locked<State>

    init(_ continuation: CheckedContinuation<T?, Never>) {
        state = Locked(State(continuation: continuation))
    }

    var timer: Task<Void, Never>? {
        get { state.withLock { $0.timer } }
        set {
            let done = state.withLock { s in
                s.timer = newValue
                return s.done
            }
            if done { newValue?.cancel() }
        }
    }

    func finish(_ value: T?) {
        let (continuation, timer) = state.withLock { s -> (CheckedContinuation<T?, Never>?, Task<Void, Never>?) in
            defer { s.continuation = nil; s.done = true }
            return (s.continuation, s.timer)
        }
        timer?.cancel()
        continuation?.resume(returning: value)
    }
}

extension UndoPlanner {
    /// The undo of `executed` from Albumist's album records `albums` (`owned`, `createdByAlbumist`):
    /// the user's own photos and albums stay. `AppModel.undo` and the question before it plan
    /// it the same way.
    /// `wishes`: what the other changes the user still has want, and what nobody wants after it (`wishes(undoing:plans:undone:)`).
    /// `foldersByAlbumist`: the folders Albumist's changes made (`AlbumistStore.collectionsMadeByAlbumist`):
    /// one this undo leaves empty goes too (E30-23).
    public func undoPlan(for executed: ChangePlan, albums: [ManagedAlbumState], current: CollectionInventory,
                         foldersByAlbumist: Set<CollectionID> = [], wishes: Wishes = .init(),
                         earlierUndos: [ChangePlan], id: AlbumistID = AlbumistID(), now: Date = Date()) -> ChangePlan {
        var owned: [CollectionID: Set<AssetID>] = [:]
        for state in albums { owned[state.albumID, default: []].formUnion(state.addedByAlbumist) }
        // An album another plan made, left with only this plan's photos, goes too (plugin review N5).
        let created = Set(albums.filter(\.createdByAlbumist).map(\.albumID))
        return undoPlan(for: executed, current: current, owned: owned, createdByAlbumist: created, foldersByAlbumist: foldersByAlbumist,
                        keptForOthers: wishes.others, ending: wishes.ending, earlierUndos: earlierUndos, id: id, now: now)
    }

    /// Who wants what in the albums an undo touches.
    public struct Wishes: Equatable, Sendable {
        /// Per album, what other changes the user still has want there: it stays.
        public var others: [CollectionID: Set<AssetID>]
        /// Per album, what this change wanted there and wants no more once the plan is taken back. Nil: the plan's own wish.
        public var ending: [CollectionID: Set<AssetID>]?

        public init(others: [CollectionID: Set<AssetID>] = [:], ending: [CollectionID: Set<AssetID>]? = nil) {
            self.others = others
            self.ending = ending
        }
    }

    /// What the undo of `executed` leaves for others and what it takes, from every finished plan.
    public static func wishes(undoing executed: ChangePlan, plans: [ChangePlan], undone: Set<AlbumistID>) -> Wishes {
        Wishes(others: keptForOthers(undoing: executed, plans: plans, undone: undone), ending: ending(undoing: executed, plans: plans, undone: undone))
    }

    /// Per album, what the change `executed` is a part of wants there now and no longer without it. The first try, whose adds failed, wants all
    /// its photos as long as a retry that did them stands (Z825). Taking back either of the two ends that wish: another change taken back
    /// before left its photos for it, and nothing would take them out any more.
    static func ending(undoing executed: ChangePlan, plans: [ChangePlan], undone: Set<AlbumistID>) -> [CollectionID: Set<AssetID>] {
        var retriedFrom: [AlbumistID: AlbumistID] = [:]
        for plan in plans { if let r = plan.retries { retriedFrom[plan.id] = r } }
        let left = plans.filter {
            $0.id != executed.id && $0.reverts == nil && !undone.contains($0.id) && ($0.status == .completed || $0.status == .completedWithErrors)
                && executed.isSameChange(as: $0, retriedFrom: retriedFrom)
        }
        func wanted(by parts: [ChangePlan], among all: [ChangePlan]) -> [CollectionID: Set<AssetID>] {
            parts.reduce(into: [:]) { result, plan in
                let retries = all.filter { $0.retries != nil && $0.id != plan.id }
                for (album, assets) in plan.wantedMembers(retries: retries) { result[album, default: []].formUnion(assets) }
            }
        }
        // Only of plans that wrote their wish down; what the others added is told from their own record.
        let now = [executed] + left, after = wanted(by: left, among: left)
        var result = executed.wanted == nil ? [:] : executed.wantedMembers()
        for (album, wish) in wanted(by: now.filter { $0.wanted != nil }, among: now) {
            let ends = wish.subtracting(after[album] ?? [])
            if !ends.isEmpty { result[album, default: []].formUnion(ends) }
        }
        return result
    }

    /// Per album the undo of `executed` touches, the photos other changes the user still has
    /// want there (review P2-09): every finished plan in `plans` that is no undo, was not taken
    /// back (`undone`: the targets of completed undos) and is not the same change as
    /// `executed` (a retry of it, or the plan it retries). A plan whose undo was only partial
    /// still counts: its photos may still be there.
    public static func keptForOthers(undoing executed: ChangePlan, plans: [ChangePlan], undone: Set<AlbumistID>) -> [CollectionID: Set<AssetID>] {
        let albums = Set(executed.wantedMembers().keys).union(executed.touchedCollections)
        guard !albums.isEmpty else { return [:] }
        let finished = plans.filter { $0.status == .completed || $0.status == .completedWithErrors }
        var retriedFrom: [AlbumistID: AlbumistID] = [:]
        for plan in plans { if let r = plan.retries { retriedFrom[plan.id] = r } }
        // A wish from before "Album entfernen" no longer holds for the photos it took out (second review of P2-09).
        let removals = AlbumRemovals(in: finished, undone: undone)
        var result: [CollectionID: Set<AssetID>] = [:]
        let standing = finished.filter { $0.reverts == nil && !undone.contains($0.id) && !executed.isSameChange(as: $0, retriedFrom: retriedFrom) }
        for plan in standing {
            // Its adds failed and a retry did them: it wants all its photos there, not only those the retry added (Z825).
            let retries = standing.filter { $0.retries != nil && $0.id != plan.id && $0.isSameChange(as: plan, retriedFrom: retriedFrom) }
            for (album, assets) in plan.wantedMembers(retries: retries) where albums.contains(album) {
                let still = removals.still(assets, of: plan, in: album)
                if !still.isEmpty { result[album, default: []].formUnion(still) }
            }
        }
        return result
    }
}
