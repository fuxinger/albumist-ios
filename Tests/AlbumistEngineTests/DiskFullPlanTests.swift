import Foundation
import Testing
@testable import AlbumistStore
import AlbumistCore
import AlbumistEngine
import AlbumistTestSupport

/// The plan half of DeviceConditionUITests.test06 here instead of on the simulator (rebuild
/// stage S6, plan of 26.11.2026 section 4). `-AlbumistUITestDiskFull plan` fills the disk right
/// after the first change a plan made in Photos (`UITestPhotoLibrary.afterChange`,
/// `StorageFault`); the UI test then saw the full disk explained, ended the app, and after the
/// next start the plan was offered ("wurde unterbrochen"), "Rest anlegen" finished it and its
/// album was there. Here the same happens on a real database file whose journal meets a full
/// disk after the first step (SQLite's SQLITE_FULL, as on the iPhone): the error the app explains
/// (`SQLiteError` code 13, its words in AlbumistTests `StorageFullMessageTests`), the database
/// still sound, the plan offered by a database opened again, and continuing it ends with each
/// album once and every photo in it. The analysis half is
/// `DeviceConditionRunTests.fullDiskDuringTheAnalysisThenSpaceAgainEndsWithEveryPhoto`.
@Suite("Full disk during a plan: explained, offered after the next start, finished")
struct DiskFullPlanTests {
    /// The store as the plan's journal, with the disk full once the first change in Photos has
    /// been written down (the first step that succeeded): every write after it fails as SQLite
    /// fails on a full iPhone (SQLITE_FULL, 13; `StorageFault` makes SQLite itself say so in the
    /// UI run). A journal write that only rewrites its row needs no new page, so the page limit
    /// of `fillDiskForTest` would not stop it.
    actor FillingJournal: ChangePlanStoring {
        let store: AlbumistStore
        private var full = false
        init(_ store: AlbumistStore) { self.store = store }

        func save(_ plan: ChangePlan) async throws {
            if full { throw SQLiteError(code: 13, message: "database or disk is full") }
            try await store.save(plan)
            if plan.steps.contains(where: { if case .succeeded = $0.state { true } else { false } }) { full = true }
        }

        func noteCreated(_ id: CollectionID, key: String, in plan: ChangePlan) async throws {
            if full { throw SQLiteError(code: 13, message: "database or disk is full") }
            try await store.noteCreated(id, key: key, in: plan)
        }

        func withNotedIDs(_ plan: ChangePlan) async throws -> ChangePlan {
            try await store.withNotedIDs(plan)
        }
    }

    func photos(_ range: Range<Int>) -> Set<AssetID> { Set(range.map { AssetID("a-\($0)") }) }

    func newAlbum(_ id: String, _ title: String, _ assets: Set<AssetID>) -> ConfirmedProposal {
        ConfirmedProposal(proposal: AlbumProposal(id: AlbumistID(id), kind: .trip, title: title, folderPath: ["Reisen"], assetIDs: assets),
                          decision: .createNew(title: nil, folderPath: nil))
    }

    @Test func aFullDiskDuringAPlanIsExplainedAndThePlanIsFinishedAfterTheNextStart() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("albumist-diskfull-plan-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("albumist.sqlite")
        let library = InMemoryPhotoLibrary(assets: photos(0..<50))
        var plan = OrganizationPlanner(rootFolderTitle: "", chunkSize: 50)
            .makePlan(from: [newAlbum("p", "Testalbum Speicher", photos(10..<20)), newAlbum("r", "Rom", photos(0..<10))],
                      inventory: try await library.currentInventory())
        plan.confirmedAt = Date()
        plan.status = .confirmed

        do {
            let store = try AlbumistStore(url: url)
            try await store.save(plan)
            // "A full disk during the plan was not explained": the run meets SQLite's full disk,
            // the one error the app puts in words (`SQLiteError.errorDescription`, code 13).
            var code: Int32?
            do {
                _ = try await ChangeExecutor(library: library, store: FillingJournal(store)).execute(plan)
            } catch let error as SQLiteError {
                code = error.code
            }
            #expect(code == 13, "The plan did not meet the full disk as SQLITE_FULL")
            // "The app ended with a full disk": nothing in the database is broken by it.
            #expect(try await store.integrityReportForTest() == "ok")
            // Then the app is ended (and the user frees some space).
        }

        // The next start: "wurde unterbrochen" offers the plan.
        let store = try AlbumistStore(url: url)
        let open = try #require(try await store.openInterruptedPlan(), "After the full disk the unfinished plan is not offered")
        #expect(open.id == plan.id)
        // "Rest anlegen": continuing finishes it, with each album once and every photo in it.
        let resumed = try await ChangeExecutor(library: library, store: store).execute(open)
        #expect(resumed.status == .completed, "Continuing the plan after the full disk did not finish it")
        let albums = try await library.currentInventory().albums
        let made = albums.filter { $0.title == "Testalbum Speicher" }
        #expect(made.count == 1, "The album of the plan is missing (or made twice) after continuing")
        #expect(made.first?.assetIDs == photos(10..<20))
        #expect(albums.filter { $0.title == "Rom" }.count == 1)
        #expect(try await store.openInterruptedPlan() == nil)
    }
}

/// What the app does with a run that met a full disk (it threw SQLITE_FULL, no report): the
/// analysis is not finished, no Pause stands, and it goes on by itself, a little later
/// (`AppModel.retryUnattendedRun`) or when the app is back on screen (`sceneBecameActive` reads
/// `needsResume`). The app's wiring of exactly this end is AlbumistTests
/// `AppModelDiskFullRestartTests`; the pipeline's part (the next run ends with every photo) is
/// `DeviceConditionRunTests.fullDiskDuringTheAnalysisThenSpaceAgainEndsWithEveryPhoto`.
@Suite("Full disk during the analysis: the run goes on by itself")
struct DiskFullRunEndTests {
    @Test func aRunThatMetAFullDiskGoesOnByItself() {
        let end = AnalysisRunEnd(report: nil, settings: OrganizationSettings(), pauseTapped: false,
                                 catchUpRequested: false, mayStart: true)
        #expect(!end.isFinished)
        #expect(!end.keepsPause)
        #expect(end.needsResume)
        #expect(end.next == .retry)
    }

    /// The library `AppModelDiskFullRestartTests` gives the app: its first whole read meets the
    /// full disk. The run ends with exactly that error (the app shows its words), and the next
    /// run reads the library and finishes.
    @Test func aRunWhoseReadMeetsAFullDiskEndsWithTheErrorAndTheNextFinishes() async throws {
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
        var lib = LibraryBuilder()
        let ids = lib.daily(from: "2026-03-01", to: "2026-03-10", at: Fixture.Places.munichHome, perDay: 2)
        let store = try AlbumistStore(url: nil)
        let pipeline = AnalysisPipeline(store: store, reader: FullDiskOnceReader(base: InMemoryLibraryReader(assets: lib.assets)),
                                        analyzer: FakeContentAnalyzer(), geocoder: FakeGeocoder(), map: nil,
                                        conditions: FakeConditions(), settings: OrganizationSettings(), calendar: Fixture.calendar)
        await #expect(throws: SQLiteError.self) { _ = try await pipeline.run() }
        let after = try await pipeline.run()
        #expect(after.isComplete)
        #expect(try await store.assetCount() == ids.count)
    }
}
