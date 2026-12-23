import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistStore
import AlbumistTestSupport

/// Audit PRIV-15 (A114): the safety copy comes back into a rebuilt database while Photos does not show all albums yet. Before,
/// one incomplete list made it "another library": the copy was renewed without album records and history, and they were gone for
/// good. Now each missing album is asked for on its own, the list is read twice, and what does not match is kept aside.
@Suite("PRIV-15: an incomplete album list does not throw the history away")
struct AlbumsAsideTests {
    /// Photos whose album list, and whose answers about single albums, can lack some.
    private actor SlowPhotos: PhotoLibraryWriting {
        let base: InMemoryPhotoLibrary
        var unlisted: Set<CollectionID> = [], missing: Set<CollectionID> = []
        var listsUntilWhole = Int.max
        var fails = false
        private(set) var asked = 0
        init(_ base: InMemoryPhotoLibrary) { self.base = base }

        func set(unlisted: Set<CollectionID> = [], missing: Set<CollectionID> = [], listsUntilWhole: Int = .max, fails: Bool = false) {
            (self.unlisted, self.missing, self.listsUntilWhole, self.fails) = (unlisted, missing, listsUntilWhole, fails)
        }
        func currentInventory() async throws -> CollectionInventory {
            if fails { throw CocoaError(.fileReadUnknown) }
            asked += 1
            if asked > listsUntilWhole { (unlisted, missing) = ([], []) }
            var inventory = try await base.currentInventory()
            for id in unlisted.union(missing) { inventory.remove(id) }
            return inventory
        }
        func collection(_ id: CollectionID) async throws -> CollectionSnapshot? { missing.contains(id) ? nil : try await base.collection(id) }
        func canWrite() async -> Bool { true }
        func availableAssets(_ ids: [AssetID]) async throws -> Set<AssetID> { try await base.availableAssets(ids) }
        func createFolder(title: String, parent: CollectionID?) async throws -> CollectionID { try await base.createFolder(title: title, parent: parent) }
        func createAlbum(title: String, parent: CollectionID?) async throws -> CollectionID { try await base.createAlbum(title: title, parent: parent) }
        func addAssets(_ assets: [AssetID], to album: CollectionID) async throws { try await base.addAssets(assets, to: album) }
        func removeAssets(_ assets: [AssetID], from album: CollectionID) async throws { try await base.removeAssets(assets, from: album) }
        func renameCollection(_ id: CollectionID, to title: String) async throws { try await base.renameCollection(id, to: title) }
        func moveCollection(_ id: CollectionID, from old: CollectionID?, to new: CollectionID?) async throws {}
        func deleteCollection(_ id: CollectionID) async throws { try await base.deleteCollection(id) }
        func deleteCollections(_ ids: [CollectionID]) async throws { try await base.deleteCollections(ids) }
    }

    private static let albums: Set<CollectionID> = ["album-rom", "album-paris", "album-wien"]
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("albumist-aside-\(UUID().uuidString)", isDirectory: true)
    private var copy: URL { folder.appendingPathComponent("Albumist Backup/decisions.json") }

    private static func state(_ id: CollectionID, photos: Set<AssetID> = ["1", "2"], made: Bool = true) -> ManagedAlbumState {
        ManagedAlbumState(albumID: id, sourceID: AlbumistID("trip-\(id.rawValue)"), lastKnownTitle: id.rawValue, lastKnownParentID: nil,
                          lastKnownMembers: photos, addedByAlbumist: photos, createdByAlbumist: made)
    }

    private static func change(_ id: AlbumistID, at time: TimeInterval) -> ChangePlan {
        var plan = ChangePlan(id: id, createdAt: Date(timeIntervalSince1970: time), confirmedAt: nil, status: .completed, baseline: [:],
                              baselineCollectionIDs: [], steps: [], conflicts: [], notes: [], resolvedKeys: [:])
        plan.finalizedAt = plan.createdAt
        return plan
    }

    private func library() async -> SlowPhotos {
        let base = InMemoryPhotoLibrary(assets: ["1", "2", "3"])
        await base.userEdit { inventory in
            for id in Self.albums { inventory.upsert(CollectionSnapshot(id: id, title: id.rawValue, kind: .userAlbum, assetIDs: ["1", "2"])) }
        }
        return SlowPhotos(base)
    }

