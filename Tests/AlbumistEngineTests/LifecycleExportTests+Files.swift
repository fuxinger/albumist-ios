import Foundation
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// The files of `LifecycleExportTests` in the formats of ChatGPT's contract (Research `LIFECYCLE-COMPARE.md`).
/// Keys and IDs sorted, `null` only where the contract wants it (the ID of an album not created yet).
extension LifecycleExportTests {
    static let options: JSONSerialization.WritingOptions = [.sortedKeys, .withoutEscapingSlashes]

    static func data(_ object: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: object, options: options) + Data("\n".utf8)
    }

    /// A decision as the contract writes it: `create` (a new album, its ID unknown before) or `extend` (an album that
    /// exists). Anything else is named as it is, and the seed is not compared.
    struct Action: Equatable {
        var proposal: String
        var op: String
        var album: String?

        static func of(_ picks: [ConfirmedProposal]) -> [Action] {
            picks.map { pick in
                let id = pick.proposal.id.rawValue
                return switch pick.decision {
                case .createNew(nil, nil): Action(proposal: id, op: "create", album: nil)
                case .extendExisting(let album): Action(proposal: id, op: "extend", album: album.rawValue)
                default: Action(proposal: id, op: "\(pick.decision)", album: nil)
                }
            }.sorted { $0.proposal < $1.proposal }
        }

        var json: [String: Any] { ["proposal_id": proposal, "op": op, "album_id": album.map { $0 as Any } ?? NSNull()] }
    }

    /// `a148-lifecycle-fixture/1`: every synthetic photo as the app reads it, the user's albums and the settings. Its
    /// bytes are pinned; the run phase makes them again and compares.
    struct FixtureFile: Encodable {
        var schema = "a148-lifecycle-fixture/1"
        var dataClass = "synthetic"
        var seed: Int
        var generator = "RandomLibraryTests.library(seed:)"
        var description: String
        var settings: [String: String]
        var assets: [AssetSnapshot]
        var albums: [FixtureAlbum]
    }

    struct FixtureAlbum: Encodable {
        var id: String
        var title: String
        var members: [String]
    }

    static func fixture(_ w: World, seed: Int) throws -> Data {
        let albums = w.library.albums.map { FixtureAlbum(id: $0.id.rawValue, title: $0.title, members: $0.assetIDs.map(\.rawValue).sorted()) }
        let settings = ["title_language": "german", "root_folder_title": w.settings.rootFolderTitle, "scope": "all", "calendar": "UTC",
                        "content": "FakeContentAnalyzer without labels or text", "places": "FakeGeocoder, offline world map"]
        let file = FixtureFile(seed: seed, description: w.library.description, settings: settings,
                               assets: w.library.assets.sorted { $0.id < $1.id }, albums: albums.sorted { $0.id < $1.id })
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.dateEncodingStrategy = .secondsSince1970
        return try encoder.encode(file) + Data("\n".utf8)
    }

    /// `picks/<seed>.json`: what the plan phase found, for the harness to write the plan from, and why a seed cannot be
    /// compared under the first contract (no action, two actions on one album, a decision it does not know, a plan the
    /// app itself would not let run).
    struct Picks {
        var object: [String: Any]

        init(seed: Int, commit: String, world: World, stage: Stage, complete: Bool) {
            let actions = Action.of(stage.picks)
            var why: [String] = []
            if !complete { why.append("the first analysis did not finish") }
            if actions.isEmpty { why.append("no suggestion to apply unseen") }
            let extended = actions.compactMap(\.album)
            if Set(extended).count != extended.count { why.append("two suggestions extend one album") }
            why += actions.filter { !["create", "extend"].contains($0.op) }.map { "decision \($0.op)" }
            let blocking = stage.plan.conflicts.filter(\.isBlocking)
            if !blocking.isEmpty { why.append("the plan has blocking conflicts: \(blocking)") }
            object = ["schema": "a148-lifecycle-picks/1", "data_class": "synthetic", "app_commit": commit, "seed": seed,
                      "asset_ids": world.library.assets.map(\.id.rawValue).sorted(), "actions": actions.map(\.json), "unsupported": why,
                      "safe_open": stage.safeOpen, "starter_limit": StartPage.starterSetMaximum, "plan_steps": stage.plan.steps.count,
                      "analysis_complete": complete, "library": world.library.description]
        }

        func json() throws -> Data { try LifecycleExportTests.data(object) }
    }

    /// `pins/<seed>.json` from the harness: the SHA-256 of the fixture and of the plan, taken before the run phase.
    struct Pins {
        var fixture: String
        var plan: String

        init(_ data: Data) throws {
            let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            guard let fixture = object?["fixture_sha256"] as? String, let plan = object?["plan_sha256"] as? String,
                  [fixture, plan].allSatisfy({ $0.count == 64 && $0.allSatisfy(\.isHexDigit) }) else {
                throw ExportError.stopped("pins: fixture_sha256 and plan_sha256, 64 hex digits each")
            }
            self.fixture = fixture
            self.plan = plan
        }
    }

    /// `plan/<seed>.json` (`a148-lifecycle-plan/1`) as the harness wrote it.
    struct PinnedPlan {
        var appCommit: String
        var fixtureSha256: String
        var assetIDs: [String]
        var actions: [Action]

        init(_ data: Data) throws {
            guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  object["schema"] as? String == "a148-lifecycle-plan/1", let commit = object["app_commit"] as? String,
                  let fixture = object["fixture_sha256"] as? String, let assets = object["asset_ids"] as? [String],
                  let rows = object["actions"] as? [[String: Any]] else {
                throw ExportError.stopped("plan: not a148-lifecycle-plan/1")
            }
            appCommit = commit
            fixtureSha256 = fixture
            assetIDs = assets.sorted()
            actions = try rows.map { row in
                guard let proposal = row["proposal_id"] as? String, let op = row["op"] as? String else {
                    throw ExportError.stopped("plan: an action without proposal_id or op")
                }
                return Action(proposal: proposal, op: op, album: row["album_id"] as? String)
            }.sorted { $0.proposal < $1.proposal }
        }
    }

    /// One moment of `a148-lifecycle-trace/1`. Albums and folders are Photos as it is, with the path of their folders;
    /// a suggestion's folder is where the app's planner puts it (`[root] + folderPath`, no root in the app); the ring
    /// is `OrganizationStatusResolver.Progress` (library = all photos, partial = partially, unsorted = unorganized,
    /// open = pending, outside = outside the main areas) with the list "Sortiert" as `fully_ids`.
    static func snapshot(_ stage: Stage, root: String) -> [String: Any] {
        let inventory = stage.inventory
        let albums: [[String: Any]] = inventory.albums.map { album in
            ["id": album.id.rawValue, "title": album.title, "folder": inventory.path(of: album.id),
             "members": album.assetIDs.map(\.rawValue).sorted()]
        }
        let folders: [[String: Any]] = inventory.folders.map { ["id": $0.id.rawValue, "path": inventory.path(of: $0.id) + [$0.title]] }
        let base = root.isEmpty ? [] : [root]
        let proposals: [[String: Any]] = (stage.snapshot?.proposals ?? []).sorted { $0.id.rawValue < $1.id.rawValue }.map { proposal in
            ["id": proposal.id.rawValue, "title": proposal.title, "folder": base + proposal.folderPath,
             "kind": String(describing: proposal.kind).replacingOccurrences(of: "AlbumistCore.", with: ""),
             "members": proposal.assetIDs.map(\.rawValue).sorted()]
        }
        let p = stage.progress
        let ring: [String: Any] = ["library": p.allPhotos, "total": p.total, "fully": p.fully, "partial": p.partially,
                                   "unsorted": p.unorganized, "open": p.pending, "outside": p.outsideMainAreas, "ignored": p.ignored,
                                   "excluded": p.excluded, "fully_ids": stage.sorted.map(\.rawValue).sorted()]
        return ["albums": albums, "folders": folders, "proposals": proposals, "ring": ring,
                "pending_safe_ids": stage.picks.map(\.proposal.id.rawValue).sorted(),
                "remembered_album_ids": stage.remembered.map(\.albumID.rawValue).sorted()]
    }

    struct Trace {
        var commit: String
        var pins: Pins
        var stages: [(String, Stage)]
        var root: String

        func json() throws -> Data {
            var snapshots: [String: Any] = [:]
            for (name, stage) in stages { snapshots[name] = LifecycleExportTests.snapshot(stage, root: root) }
            return try LifecycleExportTests.data([
                "schema": "a148-lifecycle-trace/1", "data_class": "synthetic", "app_commit": commit,
                "fixture_sha256": pins.fixture, "plan_sha256": pins.plan, "snapshots": snapshots,
            ])
        }
    }

    /// How a plan ended: its status and its steps.
    static func facts(_ plan: ChangePlan) -> [String: Any] {
        var counts = ["succeeded": 0, "failed": 0, "skipped": 0, "unfinished": 0]
        for step in plan.steps {
            switch step.state {
            case .succeeded: counts["succeeded", default: 0] += 1
            case .failed: counts["failed", default: 0] += 1
            case .skipped: counts["skipped", default: 0] += 1
            default: counts["unfinished", default: 0] += 1
            }
        }
        return ["status": "\(plan.status)", "steps": plan.steps.count, "states": counts, "conflicts": plan.conflicts.count,
                "finalized": plan.finalizedAt != nil, "id": plan.id.rawValue, "reverts": plan.reverts.map { $0.rawValue as Any } ?? NSNull()]
    }

    /// `evidence/<seed>.json`: what the run did, for the harness to set the context's flags from (it decides them, not
    /// this test): each analysis ran to its end, both plans ended and were finalized, the album check found nothing the
    /// user changed, no override, nothing but the two plans in the history, no plan cut off, no photo created or removed.
    struct Evidence {
        var seed: Int
        var commit: String
        var world: World
        var complete: [Bool]
        var plans: (applied: ChangePlan, undone: ChangePlan)
        var stages: [(String, Stage)]

        func json() async throws -> Data {
            let history = try await world.store.planHistory(limit: 50)
            let interrupted = try await world.store.openInterruptedPlan()
            let photos = await world.photos.assets
            var moments: [String: Any] = [:]
            for (name, stage) in stages {
                moments[name] = ["album_check_found_changes": stage.foundChanges, "overrides": stage.overrides,
                                 "safe_open": stage.safeOpen, "planned_changes": stage.picks.count, "plan_steps": stage.plan.steps.count]
            }
            return try LifecycleExportTests.data([
                "schema": "a148-lifecycle-evidence/1", "data_class": "synthetic", "app_commit": commit, "seed": seed,
                "library": world.library.description, "analyses_complete": complete,
                "apply": LifecycleExportTests.facts(plans.applied), "undo": LifecycleExportTests.facts(plans.undone),
                "history": history.map { LifecycleExportTests.facts($0) }, "interrupted_plan_open": interrupted != nil,
                "photos_unchanged": photos == Set(world.library.assets.map(\.id)), "stages": moments,
            ])
        }
    }
}
