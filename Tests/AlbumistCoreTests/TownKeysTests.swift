import Foundation
import Testing
@testable import AlbumistCore

/// Z375: a town in several regions or districts has one key (`TownKeys`).
@Suite("One key for each town (Z375)")
struct TownKeysTests {
    /// A library of places: added by hand, keyed as the pipeline does it.
    struct Places {
        var keys = TownKeys()
        var places: [AssetID: ResolvedPlace] = [:]
        var locations: [AssetID: GeoCoordinate] = [:]

        @discardableResult
        mutating func add(_ count: Int, _ town: String, region: String, district: String? = nil, code: String = "SG",
                          at latitude: Double, _ longitude: Double) -> [AssetID] {
            (0..<count).map { _ in
                let id = AssetID("p\(places.count)")
                places[id] = ResolvedPlace(components: PlaceComponents(isoCountryCode: code, country: code, administrativeArea: region,
                                                                       subAdministrativeArea: district, locality: town),
                                           source: .gpsReverseGeocoded, resolvedAt: Date(timeIntervalSince1970: 0))
                locations[id] = GeoCoordinate(latitude: latitude, longitude: longitude)
                return id
            }
        }

        mutating func fix(_ only: [AssetID]? = nil) {
            let part = only.map { ids in places.filter { ids.contains($0.key) } } ?? places
            let locations = locations
            places.merge(keys.fix(part, at: { locations[$0] })) { $1 }
        }

        /// The next run knows the aliases only and finds the areas anew.
        mutating func startRun() { keys = TownKeys(aliases: keys.aliases) }

        var towns: Set<String> { Set(places.values.compactMap { $0.components.key(at: .locality)?.path }) }

        func key(_ id: AssetID) -> String? { places[id]?.components.key(at: .locality)?.path }
    }

    @Test func aTownInTwoRegionsHasTheKeyOfMostOfItsPhotos() {
        var library = Places()
        library.add(3, "Singapur", region: "Südost", at: 1.3546, 103.9886)
        library.add(5, "Singapur", region: "Central Singapore", at: 1.2839, 103.8515)
        library.add(2, "Singapur", region: "North West", at: 1.4043, 103.7930)
        library.fix()
        #expect(library.towns == ["sg/central-singapore/singapur"])
        // The regions stay what they are.
        #expect(Set(library.places.values.compactMap { $0.components.key(at: .administrativeArea)?.path }).count == 3)
    }

    @Test func aTownInTwoDistrictsIsOneTown() {
        var library = Places()
        library.add(2, "Houston", region: "Texas", district: "Harris County", code: "US", at: 29.7604, -95.3698)
        library.add(1, "Houston", region: "Texas", district: "Fort Bend County", code: "US", at: 29.6197, -95.4900)
        library.fix()
        #expect(library.towns == ["us/texas/harris-county/houston"])
    }

    /// As Apple and the map named them on the Mac on 23.12.2026 (run 51276567138): New York had six keys, its Statue of Liberty
    /// one in New Jersey; Atlanta and Dallas had one for each county.
    @Test func theCitiesMeasuredOnTheMacAreOneTownEach() {
        var library = Places()
        func add(_ town: String, _ region: String, _ district: String, _ latitude: Double, _ longitude: Double) {
            library.add(1, town, region: region, district: district, code: "US", at: latitude, longitude)
        }
        add("New York", "New York", "New York", 40.7580, -73.9855)
        add("New York", "New Jersey", "New York", 40.6892, -74.0445)
        add("New York", "New York", "Kings", 40.6782, -73.9442)
        add("New York", "New York", "Queens", 40.7282, -73.7949)
        add("New York", "New York", "Bronx", 40.8448, -73.8648)
        add("New York", "New York", "Richmond", 40.5795, -74.1502)
        add("Dallas", "Texas", "Dallas", 32.7767, -96.7970)
        add("Dallas", "Texas", "Collin", 32.9980, -96.8300)
        add("Atlanta", "Georgia", "Fulton", 33.7490, -84.3880)
        add("Atlanta", "Georgia", "DeKalb", 33.7560, -84.3200)
        add("Atlanta", "Georgia", "Clayton", 33.6407, -84.4277)
        #expect(library.towns.count == 11)
        library.fix()
        #expect(library.towns.count == 3, "\(library.towns.sorted())")
    }

    /// 25 km between the photos of two towns of one name; one degree of latitude is 111 km.
    @Test(arguments: [(0.20, 1), (0.22, 1), (0.23, 2), (0.9, 2)])
    func townsOfOneNameFarApartStayTwo(degrees: Double, towns: Int) {
        var library = Places()
        library.add(2, "Neustadt", region: "Hessen", code: "DE", at: 50.85, 9.11)
        library.add(1, "Neustadt", region: "Thüringen", code: "DE", at: 50.85 + degrees, 9.11)
        library.fix()
        #expect(library.towns.count == towns)
    }

