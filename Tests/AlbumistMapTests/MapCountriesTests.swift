import Foundation
import Testing
import AlbumistCore
@testable import AlbumistMap
import AlbumistTestSupport

/// The visited countries and towns of the one count (`TravelCount`, A159 point 4), rule by rule: from GPS places only,
/// without photos in flight, without disputed areas, three photos on one trip, by first visit.
@Suite("Map countries")
struct MapCountriesTests {
    typealias Places = MapFixture.Places

    /// One photo of `trip` with a place as `source` gives it (a GPS place unless stated).
    static func fact(_ id: String, _ date: String?, _ code: String?, town: String? = nil, disputed: String? = nil,
                     source: PlaceSource = .gpsReverseGeocoded, trip: String = "trip", at coordinate: GeoCoordinate = Places.rome) -> AssetFacts {
        let place = PlaceComponents(isoCountryCode: code, country: code ?? disputed, locality: town, disputedArea: disputed)
        return AssetFacts(asset: AssetSnapshot(id: AssetID(id), kind: .image, creationDate: date.map(MapFixture.date), location: coordinate),
                          place: place, placeSource: source, tripID: AlbumistID(trip), contentKnown: true)
    }

    static func facts(_ prefix: String, _ count: Int, _ date: String?, _ code: String?, town: String? = nil, disputed: String? = nil,
                      source: PlaceSource = .gpsReverseGeocoded, trip: String = "trip") -> [AssetFacts] {
        (0..<count).map { fact("\(prefix)-\($0)", date, code, town: town, disputed: disputed, source: source, trip: trip) }
    }

    /// The count of `facts` on the trips they name, with no home known. `airborne`: those taken in flight, said here (they
    /// all lie in Rome, whatever their places say); `zone`: the iPhone's.
    static func count(_ facts: [AssetFacts], airborne: Set<AssetID> = [], zone: TimeZone = MapFixture.utc, minimumPhotos: Int = 3) -> TravelCount {
        var rules = TravelCount.Rules()
        rules.minimumPhotos = minimumPhotos
        var members: [AlbumistID: [AssetFacts]] = [:]
        for fact in facts { if let trip = fact.tripID { members[trip, default: []].append(fact) } }
        let trips = members.map { MapFixture.trip($0.key, $0.value) }
        return TravelCount.make(TravelCountInput(facts: facts, trips: trips, deviceTimeZone: zone, now: MapFixture.date("2024-12-31"), rules: rules),
                                flights: FlightJudgement(airborne: airborne))
    }

    /// A small library: everyday photos at home in Germany, a trip to Iceland, one to Portugal, one to Rome with two photos
    /// (too few for a country and a town).
    static var library: [AssetFacts] {
        MapFixture.everyday("home", from: "2023-01-01", to: "2023-01-10", at: Places.regensburg, country: "DE")
            + MapFixture.burst("rvk", count: 5, at: Places.reykjavik, day: "2023-06-14", country: "IS", town: "Reykjavík", trip: AlbumistID("iceland"))
            + MapFixture.burst("vik", count: 4, at: Places.vik, day: "2023-06-16", country: "IS", town: "Vík", trip: AlbumistID("iceland"))
            + MapFixture.burst("lis", count: 6, at: Places.lisbon, day: "2024-04-02", country: "PT", town: "Lissabon", trip: AlbumistID("portugal"))
            + MapFixture.burst("rom", count: 2, at: Places.rome, day: "2024-09-01", country: "IT", town: "Rom", trip: AlbumistID("rome"))
    }

    @Test func countsTheCountriesAndTownsOfTheTrips() throws {
        let count = Self.count(Self.library)
        #expect(count.countries.map(\.code) == ["IS", "PT"])
        let iceland = try #require(count.countries.first)
        #expect(iceland.firstVisit.date == MapFixture.date("2023-06-14 10:00") && iceland.firstVisit.year == 2023)
        #expect(iceland.photoCount == 9 && iceland.tripIDs.map(\.rawValue) == ["iceland"])
        #expect(count.countries[1].photoCount == 6 && count.countries[1].tripIDs.map(\.rawValue) == ["portugal"])
        #expect(Set(count.towns.map(\.name)) == ["Reykjavík", "Vík", "Lissabon"])
        #expect(count.trips.map(\.id.rawValue) == ["iceland", "portugal", "rome"] && count.sinceYear == 2023)
    }

