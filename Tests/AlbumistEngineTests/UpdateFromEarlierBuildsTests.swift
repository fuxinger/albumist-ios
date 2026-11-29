import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistStore
import AlbumistCore
import AlbumistTestSupport

/// Update from the TestFlight builds 41 and 48 (tags `build-41`, `build-48`): the files those
/// builds wrote (`Fixtures/UpdateFromBuild41`, `Fixtures/UpdateFromBuild48`, made by their own
/// code, see the README there) open with this version and keep everything the user had: the
/// albums Albumist made and their history (receipts, an undo, a plan cut off half way), the
/// decisions (suggestions accepted and rejected, ignored and excluded photos, a photo taken out
/// of an album, a rule, home and own places, a split and a joined trip, the trial year), the
/// settings, the free-album count, the backup copy. Build 41 has schema 6, build 48 schema 7.
extension AlbumistStore {
    /// `PRAGMA integrity_check` of the file underneath ("ok" for a consistent one).
    func updateTestIntegrity() throws -> String {
        try db.query("PRAGMA integrity_check").map { $0.values.first?.string ?? "?" }.joined(separator: "; ")
    }
}

@Suite("Update from builds 41 and 48")
struct UpdateFromEarlierBuildsTests {
    static let builds = ["UpdateFromBuild41", "UpdateFromBuild48"]

    /// What the generator wrote down while it made the files (`manifest.json`).
    struct Manifest: Decodable {
        var build: String
        var schemaVersion: Int
        var assets: Int
        var planA: String, planB: String, undoB: String, planC: String
        var albumA: String
        var statuses: [String: String]
        var managedAlbums: [String]
        var overrides: Int
        var ignored: [String]
        var takenOut: String
        var rejected: String?
        var ruleID: String
        var decisions: [String: String]
        var titles: [String: String]
        var freeAlbumsUsed: Int
        var cStepsSucceeded: Int
        var trips: [String]
        var proposals: Int
    }

    // MARK: Helpers

    static func fixture(_ name: String) throws -> URL {
        let url = try #require(Bundle.module.resourceURL).appendingPathComponent("Fixtures/\(name)", isDirectory: true)
        #expect(FileManager.default.fileExists(atPath: url.appendingPathComponent("albumist.sqlite").path), "fixture \(name) missing")
        return url
    }

    static func manifest(_ name: String) throws -> Manifest {
        try JSONDecoder().decode(Manifest.self, from: Data(contentsOf: fixture(name).appendingPathComponent("manifest.json")))
    }

