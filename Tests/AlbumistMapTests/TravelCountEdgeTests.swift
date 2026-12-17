import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap
import AlbumistTestSupport

/// A159 point 4, the one count (`TravelCount`) at its edges, from the second review (Fable, round 1): a change of planes
/// next to home or next to the country the trip went to (B1-F1), out and back through one airport (B1-F2), and a trip
/// to the town that is home today, made before living there (B1-F3).
@Suite("One count: changes of planes and homes")
struct TravelCountEdgeTests {
    typealias Places = MapFixture.Places

    /// Photos at home in Regensburg every third day of 2023 and 2024, the home Albumist found.
    static let everyday = MapFixture.everyday("home", from: "2023-01-01", to: "2024-12-31", at: Places.regensburg, country: "DE", everyNthDay: 3)
    static let home = DetectedHome(center: Places.regensburg, since: nil, photoDays: 400)
    static let newYork = MapFixture.at(40.7580, -73.9855)

    /// The count of one trip of `photos`, made from the home in Regensburg.
    static func count(_ photos: [AssetFacts]) -> TravelCount {
        let id = AlbumistID("trip")
        let members = MapFixture.members(photos, of: id)
        return TravelCount.make(TravelCountInput(facts: everyday + members, trips: [MapFixture.trip(id, members)], detectedHome: home,
                                                 deviceTimeZone: MapFixture.calendar.timeZone, now: MapFixture.date("2024-12-31")))
    }

    /// B1-F1: a drive or a short flight to a hub less than 300 km from home (Prague, about 200 km from Regensburg), then
    /// on to New York: Prague is a change of planes, though home is near it.
    @Test func aHubNearHomeIsAChangeOfPlanes() throws {
        let prague = MapFixture.at(50.1008, 14.2600)
        try #require(Airports.airport(at: prague) != nil, "Prague's airport is not in the table")
        try #require(GeoMath.distance(Places.regensburg, prague) < 300_000)
        var photos = MapFixture.burst("prg", count: 4, at: prague, day: "2024-03-01", hour: 7, minutes: 10, country: "CZ", town: "Prag")
        photos += MapFixture.burst("nyc-1", count: 8, at: Self.newYork, day: "2024-03-03", country: "US", town: "New York")
        photos += MapFixture.burst("nyc-2", count: 8, at: Self.newYork, day: "2024-03-04", country: "US", town: "New York")
        let count = Self.count(photos)
        #expect(count.countryCodes == ["US"])
        #expect(count.transferCountries == ["CZ"])
        #expect(count.towns.map(\.name) == ["New York"])
    }

    /// B1-F1: the airport is the gate to the neighbouring country (Geneva's airport, then by road to Chamonix, about 60 km
    /// away): Switzerland is a change of planes, France visited; the same photos in reverse order count the same.
    @Test func anAirportNextToTheCountryOfTheTripIsAChangeOfPlanes() throws {
        let geneva = MapFixture.at(46.2381, 6.1090), chamonix = MapFixture.at(45.9237, 6.8694)
        try #require(Airports.airport(at: geneva) != nil, "Geneva's airport is not in the table")
        var photos = MapFixture.burst("gva", count: 3, at: geneva, day: "2024-02-03", hour: 9, minutes: 10, country: "CH", town: "Genf")
        photos += MapFixture.burst("cham-1", count: 8, at: chamonix, day: "2024-02-04", country: "FR", town: "Chamonix")
        photos += MapFixture.burst("cham-2", count: 8, at: chamonix, day: "2024-02-08", country: "FR", town: "Chamonix")
        let count = Self.count(photos)
        #expect(count.countryCodes == ["FR"] && count.transferCountries == ["CH"])
        #expect(count.towns.map(\.name) == ["Chamonix"])
        #expect(Self.count(Array(photos.reversed())) == count)
    }

