import Foundation
import Testing
@testable import AlbumistCore

/// Z375: a town in several regions or districts has one key (`TownKeys`).
@Suite("One key for each town (Z375)")
struct TownKeysTests {
    /// A library of places: added by hand, keyed as the pipeline does it.
    struct Places {
        /// The keys the user decided something on.
        var decided: Set<String> = []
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

        /// As a run does it, over all places.
        mutating func fix() { places.merge(TownKeys.fixed(places, at: { locations[$0] }, isDecided: decided.contains)) { $1 } }

        /// „Analyse neu aufbauen“: the places are found anew.
        mutating func rebuild() {
            for id in places.keys { places[id]?.components.localityKey = nil }
            fix()
        }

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
        #expect(library.towns.count == 3 && library.places.values.allSatisfy { $0.components.localityKey == nil })
    }

    /// Parts of a large town lie farther apart than 25 km, but each near the next.
    @Test func aTownGrowsFromPartToPart() {
        var library = Places()
        library.add(3, "Los Angeles", region: "A", code: "US", at: 34.25, -118.50)
        library.add(2, "Los Angeles", region: "C", code: "US", at: 33.74, -118.29)
        library.add(1, "Los Angeles", region: "B", code: "US", at: 34.05, -118.45)
        library.fix()
        #expect(library.towns == ["us/a/los-angeles", "us/c/los-angeles"], "C is 37 km from B: two towns")
        library.add(1, "Los Angeles", region: "D", code: "US", at: 33.88, -118.35)
        library.fix()
        #expect(library.towns == ["us/a/los-angeles"])
    }
}

/// Which of its keys a town has.
extension TownKeysTests {
    /// The checks of Z375 (S1, S2, M1): what the user decided on stays the town's, however many photos the other parts have or get.
    @Test(arguments: ["sg/central-singapore/singapur", "sg/sudost/singapur", "sg/north-west/singapur"])
    func theKeyDecidedOnGoesBeforeAll(decided: String) {
        var library = Places()
        library.decided = [decided]
        library.add(5, "Singapur", region: "Central Singapore", at: 1.2839, 103.8515)
        library.add(3, "Singapur", region: "Südost", at: 1.3546, 103.9886)
        library.add(1, "Singapur", region: "North West", at: 1.4043, 103.7930)
        library.fix()
        #expect(library.towns == [decided])
        library.add(20, "Singapur", region: "Tengah", at: 1.3600, 103.7300)
        library.fix()
        #expect(library.towns == [decided])
        library.rebuild()
        #expect(library.towns == [decided])
    }

    /// Nothing decided: the part of most photos. Decided on the whole town then, it keeps that key when another part gets more.
    @Test func aDecisionOnTheWholeTownHolds() {
        var library = Places()
        library.add(5, "New York", region: "New York", district: "Manhattan", code: "US", at: 40.7580, -73.9855)
        library.add(3, "New York", region: "New York", district: "Kings", code: "US", at: 40.6782, -73.9442)
        library.fix()
        #expect(library.towns == ["us/new-york/manhattan/new-york"])
        library.add(9, "New York", region: "New York", district: "Kings", code: "US", at: 40.6782, -73.9442)
        library.fix()
        #expect(library.towns == ["us/new-york/kings/new-york"])
        library.decided = ["us/new-york/kings/new-york"]
        library.add(90, "New York", region: "New York", district: "Queens", code: "US", at: 40.7282, -73.7949)
        library.fix()
        #expect(library.towns == ["us/new-york/kings/new-york"])
        library.rebuild()
        #expect(library.towns == ["us/new-york/kings/new-york"])
    }

    /// The part the user decided on is out of view, or its photos are gone: the others carry its key still.
    @Test func aDecisionHoldsWithoutThePhotosOfItsPart() {
        var library = Places()
        library.decided = ["sg/central-singapore/singapur"]
        let gone = library.add(5, "Singapur", region: "Central Singapore", at: 1.2839, 103.8515)
        library.add(3, "Singapur", region: "Südost", at: 1.3546, 103.9886)
        library.fix()
        for id in gone { library.places[id] = nil }
        library.fix()
        #expect(library.towns == ["sg/central-singapore/singapur"])
        library.decided = []
        library.fix()
        #expect(library.towns == ["sg/sudost/singapur"])
        #expect(library.places.values.allSatisfy { $0.components.localityKey == nil })
    }

    /// Decided on two parts (N1): what was decided on the larger one, at the update and made anew alike.
    @Test func ofTwoKeysDecidedOnTheLargerPartsCounts() {
        var library = Places()
        library.decided = ["sg/central-singapore/singapur", "sg/sudost/singapur"]
        library.add(5, "Singapur", region: "Central Singapore", at: 1.2839, 103.8515)
        library.add(3, "Singapur", region: "Südost", at: 1.3546, 103.9886)
        library.add(90, "Singapur", region: "North West", at: 1.4043, 103.7930)
        library.fix()
        #expect(library.towns == ["sg/central-singapore/singapur"])
        library.rebuild()
        #expect(library.towns == ["sg/central-singapore/singapur"])
    }