    /// The year of the first visit is that of the clock where the photo was taken (`AssetFacts.timeZone`, as the app's
    /// albums count it). Of a photo whose clock is not known: the clock most of the trip's photos have, and only on a trip
    /// where none is known the iPhone's.
    @Test func theFirstVisitsYearIsThatOfThePhotosClock() throws {
        let tokyo = try #require(TimeZone(identifier: "Asia/Tokyo"))
        // 16:30 UTC on New Year's Eve: 01:30 on 1 January 2020 in Tokyo.
        let unknownClock = Self.facts("tokyo", 3, "2019-12-31 16:30", "JP", town: "Tokio")
        #expect(Self.count(unknownClock, zone: tokyo).countries.map(\.firstVisit.year) == [2020])
        #expect(Self.count(unknownClock, zone: MapFixture.utc).countries.map(\.firstVisit.year) == [2019])
        func onTokyosClock(_ facts: [AssetFacts]) -> [AssetFacts] {
            facts.map { fact in
                var fact = fact
                fact.timeZone = tokyo
                return fact
            }
        }
        let known = Self.count(onTokyosClock(unknownClock), zone: MapFixture.utc)
        #expect(known.countries.map(\.firstVisit.year) == [2020] && known.sinceYear == 2020 && known.years == [2020])
        let later = onTokyosClock(Self.facts("later", 3, "2020-01-02 03:00", "JP", town: "Tokio"))
        #expect(Self.count(unknownClock + later, zone: MapFixture.utc).countries.map(\.firstVisit.year) == [2020], "the trip's clock comes first")
    }

    /// A place guessed from the picture or not resolved yet counts for nothing, one the user chose does.
    @Test func onlyPlacesFromGPSCount() {
        let count = Self.count(Self.facts("guess", 5, "2023-05-01 10:00", "FR", town: "Paris", source: .contentInferred)
            + Self.facts("unresolved", 5, "2023-05-01 10:00", "BE", town: "Brügge", source: .gpsUnresolved)
            + Self.facts("chosen", 3, "2023-05-02 10:00", "ES", town: "Sevilla", source: .userAssigned))
        #expect(count.countries.map(\.code) == ["ES"] && count.towns.map(\.name) == ["Sevilla"])
    }

    /// A photo taken in flight makes no country and no town, and a country's first visit is its first photo on the ground.
    @Test func photosInFlightCountForNothing() throws {
        // Three photos over Greece, one of them from the plane: two are too few.
        var facts = Self.facts("gr", 3, "2023-07-01 10:00", "GR", town: "Athen")
        // Iceland: the photo from the plane on approach is the earliest and the only one of Keflavík.
        facts += Self.facts("is", 3, "2023-06-14 10:00", "IS", town: "Reykjavík") + [Self.fact("approach", "2023-06-14 08:00", "IS", town: "Keflavík")]
        let count = Self.count(facts, airborne: ["gr-0", "approach"])
        #expect(count.countries.map(\.code) == ["IS"] && count.towns.map(\.name) == ["Reykjavík"])
        let iceland = try #require(count.countries.first)
        #expect(iceland.firstVisit.date == MapFixture.date("2023-06-14 10:00") && iceland.photoCount == 3)
        // On the ground all of them count, and the photo on approach is the first visit.
        let ground = Self.count(facts)
        #expect(ground.countries.map(\.code) == ["IS", "GR"] && ground.countries.first?.firstVisit.date == MapFixture.date("2023-06-14 08:00"))
    }

