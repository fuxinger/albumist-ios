import Foundation

/// Reference to a folder that already exists or is created earlier in the same plan.
public enum FolderRef: Hashable, Sendable, Codable {
    case topLevel
    case existing(CollectionID)
    case planned(String)
}

/// Reference to an album that already exists or is created earlier in the same plan.
public enum AlbumRef: Hashable, Sendable, Codable {
    case existing(CollectionID)
    case planned(String)
}

/// The complete, closed set of operations Albumist can perform (prompt §16.1).
/// There is deliberately no operation that deletes, modifies or copies original media.
public enum PlannedOperation: Hashable, Sendable, Codable {
    case createFolder(key: String, title: String, parent: FolderRef)
    case createAlbum(key: String, title: String, parent: FolderRef)
    case addAssets(album: AlbumRef, assets: [AssetID])
    case renameCollection(CollectionID, from: String, to: String)
    case moveCollection(CollectionID, from: CollectionID?, to: FolderRef)
    /// Removes album *memberships* only (merge or undo). Originals stay in the library.
    case removeAssets(album: CollectionID, assets: [AssetID])
    /// Deletes an album or folder *container*. Originals stay in the library.
    case deleteCollection(CollectionID, title: String)
}

public enum StepState: Hashable, Sendable, Codable {
    case pending
    /// Started but not confirmed – must be reconciled with the library before retrying.
    case running(startedAt: Date)
    case succeeded(createdID: CollectionID?, verifiedAt: Date)
    case failed(reason: String)
    case skipped(reason: String)

    public var isFinished: Bool {
        switch self {
        case .succeeded, .failed, .skipped: true
        default: false
        }
    }

    var isFailed: Bool { if case .failed = self { true } else { false } }

    var isFailedOrSkipped: Bool {
        switch self {
        case .failed, .skipped: true
        default: false
        }
    }
}

public struct PlanStep: Hashable, Sendable, Codable, Identifiable {
    /// Deterministic idempotency key: plan id + index + content hash.
    public var id: String
    public var operation: PlannedOperation
    public var sourceID: AlbumistID?
    public var state: StepState

    public init(id: String, operation: PlannedOperation, sourceID: AlbumistID?, state: StepState = .pending) {
        self.id = id
        self.operation = operation
        self.sourceID = sourceID
        self.state = state
    }
}

public enum PlanConflict: Hashable, Sendable, Codable {
    /// Two new albums with the same title in the same folder.
    case duplicatePlannedTitle(title: String, folderPath: [String], sources: [AlbumistID])
    /// An unrelated album with this title already exists in the target folder.
    case titleExistsInFolder(title: String, existing: CollectionID)
    case albumMissing(CollectionID)
    case albumNotEditable(CollectionID)
    case albumChangedSincePreview(CollectionID)
    case assetsUnavailable(count: Int)
    case writeAccessMissing

    /// Blocking conflicts prevent execution until the user decides again (prompt §7, Schritt 7/9).
    public var isBlocking: Bool {
        switch self {
        case .titleExistsInFolder: false
        default: true
        }
    }
}

/// Non-blocking information shown with the plan.
public enum PlanNote: Hashable, Sendable, Codable {
    case respectedManualRemovals(count: Int)
    /// An undo left these photos in the album: another change the user still has wants them
    /// there (review P2-09). Its own undo takes them.
    case keptForOtherPlans(album: CollectionID, count: Int)
    case skippedDeletedByUser(AlbumistID)
    case skippedRejected(AlbumistID)
    case optionalItemsNotIncluded(count: Int)
}

public enum PlanStatus: String, Sendable, Codable {
    case draft, confirmed, running, completed, completedWithErrors, cancelled
}

/// The photos a plan wants in one album (`ChangePlan.wanted`).
public struct AlbumWish: Hashable, Sendable, Codable {
    public var album: AlbumRef
    public var assets: [AssetID]
    /// The suggestion that wants them: a wish counts only once its adds there were carried
    /// out (`ChangePlan.wantedMembers`).
    public var sourceID: AlbumistID?

    public init(album: AlbumRef, assets: [AssetID], sourceID: AlbumistID? = nil) {
        self.album = album
        self.assets = assets
        self.sourceID = sourceID
    }
}

