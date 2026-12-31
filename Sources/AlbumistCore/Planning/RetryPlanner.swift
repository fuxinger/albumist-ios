import Foundation

extension StepState {
    /// Reason of the steps the user chose to leave undone ("So lassen" after an interruption).
    public static let leftByUserReason = "left by user"
    /// Albumist was closed during the step, and nothing of it is in Photos.
    public static let interruptedReason = "interrupted"
    /// After an interruption it was not clear whether photos were already added; nothing is
    /// added again without a new preview (audit 2, 1.1, 1.2).
    public static let unclearReason = "outcome unclear after interruption"
    /// A step left out because the user deleted the album for this suggestion meanwhile.
    public static let deletedByUserReason = "album deleted by the user meanwhile"
    /// A step left out because the user said meanwhile that this album does not fit the suggestion (Z825).
    public static let doesNotFitReason = "album does not fit, the user said meanwhile"
    /// The user answered "Don't Allow" when iOS asked whether Albumist may delete albums.
    public static let deletionDeclinedReason = "deletion declined in Photos"
    /// Photos took the deletion without an error, but the albums or folders were still there
    /// afterwards (seen on an iPhone right after creating a large album, 15.11.).
    public static let deletionNotAppliedReason = "deletion not applied by Photos"
    /// Photos took the deletion, but the album list afterwards could not show whether the
    /// album is gone (plugin review N6). What it held stays written down for an undo.
    public static let deletionUnverifiedReason = "deletion could not be verified"
    /// An undo was to bring back a deleted album, but the album is still there.
    public static let stillThereReason = "album is still there"
    /// The photos for a new album have left the library since the preview: no empty album and no empty folder is made (BEFUNDE Z644).
    public static let photosGoneReason = "photos no longer in the library"
    /// A folder of a deletion stays because something in it stays (`ChangeExecutor.foldersThatStay`):
    /// an album kept for the user's photos (the folder is skipped on purpose, Z204), or an album or
    /// folder that was not to go (the folder failed).
    public static let folderNotEmptyReason = "folder is not empty"

    /// A deletion that happened, or may have happened: an undo brings the album back if it
    /// is gone by then.
    var deletionMayHaveHappened: Bool {
        switch self {
        case .succeeded: true
        case .failed(let reason): reason == Self.deletionUnverifiedReason
        default: false
        }
    }

    /// Reasons of steps that were skipped only because an earlier step of the same plan
    /// failed; they can run once that step works.
    static let dependencyReasons: Set<String> = [
        "parent folder was not created", "target album was not created", "target folder was not created",
    ]

    /// Failed, skipped because an earlier step failed, or left undone by the user: a retry
    /// may run it again. A deliberate skip (an album kept because it holds the user's photos)
    /// is not retried.
    public var canBeRetried: Bool {
        switch self {
        case .failed: true
        case .skipped(let reason): reason == Self.leftByUserReason || Self.dependencyReasons.contains(reason)
        default: false
        }
    }
}

/// "Erneut versuchen" for a plan that did not finish everything (I16): a new plan with only
/// the steps that did not happen. What the first run created is referred to by its real id
/// now, what it could not create is created again, and a step that already succeeded never
/// runs twice. Albums the user deleted since then are respected: nothing is added to them.
public struct RetryPlanner: Sendable {
    public init() {}

