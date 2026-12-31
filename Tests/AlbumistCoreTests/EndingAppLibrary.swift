import Foundation
import AlbumistCore
import AlbumistTestSupport

// A run that ends in the middle, and a Photos library to step into: for what is left when the app is ended or Photos lists too little.

/// The app is alive or was ended. After the end nothing is written any more, neither to Photos nor to the journal.
actor AppLife {
    struct Ended: Error {}
    private(set) var dead = false
    func end() { dead = true }
    func check() throws { if dead { throw Ended() } }
}

/// A photo library with places to step in.
struct SteppedLibrary: PhotoLibraryWriting {
    let inner: InMemoryPhotoLibrary
    var life = AppLife()
    var counter = Counter()
    var afterInventory: @Sendable (Int) async -> Void = { _ in }
    var beforeInventory: @Sendable (Int) async -> Void = { _ in }
    var listLacks: Set<CollectionID> = []
    var beforeDelete: @Sendable () async -> Void = {}
    var afterDelete: @Sendable () async -> Void = {}
    var beforeRemove: @Sendable () async -> Void = {}
    var afterRemove: @Sendable () async -> Void = {}
    var beforeAdd: @Sendable () async -> Void = {}
    /// The deletion goes through and is answered with an error; asked for an album on its own, Photos says nothing.
    var errorAfterDelete = false, isSilentAboutOne = false
    /// Only the first so many times.
    var silentTimes = 0, asked = Counter()
    /// As the iPhone does it: what is to be deleted is looked up in the same list, so nothing is sent for an album the list lacks.
    var deletesOnlyListed = false
    struct Trouble: Error {}
    actor Counter { var n = 0; func next() -> Int { n += 1; return n } }

    func canWrite() async -> Bool { await inner.canWrite() }
    func currentInventory() async throws -> CollectionInventory {
        try await life.check()
        let n = await counter.next()
        await beforeInventory(n)
        var list = try await inner.currentInventory()
        for id in listLacks { list.remove(id) }
        await afterInventory(n)
        return list
    }
    func availableAssets(_ ids: [AssetID]) async throws -> Set<AssetID> { try await inner.availableAssets(ids) }
    func collection(_ id: CollectionID) async throws -> CollectionSnapshot? {
        try await life.check()
        if isSilentAboutOne { throw Trouble() }
        if silentTimes > 0, await asked.next() <= silentTimes { throw Trouble() }
        return try await inner.collection(id)
    }
    func createFolder(title: String, parent: CollectionID?) async throws -> CollectionID {
        try await life.check(); return try await inner.createFolder(title: title, parent: parent)
    }
    func createAlbum(title: String, parent: CollectionID?) async throws -> CollectionID {
        try await life.check(); return try await inner.createAlbum(title: title, parent: parent)
    }
    func addAssets(_ assets: [AssetID], to album: CollectionID) async throws {
        await beforeAdd(); try await life.check(); try await inner.addAssets(assets, to: album)
    }
    func removeAssets(_ assets: [AssetID], from album: CollectionID) async throws {
        await beforeRemove(); try await life.check(); try await inner.removeAssets(assets, from: album); await afterRemove()
    }
    func renameCollection(_ id: CollectionID, to title: String) async throws { try await life.check(); try await inner.renameCollection(id, to: title) }
    func moveCollection(_ id: CollectionID, from oldParent: CollectionID?, to newParent: CollectionID?) async throws {
        try await life.check(); try await inner.moveCollection(id, from: oldParent, to: newParent)
    }
    func deleteCollection(_ id: CollectionID) async throws { try await life.check(); try await inner.deleteCollection(id) }
    func deleteCollections(_ ids: [CollectionID]) async throws { try await life.check(); try await inner.deleteCollections(ids) }
    func deleteCollections(_ ids: [CollectionID], onlyHolding allowed: [CollectionID: Set<AssetID>]) async throws {
        await beforeDelete(); try await life.check()
        let found = deletesOnlyListed ? ids.filter { !listLacks.contains($0) } : ids
        if !found.isEmpty { try await inner.deleteCollections(found, onlyHolding: allowed) }
        await afterDelete()
        if errorAfterDelete { throw Trouble() }
    }
}

/// A journal that stops with the app.
actor EndingStore: PlanJournal {
    private(set) var saved: [ChangePlan] = []
    let life: AppLife
    private let before: @Sendable (Int, ChangePlan) async throws -> Void
    private var count = 0
    init(_ life: AppLife, start: [ChangePlan] = [], before: @escaping @Sendable (Int, ChangePlan) async throws -> Void = { _, _ in }) {
        self.life = life
        self.before = before
        saved = start
    }
    func save(_ plan: ChangePlan) async throws {
        count += 1
        try await life.check()
        try await before(count, plan)
        try await life.check()
        saved.append(plan)
    }
    func save(_ plans: [ChangePlan]) async throws { for p in plans { try await save(p) } }
    func plan(_ id: AlbumistID) async throws -> ChangePlan? { saved.last { $0.id == id } }
}
