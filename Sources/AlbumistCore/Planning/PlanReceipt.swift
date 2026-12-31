import Foundation

/// The change receipt of an executed plan (I01): what Albumist really changed, album by album,
/// read from the execution journal, and what it cannot have changed. Planned changes that the
/// library never confirmed are counted apart, never as done.
public struct PlanReceipt: Hashable, Sendable {
    public struct Album: Hashable, Sendable, Identifiable {
        public enum Change: Hashable, Sendable {
            /// Created by this plan.
            case created
            /// Found after an interruption instead of being created verifiably (kept by undo).
            case adopted
            /// An album that existed before; photos were added.
            case extended
            /// Photos were taken out (merge or undo).
            case reduced
            /// The album container was removed (its photos stay in the library).
            case deleted
        }

        /// The album's name (`PlanCovers.key`): "planned:" and the key for a new album, the
        /// collection id for one that was there; its cover is found under it.
        public var id: String
        public var title: String
        /// Folder titles from the top, as at the time of the plan.
        public var folderPath: [String]
        public var change: Change
        /// Distinct photos really added.
        public var added: Int
        /// Album memberships really removed.
        public var removed: Int
        /// Planned photos that were no longer in the library.
        public var unavailable: Int
        /// A step for this album failed, or was skipped for another reason than to protect the
        /// user's photos (`kept`).
        public var failed: Bool
        /// A step for this album may or may not have happened (the library did not confirm it).
        public var unconfirmed: Bool
        public var coverAssetID: AssetID?
        /// The album or folder was to go and stays on purpose (Z208, `keptSteps`): it holds photos
        /// the user added meanwhile (only Albumist's photos left it), or such an album lies in it.
        public var kept = false
    }

    public var planID: AlbumistID
    public var isUndo: Bool
    public var startedAt: Date
    /// When the results were stored; nil for plans from versions without that time.
    public var finishedAt: Date?
    public var albums: [Album]
    /// Confirmed totals. Photos count once even when they went into several albums.
    public var photosAdded = 0
    public var assignmentsAdded = 0
    public var membershipsRemoved = 0
    public var albumsCreated = 0
    public var albumsExtended = 0
    /// Albums and folders removed (their photos stay in the library).
    public var containersDeleted = 0
    public var renamed = 0
    public var moved = 0
    public var unavailablePhotos = 0
    public var failedSteps = 0
    /// Steps the user chose to leave undone ("So lassen"); not counted as failed.
    public var leftSteps = 0
    /// Deletions skipped on purpose to protect the user's photos (Z204, Z208): an album that holds
    /// photos the user added while iOS asked about deleting it (only Albumist's photos left it),
    /// and the folders around it. Neither failed nor open: a retry would find the same, so none is
    /// offered (`StepState.canBeRetried`). Before, they counted as failed, and an undo that kept
    /// such an album said "Teilweise rückgängig gemacht" with nothing left to do.
    public var keptSteps = 0
    /// What those steps kept, in plan order: names as when the plan ran.
    public var keptCollections: [UndoRemainder.Collection] = []
    /// Distinct reasons of those steps (the app words them, `StepProblemText`).
    public var keptReasons: [String] = []
    /// There is no operation that deletes, edits or copies an original (`PlannedOperation`),
    /// so these are zero by construction, not by counting.
    public let originalsDeleted = 0
    public let originalsEdited = 0
    public let originalCopiesCreated = 0
    /// Titles of the folders the plan created.
    public var createdFolders: [String]
    /// The same folders, as "Neue Ordner" names them (`ChangePlan.newFolderGroups`).
    public var newFolders: [NewFolderGroup]
    /// Distinct reasons of failed or skipped steps, without those kept on purpose (`keptReasons`).
    public var problems: [String]
    /// Steps whose outcome the library did not confirm.
    public var unconfirmedSteps: Int