/// A concrete, persisted change plan. Only confirmed plans are executed (prompt §16).
public struct ChangePlan: Hashable, Sendable, Codable, Identifiable {
    public var id: AlbumistID
    public var createdAt: Date
    public var confirmedAt: Date?
    public var status: PlanStatus
    /// Fingerprints of every existing collection the plan touches, taken at preview time.
    public var baseline: [CollectionID: String]
    /// Collection ids that existed at preview time (to recognize albums created by us).
    public var baselineCollectionIDs: Set<CollectionID>
    public var steps: [PlanStep]
    public var conflicts: [PlanConflict]
    public var notes: [PlanNote]
    /// Planned key → created collection id, filled during execution.
    public var resolvedKeys: [String: CollectionID]
    /// Set on an undo plan: the plan whose changes it takes back.
    public var reverts: AlbumistID? = nil
    /// What execution really did, step by step (written before every library call, settled
    /// after it). Undo, the managed-album records, the result screen and the free-album count
    /// use it instead of the planned operations. Missing in plans saved by older versions.
    public var record: ExecutionRecord? = nil
    /// Albums this plan may delete only while they hold nothing but these media (undo and
    /// removal plans). An album that got other photos meanwhile is kept; only these leave it.
    public var deleteGuards: [CollectionID: Set<AssetID>]? = nil
    /// Set once everything that follows a run (managed albums, decisions, free albums) is
    /// stored. A finished plan without it is completed again at the next launch.
    public var finalizedAt: Date? = nil
    /// Set on a retry plan ("Erneut versuchen"): the plan whose unfinished steps it runs.
    public var retries: AlbumistID? = nil
    /// Albums the retried plan created. Adding to them now does not use another free album.
    public var albumsFromRetriedPlan: Set<CollectionID>? = nil
    /// Per album, every photo the plan's suggestions want in it, also those that were there
    /// already and so got no step (review P2-09). Two plans can fill the same album: the undo
    /// of one leaves the photos another plan still wants (`UndoPlanner`, `keptForOthers`), and
    /// the later undo of that one takes them. Nil in plans of older versions and in undo,
    /// removal and retry plans: what they added stands for what they want (`wantedMembers`).
    public var wanted: [AlbumWish]?
    /// Albums whose record ended with this change, each with the changes that stood for it until then (never compared by time:
    /// the clock of the iPhone may have been set back). It took out the last photos that were Albumist's and left the user's own
    /// ("Album entfernen", an undo), or deleted the album. Set when its results are stored (`AlbumistStore.finalize`). The
    /// record of an album Photos does not show ends as well, but that one may come back (`AlbumMemory`).
    public var letGo: [CollectionID: Set<AlbumistID>]?

    public var summary: PlanSummary { PlanSummary(self) }

    /// Whether it makes or fills an album of one of these suggestions. An undo never does.
    public func fills(_ suggestions: Set<AlbumistID>) -> Bool {
        reverts == nil && !suggestions.isEmpty && steps.contains { step in
            guard let source = step.sourceID, suggestions.contains(source) else { return false }
            return switch step.operation {
            case .createAlbum, .addAssets: true
            default: false
            }
        }
    }

    /// Albums this plan uses from the free allowance: new albums and extended existing ones,
    /// except albums an earlier run of the same changes created (counted with that run).
    /// `applied` counts what really happened, otherwise what is planned. An album Photos made
    /// whose check failed afterwards (its id is written down) counts as made: it is in Photos,
    /// and undo removes it like any other (plugin review N4: it was never counted).
    public func freeAlbumUse(applied: Bool) -> Int {
        var newAlbums = 0
        var extended = Set<CollectionID>()
        for step in steps {
            let succeeded: Bool = if case .succeeded = step.state { true } else { false }
            switch step.operation {
            case .createAlbum(let key, _, _):
                if !applied || succeeded || resolvedKeys[key] != nil { newAlbums += 1 }
            case .addAssets(.existing(let id), let assets):
                let added = applied ? confirmedMedia(of: step) : assets
                if !added.isEmpty { extended.insert(id) }
            default:
                break
            }
        }
        return newAlbums - (applied ? leftEmpty.count : 0) + extended.subtracting(albumsFromRetriedPlan ?? []).count
    }

