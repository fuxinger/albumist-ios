import Foundation
import AlbumistCore
@testable import AlbumistEngine
import AlbumistStore
import AlbumistTestSupport

/// An iPhone with Photos, Albumist's database and the memory that outlives the app (A173): what the app does with them, step
/// by step as `AppModel` does it. The reference cases (`ReinstallReferenceTests`) are written against it.
actor ReinstallWorld {
    struct NewAlbum: Sendable {
        var title: String
        var folders: [String]
        var photos: [Int]
        init(_ title: String, in folders: [String] = [], _ photos: [Int]) {
            self.title = title
            self.folders = folders
            self.photos = photos
        }
    }

    struct Row: Hashable, Sendable {
        let change: AlbumistID
        let albums: [String]
        let photos: Int
    }

    struct Missing: Error { var what: String }

    let library: InMemoryPhotoLibrary
    let photosApp: HidingLibrary
    let memory = InMemoryAlbumMemory()
    private(set) var store: AlbumistStore
    private(set) var keeper: AlbumMemoryKeeper
    /// Whether the app opened as it does with access to all photos; nothing is made or taken back without.
    private var access = LibraryAccess.full
    private var suggestions = 0
    /// How far the clock of the iPhone was put off: the user may set it back between two changes.
    private var clock: TimeInterval = 0
    private var now: Date { Date(timeIntervalSinceNow: clock) }

    init(photos: Int = 400) async throws {
        library = InMemoryPhotoLibrary(assets: Set((0..<photos).map(Self.photo)))
        photosApp = HidingLibrary(inner: library)
        store = try AlbumistStore(url: nil)
        keeper = AlbumMemoryKeeper(store: store, library: photosApp, memory: memory, pause: .zero)
        try await open()
    }

    static func photo(_ number: Int) -> AssetID { AssetID("photo-\(number)") }
    static func number(_ photo: AssetID) -> Int { Int(photo.rawValue.dropFirst("photo-".count)) ?? -1 }

    // MARK: In Albumist

    func make(_ albums: [NewAlbum]) async throws -> AlbumistID {
        try await run(try await plan(albums), on: photosApp)
    }

    func add(_ photos: [Int], to path: String) async throws -> AlbumistID {
        try await run(try await extending(path, photos), on: photosApp)
    }

    private func extending(_ path: String, _ photos: [Int]) async throws -> ChangePlan {
        let album = try await find(path)
        suggestions += 1
        let item = ConfirmedProposal(proposal: AlbumProposal(id: AlbumistID("suggestion-\(suggestions)"), kind: .trip, title: "Suggestion",
                                                             folderPath: [], assetIDs: Set(photos.map(Self.photo))),
                                     decision: .extendExisting(album))
        let inventory = try await checkAlbums().inventory
        return OrganizationPlanner(rootFolderTitle: "").makePlan(from: [item], inventory: inventory, now: now)
    }

    /// The app dies during the change, after `afterWrites` writes to Photos, at the next one (`HidingLibrary.Death`); with fewer
    /// writes than that, right after the last one, before the results are stored.
    func makeInterrupted(_ albums: [NewAlbum], afterWrites: Int, at death: HidingLibrary.Death = .before) async throws -> AlbumistID {
        try await cutOff(try await plan(albums), afterWrites: afterWrites, at: death)
    }

    /// The same while photos are added to an album that is there.
    func addInterrupted(_ photos: [Int], to path: String, afterWrites: Int, at death: HidingLibrary.Death = .before) async throws -> AlbumistID {
        try await cutOff(try await extending(path, photos), afterWrites: afterWrites, at: death)
    }

    /// The same during "Rückgängig" of `change`; nothing when that is not offered.
    func undoInterrupted(_ change: AlbumistID, afterWrites: Int, at death: HidingLibrary.Death = .before) async throws {
        guard let plan = try await undoPlan(change) else { return }
        _ = try await cutOff(plan, afterWrites: afterWrites, at: death)
    }

    private func cutOff(_ plan: ChangePlan, afterWrites: Int, at death: HidingLibrary.Death) async throws -> AlbumistID {
        let plan = confirmed(plan)
        try await store.setValue([plan.id], forKey: AlbumistStore.pendingFinalizationKey)
        await photosApp.die(afterWrites: afterWrites, at: death)
        let executor = ChangeExecutor(library: photosApp, store: RememberingPlanStore(store: store, keeper: keeper))
        let app = photosApp
        // The dead run stays where it is and never hears anything again.
        Task {
            _ = try? await executor.execute(plan)
            await app.end()
        }
        await photosApp.waitForTheEnd()
        return plan.id
    }

    /// "So lassen" for the change that was cut off, if there is one (`AppModel.keepInterruptedPlanAsIs`).
    func keepInterrupted() async throws {
        guard let interrupted = try await store.openInterruptedPlan() else { return }
        let executor = ChangeExecutor(library: photosApp, store: store)
        let settled = try await executor.reconcileInterrupted(interrupted, keeping: true)
        var kept = settled.keptAsIs(current: try await photosApp.currentInventory())
        if kept.reverts == nil { kept = await executor.removingLeftEmpty(of: kept) }
        try await store.save(kept)
        if kept.status != .cancelled { try await finalize(kept) }
        await keeper.sync()
    }

    /// `AppModel.undo`.
    func undo(_ change: AlbumistID) async throws {
        guard let plan = try await undoPlan(change) else { throw Missing(what: "change") }
        _ = try await run(plan, on: photosApp)
    }

    func undoIfOffered(_ change: AlbumistID) async throws { if try await undoPlan(change) != nil { try await undo(change) } }

    /// What "Rückgängig" of a change in the history would do now; nil when it is not there or was taken back.
    func undoPlan(_ change: AlbumistID) async throws -> ChangePlan? {
        guard let executed = try await store.plan(change), executed.status == .completed || executed.status == .completedWithErrors,
              try await !store.undoneTargets().contains(change) else { return nil }
        let checked = try await checkAlbums()
        return UndoPlanner().undoPlan(for: executed, albums: checked.managedAlbums, current: checked.inventory,
                                      foldersByAlbumist: try await store.collectionsMadeByAlbumist(),
                                      keptForOthers: try await store.keptForOthers(undoing: executed),
                                      earlierUndos: try await store.reverts(of: change), now: now)
    }

    /// "Album entfernen" (`AppModel.removalPlan`); nil when Albumist keeps no record of the album or has nothing in it.
    @discardableResult func remove(_ path: String) async throws -> AlbumistID? {
        guard let plan = try await removal(of: path) else { return nil }
        return try await run(plan, on: photosApp)
    }

    /// "Album entfernen", and the app dies right after Photos took the photos out, before the results are stored; nothing when
    /// it has nothing to do there.
    func removeInterrupted(_ path: String) async throws {
        guard let plan = try await removal(of: path) else { return }
        _ = try await cutOff(plan, afterWrites: 1, at: .before)
    }

    private func removal(of path: String) async throws -> ChangePlan? {
        let album = try await find(path)
        let checked = try await checkAlbums()
        guard let record = checked.managedAlbums.first(where: { $0.albumID == album }) else { return nil }
        let folders = try await store.folders(around: album)
        let plan = ManagedAlbumTracker().removalPlan(for: record, current: checked.inventory, foldersByAlbumist: folders.byAlbumist,
                                                     madeIn: folders.madeIn, now: now)
        return plan.steps.isEmpty ? nil : plan
    }

    /// `AppModel.reconcileManagedAlbums`: what the user changed in Photos is in the memory from then on, too.
    private func checkAlbums() async throws -> ManagedAlbumCheck.Outcome {
        let checked = try await ManagedAlbumCheck(store: store, library: photosApp, pause: .zero).run(access: access)
        if checked.foundChanges { await keeper.sync() }
        return checked
    }

    private func plan(_ albums: [NewAlbum]) async throws -> ChangePlan {
        let items = albums.map { album in
            suggestions += 1
            return ConfirmedProposal(proposal: AlbumProposal(id: AlbumistID("suggestion-\(suggestions)"), kind: .trip, title: album.title,
                                                             folderPath: album.folders, assetIDs: Set(album.photos.map(Self.photo))),
                                     decision: .createNew(title: nil, folderPath: nil))
        }
        let inventory = try await checkAlbums().inventory
        return OrganizationPlanner(rootFolderTitle: "").makePlan(from: items, inventory: inventory, now: now)
    }

    private func confirmed(_ plan: ChangePlan) -> ChangePlan {
        var plan = plan
        plan.confirmedAt = now
        plan.status = .confirmed
        return plan
    }

    /// `AppModel.run` and `finalize`.
    private func run(_ plan: ChangePlan, on library: any PhotoLibraryWriting) async throws -> AlbumistID {
        let executor = ChangeExecutor(library: library, store: RememberingPlanStore(store: store, keeper: keeper))
        let plan = confirmed(plan)
        try await store.setValue([plan.id], forKey: AlbumistStore.pendingFinalizationKey)
        let done = try await executor.execute(plan)
        try await finalize(done)
        await keeper.sync()
        return done.id
    }

    private func finalize(_ plan: ChangePlan) async throws {
        var done = plan
        done.finalizedAt = now
        let states = ManagedAlbumTracker().record(done, into: try await store.managedAlbums(), inventory: try await photosApp.currentInventory())
        try await store.finalize(done, managedAlbums: states, values: [AlbumistStore.pendingFinalizationKey: [AlbumistID]()])
    }

    // MARK: The app

    func deleteApp() async throws {
        store = try AlbumistStore(url: nil)
        keeper = AlbumMemoryKeeper(store: store, library: photosApp, memory: memory, pause: .zero)
    }

    func installAgain(access: LibraryAccess = .full) async throws { try await open(access: access) }

    /// `AppModel.load`: what is remembered first, then the album check, then the memory is brought up to date.
    func open(access: LibraryAccess = .full) async throws {
        self.access = access
        let visible = access.canRead ? try await photosApp.currentInventory() : nil
        if await keeper.mayRecall(visible: visible) { await keeper.recall(access: access) }
        for plan in try await store.plansAwaitingFinalization() { try await finalize(plan) }
        if access.canRead { _ = try await checkAlbums() }
        await keeper.sync()
    }

    func setClock(off seconds: TimeInterval) { clock = seconds }

    // MARK: In Photos

    func userMakes(_ title: String, in folders: [String] = [], _ photos: [Int]) async throws {
        var parent: CollectionID?
        for depth in folders.indices {
            let path = Array(folders[...depth])
            if let there = try await library.currentInventory().folder(atPath: path)?.id {
                parent = there
            } else {
                parent = try await library.createFolder(title: folders[depth], parent: parent)
            }
        }
        let album = try await library.createAlbum(title: title, parent: parent)
        try await library.addAssets(photos.map(Self.photo), to: album)
    }

    func userAdds(_ photos: [Int], to path: String) async throws {
        try await library.addAssets(photos.map(Self.photo), to: try await find(path))
    }

    func userTakesOut(_ photos: [Int], of path: String) async throws {
        try await library.removeAssets(photos.map(Self.photo), from: try await find(path))
    }

    func userRenames(_ path: String, to title: String) async throws {
        try await library.renameCollection(try await find(path), to: title)
    }

    func userMoves(_ path: String, to folder: String?) async throws {
        let id = try await find(path)
        let target: CollectionID? = if let folder { try await find(folder) } else { nil }
        try await library.moveCollection(id, from: try await library.currentInventory()[id]?.parentID, to: target)
    }

    func userDeletes(_ path: String) async throws {
        try await library.deleteCollection(try await find(path))
    }

    func userDeletesPhotos(_ photos: [Int]) async throws {
        await library.userDeletesAssets(Set(photos.map(Self.photo)))
    }

}

