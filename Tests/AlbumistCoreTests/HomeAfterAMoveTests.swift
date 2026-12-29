import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Lives found with real libraries (A227, 28.12.2026) and made again with made-up places, in many sizes: what the one rule about home
/// (`HabitualArea`, A249) is for. The 91 lives of `HomeLives` hold each in one size.
@Suite("Home after a move, holidays without a home (A249)")
struct HomeAfterAMoveTests {
    static let hamburg = GeoCoordinate(latitude: 53.55, longitude: 9.99), munich = GeoCoordinate(latitude: 48.14, longitude: 11.58)
    static let elsewhere = [(48.86, 2.35), (41.9, 12.5), (52.37, 4.9), (50.09, 14.42), (55.68, 12.57), (38.72, -9.14), (47.8, 13.04), (53.35, -6.26)]
        .map { GeoCoordinate(latitude: $0.0, longitude: $0.1) }
    let detector = TripDetector(calendar: Fixture.calendar)

    func day(_ date: String, plus days: Int) -> String { LifePatterns.ymd(LifePatterns.day(date, plus: days)) }
    func trips(_ lib: LibraryBuilder, home: HomeSettings = HomeSettings()) -> [Set<AssetID>] {
        detector.analyse(in: lib.assets, home: home).trips.map { Set($0.geotaggedAssetIDs) }
    }

    /// Z608: moved in February 2023, at the new home a photo day every five days, and the days around Christmas in the old town. Those
    /// days are the only trip. With 17 days or more of them the ten months before were one trip, too.
    @Test(arguments: [0, 5, 10, 14, 16, 17, 18, 21, 28, 34])
    func christmasInTheOldTownIsTheOnlyTrip(days: Int) {
        var lib = LibraryBuilder()
        let away = days > 0 ? [("2023-12-20", day("2023-12-20", plus: days - 1))] : []
        lib.daily(from: "2019-01-01", to: "2023-02-15", at: Self.hamburg, perDay: 4, everyNthDay: 14)
        lib.daily(from: "2023-02-20", to: "2026-06-01", at: Self.munich, perDay: 4, everyNthDay: 5, skipping: away)
        let visits = away.map { Set(lib.daily(from: $0.0, to: $0.1, at: Self.hamburg, perDay: 4)) }
        #expect(trips(lib) == visits)
    }

    /// Z664: moved in February 2024, then at the new home a few photo days every one to five months and a weekend elsewhere every month.
    /// The weekends are the trips; with photos at the new home every 75 days or less often the old home came back, and the days at
    /// the new one were trips.
    @Test(arguments: [30, 45, 60, 75, 90, 150], [1, 2, 3])
    func theOldHomeDoesNotComeBack(every: Int, photoDays: Int) {
        var lib = LibraryBuilder()
        let start = "2025-03-01"
        lib.daily(from: "2020-01-01", to: "2024-02-20", at: Self.hamburg, perDay: 4, everyNthDay: 14)
        let weekends = (0..<11).map { (day(start, plus: 12 + 30 * $0), day(start, plus: 14 + 30 * $0)) }
        lib.daily(from: "2024-03-01", to: start, at: Self.munich, perDay: 4, everyNthDay: 14)
        for next in stride(from: every, through: 330, by: every) {
            lib.daily(from: day(start, plus: next), to: day(start, plus: next + photoDays - 1), at: Self.munich, perDay: 4, skipping: weekends)
        }
        let away = weekends.enumerated().map { Set(lib.daily(from: $1.0, to: $1.1, at: Self.elsewhere[$0 % 8], perDay: 4)) }
        #expect(trips(lib) == away)
    }

    /// Z609: photos of holidays only, a week a year. Every one is a trip, none is a home, and „Dein Zuhause?“ still has a place to ask
    /// about (Fuchs 28.12.2026, E30-172). The one with the most photo days was home before, and its holidays were none.
    @Test(arguments: [1, 2, 6, 12])
    func holidaysAloneAreAllTrips(count: Int) {
        var lib = LibraryBuilder()
        let holidays = (0..<count).map { index -> Set<AssetID> in
            let first = "\(2_018 + index)-\(index % 2 == 0 ? "07" : "05")-03"
            return Set(lib.daily(from: first, to: day(first, plus: 6), at: Self.elsewhere[index % 6], perDay: 6))
        }
        let analysis = detector.analyse(in: lib.assets)
        #expect(analysis.trips.map { Set($0.geotaggedAssetIDs) } == holidays)
        #expect(analysis.detectedHome == nil && analysis.atHome.isEmpty)
        #expect(analysis.likelyHome != nil)
        #expect(RecurringPlaceReport(analysis, trips: analysis.trips, answers: .init()).likelyHome == analysis.likelyHome)
    }

    /// The answer to „Dein Zuhause?“ with the day the user moved in (E30-91 R9): weeks there before that day are a visit from the home
    /// before, also where nothing after them shows the old home again; a holiday right after the move changes nothing, and months of
    /// everyday life before a day chosen too late make no trip.
    @Test(arguments: [(weeks: 2, visit: true), (weeks: 4, visit: true), (weeks: 9, visit: false)])
    func whatLiesBeforeTheDayOfTheMoveIsAVisit(weeks: Int, visit: Bool) {
        var lib = LibraryBuilder()
        lib.daily(from: "2022-01-01", to: "2024-05-31", at: Self.hamburg, perDay: 2, everyNthDay: 7)
        let before = Set(lib.daily(from: "2024-06-03", to: day("2024-06-03", plus: weeks * 7 - 1), at: Self.munich, perDay: 3))
        lib.daily(from: "2024-10-01", to: "2025-12-31", at: Self.munich, perDay: 2, everyNthDay: 7)
        #expect(trips(lib).isEmpty)
        let home = HomeSettings().choosing(HomePlace(center: Self.munich, components: nil), from: Fixture.date("2024-10-01"), date: Fixture.date("2026-01-01"))
        #expect(trips(lib, home: home) == (visit ? [before] : []))
    }

    /// Five weeks and a year are counted in calendar days: a change of the clocks in between, an hour less or more, moves no bound.
    @Test(arguments: ["2026-03-01", "2026-10-01"])
    func theBoundsAreCalendarDays(first: String) {
        var calendar = Fixture.calendar
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        for (days, isHome) in [(34, false), (35, true)] {
            var lib = LibraryBuilder()
            lib.daily(from: first, to: day(first, plus: days - 1), at: Self.munich, perDay: 2, hour: 12)
            #expect((TripDetector(calendar: calendar).analyse(in: lib.assets).detectedHome != nil) == isHome, "\(days) days")
        }
        for (days, isTrip) in [(365, true), (366, false)] {
            var lib = LibraryBuilder()
            lib.daily(from: "2020-01-01", to: day(first, plus: -1), at: Self.munich, perDay: 1, everyNthDay: 3, hour: 12)
            lib.daily(from: first, to: day(first, plus: days), at: Self.hamburg, perDay: 1, hour: 12)
            lib.daily(from: day(first, plus: days + 1), to: "2029-12-31", at: Self.munich, perDay: 1, hour: 12)
            #expect((TripDetector(calendar: calendar).analyse(in: lib.assets).trips.count == 1) == isTrip, "\(days) days away")
        }
    }
}