    /// The change whose open steps "Fehlendes erneut versuchen" on `executed` runs: its last retry that finished and was not taken back,
    /// for it took over all that was open, and what it did not manage is open there. Made from the first change alone, a second tap on its
    /// receipt made a second album with the same photos (Z825); and an album the user deleted after the retry came back. A retry in the
    /// middle that was taken back changes nothing about the one after it: what that one made stands. (What the user took back with the one
    /// in the middle is offered with the suggestions again, not here.)
    /// - Parameter plans: Albumist's changes, oldest first. `undone`: the targets of completed undos.
    public static func standing(for executed: ChangePlan, plans: [ChangePlan], undone: Set<AlbumistID>) -> ChangePlan {
        var family: Set<AlbumistID> = [executed.id], last = executed, grew = true
        while grew {
            let more = plans.filter { plan in plan.retries.map(family.contains) == true && !family.contains(plan.id) }
            family.formUnion(more.map(\.id))
            grew = !more.isEmpty
        }
        for plan in plans where plan.id != executed.id && family.contains(plan.id) && !undone.contains(plan.id) {
            if plan.status == .completed || plan.status == .completedWithErrors { last = plan }
        }
        return last
    }

    /// The retry as the preview shows it: with what the user decided since they confirmed `executed`, and without the steps that leaves
    /// out, which counted among its albums, its photos and the free albums it needs (Z825). Nil: nothing is left to do.
    public static func offered(_ retry: ChangePlan, of executed: ChangePlan, respecting overrides: OverrideSet) -> ChangePlan? {
        var plan = retry.respecting(overrides, confirmed: executed.confirmedAt ?? executed.createdAt)
        plan.steps.removeAll { step in
            if case .addAssets(_, let assets) = step.operation, assets.isEmpty { return true }
            return step.state != .pending
        }
        // A new album all of whose photos the user ignored since, and a new folder nothing comes into any more, are not offered either.
        let filled = retry.steps.reduce(into: Set<String>()) { $0.formUnion($1.operation.fillsPlanned) }
        while true {
            let still = plan.steps.reduce(into: Set<String>()) { $0.formUnion($1.operation.fillsPlanned) }
            let count = plan.steps.count
            plan.steps.removeAll { step in step.operation.plannedKey.map { filled.contains($0) && !still.contains($0) } ?? false }
            if plan.steps.count == count { break }
        }
        // What the user changes in an album the retry leaves alone now does not stop it.
        let touched = plan.steps.reduce(into: Set<CollectionID>()) { $0.formUnion($1.operation.existingTargets) }
        plan.baseline = plan.baseline.filter { touched.contains($0.key) }
        return plan.steps.isEmpty ? nil : plan
    }