    /// Built from the journal (`ChangePlan.record`); plans from versions without a journal
    /// fall back to their succeeded steps. Steps that were not done add nothing. `ranks`: how
    /// well each photo suits an album's cover (`PreviewRank`; missing ones are photos).
    public init(plan: ChangePlan, inventory: CollectionInventory, ranks: [AssetID: PreviewRank] = [:]) {
        planID = plan.id
        isUndo = plan.reverts != nil
        startedAt = plan.confirmedAt ?? plan.createdAt
        finishedAt = plan.finalizedAt
        let record = plan.record
        unconfirmedSteps = record?.unverified.count ?? 0

        var folderTitles: [String: (title: String, parent: FolderRef)] = [:]
        var created: [String] = []
        var createdKeys = Set<String>()
        var albumKeys: [String: (title: String, parent: FolderRef)] = [:]
        var order: [String] = []
        var lines: [String: Album] = [:]
        var problems: [String] = []
        var kept: [UndoRemainder.Collection] = []
        var keptReasons: [String] = []
        var addedPhotos = Set<AssetID>()
        var extended = Set<CollectionID>()

        func existingPath(_ id: CollectionID?) -> [String] {
            // Names as they were when the plan ran; plans from older versions use today's.
            if let id, let recorded = record?.names[id] { return recorded.folderPath + [recorded.title] }
            var titles: [String] = []
            var current = id
            while let c = current, let node = inventory[c], titles.count < 32 {
                titles.insert(node.title, at: 0)
                current = node.parentID
            }
            return titles
        }
        func path(_ folder: FolderRef, depth: Int = 0) -> [String] {
            switch folder {
            case .topLevel: return []
            case .existing(let id): return existingPath(id)
            case .planned(let key):
                guard let f = folderTitles[key], depth < 32 else { return [] }
                return path(f.parent, depth: depth + 1) + [f.title]
            }
        }
        func line(_ id: String, title: @autoclosure () -> String, folder: @autoclosure () -> [String], change: Album.Change) -> Album {
            if let existing = lines[id] { return existing }
            order.append(id)
            return Album(id: id, title: title(), folderPath: folder(), change: change, added: 0, removed: 0,
                         unavailable: 0, failed: false, unconfirmed: false, coverAssetID: nil)
        }
        func existingTitle(_ id: CollectionID) -> String {
            record?.names[id]?.title ?? inventory[id]?.title ?? record?.deletedAlbums[id]?.title ?? ""
        }
        func existingFolder(_ id: CollectionID) -> [String] {
            record?.names[id]?.folderPath ?? existingPath(inventory[id]?.parentID)
        }

        for step in plan.steps {
            let succeeded: Bool = if case .succeeded = step.state { true } else { false }
            let failed: Bool
            let keptReason = step.keptOnPurposeReason
            switch step.state {
            case .skipped(StepState.leftByUserReason):
                failed = true
                leftSteps += 1
            case .skipped(let reason) where keptReason != nil:
                failed = false
                keptSteps += 1
                if !keptReasons.contains(reason) { keptReasons.append(reason) }
            case .failed(let reason), .skipped(let reason):
                failed = true
                failedSteps += 1
                if !reason.isEmpty && !problems.contains(reason) { problems.append(reason) }
            default:
                failed = false
            }
            let unconfirmed = record?.unverified.contains(step.id) ?? false
            // Only what the library confirmed counts as done.
            let done = succeeded && !unconfirmed

            switch step.operation {
            case let .createFolder(key, title, parent):
                folderTitles[key] = (title, parent)
                if done && !(record?.adoptedKeys.contains(key) ?? false) {
                    created.append(title)
                    createdKeys.insert(key)
                }

            case let .createAlbum(key, title, parent):
                albumKeys[key] = (title, parent)
                guard succeeded || failed || unconfirmed else { continue }
                let adopted = record?.adoptedKeys.contains(key) == true
                if done && !adopted { albumsCreated += 1 }
                var album = line(PlanCovers.key(of: .planned(key)), title: title, folder: path(parent), change: adopted ? .adopted : .created)
                album.failed = album.failed || failed
                album.unconfirmed = album.unconfirmed || unconfirmed
                lines[album.id] = album

            case let .addAssets(ref, _):
                let added = plan.confirmedMedia(of: step)
                let unavailable = record?.unavailable[step.id] ?? 0
                addedPhotos.formUnion(added)
                assignmentsAdded += added.count
                guard !added.isEmpty || failed || unconfirmed || unavailable > 0 else { continue }
                var album: Album
                switch ref {
                case .planned(let key):
                    let planned = albumKeys[key]
                    album = line(PlanCovers.key(of: .planned(key)), title: planned?.title ?? "", folder: planned.map { path($0.parent) } ?? [],
                                 change: record?.adoptedKeys.contains(key) == true ? .adopted : .created)
                case .existing(let id):
                    album = line(PlanCovers.key(of: .existing(id)), title: existingTitle(id), folder: existingFolder(id), change: .extended)
                    if !added.isEmpty { extended.insert(id) }
                }
                album.added += Set(added).count
                album.unavailable += unavailable
                // The first added photo that suits a cover: a document only until a photo comes,
                // never a sensitive document (`PreviewRank`).
                if let candidate = PreviewPicker.firstSuited(added, count: 1, ranks: ranks).first,
                   album.coverAssetID.map({ ranks[$0] ?? .photo > ranks[candidate] ?? .photo }) ?? true {
                    album.coverAssetID = candidate
                }
                album.failed = album.failed || failed
                album.unconfirmed = album.unconfirmed || unconfirmed
                lines[album.id] = album

            case let .removeAssets(id, _):
                let removed = plan.confirmedMedia(of: step)
                membershipsRemoved += removed.count
                guard !removed.isEmpty || failed || unconfirmed else { continue }
                var album = line(PlanCovers.key(of: .existing(id)), title: existingTitle(id), folder: existingFolder(id), change: .reduced)
                album.removed += removed.count
                album.failed = album.failed || failed
                album.unconfirmed = album.unconfirmed || unconfirmed
                lines[album.id] = album

            case let .deleteCollection(id, title):
                guard succeeded || failed || unconfirmed || keptReason != nil else { continue }
                var album = line(PlanCovers.key(of: .existing(id)), title: title, folder: [], change: .deleted)
                if done {
                    album.change = .deleted
                    containersDeleted += 1
                }
                // Kept for the user's photos: Albumist's own left it all the same, as `HistoryLine` counts them (Z826).
                if !succeeded, !unconfirmed, let taken = record?.media[step.id] {
                    membershipsRemoved += taken.count
                    album.removed += taken.count
                }
                if let keptReason {
                    // A folder by the album list; one the user deleted since by its reason.
                    let isFolder = inventory[id].map { $0.kind == .folder } ?? (keptReason == StepState.folderNotEmptyReason)
                    kept.append(UndoRemainder.Collection(id: id, title: title, folderPath: existingFolder(id), isFolder: isFolder))
                }
                album.failed = album.failed || failed
                album.unconfirmed = album.unconfirmed || unconfirmed
                album.kept = album.kept || keptReason != nil
                lines[album.id] = album

            case .renameCollection:
                if done { renamed += 1 }
            case .moveCollection:
                if done { moved += 1 }
            }
        }
        albums = order.compactMap { lines[$0] }
        unavailablePhotos = record?.unavailablePhotos(of: plan.steps) ?? 0
        photosAdded = addedPhotos.count
        albumsExtended = extended.count
        createdFolders = created
        newFolders = plan.newFolderGroups(made: createdKeys)
        self.problems = problems
        keptCollections = kept
        self.keptReasons = keptReasons
    }

