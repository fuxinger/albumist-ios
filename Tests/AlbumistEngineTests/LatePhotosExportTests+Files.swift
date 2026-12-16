import Foundation
@testable import AlbumistEngine
import AlbumistCore
import AlbumistTestSupport

/// The files of the late-photos export (A148 F11): what the test writes and what it reads from the harness.
extension LatePhotosExportTests {
    static func value(_ any: Any?) -> Any { any ?? NSNull() }

    /// `fixture/<seed>.json`: every photo and album before the photos arrive, as the lifecycle export writes them.
    static func fixture(_ w: Lifecycle.World, seed: Int) throws -> Data {
        let albums = w.library.albums.map {
            Lifecycle.FixtureAlbum(id: $0.id.rawValue, title: $0.title, members: $0.assetIDs.map(\.rawValue).sorted())
        }
        let settings = ["title_language": "german", "root_folder_title": w.settings.rootFolderTitle, "scope": "all", "calendar": "UTC",
                        "content": "FakeContentAnalyzer without labels or text", "places": "FakeGeocoder, offline world map",
                        "trip_min_photos": "\(w.settings.trips.minPhotos)"]
        let file = Lifecycle.FixtureFile(schema: "a148-late-photo-fixture/1", seed: seed, description: w.library.description,
                                         settings: settings, assets: w.library.assets.sorted { $0.id < $1.id },
                                         albums: albums.sorted { $0.id < $1.id })
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.dateEncodingStrategy = .secondsSince1970
        return try encoder.encode(file) + Data("\n".utf8)
    }

    /// The trip suggestions of an analysis as the contract has them: id, title and photos.
    static func rows(_ snapshot: ProposalSnapshot?) -> Any {
        guard let snapshot else { return NSNull() }
        return snapshot.proposals.filter { $0.kind == .trip }.sorted { $0.id.rawValue < $1.id.rawValue }.map { proposal -> [String: Any] in
            ["id": proposal.id.rawValue, "title": proposal.title, "members": proposal.assetIDs.map(\.rawValue).sorted()]
        }
    }

    /// Photos' albums and folders as the lifecycle contract has them (a folder's path ends with its own title).
    static func inventory(_ inventory: CollectionInventory) -> [String: Any] {
        let albums = inventory.albums.sorted { $0.id.rawValue < $1.id.rawValue }.map { album -> [String: Any] in
            ["id": album.id.rawValue, "title": album.title, "folder": inventory.path(of: album.id),
             "members": album.assetIDs.map(\.rawValue).sorted()]
        }
        let folders = inventory.folders.sorted { $0.id.rawValue < $1.id.rawValue }.map { folder -> [String: Any] in
            ["id": folder.id.rawValue, "path": inventory.path(of: folder.id) + [folder.title]]
        }
        return ["albums": albums, "folders": folders]
    }

    /// A decision as the contract names it, with its album.
    static func action(_ decision: ProposalDecision) -> (name: String, album: String?) {
        switch decision {
        case .extendExisting(let id): return ("extendExisting", id.rawValue)
        case .keepExisting(let id): return ("keepExisting", id.rawValue)
        case .createNew: return ("createNew", nil)
        default: return (String(describing: decision), nil)
        }
    }

    static func facts(_ step: Step) -> [String: Any] {
        ["proposal_id": value(step.proposal?.id.rawValue), "decision": value(step.decision.map { action($0).name }),
         "album_id": value(step.decision.flatMap { action($0).album }), "plan": value(step.plan.map { Lifecycle.facts($0) }),
         "album_check_found_changes": step.foundChanges, "why": step.why]
    }

    /// `picks/<seed>.json`: the generator's trips (their photos), the rule's numbers, the trip chosen, the album made for
    /// it and Photos then. Without a clean trip, or when the first analysis did not finish, the seed is not for F11.
    struct Picks {
        var object: [String: Any]

