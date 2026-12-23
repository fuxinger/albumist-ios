import Foundation
import AlbumistCore
@testable import AlbumistEngine
import AlbumistStore
import AlbumistTestSupport

/// Photos as Albumist sees it, with albums that are missing from every answer for a while, and an app that can die during a
/// change.
actor HidingLibrary: PhotoLibraryWriting {
    /// Where the app dies at a write: before Photos does anything; for a new album or folder, once its id was heard but before
    /// Photos stored it; once Photos did it, before the app hears so.
    enum Death: CaseIterable { case before, noted, applied }

    let inner: InMemoryPhotoLibrary
    private var hidden = Set<CollectionID>(), unlisted = Set<CollectionID>()
    private var meanwhile: (@Sendable () async -> Void)?
    private var dies: (after: Int, at: Death)?
    private var isOver = false
    private var dead: [UnsafeContinuation<Void, Never>] = []

    init(inner: InMemoryPhotoLibrary) { self.inner = inner }

    func hide(_ id: CollectionID, _ isHidden: Bool) { if isHidden { hidden.insert(id) } else { hidden.remove(id) } }
    /// Only the album list lacks it; asked for on its own, it is there (W3).
    func hideInTheList(_ id: CollectionID, _ isHidden: Bool) { if isHidden { unlisted.insert(id) } else { unlisted.remove(id) } }
    /// Runs once, while the album list is read the next time.
    func atTheNextList(_ work: @escaping @Sendable () async -> Void) { meanwhile = work }

    func die(afterWrites: Int, at death: Death) {
        dies = (afterWrites, death)
        isOver = false
    }
    func end() {
        dies = nil
        isOver = true
    }
    func waitForTheEnd() async {
        while !isOver { try? await Task.sleep(for: .microseconds(200)) }
    }

    /// Nothing goes on after this: whoever asked waits for good, like an app that is gone.
    private func neverReturn() async {
        end()
        await withUnsafeContinuation { dead.append($0) }
    }

    private func write<T: Sendable>(_ work: () async throws -> T, noted: (() async -> Void)? = nil) async throws -> T {
        guard let dies, dies.after == 0 else {
            if let dies { self.dies = (dies.after - 1, dies.at) }
            return try await work()
        }
        if dies.at == .applied { _ = try await work() } else if dies.at == .noted { await noted?() }
        await neverReturn()
        throw CancellationError()
    }

    func canWrite() async -> Bool { await inner.canWrite() }
    func currentInventory() async throws -> CollectionInventory {
        var inventory = try await inner.currentInventory()
        if let work = meanwhile {
            meanwhile = nil
            await work()
        }
        for id in hidden.union(unlisted) { inventory.remove(id) }
        return inventory
    }
    func collection(_ id: CollectionID) async throws -> CollectionSnapshot? { hidden.contains(id) ? nil : try await inner.collection(id) }
    func availableAssets(_ ids: [AssetID]) async throws -> Set<AssetID> { try await inner.availableAssets(ids) }
    func createFolder(title: String, parent: CollectionID?) async throws -> CollectionID {
        try await createFolder(title: title, parent: parent) { _ in }
    }
    func createAlbum(title: String, parent: CollectionID?) async throws -> CollectionID {
        try await createAlbum(title: title, parent: parent) { _ in }
    }
    func createFolder(title: String, parent: CollectionID?, noted: @escaping @Sendable (CollectionID) async -> Void) async throws -> CollectionID {
        try await write({ try await inner.createFolder(title: title, parent: parent, noted: noted) }, noted: { await noted("folder-never-made") })
    }
    func createAlbum(title: String, parent: CollectionID?, noted: @escaping @Sendable (CollectionID) async -> Void) async throws -> CollectionID {
        try await write({ try await inner.createAlbum(title: title, parent: parent, noted: noted) }, noted: { await noted("album-never-made") })
    }
    func addAssets(_ assets: [AssetID], to album: CollectionID) async throws { try await write({ try await inner.addAssets(assets, to: album) }) }
    func removeAssets(_ assets: [AssetID], from album: CollectionID) async throws {
        try await write({ try await inner.removeAssets(assets, from: album) })
    }
    func renameCollection(_ id: CollectionID, to title: String) async throws { try await inner.renameCollection(id, to: title) }
    func moveCollection(_ id: CollectionID, from old: CollectionID?, to new: CollectionID?) async throws {
        try await inner.moveCollection(id, from: old, to: new)
    }
    func deleteCollection(_ id: CollectionID) async throws { try await write({ try await inner.deleteCollection(id) }) }
    func deleteCollections(_ ids: [CollectionID]) async throws { try await write({ try await inner.deleteCollections(ids) }) }
    func deleteCollections(_ ids: [CollectionID], onlyHolding allowed: [CollectionID: Set<AssetID>]) async throws {
        try await write({ try await inner.deleteCollections(ids, onlyHolding: allowed) })
    }
}
