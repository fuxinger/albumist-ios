import Foundation
import Testing
@testable import AlbumistCore
import AlbumistWorldMap
import AlbumistTestSupport

/// BEFUNDE Z630: near a border one answer of the lookup counted for a cell of 5 km, on both sides. Photos in the Vatican became Italian,
/// others in Rome Vatican ones, by whichever photo of the cell was asked about.
@Suite("Places at a border (Z630)")
struct BorderPlacesTests {
    typealias Request = PlaceResolutionService.Request
    static let map = PlaceResolutionTests.map

    /// Answers by where the border runs, as Apple does.
    final class Truth: ReverseGeocoding, @unchecked Sendable {
        let lock = Locked<[GeoCoordinate]>([])
        let country: @Sendable (GeoCoordinate) -> String?
        init(_ country: @escaping @Sendable (GeoCoordinate) -> String?) { self.country = country }
        var calls: [GeoCoordinate] { lock.withLock { $0 } }
        func reverseGeocode(_ coordinate: GeoCoordinate, in language: TitleLanguage) async throws -> PlaceComponents? {
            lock.withLock { $0.append(coordinate) }
            return country(coordinate).map { PlaceComponents(isoCountryCode: $0, country: $0, locality: "Ort in \($0)") } ?? PlaceComponents()
        }
    }

    static func spot(_ latitude: Double, _ longitude: Double) -> GeoCoordinate { GeoCoordinate(latitude: latitude, longitude: longitude) }

    /// The Vatican's border, coarsely, but to about 30 m where the photos below are: the walls, and the open side of St Peter's Square.
    static func inRome(_ c: GeoCoordinate) -> String {
        let outline = [(41.9004, 12.4499), (41.9004, 12.4560), (41.9009, 12.4582), (41.9035, 12.4583), (41.9041, 12.4562), (41.9072, 12.4552),
                       (41.9072, 12.4524), (41.9045, 12.4480), (41.9020, 12.4458)]
        var inside = false
        for (i, a) in outline.enumerated() {
            let b = outline[(i + 1) % outline.count]
            if (a.0 > c.latitude) != (b.0 > c.latitude), c.longitude < (b.1 - a.1) * (c.latitude - a.0) / (b.0 - a.0) + a.1 { inside.toggle() }
        }
        return inside ? "VA" : "IT"
    }

    static let vatican = [spot(41.9022, 12.4567), spot(41.9022, 12.4533), spot(41.9062, 12.4538)]
    static let rome = [spot(41.9031, 12.4663), spot(41.9023, 12.4610), spot(41.8992, 12.4731), spot(41.8986, 12.4769), spot(41.9009, 12.4833),
                       spot(41.8902, 12.4922), spot(41.8897, 12.4694), spot(41.9075, 12.4600)]

    static func photos(_ prefix: String, _ spots: [GeoCoordinate], each: Int) -> [Request] {
        spots.enumerated().flatMap { place, spot in
            (0..<each).map { Request(assetID: AssetID("\(prefix)-\(place)-\($0)"), coordinate: Fixture.jitter(spot, seed: $0, meters: 40), priority: 10) }
        }
    }

    static func resolve(
        _ requests: [Request], _ geocoder: any ReverseGeocoding, cache: MemoryPlaceCache = MemoryPlaceCache(), refining: Bool = false,
        level: PlaceLevel = .locality, online: Bool = true
    ) async throws -> (places: [AssetID: ResolvedPlace], outcome: PlaceResolutionService.Outcome) {
        let collector = ResultCollector()
        let service = PlaceResolutionService(map: map, geocoder: geocoder, cache: cache,
                                             policy: PlaceResolutionPolicy(deepestLevel: level, onlineAllowed: online, language: .german),
                                             throttle: .apple, time: ManualTime().source)
        let outcome = try await service.resolve(requests, refining: refining) { await collector.add($0) }
        return (await collector.places, outcome)
    }

    /// However many photos lie on which side, in the first pass and in the night's.
    @Test(arguments: [(4, 0), (4, 2), (4, 12), (12, 4), (1, 30)], [false, true])
    func eachSideOfTheBorderKeepsItsCountry(_ each: (vatican: Int, rome: Int), refining: Bool) async throws {
        let requests = Self.photos("VA", Self.vatican, each: each.vatican) + Self.photos("IT", Self.rome, each: each.rome)
        let geocoder = Truth(Self.inRome)
        let (places, outcome) = try await Self.resolve(requests, geocoder, refining: refining)
        for request in requests {
            let place = places[request.assetID]?.components
            #expect(place?.isoCountryCode == Self.inRome(request.coordinate), "\(request.assetID.rawValue)")
            #expect(place?.isoCountryCode.map { request.assetID.rawValue.hasPrefix($0) } == true, "\(request.assetID.rawValue)")
        }
        #expect(places[AssetID("VA-0-0")]?.components.country == Self.map.country(code: "VA")?.name(.german))
        #expect(outcome.pendingOnline.isEmpty)
        // 80 m of spread touch up to four cells of 100 m.
        #expect(geocoder.calls.count <= 4 * (each.rome > 0 ? 11 : 3), "\(geocoder.calls.count) lookups")
    }