    /// The albums this plan uses from the free allowance, per album, as `FreeAlbumLedger` counts
    /// them since 2.12.2026 (Fable B7): its new albums and the existing albums it adds photos to.
    /// Folders never count (E30-23: a country becomes a folder of trip albums), nor do renaming
    /// or moving. `applied`: what really happened, each album made by its id in Photos (written
    /// down when Photos made it, also when the check after failed); otherwise what is planned,
    /// new albums without an id yet. A retry never holds the albums the retried plan made or
    /// filled (they count with that run): the undo of the first run takes the retry's photos
    /// with it, as the same change, and deletes an album it made (second review Fable K1, K2).
    public func freeAlbums(applied: Bool) -> FreeAlbumUse {
        var use = FreeAlbumUse()
        var unknown = 0
        for step in steps {
            switch step.operation {
            case .createAlbum(let key, _, _):
                guard applied else {
                    use.new += 1
                    continue
                }
                if let made = resolvedKeys[key] {
                    use.albums.insert(made.rawValue)
                } else if case .succeeded(let made, _) = step.state {
                    // Without an id (never seen) the album still counts, under a number of its own:
                    // never its key, which holds its title and folders (K3, Schutz der Fotos).
                    use.albums.insert(made?.rawValue ?? "\(id.rawValue)/made/\(unknown)")
                    if made == nil { unknown += 1 }
                }
            case .addAssets(.existing(let album), let assets):
                if !(applied ? confirmedMedia(of: step) : assets).isEmpty { use.albums.insert(album.rawValue) }
            default:
                break
            }
        }
        use.leaveOut(Set((albumsFromRetriedPlan ?? []).map(\.rawValue)), countedWith: retries)
        if applied { use.albums.subtract(leftEmpty.map(\.rawValue)) }
        return use
    }

    /// Existing albums this plan verifiably added media to (the ones `freeAlbumUse(applied:
    /// true)` counts as extended).
    public var extendedAlbums: Set<CollectionID> {
        var extended = Set<CollectionID>()
        for step in steps {
            if case .addAssets(.existing(let id), _) = step.operation, !confirmedMedia(of: step).isEmpty { extended.insert(id) }
        }
        return extended
    }
    /// What really happened (planned counts for plans from older versions).
    public var appliedSummary: PlanSummary { PlanSummary(applied: self) }

    /// Whether this plan still has an album or folder to delete in Photos (a step not finished
    /// yet). iOS asks the user once more before it deletes one, and Albumist says so before
    /// (review 18.11., P3-07): an undo that only takes photos out of albums deletes nothing.
    public var deletesCollections: Bool {
        steps.contains { step in
            if case .deleteCollection = step.operation { !step.state.isFinished } else { false }
        }
    }

    /// How many albums iOS asks about: those this plan still deletes or, when it deletes none, those
    /// it made that taking it back may delete, as far as `inventory` holds them; folders are not
    /// counted. Only for the words ("das Album", "die Alben"): whether iOS asks at all says
    /// `deletesCollections` or `DeleteQuestion`.
    public func albumsThatMayGo(in inventory: CollectionInventory) -> Int {
        let open = steps.compactMap { step -> CollectionID? in
            guard case .deleteCollection(let id, _) = step.operation, !step.state.isFinished else { return nil }
            return id
        }
        let ids = open.isEmpty ? collectionsMade : Set(open)
        return ids.filter { inventory[$0]?.kind == .userAlbum }.count
    }

    /// Whether a folder from before this plan holds nothing but what the plan made: taking the plan
    /// back empties it, and an empty folder of Albumist's goes too (E30-23), which the words about
    /// the plan's own albums and folders do not say (second check of E30-118, M1).
    public func emptiesOlderFolder(in inventory: CollectionInventory) -> Bool {
        let made = collectionsMade
        return made.contains { id in
            guard let parent = inventory[id]?.parentID, !made.contains(parent), let folder = inventory[parent] else { return false }
            return folder.childIDs.allSatisfy(made.contains)
        }
    }

    /// The folder this plan made `album` in; nil also when it made it at the top level or did not make it.
    public func folder(madeIn album: CollectionID) -> CollectionID? {
        for case .createAlbum(let key, _, let parent) in steps.map(\.operation) where resolvedKeys[key] == album {
            switch parent {
            case .topLevel: return nil
            case .existing(let folder): return folder
            case .planned(let key): return resolvedKeys[key]
            }
        }
        return nil
    }

