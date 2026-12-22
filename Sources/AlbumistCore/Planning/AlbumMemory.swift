import Foundation

/// What the memory outside the app has to hold, worked out from the journal and the album records (A173, E30-108). It is
/// always derived, never kept beside them: the first start after the update writes every album the database knows, and a
/// write that failed is made up for by the next one.
public struct AlbumMemory: Sendable {
    /// Albumist's records of its albums (`ManagedAlbumState`), as `settled` leaves them: which photos are still its own.
    public let records: [CollectionID: ManagedAlbumState]
    /// Changes a completed undo took back.
    public let undone: Set<AlbumistID>
    /// Changes whose results are not stored yet (`AlbumistStore.plansAwaitingFinalization`): the records lack them.
    public let awaiting: Set<AlbumistID>
    /// Albums and folders one of Albumist's own changes deleted.
    let deleted: Set<CollectionID>
    /// What "Album entfernen" took out of albums.
    private let removals: AlbumRemovals
    /// The albums changes of Albumist's that were not taken back let go of, each with those that stood for it (`ChangePlan.letGo`).
    private let letGo: [CollectionID: Set<AlbumistID>]
    /// Albums and folders a change stands for that surely made them.
    private let settled: Set<CollectionID>

    public init(plans: [ChangePlan], records: [ManagedAlbumState], undone: Set<AlbumistID>, awaiting: Set<AlbumistID> = []) {
        self.records = Self.settled(records, by: plans.filter { $0.status == .confirmed || $0.status == .running || awaiting.contains($0.id) })
        self.undone = undone
        self.awaiting = awaiting
        var deleted = Set<CollectionID>(), settled = Set<CollectionID>()
        var letGo: [CollectionID: Set<AlbumistID>] = [:]
        for plan in plans {
            if !undone.contains(plan.id) { letGo.merge(plan.letGo ?? [:]) { $0.union($1) } }
            for step in plan.steps {
                switch step.operation {
                case .createAlbum(let key, _, _), .createFolder(let key, _, _):
                    if let made = plan.resolvedKeys[key] { settled.insert(made) }
                case .deleteCollection(let id, _):
                    if case .succeeded = step.state { deleted.insert(id) }
                default:
                    continue
                }
            }
        }
        self.deleted = deleted
        self.settled = settled
        self.removals = AlbumRemovals(in: plans, undone: undone)
        self.letGo = letGo
    }

    /// The records as they will be once `plans`, whose results are not stored yet, are: the albums such a change deleted are gone, and
    /// the photos it took out are nobody's at once. The app may end here and be deleted, and a photo the user then puts back by hand
    /// must never count as Albumist's.
    private static func settled(_ records: [ManagedAlbumState], by plans: [ChangePlan]) -> [CollectionID: ManagedAlbumState] {
        var byID = Dictionary(records.map { ($0.albumID, $0) }, uniquingKeysWith: { first, _ in first })
        for plan in plans {
            for step in plan.steps {
                if case .deleteCollection(let id, _) = step.operation, case .succeeded = step.state { byID[id] = nil }
            }
            for (album, photos) in plan.takenOut {
                byID[album]?.addedByAlbumist.subtract(photos)
                // Nothing of Albumist's left in it: let go of, as `ManagedAlbumTracker.record` will.
                if byID[album]?.addedByAlbumist.isEmpty == true { byID[album]?.createdByAlbumist = false }
            }
        }
        return byID
    }

    /// The entries of one change, and the accounts whose stored entry is to stay as it is: an album without a record, unless
    /// Albumist itself let go of it ("Album entfernen" where the user's photos are in, too). The album check drops the record
    /// of an album Photos does not show; it may only be missing for a while (iCloud, W3), so the memory never forgets it for that.
    public struct Part: Sendable {
        public var entries: [AlbumMemoryEntry] = []
        public var untouched: Set<String> = []
    }

