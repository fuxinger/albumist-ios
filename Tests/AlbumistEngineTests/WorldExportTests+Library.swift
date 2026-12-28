import Foundation
import AlbumistCore
import AlbumistTestSupport

/// How a library of the exchange format becomes what the app reads. Every field the format sets is used or refused,
/// never dropped quietly.
extension WorldExportTests {
    /// `bursts`: the burst of each photo that has one (`Bursts`), as `PHAsset.burstIdentifier`.
    static func assets(_ library: Library, bursts: [String: String] = [:]) throws -> [AssetSnapshot] {
        let instants = ISO8601DateFormatter()
        var seen: Set<String> = []
        return try library.assets.map { asset in
            guard seen.insert(asset.id).inserted else { throw WorldError.unsupported("photo \(asset.id) twice") }
            var subtypes: MediaSubtypes = []
            for subtype in asset.subtypes {
                switch subtype {
                case "screenshot": subtypes.insert(.screenshot)
                case "live": subtypes.insert(.livePhoto)
                case "screen_recording": subtypes.insert(.screenRecording)
                default: throw WorldError.unsupported("subtype \(subtype)")
                }
            }
            let kinds: [String: MediaKind] = ["photo": .image, "video": .video]
            guard let kind = kinds[asset.kind] else { throw WorldError.unsupported("kind \(asset.kind)") }
            var date: Date?
            if let text = asset.capturedAt {
                guard let instant = instants.date(from: text) else { throw WorldError.unsupported("time \(text)") }
                date = instant
            }
            return AssetSnapshot(
                id: AssetID(asset.id), kind: kind, subtypes: subtypes, creationDate: date,
                location: asset.location.map { GeoCoordinate(latitude: $0.lat, longitude: $0.lon) }, locationAccuracy: asset.location?.accuracy,
                pixelWidth: 4_032, pixelHeight: 3_024, burstIdentifier: bursts[asset.id]
            )
        }
    }

    /// The bursts of `row`'s library, by photo (`WorldBursts`): refused unless the file names exactly that library (its
    /// SHA-256 is the manifest's `fixture_sha256`) and every one of its photos, no other.
    static func bursts(_ data: Data, row: Row, library: Library) throws -> [String: String] {
        let file = try JSONDecoder().decode(WorldBursts.self, from: data)
        guard file.schema == "a141-burst-observations/1" else { throw WorldError.unsupported("bursts \(file.schema)") }
        guard file.librarySha256 == row.fixtureSha256 else { throw WorldError.unsupported("bursts of another library") }
        guard Set(file.burstIds.keys) == Set(library.assets.map(\.id)) else {
            throw WorldError.unsupported("bursts that do not name every photo of the library, or name others")
        }
        return file.burstIds.compactMapValues { $0 }
    }

    /// The user's own albums, named by their ID (the format has no titles), each in no folder.
    static func albums(_ library: Library) throws -> [CollectionSnapshot] {
        let ids = Set(library.assets.map(\.id))
        return try library.albums.map { album in
            guard album.owner == "user" else { throw WorldError.unsupported("album owner \(album.owner)") }
            guard album.members.allSatisfy(ids.contains) else { throw WorldError.unsupported("album \(album.id) holds an unknown photo") }
            return CollectionSnapshot(id: CollectionID(album.id), title: album.id, assetIDs: Set(album.members.map { AssetID($0) }))
        }
    }

    /// The user's choices the library carries: "Ignorieren" and left out of the analysis.
    static func overrides(_ library: Library) -> [UserOverride] {
        library.assets.flatMap { asset -> [UserOverride] in
            var result: [UserOverride] = []
            if asset.ignored { result.append(UserOverride(scope: .asset(AssetID(asset.id)), decision: .ignoreAsset)) }
            if asset.excluded { result.append(UserOverride(scope: .asset(AssetID(asset.id)), decision: .excludeFromAnalysis)) }
            return result
        }
    }

