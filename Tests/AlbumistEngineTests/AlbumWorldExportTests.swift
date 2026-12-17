import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// A148 G6 (Fable test plan B3, rule F6): the user's own albums and folders in a test world, and one suggestion carried out
/// the way the user picked it in the preview: add it to one of their albums, or make a new album in one of their folders.
/// ChatGPT's worlds (Research `kampagnen/referenz-v2/test_generator_g6_user_albums.py`) say which. Runs only with
/// `ALBUMIST_ALBUMWORLDS_IN` (a folder with `manifest.json`, schema `a148-album-manifest/1`, and `fixtures/<fixture>.json`
/// in `a137-library/1`), `ALBUMIST_ALBUMWORLDS_OUT` and `ALBUMIST_ALBUMWORLDS_APP_COMMIT` set.
///
/// The library reaches the app as in `WorldExportTests` (never its `truth`); the manifest adds what the exchange format
/// has no field for: the names and folders of the user's albums. For every case it writes `<case>.json`
/// (`a148-album-trace/1`): Photos as it is before, at the preview, after carrying the plan out, after a second analysis
/// and after undoing it, the operation the preview showed and what the second analysis would plan. Which rules that keeps
/// says the harness (Research `kampagnen/referenz-v2-swift/alben.py`), not this test. Synthetic data only.
@Suite("Album world export (A148 G6)")
struct AlbumWorldExportTests {
    static let environment = ProcessInfo.processInfo.environment
    static let input = environment["ALBUMIST_ALBUMWORLDS_IN"].map { URL(fileURLWithPath: $0) }
    static let output = environment["ALBUMIST_ALBUMWORLDS_OUT"].map { URL(fileURLWithPath: $0) }

    struct Album: Decodable {
        var title: String
        var folder: String?
        var members: [String]
    }

    /// The user's folders (`[title, parent or null]`) and albums with their names. The library's own `albums` list must
    /// name the same albums with the same photos.
    struct Collections: Decodable {
        var folders: [String: [String?]]
        var albums: [String: Album]
    }

    /// What the user picked for the suggestion that holds exactly `target`: `extend` their album `album`, or `create` a
    /// new album `title` in their folder `folder`.
    struct Selection: Decodable {
        var target: [String]
        var kind: String
        var album: String?
        var title: String?
        var folder: String?
    }

    struct Row: Decodable {
        var `case`: String
        var fixture: String
        var fixtureSha256: String
        var confirmedHome: WorldExportTests.Location?
        var collections: Collections
        var selection: Selection
    }

    struct Manifest: Decodable {
        var schema: String
        var clock: String
        var cases: [Row]
    }

    struct World {
        var settings: OrganizationSettings
        var store: AlbumistStore
        var reader: InMemoryLibraryReader
        var photos: InMemoryPhotoLibrary
        var pipeline: AnalysisPipeline
    }

    /// A case the app cannot be asked: written as `error`, the harness counts it as not measured.
    struct Refused: Error {
        var reason: String
    }

