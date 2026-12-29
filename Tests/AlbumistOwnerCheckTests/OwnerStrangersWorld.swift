import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import AlbumistCore
@testable import AlbumistOwnerCheck
import AlbumistTestSupport

/// A made-up archive with the pictures of two made-up people, and the list of it, as the project's private folder makes one (A243).
struct OwnerStrangersWorld {
    /// The whole archive: before each picture a little of something else.
    let archive: Data
    let list: Data
    static let until = Fixture.date("2027-01-06"), before = Fixture.date("2026-12-28")
    /// What stands on some of the pictures.
    static let words = "Rechnung Nr. 4711 Kontoauszug der Schwiegermutter IBAN DE89 3704 0044 0532 0130 00 Betrag 12,50 EUR"

    /// `changing`: something wrong in the list.
    init(changing change: (inout [String: Any]) -> Void = { _ in }) throws {
        var archive = Data(), libraries: [[String: Any]] = []
        for (name, assets) in [("m01", Self.traveller()), ("m02", Self.neighbour())] {
            var pictures: [String: Any] = [:], photos: [[String: Any]] = []
            for (index, asset) in assets.enumerated() {
                let picture = Self.picture(asset.id.rawValue)
                photos.append(Self.photo(asset))
                // One photo of each has no picture.
                guard index != 3 else { continue }
                archive.append(Data("PK-header".utf8))
                pictures[asset.id.rawValue] = ["from": archive.count, "bytes": picture.count, "size": picture.count,
                                               "crc32": String(format: "%08x", ZipArchive.checksum(picture))]
                archive.append(picture)
            }
            let settings: [String: Any] = ["scope_year": NSNull(), "trips": true, "cities": true, "months": false, "home_album": false,
                                           "main_areas": ["trips", "cities"]]
            libraries.append(["id": name, "library": ["schema": "a137-library/1", "assets": photos, "albums": [String](), "settings": settings],
                              "pictures": pictures])
        }
        var list: [String: Any] = ["schema": "albumist-strangers/1", "id": "made-up", "until": "2027-01-06T00:00:00Z", "clock": "2026-01-05T12:00:00Z",
                                   "source": "https://example.org/archive.zip", "packed": false, "libraries": libraries]
        change(&list)
        self.archive = archive
        self.list = try JSONSerialization.data(withJSONObject: list)
    }

    func strangers() throws -> OwnerStrangers { try OwnerStrangers(list, now: Self.before) }

    /// Stands in for the iPhone's own key (`OwnerStrangersKey`): sealed with another one, nothing opens.
    static func seal(key: UInt8 = 90, forget: @escaping @Sendable () -> Void = {}) -> OwnerStrangersSeal {
        .init(seal: { Data([key]) + Data($0.map { $0 ^ key }) }, open: { $0.first == key ? Data($0.dropFirst().map { $0 ^ key }) : nil }, forget: forget)
    }

    static func picture(_ id: String) -> Data { Data("picture of \(id)".utf8) }

    /// A year in Munich with two days in Rome.
    static func traveller() -> [AssetSnapshot] {
        var builder = LibraryBuilder()
        builder.daily(from: "2025-01-01", to: "2025-12-30", at: Fixture.Places.munichHome, everyNthDay: 4, skipping: [("2025-04-30", "2025-05-08")])
        builder.daily(from: "2025-05-03", to: "2025-05-04", at: Fixture.Places.rome, perDay: 6)
        return builder.assets
    }

    static func neighbour() -> [AssetSnapshot] {
        var builder = LibraryBuilder()
        builder.daily(from: "2025-02-01", to: "2025-06-30", at: Fixture.Places.sydney, everyNthDay: 9)
        return builder.assets
    }

    private static func photo(_ asset: AssetSnapshot) -> [String: Any] {
        let isRome = asset.location.map { GeoMath.distance($0, Fixture.Places.rome) < 50_000 } == true
        let isMunich = asset.location.map { GeoMath.distance($0, Fixture.Places.munichHome) < 50_000 } == true
        let place: [String: Any]? = asset.location.map {
            ["lat": $0.latitude, "lon": $0.longitude, "city": isRome ? "Rom" : isMunich ? "München" : "Sydney",
             "country": isRome ? "IT" : isMunich ? "DE" : "AU", "timezone": isRome ? "Europe/Rome" : isMunich ? "Europe/Berlin" : "Australia/Sydney"]
        }
        return ["id": asset.id.rawValue, "kind": "photo", "subtypes": [String](), "ignored": false, "excluded": false, "offset_minutes": 0,
                "captured_at": asset.creationDate.map { ISO8601DateFormatter().string(from: $0) } as Any? ?? NSNull(), "location": place ?? NSNull()]
    }

    /// Every third picture is a beach, every tenth a paper with words on it.
    static func answer(_ picture: Data, _ photo: OwnerStrangers.Photo) -> OwnerStrangersAnswer {
        let number = Int(photo.id.filter(\.isNumber)) ?? 0, isPaper = number % 10 == 0
        let label = isPaper ? "document" : number % 3 == 0 ? "beach" : "sky"
        return OwnerStrangersAnswer(photo: photo, width: 512, height: 384, labels: [.init(name: label, confidence: 0.9, isPrecise: true)],
                                    beauty: Double(number % 7) / 10, isUtility: isPaper,
                                    text: isPaper ? .init(words: words, codes: ["GEHEIM_0815"], nothingOnPreview: false) : nil, milliseconds: 9)
    }

    func answers() throws -> [OwnerStrangers.Photo: OwnerStrangersAnswer] {
        let photos = try strangers().pieces(without: []).flatMap(\.pictures).map(\.photo)
        return Dictionary(uniqueKeysWithValues: photos.map { ($0, Self.answer(Data(), $0)) })
    }
}

/// Stands in for the internet: gives the asked piece of the archive, and writes down every byte that was asked for.
final class OwnerStrangersServer: Sendable {
    let world: OwnerStrangersWorld
    let asked = Locked<[Range<Int>]>([])
    /// What it answers in place of the pictures, one for each request, then the pictures.
    let instead: Locked<[OwnerStrangersNetwork.Answer?]>

    init(_ world: OwnerStrangersWorld, instead: [OwnerStrangersNetwork.Answer?] = []) {
        self.world = world
        self.instead = Locked(instead)
    }

    static func range(_ request: URLRequest) -> Range<Int>? {
        let ends = request.value(forHTTPHeaderField: "Range")?.dropFirst("bytes=".count).split(separator: "-").compactMap { Int($0) } ?? []
        return ends.count == 2 ? ends[0]..<(ends[1] + 1) : nil
    }

    var loader: OwnerStrangersAsk.Loader {
        { request in
            guard let range = Self.range(request) else { return .init(status: 200) }
            self.asked.withLock { $0.append(range) }
            // nil: the line is dead.
            if let other = self.instead.withLock({ $0.isEmpty ? .none : $0.removeFirst() as OwnerStrangersNetwork.Answer?? }) {
                guard let other else { throw URLError(.notConnectedToInternet) }
                return other
            }
            return .init(status: 206, data: self.world.archive.subdata(in: range),
                         range: "bytes \(range.lowerBound)-\(range.upperBound - 1)/\(self.world.archive.count)")
        }
    }
}