    /// A copy with a decision, three albums and the change that made them, as the app writes it.
    private func writeCopy() async throws {
        let original = try AlbumistStore(url: nil)
        try await original.addOverride(UserOverride(scope: .asset("a"), decision: .ignoreAsset))
        try await original.saveManagedAlbums(Self.albums.sorted().map { Self.state($0) })
        try await original.save(Self.change(AlbumistID("old"), at: 1000))
        try await renew(from: original)
    }

    @discardableResult
    private func renew(from store: AlbumistStore) async throws -> Bool {
        let snapshot = try await store.safetyBackupSnapshot()
        return try await SafetyBackupWriter(url: copy).write(snapshot.backup, sequence: snapshot.sequence)
    }

    /// `AppModel.restoreFromBackupIfNeeded`: the copy is renewed at once when it is not this library's.
    private func start(_ store: AlbumistStore, _ photos: SlowPhotos, access: LibraryAccess = .full) async throws -> SafetyBackupRestore {
        let outcome = await SafetyBackup.restoreAtLaunch(from: copy, into: store) { await $0.belongs(to: photos, access: access, pause: .zero) }
        if outcome.albums == .otherLibrary { #expect(try await renew(from: store)) }
        return outcome
    }

    private func later(_ store: AlbumistStore, _ photos: SlowPhotos) async throws -> Bool {
        await AlbumsAside(copy: copy).bringBack(into: store, visible: Set(try await photos.currentInventory().albums.map(\.id)))
    }

    private func checkWhole(_ store: AlbumistStore) async throws {
        #expect(Set(try await store.managedAlbums().map(\.albumID)) == Self.albums)
        #expect(try await store.planHistory().map(\.id.rawValue) == ["old"])
    }

    // MARK: The same library, seen as such

    @Test func albumsOnlyTheListLacksAreAskedForOnTheirOwn() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try await writeCopy()
        let photos = await library(), store = try AlbumistStore(url: nil)
        await photos.set(unlisted: ["album-paris", "album-wien"])
        #expect(try await start(store, photos).albums == .included)
        try await checkWhole(store)
        #expect(await !AlbumsAside(copy: copy).isKeeping)
    }

