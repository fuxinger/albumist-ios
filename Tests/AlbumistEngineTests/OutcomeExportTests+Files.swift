import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistTestSupport

/// A148 F5 to F10: the files of the outcome export, in the contract's form (`OUTCOME-COMPARE.md`).
extension OutcomeExportTests {
    /// The settings every side runs with; the right side of `timezone` changes only the iPhone's zone (its way says
    /// which).
    static let settings = ["title_language": "german", "root_folder_title": "", "scope": "all", "calendar": "UTC",
                           "content": "FakeContentAnalyzer without labels or text", "places": "FakeGeocoder, offline world map"]

    /// `fixture/<seed>.json`: the library once for all its ways, photos and albums sorted by id.
    static func fixture(_ library: Library, seed: Int) throws -> Data {
        let albums = library.albums.map {
            Lifecycle.FixtureAlbum(id: $0.id.rawValue, title: $0.title, members: $0.assetIDs.map(\.rawValue).sorted())
        }
        let file = Lifecycle.FixtureFile(schema: "a148-outcome-fixture/1", seed: seed, description: library.description, settings: settings,
                                         assets: library.assets.sorted { $0.id < $1.id }, albums: albums.sorted { $0.id < $1.id })
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.dateEncodingStrategy = .secondsSince1970
        return try encoder.encode(file) + Data("\n".utf8)
    }

    /// The harness's pins of one way: the hashes Swift cannot make here (no SHA-256 on Linux) and only carries into
    /// the observations; the harness checks them against the files.
    struct Pins {
        let plan: String
        let finalInput: String
        let way: String