    /// Fable round 2, R2-1: a stop by land in Salzburg's old town, within the airport's radius, on the first day, then
    /// Ljubljana: rule P4-R5 (U1 to U3) hatches Austria, as it would a change of planes there; a tap counts it, with its
    /// town. Gibraltar as the last place of a trip is hatched the same way.
    @Test func aShortStopByLandNextToAnAirportIsHatched() throws {
        let salzburg = MapFixture.at(47.8000, 13.0440), ljubljana = MapFixture.at(46.0569, 14.5058)
        try #require(Airports.airport(at: salzburg) != nil, "Salzburg's airport is not in the table")
        var photos = MapFixture.burst("sbg", count: 6, at: salzburg, day: "2024-07-01", hour: 10, minutes: 20, country: "AT", town: "Salzburg")
        photos += MapFixture.burst("lju-1", count: 8, at: ljubljana, day: "2024-07-02", country: "SI", town: "Ljubljana")
        photos += MapFixture.burst("lju-2", count: 8, at: ljubljana, day: "2024-07-03", country: "SI", town: "Ljubljana")
        let count = Self.count(photos)
        #expect(count.countryCodes == ["SI"] && count.transferCountries == ["AT"])
        #expect(count.towns.map(\.name) == ["Ljubljana"])
        let id = AlbumistID("trip")
        let members = MapFixture.members(photos, of: id)
        let tapped = TravelCount.make(TravelCountInput(facts: Self.everyday + members, trips: [MapFixture.trip(id, members)],
                                                       detectedHome: Self.home, countedTransfers: ["AT"],
                                                       deviceTimeZone: MapFixture.calendar.timeZone, now: MapFixture.date("2024-12-31")))
        #expect(tapped.countryCodes == ["AT", "SI"] && tapped.transferCountries.isEmpty)
        #expect(tapped.towns.map(\.name).sorted() == ["Ljubljana", "Salzburg"])
        let gibraltar = MapFixture.at(36.1408, -5.3536)
        try #require(Airports.airport(at: gibraltar) != nil, "Gibraltar's airport is not in the table")
        var andalusia = MapFixture.burst("malaga", count: 8, at: MapFixture.at(36.7213, -4.4214), day: "2024-04-02", country: "ES", town: "Málaga")
        andalusia += MapFixture.burst("gib", count: 6, at: gibraltar, day: "2024-04-03", hour: 11, minutes: 20, country: "GI", town: "Gibraltar")
        let end = Self.count(andalusia)
        #expect(end.countryCodes == ["ES"] && end.transferCountries == ["GI"])
    }

    /// Fable round 2, R2-2: two photos at Munich's airport (home country), a change of planes in Zurich, then Bregenz,
    /// near both: Zurich is still only a change of planes.
    @Test func aChangeOfPlanesBetweenNearPlacesIsHatched() throws {
        let munichAirport = MapFixture.at(48.3538, 11.7861), zurich = MapFixture.at(47.4582, 8.5555), bregenz = MapFixture.at(47.5031, 9.7471)
        try #require(Airports.airport(at: zurich) != nil, "Zurich's airport is not in the table")
        var photos = MapFixture.burst("muc", count: 2, at: munichAirport, day: "2024-05-01", hour: 6, minutes: 10, country: "DE", town: "Freising")
        photos += MapFixture.burst("zrh", count: 3, at: zurich, day: "2024-05-01", hour: 9, minutes: 30, country: "CH", town: "Kloten")
        photos += MapFixture.burst("bre-1", count: 8, at: bregenz, day: "2024-05-02", country: "AT", town: "Bregenz")
        photos += MapFixture.burst("bre-2", count: 8, at: bregenz, day: "2024-05-03", country: "AT", town: "Bregenz")
        let count = Self.count(photos)
        #expect(count.countryCodes == ["AT"] && count.transferCountries == ["CH"])
        #expect(count.towns.map(\.name) == ["Bregenz"])
    }

    /// B1-F2: out and back through Doha, ten days apart, an evening at the airport each way: two changes of planes, not a
    /// visit. Each stay counts for itself (U2: less than a day at the airport), not the days between them.
    @Test func outAndBackThroughOneAirportIsAChangeOfPlanes() throws {
        let doha = MapFixture.at(25.2731, 51.6081), bangkok = MapFixture.at(13.7563, 100.5018)
        try #require(Airports.airport(at: doha) != nil, "Doha's airport is not in the table")
        var photos = MapFixture.burst("doh-out", count: 3, at: doha, day: "2024-02-10", hour: 18, minutes: 30, country: "QA", town: "Doha")
        photos += MapFixture.burst("bkk-1", count: 8, at: bangkok, day: "2024-02-12", country: "TH", town: "Bangkok")
        photos += MapFixture.burst("bkk-2", count: 8, at: bangkok, day: "2024-02-18", country: "TH", town: "Bangkok")
        photos += MapFixture.burst("doh-back", count: 3, at: doha, day: "2024-02-20", hour: 18, minutes: 30, country: "QA", town: "Doha")
        let count = Self.count(photos)
        #expect(count.countryCodes == ["TH"] && count.transferCountries == ["QA"])
        #expect(count.towns.map(\.name) == ["Bangkok"])
    }

