import Foundation
import Testing
import AlbumistCore
@testable import AlbumistMap

/// The years of the time travel.
@Suite("Map years")
struct MapYearsTests {
    typealias Places = MapFixture.Places

    static func trip(_ id: String, _ start: String, _ end: String, photos: Int, traveled: Double, place: GeoCoordinate = Places.rome) -> MapTrip {
        var trip = HandBuilt.trip(id, start, end, places: [HandBuilt.place(place, id)], photoCount: photos)
        trip.stats = TripStats(metersOnSite: 0, metersTraveled: traveled, metersFromHome: nil)
        return trip
    }

    /// Four trips with gaps between them, from 2019 on.
    static var trips: [MapTrip] {
        [trip("iceland", "2019-06-14", "2019-06-22", photos: 412, traveled: 5_300_000),
         trip("rome", "2021-04-01", "2021-04-05", photos: 120, traveled: 1_600_000),
         trip("lisbon", "2021-10-01", "2021-10-08", photos: 200, traveled: 4_400_000),
         trip("tokyo", "2024-03-10", "2024-03-24", photos: 900, traveled: 18_600_000)]
    }

    /// Germany from everyday photos long before the first trip; Great Britain this year.
    static var countries: [MapCountry] {
        [HandBuilt.country("DE", "2015-03-01"), HandBuilt.country("IS", "2019-06-14", trips: ["iceland"]),
         HandBuilt.country("IT", "2021-04-01", trips: ["rome"]), HandBuilt.country("PT", "2021-10-01", trips: ["lisbon"]),
         HandBuilt.country("JP", "2024-03-10", trips: ["tokyo"]), HandBuilt.country("GB", "2026-05-01")]
    }

    static func years(_ trips: [MapTrip] = trips, _ countries: [MapCountry] = countries, through year: Int = 2026) -> [MapYear] {
        MapYears.compute(trips: trips, countries: countries, through: year)
    }

    // MARK: Years

    @Test func everyYearFromTheFirstTripToNowGapsIncluded() {
        let years = Self.years()
        #expect(years.map(\.year) == Array(2019...2026))
        #expect(years.map { $0.tripIDs.map(\.rawValue) } == [["iceland"], [], ["rome", "lisbon"], [], [], ["tokyo"], [], []])
        #expect(years.map(\.tripsSoFar) == [1, 1, 3, 3, 3, 4, 4, 4])
        #expect(years.map(\.daysAway) == [9, 0, 13, 0, 0, 15, 0, 0])
        #expect(years.map(\.photoCount) == [412, 0, 320, 0, 0, 900, 0, 0])
        #expect(years.map(\.metersTraveled) == [5_300_000, 0, 6_000_000, 0, 0, 18_600_000, 0, 0])
    }

    @Test func countriesSoFarAndTheNewOnesOfEachYear() {
        let years = Self.years()
        // Germany was visited before the first trip: it counts from the first year on, new in none.
        #expect(years.map(\.countriesSoFar) == [2, 2, 4, 4, 4, 5, 5, 6])
        #expect(years.map(\.newCountries) == [["IS"], [], ["IT", "PT"], [], [], ["JP"], [], ["GB"]])
    }

    @Test func noTripsNoYears() {
        #expect(Self.years([]).isEmpty)
        #expect(Self.years([], []).isEmpty)
        // The first trip after the year asked for: nothing to travel through yet.
        #expect(Self.years(through: 2018).isEmpty)
        #expect(Self.years(through: 2019).map(\.year) == [2019])
    }

    /// A trip belongs to the year of its first local day, on the clock where it started, as the
    /// app's albums count it: one starting on New Year's Eve at 23:30 UTC in Tokyo (already
    /// 1 January there) is a trip of the new year, wherever the iPhone is; the same moment in
    /// Lisbon is one of the old year. Its country's first visit follows the same clock.
    @Test func theLocalDayDecidesATripOnNewYearsEve() {
        var tokyo = Self.trip("silvester", "2022-12-31 23:30", "2023-01-03 10:00", photos: 50, traveled: 2_000_000)
        tokyo.geometry.timeZoneIdentifier = "Asia/Tokyo"
        tokyo.geometry.firstDay = LocalDay(year: 2023, month: 1, day: 1)
        var japan = HandBuilt.country("JP", "2022-12-31 23:30", trips: ["silvester"])
        japan.firstVisitYear = 2023
        let new = Self.years([tokyo], [japan])
        #expect(new.map(\.year) == Array(2023...2026))
        #expect(new.first?.tripIDs == [AlbumistID("silvester")] && new.first?.newCountries == ["JP"] && new.first?.countriesSoFar == 1)
        var lisbon = tokyo
        lisbon.geometry.timeZoneIdentifier = "Europe/Lisbon"
        lisbon.geometry.firstDay = LocalDay(year: 2022, month: 12, day: 31)
        var portugal = HandBuilt.country("PT", "2022-12-31 23:30", trips: ["silvester"])
        portugal.firstVisitYear = 2022
        let old = Self.years([lisbon], [portugal])
        #expect(old.map(\.year) == Array(2022...2026))
        #expect(old.first?.tripIDs == [AlbumistID("silvester")] && old.first?.newCountries == ["PT"])
    }

    @Test func aTripOverNewYearCountsWhollyInItsStartYear() {
        let years = Self.years([Self.trip("winter", "2022-12-28", "2023-01-05", photos: 300, traveled: 1_000_000)], [])
        #expect(years.map(\.year) == Array(2022...2026))
        #expect(years.map(\.daysAway) == [9, 0, 0, 0, 0])
        #expect(years.map(\.photoCount) == [300, 0, 0, 0, 0])
        #expect(years.map(\.tripsSoFar) == [1, 1, 1, 1, 1])
    }

    /// A camera clock set years ahead: that trip and country are in no year (the slider ends at
    /// the year asked for).
    @Test func tripsAfterTheYearAreInNoYear() {
        let trips = [Self.trip("now", "2024-05-01", "2024-05-03", photos: 10, traveled: 100_000),
                     Self.trip("future", "2031-05-01", "2031-05-03", photos: 10, traveled: 100_000)]
        let countries = [HandBuilt.country("AT", "2024-05-01"), HandBuilt.country("CH", "2031-05-01")]
        let years = Self.years(trips, countries)
        #expect(years.map(\.year) == [2024, 2025, 2026])
        #expect(years.last?.tripsSoFar == 1 && years.last?.countriesSoFar == 1)
    }

    @Test func yearsDoNotDependOnTheOrderOfTheirInput() {
        let reference = Self.years()
        for seed in UInt64(1)...5 {
            #expect(Self.years(HandBuilt.shuffled(Self.trips, seed: seed), HandBuilt.shuffled(Self.countries, seed: seed)) == reference)
        }
    }
}
