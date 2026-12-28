import Foundation
import Testing
import AlbumistCore
@testable import AlbumistMap
@testable import AlbumistOwnerCheck
import AlbumistTestSupport
import AlbumistWorldMap

/// Why a country with photos is not counted (findings Z629 and Z630, Fuchs 28.12.2026), each reason with an invented library, and that a
/// country is never missing without a word.
struct OwnerCountriesTests {
    typealias Why = OwnerCountries.Why

    static func photos(_ code: String, _ number: Int, trip: String? = nil, at place: GeoCoordinate = .init(latitude: 60, longitude: 10), atHome: Bool = false,
                       screenshots: Bool = false, area: String? = nil) -> [AssetFacts] {
        (0..<number).map { index in
            let date = Fixture.date("2025-05-01 12:00") + Double(index) * 86_400 * 30
            let photo = AssetSnapshot(id: AssetID("\(code)-\(trip ?? "none")-\(index)"), subtypes: screenshots ? .screenshot : [],
                                      creationDate: date, location: place)
            var facts = AssetFacts(asset: photo, place: PlaceComponents(isoCountryCode: area == nil ? code : nil), placeSource: .gpsReverseGeocoded)
            facts.place?.disputedArea = area
            (facts.tripID, facts.atHome) = (trip.map { AlbumistID($0) }, atHome)
            return facts
        }
    }

    /// The app counts Portugal, knows a change of planes in Iceland, asks about Belgium, and is at home in Germany.
    static let count: TravelCount = {
        var count = TravelCount()
        count.countries = [.init(code: "PT", firstVisit: .init(date: Fixture.date("2025-05-01 12:00"), year: 2025), tripIDs: [AlbumistID("a")], photoCount: 8)]
        (count.transferCountries, count.homeCountry) = (["IS"], "DE")
        count.openCountries = [.init(code: "BE", reason: .few, first: .init(date: Fixture.date("2025-05-01 12:00"), year: 2025),
                                     firstDay: LocalDay(year: 2025, month: 5, day: 1), tripIDs: [])]
        return count
    }()

    static func look(_ facts: [AssetFacts], flights: FlightJudgement = .init()) -> OwnerCountries {
        OwnerCountries(facts: facts, count: count, counted: [AlbumistID("a"), AlbumistID("c")], least: 5, map: nil, flights: flights)
    }

    static func why(_ facts: [AssetFacts], flights: FlightJudgement = .init()) -> [String: Why] {
        Dictionary(uniqueKeysWithValues: look(facts, flights: flights).countries.map { ($0.code, Why(rawValue: $0.why) ?? .unexplained) })
    }