    /// Fable B1-W2: a trip over New Year (Rome on 28 December, Paris on 2 January) is in the atlas of the year it began,
    /// with both countries new there; the next year has no atlas of its own.
    @Test func aTripOverNewYearIsInTheAtlasOfTheYearItBegan() {
        var photos = MapFixture.burst("rome", count: 8, at: Places.rome, day: "2023-12-28", country: "IT", town: "Rom")
        photos += MapFixture.burst("paris", count: 8, at: MapFixture.at(48.8566, 2.3522), day: "2024-01-02", country: "FR", town: "Paris")
        let count = Self.count(photos)
        #expect(count.years == [2023] && count.countryCodes == ["IT", "FR"])
        let year = TravelAtlas(count: count, year: 2023)
        #expect(year.tripCount == 1 && year.countryCodes == ["IT", "FR"] && year.newCountryCodes == ["IT", "FR"])
        let next = TravelAtlas(count: count, year: 2024)
        #expect(next.tripCount == 0 && next.countryCodes.isEmpty && next.newCountryCodes.isEmpty)
    }

    /// B1-F3: Vienna until 2019, Munich since 2020. A trip to Munich in 2015 is a trip there, near today's flat or not
    /// (rule P4-R7 and the reference's case C9 go by the home of the time); the map draws none of its photos near today's
    /// home (it stays private). On a trip made from today's home, photos near it are taken at home.
    @Test func aTripToTodaysHomeTownBeforeLivingThereCounts() {
        func place(_ id: String, _ center: GeoCoordinate, _ code: String, _ town: String) -> HomePlace {
            HomePlace(id: AlbumistID(id), center: center,
                      components: PlaceComponents(isoCountryCode: code, country: code, locality: town, timeZoneIdentifier: "Europe/Berlin"))
        }
        let vienna = MapFixture.at(48.208, 16.373), munich = MapFixture.at(48.137, 11.575)
        let former = FormerHome(place: place("v", vienna, "AT", "Wien"), from: MapFixture.date("2012-01-01"), until: MapFixture.date("2019-12-31"))
        let settings = HomeSettings(mode: .confirmed, confirmed: place("m", munich, "DE", "München"), confirmedFrom: MapFixture.date("2020-01-01"),
                                    former: [former])
        func input(_ spot: GeoCoordinate, year: String) -> (TravelCountInput, Trip) {
            let id = AlbumistID("munich-\(year)")
            let photos = MapFixture.burst("m1", count: 8, at: spot, day: "\(year)-05-02", country: "DE", town: "München")
                + MapFixture.burst("m2", count: 8, at: spot, day: "\(year)-05-03", country: "DE", town: "München")
            let members = MapFixture.members(photos, of: id)
            let trip = MapFixture.trip(id, members)
            return (TravelCountInput(facts: members, trips: [trip], homeSettings: settings, deviceTimeZone: MapFixture.calendar.timeZone,
                                     now: MapFixture.date("2024-12-31")), trip)
        }
        let nearFlat = MapFixture.at(48.165, 11.600), farther = MapFixture.at(48.137, 11.700)
        for spot in [nearFlat, farther] {
            let count = TravelCount.make(input(spot, year: "2015").0)
            #expect(count.trips.count == 1 && count.sinceYear == 2015)
            #expect(count.towns.map(\.name) == ["München"] && count.countryCodes.isEmpty && count.homeCountry == "DE")
        }
        let (before, trip) = input(nearFlat, year: "2015")
        let map = MapSummary.build(MapInput(facts: before.facts, trips: [trip], homeSettings: settings, calendar: MapFixture.calendar,
                                            now: MapFixture.date("2024-12-31")))
        #expect(map.trips.isEmpty, "the map draws no photo near today's home")
        #expect(TravelCount.make(input(nearFlat, year: "2021").0).trips.isEmpty, "made from today's home: taken at home")
        #expect(TravelCount.make(input(farther, year: "2021").0).trips.count == 1)
    }
}