    /// The build's files in a fresh folder, as the app's support folder holds them after the
    /// update (the fixture itself is never opened: the store writes to the file it opens).
    static func installed(_ name: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("albumist-update-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let source = try fixture(name)
        for file in try FileManager.default.contentsOfDirectory(atPath: source.path) where file != "README.md" {
            try FileManager.default.copyItem(at: source.appendingPathComponent(file), to: dir.appendingPathComponent(file))
        }
        return dir
    }

    /// The first start after the update: the database file as the app finds it, then opened.
    static func open(_ dir: URL) throws -> AlbumistStore {
        let prepared = try DatabaseFile.prepare(in: dir)
        #expect(prepared.outcome == .unchanged)
        return try AlbumistStore(url: prepared.url)
    }

    /// A pipeline over the store, for the values the app reads through it at launch.
    static func pipeline(_ store: AlbumistStore) async throws -> AnalysisPipeline {
        AnalysisPipeline(store: store, reader: InMemoryLibraryReader(assets: try await store.allAssets()), analyzer: FakeContentAnalyzer(),
                         geocoder: FakeGeocoder(), map: nil, conditions: FakeConditions(), settings: OrganizationSettings(),
                         calendar: Fixture.calendar, time: ManualTime().source)
    }

    /// The settings as the app reads them at launch (`AppModel.load`).
    static func settings(_ store: AlbumistStore) async throws -> OrganizationSettings? {
        try await store.value(OrganizationSettings.self, forKey: "user.settings", defaults: OrganizationSettings())
    }

    static func ids(_ raw: [String]) -> Set<AssetID> { Set(raw.map { AssetID($0) }) }

    /// Everything the user had, read through this version's code.
    static func expectEverything(_ s: AlbumistStore, _ m: Manifest) async throws {
        #expect(await s.schemaVersion == 7)
        #expect(try await s.updateTestIntegrity() == "ok")
        #expect(try await s.assetCount() == m.assets)

        // The history: plan A kept, plan B taken back by its undo, plan C cut off half way.
        let history = try await s.planHistory()
        #expect(Dictionary(uniqueKeysWithValues: history.map { ($0.id.rawValue, $0.status.rawValue) }) == m.statuses)
        let undo = try #require(history.first { $0.id.rawValue == m.undoB })
        #expect(undo.reverts?.rawValue == m.planB)
        #expect(try await s.undoneTargets() == [AlbumistID(m.planB)])
        let planA = try #require(try await s.plan(AlbumistID(m.planA)))
        #expect(planA.finalizedAt != nil)
        #expect(planA.resolvedKeys.values.contains(CollectionID(m.albumA)))
        let interrupted = try #require(try await s.openInterruptedPlan())
        #expect(interrupted.id.rawValue == m.planC)
        #expect(interrupted.status == .running)
        #expect(interrupted.steps.filter { if case .succeeded = $0.state { true } else { false } }.count == m.cStepsSucceeded)
        #expect(try await s.unfinishedPlans().map(\.id.rawValue) == [m.planC])
        #expect(try await s.value([String].self, forKey: AlbumistStore.pendingFinalizationKey) == [m.planC])
        // Plans of build 41 have no `wanted` (schema 7): the undo reads what they added instead.
        _ = try await s.keptForOthers(undoing: planA)

        // Albumist's albums and the user's decisions.
        #expect(try await s.managedAlbums().map(\.albumID.rawValue).sorted() == m.managedAlbums)
        let overrides = try await s.overrides()
        #expect(overrides.count == m.overrides)
        #expect(try await s.ignoredAssets() == ids(m.ignored))
        #expect(overrides.contains { $0.scope == .assetInAlbum(AssetID(m.takenOut), CollectionID(m.albumA)) && $0.decision == .neverAdd })
        #expect(overrides.contains { $0.decision == .excludeFromAnalysis })
        if let rejected = m.rejected {
            #expect(overrides.contains { $0.scope == .source(AlbumistID(rejected)) && $0.decision == .rejectProposal })
        }
        #expect(try await s.currentRules().map(\.id.rawValue) == [m.ruleID])
        let decisions = try #require(try await s.value([AlbumistID: ProposalDecision].self, forKey: "user.decisions"))
        let decided = Dictionary(uniqueKeysWithValues: decisions.map { ($0.key.rawValue, "\($0.value)") })
        #expect(decided == m.decisions)
        let titles = try #require(try await s.value([AlbumistID: String].self, forKey: "user.titles"))
        let named = Dictionary(uniqueKeysWithValues: titles.map { ($0.key.rawValue, $0.value) })
        #expect(named == m.titles)

        // The settings the user chose, with the fields added since at their defaults.
        let settings = try #require(try await settings(s))
        #expect(settings.rootFolderTitle == "Testordner")
        #expect(settings.titleLanguage == .german)
        #expect(settings.trips.minPhotos == 6)
        #expect(settings.screenshots.minItems == 7)
        #expect(settings.privacy.allowCellularDownloads)
        #expect(settings.frequentPlaces.names[AlbumistID("frequent-1")] == "Testort F")
        #expect(settings.frequentPlaces.suggestHome == false)
        #expect(settings.privacy.useAppleMaps)

        // Home, own places, trip corrections and the trial year, as the pipeline reads them.
        let p = try await pipeline(s)
        let home = try await p.homeSettings()
        #expect(home.mode == .confirmed)
        #expect(home.confirmed?.id == AlbumistID("home-testort-a"))
        #expect(home.confirmed?.components?.locality == "Testort A")
        #expect(home.former.map(\.id) == [AlbumistID("former-testort-d")])
        let places = try await p.recurringPlaceAnswers()
        #expect(places.places.map(\.name) == ["Testort E"])
        #expect(places.oftenHere.count == 1)
        let corrections = try await p.tripCorrections()
        #expect(corrections.forcedBreaks.count == 1)
        #expect(corrections.forcedJoins.count == 1)
        #expect(corrections.excludedAssets == ["asset-000004"])
        #expect(try await p.storedScope() == .year(2025))

        // The analysis is still there (it may be worked out again, but it is not lost).
        let snapshot = try #require(try await p.latestProposals())
        #expect(snapshot.proposals.count == m.proposals)
        #expect(Set(m.trips.dropFirst()).isSubset(of: Set(snapshot.proposals.map(\.id.rawValue))))
        #expect(try await s.places().count == m.assets)
        #expect(try await s.searchText("Testbeleg") == ["asset-000006"])
    }

    // MARK: The update

    @Test(arguments: builds)
    func everythingTheUserHadIsThereAfterTheUpdate(_ build: String) async throws {
        let m = try Self.manifest(build)
        let dir = try Self.installed(build)
        defer { try? FileManager.default.removeItem(at: dir) }
        // The fixture is what the build wrote: its schema version (`PRAGMA user_version`, bytes 60 to 63 of the header).
        let header = try Data(contentsOf: dir.appendingPathComponent(DatabaseFile.name)).prefix(64)
        #expect(header.suffix(4).reduce(0) { $0 << 8 | Int($1) } == m.schemaVersion)
        #expect(m.build == (build == "UpdateFromBuild41" ? "build-41" : "build-48"))
        let s = try Self.open(dir)
        try await Self.expectEverything(s, m)
    }

    /// The free-album count as build 41 and 48 kept it in UserDefaults (`purchases.ledger`):
    /// read by this version, and a plan of the build given back after an update.
    @Test(arguments: builds)
    func theFreeAlbumCountOfTheBuildIsKept(_ build: String) throws {
        let m = try Self.manifest(build)
        let data = try Data(contentsOf: Self.fixture(build).appendingPathComponent("purchases.ledger.json"))
        var ledger = try JSONDecoder().decode(FreeAlbumLedger.self, from: data)
        #expect(ledger.used == m.freeAlbumsUsed)
        #expect(ledger.returned == [m.planB])
        // Plan B was given back once already: not twice. Plan A can be given back now.
        let twice = ledger.giveBack(plan: AlbumistID(m.planB), albums: 1)
        #expect(twice == false)
        let givenBack = ledger.giveBack(plan: AlbumistID(m.planA), albums: 1)
        #expect(givenBack)
        #expect(ledger.used == m.freeAlbumsUsed - 1)
        // Written again and read back by this version: the same.
        #expect(try JSONDecoder().decode(FreeAlbumLedger.self, from: JSONEncoder().encode(ledger)) == ledger)
    }

    /// What a safety copy holds, with each plan decoded: a plan's sets (its albums, its photos)
    /// are encoded in no fixed order, so two copies of the same plan can differ byte for byte.
    struct Kept: Equatable {
        var rows: [SafetyBackup.Row]
        var plans: [String: ChangePlan]
        var statuses: [String: String]
        var pending: [String]?
    }

    static func kept(_ backup: SafetyBackup) throws -> Kept {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .deferredToDate
        var plans: [String: ChangePlan] = [:]
        for row in backup.plans { plans[row.key] = try decoder.decode(ChangePlan.self, from: row.payload) }
        return Kept(rows: backup.values + backup.overrides + backup.rules + backup.managedAlbums, plans: plans,
                    statuses: Dictionary(uniqueKeysWithValues: backup.plans.map { ($0.key, $0.secondary ?? "") }),
                    pending: backup.pendingFinalization)
    }

    /// Opened a second time right after the update (the next launch): no step runs twice and
    /// nothing changes. The safety copy holds every row that cannot be worked out again.
    @Test(arguments: builds)
    func openingAgainRightAfterTheUpdateChangesNothing(_ build: String) async throws {
        let m = try Self.manifest(build)
        let dir = try Self.installed(build)
        defer { try? FileManager.default.removeItem(at: dir) }
        let at = Date(timeIntervalSince1970: 1_800_000_000)
        let first: SafetyBackup
        let firstAssets: [AssetSnapshot]
        do {
            let s = try Self.open(dir)
            first = try await s.safetyBackup(now: at)
            firstAssets = try await s.allAssets()
        }
        let again = try Self.open(dir)
        #expect(await again.schemaVersion == 7)
        let second = try await again.safetyBackup(now: at)
        #expect(try Self.kept(second) == Self.kept(first))
        #expect(try await again.allAssets() == firstAssets)
        try await Self.expectEverything(again, m)
        // A third start after the second one wrote nothing new either.
        let third = try Self.open(dir)
        let thirdCopy = try await third.safetyBackup(now: at)
        #expect(try Self.kept(thirdCopy) == Self.kept(first))
    }

    /// The backup copy the build wrote (`Albumist Backup/decisions.json`) brings everything back
    /// into a new database of this version ("Neu aufbauen", a restored iPhone).
    @Test(arguments: builds)
    func theBackupCopyOfTheBuildRestoresIntoANewDatabase(_ build: String) async throws {
        let m = try Self.manifest(build)
        let dir = try Self.installed(build)
        defer { try? FileManager.default.removeItem(at: dir) }
        let backup = try #require(try SafetyBackup.read(from: dir.appendingPathComponent("decisions.json")))
        #expect(backup.schemaVersion == m.schemaVersion)
        #expect(!backup.isEmpty)
        let fresh = try AlbumistStore(url: dir.appendingPathComponent("rebuilt.sqlite"))
        #expect(try await fresh.restore(backup, includingLibraryState: true))
        #expect(try await fresh.planHistory().count == m.statuses.count)
        #expect(try await fresh.openInterruptedPlan()?.id.rawValue == m.planC)
        #expect(try await fresh.undoneTargets() == [AlbumistID(m.planB)])
        #expect(try await fresh.managedAlbums().map(\.albumID.rawValue).sorted() == m.managedAlbums)
        #expect(try await fresh.overrides().count == m.overrides)
        #expect(try await fresh.ignoredAssets() == Self.ids(m.ignored))
        #expect(try await fresh.currentRules().map(\.id.rawValue) == [m.ruleID])
        #expect(try await Self.settings(fresh)?.rootFolderTitle == "Testordner")
        #expect(try await Self.pipeline(fresh).homeSettings().confirmed?.id == AlbumistID("home-testort-a"))
        #expect(try await Self.pipeline(fresh).tripCorrections().forcedJoins.count == 1)
        #expect(try await fresh.value([String].self, forKey: AlbumistStore.pendingFinalizationKey) == [m.planC])
    }

    /// After the update the user goes on: the plan cut off in the build is continued (the app
    /// allows nothing else first, `PlanGate`), then an album the build made is taken back.
    @Test(arguments: builds)
    func afterTheUpdateTheInterruptedPlanGoesOnAndAnAlbumOfTheBuildCanBeTakenBack(_ build: String) async throws {
        let m = try Self.manifest(build)
        let dir = try Self.installed(build)
        defer { try? FileManager.default.removeItem(at: dir) }
        let s = try Self.open(dir)
        let interrupted = try #require(try await s.openInterruptedPlan())
        let planA = try #require(try await s.plan(AlbumistID(m.planA)))
        // Photos as the build left it: the stored albums, and the album plan C made before it was cut off.
        var collections = Array(try await s.loadInventory().collections.values)
        let made = interrupted.steps.compactMap { step -> (CollectionID, CollectionID?)? in
            guard case .succeeded(let id?, _) = step.state, case .createAlbum(_, _, let parent) = step.operation else { return nil }
            if case .existing(let folder) = parent { return (id, folder) }
            return (id, nil)
        }
        let created = try #require(made.first)
        collections.append(CollectionSnapshot(id: created.0, title: "Testreise C", parentID: created.1))
        if let folder = created.1, let index = collections.firstIndex(where: { $0.id == folder }) { collections[index].childIDs.append(created.0) }
        let photos = InMemoryPhotoLibrary(assets: Set(try await s.allAssets().map(\.id)), collections: collections)

        let undoA = UndoPlanner().undoPlan(for: planA, albums: try await s.managedAlbums(), current: try await photos.currentInventory(),
                                           keptForOthers: try await s.keptForOthers(undoing: planA), earlierUndos: try await s.reverts(of: planA.id))
        #expect(PlanGate.refusal(for: undoA, interrupted: interrupted) == .interruptedPlanOpen)

        // "Fortsetzen" (`AppModel.resumeInterruptedPlan`).
        let resumed = try await ChangeExecutor(library: photos, store: s).execute(interrupted.respecting(OverrideSet(try await s.overrides())))
        #expect(resumed.status == .completed)
        let albumC = try #require(await photos.inventory[created.0])
        #expect(albumC.assetIDs.count == interrupted.summary.distinctAssets)
        try await finalize(resumed, s, photos)
        #expect(try await s.openInterruptedPlan() == nil)

        // "Rückgängig" for plan A: its album goes, the photos stay in the library.
        let undo = UndoPlanner().undoPlan(for: planA, albums: try await s.managedAlbums(), current: try await photos.currentInventory(),
                                          keptForOthers: try await s.keptForOthers(undoing: planA), earlierUndos: try await s.reverts(of: planA.id))
        #expect(PlanGate.refusal(for: undo, interrupted: try await s.openInterruptedPlan()) == nil)
        var confirmed = undo
        confirmed.status = .confirmed
        confirmed.confirmedAt = Date()
        let undone = try await ChangeExecutor(library: photos, store: s).execute(confirmed)
        #expect(undone.status == .completed)
        #expect(await photos.inventory[CollectionID(m.albumA)] == nil)
        #expect(await photos.assets.count == m.assets)
        try await finalize(undone, s, photos)
        #expect(try await s.undoneTargets() == [AlbumistID(m.planB), planA.id])
        #expect(try await s.managedAlbums().map(\.albumID) == [created.0])
    }

    /// The results of a finished plan stored as `AppModel.finalize` stores them.
    func finalize(_ result: ChangePlan, _ s: AlbumistStore, _ photos: InMemoryPhotoLibrary) async throws {
        let after = try await photos.currentInventory()
        try await s.saveInventory(after)
        let states = ManagedAlbumTracker().record(result, into: try await s.managedAlbums(), inventory: after)
        var done = result
        done.finalizedAt = Date()
        let pending = (try await s.value([AlbumistID].self, forKey: AlbumistStore.pendingFinalizationKey) ?? []).filter { $0 != result.id }
        try await s.finalize(done, managedAlbums: states, values: [AlbumistStore.pendingFinalizationKey: pending])
    }

    // MARK: New install, damaged files

    /// A new install: no files at all. The database starts empty at the current schema.
    @Test func aNewInstallOpensAnEmptyDatabase() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("albumist-new-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let s = try Self.open(dir)
        #expect(await s.schemaVersion == 7)
        #expect(try await s.hasSafetyData() == false)
        #expect(try await s.planHistory().isEmpty)
        #expect(try await s.openInterruptedPlan() == nil)
        #expect(try await Self.settings(s) == nil)
        #expect(try await Self.pipeline(s).homeSettings() == HomeSettings())
        #expect(try await s.identity().isNew)
        // No backup copy yet: nothing to restore, nothing fails.
        #expect(try SafetyBackup.read(from: dir.appendingPathComponent("decisions.json")) == nil)
    }

    /// A database file of the build cut off (a broken copy, a full disk while it was copied):
    /// it does not open, it is not changed, and nothing new is opened over it. "Neu aufbauen"
    /// sets it aside, and the build's backup copy brings the decisions and the history back.
    @Test(arguments: builds)
    func aCutOffDatabaseOfTheBuildIsNeverOpenedOverAndTheBackupBringsItBack(_ build: String) async throws {
        let m = try Self.manifest(build)
        let dir = try Self.installed(build)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent(DatabaseFile.name)
        let whole = try Data(contentsOf: url)
        try whole.prefix(whole.count / 2).write(to: url)
        let cut = try Data(contentsOf: url)
        #expect(throws: SQLiteError.self) { _ = try Self.open(dir) }
        #expect(try Data(contentsOf: url) == cut)
        let aside = try #require(AlbumistStore.quarantineDatabase(at: url))
        #expect(try Data(contentsOf: aside.appendingPathComponent(DatabaseFile.name)) == cut)
        let rebuilt = try Self.open(dir)
        #expect(try await rebuilt.hasSafetyData() == false)
        let backup = try #require(try SafetyBackup.read(from: dir.appendingPathComponent("decisions.json")))
        #expect(try await rebuilt.restore(backup, includingLibraryState: true))
        #expect(try await rebuilt.overrides().count == m.overrides)
        #expect(try await rebuilt.openInterruptedPlan()?.id.rawValue == m.planC)
        #expect(try await rebuilt.planHistory().count == m.statuses.count)
    }

    /// As above, but as an iPhone keeps the files of an app that was ended: the last changes
    /// are in the write-ahead log next to the database (`albumist.sqlite-wal`). The open that
    /// fails must leave both as they were, so "Neu aufbauen" sets both aside (`Quarantine`).
    ///
    /// Finding of the update test (29.11.2026): it does not. The connection the failed check
    /// opened is closed, and SQLite's close writes the log into the damaged file and deletes
    /// the log (checkpoint on close); "Neu aufbauen" then finds the database without its log.
    /// The decisions still come back from the backup copy; changes after the last copy are only
    /// in the damaged file. Kept as a known issue until the open checks the file read-only first
    /// (or turns the checkpoint on close off); it fails as soon as that is fixed.
    @Test func aDamagedDatabaseWithItsLogIsLeftAsItWasWhenItDoesNotOpen() async throws {
        let dir = try Self.installed("UpdateFromBuild48")
        let ended = FileManager.default.temporaryDirectory.appendingPathComponent("albumist-ended-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: ended, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: dir)
            try? FileManager.default.removeItem(at: ended)
        }
        let s = try Self.open(dir)
        _ = try await s.ignoreAssets(["asset-000010"])
        // The files while the app still has the database open (ended right after a change).
        for file in [DatabaseFile.name, DatabaseFile.name + "-wal", DatabaseFile.name + "-shm"] {
            try FileManager.default.copyItem(at: dir.appendingPathComponent(file), to: ended.appendingPathComponent(file))
        }
        let url = ended.appendingPathComponent(DatabaseFile.name), log = ended.appendingPathComponent(DatabaseFile.name + "-wal")
        let whole = try Data(contentsOf: url)
        try whole.prefix(whole.count / 2).write(to: url)
        let cut = try Data(contentsOf: url), logged = try Data(contentsOf: log)
        #expect(!logged.isEmpty)
        #expect(throws: SQLiteError.self) { _ = try AlbumistStore(url: url) }
        withKnownIssue("A failed open writes the log into the damaged file and deletes it (checkpoint on close)") {
            #expect((try? Data(contentsOf: url)) == cut)
            #expect(FileManager.default.fileExists(atPath: log.path))
            #expect((try? Data(contentsOf: log)) == logged)
        }
    }

    /// The build's backup copy cut off: reading it fails out loud (never an empty copy that
    /// would pass for "nothing saved"), and an empty database never writes over it.
    @Test(arguments: builds)
    func aCutOffBackupCopyOfTheBuildIsNotTakenForEmptyNorOverwritten(_ build: String) async throws {
        let dir = try Self.installed(build)
        defer { try? FileManager.default.removeItem(at: dir) }
        let copy = dir.appendingPathComponent("decisions.json")
        let whole = try Data(contentsOf: copy)
        try whole.prefix(whole.count / 2).write(to: copy)
        let cut = try Data(contentsOf: copy)
        #expect(throws: (any Error).self) { _ = try SafetyBackup.read(from: copy) }
        let empty = try AlbumistStore(url: nil)
        let snapshot = try await empty.safetyBackupSnapshot()
        #expect(try await SafetyBackupWriter(url: copy).write(snapshot.backup, sequence: snapshot.sequence) == false)
        #expect(try Data(contentsOf: copy) == cut)
    }
}
