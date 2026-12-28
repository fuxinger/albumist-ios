import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap
import AlbumistTestSupport

/// What the check of the one count made up for on 27.12.2026 found (sortly-review/nachgeholt-2026-12-27/code-zaehlung.md): a country's sheet
/// that counted by itself (B2, Z598), a day ashore from a cruise (B4, Z600), and two rules no test held (B11: a former home's country, a
/// country visited once and changed planes in once).
@Suite("One count: the country's sheet, a cruise, a former home")
struct TravelCountOneSourceTests {
    typealias Places = MapFixture.Places
    static let schiphol = MapFixture.at(52.3086, 4.7639), amsterdam = MapFixture.at(52.3702, 4.8952), newYork = MapFixture.at(40.7580, -73.9855)

    /// The map and the count of these trips, made from Regensburg.
    static func map(_ trips: [[AssetFacts]]) -> MapSummary {
        var members: [AssetFacts] = [], list: [Trip] = []
        for (index, photos) in trips.enumerated() {
            let id = AlbumistID("trip-\(index + 1)"), own = MapFixture.members(photos, of: id)
            members += own
            list.append(MapFixture.trip(id, own))
        }
        return MapSummary.build(MapInput(facts: TravelCountEdgeTests.everyday + members, trips: list, detectedHome: TravelCountEdgeTests.home,
                                         calendar: MapFixture.calendar, now: MapFixture.date("2024-12-31")))
    }

    static func days(_ prefix: String, _ spot: GeoCoordinate, _ dates: [String], _ country: String, _ town: String) -> [AssetFacts] {
        dates.enumerated().flatMap { MapFixture.burst("\(prefix)-\($0)", count: 8, at: spot, day: $1, country: country, town: town) }
    }

    /// B2: two days in Vienna, and another trip to Rome with one photo at a rest area in Tyrol. The pin, the passport and the sheet say one trip
    /// of Austria's; the photo still lies in the trip to Rome.
    @Test func aRestAreaIsNoTripOfTheCountrysSheet() throws {
        let vienna = Self.days("vie", MapFixture.at(48.2082, 16.3738), ["2024-04-01", "2024-04-02"], "AT", "Wien")
        let stop = MapFixture.burst("tyrol", count: 1, at: MapFixture.at(47.2300, 11.3000), day: "2024-07-01", country: "AT", town: "Natters")
        let map = Self.map([vienna, stop + Self.days("rome", Places.rome, ["2024-07-02", "2024-07-03"], "IT", "Rom")])
        let austria = try #require(map.countries.first { $0.code == "AT" })
        #expect(austria.tripIDs == [AlbumistID("trip-1")] && map.pins.first { $0.countryKey == "AT" && $0.level == .country }?.count == 1)
        #expect(map.trips(inCountry: "AT").map(\.id) == austria.tripIDs && map.trips(inCountry: "IT").map(\.id) == [AlbumistID("trip-2")])
        #expect(map.trips.last?.geometry.countryPhotos["AT"] == 1)
    }

    /// B2 and B11 (P15): Amsterdam once, and once only three photos while changing planes in Schiphol. One trip of the Netherlands, on the sheet
    /// too, and never at once visited and hatched as a country one only changed planes in.
    @Test func visitedOnceAndChangedPlanesInOnce() {
        let visit = Self.days("ams", Self.amsterdam, ["2024-04-01", "2024-04-02"], "NL", "Amsterdam")
        let change = MapFixture.burst("spl", count: 3, at: Self.schiphol, day: "2024-09-01", hour: 9, minutes: 10, country: "NL", town: "Schiphol")
            + Self.days("nyc", Self.newYork, ["2024-09-02", "2024-09-03"], "US", "New York")
        let map = Self.map([visit, change])
        #expect(map.countries.map(\.code) == ["NL", "US"] && map.transferCountries.isEmpty)
        #expect(map.trips(inCountry: "NL").map(\.id) == [AlbumistID("trip-1")])
        let only = Self.map([change])
        #expect(only.countries.map(\.code) == ["US"] && only.transferCountries == ["NL"])
    }

