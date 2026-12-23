import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

// The cases as they stand in the file, and the photo library each one takes place in.

struct ForwardedCase: Decodable, Sendable, CustomTestStringConvertible {
    var id: String, about: String, setting: ForwardedSetting, photos: [ForwardedPhoto], expected: ForwardedExpectation
    var testDescription: String { "\(id) \(about)" }
    enum CodingKeys: String, CodingKey { case id, about = "beschreibung", setting = "umfeld", photos = "fotos", expected = "soll" }
}

struct ForwardedSetting: Decodable, Sendable {
    var suggestion: String, ownAlbum: ForwardedOwnAlbum?, decided: String?, runs: Int
    enum CodingKeys: String, CodingKey { case suggestion = "vorschlag", ownAlbum = "eigenes_album", decided = "fruehere_entscheidung", runs = "laeufe" }
}

struct ForwardedOwnAlbum: Decodable, Sendable {
    var name: String, madeByAlbumist: Bool?, sure: Int
    enum CodingKeys: String, CodingKey { case name, madeByAlbumist = "von_albumist", sure = "sichere_fotos" }
}

/// `count` photos alike.
struct ForwardedPhoto: Decodable, Sendable {
    var id: String, count: Int, filename: String?, albums: [String], place: String, time: String, kind: String
    var isScreenshot: Bool, camera: [String], isKnown: Bool, decided: String?
    enum CodingKeys: String, CodingKey {
        case id, count = "anzahl", filename = "dateiname", albums = "alben", place = "ort", time = "zeit", kind = "art"
        case isScreenshot = "bildschirmfoto", camera = "kamera_merkmale", isKnown = "bekannt", decided = "fruehere_entscheidung"
    }

    /// The name of the `i`-th: running digits for "nn", days of the trip where the date runs too.
    func name(_ i: Int) -> String? {
        filename?.replacingOccurrences(of: "-202607nn", with: "-202607\(10 + i % 8)")
            .replacingOccurrences(of: "nnnn", with: String(format: "%04d", i + 1)).replacingOccurrences(of: "nn", with: String(format: "%02d", i + 1))
    }

    var isAtTheDestination: Bool { place == "ja, am Reiseziel" }

    /// The `i`-th at `at`; `neutral`: named by a camera.
    func asset(_ i: Int, at time: Date, _ at: GeoCoordinate?, isNamed: Bool, neutral: Bool) -> AssetSnapshot {
        let name = isNamed ? name(i) : nil
        var subtypes: MediaSubtypes = isScreenshot ? [.screenshot] : []
        if camera.contains("Live Photo") { subtypes.insert(.livePhoto) }
        return AssetSnapshot(id: AssetID("\(id)-\(i)"), kind: kind == "video" ? .video : .image, subtypes: subtypes, creationDate: time, location: at,
                             pixelWidth: 4_032, pixelHeight: 3_024, originalFilename: name.map { neutral ? String(format: "DSC_%04d.JPG", i) : $0 },
                             uniformTypeIdentifier: name.map { Self.types[$0.split(separator: ".").last?.lowercased() ?? ""] ?? "public.jpeg" })
    }

    private static let types = ["heic": "public.heic", "png": "public.png", "mov": "com.apple.quicktime-movie", "mp4": "public.mpeg-4"]
}

struct ForwardedExpectation: Decodable, Sendable {
    var photos: [String: ForwardedPhotoExpectation], count: Int, album: String, newAlbums: Int
    var months: [String: String]?, runs: [ForwardedRunExpectation]?, inNewAlbum: Int?
    enum CodingKeys: String, CodingKey {
        case photos = "je_foto", count = "zahl_vielleicht_passend", album = "vorhandenes_album", newAlbums = "neue_alben_der_reise_nach_anlegen"
        case months = "monat", runs = "je_lauf", inNewAlbum = "fotos_im_neuen_album"
    }
}

struct ForwardedPhotoExpectation: Decodable, Sendable {
    var isForwarded: String, isOffered: String, isInAlbum: String
    enum CodingKeys: String, CodingKey { case isForwarded = "weitergeleitet", isOffered = "vielleicht_passend", isInAlbum = "im_album_der_reise" }
}