extension ReinstallWorld {
    /// From "Zuletzt gelöscht", also into the album they were in.
    func userBringsBack(_ photos: [Int], to path: String? = nil) async throws {
        await library.userBringsBack(Set(photos.map(Self.photo)))
        if let path { try await userAdds(photos, to: path) }
    }

    func photosHides(_ path: String, _ hidden: Bool) async throws {
        await photosApp.hide(try await find(path), hidden)
    }

    /// An album or folder by its path, hidden or not.
    func find(_ path: String) async throws -> CollectionID {
        let inventory = try await library.currentInventory()
        guard let id = inventory.collections.keys.sorted().first(where: { Self.path($0, inventory) == path }) else { throw Missing(what: path) }
        return id
    }

    /// Photos by hand into an album, if it is still there.
    func userPutsBack(_ photos: [Int], to path: String) async throws {
        if try await albums()[path] != nil { try await userAdds(photos, to: path) }
    }

    // MARK: What is there

    private static func path(_ id: CollectionID, _ inventory: CollectionInventory) -> String {
        (inventory.path(of: id) + [inventory[id]?.title ?? "?"]).joined(separator: "/")
    }

    func albums() async throws -> [String: Set<Int>] {
        let inventory = try await photosApp.currentInventory()
        return Dictionary(inventory.albums.map { (Self.path($0.id, inventory), Set($0.assetIDs.map(Self.number))) }, uniquingKeysWith: { $0.union($1) })
    }

