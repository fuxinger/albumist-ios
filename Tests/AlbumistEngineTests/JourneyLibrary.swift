import Foundation
@testable import AlbumistEngine
@testable import AlbumistCore
@testable import AlbumistStore
import AlbumistTestSupport

/// The libraries, the image recognition and the comparison of A195 („Deine Zeitreise“, E30-143): the first analysis looks
/// at a few photos of each travel year before all others, and what it finds and stores must stay exactly the same.
enum JourneyLibrary {
    struct Holiday {
        var place: GeoCoordinate
        var from: String
        var to: String
        var perDay: Int
    }

    /// Home in Munich from 2015 on and one or more holidays in most years (made up, nobody's trips).
    static let holidays: [Holiday] = [
        Holiday(place: Fixture.Places.rome, from: "2015-05-02", to: "2015-05-09", perDay: 9),
        Holiday(place: GeoCoordinate(latitude: 48.8566, longitude: 2.3522), from: "2016-04-11", to: "2016-04-15", perDay: 14),
        Holiday(place: Fixture.Places.sydney, from: "2017-02-03", to: "2017-02-20", perDay: 12),
        Holiday(place: GeoCoordinate(latitude: 37.9838, longitude: 23.7275), from: "2017-09-01", to: "2017-09-08", perDay: 6),
        // 2018: at home all year.
        Holiday(place: GeoCoordinate(latitude: 53.5511, longitude: 9.9937), from: "2019-06-07", to: "2019-06-10", perDay: 11),
        Holiday(place: GeoCoordinate(latitude: 40.7128, longitude: -74.0060), from: "2020-10-03", to: "2020-10-12", perDay: 13),
        Holiday(place: GeoCoordinate(latitude: 38.7223, longitude: -9.1393), from: "2021-07-10", to: "2021-07-19", perDay: 8),
        Holiday(place: GeoCoordinate(latitude: 35.6762, longitude: 139.6503), from: "2022-04-01", to: "2022-04-14", perDay: 15),
        Holiday(place: GeoCoordinate(latitude: 64.1466, longitude: -21.9426), from: "2023-08-04", to: "2023-08-12", perDay: 10),
        Holiday(place: Fixture.Places.gardaLake, from: "2024-05-17", to: "2024-05-21", perDay: 7),
        Holiday(place: GeoCoordinate(latitude: 51.5072, longitude: -0.1276), from: "2025-12-28", to: "2026-01-03", perDay: 9),
    ]

    /// `years`: only holidays that begin in them.
    static func assets(years: ClosedRange<Int> = 2015...2026) -> [AssetSnapshot] {
        var library = LibraryBuilder()
        let trips = holidays.filter { years.contains(Int($0.from.prefix(4)) ?? 0) }
        library.daily(from: "\(years.lowerBound)-01-03", to: "2026-02-20", at: Fixture.Places.munichHome, perDay: 1, everyNthDay: 6, hour: 18,
                      skipping: trips.map { ($0.from, $0.to) })
        for trip in trips { library.daily(from: trip.from, to: trip.to, at: trip.place, perDay: trip.perDay, hour: 9) }
        for month in 1...12 {
            // Photos without a location, screenshots, a video and a panorama, beside the trips and in them.
            _ = library.photo(at: Fixture.date(String(format: "2021-%02d-14 11:20", month)), nil)
            _ = library.photo(at: Fixture.date(String(format: "2022-%02d-05 21:20", month)), nil, subtypes: .screenshot)
            _ = library.photo(at: Fixture.date(String(format: "2022-04-%02d 12:20", month)), holidays[7].place, kind: .video)
            _ = library.photo(at: Fixture.date(String(format: "2022-04-%02d 12:40", month)), holidays[7].place, subtypes: .panorama)
        }
        var assets = library.assets
        for i in assets.indices {
            // Portrait and landscape, now and then a favourite, a few without a date.
            if i % 3 != 0 { (assets[i].pixelWidth, assets[i].pixelHeight) = (3024, 4032) }
            assets[i].isFavorite = i % 17 == 0
            if i % 211 == 7 { assets[i].creationDate = nil }
        }
        return assets
    }
}