        init(seed: Int, commit: String, world w: Lifecycle.World, complete: Bool, chosen: Int?, step: Step, album: CollectionID?,
             snapshot: ProposalSnapshot?, inventory: CollectionInventory) {
            var why: [String] = []
            if !complete { why.append("the first analysis did not finish") }
            if chosen == nil { why.append("no clean trip") }
            var made = LatePhotosExportTests.facts(step)
            made["album_id"] = LatePhotosExportTests.value(album?.rawValue)
            if album == nil && step.why.isEmpty { made["why"] = ["no album made"] }
            object = ["schema": "a148-late-photo-picks/1", "data_class": "synthetic", "app_commit": commit, "seed": seed,
                      "library": w.library.description, "analysis_complete": complete,
                      "rule": ["window_seconds": Int(LatePhotosExportTests.window), "trip_gap_seconds": Int(LatePhotosExportTests.tripGap),
                               "month_margin_seconds": Int(LatePhotosExportTests.monthMargin), "min_photos": w.settings.trips.minPhotos],
                      "trips": w.library.trips.map { $0.photos.map(\.rawValue) }, "chosen": LatePhotosExportTests.value(chosen),
                      "unsupported": why, "made": why.isEmpty ? made : NSNull(),
                      "baseline_proposals": LatePhotosExportTests.rows(snapshot),
                      "before_inventory": LatePhotosExportTests.inventory(inventory)]
        }

        func json() throws -> Data { try Lifecycle.data(object) }
    }