    @Test(.enabled(if: input != nil && output != nil))
    func exportAlbumWorlds() async throws {
        let root = try #require(Self.input), out = try #require(Self.output)
        let commit = try #require(Self.environment["ALBUMIST_ALBUMWORLDS_APP_COMMIT"])
        try #require(commit.count == 40 && commit.allSatisfy(\.isHexDigit), "ALBUMIST_ALBUMWORLDS_APP_COMMIT: a full commit")
        let manifest = try WorldExportTests.decode(Manifest.self, Data(contentsOf: root.appendingPathComponent("manifest.json")))
        try #require(manifest.schema == "a148-album-manifest/1")
        let clock = try #require(ISO8601DateFormatter().date(from: manifest.clock), "clock: an instant like 2026-12-17T00:00:00Z")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        for row in manifest.cases {
            let data = try Data(contentsOf: root.appendingPathComponent("fixtures/\(row.fixture).json"))
            var object: [String: Any]
            do {
                object = try await Self.trace(try WorldExportTests.decode(WorldExportTests.Library.self, data), row: row, clock: clock)
            } catch let refused as Refused {
                object = ["error": refused.reason]
            }
            object["schema"] = "a148-album-trace/1"
            object["data_class"] = "synthetic"
            object["case"] = row.`case`
            object["app_commit"] = commit
            object["fixture_sha256"] = row.fixtureSha256
            let file = out.appendingPathComponent("\(row.case).json")
            try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]).write(to: file, options: .withoutOverwriting)
        }
    }

    /// The user's folders and albums as Photos shows them.
    static func collections(_ c: Collections, library: WorldExportTests.Library) throws -> [CollectionSnapshot] {
        let photos = Set(library.assets.map(\.id))
        let listed = Dictionary(library.albums.map { ($0.id, Set($0.members)) }, uniquingKeysWith: { first, _ in first })
        guard listed.count == library.albums.count, Set(listed.keys) == Set(c.albums.keys) else {
            throw Refused(reason: "the manifest names other albums than the library")
        }
        func children(of id: String) -> [CollectionID] {
            (c.folders.filter { $0.value.count == 2 && $0.value[1] == id }.map(\.key)
                + c.albums.filter { $0.value.folder == id }.map(\.key)).sorted().map { CollectionID($0) }
        }
        var result: [CollectionSnapshot] = []
        for (id, entry) in c.folders.sorted(by: { $0.key < $1.key }) {
            guard entry.count == 2, let title = entry[0], entry[1].map({ c.folders[$0] != nil }) ?? true else {
                throw Refused(reason: "folder \(id): [title, parent or null] with a known parent")
            }
            result.append(CollectionSnapshot(id: CollectionID(id), title: title, kind: .folder, parentID: entry[1].map { CollectionID($0) },
                                             childIDs: children(of: id)))
        }
        for (id, album) in c.albums.sorted(by: { $0.key < $1.key }) {
            guard Set(album.members) == listed[id], album.members.allSatisfy(photos.contains),
                  album.folder.map({ c.folders[$0] != nil }) ?? true else {
                throw Refused(reason: "album \(id): the library's photos and a known folder")
            }
            result.append(CollectionSnapshot(id: CollectionID(id), title: album.title, kind: .userAlbum, parentID: album.folder.map { CollectionID($0) },
                                             assetIDs: Set(album.members.map { AssetID($0) })))
        }
        return result
    }

    /// A fresh store with the library, its albums and folders, and the confirmed home, as `WorldExportTests.observe`.
    static func world(_ library: WorldExportTests.Library, row: Row, clock: Date) async throws -> World {
        guard library.schema == "a137-library/1" else { throw Refused(reason: "library \(library.schema)") }
        let assets: [AssetSnapshot], settings: OrganizationSettings, geocoder: WorldGeocoder
        do {
            assets = try WorldExportTests.assets(library)
            settings = try WorldExportTests.settings(library.settings)
            geocoder = try WorldGeocoder(library)
        } catch let error as WorldExportTests.WorldError {
            throw Refused(reason: error.description)
        }
        let collections = try collections(row.collections, library: library)
        let store = try AlbumistStore(url: nil)
        for override in WorldExportTests.overrides(library) { try await store.addOverride(override) }
        let reader = InMemoryLibraryReader(assets: assets, inventory: CollectionInventory(collections))
        let pipeline = AnalysisPipeline(
            store: store, reader: reader, analyzer: FakeContentAnalyzer(labels: { _ in [] }, text: { _ in "" }),
            geocoder: geocoder, map: DecisionLifecycleTests.map, conditions: FakeConditions(pauseAfterChecks: nil),
            settings: settings, calendar: Fixture.calendar, time: ManualTime().source, batchSize: 200, now: { clock }
        )
        if let home = WorldExportTests.home(row.confirmedHome, assets: assets) { try await pipeline.setHomeSettings(home) }
        let photos = InMemoryPhotoLibrary(assets: Set(assets.map(\.id)), collections: collections)
        return World(settings: settings, store: store, reader: reader, photos: photos, pipeline: pipeline)
    }

    /// The six moments of `a148-album-trace/1`: `before`, `preview`, `approved`, `applied`, `reanalyzed`, `undone`.
    static func trace(_ library: WorldExportTests.Library, row: Row, clock: Date) async throws -> [String: Any] {
        let w = try await world(library, row: row, clock: clock)
        let scope = library.settings.scopeYear.map(OrganizationScope.year)
        guard try await w.pipeline.run(scope: scope).isComplete else { throw Refused(reason: "the first analysis did not finish") }
        let target = Set(row.selection.target.map { AssetID($0) })
        let proposals = try await w.pipeline.latestProposals()?.proposals ?? []
        guard let proposal = proposals.first(where: { $0.assetIDs == target }) else {
            throw Refused(reason: "no suggestion holds exactly the target's photos (\(proposals.count) suggestions)")
        }
        let check = try await ManagedAlbumCheck(store: w.store, library: w.photos).run(access: .full)
        let sha = row.fixtureSha256
        let before = try await moment("before", w, sha)
        let choice = try Self.decision(row.selection, inventory: check.inventory)
        let plan = OrganizationPlanner(rootFolderTitle: w.settings.rootFolderTitle)
            .makePlan(from: [ConfirmedProposal(proposal: proposal, decision: choice)], inventory: check.inventory,
                      overrides: OverrideSet(try await w.store.overrides()))
        var preview = try await moment("preview", w, sha)
        let executed = try await carryOut(plan, in: w)
        let shown = Self.operation(plan, executed: executed, selection: row.selection, inventory: check.inventory)
        preview["operation"] = shown
        preview["conflicts"] = plan.conflicts.map { String(describing: $0) }
        var applied = try await moment("applied", w, sha)
        applied["settled"] = executed.status == .completed
        guard try await w.pipeline.run(scope: scope).isComplete else { throw Refused(reason: "the second analysis did not finish") }
        var again = try await moment("reanalyzed", w, sha)
        let repeated = try await secondPlan(target: target, in: w)
        again["repeat_operations"] = repeated.operations
        again["match_status"] = repeated.match
        again["settled"] = true
        let undone = try await undo(executed, in: w)
        var reverted = try await moment("undone", w, sha)
        reverted["settled"] = undone.status == .completed
        let approved: [String: Any] = ["step": "approved", "fixture_sha256": sha, "operation": shown,
                                       "executed": executed.status == .completed]
        return ["trace": [before, preview, approved, applied, again, reverted], "proposal_kind": String(describing: proposal.kind),
                "proposal_title": proposal.title, "proposal_folder_path": proposal.folderPath]
    }

    /// The user's pick as the preview takes it ("Zu einem Album hinzufügen" or a new album in a folder of theirs).
    static func decision(_ s: Selection, inventory: CollectionInventory) throws -> ProposalDecision {
        switch s.kind {
        case "extend":
            guard let album = s.album, inventory[CollectionID(album)] != nil else { throw Refused(reason: "extend: an album of the user") }
            return .extendExisting(CollectionID(album))
        case "create":
            guard let folderID = s.folder, let folder = inventory[CollectionID(folderID)], folder.kind == .folder,
                  let title = s.title, !title.isEmpty else { throw Refused(reason: "create: a title and a folder of the user") }
            return .createNew(title: title, folderPath: inventory.path(of: folder.id) + [folder.title])
        default:
            throw Refused(reason: "selection \(s.kind)")
        }
    }
}
