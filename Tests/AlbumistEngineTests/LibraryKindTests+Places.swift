import Foundation
import AlbumistCore
import AlbumistTestSupport

/// The places of `LibraryKindTests`: 40 towns all over the world, each with three places next to it, eleven of them at
/// a border and six pairs of the same name (`Fixtures/TripPlaces/places-v1.json`, GeoNames, CC BY 4.0; made for this test
/// from the rules and the map data only, research `kampagnen/linux/orte`).
extension LibraryKindTests {
    /// A town with the names a geocoder gives it, in German.
    struct Town: Decodable, Hashable, Sendable {
        let id: Int
        let name: String
        let region: String
        let country: String
        let code: String
        let latitude: Double
        let longitude: Double
        let zone: String

        enum CodingKeys: String, CodingKey {
            case id, region, country, code
            case name = "de", latitude = "lat", longitude = "lon", zone = "tz"
        }

        var place: GeoCoordinate { GeoCoordinate(latitude: latitude, longitude: longitude) }
        var timeZone: TimeZone { TimeZone(identifier: zone) ?? Fixture.utc }

        func distance(to other: Town) -> Double { GeoMath.distance(place, other.place) }

        var components: PlaceComponents {
            PlaceComponents(isoCountryCode: code, country: country, administrativeArea: region, locality: name, timeZoneIdentifier: zone)
        }
    }

    /// Where a trip goes: a town and the places next to it, 3 to 50 km away.
    struct Destination: Decodable, Hashable, Sendable {
        let city: Town
        let neighbors: [Town]
    }

    struct PlaceFile: Decodable {
        let destinations: [Destination]
    }

    static func tripPlaces(_ name: String) throws -> Data {
        guard let folder = Bundle.module.resourceURL else { throw CocoaError(.fileNoSuchFile) }
        return try Data(contentsOf: folder.appendingPathComponent("Fixtures/TripPlaces/\(name).json"))
    }

    /// Empty when the file does not read (`thePlacesAreThere`).
    static let destinations: [Destination] = {
        let file = try? JSONDecoder().decode(PlaceFile.self, from: tripPlaces("places-v1"))
        return file?.destinations ?? []
    }()

    /// More places to live: most users are at home here.
    static let hometowns: [Town] = [
        Town(id: 2867714, name: "München", region: "Bayern", country: "Deutschland", code: "DE", latitude: 48.13743, longitude: 11.57549,
             zone: "Europe/Berlin"),
        Town(id: 2911298, name: "Hamburg", region: "Hamburg", country: "Deutschland", code: "DE", latitude: 53.55073, longitude: 9.99302,
             zone: "Europe/Berlin"),
        Town(id: 2950159, name: "Berlin", region: "Berlin", country: "Deutschland", code: "DE", latitude: 52.52437, longitude: 13.41053,
             zone: "Europe/Berlin"),
        Town(id: 2657896, name: "Zürich", region: "Zürich", country: "Schweiz", code: "CH", latitude: 47.36667, longitude: 8.55,
             zone: "Europe/Zurich"),
        Town(id: 5856195, name: "Honolulu", region: "Hawaii", country: "USA", code: "US", latitude: 21.30694, longitude: -157.85833,
             zone: "Pacific/Honolulu"),
    ]

    /// Every place a photo here can be named after.
    static let towns: [Town] = {
        var known = Set<Int>()
        return (hometowns + destinations.flatMap { [$0.city] + $0.neighbors }).filter { known.insert($0.id).inserted }
    }()

    /// The names of a country: its folder has the map's or iOS' name ("Vereinigte Staaten"), the towns' file the short one ("USA").
    static func countryNames(_ code: String) -> Set<String> {
        let map = DecisionLifecycleTests.map.country(code: code)?.name(.german)
        return Set([map, towns.first { $0.code == code }?.country].compactMap { $0 })
    }

    /// Names places as the iPhone's search does: the nearest town with its own country. Where the app's map is certain of the
    /// country, only a town in it; where it is not (it draws borders coarser, Konstanz), the nearest one. Without a town within
    /// 40 km only the map's country.
    final class TownGeocoder: ReverseGeocoding {
        static let reach = 40_000.0

        /// The towns within reach of a place, the nearest first.
        static func near(_ place: GeoCoordinate) -> [(town: Town, distance: Double)] {
            // Most of the 160 towns lie on another latitude: no distance to work out for them.
            towns.filter { abs($0.latitude - place.latitude) < 0.4 }.map { (town: $0, distance: GeoMath.distance($0.place, place)) }
                .filter { $0.distance <= reach }.sorted { $0.distance < $1.distance }
        }

        func reverseGeocode(_ coordinate: GeoCoordinate) async throws -> PlaceComponents? { Self.answer(coordinate) }

        static func answer(_ coordinate: GeoCoordinate) -> PlaceComponents? {
            answer(near(coordinate), map: DecisionLifecycleTests.map.lookup(coordinate))
        }

        static func answer(_ near: [(town: Town, distance: Double)], map: OfflineWorldMap.Match) -> PlaceComponents? {
            let certain = map.countryIsCertain ? map.country?.isoCode : nil
            if let town = near.first(where: { certain == nil || $0.town.code == certain })?.town { return town.components }
            return map.country.map { PlaceComponents(isoCountryCode: $0.isoCode, country: $0.name(.german)) }
        }
    }
}