/// An image recognition whose answer hangs on the photo alone (its number): landscapes, people, papers, blurred pictures;
/// some photos cannot be read, on some it fails.
final class JourneyAnalyzer: ContentAnalyzing, @unchecked Sendable {
    /// The photos looked at, in order; `labelsOnly` looks too.
    let looks = Locked<[AssetID]>([])
    /// The same with what was asked of each.
    let requests = Locked<[(AssetID, ContentAnalysisRequest)]>([])
    /// A photo's number at which reading fails: only in iCloud, or an error of the recognition itself.
    var inCloud: @Sendable (Int) -> Bool = { $0 % 97 == 13 }
    var broken: @Sendable (Int) -> Bool = { $0 % 401 == 55 }
    var onLook: (@Sendable (AssetID) -> Void)?

    struct Broken: Error {}

    static func number(_ id: AssetID) -> Int { Int(id.rawValue.filter(\.isNumber)) ?? 0 }

    static func labels(_ n: Int) -> [LabelScore] {
        switch n % 8 {
        case 0: [LabelScore("beach", 0.9), LabelScore("outdoor", 0.95)]
        case 1: [LabelScore("people", 0.8), LabelScore("beach", 0.7)]
        case 2: [LabelScore("monument", 0.7), LabelScore("building", 0.8)]
        case 3: [LabelScore("food", 0.9)]
        case 4: [LabelScore("mountain", 0.64), LabelScore("outdoor", 0.8)]
        case 5: [LabelScore("document", 0.5)]
        case 6: [LabelScore("adult", 0.3), LabelScore("cityscape", 0.9)]
        default: [LabelScore("outdoor", 0.4)]
        }
    }

    func analyzeContent(_ asset: AssetSnapshot, request: ContentAnalysisRequest) async throws -> ContentAnalysis {
        looks.withLock { $0.append(asset.id) }
        requests.withLock { $0.append((asset.id, request)) }
        onLook?(asset.id)
        let n = Self.number(asset.id)
        if inCloud(n) { throw AnalysisError.originalNotAvailable }
        if broken(n) { throw Broken() }
        return ContentAnalysis(labels: request.classify ? Self.labels(n) : [], featurePrint: Embedding([Float(n % 13), 1, Float(n % 7)]),
                               looksLikeDocument: n % 8 == 5, source: .localPreview,
                               aestheticsScore: Double(n % 21) / 10 - 1, isUtility: n % 8 == 5, utilityCheckFailed: n % 113 == 9 ? true : nil)
    }

    func recognizeText(_ asset: AssetSnapshot, allowNetwork: Bool) async throws -> TextAnalysis {
        TextAnalysis(text: Self.number(asset.id) % 2 == 0 ? "Ihre Bestellung Bestellnummer 302-1234567 Lieferung" : "Akku 80 % WLAN", source: .original)
    }
}

