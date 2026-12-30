import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap
import AlbumistTestSupport

/// A159 point 4, the one count (`TravelCount`) at its edges, from the second review (Fable, rounds 1 and 2) and the rule of
/// a change of planes as the Test strand put it (P4-R5-NEU.md: between two flights), with the app's own airports and
/// its own judgement of photos taken in flight: a change of planes next to home (B1-F1), an airport left or reached by
/// land and a short stop by land next to an airport (R2-1), a change of planes with a flight on one side only (R2-2),
/// out and back through one airport (B1-F2), and a trip to the town that is home today, made before living there (B1-F3).
@Suite("One count: changes of planes and homes")
struct TravelCountEdgeTests {
    typealias Places = MapFixture.Places

    /// Photos at home in Regensburg every third day of 2023 and 2024, the home Albumist found.
    static let everyday = MapFixture.everyday("home", from: "2023-01-01", to: "2024-12-31", at: Places.regensburg, country: "DE", everyNthDay: 3)
    static let home = DetectedHome(center: Places.regensburg, since: nil, photoDays: 400)
    static let newYork = MapFixture.at(40.7580, -73.9855)

    /// The count of one trip of `photos`, made from the home in Regensburg: `high` taken in flight (10,000 m up),
    /// `tapped` counted with a tap.
    static func count(_ photos: [AssetFacts], high: [AssetFacts] = [], tapped: Set<String> = [],
                      rules: TravelCount.Rules = .init()) -> TravelCount {
        let id = AlbumistID("trip")
        let members = MapFixture.members(photos + high, of: id)
        let altitudes = Dictionary(uniqueKeysWithValues: high.map { ($0.id, 10_000.0) })
        return TravelCount.make(TravelCountInput(facts: everyday + members, trips: [MapFixture.trip(id, members)], detectedHome: home,
                                                 countedTransfers: tapped, altitudes: altitudes, deviceTimeZone: MapFixture.calendar.timeZone,
                                                 now: MapFixture.date("2024-12-31"), rules: rules))
    }

    /// The rules with T1-F11 b: a flight on one side of a change of planes is enough.
    static var oneSide: TravelCount.Rules {
        var rules = TravelCount.Rules()
        rules.flightOnBothSides = false
        return rules
    }

    /// One picture of Zermatt loaded five times and four photos of Cahors: the trip went to Cahors, as its map says (Z778).
    @Test func copiesAreNoMainPlace() throws {
        let zermatt = MapFixture.at(46.0207, 7.7491), noon = MapFixture.date("2024-05-02").addingTimeInterval(43_200.25)
        let copies = (0..<5).map { MapFixture.photo("zer-\($0)", at: noon, zermatt, country: "CH", town: "Zermatt") }
        let cahors = MapFixture.burst("cah", count: 4, at: MapFixture.at(44.4475, 1.4419), day: "2024-05-04", minutes: 120, country: "FR", town: "Cahors")
        let count = Self.count(copies + cahors), trip = try #require(count.trips.first)
        #expect(trip.mainPlace == "Cahors" && trip.mainCountry == "FR" && count.countryCodes == ["FR"])
    }

    /// B1-F1: a drive or a short flight to a hub less than 300 km from home (Prague, about 200 km from Regensburg), then
    /// on to New York: Prague is a change of planes, though home is near it (S3: home farther than 173 km, S4: New York).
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

    /// B1-F1 and P4-R5 U4 (case C50): Geneva's airport, then by road to Chamonix, about 60 km away: the airport was left
    /// by land, so Switzerland is visited (T1-F11 a), with its town; the same photos in reverse order count the same.
    /// With T1-F11 b the flight there is enough: Switzerland is hatched.
    @Test func anAirportLeftByLandIsAVisit() throws {
        let geneva = MapFixture.at(46.2381, 6.1090), chamonix = MapFixture.at(45.9237, 6.8694)
        try #require(Airports.airport(at: geneva) != nil, "Geneva's airport is not in the table")
        var photos = MapFixture.burst("gva", count: 3, at: geneva, day: "2024-02-03", hour: 9, minutes: 10, country: "CH", town: "Genf")
        photos += MapFixture.burst("cham-1", count: 8, at: chamonix, day: "2024-02-04", country: "FR", town: "Chamonix")
        photos += MapFixture.burst("cham-2", count: 8, at: chamonix, day: "2024-02-08", country: "FR", town: "Chamonix")
        let count = Self.count(photos)
        #expect(Set(count.countryCodes) == ["CH", "FR"] && count.transferCountries.isEmpty)
        #expect(count.towns.map(\.name).sorted() == ["Chamonix", "Genf"])
        #expect(Self.count(Array(photos.reversed())) == count)
        let oneSide = Self.count(photos, rules: Self.oneSide)
        #expect(oneSide.countryCodes == ["FR"] && oneSide.transferCountries == ["CH"])
    }