    /// Albums and folders this plan made in Photos, or may have made: the ids Photos gave its
    /// create steps (resolved, written down inside the change, or given back by a step that
    /// succeeded). Never one found by its name after an interruption (`adoptedKeys`): undo
    /// keeps those.
    public var collectionsMade: Set<CollectionID> {
        var made = Set<CollectionID>(record?.earlierMaybeCreated ?? [])
        let adopted = record?.adoptedKeys ?? []
        for step in steps {
            switch step.operation {
            case .createAlbum(let key, _, _), .createFolder(let key, _, _):
                guard !adopted.contains(key) else { continue }
                if let id = resolvedKeys[key] { made.insert(id) }
                if let id = record?.maybeCreated[key] { made.insert(id) }
                if case .succeeded(let created?, _) = step.state { made.insert(created) }
            default:
                continue
            }
        }
        return made
    }

    /// Media an add or remove step verifiably changed: the settled journal entry, and nothing
    /// while the outcome is unclear (interrupted, or the read-back failed), so an intent is
    /// never counted as done (audit 2, 6.2). Plans from versions without a journal fall back
    /// to their succeeded steps. Summary, free albums and receipt all count with this.
    public func confirmedMedia(of step: PlanStep) -> [AssetID] {
        let planned: [AssetID]
        switch step.operation {
        case .addAssets(_, let assets), .removeAssets(_, let assets): planned = assets
        default: return []
        }
        let succeeded: Bool = if case .succeeded = step.state { true } else { false }
        if record?.unverified.contains(step.id) == true { return [] }
        return record?.media[step.id] ?? (succeeded ? planned : [])
    }

    /// The photos Photos confirmed this change took out of albums that are still there, also out of one it was to delete and kept
    /// for the user's photos (`ManagedAlbumTracker.record`).
    public var takenOut: [CollectionID: Set<AssetID>] {
        var result: [CollectionID: Set<AssetID>] = [:]
        for step in steps {
            let taken: (album: CollectionID, photos: [AssetID])
            switch step.operation {
            case .removeAssets(let album, _): taken = (album, confirmedMedia(of: step))
            case .deleteCollection(let album, _):
                if case .succeeded = step.state { continue }
                taken = (album, record?.unverified.contains(step.id) == true ? [] : record?.media[step.id] ?? [])
            default: continue
            }
            if !taken.photos.isEmpty { result[taken.album, default: []].formUnion(taken.photos) }
        }
        return result
    }
}

extension ChangePlan {
    /// This plan with the ids written down for its new albums and folders in `stored` (the same
    /// plan's record as it is stored) that it lacks (`ExecutionRecord.takeNotedIDs`).
    @discardableResult
    public mutating func takeNotedIDs(from stored: ExecutionRecord?) -> Bool {
        guard let stored, !stored.maybeCreated.isEmpty || !stored.earlierMaybeCreated.isEmpty else { return false }
        var merged = record ?? ExecutionRecord()
        guard merged.takeNotedIDs(from: stored) else { return false }
        record = merged
        return true
    }
}

/// The journal of what a plan really changed.
public struct ExecutionRecord: Hashable, Sendable, Codable {
    /// Step id → media the step added (addAssets) or removed (removeAssets, or our media
    /// taken out of an album that was kept instead of deleted). While a step id is in
    /// `unverified` this is the intent written before the library call; afterwards it is
    /// exactly what the library shows changed.
    public var media: [String: [AssetID]] = [:]
    /// Steps whose library call may or may not have happened (interrupted, or the read-back failed).
    public var unverified: Set<String> = []
    /// Planned keys whose album or folder was found after an interruption instead of being
    /// created verifiably by this run. Albumist cannot prove it made them, so it never
    /// deletes them; undo only takes its own media back out.
    public var adoptedKeys: Set<String> = []
    /// Albums this plan deleted, with what they held, so the deletion can be taken back.
    public var deletedAlbums: [CollectionID: DeletedAlbumRecord] = [:]
    /// Folders this plan deleted, without members: an album that comes back comes back into them (Z644).
    public var deletedFolders: [CollectionID: DeletedAlbumRecord] = [:]
    /// Step id → number of planned media that were no longer in the library.
    public var unavailable: [String: Int] = [:]
    /// Step id → those media, since one that several albums wait for is still one photo (Z826); missing in plans of older versions.
    public var gone: [String: [AssetID]] = [:]
    /// Existing albums and folders the plan touched, with the name and folder path they had
    /// when it ran, so the receipt keeps showing those names after a later rename (audit 2, 7.2).
    public var names: [CollectionID: RecordedName] = [:]
    /// Planned key → the id Photos gave the new album or folder, written down inside the change
    /// before Photos stored it (`noteRequested`, review P2-01), or of a request that then got no
    /// answer in time (`PhotosNotResponding`, with `maybeCreatedAt`): it may land later, and is
    /// never forgotten. If it
    /// is there when the plan goes on or is taken back, it is this plan's own (made, not
    /// adopted), never made a second time. While it may still land, no second one is made
    /// (`ChangeExecutor.lateCreateWait`); one that lands after the plan made the album anyway is
    /// still Albumist's: the album records keep it and undo deletes it (`mayStillLand`; second
    /// and third review of the PhotoKit limits, 1 and N2).
    public var maybeCreated: [String: CollectionID] = [:]
    /// When the request of `maybeCreated[key]` was given up (only for a request that got no
    /// answer: an id merely written down inside the change is not waited for).
    public var maybeCreatedAt: [String: Date] = [:]
    /// Earlier `maybeCreated` ids of a key whose later request got no answer either.
    public var earlierMaybeCreated: [CollectionID] = []
    /// Step id → photos of an add step that were already in someone else's album when a
    /// resumed plan reached it, while the journal may have been one entry behind Photos (review
    /// P2-07): Albumist may have put them there, or the user. Never claimed (undo leaves them),
    /// but named after an undo (`UndoRemainder`).
    public var unclear: [String: [AssetID]] = [:]