    /// - Parameter answered: ids of new albums whose create request returned in this launch
    ///   (`PhotoLibraryWriting.createAnswered`): such an album is there or never comes.
    /// - Parameter owned: per album, what is Albumist's in it by its records now: a photo the user took out and put back since is theirs,
    ///   so a removal tried again leaves it, and with it the album (Z825), as the ordinary undo does (`UndoPlanner`). Nil: not known.
    public func retryPlan(for executed: ChangePlan, current: CollectionInventory, answered: Set<CollectionID> = [],
                          owned: [CollectionID: Set<AssetID>]? = nil, id: AlbumistID = AlbumistID(), now: Date = Date()) -> ChangePlan? {
        guard executed.reverts == nil else { return nil }
        let retried = executed.steps.filter { $0.state.canBeRetried }
        guard !retried.isEmpty else { return nil }
        let made = { (key: String) in Self.made(key, executed, current) }

        // Planned keys that this retry creates again (their create step did not happen).
        var recreated = Set<String>()
        for step in retried {
            switch step.operation {
            case .createFolder(let key, _, _), .createAlbum(let key, _, _):
                // Created by the first run although its check failed, or landed after its
                // request got no answer: that one is used, no second album is made (audit 2,
                // 1.7; app-speed review).
                if made(key) != nil { continue }
                // It may still land: not made a second time now (nor what goes into it); the
                // app says from when it can be tried again (`waitsForLateCreate`).
                if Self.lateCreate(key, executed, answered: answered, now: now) != nil { continue }
                recreated.insert(key)
            default: break
            }
        }

        /// A planned key becomes the album the first run created, if it still exists; it
        /// stays planned if this retry creates it; otherwise (deleted by the user since) the
        /// step that needs it is dropped.
        enum Resolution<Ref> { case ref(Ref), drop }
        func folder(_ ref: FolderRef) -> Resolution<FolderRef> {
            guard case .planned(let key) = ref else { return .ref(ref) }
            if recreated.contains(key) { return .ref(ref) }
            if let id = made(key) { return .ref(.existing(id)) }
            return .drop
        }
        func album(_ ref: AlbumRef) -> Resolution<AlbumRef> {
            guard case .planned(let key) = ref else { return .ref(ref) }
            if recreated.contains(key) { return .ref(ref) }
            if let id = made(key) { return .ref(.existing(id)) }
            return .drop
        }

        var steps: [PlanStep] = []
        var touched = Set<CollectionID>(), going = Set<CollectionID>()
        func append(_ op: PlannedOperation, _ source: AlbumistID?) {
            steps.append(PlanStep(id: "\(id.rawValue)-\(steps.count)-\(StableHash.hex(String(describing: op)).prefix(12))",
                                  operation: op, sourceID: source))
        }
        for step in retried {
            switch step.operation {
            case let .createFolder(key, title, parent):
                guard recreated.contains(key), case .ref(let p) = folder(parent) else { continue }
                if case .existing(let pid) = p { touched.insert(pid) }
                append(.createFolder(key: key, title: title, parent: p), step.sourceID)
            case let .createAlbum(key, title, parent):
                guard recreated.contains(key), case .ref(let p) = folder(parent) else { continue }
                if case .existing(let pid) = p { touched.insert(pid) }
                append(.createAlbum(key: key, title: title, parent: p), step.sourceID)
            case let .addAssets(ref, assets):
                guard case .ref(let a) = album(ref) else { continue }
                // Photos the first run already added (and the user kept) are not added again.
                var wanted = assets
                if case .existing(let albumID) = a {
                    // Gone since: made by the first run and deleted, or taken back with the retry in the middle.
                    guard let members = current[albumID]?.assetIDs else { continue }
                    wanted = assets.filter { !members.contains($0) }
                }
                guard !wanted.isEmpty else { continue }
                if case .existing(let albumID) = a { touched.insert(albumID) }
                append(.addAssets(album: a, assets: wanted), step.sourceID)
            case let .renameCollection(cid, from, to):
                guard current[cid] != nil else { continue }
                touched.insert(cid)
                append(.renameCollection(cid, from: from, to: to), step.sourceID)
            case let .moveCollection(cid, from, to):
                guard current[cid] != nil, case .ref(let target) = folder(to) else { continue }
                touched.insert(cid)
                append(.moveCollection(cid, from: from, to: target), step.sourceID)
            case let .removeAssets(cid, assets):
                guard let members = current[cid]?.assetIDs else { continue }
                let still = assets.filter { members.contains($0) && owned?[cid, default: []].contains($0) ?? true }
                guard !still.isEmpty else { continue }
                touched.insert(cid)
                append(.removeAssets(album: cid, assets: still), step.sourceID)
            case let .deleteCollection(cid, title):
                guard let collection = current[cid] else { continue }
                if collection.kind == .folder {
                    // One that keeps something stays as well.
                    let stays = owned != nil && current.collections.values.contains { $0.parentID == cid && !going.contains($0.id) }
                    if stays { continue }
                } else if let owned {
                    let may = owned[cid, default: []].intersection(executed.deleteGuards?[cid] ?? collection.assetIDs)
                    let ours = collection.assetIDs.intersection(may)
                    if ours != collection.assetIDs {
                        guard !ours.isEmpty else { continue }
                        touched.insert(cid)
                        append(.removeAssets(album: cid, assets: ours.sorted()), step.sourceID)
                        continue
                    }
                }
                going.insert(cid)
                append(.deleteCollection(cid, title: title), step.sourceID)
            }
        }
        guard !steps.isEmpty else { return nil }

        var baseline: [CollectionID: String] = [:]
        for cid in touched { if let c = current[cid] { baseline[cid] = c.fingerprint } }
        var plan = ChangePlan(
            id: id,
            createdAt: now,
            confirmedAt: nil,
            status: .draft,
            baseline: baseline,
            baselineCollectionIDs: Set(current.collections.keys),
            steps: steps,
            conflicts: [],
            notes: [],
            resolvedKeys: [:]
        )
        plan.retries = executed.id
        // Albums the first run made or verifiably extended were counted against the free
        // albums with it; filling them up now uses no further one (plugin review N4: an
        // existing album the first run had partly filled was counted a second time). An album
        // that landed after its request got no answer is not among them: the first run counted
        // it nowhere (only what Photos confirmed counts), so the retry that fills it counts it,
        // once (KAUF-05, audit 9.12.2026: "So lassen", the album lands, "Fehlendes erneut
        // versuchen" counted it in no plan).
        // Nor are those the first run left empty (Z643): they count once filled.
        plan.albumsFromRetriedPlan = Set(executed.resolvedKeys.values).subtracting(executed.leftEmpty).union(executed.extendedAlbums)
        if let guards = executed.deleteGuards {
            let deleting = Set(steps.compactMap { if case .deleteCollection(let cid, _) = $0.operation { return cid }; return nil })
            plan.deleteGuards = guards.filter { deleting.contains($0.key) }
            if let owned { plan.deleteGuards = plan.deleteGuards?.reduce(into: [:]) { $0[$1.key] = $1.value.intersection(owned[$1.key, default: []]) } }
        }
        return plan
    }