    /// Photos all over a city on a border: only those within a small cell of the line may share the answer of the other side.
    @Test(arguments: 1...6) func awayFromTheLineNoPhotoIsAbroad(_ seed: Int) async throws {
        // Basel: north of the line Germany, south of it Switzerland (the map's own line is 1 km off in places).
        let line = 47.5850
        let geocoder = Truth { $0.latitude > line ? "DE" : "CH" }
        var random = SeededRandom(seed: UInt64(seed))
        let requests = (0..<400).map { i in
            let place = Self.spot(.random(in: 47.5650...47.6050, using: &random), .random(in: 7.5900...7.6300, using: &random))
            return Request(assetID: AssetID("p\(i)"), coordinate: place)
        }
        let (places, _) = try await Self.resolve(requests, geocoder)
        for request in requests where abs(request.coordinate.latitude - line) * GeoMath.metersPerDegreeLatitude > 150 {
            #expect(places[request.assetID]?.components.isoCountryCode == (request.coordinate.latitude > line ? "DE" : "CH"))
        }
    }

    /// Where the map calls the wrong country certain, 1.5 to 3 km from its own line, the lookup has the last word. Until it has
    /// answered, the map's country stands: without the online lookup nothing changes.
    @Test func theLookupDecidesWhereTheMapsLineIsOff() async throws {
        let line = 47.5850
        var wrong: [Request] = []
        for lat in stride(from: 47.55, to: 47.62, by: 0.002) {
            for lon in stride(from: 7.56, to: 7.68, by: 0.004) {
                let spot = GeoCell(Self.spot(lat, lon), sizeMeters: 100).center, match = Self.map.lookup(spot)
                guard match.countryIsCertain, let code = match.country?.isoCode, code != (spot.latitude > line ? "DE" : "CH"), code != "FR",
                      Self.map.isNearABorder(spot, within: 3_000) else { continue }
                wrong.append(Request(assetID: AssetID("p\(wrong.count)"), coordinate: spot))
            }
        }
        try #require(!wrong.isEmpty)
        let (places, _) = try await Self.resolve(wrong, Truth { $0.latitude > line ? "DE" : "CH" })
        for request in wrong { #expect(places[request.assetID]?.components.isoCountryCode == (request.coordinate.latitude > line ? "DE" : "CH")) }
        let (offline, _) = try await Self.resolve(wrong, Truth { _ in nil }, online: false)
        for request in wrong { #expect(offline[request.assetID]?.components.isoCountryCode == Self.map.lookup(request.coordinate).country?.isoCode) }
    }

    /// Inland, on the coast and out at sea nothing changes: one lookup for 5 km.
    @Test func awayFromBordersOneLookupStillCountsForFiveKilometres() async throws {
        let munich = PlaceResolutionTests().requests(Fixture.Places.munichHome, count: 60, prefix: "m")
        // A ferry far from land, 2 km in 40 photos.
        let ferry = (0..<40).map { Request(assetID: AssetID("sea-\($0)"), coordinate: Self.spot(54.9, 6.2 + Double($0) * 0.0008)) }
        let geocoder = Truth { $0.latitude > 52 ? nil : "DE" }
        let (places, _) = try await Self.resolve(munich + ferry, geocoder)
        #expect(places[AssetID("m-3")]?.precisionMeters == 5_000)
        #expect(geocoder.calls.count { $0.latitude < 52 } <= 4)
        #expect(geocoder.calls.count { $0.latitude > 52 } <= 2)
    }

    struct Crossing: Sendable, CustomTestStringConvertible {
        let water: String, start: GeoCoordinate, from: String, end: GeoCoordinate, to: String
        var testDescription: String { water }

        init(_ water: String, _ start: GeoCoordinate, _ from: String, _ end: GeoCoordinate, _ to: String) {
            (self.water, self.start, self.from, self.end, self.to) = (water, start, from, end, to)
        }
    }

    /// By boat from one country to the other, a photo each 250 m: the bank it is nearer to is its country, as the lookup says. One
    /// answer for 5 km gave whole stretches the other one.
    @Test(arguments: [
        Crossing("Lake Constance", spot(47.6480, 9.4800), "DE", spot(47.5690, 9.3820), "CH"),
        Crossing("Lake Geneva", spot(46.5030, 6.6270), "CH", spot(46.4050, 6.5900), "FR"),
        Crossing("Øresund", spot(56.0310, 12.6200), "DK", spot(56.0420, 12.6880), "SE"),
        Crossing("Strait of Gibraltar", spot(36.0050, -5.6050), "ES", spot(35.8900, -5.5000), "MA"),
    ])
    func onWaterBetweenTwoCountriesEachPhotoKeepsItsOwn(_ trip: Crossing) async throws {
        let a = trip.start, b = trip.end, count = Int(GeoMath.distance(a, b) / 250)
        let truth: @Sendable (GeoCoordinate) -> String = { GeoMath.distance($0, a) < GeoMath.distance($0, b) ? trip.from : trip.to }
        let photos = (0...count).map { i in
            let t = Double(i) / Double(count)
            let place = Self.spot(a.latitude + t * (b.latitude - a.latitude), a.longitude + t * (b.longitude - a.longitude))
            return Request(assetID: AssetID("p\(i)"), coordinate: place)
        }
        let geocoder = Truth(truth)
        let (places, outcome) = try await Self.resolve(photos, geocoder)
        let wrong = photos.filter { places[$0.assetID]?.components.isoCountryCode != truth($0.coordinate) }
        // In the 100 m the line runs through, one answer counts for both sides.
        #expect(wrong.count <= 1, "\(trip.water): \(wrong.count) of \(photos.count)")
        // Both banks of the narrow Øresund lie in one cell of 5 km: on land the country is certain, the town comes with the finer cells.
        var raster = PlaceRaster(map: Self.map, policy: PlaceResolutionPolicy(deepestLevel: .locality, onlineAllowed: true, language: .german), refining: false)
        for photo in photos where outcome.pendingOnline.contains(photo.assetID) {
            let isAtABorder = raster.isAtABorder(photo.coordinate)
            #expect(!isAtABorder, "\(photo.assetID) waits for its town")
        }
        // The price: one lookup for each place on the water, and none is asked for twice.
        let before = Set(photos.map { GeoCell($0.coordinate, sizeMeters: 5_000) }).count
        print("BORDER_WATER \(trip.water): \(photos.count) photos, \(geocoder.calls.count) lookups, one for each 5 km would be \(before)")
        #expect(geocoder.calls.count <= photos.count)
    }

    /// The reference points of the water between countries (`SeaPlaceTests` 20 and 21) lie at a border, those of the open sea do not.
    @Test func openSeaIsNoBorder() {
        var raster = PlaceRaster(map: Self.map, policy: PlaceResolutionPolicy(deepestLevel: .locality, onlineAllowed: true, language: .german), refining: false)
        for point in SeaPlaceTests.points where [20, 21].contains(point.id) || point.expected == .done {
            let isAtABorder = raster.isAtABorder(point.place)
            #expect(isAtABorder == (point.expected != .done), "\(point)")
        }
        // Half way from Dover to Calais, from Rostock to Gedser and from Helsinki to Tallinn.
        for place in [Self.spot(51.045, 1.590), Self.spot(54.380, 12.020), Self.spot(59.800, 24.850)] {
            let isAtABorder = raster.isAtABorder(place)
            #expect(!isAtABorder, "\(place)")
        }
    }

    /// BEFUNDE Z737: the map draws Monaco at many times its size and is sure of it in the French town Cap-d'Ail, more than 3 km from the
    /// drawn border. On Cyprus it is sure of the British base Dhekelia, which has no code of its own; people there are on Cyprus.
    @Test(arguments: [(spot(43.7213, 7.4056), "FR", "MC"), (spot(34.9918, 33.7772), "CY", ""), (spot(19.9158, -75.1439), "CU", "")])
    func whereTheMapDrawsACountryTooLargeTheLookupDecides(_ town: GeoCoordinate, _ country: String, _ drawn: String) async throws {
        let match = Self.map.lookup(town)
        try #require(match.countryIsCertain && match.country?.isoCode == drawn && !Self.map.isNearABorder(town, within: 3_000))
        let requests = (0..<4).map { Request(assetID: AssetID("p\($0)"), coordinate: Fixture.jitter(town, seed: $0, meters: 20)) }
        let (places, outcome) = try await Self.resolve(requests, Truth { _ in country })
        #expect(places.count == 4 && places.values.allSatisfy { $0.components.isoCountryCode == country && $0.components.locality != nil })
        #expect(outcome.pendingOnline.isEmpty)
        // Without an answer the map's word stays, but never an empty code.
        let (unanswered, _) = try await Self.resolve(requests, Truth { _ in nil })
        #expect(unanswered.values.allSatisfy { $0.components.isoCountryCode == (drawn.isEmpty ? nil : drawn) })
    }

    /// The country that runs the base is not where the photo was taken, and an empty code is none, wherever it comes from.
    @Test(arguments: [(spot(34.9918, 33.7772), "GB"), (spot(19.9158, -75.1439), "US"), (spot(34.9918, 33.7772), ""), (spot(43.7213, 7.4056), "")])
    func aFarCountryOrAnEmptyCodeIsNoAnswer(_ place: GeoCoordinate, _ answer: String) async throws {
        let requests = (0..<4).map { Request(assetID: AssetID("p\($0)"), coordinate: Fixture.jitter(place, seed: $0, meters: 20)) }
        let (places, _) = try await Self.resolve(requests, Truth { _ in answer })
        let own = try #require(Self.map.lookup(place).country)
        #expect(places.count == 4)
        #expect(places.values.allSatisfy { $0.components.isoCountryCode == (own.isoCode.isEmpty ? nil : own.isoCode) }, "\(places.values.map(\.components))")
        #expect(places.values.allSatisfy { $0.components.country == own.name(.german) })
        #expect(Self.map.country(code: "") == nil)
    }

    /// Off a base on Cyprus a ship's photo asks about Cyprus.
    @Test(arguments: [spot(34.600, 33.090), spot(34.520, 32.960)]) func offABaseTheCountryBesideItCounts(_ ship: GeoCoordinate) {
        #expect(Self.map.countryOffshore(ship)?.isoCode == "CY")
    }

    /// A boat trip from the beach out to sea: every place on it lies in the map's country or off its coast, so none is left that is neither
    /// counted nor asked about (BEFUNDE Z793: between 1.5 and 3 km there were). Beyond the territorial sea nobody is asked about.
    @Test(arguments: [("FR", spot(43.690, 7.250), -0.0045, 0.0), ("GR", spot(36.450, 28.230), 0.0045, 0.0), ("FI", spot(60.160, 24.950), -0.0045, 0.0),
                      ("AE", spot(25.200, 55.270), 0.0032, -0.0035)])
    func noGapAtTheCoast(_ code: String, _ beach: GeoCoordinate, _ north: Double, _ east: Double) {
        let trip = (0..<24).map { GeoCoordinate(latitude: beach.latitude + Double($0) * north, longitude: beach.longitude + Double($0) * east) }
        let map = Self.map
        #expect(trip.contains { map.lookup($0).country == nil && !map.isOpenWater($0) })
        for (step, place) in trip.enumerated() {
            #expect((map.lookup(place).country ?? map.countryOffshore(place))?.isoCode == code, "step \(step)")
        }
        #expect(map.countryOffshore(Self.spot(45.0, -30.0)) == nil)
    }

    /// Only the few countries the map draws this small are asked about from farther away; in Andorra or Luxembourg nothing changes.
    @Test func onlyTinyCountriesAreInDoubtFromFarther() throws {
        let tiny = ["VA", "MC", "GI", "SM"], larger = ["AD", "LI", "LU", "CH", "SG", "MT"]
        for code in tiny { #expect(Self.map.isDrawnTiny(try #require(Self.map.country(code: code))), "\(code)") }
        for code in larger { #expect(!Self.map.isDrawnTiny(try #require(Self.map.country(code: code))), "\(code)") }
    }

    /// Asked for once: the answer of a small cell is kept, and nothing finer is asked for there at night.
    @Test func aSmallCellIsAskedForOnce() async throws {
        let requests = Self.photos("VA", Self.vatican, each: 6), cache = MemoryPlaceCache()
        let first = Truth(Self.inRome)
        let (places, _) = try await Self.resolve(requests, first, cache: cache)
        #expect(places.values.allSatisfy { $0.precisionMeters == 100 && !$0.needsRefinement(to: 1_000) })
        let second = Truth(Self.inRome)
        _ = try await Self.resolve(requests, second, cache: cache, refining: true)
        #expect(second.calls.isEmpty)
    }

    /// A photo that has its place from a larger cell takes the answer of its small one, also when that was stored before.
    @Test(arguments: [false, true]) func aPlaceFromALargerCellIsReplaced(storedBefore: Bool) async throws {
        let cache = MemoryPlaceCache(), spot = Self.vatican[0], geocoder = Truth(Self.inRome)
        if storedBefore { _ = try await Self.resolve([Request(assetID: "new", coordinate: spot)], geocoder, cache: cache) }
        let old = Request(assetID: "old", coordinate: spot, hasTown: true, isAskedAnew: true)
        let (places, outcome) = try await Self.resolve([old], geocoder, cache: cache)
        #expect(places["old"]?.components.isoCountryCode == "VA")
        #expect(geocoder.calls.count == 1)
        #expect(outcome.pendingOnline.isEmpty)
    }

    /// Without the lookup it keeps the place it has, and waits for nothing.
    @Test func withoutAnAnswerThePlaceStays() async throws {
        let old = Request(assetID: "old", coordinate: Self.vatican[0], hasTown: true, isAskedAnew: true)
        let (places, outcome) = try await Self.resolve([old], FakeGeocoder(failures: [.offline]))
        #expect(places.isEmpty)
        #expect(outcome.pendingOnline.isEmpty && outcome.withoutCountry.isEmpty)
    }

    /// Until the answer is there, the map's own country counts, without a town: the passport misses no country for a night. The answer
    /// replaces it, also where it names the other side.
    @Test func untilTheAnswerTheMapsCountryCounts() async throws {
        let requests = Self.photos("IT", [Self.spot(41.9031, 12.4663), Self.spot(41.9075, 12.4600)], each: 3), cache = MemoryPlaceCache()
        let (early, waiting) = try await Self.resolve(requests, FakeGeocoder(failures: [.offline]), cache: cache)
        #expect(waiting.pendingOnline == Set(requests.map(\.assetID)))
        for request in requests {
            let place = try #require(early[request.assetID])
            #expect(place.components.isoCountryCode == Self.map.lookup(request.coordinate).country?.isoCode)
            #expect(place.components.locality == nil && place.precisionMeters == nil)
        }
        // The next run asks: a country without a town does not count as an answer.
        let again = requests.map { Request(assetID: $0.assetID, coordinate: $0.coordinate, hasCountry: true) }
        let (places, outcome) = try await Self.resolve(again, Truth { _ in "VA" }, cache: cache)
        #expect(outcome.pendingOnline.isEmpty)
        #expect(places.count == requests.count && places.values.allSatisfy { $0.components.isoCountryCode == "VA" && $0.precisionMeters == 100 })
        // With only countries wanted a photo with a country is not asked for again, so it gets none before the answer.
        let (countries, _) = try await Self.resolve(requests, FakeGeocoder(failures: [.offline]), level: .country)
        #expect(countries.isEmpty)
    }

    /// Near a border, where the map is sure of the country, an answer that names none (only a lake, or nothing) takes it from nobody.
    @Test(arguments: [PlaceComponents(inlandWater: "Bodensee"), PlaceComponents(timeZoneIdentifier: "Europe/Zurich")])
    func anAnswerWithoutACountryLeavesTheMaps(_ answer: PlaceComponents) async throws {
        var raster = PlaceRaster(map: Self.map, policy: PlaceResolutionPolicy(deepestLevel: .locality, onlineAllowed: true, language: .german), refining: false)
        let spots = (0..<200).map { Self.spot(47.55 + Double($0 % 20) * 0.008, 9.0 + Double($0 / 20) * 0.05) }.filter { spot in
            let match = Self.map.lookup(GeoCell(spot, sizeMeters: 100).center)
            return raster.isAtABorder(spot) && match.countryIsCertain && match.country != nil
        }
        #expect(spots.count > 3)
        let requests = spots.enumerated().map { Request(assetID: AssetID("p\($0.offset)"), coordinate: $0.element) }
        let (places, _) = try await Self.resolve(requests, FakeGeocoder(answers: spots.map { ($0, answer) }))
        for request in requests {
            #expect(places[request.assetID]?.components.isoCountryCode == Self.map.lookup(request.coordinate).country?.isoCode)
        }
    }

    /// Only countries asked for: the same at a border.
    @Test func countriesAloneAreRightAtABorderToo() async throws {
        let requests = Self.photos("VA", Self.vatican, each: 3) + Self.photos("IT", Self.rome, each: 6)
        let (places, _) = try await Self.resolve(requests, Truth(Self.inRome), level: .country)
        for request in requests { #expect(places[request.assetID]?.components.isoCountryCode == Self.inRome(request.coordinate)) }
    }
}