    /// Fable round 2, R2-1, and P4-R5 U4 (cases C27 to C29, C49): a stop by land in Salzburg's old town, within the
    /// airport's radius, on the first day (home 152 km away, less than the 173 km from which a flight is quicker), then
    /// Ljubljana: Austria is visited, with its town. A day trip by land from Andalusia to Gibraltar, every photo next to
    /// its airport, is a visit in the middle of a trip and at its end too (T1-F11 a; with b it is hatched there).
    @Test func aShortStopByLandNextToAnAirportIsAVisit() throws {
        let salzburg = MapFixture.at(47.8000, 13.0440), ljubljana = MapFixture.at(46.0569, 14.5058)
        try #require(Airports.airport(at: salzburg) != nil, "Salzburg's airport is not in the table")
        try #require(GeoMath.distance(Places.regensburg, salzburg) < TravelCount.Rules().homeFlightMeters)
        var photos = MapFixture.burst("sbg", count: 6, at: salzburg, day: "2024-07-01", hour: 10, minutes: 20, country: "AT", town: "Salzburg")
        photos += MapFixture.burst("lju-1", count: 8, at: ljubljana, day: "2024-07-02", country: "SI", town: "Ljubljana")
        photos += MapFixture.burst("lju-2", count: 8, at: ljubljana, day: "2024-07-03", country: "SI", town: "Ljubljana")
        let count = Self.count(photos)
        #expect(count.countryCodes == ["AT", "SI"] && count.transferCountries.isEmpty)
        #expect(count.towns.map(\.name).sorted() == ["Ljubljana", "Salzburg"])
        let gibraltar = MapFixture.at(36.1408, -5.3536)
        try #require(Airports.airport(at: gibraltar) != nil, "Gibraltar's airport is not in the table")
        let malaga = MapFixture.burst("malaga", count: 8, at: MapFixture.at(36.7213, -4.4214), day: "2024-04-02", country: "ES", town: "Málaga")
        let day = MapFixture.burst("gib", count: 6, at: gibraltar, day: "2024-04-03", hour: 11, minutes: 20, country: "GI", town: "Gibraltar")
        let marbella = MapFixture.burst("marbella", count: 8, at: MapFixture.at(36.5101, -4.8825), day: "2024-04-04", country: "ES", town: "Marbella")
        let middle = Self.count(malaga + day + marbella)
        #expect(middle.countryCodes == ["ES", "GI"] && middle.transferCountries.isEmpty)
        #expect(middle.towns.map(\.name).sorted() == ["Gibraltar", "Marbella", "Málaga"])
        let end = Self.count(malaga + day)
        #expect(end.countryCodes == ["ES", "GI"] && end.transferCountries.isEmpty)
        let endOneSide = Self.count(malaga + day, rules: Self.oneSide)
        #expect(endOneSide.countryCodes == ["ES"] && endOneSide.transferCountries == ["GI"])
    }

    /// Fable round 2, R2-2, and P4-R5 S1 (cases C48, C48b): two photos at Munich's airport (home country), three at
    /// Zurich's three hours later, then Bregenz, near both. Without a photo taken in flight, both ways could have been by
    /// land: Switzerland is visited, with its town. With a window photo on the way there and on the way on, Zurich was a
    /// change of planes: hatched, until a tap counts it. A window photo on one side only is not enough (T1-F11 a).
    @Test func aChangeOfPlanesNeedsAFlightOnBothSides() throws {
        let munichAirport = MapFixture.at(48.3538, 11.7861), zurich = MapFixture.at(47.4582, 8.5555), bregenz = MapFixture.at(47.5031, 9.7471)
        try #require(Airports.airport(at: zurich) != nil, "Zurich's airport is not in the table")
        var photos = MapFixture.burst("muc", count: 2, at: munichAirport, day: "2024-05-01", hour: 6, minutes: 10, country: "DE", town: "Freising")
        photos += MapFixture.burst("zrh", count: 3, at: zurich, day: "2024-05-01", hour: 9, minutes: 30, country: "CH", town: "Kloten")
        photos += MapFixture.burst("bre-1", count: 8, at: bregenz, day: "2024-05-02", country: "AT", town: "Bregenz")
        photos += MapFixture.burst("bre-2", count: 8, at: bregenz, day: "2024-05-03", country: "AT", town: "Bregenz")
        let byLand = Self.count(photos)
        #expect(byLand.countryCodes == ["CH", "AT"] && byLand.transferCountries.isEmpty)
        #expect(byLand.towns.map(\.name).sorted() == ["Bregenz", "Kloten"])
        let there = MapFixture.burst("air-there", count: 1, at: MapFixture.at(47.9000, 10.2000), day: "2024-05-01", hour: 8, country: "DE")
        let on = MapFixture.burst("air-on", count: 1, at: MapFixture.at(47.6000, 9.3000), day: "2024-05-01", hour: 13, country: "DE")
        let flown = Self.count(photos, high: there + on)
        #expect(flown.countryCodes == ["AT"] && flown.transferCountries == ["CH"])
        #expect(flown.towns.map(\.name) == ["Bregenz"])
        let tapped = Self.count(photos, high: there + on, tapped: ["CH"])
        #expect(tapped.countryCodes == ["CH", "AT"] && tapped.transferCountries.isEmpty)
        let thereOnly = Self.count(photos, high: there)
        #expect(thereOnly.countryCodes == ["CH", "AT"] && thereOnly.transferCountries.isEmpty)
        let oneSide = Self.count(photos, high: there, rules: Self.oneSide)
        #expect(oneSide.countryCodes == ["AT"] && oneSide.transferCountries == ["CH"])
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