    /// Two far towns whose names make one key do not take in a third between them (K2).
    @Test func farTownsOfOneKeyLeaveTheOneBetween() {
        var library = Places()
        library.add(2, "Neustadt", region: "Bayern", code: "DE", at: 50.33, 11.12)
        library.add(2, "Neustadt", region: "Bayern", code: "DE", at: 47.60, 11.12)
        library.add(2, "Neustadt", region: "Hessen", code: "DE", at: 49.00, 11.12)
        library.fix()
        #expect(library.towns == ["de/bayern/neustadt", "de/hessen/neustadt"])
    }

    private struct Spot {
        var id: AssetID
        var x: Int, y: Int, region: Int
    }

    /// Random towns on a grid of 15 km (next to each other and across: near; further: far) with random decisions, their photos coming
    /// over several runs: one key for what hangs together and for nothing else, a decided one where there is one, of the most photos
    /// among those it can be, and the same as made anew.
    @Test func whateverComesWhenTheTownsAreTheSame() {
        var random = SeededRandom(seed: 375)
        for _ in 0..<300 {
            var library = Places(), spots: [Spot] = []
            for _ in 0..<Int.random(in: 2...9, using: &random) {
                let (x, y, region) = (Int.random(in: 0...7, using: &random), Int.random(in: 0...3, using: &random), Int.random(in: 0...6, using: &random))
                let ids = library.add(Int.random(in: 1...4, using: &random), "Ort", region: "R\(region)", code: "US",
                                      at: 0.01 + Double(y) * 0.135, 0.01 + Double(x) * 0.135)
                spots += ids.map { Spot(id: $0, x: x, y: y, region: region) }
            }
            library.decided = Set((0...6).filter { _ in Int.random(in: 0...4, using: &random) == 0 }.map { "us/r\($0)/ort" })
            let all = library.places
            library.places = [:]
            for (index, spot) in spots.shuffled(using: &random).enumerated() {
                library.places[spot.id] = all[spot.id]
                if index % 5 == 0 { library.fix() }
            }
            library.fix()
            var keys: [String] = []
            for members in Self.towns(spots) {
                let photos = Dictionary(grouping: members) { "us/r\($0.region)/ort" }.mapValues(\.count)
                let decided = photos.filter { library.decided.contains($0.key) }, key = library.key(members[0].id) ?? ""
                #expect(members.allSatisfy { library.key($0.id) == key })
                #expect(photos[key] == (decided.isEmpty ? photos : decided).values.max())
                keys.append(key)
            }
            #expect(Set(keys).count == keys.count, "\(keys)")
            let before = library.places
            library.fix()
            #expect(library.places == before)
            library.rebuild()
            #expect(library.places == before)
        }
    }

    /// What hangs together, found otherwise than `TownKeys` does it.
    private static func towns(_ spots: [Spot]) -> [[Spot]] {
        var town = Array(spots.indices)
        for (a, first) in spots.enumerated() {
            for (b, second) in spots.enumerated() {
                let isNear = abs(first.x - second.x) <= 1 && abs(first.y - second.y) <= 1
                guard isNear || first.region == second.region else { continue }
                let (from, to) = (town[a], town[b])
                town = town.map { $0 == from ? to : $0 }
            }
        }
        return Dictionary(grouping: spots.indices) { town[$0] }.values.map { $0.map { spots[$0] } }
    }

    /// 50,000 photos (K1: 12 s on Linux in a debug build while each town went through all keys).
    @Test(arguments: [5_000, 250]) func manyPhotosAreKeyedInTime(towns: Int) {
        var library = Places()
        for index in 0..<towns {
            let (latitude, longitude) = (Double(index % 100) * 0.5, Double(index / 100) * 0.5)
            library.add(25_000 / towns, "Ort \(index)", region: "A", code: "US", at: latitude, longitude)
            library.add(25_000 / towns, "Ort \(index)", region: "B", code: "US", at: latitude + 0.05, longitude)
        }
        let start = ContinuousClock.now
        library.fix()
        let time = ContinuousClock.now - start
        #expect(library.towns.count == towns)
        #expect(time < .seconds(6), "\(time)")
        print("KEYED \(towns) towns in \(time)")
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

    /// Districts, lakes and regions keep the keys their names make, and with them what the user decided on their albums (N2).
    @Test func onlyTheTownHasAnotherKey() {
        let place = PlaceComponents(isoCountryCode: "SG", country: "Singapur", administrativeArea: "Südost", locality: "Singapur",
                                    subLocality: "Changi", inlandWater: "Bedok Reservoir",
                                    localityKey: "sg/central-singapore/singapur")
        #expect(place.key(at: .administrativeArea)?.path == "sg/sudost")
        #expect(place.key(at: .locality)?.path == "sg/central-singapore/singapur")
        #expect(place.key(at: .subLocality)?.path == "sg/sudost/singapur/changi")
        var plain = place
        plain.localityKey = nil
        for level in PlaceLevel.allCases where level != .locality { #expect(place.key(at: level) == plain.key(at: level)) }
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