    @Test func theListIsReadASecondTime() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try await writeCopy()
        let photos = await library(), store = try AlbumistStore(url: nil)
        await photos.set(missing: Self.albums, listsUntilWhole: 1)
        #expect(try await start(store, photos).albums == .included)
        try await checkWhole(store)
    }

    @Test func withoutAnAnswerOfPhotosNothingIsDecided() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try await writeCopy()
        let before = try Data(contentsOf: copy)
        let photos = await library(), store = try AlbumistStore(url: nil)
        await photos.set(fails: true)
        #expect(try await start(store, photos).albums == .waiting)
        await #expect(throws: SafetyBackupError.self) { try await store.safetyBackupSnapshot() }
        #expect(try Data(contentsOf: copy) == before)
        await photos.set()
        #expect(try await start(store, photos).albums == .included)
        try await checkWhole(store)
    }

    // MARK: Not there yet

    /// The iPhone still loads its library: the albums come much later. They, the history and "Rückgängig" come with them, next to
    /// what was made meanwhile.
    @Test func albumsThatComeMuchLaterBringTheHistoryBack() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try await writeCopy()
        let photos = await library(), store = try AlbumistStore(url: nil)
        await photos.set(missing: ["album-paris", "album-wien"])
        let first = try await start(store, photos)
        #expect(first.restored && first.albums == .otherLibrary)
        #expect(try await store.planHistory().isEmpty)
        #expect(try #require(try SafetyBackup.read(from: copy)).plans.isEmpty)
        #expect(try await !later(store, photos))

        try await store.save(Self.change(AlbumistID("new"), at: 2000))
        try await store.saveManagedAlbums([Self.state("album-new")])
        try await renew(from: store)
        await photos.set()
        let second = try await start(store, photos)
        #expect(!second.restored && second.albums == nil && second.failed == nil)
        #expect(try await later(store, photos))
        #expect(try await store.planHistory().map(\.id.rawValue) == ["new", "old"])
        #expect(Set(try await store.managedAlbums().map(\.albumID)) == Self.albums.union(["album-new"]))
        // Once.
        #expect(await !AlbumsAside(copy: copy).isKeeping)
        #expect(try await !later(store, photos))
        try await renew(from: store)
        #expect(try #require(try SafetyBackup.read(from: copy)).plans.count == 2)
    }

    /// The database's own is never replaced: a change it has already, and an album it has a record of.
    @Test func whatTheDatabaseHasStaysAsItIs() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try await writeCopy()
        let photos = await library(), store = try AlbumistStore(url: nil)
        await photos.set(missing: Self.albums)
        _ = try await start(store, photos)
        var own = Self.change(AlbumistID("old"), at: 1000)
        own.retries = AlbumistID("marked")
        try await store.save(own)
        var record = Self.state("album-rom", photos: ["2", "3"], made: false)
        record.addedByAlbumist = ["3"]
        try await store.saveManagedAlbums([record])
        try await store.setValue([AlbumistID("running")], forKey: AlbumistStore.pendingFinalizationKey)
        await photos.set()
        #expect(try await later(store, photos))
        #expect(try await store.plan(AlbumistID("old"))?.retries == AlbumistID("marked"))
        let rome = try #require(try await store.managedAlbums().first { $0.albumID == "album-rom" })
        #expect(rome.sourceID == record.sourceID && rome.lastKnownMembers == ["2", "3"])
        #expect(rome.addedByAlbumist == ["2", "3"], "photo 1 is not in it any more, so nobody claims it")
        #expect(rome.createdByAlbumist)
        #expect(try await store.managedAlbums().count == 3)
        #expect(try await store.value([AlbumistID].self, forKey: AlbumistStore.pendingFinalizationKey) == [AlbumistID("running")])
    }

    /// Another library for good (a new iPhone with other identifiers): only the decisions, at every start.
    @Test func anotherLibraryNeverGetsThem() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try await writeCopy()
        let photos = SlowPhotos(InMemoryPhotoLibrary(assets: ["1"])), store = try AlbumistStore(url: nil)
        #expect(try await start(store, photos).albums == .otherLibrary)
        for _ in 0..<3 {
            #expect(try await start(store, photos).albums == nil)
            #expect(try await !later(store, photos))
        }
        #expect(try await store.managedAlbums().isEmpty)
        #expect(try await store.planHistory().isEmpty)
        #expect(await AlbumsAside(copy: copy).isKeeping)
        #expect(try await store.overrides().count == 1)
    }

    // MARK: Failures

    /// No room to put them aside: the copy stays whole, and the next try goes on.
    @Test func whatCannotBePutAsideHoldsTheCopy() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try await writeCopy()
        let backup = try #require(try SafetyBackup.read(from: copy))
        let store = try AlbumistStore(url: nil)
        let outcome = await backup.restoreAtLaunch(into: store) { false } keepAlbums: { false }
        #expect(outcome.failed == .albums && outcome.albums == nil)
        await #expect(throws: SafetyBackupError.self) { try await store.safetyBackupSnapshot() }
        let photos = await library()
        #expect(try await start(store, photos).albums == .included)
        try await checkWhole(store)
    }

    @Test func aDamagedFileIsLeftAlone() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try await writeCopy()
        let photos = await library(), store = try AlbumistStore(url: nil)
        let file = copy.deletingLastPathComponent().appendingPathComponent("decisions-albums-1.json")
        try Data("{damaged".utf8).write(to: file)
        #expect(try await !later(store, photos))
        #expect(try Data(contentsOf: file) == Data("{damaged".utf8))
        #expect(try await start(store, photos).albums == .included)
    }

    /// Without full access an album may only be hidden: nothing is decided, as before.
    @Test(arguments: [LibraryAccess.limited, .denied, .notDetermined])
    func withoutFullAccessTheyWait(access: LibraryAccess) async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try await writeCopy()
        let photos = await library(), store = try AlbumistStore(url: nil)
        await photos.set(missing: Self.albums)
        #expect(try await start(store, photos, access: access).albums == .waiting)
        #expect(await !AlbumsAside(copy: copy).isKeeping)
        await photos.set()
        #expect(try await start(store, photos).albums == .included)
        try await checkWhole(store)
    }
}