/// Everything an analysis stored, row by row in a form that can be compared: photos with their marks, results, places, texts
/// and every value under a key.
extension AlbumistStore {
    /// Without the mark in the library's change history: each test library has an id of its own.
    func everything(without keys: Set<String> = []) throws -> [String: String] {
        var rows: [String: String] = [:]
        let left = keys.union([AnalysisPipeline.Key.libraryMark])
        // Sets, and dictionaries with other keys than strings, are written in any order.
        let unordered: Set = [AnalysisPipeline.Key.home, AnalysisPipeline.Key.recurringPlaceReport, AnalysisPipeline.Key.proposals]
        let tables: [(name: String, key: [String])] = [
            ("assets", ["id"]), ("asset_places", ["asset_id"]), ("place_cache", ["cell"]), ("analysis_results", ["asset_id", "kind"]),
            ("text_plain", ["asset_id"]), ("overrides", ["id"]), ("managed_albums", ["album_id"]), ("settings", ["key"]),
        ]
        for table in tables {
            for row in try db.query("SELECT * FROM \(table.name)") {
                let id = table.key.map { row[$0]?.string ?? "?" }.joined(separator: "/")
                if table.name == "settings", left.contains(id) { continue }
                // The row number of a text says only which was read first, and when a place was looked up is the real clock.
                let columns = row.filter { !(table.name == "text_plain" && $0.key == "id") && $0.key != "resolved_at" }
                rows["\(table.name) \(id)"] = columns.sorted { $0.key < $1.key }
                    .map { "\($0.key)=\(Self.plain($0.value, sorted: unordered.contains(id)))" }.joined(separator: "; ")
            }
        }
        // The order the suggestions are shown in.
        if let made = try value(ProposalSnapshot.self, forKey: AnalysisPipeline.Key.proposals) {
            for (place, proposal) in made.proposals.enumerated() {
                rows["suggestion \(place)"] = "\(proposal.id) \(proposal.title), \(proposal.assetIDs.count) photos"
            }
        }
        return rows
    }

    private static func plain(_ value: SQLValue, sorted: Bool) -> String {
        switch value {
        case .null: "-"
        case .integer(let v): "\(v)"
        case .real(let v): number(v)
        case .text(let v): v
        case .blob(let v): canonical(v, sorted: sorted)
        }
    }

    private static func canonical(_ data: Data, sorted: Bool) -> String {
        guard let value = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else { return data.base64EncodedString() }
        return canonical(value, sorted: sorted)
    }

    private static func canonical(_ value: Any, sorted: Bool) -> String {
        if let list = value as? [Any] {
            let items = list.map { canonical($0, sorted: sorted) }
            return "[" + (sorted ? items.sorted() : items).joined(separator: ",") + "]"
        }
        if let map = value as? [String: Any] {
            return "{" + map.map { "\($0.key):\(canonical($0.value, sorted: sorted))" }.sorted().joined(separator: ",") + "}"
        }
        // A truth value reads as 1 on every platform.
        return (value as? NSNumber).map { number($0.doubleValue) } ?? "\(value)"
    }

    /// Six decimals: ten centimetres of a place, a millionth of a second. Sine and cosine differ on a Mac and on Linux in the last digit,
    /// so the 33 m radius of the home is 1.1 millionths of a millimetre smaller there (nightly.yml 51758017752, 25.12.2026).
    private static func number(_ value: Double) -> String { "\((value * 1e6).rounded() / 1e6)" }
}

extension [String: String] {
    /// The rows as one number (the platform-stable hash of the ids).
    var fingerprint: String {
        String(StableHash.fnv1a64(sorted { $0.key < $1.key }.map { "\($0.key)\t\($0.value)" }.joined(separator: "\n")), radix: 16)
    }

    /// The number of each table and the settings themselves, a long one as its number: says where another platform stored another value.
    var parts: String {
        let tables = [String: [Element]](grouping: self) { String($0.key.prefix { $0 != " " }) }
        return tables.sorted { $0.key < $1.key }.map { table, rows in
            guard table == "settings" else {
                return "\(table) \([String: String](uniqueKeysWithValues: rows.map { ($0.key, $0.value) }).fingerprint)"
            }
            return rows.sorted { $0.key < $1.key }.map { row in
                row.value.count > 300 ? "\(row.key) \([row.key: row.value].fingerprint)" : row.value
            }.joined(separator: "\n")
        }.joined(separator: "\n")
    }

    /// The first rows that differ, shortened.
    func differences(from other: [String: String], limit: Int = 5) -> [String] {
        Set(keys).union(other.keys).sorted().filter { self[$0] != other[$0] }.prefix(limit).map {
            "\($0): \((self[$0] ?? "nothing").prefix(400)) ≠ \((other[$0] ?? "nothing").prefix(400))"
        }
    }
}