    func folders() async throws -> Set<String> {
        let inventory = try await photosApp.currentInventory()
        return Set(inventory.folders.map { Self.path($0.id, inventory) })
    }

    /// "Verlauf und Rückgängig", without what was taken back: albums under the names the history says (`PlanReceipt`).
    func history() async throws -> [Row] {
        let inventory = try await photosApp.currentInventory()
        let undone = try await store.undoneTargets()
        return try await store.planHistory(limit: 1000).filter { $0.reverts == nil && !undone.contains($0.id) }.map { plan in
            var names = Set<CollectionID>(), photos = Set<AssetID>()
            for step in plan.steps {
                switch step.operation {
                case .createAlbum(let key, _, _):
                    if let id = plan.resolvedKeys[key] { names.insert(id) }
                case .addAssets(let ref, _):
                    let id: CollectionID? = switch ref {
                    case .existing(let id): id
                    case .planned(let key): plan.resolvedKeys[key]
                    }
                    guard let id, let album = inventory[id] else { continue }
                    let there = album.assetIDs.intersection(plan.confirmedMedia(of: step))
                    if !there.isEmpty { names.insert(id) }
                    photos.formUnion(there)
                default:
                    continue
                }
            }
            let shown = names.filter { inventory[$0] != nil }.map(\.rawValue)
            let titles = PlanReceipt(plan: plan, inventory: inventory).albums.filter { line in
                shown.contains(plan.resolvedKeys[String(line.id.dropFirst("planned:".count))]?.rawValue ?? line.id)
            }.map(\.title)
            return Row(change: plan.id, albums: titles.sorted(), photos: photos.count)
        }
    }

    func ownAlbums() async throws -> Set<String> {
        let inventory = try await photosApp.currentInventory()
        return Set(try await store.managedAlbums().filter { $0.createdByAlbumist && inventory[$0.albumID] != nil }.map { Self.path($0.albumID, inventory) })
    }
}