    /// - Parameter only: just these albums and folders. A running change writes the one it is at, before every next step: that
    ///   must not cost more the more albums it has.
    public func part(of plan: ChangePlan, only: Set<CollectionID>? = nil) -> Part {
        guard plan.reverts == nil, plan.status != .draft else { return Part() }
        let isClosed = plan.status == .cancelled || undone.contains(plan.id)
        let isStored = (plan.status == .completed || plan.status == .completedWithErrors) && !awaiting.contains(plan.id)
        var part = Part()
        let wishes = isClosed ? [:] : plan.wantedMembers(in: only)
        if isClosed { part.entries = late(of: plan) }
        for touched in Touched.all(of: plan, only: only) {
            guard !deleted.contains(touched.id) else { continue }
            if isClosed && !(touched.isFolder && touched.origin == .made) { continue }
            // A folder found by its name may be the user's: nothing to remember.
            if touched.isFolder && touched.origin == .found { continue }
            let record = records[touched.id]
            // One that may still land has no record until the album check sees it.
            let isRecorded = isStored && !touched.isFolder && !(touched.origin == .late && record == nil)
            var added = removals.still(touched.added, of: plan, in: touched.id)
            if isRecorded {
                // An album Albumist let go of is the user's with all that is in it; empty, it still goes with the undo.
                guard record != nil || letGo[touched.id]?.contains(plan.id) == true else {
                    part.untouched.insert(AlbumMemoryEntry.account(plan.id, touched.id))
                    continue
                }
                added.formIntersection(record?.addedByAlbumist ?? [])
            }
            let wanted = removals.still(wishes[touched.id] ?? [], of: plan, in: touched.id)
                .intersection(record?.addedByAlbumist ?? []).subtracting(added)
            if touched.origin == .extended && added.isEmpty && wanted.isEmpty { continue }
            let isMade = touched.origin != .extended && touched.origin != .found
            part.entries.append(AlbumMemoryEntry(
                change: plan.id, createdAt: plan.createdAt, confirmedAt: plan.confirmedAt, retries: plan.retries,
                collection: touched.id, isFolder: touched.isFolder, origin: touched.origin,
                isOwn: isRecorded ? record?.createdByAlbumist ?? false : isMade || record?.createdByAlbumist ?? false,
                isClosed: isClosed, countsElsewhere: plan.albumsFromRetriedPlan?.contains(touched.id) ?? false, order: touched.order,
                sources: touched.sources, added: PhotoMarks(added, in: touched.id),
                wanted: wanted.isEmpty ? nil : PhotoMarks(wanted, in: touched.id)))
        }
        return part
    }

    /// Albums and folders a change taken back or dropped asked Photos for without an answer, and that no later change has
    /// taken on (audit N-02): should one land after all, it is Albumist's own. It then stands in a change of its own, so
    /// "Rückgängig" can take it back; until then nothing shows it.
    public func late(of plan: ChangePlan) -> [AlbumMemoryEntry] {
        guard plan.reverts == nil, plan.status == .cancelled || undone.contains(plan.id) else { return [] }
        let open = (plan.record?.mayStillLand(resolved: plan.resolvedKeys) ?? []).filter { !deleted.contains($0) && !settled.contains($0) }
        return open.enumerated().map { order, id in
            AlbumMemoryEntry(change: AlbumMemoryRecall.openChange(plan.id.rest, undone: undone), createdAt: plan.createdAt, confirmedAt: plan.confirmedAt,
                             collection: id, isFolder: false, origin: .leftOver, isOwn: true, isClosed: false, countsElsewhere: false,
                             order: order, sources: [], added: PhotoMarks([], in: id))
        }
    }

    /// Albums of Albumist's that no change in the history stands for, or that hold photos of Albumist's no change names.
    /// `plans`: every change; those that stand for albums are the ones `part(of:)` gives entries for.
    public func unnamed(besides plans: [ChangePlan], only: Set<CollectionID>? = nil) -> [AlbumMemoryEntry] {
        var named: [CollectionID: Set<AssetID>] = [:]
        for plan in plans where plan.reverts == nil && plan.status != .draft && plan.status != .cancelled && !undone.contains(plan.id) {
            let wishes = plan.wantedMembers(in: only)
            for touched in Touched.all(of: plan, only: only) where !touched.isFolder {
                named[touched.id, default: []].formUnion(removals.still(touched.added.union(wishes[touched.id] ?? []), of: plan, in: touched.id))
            }
        }
        return records.values.filter { only?.contains($0.albumID) ?? true }.sorted { $0.albumID < $1.albumID }.compactMap { record in
            let rest = record.addedByAlbumist.subtracting(named[record.albumID] ?? [])
            guard !rest.isEmpty || record.createdByAlbumist && named[record.albumID] == nil else { return nil }
            return AlbumMemoryEntry(
                change: nil, createdAt: .distantPast, collection: record.albumID, isFolder: false,
                origin: record.createdByAlbumist ? .made : .extended, isOwn: record.createdByAlbumist, isClosed: false, countsElsewhere: false,
                order: 0, sources: [record.sourceID] + record.otherSourceIDs.sorted { $0.rawValue < $1.rawValue },
                added: PhotoMarks(rest, in: record.albumID))
        }
    }

    /// Albums the records or Albumist's own changes speak for, also without a change that stands for them: an entry without a
    /// change (`unnamed`) of any other album may still be needed. The album check drops the record of an album Photos does not
    /// show, and that may only be for a while.
    public var spokenFor: Set<CollectionID> { deleted.union(records.keys).union(letGo.keys) }

