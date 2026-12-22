import Foundation

/// The photos "Album entfernen" took out of albums, unless that was taken back: they no longer belong to the changes that stood
/// for the album until then, also when a later change puts them in again. One rule for "Rückgängig" (second review of P2-09,
/// `UndoPlanner.keptForOthers`) and for the memory outside the app (A173, `AlbumMemory`), so both always say the same.
struct AlbumRemovals {
    private struct Removal {
        var at: Date
        var photos: Set<AssetID>
        /// The changes that stood for the album then (`ChangePlan.letGo`); nil when the change wrote none down.
        var before: Set<AlbumistID>?

        /// Known by name wherever it was written down: the clock of the iPhone may have been set back in between.
        func cameAfter(_ plan: ChangePlan) -> Bool { before?.contains(plan.id) ?? (at > plan.createdAt) }
    }

    private var removals: [CollectionID: [Removal]] = [:]

    init(in plans: [ChangePlan], undone: Set<AlbumistID>) {
        // An undo that Photos answered with an error may have put photos back all the same.
        var putBack: [AlbumistID: [CollectionID: Set<AssetID>]] = [:]
        for plan in plans {
            guard let removal = plan.reverts else { continue }
            for step in plan.steps {
                guard case .addAssets = step.operation, let album = Touched.collection(of: step, in: plan) else { continue }
                putBack[removal, default: [:]][album, default: []].formUnion(plan.confirmedMedia(of: step))
            }
        }
        for plan in plans where plan.reverts == nil && !undone.contains(plan.id) {
            for step in plan.steps {
                guard case .removeAssets(let album, _) = step.operation else { continue }
                let photos = Set(plan.confirmedMedia(of: step)).subtracting(putBack[plan.id]?[album] ?? [])
                guard !photos.isEmpty else { continue }
                removals[album, default: []].append(Removal(at: plan.createdAt, photos: photos, before: plan.letGo?[album]))
            }
        }
    }

    /// Of the photos `plan` put into `album` or wants there, those that are still its own.
    func still(_ photos: Set<AssetID>, of plan: ChangePlan, in album: CollectionID) -> Set<AssetID> {
        (removals[album] ?? []).filter { $0.cameAfter(plan) }.reduce(photos) { $0.subtracting($1.photos) }
    }
}
