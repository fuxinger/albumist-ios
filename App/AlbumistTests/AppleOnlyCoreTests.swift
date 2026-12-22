import Foundation
import Testing
import AlbumistCore
import AlbumistStore

/// What only Apple's systems compile of the core package and the app needs. The core tests of the merge gate run on Linux
/// since A176 (Fuchs 22.12.2026; ui.yml, job core-linux); there `#if canImport(Darwin)` leaves such code out, so without
/// these tests a mistake in it would show only in the next night. The branches of the core, counted on 22.12.2026: the
/// safety copy is compressed (LZFSE, `SafetyBackup.write` and `decode`: here), the database uses the system's SQLite (here
/// and in every app test with a store), `Locked` is the standard library's `Mutex` (used everywhere). A new branch needs a
/// test here: `PlatformBranchTests` (Linux) counts them.
///
/// Breaks they catch: a copy that is written but cannot be read again on an iPhone, one that is not compressed, a damaged
/// copy read as an empty one, decisions lost on the way through Apple's SQLite.
@Suite("The core package's code for Apple's systems only")
struct AppleOnlyCoreTests {
    static let photos = 400

    /// The user's state: a name, photos taken out of a suggestion, an album Albumist made and the plan that made it.
    static func decide(in store: AlbumistStore) async throws {
        try await store.setValue([AlbumistID("trip-a"): "Sommer am See"], forKey: "user.titles")
        for i in 0..<photos {
            try await store.addOverride(UserOverride(id: AlbumistID("o\(i)"), scope: .assetInSource(AssetID("photo-\(i)"), AlbumistID("trip-b")),
                                                     decision: .neverAdd, createdAt: Date(timeIntervalSince1970: Double(i))))
        }
        try await store.saveManagedAlbums([ManagedAlbumState(albumID: "album-a", sourceID: AlbumistID("trip-a"), lastKnownTitle: "Sommer am See",
                                                             lastKnownParentID: nil, lastKnownMembers: ["photo-0"], addedByAlbumist: ["photo-0"],
                                                             createdByAlbumist: true)])
    }

    struct Written {
        let dir: URL, copy: URL, backup: SafetyBackup
    }

    /// A folder of its own with a copy of that state, as the app writes it when it goes to the background.
    static func written() async throws -> Written {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("albumist-apple-only-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let copy = dir.appendingPathComponent("Albumist Backup/decisions.json")
        let store = try AlbumistStore(url: dir.appendingPathComponent("first.sqlite"))
        try await decide(in: store)
        let snapshot = try await store.safetyBackupSnapshot()
        #expect(try await SafetyBackupWriter(url: copy).write(snapshot.backup, sequence: snapshot.sequence))
        return Written(dir: dir, copy: copy, backup: snapshot.backup)
    }

    @Test func theCopyIsCompressedAndReadBackWhole() async throws {
        let written = try await Self.written()
        defer { try? FileManager.default.removeItem(at: written.dir) }
        let copy = written.copy, backup = written.backup
        let bytes = try Data(contentsOf: copy)
        #expect(bytes.first != UInt8(ascii: "{"), "the copy is plain text, not compressed")
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .deferredToDate
        encoder.outputFormatting = [.sortedKeys]
        let plain = try encoder.encode(backup)
        #expect(bytes.count * 4 < plain.count, "\(bytes.count) of \(plain.count) bytes")
        #expect(try SafetyBackup.read(from: copy) == backup)
        #expect(backup.overrides.count == Self.photos && backup.managedAlbums.count == 1)
        // A copy that was never compressed is read as well.
        try plain.write(to: copy)
        #expect(try SafetyBackup.read(from: copy) == backup)
    }

    /// Never an empty copy: the app would take the user's decisions for gone and write a new copy over them.
    @Test func aDamagedCopyIsAnError() async throws {
        let written = try await Self.written()
        defer { try? FileManager.default.removeItem(at: written.dir) }
        let copy = written.copy
        let bytes = try Data(contentsOf: copy)
        for damaged in [bytes.prefix(bytes.count / 2), bytes.dropFirst(), Data(repeating: 7, count: 512)] {
            try Data(damaged).write(to: copy)
            #expect(throws: (any Error).self) { try SafetyBackup.read(from: copy) }
        }
    }

    @Test func theDecisionsComeBackIntoANewDatabase() async throws {
        let written = try await Self.written()
        defer { try? FileManager.default.removeItem(at: written.dir) }
        let rebuilt = try AlbumistStore(url: written.dir.appendingPathComponent("second.sqlite"))
        let outcome = await SafetyBackup.restoreAtLaunch(from: written.copy, into: rebuilt) { _ in true }
        #expect(outcome.restored && outcome.albums == .included && outcome.failed == nil)
        #expect(try await rebuilt.overrides().count == Self.photos)
        #expect(try await rebuilt.managedAlbums().map(\.lastKnownTitle) == ["Sommer am See"])
        #expect(try await rebuilt.value([AlbumistID: String].self, forKey: "user.titles") == [AlbumistID("trip-a"): "Sommer am See"])
    }
}