        init(_ data: Data) throws {
            let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: String])
            plan = try #require(object["plan_sha256"])
            finalInput = try #require(object["final_input_sha256"])
            way = try #require(object["way_sha256"])
            let hex = Set("0123456789abcdef")
            try #require(object.count == 3 && [plan, finalInput, way].allSatisfy { $0.count == 64 && $0.allSatisfy(hex.contains) })
        }

        /// The harness's plan is the contract's for this commit and mode, the pinned library and every photo of it.
        func fit(plan data: Data, mode: Mode, commit: String, library: Library) throws -> Bool {
            guard let plan = try JSONSerialization.jsonObject(with: data) as? [String: Any], plan.count == 6 else { return false }
            return plan["schema"] as? String == "a148-outcome-plan/1" && plan["data_class"] as? String == "synthetic"
                && plan["app_commit"] as? String == commit && plan["mode"] as? String == mode.rawValue
                && plan["final_input_sha256"] as? String == finalInput
                && plan["asset_ids"] as? [String] == library.assets.map(\.id.rawValue).sorted()
        }
    }

    /// `left/` and `right/`: the side's suggestions after its last run, in full; `null` when that run did not end.
    static func observation(_ side: Side, pins: Pins, commit: String) throws -> Data {
        var snapshot: Any = NSNull()
        if let shown = side.snapshot, side.runs.last?.complete == true {
            snapshot = [
                "open": try shown.proposals.map(row), "dismissed": try shown.dismissed.map(row),
                "withheld": try shown.withheld.map(row), "standins": shown.standIns.map(standIn),
                "matches": try shown.matches.sorted { $0.key.rawValue < $1.key.rawValue }.map { try match($0.key, $0.value) },
            ] as [String: Any]
        }
        let object: [String: Any] = ["schema": "a148-outcome-observation/1", "data_class": "synthetic", "app_commit": commit,
                                     "final_input_sha256": pins.finalInput, "plan_sha256": pins.plan, "snapshot": snapshot]
        return try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
    }

    /// A suggestion in full: its kind with its values, name, folder, photos, and what the app says about it.
    static func row(_ proposal: AlbumProposal) throws -> [String: Any] {
        let details: [String: Any] = [
            "reliability": "\(proposal.reliability)", "reasons": try proposal.reasons.map(structured),
            "date_range": proposal.dateRange.map { [micros($0.start), micros($0.end)] as Any } ?? NSNull(),
            "place_keys": try proposal.placeKeys.map(structured), "cover": proposal.coverAssetID?.rawValue as Any? ?? NSNull(),
            "sensitive": proposal.isSensitive, "requires_name": proposal.requiresUserName,
            "made_of_trips": proposal.madeOfTrips as Any? ?? NSNull(),
        ]
        return ["id": proposal.id.rawValue, "kind": try text(proposal.kind), "title": proposal.title, "folder": proposal.folderPath,
                "members": proposal.assetIDs.map(\.rawValue).sorted(), "optional": proposal.optionalAssetIDs.map(\.rawValue).sorted(),
                "details": details]
    }

    static func standIn(_ standIn: StandIn) -> [String: Any] {
        ["suggestion": standIn.suggestion.rawValue, "area": standIn.area.rawValue, "reason": standIn.reason.rawValue,
         "members": standIn.assetIDs.map(\.rawValue).sorted(), "dropped": standIn.dropped?.rawValue as Any? ?? NSNull()]
    }

    static func match(_ proposal: AlbumistID, _ match: MatchResult) throws -> [String: Any] {
        ["proposal": proposal.rawValue, "content": [
            "status": match.status.rawValue, "best": try match.best.map(structured) ?? NSNull(),
            "alternatives": try match.alternatives.map(structured), "same_name_albums": match.sameNameAlbums.map(\.rawValue),
            "reasons": try match.reasons.map(structured),
        ] as [String: Any]]
    }

    /// The app's own coded form of a value (`Codable`), keys sorted, times in microseconds since 1970.
    static func structured<Value: Encodable>(_ value: Value) throws -> Any {
        try JSONSerialization.jsonObject(with: try encoder.encode(value), options: [.fragmentsAllowed])
    }

    /// The same as one line of text (the contract's `kind` is a string).
    static func text<Value: Encodable>(_ value: Value) throws -> String {
        try #require(String(bytes: try encoder.encode(value), encoding: .utf8))
    }

    static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(micros(date))
        }
        return encoder
    }

    /// `evidence/`: what the harness needs for the context's flags, side by side; the photos and albums each side
    /// ended with, its settings and the user's state, and every run.
    /// `settings_equal`: both sides' settings by the app's own `==`. Their JSON alone cannot say it: a `Set` is written
    /// in the order of its storage, which differs between two settings with the same values.
    static func evidence(_ way: Way, left: Side, right: Side) async throws -> Data {
        let settingsEqual = await left.analysis.pipeline.settings == right.analysis.pipeline.settings
        let object: [String: Any] = ["schema": "a148-outcome-evidence/1", "data_class": "synthetic", "app_commit": way.appCommit,
                                     "seed": way.seed, "mode": way.mode.rawValue, "settings_equal": settingsEqual,
                                     "left": try await facts(left), "right": try await facts(right)]
        return try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
    }

    static func facts(_ side: Side) async throws -> [String: Any] {
        let analysis = side.analysis
        let photos = await analysis.reader.assets.map(\.id.rawValue).sorted()
        let albums = await analysis.reader.inventory.albums.map { album -> [String: Any] in
            ["id": album.id.rawValue, "members": album.assetIDs.map(\.rawValue).sorted()]
        }
        let user: [String: Int] = ["overrides": try await analysis.store.overrides().count,
                                   "rules": try await analysis.store.currentRules().count,
                                   "ignored": try await analysis.store.ignoredAssets().count,
                                   "managed_albums": try await analysis.store.managedAlbums().count,
                                   "plans": try await analysis.store.planHistory().count]
        return ["zone": side.zone, "settings": try structured(await analysis.pipeline.settings), "user": user,
                "geocoder": "FakeGeocoder", "content": "FakeContentAnalyzer without labels or text",
                "runs": side.runs.map(\.object), "final_photos": photos,
                "final_albums": albums.sorted { ($0["id"] as? String ?? "") < ($1["id"] as? String ?? "") }]
    }
}
