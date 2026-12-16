import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistTestSupport

/// A148 F5 to F10: the concrete way of one mode to a library, drawn from the seed like the properties draw theirs.
extension OutcomeExportTests {
    /// The zones the right side of `timezone` takes, one per seed: Tokyo and Los Angeles (the Fable round, F10) and the
    /// two ends of the world's clocks.
    static let zones = ["Asia/Tokyo", "America/Los_Angeles", "Pacific/Kiritimati", "Pacific/Pago_Pago"]

    /// The hour without online lookups after a run that stopped asking (`AnalysisPipeline.foregroundOnlineCooldown`) and
    /// a minute, in seconds.
    static let hour = Int(AnalysisPipeline.foregroundOnlineCooldown) + 60

    /// What the harness pins before the run, field by field: only what the mode needs, nothing else.
    struct Way: Encodable {
        var schema = "a148-outcome-way/1"
        var dataClass = "synthetic"
        var appCommit: String
        var seed: Int
        var mode: Mode
        /// Why this mode has no way for this library (no day inside a trip or the library, no photo to copy).
        var unsupported: String?
        /// `permutation`: the right side's order of the photos and of the albums.
        var assetOrder: [String]?
        var albumOrder: [String]?
        /// `timezone`: the right side's zone (left: UTC).
        var zone: String?
        /// `append`: the day from which the photos come in the second stage (microseconds since 1970, UTC) and the
        /// photos of the first stage.
        var cut: Int?
        var early: [String]?
        /// `delete`: photos imported and deleted again, each a copy of a photo of the library one second later.
        var extra: [Extra]?
        /// `resume`: the checks of one run without a pause and the pause of each run.
        var checks: Int?
        var pauses: [Int]?
        /// `repeat`, `append`, `delete` and `resume`: the time both clocks move on before the right side's last run, the
        /// hour without online lookups plus a minute (the Fable round, F9: else an hour a run started hides lookups).
        var laterSeconds: Int?

        init(_ mode: Mode, library: Library, seed: Int, commit: String) async throws {
            appCommit = commit
            self.seed = seed
            self.mode = mode
            let assets = library.assets.sorted { $0.id < $1.id }
            switch mode {
            case .repeated: laterSeconds = OutcomeExportTests.hour
            case .permutation: shuffle(assets, albums: library.albums, seed: seed)
            case .timezone:
                var random = LibraryPropertyTests.random(seed, 0xA148_0010)
                zone = OutcomeExportTests.zones.randomElement(using: &random)
            case .append: split(library, seed: seed)
            case .delete: copy(library, assets: assets, seed: seed)
            case .resume: try await pause(library, seed: seed)
            }
        }

        /// R-M2: the photos and the albums of the sorted library, shuffled.
        mutating func shuffle(_ assets: [AssetSnapshot], albums: [CollectionSnapshot], seed: Int) {
            var random = LibraryPropertyTests.random(seed, 0xA148_0002)
            assetOrder = assets.map(\.id.rawValue).shuffled(using: &random)
            albumOrder = albums.map(\.id.rawValue).sorted().shuffled(using: &random)
        }

        /// R-M3: the day of `LibraryPropertyTests.cut`, inside a trip of two days or more where there is one.
        mutating func split(_ library: Library, seed: Int) {
            guard let day = LibraryPropertyTests.cut(library, seed: seed) else {
                unsupported = "no day to cut the library at"
                return
            }
            cut = OutcomeExportTests.micros(day)
            early = library.assets.filter { ($0.creationDate ?? .distantPast) < day }.map(\.id.rawValue).sorted()
            laterSeconds = OutcomeExportTests.hour
        }

        /// F9 c: the photos of one trip of the library imported a second time; without a trip, up to 20 photos with a
        /// place.
        mutating func copy(_ library: Library, assets: [AssetSnapshot], seed: Int) {
            var random = LibraryPropertyTests.random(seed, 0xA148_0011)
            var originals = Set(library.trips.randomElement(using: &random)?.photos.map(\.rawValue) ?? [])
            if originals.isEmpty {
                originals = Set(assets.filter { $0.location != nil }.map(\.id.rawValue).shuffled(using: &random).prefix(20))
            }
            let chosen = assets.filter { originals.contains($0.id.rawValue) && $0.creationDate != nil }
            guard !chosen.isEmpty else {
                unsupported = "no photo with a date to import again"
                return
            }
            extra = chosen.enumerated().map { index, asset in
                Extra(id: String(format: "extra-%06d", index + 1), copyOf: asset.id.rawValue,
                      creationDate: OutcomeExportTests.micros(asset.creationDate!.addingTimeInterval(1)))
            }
            laterSeconds = OutcomeExportTests.hour
        }

        /// F9 d: where each run is paused, drawn like `LibraryPropertyTests.pauseMatters` (the first anywhere in a
        /// whole run, then between an eighth and a half of it).
        mutating func pause(_ library: Library, seed: Int) async throws {
            let whole = try Analysis(library.assets.sorted { $0.id < $1.id }, albums: library.albums)
            _ = try await whole.pipeline.run()
            let count = whole.checks
            var random = LibraryPropertyTests.random(seed, 0xA148_0003)
            var drawn = [Int.random(in: 0..<max(1, count), using: &random)]
            for _ in 1..<LibraryPropertyTests.maximumRuns {
                drawn.append(Int.random(in: max(1, count / 8)...max(1, count / 2), using: &random))
            }
            checks = count
            pauses = drawn
            laterSeconds = OutcomeExportTests.hour
        }

        func json() throws -> Data {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            encoder.keyEncodingStrategy = .convertToSnakeCase
            return try encoder.encode(self)
        }

        /// `permutation`: the photos or the albums in the way's order; all of them, each once.
        func ordered(_ assets: [AssetSnapshot]) throws -> [AssetSnapshot] {
            let byID = Dictionary(assets.map { ($0.id.rawValue, $0) }, uniquingKeysWith: { first, _ in first })
            let order = try #require(assetOrder)
            try #require(Set(order) == Set(byID.keys) && order.count == byID.count)
            return try order.map { try #require(byID[$0]) }
        }

        func ordered(_ albums: [CollectionSnapshot]) throws -> [CollectionSnapshot] {
            let byID = Dictionary(albums.map { ($0.id.rawValue, $0) }, uniquingKeysWith: { first, _ in first })
            let order = try #require(albumOrder)
            try #require(Set(order) == Set(byID.keys) && order.count == byID.count)
            return try order.map { try #require(byID[$0]) }
        }

        /// `delete`: the extra photos, each its original with the way's id and time.
        func extraPhotos(_ assets: [AssetSnapshot]) throws -> [AssetSnapshot] {
            let byID = Dictionary(assets.map { ($0.id.rawValue, $0) }, uniquingKeysWith: { first, _ in first })
            return try (try #require(extra)).map { photo in
                var copy = try #require(byID[photo.copyOf])
                copy.id = AssetID(photo.id)
                copy.creationDate = Date(timeIntervalSince1970: TimeInterval(photo.creationDate) / 1_000_000)
                return copy
            }
        }
    }

    struct Extra: Encodable {
        var id: String
        var copyOf: String
        var creationDate: Int
    }
}

extension OutcomeExportTests.Mode: Encodable {}