    /// B2: a disputed area is no country of the count (decision Fuchs 18.11.2026), its sheet has the trips there all the same.
    @Test func aDisputedAreaKeepsItsTrips() {
        let photos = Self.days("prizren", MapFixture.at(42.2139, 20.7397), ["2024-05-01", "2024-05-02"], "XK", "Prizren").map { fact in
            var fact = fact
            fact.place = PlaceComponents(isoCountryCode: nil, country: "Kosovo", locality: "Prizren", disputedArea: "kosovo")
            return fact
        }
        let map = Self.map([photos])
        #expect(map.countries.isEmpty)
        #expect(map.trips(inCountry: "disputed-kosovo").map(\.id) == [AlbumistID("trip-1")], "\(map.trips.map(\.geometry.countryPhotos))")
        #expect(map.trips(inCountry: "FR").isEmpty)
    }

    /// B4 (Z600): Miami, George Town, Cozumel, Miami by ship, a day ashore in each port, both towns less than 4 km from their airport. The
    /// photos were taken in the town: Mexico and the Cayman Islands are visited, nobody changed planes there.
    @Test func aDayAshoreIsAVisit() throws {
        let georgeTown = MapFixture.at(19.2869, -81.3812), cozumel = MapFixture.at(20.5100, -86.9490), miami = MapFixture.at(25.7743, -80.1937)
        for port in [georgeTown, cozumel] { try #require(Airports.airport(at: port) != nil, "no airport near the port: the case shows nothing") }
        var photos = Self.days("mia", miami, ["2024-03-01"], "US", "Miami")
        photos += MapFixture.burst("gcm", count: 20, at: georgeTown, day: "2024-03-03", hour: 9, minutes: 20, country: "KY", town: "George Town")
        photos += MapFixture.burst("czm", count: 20, at: cozumel, day: "2024-03-04", hour: 9, minutes: 20, country: "MX", town: "Cozumel")
        photos += Self.days("back", miami, ["2024-03-06"], "US", "Miami")
        let count = TravelCountEdgeTests.count(photos)
        #expect(count.countryCodes == ["US", "KY", "MX"] && count.transferCountries.isEmpty)
        #expect(count.towns.map(\.name).sorted() == ["Cozumel", "George Town", "Miami"])
    }

    /// B11 (P13): Vienna until 2019, Munich since 2020. Austria is home on the trip of 2015 and abroad on the one of 2022 (E30-92 T1-F2).
    @Test func theCountryOfAFormerHome() {
        func home(_ id: String, _ spot: GeoCoordinate, _ code: String, _ town: String) -> HomePlace {
            HomePlace(id: AlbumistID(id), center: spot,
                      components: PlaceComponents(isoCountryCode: code, country: code, locality: town, timeZoneIdentifier: "Europe/Berlin"))
        }
        let former = FormerHome(place: home("v", MapFixture.at(48.208, 16.373), "AT", "Wien"), from: MapFixture.date("2012-01-01"),
                                until: MapFixture.date("2019-12-31"))
        let settings = HomeSettings(mode: .confirmed, confirmed: home("m", MapFixture.at(48.137, 11.575), "DE", "München"),
                                    confirmedFrom: MapFixture.date("2020-01-01"), former: [former])
        func count(_ year: String) -> TravelCount {
            let id = AlbumistID("trip-\(year)"), innsbruck = MapFixture.at(47.2692, 11.4041)
            let photos = Self.days("inn", innsbruck, ["\(year)-05-02", "\(year)-05-03"], "AT", "Innsbruck")
                + Self.days("rome", Places.rome, ["\(year)-05-05"], "IT", "Rom")
            let members = MapFixture.members(photos, of: id)
            return TravelCount.make(TravelCountInput(facts: members, trips: [MapFixture.trip(id, members)], homeSettings: settings,
                                                     deviceTimeZone: MapFixture.calendar.timeZone, now: MapFixture.date("2024-12-31")))
        }
        #expect(count("2015").countryCodes == ["IT"] && count("2022").countryCodes == ["AT", "IT"])
        for year in ["2015", "2022"] { #expect(count(year).towns.map(\.name).sorted() == ["Innsbruck", "Rom"]) }
    }
}