    /// Until when "Fehlendes erneut versuchen" has to wait: a new album or folder the plan asked
    /// for whose request got no answer is not in Photos and may still land
    /// (`ChangeExecutor.lateCreateWait`). Nil when nothing has to wait.
    public func waitsForLateCreate(_ executed: ChangePlan, current: CollectionInventory, answered: Set<CollectionID> = [],
                                   now: Date = Date()) -> Date? {
        guard executed.reverts == nil else { return nil }
        return executed.steps.filter { $0.state.canBeRetried }.compactMap { step -> Date? in
            guard let key = step.operation.plannedKey, Self.made(key, executed, current) == nil else { return nil }
            return Self.lateCreate(key, executed, answered: answered, now: now)
        }.max()
    }

    /// The album or folder the first run made for `key`, if it is still there: the id Photos
    /// returned, or the one written down inside the change or of a request that got no answer
    /// (it landed: Albumist's own).
    static func made(_ key: String, _ executed: ChangePlan, _ current: CollectionInventory) -> CollectionID? {
        if let id = executed.resolvedKeys[key], current[id] != nil { return id }
        if let id = executed.record?.maybeCreated[key], current[id] != nil { return id }
        return nil
    }

    static func lateCreate(_ key: String, _ executed: ChangePlan, answered: Set<CollectionID>, now: Date) -> Date? {
        guard let record = executed.record, let maybe = record.maybeCreated[key] else { return nil }
        return record.lateCreateWaitsUntil(key, answered: answered.contains(maybe), now: now)
    }
}

extension PlannedOperation {
    /// The planned album or folder this step puts something into.
    var fillsPlanned: Set<String> {
        switch self {
        case .addAssets(.planned(let key), _), .createAlbum(_, _, .planned(let key)), .createFolder(_, _, .planned(let key)),
             .moveCollection(_, _, .planned(let key)): [key]
        default: []
        }
    }

    /// The albums and folders in Photos this step changes or makes something in.
    var existingTargets: Set<CollectionID> {
        switch self {
        case .addAssets(.existing(let id), _), .createAlbum(_, _, .existing(let id)), .createFolder(_, _, .existing(let id)),
             .renameCollection(let id, _, _), .moveCollection(let id, _, _), .removeAssets(let id, _), .deleteCollection(let id, _): [id]
        default: []
        }
    }
}
