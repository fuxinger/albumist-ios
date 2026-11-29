import Foundation
import Testing
@testable import AlbumistStore
import AlbumistCore

/// Finding S-12 (update test, 29.11.2026): the database with its write-ahead log next to it, as
/// an iPhone keeps the files of an app that was ended right after a change. A failed open
/// leaves both byte for byte as they were, so "Neu aufbauen" sets aside what was really there;
/// an intact database takes its log over as always (no saved change lost).
@Suite("Database with its log: intact and damaged")
struct DatabaseWithLogTests {
    enum Damage: String, CaseIterable, CustomTestStringConvertible {
        /// Cut off half way (a broken copy, a full disk).
        case cut
        /// Every page after the first written over (the file still opens, the check fails).
        case overwritten
        var testDescription: String { rawValue }
    }

    static let ignored = [AssetID("asset-with-log-1"), AssetID("asset-with-log-2")]
    static let assetCount = 400

    /// The three files of a store that was not closed, copied while it is still open: the last
    /// change is only in the log. `keepsSharedMemory: false` drops `-shm` (SQLite rebuilds it).
    func ended(keepsSharedMemory: Bool = true) async throws -> (dir: URL, url: URL) {
        let live = try folder(), dir = try folder()
        defer { try? FileManager.default.removeItem(at: live) }
        let assets = (0..<Self.assetCount).map { AssetID("asset-with-log-\($0)") }
        do {
            // Closed once: the photos are in the file itself, only the last change is in the log.
            let first = try AlbumistStore(url: live.appendingPathComponent("albumist.sqlite"))
            try await first.upsertAssets(assets.map { AssetSnapshot(id: $0, creationDate: Date(timeIntervalSince1970: 0), location: nil) })
        }
        let store = try AlbumistStore(url: live.appendingPathComponent("albumist.sqlite"))
        _ = try await store.ignoreAssets(Self.ignored)
        for suffix in keepsSharedMemory ? ["", "-wal", "-shm"] : ["", "-wal"] {
            let name = "albumist.sqlite" + suffix
            try FileManager.default.copyItem(at: live.appendingPathComponent(name), to: dir.appendingPathComponent(name))
        }
        _ = store
        let url = dir.appendingPathComponent("albumist.sqlite")
        #expect(try Data(contentsOf: URL(fileURLWithPath: url.path + "-wal")).isEmpty == false, "the change is in the log")
        return (dir, url)
    }

    func folder() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("albumist-log-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func damage(_ url: URL, _ kind: Damage) throws {
        let whole = try Data(contentsOf: url)
        switch kind {
        case .cut: try whole.prefix(whole.count / 2).write(to: url)
        case .overwritten: try (whole.prefix(4096) + Data(repeating: 0x5A, count: whole.count - 4096)).write(to: url)
        }
    }

    /// The database file and its log as they are on disk.
    func files(_ url: URL) -> [Data?] { ["", "-wal"].map { try? Data(contentsOf: URL(fileURLWithPath: url.path + $0)) } }

    @Test(arguments: [true, false])
    func anIntactDatabaseTakesItsLogOverWithAllData(keepsSharedMemory: Bool) async throws {
        let (dir, url) = try await ended(keepsSharedMemory: keepsSharedMemory)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = try AlbumistStore(url: url)
        #expect(try await store.ignoredAssets() == Set(Self.ignored))
        #expect(try await store.assetCount() == Self.assetCount)
        // Still there when it is opened again (the log was taken over, not dropped).
        let again = try AlbumistStore(url: url)
        #expect(try await again.ignoredAssets() == Set(Self.ignored))
    }

    /// The check itself, read-only, changes neither the file nor its log.
    @Test func theReadOnlyCheckLeavesAnIntactDatabaseAndItsLogAsTheyWere() async throws {
        let (dir, url) = try await ended()
        defer { try? FileManager.default.removeItem(at: dir) }
        let before = files(url)
        #expect(try SQLiteDatabase.verifyIntegrity(ofFileAt: url.path))
        #expect(files(url) == before)
        // A new install: no file, nothing checked, nothing made.
        let missing = dir.appendingPathComponent("none.sqlite")
        #expect(try SQLiteDatabase.verifyIntegrity(ofFileAt: missing.path) == false)
        #expect(!FileManager.default.fileExists(atPath: missing.path))
    }

    @Test(arguments: Damage.allCases, [true, false])
    func aDamagedDatabaseAndItsLogStayAsTheyWereAndAreSetAsideTogether(_ kind: Damage, keepsSharedMemory: Bool) async throws {
        let (dir, url) = try await ended(keepsSharedMemory: keepsSharedMemory)
        defer { try? FileManager.default.removeItem(at: dir) }
        try damage(url, kind)
        let before = files(url)
        #expect(before.allSatisfy { $0?.isEmpty == false })
        #expect(throws: SQLiteError.self) { _ = try AlbumistStore(url: url) }
        #expect(files(url) == before)
        // A second start right after fails the same way and changes nothing either.
        #expect(throws: SQLiteError.self) { _ = try AlbumistStore(url: url) }
        #expect(files(url) == before)
        // "Neu aufbauen": both go aside as they were, and a new database opens.
        let aside = try #require(AlbumistStore.quarantineDatabase(at: url))
        #expect(files(aside.appendingPathComponent("albumist.sqlite")) == before)
        #expect(!FileManager.default.fileExists(atPath: url.path + "-wal"))
        let rebuilt = try AlbumistStore(url: url)
        #expect(try await rebuilt.ignoredAssets().isEmpty)
        #expect(try await rebuilt.hasSafetyData() == false)
    }
}
