import Foundation
import Testing
import AlbumistCore
import AlbumistTestSupport

/// A148: the app's trip detection over ChatGPT's boundary panel (Research `kampagnen/referenz-v2/PANEL-R4.md`, input
/// `a141-boundary-input/1`) and its seedable variants (`r4_variants.py`). Runs only with `ALBUMIST_BOUNDARY_PANEL` (the
/// panel's folder), `ALBUMIST_BOUNDARY_OUT` and `ALBUMIST_BOUNDARY_APP_COMMIT` set. It reads `manifest.json`, `input/`
/// and `actions/` only, never `reference/` or `truth/`, and writes for every case `<case>.json`
/// (`a148-core-observation/1`): the trips of the detection as lists of their photos with a place, and the photos it
/// counts as at home. Suggestions stay `null` (not measured): the panel's targets for suggestions need R2, which the
/// app does not have yet. Whether the run used the right build, input and clock says the harness (its `contexts/`), not
/// this test. Synthetic data only.
@Suite("Boundary panel export (A148)")
struct BoundaryPanelExportTests {
    static let environment = ProcessInfo.processInfo.environment
    static let panel = environment["ALBUMIST_BOUNDARY_PANEL"]
    static let output = environment["ALBUMIST_BOUNDARY_OUT"]

    /// One case of the manifest: its name and the SHA-256 of its reference file, which the export names, never reads.
    struct Row: Decodable {
        var name: String
        var fixtureSha256: String

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: RowKey.self)
            name = try container.decode(String.self, forKey: .name)
            fixtureSha256 = try container.decode(String.self, forKey: .fixtureSha256)
        }
    }

    enum RowKey: String, CodingKey { case name = "case", fixtureSha256 }

    struct Manifest: Decodable {
        var schema: String
        var cases: [Row]
    }

    struct Location: Decodable {
        var lat: Double
        var lon: Double
        var city: String?
        var country: String?
    }

    struct Asset: Decodable {
        var id: String
        var kind: String
        var subtypes: [String]
        var capturedAt: String?
        var location: Location?
        var ignored: Bool
        var excluded: Bool
    }

    struct Input: Decodable {
        var schema: String
        var assets: [Asset]
        var burstIds: [String: String?]
    }

    struct Actions: Decodable {
        var schema: String
        var confirmedHomeLocations: [Location]
    }

    enum PanelError: Error, CustomStringConvertible {
        case unsupported(String)
        var description: String {
            switch self {
            case .unsupported(let what): "not supported by this export: \(what)"
            }
        }
    }

    static func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(type, from: data)
    }

    @Test(.enabled(if: panel != nil && output != nil))
    func exportPanel() throws {
        let root = URL(fileURLWithPath: try #require(Self.panel))
        let out = URL(fileURLWithPath: try #require(Self.output))
        let commit = try #require(Self.environment["ALBUMIST_BOUNDARY_APP_COMMIT"])
        try #require(commit.count == 40 && commit.allSatisfy(\.isHexDigit), "ALBUMIST_BOUNDARY_APP_COMMIT: a full commit")
        let manifest = try Self.decode(Manifest.self, Data(contentsOf: root.appendingPathComponent("manifest.json")))
        try #require(["a141-boundary-manifest/1", "a141-variant-manifest/1"].contains(manifest.schema))
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        // A case the export cannot give the app gets no file (the comparison counts it as missing); the others still do.
        var refused: [String] = []
        for row in manifest.cases {
            let input = try Self.decode(Input.self, Data(contentsOf: root.appendingPathComponent("input/\(row.name).json")))
            let actions = try Self.decode(Actions.self, Data(contentsOf: root.appendingPathComponent("actions/\(row.name).json")))
            do {
                let observation = try Self.observation(input, actions, commit: commit, fixture: row.fixtureSha256)
                try observation.write(to: out.appendingPathComponent("\(row.name).json"))
            } catch let error as PanelError {
                refused.append("\(row.name): \(error)")
            }
        }
        #expect(refused.isEmpty, "cases without an export: \(refused.joined(separator: "; "))")
    }

    /// The photos as the app reads them. Every field the panel sets is used or refused, never dropped quietly.
    static func assets(_ input: Input) throws -> [AssetSnapshot] {
        guard input.schema == "a141-boundary-input/1" else { throw PanelError.unsupported("input \(input.schema)") }
        let instants = ISO8601DateFormatter()
        return try input.assets.map { asset in
            guard !asset.ignored, !asset.excluded else { throw PanelError.unsupported("ignored or excluded photo \(asset.id)") }
            var subtypes: MediaSubtypes = []
            for subtype in asset.subtypes {
                switch subtype {
                case "screenshot": subtypes.insert(.screenshot)
                case "live": subtypes.insert(.livePhoto)
                default: throw PanelError.unsupported("subtype \(subtype)")
                }
            }
            let kinds: [String: MediaKind] = ["photo": .image, "video": .video]
            guard let kind = kinds[asset.kind] else { throw PanelError.unsupported("kind \(asset.kind)") }
            var date: Date?
            if let text = asset.capturedAt {
                guard let instant = instants.date(from: text) else { throw PanelError.unsupported("time \(text)") }
                date = instant
            }
            return AssetSnapshot(
                id: AssetID(asset.id), kind: kind, subtypes: subtypes, creationDate: date,
                location: asset.location.map { GeoCoordinate(latitude: $0.lat, longitude: $0.lon) },
                pixelWidth: 4_032, pixelHeight: 3_024, burstIdentifier: input.burstIds[asset.id] ?? nil
            )
        }
    }

    /// The home the user set in „Dein Zuhause“: the panel's confirmed home, held since the day of the first photo
    /// („Seit wann wohnst du dort?“), so it decides for every photo. Without one the app's own detection decides.
    static func home(_ actions: Actions, assets: [AssetSnapshot]) throws -> HomeSettings {
        guard actions.schema == "a141-boundary-actions/1" else { throw PanelError.unsupported("actions \(actions.schema)") }
        guard let place = actions.confirmedHomeLocations.first else { return HomeSettings() }
        guard actions.confirmedHomeLocations.count == 1 else { throw PanelError.unsupported("more than one confirmed home") }
        let first = assets.compactMap(\.creationDate).min().map { Fixture.calendar.startOfDay(for: $0) }
        let confirmed = HomePlace(id: AlbumistID("s-confirmed-home"), center: GeoCoordinate(latitude: place.lat, longitude: place.lon),
                                  components: PlaceComponents(country: place.country, locality: place.city))
        return HomeSettings(mode: .confirmed, confirmed: confirmed, confirmedFrom: first)
    }

    /// What the detection found, as `a148-core-observation/1`. The clock is UTC, the panel's frame for the home.
    static func observation(_ input: Input, _ actions: Actions, commit: String, fixture: String) throws -> Observation {
        let assets = try assets(input)
        let analysis = TripDetector(calendar: Fixture.calendar).analyse(in: assets, home: try home(actions, assets: assets))
        let trips = analysis.trips.map { $0.geotaggedAssetIDs.map(\.rawValue).sorted() }
        return Observation(appCommit: commit, fixture: fixture, coreTrips: trips.sorted { $0.lexicographicallyPrecedes($1) },
                           homeIDs: analysis.atHome.map(\.rawValue).sorted())
    }

    struct Observation: Equatable {
        var appCommit: String
        var fixture: String
        var coreTrips: [[String]]
        var homeIDs: [String]

        /// Keys sorted, suggestions `null` (not measured, unlike `[]`, measured and empty).
        func json() throws -> Data {
            let object: [String: Any] = [
                "schema": "a148-core-observation/1", "data_class": "synthetic", "app_commit": appCommit,
                "fixture_sha256": fixture, "core_trips": coreTrips, "home_ids": homeIDs,
                "trip_proposals": NSNull(), "place_proposals": NSNull(),
            ]
            return try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        }

        func write(to url: URL) throws { try json().write(to: url, options: .withoutOverwriting) }
    }
}
