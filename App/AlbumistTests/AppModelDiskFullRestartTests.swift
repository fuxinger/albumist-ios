import Foundation
import Testing
import AlbumistCore
import AlbumistEngine
import AlbumistStore
import AlbumistTestSupport
@testable import Albumist

/// DeviceConditionUITests.test06 (analysis half) checked on the simulator that after a full disk
/// the analysis goes on once the app is back on screen (`expectRunningOrComplete`). Since rebuild
/// stage S6 this test checks the app's wiring of it without a screen: the app's own run code
/// (`startAnalysis`, the end of a run, `sceneBecameActive`) on a temporary database and a library
/// in memory (`AppModel.attachForTesting`). The run meets SQLITE_FULL ("database or disk is
/// full") and ends; the app says so, keeps no Pause, and the next time it comes on screen it
/// starts the analysis again, which then finishes. A break it catches: `sceneBecameActive` no
/// longer starting a run that `needsResume`, or the end of a thrown run not setting
/// `needsResume` (Linux: `DiskFullRunEndTests`).
@Suite("AppModel: the analysis goes on after a full disk", .serialized)
@MainActor
struct AppModelDiskFullRestartTests {
    /// A library whose first whole read meets the full disk; later reads go through (space again).
    actor FullDiskOnceReader: PhotoLibraryReading {
        let base: InMemoryLibraryReader
        private(set) var reads = 0

        init(base: InMemoryLibraryReader) { self.base = base }

        func access() async -> LibraryAccess { await base.access() }

        func fetchAssets(includeHidden: Bool, knownDetails: [AssetID: Date]) async throws -> [AssetSnapshot] {
            reads += 1
            if reads == 1 { throw SQLiteError(code: 13, message: "database or disk is full") }
            return try await base.fetchAssets(includeHidden: includeHidden, knownDetails: knownDetails)
        }

        func currentInventory() async throws -> CollectionInventory { try await base.currentInventory() }
    }

    /// Waits until the model's run has ended, at most `seconds`.
    func untilEnded(_ model: AppModel, seconds: Double = 30) async {
        let deadline = Date().addingTimeInterval(seconds)
        while model.analysis.isRunning && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    @Test func aRunEndedByAFullDiskGoesOnWhenTheAppIsBackOnScreen() async throws {
        AnalysisMarker.reset()
        defer { AnalysisMarker.reset() }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("albumist-app-diskfull-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = try AlbumistStore(url: dir.appendingPathComponent("albumist.sqlite"))
        var lib = LibraryBuilder()
        let ids = lib.daily(from: "2026-03-01", to: "2026-03-10", at: Fixture.Places.munichHome, perDay: 2)
        let reader = FullDiskOnceReader(base: InMemoryLibraryReader(assets: lib.assets))
        let model = AppModel()
        let pipeline = AnalysisPipeline(store: store, reader: reader, analyzer: FakeContentAnalyzer(), geocoder: FakeGeocoder(),
                                        map: nil, conditions: FakeConditions(), settings: model.settings, calendar: Fixture.calendar)
        model.attachForTesting(store: store, pipeline: pipeline)

        // The first run starts as the app's own starts do when it comes on screen with work left
        // (no call of `startAnalysis` here: AnalysisRunEndTests.theAppStartsByThisRule counts them).
        model.analysis.needsResume = true
        model.sceneBecameActive()
        #expect(model.analysis.isRunning)
        await untilEnded(model)
        #expect(!model.analysis.isRunning, "The run on a full disk did not end")
        // Said in words the user can act on (`StorageFullMessageTests`), not swallowed.
        let full = SQLiteError(code: 13, message: "database or disk is full").localizedDescription
        #expect(model.message == AppMessage.failure(full), "\(String(describing: model.message))")
        #expect(model.analysis.needsResume, "After the full disk the analysis would not go on by itself")
        #expect(!model.analysis.pausedByUser, "A full disk left the analysis paused")

        // Space again (the user freed some in Settings): back on screen, the run starts by itself.
        model.message = nil
        model.sceneBecameActive()
        #expect(model.analysis.isRunning, "Back on screen after the full disk, no run started")
        await untilEnded(model)
        #expect(await reader.reads >= 2)
        #expect(!model.analysis.needsResume)
        #expect(model.message == nil, "\(String(describing: model.message))")
        #expect(model.analysis.lastReport?.isComplete == true, "The run after the full disk did not finish")
        #expect(try await store.assetCount() == ids.count)
    }
}