    static func object(_ data: Data, _ what: String) throws -> [String: Any] {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Lifecycle.ExportError.stopped("\(what) is not a JSON object")
        }
        return object
    }

    static func hash(_ any: Any?, _ what: String) throws -> String {
        guard let text = any as? String, text.count == 64, text.allSatisfy({ $0.isHexDigit && !$0.isUppercase }) else {
            throw Lifecycle.ExportError.stopped("\(what) is not a SHA-256")
        }
        return text
    }

    /// `pins/<seed>.json` from the harness: the SHA-256 of the photos before and after and of the plan.
    struct LatePins {
        var before: String
        var after: String
        var plan: String

        init(_ data: Data) throws {
            let object = try LatePhotosExportTests.object(data, "the pins")
            before = try LatePhotosExportTests.hash(object["before_fixture_sha256"], "before_fixture_sha256")
            after = try LatePhotosExportTests.hash(object["after_fixture_sha256"], "after_fixture_sha256")
            plan = try LatePhotosExportTests.hash(object["plan_sha256"], "plan_sha256")
        }
    }

    /// `plan/<seed>.json` (`a148-late-photo-plan/1`), written by the harness.
    struct LatePlan {
        var appCommit: String
        var before: String
        var after: String
        var baseline: [String]
        var original: [String: Int]
        var lateTimes: [String: Int]
        var albumID: String
        var late: Set<AssetID> { Set(lateTimes.keys.map { AssetID($0) }) }

        init(_ data: Data) throws {
            let object = try LatePhotosExportTests.object(data, "the plan")
            guard object["schema"] as? String == "a148-late-photo-plan/1", let appCommit = object["app_commit"] as? String,
                  let baseline = object["baseline_asset_ids"] as? [String], let original = object["original_times"] as? [String: Int],
                  let lateTimes = object["late_times"] as? [String: Int], let albumID = object["album_id"] as? String else {
                throw Lifecycle.ExportError.stopped("the plan is not a148-late-photo-plan/1")
            }
            (self.appCommit, self.baseline, self.original, self.lateTimes, self.albumID) = (appCommit, baseline, original, lateTimes, albumID)
            before = try LatePhotosExportTests.hash(object["before_fixture_sha256"], "before_fixture_sha256")
            after = try LatePhotosExportTests.hash(object["after_fixture_sha256"], "after_fixture_sha256")
        }
    }

    struct AfterFile: Decodable {
        var assets: [AssetSnapshot]
    }

    /// `after/<seed>.json` from the harness: every photo before, unchanged, and exactly the planned ones at their times.
    struct Arrivals {
        var late: [AssetSnapshot]

        init(_ data: Data, plan: LatePlan, before: [AssetSnapshot]) throws {
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            decoder.dateDecodingStrategy = .secondsSince1970
            let assets = try decoder.decode(AfterFile.self, from: data).assets
            let late = assets.filter { plan.late.contains($0.id) }
            let times = Dictionary(late.compactMap { asset in
                asset.creationDate.map { (asset.id.rawValue, Int(($0.timeIntervalSince1970 * 1_000_000).rounded())) }
            }, uniquingKeysWith: { first, _ in first })
            guard Set(assets.filter { !plan.late.contains($0.id) }) == Set(before), assets.count == before.count + plan.late.count,
                  late.count == plan.late.count, times == plan.lateTimes else {
                throw Lifecycle.ExportError.stopped("the photos after are not the photos before and exactly the planned ones")
            }
            self.late = late.sorted { $0.id < $1.id }
        }
    }

    /// `trace/<seed>.json` (`a148-late-photo-trace/1`): the trip suggestions before and after the photos arrived, the
    /// decision "Übernehmen" gave, Photos before the photos arrived and after that decision was carried out.
    struct Trace {
        var commit: String
        var pins: LatePins
        var first: ProposalSnapshot
        var second: ProposalSnapshot
        var taken: Step
        var before: CollectionInventory
        var after: CollectionInventory?

        func json() throws -> Data {
            var recommendation: Any = NSNull()
            if let proposal = taken.proposal, let decision = taken.decision {
                let action = LatePhotosExportTests.action(decision)
                recommendation = ["proposal_id": proposal.id.rawValue, "action": action.name, "album_id": LatePhotosExportTests.value(action.album)]
            }
            return try Lifecycle.data([
                "schema": "a148-late-photo-trace/1", "data_class": "synthetic", "app_commit": commit, "plan_sha256": pins.plan,
                "before_fixture_sha256": pins.before, "after_fixture_sha256": pins.after,
                "baseline_proposals": LatePhotosExportTests.rows(first), "reanalyzed_proposals": LatePhotosExportTests.rows(second),
                "recommendation": recommendation, "before_inventory": LatePhotosExportTests.inventory(before),
                "after_inventory": LatePhotosExportTests.value(after.map { LatePhotosExportTests.inventory($0) }),
            ])
        }
    }

    /// `evidence/<seed>.json`: what the run did, for the harness to set the flags from (it decides them, not this test).
    struct Evidence {
        var seed: Int
        var commit: String
        var world: Lifecycle.World
        var complete: [Bool]
        var made: Step
        var taken: Step
        var arriving: Arrivals
        /// The trip's photos and the ones that arrived: none of them may sit in a trip suggestion only as optional.
        var wanted: Set<AssetID>

        func json(first: ProposalSnapshot, second: ProposalSnapshot) async throws -> Data {
            let trips = { (snapshot: ProposalSnapshot) in snapshot.proposals.filter { $0.kind == .trip } }
            let optional = { (snapshot: ProposalSnapshot) in
                trips(snapshot).flatMap { $0.optionalAssetIDs.intersection(wanted) }.map(\.rawValue).sorted()
            }
            let history = try await world.store.planHistory(limit: 50)
            return try Lifecycle.data([
                "schema": "a148-late-photo-evidence/1", "data_class": "synthetic", "app_commit": commit, "seed": seed,
                "library": world.library.description, "analyses_complete": complete,
                "made": LatePhotosExportTests.facts(made), "taken": LatePhotosExportTests.facts(taken),
                "taken_sources": taken.plan.map { Lifecycle.changedSources($0).map(\.rawValue).sorted() } ?? [],
                "arrived": arriving.late.map(\.id.rawValue), "photos_known": await world.photos.assets.count,
                "trip_suggestions": ["first": trips(first).count, "second": trips(second).count,
                                     "first_with_optional": trips(first).filter { !$0.optionalAssetIDs.isEmpty }.count,
                                     "second_with_optional": trips(second).filter { !$0.optionalAssetIDs.isEmpty }.count],
                "optional_in_trip": ["first": optional(first), "second": optional(second)],
                "history": history.map { Lifecycle.facts($0) }, "interrupted_plan_open": try await world.store.openInterruptedPlan() != nil,
                "overrides": try await world.store.overrides().count,
                "settings": ["title_language": "german", "root_folder_title": world.settings.rootFolderTitle,
                             "trip_min_photos": world.settings.trips.minPhotos],
            ])
        }
    }
}