    public init() {}

    /// Notes an album or folder that is about to be deleted.
    mutating func goes(_ collection: CollectionSnapshot) {
        let gone = DeletedAlbumRecord(title: collection.title, parentID: collection.parentID, members: collection.assetIDs.sorted())
        if collection.kind == .folder { deletedFolders[collection.id] = gone } else { deletedAlbums[collection.id] = gone }
    }

    /// It is still there.
    mutating func stays(_ id: CollectionID) { (deletedAlbums[id], deletedFolders[id]) = (nil, nil) }

    /// The different planned media of `steps` that were no longer in the library: by their ids, as numbers only where an older version
    /// wrote no more down.
    public func unavailablePhotos(of steps: some Sequence<PlanStep>) -> Int {
        var ids = Set<AssetID>(), others = 0
        for step in steps {
            if let gone = gone[step.id] { ids.formUnion(gone) } else { others += unavailable[step.id] ?? 0 }
        }
        return ids.count + others
    }

    enum CodingKeys: String, CodingKey {
        case media, unverified, adoptedKeys, deletedAlbums, deletedFolders, unavailable, gone, names, maybeCreated, maybeCreatedAt, earlierMaybeCreated, unclear
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        media = try c.decodeIfPresent([String: [AssetID]].self, forKey: .media) ?? [:]
        unverified = try c.decodeIfPresent(Set<String>.self, forKey: .unverified) ?? []
        adoptedKeys = try c.decodeIfPresent(Set<String>.self, forKey: .adoptedKeys) ?? []
        deletedAlbums = try c.decodeIfPresent([CollectionID: DeletedAlbumRecord].self, forKey: .deletedAlbums) ?? [:]
        deletedFolders = try c.decodeIfPresent([CollectionID: DeletedAlbumRecord].self, forKey: .deletedFolders) ?? [:]
        unavailable = try c.decodeIfPresent([String: Int].self, forKey: .unavailable) ?? [:]
        gone = try c.decodeIfPresent([String: [AssetID]].self, forKey: .gone) ?? [:]
        names = try c.decodeIfPresent([CollectionID: RecordedName].self, forKey: .names) ?? [:]
        maybeCreated = try c.decodeIfPresent([String: CollectionID].self, forKey: .maybeCreated) ?? [:]
        maybeCreatedAt = try c.decodeIfPresent([String: Date].self, forKey: .maybeCreatedAt) ?? [:]
        earlierMaybeCreated = try c.decodeIfPresent([CollectionID].self, forKey: .earlierMaybeCreated) ?? []
        unclear = try c.decodeIfPresent([String: [AssetID]].self, forKey: .unclear) ?? [:]
    }

    /// Photos gave this id to the new album or folder of `key`, inside the change and before
    /// it stored it (`ChangePlanStoring.noteCreated`, review P2-01): if it is in the library,
    /// Albumist made it. Unlike `noteMaybeCreated` nothing waits for it: after an app that
    /// ended, Photos has stored the change or never will. An earlier id of the same key stays
    /// Albumist's (`earlierMaybeCreated`).
    public mutating func noteRequested(_ id: CollectionID, key: String) {
        guard maybeCreated[key] != id else { return }
        if let earlier = maybeCreated[key], !earlierMaybeCreated.contains(earlier) {
            earlierMaybeCreated.append(earlier)
        }
        maybeCreated[key] = id
        maybeCreatedAt[key] = nil
    }

