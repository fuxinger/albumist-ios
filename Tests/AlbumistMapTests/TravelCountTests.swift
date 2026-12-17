import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap
import AlbumistTestSupport

/// A159 point 4: the one count of trips, countries and towns (`TravelCount`) where it goes beyond the reference's cases
/// (`TravelReferenceBridgeTests`): only the trips Albumist suggests count, the atlas of a year, the same count for the
/// same photos in any order and with photos twice, the map shows the count the app gave it, and a short stop next to an
/// airport is hatched as a change of planes (rule P4-R5), until a tap counts it.
@Suite("One count of trips, countries and towns")
struct TravelCountTests {
    typealias Places = MapFixture.Places

    /// Photos at home in Regensburg every third day of 2023 and 2024, the home Albumist found.
    static let everyday = MapFixture.everyday("home", from: "2023-01-01", to: "2024-12-31", at: Places.regensburg, country: "DE", everyNthDay: 3)
    static let home = DetectedHome(center: Places.regensburg, since: nil, photoDays: 400)

    /// A trip of `days` with eight photos a day at `coordinate`, as the trip detection stores it.
    static func trip(_ id: String, _ days: [String], at coordinate: GeoCoordinate, _ country: String, _ town: String) -> (Trip, [AssetFacts]) {
        let photos = days.flatMap { MapFixture.burst("\(id)-\($0)", count: 8, at: coordinate, day: $0, country: country, town: town) }
        let members = MapFixture.members(photos, of: AlbumistID(id))
        return (MapFixture.trip(AlbumistID(id), members), members)
    }

    static let lisbon = trip("lisbon", ["2023-06-10", "2023-06-11"], at: Places.lisbon, "PT", "Lissabon")
    static let porto = trip("porto", ["2024-05-03", "2024-05-04"], at: Places.porto, "PT", "Porto")
    static let rome = trip("rome", ["2024-09-20", "2024-09-21"], at: Places.rome, "IT", "Rom")

    static func input(_ trips: [(Trip, [AssetFacts])], counted: Set<AlbumistID>? = nil) -> TravelCountInput {
        TravelCountInput(facts: everyday + trips.flatMap(\.1), trips: trips.map(\.0), countedTrips: counted, detectedHome: home,
                         deviceTimeZone: MapFixture.calendar.timeZone, now: MapFixture.date("2024-12-31"))
    }

    /// Rule P4-R2 with T1-F1: a stored trip Albumist does not suggest as a trip (a routine visit, „Keine Reise, hier bin
    /// ich öfter“) counts nowhere; nil counts every stored trip (tests and the map without the app).
    @Test func onlyTheTripsAlbumistSuggestsCount() {
        let some = TravelCount.make(Self.input([Self.lisbon, Self.rome], counted: [AlbumistID("lisbon")]))
        #expect(some.trips.map(\.id) == [AlbumistID("lisbon")])
        #expect(some.countryCodes == ["PT"] && some.towns.map(\.name) == ["Lissabon"])
        let all = TravelCount.make(Self.input([Self.lisbon, Self.rome]))
        #expect(all.trips.map(\.id) == [AlbumistID("lisbon"), AlbumistID("rome")])
        #expect(all.countryCodes == ["PT", "IT"] && all.homeCountry == "DE")
        #expect(TravelCount.make(Self.input([Self.lisbon, Self.rome], counted: [])).trips.isEmpty)
    }

    /// „Mein Reisejahr“: the counted trips whose first photo away from home is in the year; „neu“ are the countries first
    /// visited in that year over all trips; a year without trips is empty; the years newest first.
    @Test func theAtlasOfAYearHoldsTheTripsThatBeganInIt() {
        let count = TravelCount.make(Self.input([Self.lisbon, Self.porto, Self.rome]))
        #expect(count.years == [2024, 2023])
        let year = TravelAtlas(count: count, year: 2024)
        #expect(year.year == 2024 && year.tripCount == 2 && year.countryCodes == ["PT", "IT"])
        #expect(year.newCountryCodes == ["IT"], "Portugal was first visited in 2023")
        #expect(year.cityCount == 2 && year.trips.map(\.place) == ["Porto", "Rom"])
        let first = TravelAtlas(count: count, year: 2023)
        #expect(first.tripCount == 1 && first.newCountryCodes == ["PT"])
        let none = TravelAtlas(count: count, year: 1999)
        #expect(none.year == 1999 && none.tripCount == 0 && none.countryCodes.isEmpty && none.trips.isEmpty)
        let all = TravelAtlas(count: count)
        #expect(all.year == nil && all.tripCount == 3 && all.countryCodes == ["PT", "IT"] && all.cityCount == 3)
        #expect(all.stateCount == 2 && all.sinceYear == 2023 && all.newCountryCodes.isEmpty)
    }