    /// Nothing is open: every step was done and confirmed, except what was kept on purpose
    /// (`keptSteps`). Nothing is left to try again or to take back again.
    public var isSettled: Bool {
        failedSteps == 0 && leftSteps == 0 && unconfirmedSteps == 0 && unavailablePhotos == 0 && problems.isEmpty
    }

    /// Whether everything the plan set out to do was done and confirmed. Photos that were no
    /// longer in the library were not sorted in, so such a plan is not complete (audit 2, 7.1).
    /// Neither is one that kept an album on purpose (Z208): it is settled, and its receipt never
    /// says "vollständig".
    public var isComplete: Bool {
        isSettled && keptSteps == 0
    }
}

extension PlanReceipt {
    /// How a plan ended, which names its receipt (Z208).
    public enum Ending: Sendable, Equatable {
        /// Everything done and confirmed: "Vollständig …".
        case complete
        /// Done and confirmed except what was kept on purpose to protect the user's photos
        /// (`keptSteps`): nothing is open, and not everything is as planned either.
        case keptOnPurpose
        /// Something failed, was left undone, is unconfirmed or missed photos: "Teilweise …".
        case partly
    }

    public var ending: Ending {
        guard isSettled else { return .partly }
        return keptSteps > 0 ? .keptOnPurpose : .complete
    }

    /// The albums among `keptCollections`, without the folders around them: what the state counts.
    public var keptAlbums: Int {
        keptCollections.count { !$0.isFolder }
    }

    /// What the undos of a plan (`undos`, any order) kept on purpose, each album or folder once,
    /// in the order of the first undo that kept it.
    public static func kept(by undos: [PlanReceipt]) -> [UndoRemainder.Collection] {
        var seen = Set<CollectionID>()
        return undos.sorted { $0.startedAt < $1.startedAt }.flatMap(\.keptCollections).filter { seen.insert($0.id).inserted }
    }
}

extension PlanStep {
    /// The reason of a deletion skipped on purpose (`ChangeExecutor.deleteBatch`, Z204): an album
    /// that holds the user's own photos now (only Albumist's photos left it), or a folder around
    /// one. Nil for every other step, also for a deletion the user left undone ("So lassen"),
    /// which counts as left. The same steps as `InterruptedPlanUndo.keptSteps` of a finished undo.
    var keptOnPurposeReason: String? {
        guard case .deleteCollection = operation, case .skipped(let reason) = state,
              reason != StepState.leftByUserReason else { return nil }
        return reason
    }
}

extension PlanReceipt {
    /// What the plan did, which names its receipt: „Vollständig angelegt“, „Vollständig
    /// entfernt“, „Vollständig rückgängig gemacht“ (second review of P3-09: an undo takes photos
    /// out and deletes albums like a removal, and its receipt said „Vollständig angelegt“).
    public enum Kind: Sendable, Equatable {
        /// Created or extended albums („angelegt“).
        case created
        /// A removal from „Alben von Albumist“, or its retry („entfernt“).
        case removed
        /// Took back an earlier plan („rückgängig gemacht“).
        case undone

        public init(_ plan: ChangePlan) {
            if plan.reverts != nil {
                self = .undone
            } else if !plan.removalSources.isEmpty {
                self = .removed
            } else {
                self = .created
            }
        }
    }
}

extension PlanReceipt {
    /// Whether a change offers "Rückgängig machen": it went through (also with errors), it is
    /// not itself an undo, and it was not taken back yet (`undone`). The receipt's button and the
    /// history row's swipe and long press ask this one rule (usability review U-12).
    public static func offersUndo(_ plan: ChangePlan, undone: Bool) -> Bool {
        Kind(plan) != .undone && !undone && (plan.status == .completed || plan.status == .completedWithErrors)
    }
}