    @Test func otherNamesAndOtherCountriesStayApart() {
        var library = Places()
        library.add(1, "Rheinfelden", region: "Aargau", code: "CH", at: 47.5540, 7.7940)
        library.add(1, "Rheinfelden", region: "Baden-Württemberg", code: "DE", at: 47.5610, 7.7910)
        library.add(1, "Lörrach", region: "Baden-Württemberg", code: "DE", at: 47.6150, 7.6610)
        library.fix()
        #expect(library.towns.count == 3 && library.keys.aliases.isEmpty)
    }

    /// Parts of a large town lie farther apart than 25 km, but each near the next.
    @Test func aTownGrowsFromPartToPart() {
        var library = Places()
        library.add(3, "Los Angeles", region: "A", code: "US", at: 34.25, -118.50)
        library.add(2, "Los Angeles", region: "C", code: "US", at: 33.74, -118.29)
        library.add(1, "Los Angeles", region: "B", code: "US", at: 34.05, -118.45)
        library.fix()
        #expect(library.towns.count == 2, "C is 37 km from B: two towns")
        library.add(1, "Los Angeles", region: "D", code: "US", at: 33.88, -118.35)
        library.fix()
        #expect(library.towns == ["us/a/los-angeles", "us/c/los-angeles"], "within a run each keeps its key")
        #expect(library.keys.hasTownsToJoin)
        library.startRun()
        library.fix()
        #expect(library.towns == ["us/a/los-angeles"], "the next run sees one town")
        #expect(!library.keys.hasTownsToJoin)
        var whole = Places()
        for (region, count, latitude, longitude) in [("A", 3, 34.25, -118.50), ("C", 2, 33.74, -118.29), ("B", 1, 34.05, -118.45), ("D", 1, 33.88, -118.35)] {
            whole.add(count, "Los Angeles", region: region, code: "US", at: latitude, longitude)
        }
        whole.fix()
        #expect(whole.towns == ["us/a/los-angeles"])
    }

    /// The first key stays, however many photos of another part come later.
    @Test func theKeyStaysForGood() {
        var library = Places()
        library.add(1, "Singapur", region: "Central Singapore", at: 1.2839, 103.8515)
        library.fix()
        let later = library.add(50, "Singapur", region: "Südost", at: 1.3546, 103.9886)
        library.fix(later)
        #expect(library.towns == ["sg/central-singapore/singapur"])
        library.startRun()
        library.fix()
        #expect(library.towns == ["sg/central-singapore/singapur"])
    }

    /// A town whose key others share keeps it, also when a part with more photos turns out to lie near.
    @Test func aSharedKeyGoesBeforeMorePhotos() {
        var library = Places()
        library.add(2, "Houston", region: "Texas", district: "Harris", code: "US", at: 29.76, -95.37)
        library.add(1, "Houston", region: "Texas", district: "Fort Bend", code: "US", at: 29.62, -95.50)
        library.fix()
        library.fix(library.add(9, "Houston", region: "Texas", district: "Galveston", code: "US", at: 29.30, -94.90))
        #expect(library.towns == ["us/texas/harris/houston", "us/texas/galveston/houston"])
        library.fix(library.add(1, "Houston", region: "Texas", district: "Harris", code: "US", at: 29.45, -95.05))
        library.startRun()
        library.fix()
        #expect(library.towns == ["us/texas/harris/houston"])
    }

    /// „Analyse neu aufbauen“ and a restore: no stored places, only the aliases, and the other part of the town comes first.
    @Test func theKeyComesBackFromTheAliases() throws {
        var library = Places()
        library.add(5, "Singapur", region: "Central Singapore", at: 1.2839, 103.8515)
        library.add(3, "Singapur", region: "Südost", at: 1.3546, 103.9886)
        library.fix()
        var fresh = Places()
        fresh.keys = try JSONDecoder().decode(TownKeys.self, from: JSONEncoder().encode(library.keys))
        let first = fresh.add(9, "Singapur", region: "Südost", at: 1.3546, 103.9886)
        fresh.fix(first)
        fresh.fix(fresh.add(1, "Singapur", region: "Central Singapore", at: 1.2839, 103.8515))
        fresh.fix(fresh.add(1, "Singapur", region: "North West", at: 1.4043, 103.7930))
        #expect(fresh.towns == ["sg/central-singapore/singapur"])
        #expect(!(String(bytes: try JSONEncoder().encode(library.keys), encoding: .utf8) ?? "103").contains("103"), "names only, not where the photos lie")
    }