    @Test func eachReasonIsFound() {
        let inTheAir = Self.photos("PL", 3, trip: "a")
        let facts = Self.photos("PT", 8, trip: "a") + Self.photos("DE", 40, atHome: true) + Self.photos("DE", 9) + Self.photos("AT", 1, atHome: true)
            + Self.photos("AT", 4) + Self.photos("IS", 3, trip: "a", at: .init(latitude: 63.985, longitude: -22.6056)) + Self.photos("NO", 4)
            + Self.photos("SE", 5) + Self.photos("BE", 2)
            + Self.photos("DK", 2, trip: "a") + Self.photos("DK", 2, trip: "c") + Self.photos("FI", 8, trip: "b") + Self.photos("GR", 3, trip: "c")
            + Self.photos("XX", 6, area: "area") + inTheAir + Self.photos("ZA", 9, screenshots: true)
        let found = Self.look(facts, flights: .init(airborne: Set(inTheAir.prefix(2).map(\.id)), maybeInFlight: Set(inTheAir.suffix(1).map(\.id))))
        let why = Dictionary(uniqueKeysWithValues: found.countries.map { ($0.code, Why(rawValue: $0.why)) })
        #expect(why == ["PT": .counted, "DE": .home, "AT": .home, "IS": .planes, "NO": .few, "SE": .noTrip, "DK": .fewOnATrip, "FI": .notSuggested,
                        "GR": .unexplained, "disputed-area": .disputed, "PL": .flight, "BE": .asked])
        let iceland = found.countries.first { $0.code == "IS" }, poland = found.countries.first { $0.code == "PL" }
        #expect(iceland?.atAirport == 3 && iceland?.onGround == 3 && poland?.inFlight == 3 && poland?.onGround == 0)

        let check = found.checks[0]
        #expect(check.code == OwnerCountries.missing && check.isFault && check.count == 5 && check.how?.count == 5)
        #expect(check.how?.contains("NO: too few photos for a trip, 4 photos on 0 trips, 0 at an airport, 0 in flight") == true, "\(check.how ?? [])")
        #expect(found.lines[0].hasPrefix("countries not counted: ") && !found.lines[0].contains("PT:") && found.lines[1] == "photos near a border: none")
    }

    /// Two photos within seconds, one at the airport and the other a few kilometres off as its place is not exact: the app calls that no change
    /// of planes, and it is named as one that may be (Z689). Two at the same place half a year apart are none, nor are five.
    @Test func whatMayBeAChangeOfPlanesIsCalledSo() {
        let airport = GeoCoordinate(latitude: 63.985, longitude: -22.6056), beside = GeoCoordinate(latitude: 63.985, longitude: -22.49)
        func why(_ number: Int, trip: String?, apart seconds: Double) -> Why? {
            var facts = Self.photos("FO", 1, trip: trip, at: airport) + Self.photos("FO", number, trip: trip, at: beside).dropFirst()
            for index in facts.indices { facts[index].asset.creationDate = Fixture.date("2025-05-01 12:00") + Double(index) * seconds }
            return Self.why(facts)["FO"]
        }
        #expect(why(2, trip: "a", apart: 3) == .maybePlanes && why(2, trip: nil, apart: 3) == .maybePlanes)
        #expect(why(2, trip: "a", apart: 86_400 * 180) == .fewOnATrip && why(2, trip: nil, apart: 86_400 * 180) == .few)
        #expect(why(5, trip: nil, apart: 3) == .noTrip)
        #expect(Self.why(Self.photos("FO", 2, trip: "a", at: beside)) == ["FO": .fewOnATrip], "no airport")
    }

    /// Every country with a photo on the ground is counted, a change of planes, asked about, home, or named as missing.
    @Test func noCountryIsMissingWithoutAWord() {
        #expect(Why.allCases.filter(\.isMissing).count == 6)
        #expect(Self.why(Self.photos("NO", 1)) == ["NO": .few], "one photo is enough to be named")
        #expect(Self.look(Self.photos("PT", 8, trip: "a") + Self.photos("DE", 3)).checks.allSatisfy { $0.count == 0 && $0.how == nil })
        #expect(Self.look([]).checks.map(\.count) == [0, 0, 0])
        #expect(Self.look([]).lines == ["countries not counted: none", "photos near a border: none", "photos on the water: none"])
    }

    /// Near a border the map and the stored answer name different countries; both are told, and which other country is near.
    @Test func theMapNamesAnotherCountry() throws {
        let map = try WorldMapResource.load()
        // On the bridge of Laufenburg the Rhine is the border; Munich is far from any.
        let bridge = GeoCoordinate(latitude: 47.5607, longitude: 8.0625), first = try #require(map.lookup(bridge).country?.isoCode)
        let other = first == "CH" ? "DE" : "CH"
        #expect(!map.lookup(bridge).countryIsCertain)
        let facts = Self.photos(other, 6, at: bridge) + Self.photos(first, 2, trip: "a", at: bridge)
            + Self.photos("DE", 3, trip: "b", at: Fixture.Places.munichHome)
        // Four of the six were asked for with a cell of their own: their answer counts, not the map's line (Z688).
        let own = Dictionary(uniqueKeysWithValues: facts.enumerated().map { ($1.id, [2, 3, 4, 5, 7].contains($0) ? 100.0 : 5_000) })
        let found = OwnerCountries(facts: facts, count: Self.count, counted: [], least: 5, map: map, precision: own, flights: .init())
        #expect(found.borders == [.init(said: other, near: first, photos: 6, mapSaysOther: 6, fromAfar: 2, mapDoubts: 2),
                                  .init(said: first, near: other, photos: 2, mapSaysOther: 0, fromAfar: 1, mapDoubts: 0)])
        let checks = found.checks
        #expect(checks.map(\.code) == [OwnerCountries.missing, OwnerCountries.border, OwnerCountries.afar])
        #expect(checks.dropFirst().allSatisfy { !$0.isFault } && checks[1].count == 2 && checks[1].how == ["said \(other), map \(first): 2"])
        #expect(checks[2].count == 3 && checks[2].how == ["said \(other), near \(first): 2 of 6", "said \(first), near \(other): 1 of 2"])
        // Without a word on how it was asked for (the map's own answer), it is not sure either.
        let unasked = OwnerCountries(facts: facts, count: Self.count, counted: [], least: 5, map: map, flights: .init())
        #expect(unasked.checks[2].count == 8)
    }

    /// A small state all of whose photos took the country around it, as one answer counted for five kilometres: the map is sure of nothing there
    /// and says the same, so only the way the answer was asked for shows it (Z688).
    @Test func aSmallStateSwallowedByItsNeighbourIsWorthALook() throws {
        let map = try WorldMapResource.load(), square = GeoCoordinate(latitude: 43.7311, longitude: 7.4200) // Monaco
        let facts = Self.photos("FR", 8, trip: "a", at: square)
        func check(_ metres: Double) throws -> OwnerReport.CheckResult {
            let precision = Dictionary(uniqueKeysWithValues: facts.map { ($0.id, metres) })
            return try #require(OwnerCountries(facts: facts, count: Self.count, counted: [], least: 5, map: map, precision: precision, flights: .init())
                .checks.first { $0.code == OwnerCountries.afar })
        }
        #expect(try check(5_000).count == 8 && check(5_000).how == ["said FR, near MC: 8 of 8"] && check(100).count == 0 && check(100).how == nil)
    }

    /// On the sea and on lakes: how far off the coast, and whether a country and the water's name are stored; no place.
    @Test func photosOnTheWaterAreCounted() throws {
        let map = try WorldMapResource.load()
        func water(_ latitude: Double, _ longitude: Double, _ place: PlaceComponents?) -> AssetFacts {
            let spot = GeoCoordinate(latitude: latitude, longitude: longitude)
            let photo = AssetSnapshot(id: AssetID("\(latitude) \(longitude)"), creationDate: Fixture.date("2025-05-01 12:00"), location: spot)
            return AssetFacts(asset: photo, place: place, placeSource: place == nil ? .gpsUnresolved : .gpsReverseGeocoded)
        }
        // Three in the middle of the Atlantic, one on Lake Garda, one in Munich.
        let facts = [water(45, -30, PlaceComponents(ocean: "Atlantik")), water(45, -31, nil), water(45, -32, PlaceComponents(isoCountryCode: "PT")),
                     water(45.6, 10.65, PlaceComponents(isoCountryCode: "IT", inlandWater: "Gardasee")),
                     water(48.137, 11.575, PlaceComponents(isoCountryCode: "DE"))]
        let found = OwnerCountries(facts: facts, count: Self.count, counted: [], least: 5, map: map, flights: .init())
        #expect(found.waters == [.init(place: "more than 50 km off the coast", photos: 3, withCountry: 1, withName: 1),
                                 .init(place: OwnerCountries.lake, photos: 1, withCountry: 1, withName: 1)])
        #expect(found.lines.last == "photos on the water: more than 50 km off the coast 3, with a country 1, with a water's name 1; "
                + "a lake by its name 1, with a country 1, with a water's name 1")
        // Straight west of a west coast: each step is found once.
        let west = (0..<400).map { GeoCoordinate(latitude: 40.0, longitude: -8.5 - Double($0) * 0.005) }
        let coast = try #require(west.first { map.isOpenWater($0, coastMeters: 0) })
        let off = [0.004, 0.02, 0.06, 0.3, 1.2].map { water(coast.latitude, coast.longitude - $0, nil) }
        #expect(OwnerCountries(facts: off, count: Self.count, counted: [], least: 5, map: map, flights: .init()).waters.map(\.place)
                == OwnerCountries.steps.map(\.words))
    }

    /// Through the whole pass: about four photos of a country without a trip the passport asks (E30-173), so nothing is missing, and the
    /// report says why the country does not count, with its code and nothing else.
    @Test func aWholePassFindsItAskedAbout() async throws {
        var assets = OwnerCheckWorld.library()
        for index in 0..<4 {
            assets.append(AssetSnapshot(id: AssetID("asset-oslo-\(index)"), creationDate: Fixture.date("2025-10-01 12:00") + Double(index) * 600,
                                        location: .init(latitude: 59.9139, longitude: 10.7522), pixelWidth: 2_000, pixelHeight: 3_000))
        }
        let world = try await OwnerCheckWorld(assets)
        var surroundings = world.surroundings()
        surroundings.map = try WorldMapResource.load()
        let report = try await world.work.run(surroundings, made: OwnerCheckWorld.made)
        let check = try #require(report.checks.first { $0.code == OwnerCountries.missing })
        #expect(check.count == 0 && check.how == nil, "\(check)")
        let left = report.diagnosis.suffix(3).first ?? ""
        #expect(left.hasPrefix("countries not counted: "), "\(left)")
        #expect(left.contains("NO: the passport asks, 4 photos on 0 trips, 0 at an airport, 0 in flight"), "\(left)")
        #expect(report.countries.contains { $0.code == "IT" && $0.why == Why.counted.rawValue })
        #expect(report.checks.filter { $0.isFault && ($0.count ?? 0) > 0 }.isEmpty)
        #expect(try OwnerReport.decoded(report.encoded()).countries == report.countries)
    }
}