    /// The same photos in another order, and each photo twice (a photo read twice), give the same count.
    @Test func theSamePhotosGiveTheSameCount() {
        let input = Self.input([Self.lisbon, Self.porto, Self.rome])
        let count = TravelCount.make(input)
        var reversed = input
        reversed.facts.reverse()
        reversed.trips.reverse()
        #expect(TravelCount.make(reversed) == count)
        var twice = input
        twice.facts += input.facts
        #expect(TravelCount.make(twice) == count)
    }

    /// Rule P4-R1: the map shows the count the app gave it (`MapInput.count`, the one the atlas shows), not one of its
    /// own.
    @Test func theMapShowsTheCountItIsGiven() {
        let trips = [Self.lisbon, Self.rome]
        let given = TravelCount.make(Self.input(trips, counted: [AlbumistID("rome")]))
        let input = MapInput(facts: Self.everyday + trips.flatMap(\.1), trips: trips.map(\.0), detectedHome: Self.home,
                             calendar: MapFixture.calendar, now: MapFixture.date("2024-12-31"), count: given)
        let summary = MapSummary.build(input)
        #expect(summary.countries.map(\.code) == ["IT"])
        #expect(summary.trips.map(\.id) == [AlbumistID("rome")])
        #expect(summary.numbers.cities == 1)
        var own = input
        own.count = nil
        #expect(MapSummary.build(own).countries.map(\.code) == ["PT", "IT"])
    }

    /// Rule P4-R5 (U1 to U3): a day trip by land from Andalusia to Gibraltar, its photos all next to Gibraltar's airport
    /// and within hours, is hatched like a change of planes; a tap counts it (`countedTransfers`), with its town.
    @Test func aShortStopNextToAnAirportIsHatchedUntilTapped() throws {
        let gibraltar = MapFixture.at(36.1408, -5.3536)
        try #require(Airports.airport(at: gibraltar) != nil, "Gibraltar's airport is not in the table")
        let id = AlbumistID("andalusia")
        var photos = MapFixture.burst("malaga-1", count: 8, at: MapFixture.at(36.7213, -4.4214), day: "2024-04-02", country: "ES", town: "Málaga")
        photos += MapFixture.burst("gib", count: 6, at: gibraltar, day: "2024-04-03", hour: 11, minutes: 20, country: "GI", town: "Gibraltar")
        photos += MapFixture.burst("malaga-2", count: 8, at: MapFixture.at(36.5101, -4.8825), day: "2024-04-04", country: "ES", town: "Marbella")
        let members = MapFixture.members(photos, of: id)
        func count(tapped: Set<String>) -> TravelCount {
            TravelCount.make(TravelCountInput(facts: Self.everyday + members, trips: [MapFixture.trip(id, members)], detectedHome: Self.home,
                                              countedTransfers: tapped, deviceTimeZone: MapFixture.calendar.timeZone,
                                              now: MapFixture.date("2024-12-31")))
        }
        let hatched = count(tapped: [])
        #expect(hatched.countryCodes == ["ES"] && hatched.transferCountries == ["GI"])
        #expect(hatched.towns.map(\.name).sorted() == ["Marbella", "Málaga"])
        let tapped = count(tapped: ["GI"])
        #expect(tapped.countryCodes == ["ES", "GI"] && tapped.transferCountries.isEmpty)
        #expect(tapped.towns.map(\.name).sorted() == ["Gibraltar", "Marbella", "Málaga"])
    }
}