    /// A place that carries its key (its region was understood only later): new photos there get it, and the aliases know it.
    @Test func newPhotosGetTheKeyAStoredPlaceCarries() throws {
        var library = Places()
        let old = library.add(3, "Basel", region: "Kanton Basel-Stadt", code: "CH", at: 47.5596, 7.5886)
        for id in old { library.places[id]?.components.localityKey = "ch/bs/basel" }
        library.fix()
        #expect(library.keys.aliases == ["ch/kanton-basel-stadt/basel": "ch/bs/basel"])
        library.fix(library.add(9, "Basel", region: "Kanton Basel-Stadt", code: "CH", at: 47.57, 7.605))
        #expect(library.towns == ["ch/bs/basel"])
    }

    @Test func aLargerPartWinsOverACarriedKeyOnceAndForAll() {
        var library = Places()
        let old = library.add(3, "Basel", region: "Kanton Basel-Stadt", code: "CH", at: 47.5596, 7.5886)
        for id in old { library.places[id]?.components.localityKey = "ch/bs/basel" }
        library.add(9, "Basel", region: "Kanton Basel-Stadt", code: "CH", at: 47.57, 7.605)
        library.fix()
        #expect(library.towns == ["ch/kanton-basel-stadt/basel"])
        #expect(library.keys.aliases == ["ch/bs/basel": "ch/kanton-basel-stadt/basel"])
    }

    @Test func aPlaceWithoutLocationOrTownKeepsItsKey() {
        var library = Places()
        library.add(5, "Singapur", region: "Central Singapore", at: 1.2839, 103.8515)
        let nowhere = library.add(1, "Singapur", region: "Südost", at: 1.3546, 103.9886)
        library.locations[nowhere[0]] = nil
        library.fix()
        #expect(library.key(nowhere[0]) == "sg/sudost/singapur")
        let country = PlaceComponents(isoCountryCode: "SG", country: "Singapur", localityKey: "sg/x/singapur")
        #expect(country.key(at: .locality) == nil && country.key(at: .country)?.path == "sg")
    }

    /// Districts and streets lie in their town: their keys begin with its key.
    @Test func partsOfATownFollowItsKey() {
        let place = PlaceComponents(isoCountryCode: "SG", country: "Singapur", administrativeArea: "Südost", locality: "Singapur", subLocality: "Changi",
                                    localityKey: "sg/central-singapore/singapur")
        #expect(place.key(at: .administrativeArea)?.path == "sg/sudost")
        #expect(place.key(at: .locality)?.path == "sg/central-singapore/singapur")
        #expect(place.key(at: .subLocality)?.path == "sg/central-singapore/singapur/changi")
    }

    /// The same library, its photos in any order: the same keys.
    @Test func theOrderOfThePhotosChangesNothing() {
        var results = Set<[String?]>()
        for turn in 0..<6 {
            var library = Places()
            let parts: [(inout Places) -> Void] = [
                { $0.add(4, "Singapur", region: "Central Singapore", at: 1.2839, 103.8515) },
                { $0.add(4, "Singapur", region: "Südost", at: 1.3546, 103.9886) },
                { $0.add(1, "Singapur", region: "North West", at: 1.4043, 103.7930) },
            ]
            for index in parts.indices { parts[(index + turn) % 3](&library) }
            library.fix()
            results.insert(library.towns.sorted())
        }
        #expect(results == [["sg/central-singapore/singapur"]])
    }

    /// With region albums a town's album lies in the folder of its region: of the one in its key, whichever of its photos is first.
    @Test(arguments: [false, true]) func theAlbumLiesInTheFolderOfTheRegionInTheKey(otherRegionFirst: Bool) {
        var library = Places()
        library.add(30, "New York", region: "New York", district: "New York", code: "US", at: 40.7580, -73.9855)
        let island = library.add(8, "New York", region: "New Jersey", district: "Hudson", code: "US", at: 40.6892, -74.0445)
        library.fix()
        let ids = library.places.keys.sorted { a, b in
            island.contains(a) != island.contains(b) ? island.contains(a) == otherRegionFirst : a.rawValue < b.rawValue
        }
        let facts = ids.enumerated().map { index, id in
            AssetFacts(asset: AssetSnapshot(id: id, creationDate: Date(timeIntervalSince1970: Double(1_700_000_000 + 86_400 * index)),
                                            location: library.locations[id]),
                       place: library.places[id]?.components, placeSource: .gpsReverseGeocoded)
        }
        var settings = OrganizationSettings()
        settings.titleLanguage = .german
        settings.places.apply(.countriesRegionsCities)
        let albums = ProposalEngine(settings: settings).placeProposals(facts).filter { $0.kind == .placeCollection(.locality) }
        #expect(albums.map(\.assetIDs.count) == [38])
        #expect(albums.first?.folderPath == ["Reisen", "US", "New York"])
    }
}