    /// Takes the ids written down for new albums and folders in `stored` (the same plan as it is
    /// stored) that this copy lacks: an id written from inside a change that Photos ran only
    /// after the run stopped waiting reaches the stored plan, not the copy the app or a run
    /// holds (second review of P2-01, S1). Never drops anything: a key this copy lacks takes the
    /// stored id (and when it was given up); a different stored id for a key this copy knows
    /// stays Albumist's as an earlier one (`earlierMaybeCreated`, which is joined too). Returns
    /// whether anything was taken.
    @discardableResult
    public mutating func takeNotedIDs(from stored: ExecutionRecord) -> Bool {
        var changed = false
        // Only the entries that differ are sorted (a save of a large plan usually has none).
        let differing = stored.maybeCreated.filter { maybeCreated[$0.key] != $0.value }
        for (key, id) in differing.sorted(by: { $0.key < $1.key }) {
            if let mine = maybeCreated[key] {
                if mine != id, !earlierMaybeCreated.contains(id) {
                    earlierMaybeCreated.append(id)
                    changed = true
                }
            } else {
                maybeCreated[key] = id
                if let at = stored.maybeCreatedAt[key] { maybeCreatedAt[key] = at }
                changed = true
            }
        }
        guard !stored.earlierMaybeCreated.isEmpty else { return changed }
        let current = Set(maybeCreated.values)
        for id in stored.earlierMaybeCreated where !earlierMaybeCreated.contains(id) && !current.contains(id) {
            earlierMaybeCreated.append(id)
            changed = true
        }
        return changed
    }

    /// Until when the create of `key`, whose request got no answer (`maybeCreatedAt`), may
    /// still land if it is not in the library (`ChangeExecutor.lateCreateWait`); nil when it
    /// cannot any more: its request returned in this launch (`answered`), the wait is over, or
    /// it was only written down inside the change (an app that ended, not a request without
    /// an answer). A clock set back never makes it wait longer than the wait (round-3 review, L2).
    public func lateCreateWaitsUntil(_ key: String, answered: Bool, now: Date) -> Date? {
        guard maybeCreated[key] != nil, let since = maybeCreatedAt[key], !answered else { return nil }
        let until = since.addingTimeInterval(ChangeExecutor.lateCreateWait)
        if until.timeIntervalSince(now) > ChangeExecutor.lateCreateWait { return nil }
        return now < until ? until : nil
    }

    /// A request that got no answer gave Photos this id for a new album or folder.
    mutating func noteMaybeCreated(_ id: CollectionID, key: String, at date: Date) {
        if let earlier = maybeCreated[key], earlier != id, !earlierMaybeCreated.contains(earlier) {
            earlierMaybeCreated.append(earlier)
        }
        maybeCreated[key] = id
        maybeCreatedAt[key] = date
    }

    /// Albums and folders Albumist asked Photos for that may still land, or landed, next to
    /// the one the plan settled on for their key: Albumist's own, never the user's.
    public func mayStillLand(resolved: [String: CollectionID]) -> [CollectionID] {
        let latest = maybeCreated.sorted { $0.key < $1.key }.compactMap { key, id in resolved[key] == id ? nil : id }
        return earlierMaybeCreated.filter { !resolved.values.contains($0) } + latest
    }

    /// Notes the current name and path of every existing album or folder the plan refers to,
    /// once: a resumed run keeps the names from its first start.
    mutating func recordNames(of plan: ChangePlan, inventory: CollectionInventory) {
        func note(_ id: CollectionID) {
            guard names[id] == nil, let node = inventory[id] else { return }
            var path: [String] = []
            var parent = node.parentID
            while let p = parent, let folder = inventory[p], path.count < 32 {
                path.insert(folder.title, at: 0)
                parent = folder.parentID
            }
            names[id] = RecordedName(title: node.title, folderPath: path)
        }
        for step in plan.steps {
            switch step.operation {
            case .addAssets(.existing(let id), _), .removeAssets(let id, _), .renameCollection(let id, _, _), .deleteCollection(let id, _):
                note(id)
            case .createFolder(_, _, .existing(let id)), .createAlbum(_, _, .existing(let id)):
                note(id)
            default:
                break
            }
        }
    }