    /// A disputed area is no country (decision Fuchs 18.11.2026), its towns count; a place with neither a code nor an area
    /// is nowhere, and its name makes no town.
    @Test func aDisputedAreaIsNoCountryButItsTownsCount() {
        let count = Self.count(Self.facts("yalta", 6, "2021-08-01 10:00", nil, town: "Jalta", disputed: "crimea")
            + Self.facts("prizren", 4, "2021-09-01 10:00", nil, town: "Prizren", disputed: "kosovo")
            + Self.facts("kyiv", 3, "2021-07-01 10:00", "UA", town: "Kyjiw")
            + Self.facts("nowhere", 3, "2021-07-02 10:00", nil, town: "Atlantis"))
        #expect(count.countries.map(\.code) == ["UA"])
        #expect(Set(count.towns.map(\.name)) == ["Jalta", "Prizren", "Kyjiw"])
    }

    /// Photos without a date count for no country and no town, and do not fill up the three a country needs.
    @Test func photosWithoutADateCountForNothing() throws {
        let undated = Self.facts("no", 4, nil, "NO", town: "Oslo") + Self.facts("se", 2, nil, "SE", town: "Malmö")
        let one = undated + [Self.fact("se-dated", "2023-02-03 09:15", "SE", town: "Malmö")]
        #expect(Self.count(undated).countries.isEmpty && Self.count(undated).trips.isEmpty)
        #expect(Self.count(one).countries.isEmpty && Self.count(one).towns.isEmpty)
        let sweden = try #require(Self.count(undated + Self.facts("dated", 3, "2023-02-03 09:15", "SE", town: "Malmö")).countries.first)
        #expect(sweden.code == "SE" && sweden.photoCount == 3 && sweden.firstVisit.date == MapFixture.date("2023-02-03 09:15"))
    }

    @Test func aPhotoListedTwiceCountsOnce() throws {
        let one = Self.fact("same", "2023-03-01 10:00", "FI", town: "Helsinki")
        let estonia = Self.facts("ee", 3, "2023-03-02 10:00", "EE", town: "Tallinn")
        let count = Self.count([one, one, one] + estonia + [estonia[0]])
        #expect(count.countries.map(\.code) == ["EE"] && count.towns.map(\.name) == ["Tallinn"])
        #expect(try #require(count.countries.first).photoCount == 3)
    }

    /// Trips that begin at the same moment come in the order of their ids, in a country's list and in the atlas's, in
    /// whatever order the photos are read.
    @Test func tripsAreOrderedByStartThenID() throws {
        let facts = Self.facts("b", 3, "2022-05-01 10:00", "IT", trip: "trip-b") + Self.facts("a", 3, "2022-05-01 10:00", "IT", trip: "trip-a")
            + Self.facts("c", 3, "2020-05-01 10:00", "IT", trip: "trip-c")
        for list in [facts, Array(facts.reversed()), HandBuilt.shuffled(facts, seed: 4)] {
            let count = Self.count(list)
            let italy = try #require(count.countries.first)
            #expect(italy.tripIDs.map(\.rawValue) == ["trip-c", "trip-a", "trip-b"] && count.trips.map(\.id) == italy.tripIDs)
            #expect(italy.photoCount == 9 && italy.firstVisit.date == MapFixture.date("2020-05-01 10:00"))
            #expect(TravelAtlas(count: count).trips.compactMap(\.tripID) == italy.tripIDs)
        }
    }

    @Test func orderIsFirstVisitThenCode() {
        let count = Self.count(Self.facts("ch", 3, "2023-08-01 10:00", "CH") + Self.facts("at", 3, "2023-08-01 10:00", "AT")
            + Self.facts("li", 3, "2023-07-31 10:00", "LI"))
        #expect(count.countries.map(\.code) == ["LI", "AT", "CH"])
    }

    @Test func territoriesAreCountriesButNoStates() {
        let count = Self.count(Self.facts("pr", 3, "2024-02-01 10:00", "PR", town: "San Juan")
            + Self.facts("gl", 3, "2024-03-01 10:00", "GL", town: "Nuuk"))
        #expect(count.countries.map(\.code) == ["PR", "GL"] && count.stateCount == 0 && count.continents == [.northAmerica])
    }

