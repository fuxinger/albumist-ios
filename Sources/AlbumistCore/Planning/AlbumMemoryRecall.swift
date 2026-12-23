import Foundation

/// Brings back what the memory outside the app holds (A173, E30-108): after Albumist was deleted and installed again, its
/// changes and its album records, from the entries and from what is in Photos now. Never by a name: only an album or folder
/// with the remembered id is Albumist's, and only the photos whose mark is remembered. What Photos does not show (deleted
/// by the user, or missing for a while) waits; it is never forgotten.
///
/// A change comes back finished, with the album names of today (the memory holds none), under its old id, so the free albums
/// counted for it stay counted once and come back with its undo. One that was cut off comes back as what it did until then.
public struct AlbumMemoryRecall: Sendable {
    /// Changes to store: new ones, and known ones an album came back to.
    public private(set) var plans: [ChangePlan] = []
    /// The album records with what came back.
    public private(set) var records: [ManagedAlbumState]
    /// Accounts whose album or folder Photos does not show now.
    public private(set) var waiting: Set<String> = []

    /// - Parameter entries: those the database does not hold yet (`AlbumMemoryKeeper`).
    /// - Parameter inventory: the album list, with full access to the photos.
    /// - Parameter known: the changes of the database that entries belong to (their album was missing before).
    /// - Parameter undone: changes of the database that were taken back.
    public init(entries: [AlbumMemoryEntry], inventory: CollectionInventory, records: [ManagedAlbumState] = [],
                known: [ChangePlan] = [], undone: Set<AlbumistID> = []) {
        self.records = records
        var plansByID = Dictionary(known.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var found: [AlbumistID: [AlbumMemoryEntry]] = [:]
        for var entry in entries {
            // Whether one that landed late is a folder shows only now.
            let isKindKnown = entry.origin != .late && entry.origin != .leftOver
            guard let node = inventory[entry.collection], !isKindKnown || entry.isFolder == (node.kind == .folder),
                  node.kind == .folder || node.kind == .userAlbum else {
                waiting.insert(entry.account)
                continue
            }
            entry.isFolder = node.kind == .folder
            // Photos in one that landed for a change taken back are the user's, and so is the album then.
            if !entry.isFolder && !(entry.origin == .leftOver && !node.assetIDs.isEmpty) { claim(entry, in: node) }
            guard let change = entry.change else { continue }
            found[entry.isClosed ? change : Self.openChange(change, undone: undone), default: []].append(entry)
        }
        let owned = Dictionary(self.records.map { ($0.albumID, $0.addedByAlbumist) }, uniquingKeysWith: { first, _ in first })
        for (change, entries) in found {
            var plan = plansByID[change] ?? Self.empty(change, entries[0])
            Self.append(entries, to: &plan, inventory: inventory)
            // A row in the history only for a change whose undo would do something with an album, or that wants photos of
            // Albumist's there another change put in: the undo of that one has to leave them (P2-09). Folders alone go with
            // the next undo that finds them empty (E30-23).
            let isWanting = plan.wanted?.contains { !$0.assets.isEmpty } == true
            let undo = UndoPlanner().undoPlan(for: plan, current: inventory, owned: owned)
            let counts = !undone.contains(change) && entries.contains { !$0.isClosed } && (isWanting || undo.steps.contains { step in
                switch step.operation {
                case .removeAssets: true
                case .deleteCollection(let id, _):
                    // A folder that landed after its change was taken back stands alone: nothing else would ever take it away.
                    inventory[id]?.kind == .userAlbum || entries.contains { $0.collection == id && $0.origin == .leftOver }
                default: false
                }
            })
            if plan.status == .draft || plan.status == .cancelled { plan.status = counts ? .completed : .cancelled }
            plansByID[change] = plan
            plans.append(plan)
        }
        plans.sort { ($0.createdAt, $0.id.rawValue) < ($1.createdAt, $1.id.rawValue) }
    }

    /// The change an album that turns up now belongs to: `change`, or, when that was taken back while the album was missing, what
    /// is left of it as a change of its own, which can be taken back again.
    public static func openChange(_ change: AlbumistID, undone: Set<AlbumistID>) -> AlbumistID {
        var open = change
        while undone.contains(open) { open = open.rest }
        return open
    }

    /// The album counts as Albumist's again, with the photos whose mark is remembered.
    private mutating func claim(_ entry: AlbumMemoryEntry, in album: CollectionSnapshot) {
        let ours = entry.added.matching(album.assetIDs, in: album.id).union(entry.wanted?.matching(album.assetIDs, in: album.id) ?? [])
        if let index = records.firstIndex(where: { $0.albumID == album.id }) {
            records[index].addedByAlbumist.formUnion(ours)
            if entry.isOwn { records[index].createdByAlbumist = true }
            records[index].otherSourceIDs.formUnion(entry.sources.filter { $0 != records[index].sourceID })
            return
        }
        guard entry.isOwn || !ours.isEmpty, let source = entry.sources.first ?? entry.change else { return }
        var record = ManagedAlbumState(albumID: album.id, sourceID: source, lastKnownTitle: album.title, lastKnownParentID: album.parentID,
                                       lastKnownMembers: album.assetIDs, addedByAlbumist: ours, createdByAlbumist: entry.isOwn)
        record.otherSourceIDs = Set(entry.sources).subtracting([source])
        records.append(record)
    }

    private static func empty(_ id: AlbumistID, _ entry: AlbumMemoryEntry) -> ChangePlan {
        var plan = ChangePlan(id: id, createdAt: entry.createdAt, confirmedAt: entry.confirmedAt, status: .draft, baseline: [:],
                              baselineCollectionIDs: [], steps: [], conflicts: [], notes: [], resolvedKeys: [:])
        plan.retries = entry.retries
        plan.record = ExecutionRecord()
        plan.finalizedAt = entry.confirmedAt ?? entry.createdAt
        return plan
    }

    /// The steps the change would have in the journal, done, with the names of today.
    private static func append(_ entries: [AlbumMemoryEntry], to plan: inout ChangePlan, inventory: CollectionInventory) {
        let done = plan.confirmedAt ?? plan.createdAt
        func parent(of id: CollectionID) -> FolderRef {
            guard let parent = inventory[id]?.parentID else { return .topLevel }
            // The key of a remembered folder is its id, never its name.
            return plan.resolvedKeys[parent.rawValue] == parent ? .planned(parent.rawValue) : .existing(parent)
        }
        func add(_ operation: PlannedOperation, _ entry: AlbumMemoryEntry, made: CollectionID? = nil) -> String {
            let id = "\(plan.id.rawValue)-\(plan.steps.count)-memory"
            plan.steps.append(PlanStep(id: id, operation: operation, sourceID: entry.sources.first,
                                       state: .succeeded(createdID: made, verifiedAt: done)))
            return id
        }
        // Folders from the top, then the albums as the change made them.
        let folders = entries.filter(\.isFolder).sorted {
            (inventory.path(of: $0.collection).count, $0.order, $0.collection) < (inventory.path(of: $1.collection).count, $1.order, $1.collection)
        }
        let albums = entries.filter { !$0.isFolder }.sorted { ($0.order, $0.collection) < ($1.order, $1.collection) }
        for entry in folders + albums {
            // One the change stands for already (the copy of the decisions brought it back first) is not added a second time.
            guard let node = inventory[entry.collection], !plan.resolvedKeys.values.contains(entry.collection),
                  !plan.steps.contains(where: { Touched.collection(of: $0, in: plan) == entry.collection }) else { continue }
            let key = entry.collection.rawValue
            if entry.countsElsewhere { plan.albumsFromRetriedPlan = (plan.albumsFromRetriedPlan ?? []).union([entry.collection]) }
            let album: AlbumRef
            switch entry.origin {
            case .made, .found, .late, .leftOver:
                // One that landed late is there now, so the change made it.
                _ = add(entry.isFolder ? .createFolder(key: key, title: node.title, parent: parent(of: node.id))
                                       : .createAlbum(key: key, title: node.title, parent: parent(of: node.id)), entry, made: node.id)
                plan.resolvedKeys[key] = node.id
                if entry.origin == .found { plan.record?.adoptedKeys.insert(key) }
                album = .planned(key)
            case .extended:
                album = .existing(node.id)
            }
            if entry.isFolder { continue }
            let added = entry.added.matching(node.assetIDs, in: node.id).sorted()
            if !added.isEmpty {
                let step = add(.addAssets(album: album, assets: added), entry)
                plan.record?.media[step] = added
            }
            let wanted = Set(added).union(entry.wanted?.matching(node.assetIDs, in: node.id) ?? []).sorted()
            plan.wanted = (plan.wanted ?? []) + [AlbumWish(album: album, assets: wanted, sourceID: entry.sources.first)]
        }
        var record = plan.record ?? ExecutionRecord()
        record.recordNames(of: plan, inventory: inventory)
        plan.record = record
    }
}

extension AlbumistID {
    /// What is left of this change after it was taken back (`AlbumMemoryRecall.openChange`).
    var rest: AlbumistID { .stable(rawValue, "rest") }
}