    /// Writes the intent of a step before its library call.
    mutating func begin(_ step: String, _ assets: [AssetID]) {
        media[step] = assets
        unverified.insert(step)
    }

    /// Replaces the intent with what really changed.
    mutating func settle(_ step: String, _ assets: [AssetID]) {
        media[step] = assets
        unverified.remove(step)
    }
}

public struct RecordedName: Hashable, Sendable, Codable {
    public var title: String
    /// Titles of the folders above it, outermost first.
    public var folderPath: [String]
}

public struct DeletedAlbumRecord: Hashable, Sendable, Codable {
    public var title: String
    public var parentID: CollectionID?
    public var members: [AssetID]
}

/// What the final preview shows (prompt §7, Schritt 8).
public struct PlanSummary: Hashable, Sendable {
    public var newFolders = 0
    public var newAlbums = 0
    public var extendedAlbums = 0
    public var renamedCollections = 0
    public var movedCollections = 0
    public var removedMemberships = 0
    public var deletedContainers = 0
    /// Number of different media affected.
    public var distinctAssets = 0
    /// Number of album assignments (one photo in three albums = 3).
    public var totalAssignments = 0
    /// Planned media that were no longer in the library (applied summaries only).
    public var unavailableAssets = 0
    /// Steps that did not complete (applied summaries only).
    public var failedSteps = 0
    /// Structural guarantees – there is no operation type that could change these.
    public let originalsDeleted = 0
    public let originalCopiesCreated = 0

    /// What really happened in an executed plan: only verified changes count. Plans from
    /// versions without an execution record fall back to their succeeded steps.
    public init(applied plan: ChangePlan) {
        let record = plan.record
        var distinct = Set<AssetID>()
        var extended = Set<CollectionID>()
        for step in plan.steps {
            let succeeded: Bool = if case .succeeded = step.state { true } else { false }
            if case .failed = step.state { failedSteps += 1 }
            switch step.operation {
            case .createFolder: if succeeded { newFolders += 1 }
            case .createAlbum: if succeeded { newAlbums += 1 }
            case .addAssets(let album, _):
                let added = plan.confirmedMedia(of: step)
                distinct.formUnion(added)
                totalAssignments += added.count
                if case .existing(let id) = album, !added.isEmpty { extended.insert(id) }
            case .renameCollection: if succeeded { renamedCollections += 1 }
            case .moveCollection: if succeeded { movedCollections += 1 }
            case .removeAssets:
                removedMemberships += plan.confirmedMedia(of: step).count
            case .deleteCollection: if succeeded { deletedContainers += 1 }
            }
        }
        unavailableAssets = record?.unavailablePhotos(of: plan.steps) ?? 0
        extendedAlbums = extended.count
        distinctAssets = distinct.count
    }

    public init(_ plan: ChangePlan) {
        var distinct = Set<AssetID>()
        var extended = Set<CollectionID>()
        var placed: [AlbumRef: Set<AssetID>] = [:]
        for step in plan.steps {
            switch step.operation {
            case .createFolder: newFolders += 1
            case .createAlbum: newAlbums += 1
            case .addAssets(let album, let assets):
                distinct.formUnion(assets)
                placed[album, default: []].formUnion(assets)
                if case .existing(let id) = album { extended.insert(id) }
            case .renameCollection: renamedCollections += 1
            case .moveCollection: movedCollections += 1
            case .removeAssets(_, let assets): removedMemberships += assets.count
            case .deleteCollection: deletedContainers += 1
            }
        }
        // A photo two suggestions bring into the same album lies in it once: „22 Zuordnungen“ stood for 16 photos in one album (Z826).
        totalAssignments = placed.values.reduce(0) { $0 + $1.count }
        extendedAlbums = extended.count
        distinctAssets = distinct.count
    }
}

/// New folders as "Neue Ordner" names them in the preview and on the receipt (draft A102,
/// 2.12.2026: „„Reisen“ und darin „Thailand““): a new folder whose parent is not new, with the
/// new folders below it.
public struct NewFolderGroup: Hashable, Sendable {
    public var title: String
    /// The new folders below `title`, at any depth, in plan order.
    public var inside: [String]

    public init(title: String, inside: [String] = []) {
        self.title = title
        self.inside = inside
    }
}