    /// The app's settings with the format's switches (titles in German, as the app ships in Germany). `cities` is the
    /// place area with town albums, `months` the chronology with months; areas the format does not name stay as the app
    /// starts. `main_areas` "other" names no area the format knows and is refused.
    static func settings(_ s: Settings) throws -> OrganizationSettings {
        var settings = OrganizationSettings()
        settings.titleLanguage = .german
        func area(_ area: OrganizationArea, on: Bool) {
            if on { settings.enabledAreas.insert(area) } else { settings.enabledAreas.remove(area) }
        }
        area(.trips, on: s.trips)
        area(.places, on: s.cities)
        settings.places.includesCities = s.cities
        area(.chronology, on: s.months)
        if s.months, !settings.chronology.levels.contains(.month) { settings.chronology.levels.append(.month) }
        settings.frequentPlaces.suggestHome = s.homeAlbum
        let areas: [String: OrganizationArea] = ["trips": .trips, "cities": .places, "months": .chronology]
        settings.primaryAreas = Set(try s.mainAreas.map { name in
            guard let area = areas[name] else { throw WorldError.unsupported("main area \(name)") }
            return area
        })
        return settings
    }
}

/// The bursts of one library as Photos tells them (`a141-burst-observations/1`, written by the A141 generator next to
/// the library): for every photo its burst or null. Only what the iPhone shows, never the generator's truth. The keys
/// are read as written (no snake case conversion), so a photo's ID stays exactly as in the library.
struct WorldBursts: Decodable {
    var schema: String
    var librarySha256: String
    var burstIds: [String: String?]

    enum CodingKeys: String, CodingKey {
        case schema
        case librarySha256 = "library_sha256"
        case burstIds = "burst_ids"
    }
}

/// The geocoder of one library: every place a photo of it was taken at answers with the library's own names
/// (`location.city`, `location.country`; a country of two capital letters is an ISO code). A place with neither has no
/// name and gets no answer, as open water or a place the map does not know. The app asks for a real photo place
/// (`PlaceResolution.representative`); a coordinate more than a kilometre from every photo place gets no answer either.
/// Every call is written down, so the harness can check the app saw exactly the library's names.
final class WorldGeocoder: ReverseGeocoding, @unchecked Sendable {
    struct Call {
        var coordinate: GeoCoordinate
        var answer: PlaceComponents?
        var known: Bool
    }

    /// Places by a grid of a hundredth of a degree, so a large library (a real timeline) is searched near the point only.
    private let cells: [Cell: [(GeoCoordinate, PlaceComponents?)]]
    let log = Locked<[Call]>([])

    struct Cell: Hashable {
        var lat: Int
        var lon: Int
        init(_ c: GeoCoordinate) {
            lat = Int((c.latitude * 100).rounded(.down))
            lon = Int((c.longitude * 100).rounded(.down))
        }
    }

    init(_ library: WorldExportTests.Library) throws {
        var names: [GeoCoordinate: PlaceComponents?] = [:]
        for location in library.assets.compactMap(\.location) {
            let coordinate = GeoCoordinate(latitude: location.lat, longitude: location.lon)
            let components = Self.components(location)
            if let known = names[coordinate], known != components {
                throw WorldExportTests.WorldError.unsupported("two names for the place \(location.lat), \(location.lon)")
            }
            names[coordinate] = components
        }
        var cells: [Cell: [(GeoCoordinate, PlaceComponents?)]] = [:]
        for (coordinate, components) in names { cells[Cell(coordinate), default: []].append((coordinate, components)) }
        self.cells = cells
    }

    static func components(_ location: WorldExportTests.Location) -> PlaceComponents? {
        guard location.city != nil || location.country != nil || location.timezone != nil else { return nil }
        let iso = location.country.flatMap { $0.count == 2 && $0.allSatisfy(\.isUppercase) ? $0 : nil }
        return PlaceComponents(isoCountryCode: iso, country: iso == nil ? location.country : nil, locality: location.city,
                               timeZoneIdentifier: location.timezone)
    }

    var calls: [Call] { log.withLock { $0 } }

    func reverseGeocode(_ coordinate: GeoCoordinate, in language: TitleLanguage) async throws -> PlaceComponents? {
        let cell = Cell(coordinate)
        var nearest: (GeoCoordinate, PlaceComponents?)?
        var best = Double.infinity
        for dLat in -1...1 {
            for dLon in -1...1 {
                for place in cells[Cell(lat: cell.lat + dLat, lon: cell.lon + dLon)] ?? [] {
                    let distance = GeoMath.distance(coordinate, place.0)
                    if distance < best { best = distance; nearest = place }
                }
            }
        }
        let known = best <= 1_000
        let answer = known ? nearest?.1 ?? nil : nil
        log.withLock { $0.append(Call(coordinate: coordinate, answer: answer, known: known)) }
        return answer
    }
}

extension WorldGeocoder.Cell {
    init(lat: Int, lon: Int) {
        self.lat = lat
        self.lon = lon
    }
}