struct ForwardedRunExpectation: Decodable, Sendable {
    var isKnown: Bool, count: Int
    enum CodingKeys: String, CodingKey { case isKnown = "bekannt", count = "zahl" }
}

extension ForwardedCasesTests {
    static func readCases() throws -> [ForwardedCase] {
        struct File: Decodable { var faelle: [ForwardedCase] }
        let folder = try #require(Bundle.module.resourceURL)
        return try JSONDecoder().decode(File.self, from: Data(contentsOf: folder.appendingPathComponent("Fixtures/Forwarded/sollwerte-a180.json"))).faelle
    }
    /// None if the file does not read: `allCasesAreThere` says so.
    static let cases = (try? readCases()) ?? []

    // MARK: The library

    /// A stay with its photos, evenly from the first to the last, in the time there.
    struct Stay {
        var at: GeoCoordinate, zone: String, place: PlaceComponents, first: String, last: String, photos: Int
        var times: [Date] {
            let start = LocalTimePipelineTests.local(first, zone), end = LocalTimePipelineTests.local(last, zone)
            return (0..<photos).map { start.addingTimeInterval(end.timeIntervalSince(start) * Double($0) / Double(max(1, photos - 1))) }
        }
    }

    static let cologne = GeoCoordinate(latitude: 50.9375, longitude: 6.9603)

    /// The settings of the file: the trip's name there, its stays, and when a photo "in der Reise" was taken.
    static func stays(_ name: String) throws -> (stays: [Stay], during: String) {
        func place(_ code: String, _ country: String, _ region: String, _ town: String?) -> PlaceComponents {
            PlaceComponents(isoCountryCode: code, country: country, administrativeArea: region, locality: town)
        }
        let crete = GeoCoordinate(latitude: 35.3387, longitude: 25.1442), tokyo = GeoCoordinate(latitude: 35.6764, longitude: 139.6500)
        let hamburg = GeoCoordinate(latitude: 53.5511, longitude: 9.9937)
        switch name {
        case "kreta":
            return ([Stay(at: crete, zone: "Europe/Athens", place: place("GR", "Griechenland", "Kreta", nil),
                          first: "2026-07-10 10:00", last: "2026-07-17 18:00", photos: 30)], "2026-07-13 12:00")
        case "tokio":
            return ([Stay(at: tokyo, zone: "Asia/Tokyo", place: place("JP", "Japan", "Tokio", "Tokio"),
                          first: "2026-07-24 10:00", last: "2026-08-04 18:00", photos: 30)], "2026-07-30 12:00")
        case "sydney":
            return ([Stay(at: Fixture.Places.sydney, zone: "Australia/Sydney", place: place("AU", "Australien", "New South Wales", "Sydney"),
                          first: "2026-12-27 10:00", last: "2027-01-06 18:00", photos: 30)], "2027-01-02 12:00")
        case "rom-neapel":
            // One photo at home between the two, so they are two trips on one day (E30-91).
            return ([Stay(at: Fixture.Places.rome, zone: "Europe/Rome", place: place("IT", "Italien", "Latium", "Rom"),
                          first: "2026-08-01 10:00", last: "2026-08-05 09:00", photos: 20),
                     Stay(at: Self.cologne, zone: "Europe/Berlin", place: place("DE", "Deutschland", "Nordrhein-Westfalen", "Köln"),
                          first: "2026-08-05 15:00", last: "2026-08-05 15:00", photos: 1),
                     Stay(at: Fixture.Places.naples, zone: "Europe/Rome", place: place("IT", "Italien", "Kampanien", "Neapel"),
                          first: "2026-08-05 22:00", last: "2026-08-09 18:00", photos: 20)], "2026-08-05 08:00")
        case "hamburg-besuche", "hamburg-stadtalbum":
            return ([("2026-03-07", "2026-03-08"), ("2026-04-11", "2026-04-12"), ("2026-05-09", "2026-05-10")].map {
                Stay(at: hamburg, zone: "Europe/Berlin", place: place("DE", "Deutschland", "Hamburg", "Hamburg"),
                     first: "\($0.0) 10:00", last: "\($0.1) 18:00", photos: 12)
            }, "2026-05-09 12:00")
        default:
            throw Unknown(what: name)
        }
    }