extension ChangePlan {
    /// The folders the plan creates, grouped under the topmost new one, in plan order (a folder's
    /// step always comes after its parent's). `made`: only the folders with these keys, the
    /// ones a receipt counts (nil: every folder of the plan, as the preview shows them).
    public func newFolderGroups(made: Set<String>? = nil) -> [NewFolderGroup] {
        var groups: [NewFolderGroup] = []
        var groupOf: [String: Int] = [:]
        for step in steps {
            guard case let .createFolder(key, title, parent) = step.operation, made?.contains(key) ?? true else { continue }
            if case .planned(let above) = parent, let index = groupOf[above] {
                groups[index].inside.append(title)
                groupOf[key] = index
            } else {
                groupOf[key] = groups.count
                groups.append(NewFolderGroup(title: title))
            }
        }
        return groups
    }
}

extension ChangePlan {
    /// Per album, the photos this plan wants there (`wanted`, resolved through `resolvedKeys`).
    /// Plans without `wanted` (older versions, undo, removal and retry plans): what their adds
    /// put in, as the record says (planned media of a step that succeeded, for plans without
    /// a record). `albums`: just these. `retries`: retries of it that stand: what one of them carried out counts as this plan's own,
    /// asked only where another change is taken back (`UndoPlanner.keptForOthers`).
    public func wantedMembers(in albums: Set<CollectionID>? = nil, retries: [ChangePlan] = []) -> [CollectionID: Set<AssetID>] {
        if let wanted { return wishedMembers(wanted, in: albums, retries: retries) }
        var result: [CollectionID: Set<AssetID>] = [:]
        for step in steps {
            guard case .addAssets(let ref, let assets) = step.operation, let album = resolved(ref), albums?.contains(album) ?? true else { continue }
            let added: [AssetID]
            if let media = record?.media[step.id] {
                added = media
            } else if case .succeeded = step.state {
                added = assets
            } else {
                added = []
            }
            if !added.isEmpty { result[album, default: []].formUnion(added) }
        }
        return result
    }

    /// The album a reference names: an existing one, or the one created for a planned key.
    private func resolved(_ ref: AlbumRef) -> CollectionID? {
        switch ref {
        case .existing(let id): id
        case .planned(let key): resolvedKeys[key]
        }
    }

    /// `wantedMembers` of a plan with `wanted`. Per suggestion and album: whether it had adds
    /// there, and whether one was carried out. A wish whose adds all failed or were skipped
    /// wants nothing (second review of P2-09: its plan finished because of another
    /// suggestion); one that needed no add (everything was there already) holds.
    private func wishedMembers(_ wanted: [AlbumWish], in albums: Set<CollectionID>?, retries: [ChangePlan]) -> [CollectionID: Set<AssetID>] {
        func key(_ source: AlbumistID?, _ album: CollectionID) -> String { "\(source?.rawValue ?? "")|\(album.rawValue)" }
        var hadAdds = Set<String>(), carriedOut = Set<String>()
        for step in steps {
            guard case .addAssets(let ref, _) = step.operation, let album = resolved(ref), albums?.contains(album) ?? true else { continue }
            hadAdds.insert(key(step.sourceID, album))
            let done: Bool = if case .succeeded = step.state { true } else { !(record?.media[step.id] ?? []).isEmpty }
            if done { carriedOut.insert(key(step.sourceID, album)) }
        }
        for retry in retries {
            for step in retry.steps where !retry.confirmedMedia(of: step).isEmpty {
                guard case .addAssets(let ref, _) = step.operation, let album = retry.resolved(ref) else { continue }
                carriedOut.insert(key(step.sourceID, album))
            }
        }
        var result: [CollectionID: Set<AssetID>] = [:]
        for wish in wanted {
            guard let album = resolved(wish.album), albums?.contains(album) ?? true else { continue }
            guard !hadAdds.contains(key(wish.sourceID, album)) || carriedOut.contains(key(wish.sourceID, album)) else { continue }
            result[album, default: []].formUnion(wish.assets)
        }
        return result
    }

    /// Whether `other` belongs to the same change as this plan: one is the retry of the other
    /// ("Erneut versuchen"), also over several retries (`retriedFrom`: plan → the plan it
    /// retries, of the journal). Such plans never keep photos for each other in an undo.
    public func isSameChange(as other: ChangePlan, retriedFrom: [AlbumistID: AlbumistID] = [:]) -> Bool {
        func root(_ plan: ChangePlan) -> AlbumistID {
            var id = plan.id, next = plan.retries, steps = 0
            while let n = next, steps < 100 { id = n; next = retriedFrom[n]; steps += 1 }
            return id
        }
        return root(self) == root(other)
    }
}