    /// Albums and folders whose entry may differ between two states of a running change: those of its steps that changed, and
    /// those Photos gave an id since.
    public static func changed(from old: ChangePlan?, to new: ChangePlan) -> Set<CollectionID> {
        guard let old, old.id == new.id, old.steps.count == new.steps.count else {
            return Set(Touched.all(of: new).map(\.id))
        }
        var ids = Set<CollectionID>()
        for (index, step) in new.steps.enumerated() {
            let isSame = step == old.steps[index] && new.record?.media[step.id] == old.record?.media[step.id]
                && new.record?.unverified.contains(step.id) == old.record?.unverified.contains(step.id)
            if !isSame, let id = Touched.collection(of: step, in: new) { ids.insert(id) }
        }
        let known = Set((old.record?.maybeCreated.values).map(Array.init) ?? []).union(old.record?.earlierMaybeCreated ?? [])
        let noted = Set((new.record?.maybeCreated.values).map(Array.init) ?? []).union(new.record?.earlierMaybeCreated ?? [])
        return ids.union(noted.subtracting(known)).union(Set(new.resolvedKeys.values).subtracting(old.resolvedKeys.values))
    }
}

extension ChangePlan {
    /// Writes down that the records of `albums` ended with this change, and which of the finished changes `plans` stood for them.
    public mutating func noteLetGo(of albums: Set<CollectionID>, from plans: [ChangePlan]) {
        guard !albums.isEmpty else { return }
        var letGo = letGo ?? [:]
        for album in albums { letGo[album] = letGo[album] ?? [] }
        for plan in plans {
            for touched in Touched.all(of: plan, only: albums) { letGo[touched.id]?.insert(plan.id) }
        }
        self.letGo = letGo
    }
}

/// An album or folder a change made or put photos into, as its journal says.
struct Touched {
    var id: CollectionID
    var isFolder: Bool
    var origin: AlbumMemoryEntry.Origin
    var order: Int
    var sources: [AlbumistID] = []
    /// What the change put in, as far as it may be claimed: confirmed by Photos, or, in an album the change made itself, also
    /// what was written down before Photos was asked (the photos that are there count, `UndoPlanner`).
    var added = Set<AssetID>()

    static func all(of plan: ChangePlan, only: Set<CollectionID>? = nil) -> [Touched] {
        var order: [CollectionID] = []
        var byID: [CollectionID: Touched] = [:]
        func touch(_ id: CollectionID, _ make: () -> Touched) {
            guard byID[id] == nil else { return }
            byID[id] = make()
            order.append(id)
        }
        for (index, step) in plan.steps.enumerated() {
            guard let id = collection(of: step, in: plan), only?.contains(id) ?? true else { continue }
            switch step.operation {
            case .createFolder(let key, _, _), .createAlbum(let key, _, _):
                let isFolder = if case .createFolder = step.operation { true } else { false }
                let isFound = plan.record?.adoptedKeys.contains(key) == true
                touch(id) { Touched(id: id, isFolder: isFolder, origin: isFound ? .found : .made, order: index) }
            case .addAssets(_, let planned):
                touch(id) { Touched(id: id, isFolder: false, origin: .extended, order: index) }
                let claimed = claimed(step, planned: planned, in: plan, isMade: byID[id]?.origin == .made)
                byID[id]?.added.formUnion(claimed)
            default:
                continue
            }
            if let source = step.sourceID, byID[id]?.sources.contains(source) == false { byID[id]?.sources.append(source) }
        }
        // Everything the change wants was there already: no step names the album, but the photos stay wanted (P2-09).
        for wished in plan.wantedMembers(in: only).keys.sorted() {
            touch(wished) { Touched(id: wished, isFolder: false, origin: .extended, order: plan.steps.count) }
        }
        for late in plan.record?.mayStillLand(resolved: plan.resolvedKeys) ?? [] where only?.contains(late) ?? true {
            // Whether it is a folder shows only when it is there (`AlbumMemoryRecall`).
            touch(late) { Touched(id: late, isFolder: false, origin: .late, order: plan.steps.count) }
        }
        return order.compactMap { byID[$0] }
    }

    /// The album or folder a step made or fills; nil for a step that did neither (yet).
    static func collection(of step: PlanStep, in plan: ChangePlan) -> CollectionID? {
        switch step.operation {
        case .createFolder(let key, _, _), .createAlbum(let key, _, _):
            switch step.state {
            case .succeeded(let made, _): made ?? plan.resolvedKeys[key]
            // Made, only the check after it failed (audit 2, 1.7).
            case .failed: plan.resolvedKeys[key]
            // Cut off inside the change: the id written down there (review P2-01).
            case .pending, .running: plan.resolvedKeys[key] ?? plan.record?.maybeCreated[key]
            case .skipped: nil
            }
        case .addAssets(.existing(let id), _): id
        case .addAssets(.planned(let key), _): plan.resolvedKeys[key]
        default: nil
        }
    }

    private static func claimed(_ step: PlanStep, planned: [AssetID], in plan: ChangePlan, isMade: Bool) -> [AssetID] {
        if let media = plan.record?.media[step.id] {
            return isMade || plan.record?.unverified.contains(step.id) != true ? media : []
        }
        if case .succeeded = step.state { return planned }
        return []
    }
}
