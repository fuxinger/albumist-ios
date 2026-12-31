#if ALBUMIST_OWNER
import Foundation
import Synchronization
import AlbumistCore
import AlbumistEngine
import AlbumistStore

/// Albumist's database once more, in files of its own that go when the pass ends: what the big self-test tries edits on (`OwnerEdits`,
/// E30-164: never the real database, never Photos). The app's database is read once, to copy it. An analysis of the copy reads the photos
/// the database knows (`Photos`) and asks nobody: no Photos, no Vision, no Apple for a town.
struct OwnerCopy: Sendable {
    /// What the app's own analysis works with.
    struct Setting: Sendable {
        var settings = OrganizationSettings()
        var managed: [ManagedAlbumState] = []
        var map: OfflineWorldMap?
        var calendar = Calendar.albumistDefault
        var now: @Sendable () -> Date = { Date() }
        /// One photo of each trip: `aPart` is around one of them.
        var trips: [AssetID] = []
        /// How many photos a part of the library has.
        var part = 3_000
    }

    /// Less than this is left on the iPhone beside the copies: then none is made.
    struct NoSpace: Error {}
    static let spaceLeft = 1_000_000_000

    let folder: URL
    let setting: Setting
    /// The dated photos, the oldest first.
    private let dated: [AssetID]
    private var original: URL { folder.appendingPathComponent("original.sqlite") }
    private var edited: URL { folder.appendingPathComponent("edited.sqlite") }

    static let usualFolder = FileManager.default.temporaryDirectory.appendingPathComponent("Albumist Owner Copy", isDirectory: true)

    /// Copies `store`. What an earlier pass left in `folder` goes first.
    init(of store: AlbumistStore, in folder: URL = Self.usualFolder, setting: Setting) async throws {
        (self.folder, self.setting) = (folder, setting)
        dated = try await store.allAssets().compactMap { photo in photo.creationDate.map { ($0, photo.id) } }.sorted { $0 < $1 }.map(\.1)
        remove()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard Self.fits(Self.spaceLeft, in: folder) else {
            remove()
            throw NoSpace()
        }
        try await store.copy(to: original)
    }

    /// Whether so many bytes more fit on the iPhone: they are taken for a moment and given back. To read how much is free, the app would have
    /// to give a reason in its privacy manifest, also in the builds that have nothing of this.
    static func fits(_ bytes: Int, in folder: URL) -> Bool {
        let path = folder.appendingPathComponent("room").path, file = open(path, O_CREAT | O_WRONLY, 0o600)
        guard file >= 0 else { return false }
        defer {
            close(file)
            unlink(path)
        }
        #if canImport(Darwin)
        var room = fstore_t(fst_flags: UInt32(F_ALLOCATEALL), fst_posmode: F_PEOFPOSMODE, fst_offset: 0, fst_length: off_t(bytes), fst_bytesalloc: 0)
        return fcntl(file, F_PREALLOCATE, &room) != -1
        #else
        return posix_fallocate(file, 0, off_t(bytes)) == 0
        #endif
    }

    /// Deletes both copies.
    func remove() { Self.remove(folder) }
    static func remove(_ folder: URL = usualFolder) { try? FileManager.default.removeItem(at: folder) }

    /// Some years or months of the library: the photos one after the other around a trip, as many as `Setting.part` says. An analysis of
    /// all of them after each edit would leave time for hardly one sequence (12 s with 50,000 photos on Linux), and a part of a real
    /// library is a real library too. nil: all of them, there are not many more.
    func aPart(_ dice: inout some RandomNumberGenerator) -> Set<AssetID>? {
        guard dated.count > setting.part + setting.part / 2 else { return nil }
        let trip = setting.trips.randomElement(using: &dice).flatMap { photo in dated.firstIndex(of: photo) }
        let first = (trip ?? Int.random(in: dated.indices, using: &dice)) - Int.random(in: setting.part / 4..<setting.part * 3 / 4, using: &dice)
        let start = min(max(0, first), dated.count - setting.part)
        return Set(dated[start..<start + setting.part])
    }

    /// The copy as the app's database was, opened anew: what was tried on it before is gone.
    /// - Parameter part: only these photos are in it (`aPart`).
    func opened(_ conditions: Conditions, part: Set<AssetID>? = nil) async throws -> Opened {
        for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: edited.path + suffix) }
        try FileManager.default.copyItem(at: original, to: edited)
        let opened = try openedAgain(conditions)
        if let part {
            var albums = try await opened.store.loadInventory().collections.values.sorted { $0.id < $1.id }
            for index in albums.indices { albums[index].assetIDs.formIntersection(part) }
            _ = try await opened.store.removeAssets(notIn: part)
            try await opened.store.saveInventory(CollectionInventory(albums))
        }
        return opened
    }

    /// The edited copy opened once more, as after a new start of the app.
    func openedAgain(_ conditions: Conditions) throws -> Opened {
        let store = try AlbumistStore(url: edited)
        return Opened(store: store, pipeline: AnalysisPipeline(
            store: store, reader: Photos(store: store), analyzer: Nobody(), geocoder: nil, map: setting.map, conditions: conditions,
            settings: setting.settings, calendar: setting.calendar, now: setting.now, findsRegularPlaces: true))
    }

    struct Opened: Sendable {
        let store: AlbumistStore
        let pipeline: AnalysisPipeline
    }

    /// The photos and albums the copy knows; nothing changes in them.
    struct Photos: PhotoLibraryReading {
        let store: AlbumistStore

        func access() async -> LibraryAccess { .full }
        func currentInventory() async throws -> CollectionInventory { try await store.loadInventory() }
        func fetchAssets(includeHidden: Bool, knownDetails: [AssetID: Date]) async throws -> [AssetSnapshot] { try await store.allAssets() }
        func changeMark() async -> LibraryChangeMark? { LibraryChangeMark(Data()) }
        func changes(since mark: LibraryChangeMark, limit: Int) async throws -> LibraryChanges? { LibraryChanges(mark: mark) }
        func fetchAssets(_ ids: Set<AssetID>, includeHidden: Bool, knownDetails: [AssetID: Date],
                         progress: @escaping @Sendable (Int, Int) -> Bool) async throws -> ChangedAssets {
            ChangedAssets(assets: try await store.allAssets().filter { ids.contains($0.id) }, libraryCount: try await store.assetCount())
        }
    }

    /// Looks at no photo: one the app has not looked at yet stays so.
    struct Nobody: ContentAnalyzing {
        func analyzeContent(_ asset: AssetSnapshot, request: ContentAnalysisRequest) async throws -> ContentAnalysis {
            throw AnalysisError.originalNotAvailable
        }
        func recognizeText(_ asset: AssetSnapshot, allowNetwork: Bool) async throws -> TextAnalysis { throw AnalysisError.originalNotAvailable }
    }

    /// When an analysis of the copy ends early: with the pass, or where a step of `OwnerEdits` cuts it off.
    final class Conditions: AnalysisConditions {
        private let left: Mutex<Int?>
        private let stop: @Sendable () -> Bool

        /// `checks`: how often the run may ask before it is cut off.
        init(cutOffAfter checks: Int? = nil, stoppingWhen stop: @escaping @Sendable () -> Bool) {
            left = Mutex(checks)
            self.stop = stop
        }

        func pauseReason() async -> PauseReason? {
            let isCut = left.withLock { left in
                guard let now = left else { return false }
                left = now - 1
                return now <= 0
            }
            return isCut || stop() ? .timeBudget : nil
        }
        func isOnWiFi() async -> Bool { false }
    }
}
#endif