    struct Unknown: Error { var what: String }

    struct World {
        var assets: [AssetSnapshot] = []
        /// The photos with a place of the stays away from home, and per photo of the case the ones it stands for.
        var sure: Set<AssetID> = [], photos: [String: [AssetID]] = [:]
        var albums: [CollectionSnapshot] = []
        var answers: [(GeoCoordinate, PlaceComponents)] = []

        func ids(_ which: (ForwardedPhoto) -> Bool, of item: ForwardedCase) -> Set<AssetID> { Set(item.photos.filter(which).flatMap { photos[$0.id] ?? [] }) }
    }

    /// The case's library: everyday life at home, the stays and the case's photos, in their albums.
    /// - Parameters:
    ///   - neutral: the case's photos have the names of a camera: what the app does without the rule.
    ///   - allRead: also the names the case says are not known yet.
    static func world(_ item: ForwardedCase, neutral: Bool, allRead: Bool = false) throws -> World {
        let (stays, during) = try stays(item.setting.suggestion)
        let home = PlaceComponents(isoCountryCode: "DE", country: "Deutschland", administrativeArea: "Nordrhein-Westfalen", locality: "Köln")
        var world = World(answers: [(cologne, home)] + stays.map { ($0.at, $0.place) })
        func add(_ id: String, _ time: Date, _ at: GeoCoordinate, name: String) {
            world.assets.append(AssetSnapshot(id: AssetID(id), creationDate: time, location: Fixture.jitter(at, seed: world.assets.count),
                                              originalFilename: name, uniformTypeIdentifier: "public.heic"))
        }
        // A sure photo of the case is one of the stay's.
        let sureOnes = item.photos.filter(\.isAtTheDestination).reduce(0) { $0 + $1.count }
        for (i, stay) in stays.enumerated() {
            for (k, time) in stay.times.enumerated() where i > 0 || !(7..<7 + sureOnes).contains(k) {
                add("stay-\(i)-\(k)", time, stay.at, name: "IMG_\(3_000 + i * 100 + k).HEIC")
                if stay.at != cologne { world.sure.insert(AssetID("stay-\(i)-\(k)")) }
            }
        }
        let away = stays.map { $0.times[0].addingTimeInterval(-86_400)...$0.times[$0.photos - 1].addingTimeInterval(86_400) }
        let newYear = LocalTimePipelineTests.local("2026-01-01 00:00", "Europe/Berlin")
        for hours in stride(from: 8, to: 430 * 24, by: 12) {
            let time = newYear.addingTimeInterval(Double(hours) * 3_600)
            if !away.contains(where: { $0.contains(time) }) { add("home-\(hours)", time, cologne, name: "IMG_\(4_000 + hours / 12).HEIC") }
        }
        var albums: [String: Set<AssetID>] = [:]
        for photo in item.photos {
            let start = (try? Date(photo.time, strategy: .iso8601)) ?? LocalTimePipelineTests.local(during, stays[0].zone)
            let at = photo.isAtTheDestination ? stays[0].at : photo.place == "ja, zu Hause" ? cologne : nil
            let assets = (0..<photo.count).map {
                photo.asset($0, at: start.addingTimeInterval(Double($0) * 10), at, isNamed: photo.isKnown || allRead, neutral: neutral)
            }
            world.assets += assets
            world.photos[photo.id] = assets.map(\.id)
            if photo.isAtTheDestination { world.sure.formUnion(assets.map(\.id)) }
            for album in photo.albums { albums[album, default: []].formUnion(assets.map(\.id)) }
        }
        world.albums = Self.albums(albums, own: item.setting.ownAlbum, sure: world.sure)
        return world
    }

    private static func albums(_ named: [String: Set<AssetID>], own: ForwardedOwnAlbum?, sure: Set<AssetID>) -> [CollectionSnapshot] {
        var albums = named
        // One of Albumist's own is made in the case, not there from the start.
        if let own { albums[own.name] = own.madeByAlbumist == true ? nil : albums[own.name, default: []].union(sure.sorted().prefix(own.sure)) }
        return albums.sorted { $0.key < $1.key }.enumerated().map { CollectionSnapshot(id: CollectionID("own-\($0)"), title: $1.key, assetIDs: $1.value) }
    }
}