    @Test func theSameInputInAnyOrderGivesTheSameCount() {
        let more = Self.library + Self.facts("ch", 3, "2023-08-01 10:00", "CH", trip: "x") + Self.facts("at", 3, "2023-08-01 10:00", "AT", trip: "y")
            + Self.facts("at2", 1, "2023-08-01 10:00", "AT", trip: "x")
        let airborne: Set<AssetID> = ["rvk-0", "lis-3"]
        let reference = Self.count(more, airborne: airborne)
        #expect(reference.countries.map(\.code) == ["IS", "AT", "CH", "PT"])
        for seed in UInt64(1)...5 {
            #expect(Self.count(HandBuilt.shuffled(more, seed: seed), airborne: airborne) == reference)
        }
    }

    /// Frankfurt in Germany and in the US are two towns; a place without a town's name, or with an empty one, is none.
    @Test func townsAreCountedPerCountry() {
        let count = Self.count(Self.facts("ffm", 3, "2023-01-01 10:00", "DE", town: "Frankfurt")
            + Self.facts("ffm-us", 3, "2023-02-01 10:00", "US", town: "Frankfurt")
            + Self.facts("again", 3, "2023-03-01 10:00", "DE", town: "Frankfurt") + Self.facts("plain", 3, "2023-03-01 10:00", "DE")
            + Self.facts("empty", 3, "2023-03-01 10:00", "DE", town: ""))
        #expect(count.towns == [TravelCount.Town(country: "DE", name: "Frankfurt"), TravelCount.Town(country: "US", name: "Frankfurt")])
        #expect(count.trips.first?.towns[TravelCount.Town(country: "DE", name: "Frankfurt")] == 6)
    }

    /// Three photos on one trip (rule P4-R3 with T1-F3 b): two trips with two photos each make no country and no town.
    @Test func theThreePhotosAreOfOneTrip() {
        let first = Self.facts("one", 2, "2022-05-01 10:00", "DK", town: "Skagen", trip: "first")
        let second = Self.facts("two", 2, "2023-05-01 10:00", "DK", town: "Skagen", trip: "second")
        let apart = Self.count(first + second)
        #expect(apart.trips.count == 2 && apart.countries.isEmpty && apart.towns.isEmpty)
        let third = Self.facts("three", 1, "2023-05-01 11:00", "DK", town: "Skagen", trip: "second")
        #expect(Self.count(first + second + third).countries.map(\.photoCount) == [3], "the second trip has three")
    }

    @Test func minimumPhotosIsAParameter() {
        let facts = Self.facts("one", 1, "2023-01-01 10:00", "MT") + Self.facts("three", 3, "2023-02-01 10:00", "CY")
        #expect(Self.count(facts).countries.map(\.code) == ["CY"])
        #expect(Self.count(facts, minimumPhotos: 1).countries.map(\.code) == ["MT", "CY"])
        #expect(Self.count(facts, minimumPhotos: 4).countries.isEmpty)
    }

    /// `PlaceComponents.init` makes codes upper case; a place decoded from storage might not be.
    @Test func aLowerCaseCodeIsTheSameCountry() {
        var lower = Self.facts("lower", 2, "2023-01-01 10:00", "NL", town: "Utrecht")
        for i in lower.indices { lower[i].place?.isoCountryCode = "nl" }
        let count = Self.count(lower + [Self.fact("upper", "2023-01-02 10:00", "NL", town: "Utrecht")])
        #expect(count.countries.map(\.code) == ["NL"] && count.stateCount == 1)
        #expect(count.towns == [TravelCount.Town(country: "NL", name: "Utrecht")])
    }

    @Test func emptyInputAndASinglePhoto() {
        let none = Self.count([])
        #expect(none == TravelCount() && none.years.isEmpty && none.sinceYear == nil && none.longestTrip == nil)
        let atlas = TravelAtlas(count: none)
        #expect(atlas.isEmpty && atlas.firstTrip == nil && atlas.longestTrip == nil && atlas.favoriteTripCity == nil)
        let one = Self.count([Self.fact("one", "2023-01-01 10:00", "DK", town: "Kopenhagen")])
        #expect(one.trips.count == 1 && one.countries.isEmpty && one.towns.isEmpty && one.sinceYear == 2023)
        #expect(Self.count([Self.fact("one", "2023-01-01 10:00", "DK", town: "Kopenhagen")], airborne: ["one"]).trips.isEmpty)
    }
}
