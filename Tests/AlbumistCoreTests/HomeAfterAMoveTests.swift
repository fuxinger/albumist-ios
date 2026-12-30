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

    /// The day of a move ends in another town than it began, and a day belongs to the place of most of its photos: none of those at either
    /// home is on a trip. Neither is a photo at the new home some hours before a holiday, or after one that began at the old home
    /// (random libraries move 20055, 30332).
    @Test(arguments: [(6, 2), (2, 6)], [0, 1, 6])
    func theDayOfTheMoveIsAtHome(photos: (old: Int, new: Int), holiday: Int) {
        for newHomeFirst in [false, true] {
            var lib = LibraryBuilder()
            let move = "2024-05-01"
            lib.daily(from: "2022-01-01", to: "2024-04-30", at: Self.hamburg, perDay: 2, everyNthDay: 2)
            lib.daily(from: move, to: move, at: Self.hamburg, perDay: photos.old, hour: 7)
            let toTheHoliday = holiday > 0 && !newHomeFirst
            if !toTheHoliday { lib.daily(from: move, to: move, at: Self.munich, perDay: photos.new, hour: 19) }
            let away = holiday > 0
                ? [Set(lib.daily(from: day(move, plus: 1), to: day(move, plus: holiday), at: Self.elsewhere[1], perDay: 8, hour: 10))] : []
            if toTheHoliday { lib.daily(from: day(move, plus: holiday), to: day(move, plus: holiday), at: Self.munich, perDay: photos.new, hour: 21) }
            lib.daily(from: day(move, plus: holiday + 2), to: "2026-06-01", at: Self.munich, perDay: 2, everyNthDay: 2)
            #expect(trips(lib) == away)
        }
    }

    /// From city to city, some weeks in each and in none a second time (E30-106): each stay is a trip of its own, before the return as
    /// after it, and the last one, where the photos end, for less than five weeks. Two months in each are living there.
    @Test(arguments: [22, 28, 34, 35, 45, 59, 60], [false, true])
    func weeksInEachCityAreAJourney(stay: Int, back: Bool) {
        var lib = LibraryBuilder()
        lib.daily(from: "2022-01-01", to: "2024-06-01", at: Self.munich, perDay: 2, everyNthDay: 3)
        let stays = (0..<5).map {
            Set(lib.daily(from: day("2024-06-02", plus: $0 * stay), to: day("2024-06-01", plus: ($0 + 1) * stay), at: Self.elsewhere[$0], perDay: 3))
        }
        if back { lib.daily(from: day("2024-06-02", plus: 5 * stay), to: "2025-12-31", at: Self.munich, perDay: 2, everyNthDay: 3) }
        let livesThere = back ? stay * 5 > 365 : stay >= 60
        #expect(trips(lib) == (livesThere ? [] : back || stay < 35 ? stays : stays.dropLast()))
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

    /// Two holidays in one town within a few weeks, and no other photos or two holidays elsewhere: all of them are trips (E30-72,
    /// E30-172), also where the first and the last day there are five weeks and more apart.
    @Test(arguments: [5, 7, 10, 14], [8, 14, 18, 20])
    func twoHolidaysInOneTownSoonAfterOneAnotherAreNoHome(days: Int, between: Int) {
        for others in [[], ["2023-05-02", "2025-08-20"]] {
            var lib = LibraryBuilder()
            var photos: Set<AssetID> = []
            for first in ["2024-06-01", day("2024-06-01", plus: days + between)] {
                photos.formUnion(lib.daily(from: first, to: day(first, plus: days - 1), at: Self.munich, perDay: 6))
            }
            for (index, first) in others.enumerated() {
                photos.formUnion(lib.daily(from: first, to: day(first, plus: 6), at: Self.elsewhere[index], perDay: 6))
            }
            let analysis = detector.analyse(in: lib.assets)
            #expect(Set(analysis.trips.flatMap(\.geotaggedAssetIDs)) == photos)
            #expect(analysis.detectedHome == nil)
        }
    }

    /// A photo at home every week or every ten days, and ten holidays a year of a week or more full of photos in one town (random
    /// holiday library 74): most photo days are there, but most of the time is at home. Every holiday is a trip.
    @Test(arguments: [7, 10], [6, 8, 10])
    func aHomeWithFewerPhotoDaysThanTheHolidaysIsHome(every: Int, days: Int) {
        var lib = LibraryBuilder()
        let holidays = (0..<20).map { (day("2024-01-10", plus: 36 * $0), day("2024-01-10", plus: 36 * $0 + days - 1)) }
        lib.daily(from: "2023-06-01", to: "2026-03-31", at: Self.hamburg, perDay: 1, everyNthDay: every, hour: 18, skipping: holidays)
        let away = holidays.map { Set(lib.daily(from: $0.0, to: $0.1, at: Self.munich, perDay: 8, hour: 9)) }
        #expect(trips(lib) == away)
    }

    /// At work in another town from Monday to Thursday, every week another one, at home only from Friday to Sunday: home is home, and
    /// every week away is a trip.
    @Test func weekendsAtHomeAndEveryWeekElsewhereAreHome() {
        var lib = LibraryBuilder()
        let away = (0..<40).map { week -> Set<AssetID> in
            let monday = day("2024-01-01", plus: 7 * week)
            let there = Set(lib.daily(from: monday, to: day(monday, plus: 3), at: Self.elsewhere[week % 8], perDay: 3))
            lib.daily(from: day(monday, plus: 4), to: day(monday, plus: 6), at: Self.hamburg, perDay: 2)
            return there
        }
        #expect(trips(lib) == away)
    }

    /// A move into a wide region: the first days there are 42 km from the middle of its photo days, so further from home than home
    /// reaches. The day of the move lies before the first photo day at home then, and the analysis ended with a crash (review, 30.12.2026).
    @Test func aMoveIntoAWideRegionIsFound() {
        func west(_ km: Double) -> GeoCoordinate {
            GeoCoordinate(latitude: Self.munich.latitude, longitude: Self.munich.longitude - km / (111.2 * cos(Self.munich.latitude * .pi / 180)))
        }
        var lib = LibraryBuilder()
        lib.daily(from: "2022-01-01", to: "2023-02-04", at: Self.hamburg, perDay: 2, everyNthDay: 2)
        lib.daily(from: "2023-02-10", to: "2023-02-12", at: west(42), perDay: 2)
        for (start, km) in [("2023-02-15", 0.0), ("2023-02-16", 14.0), ("2023-02-17", 28.0)] {
            lib.daily(from: start, to: "2025-01-10", at: west(km), perDay: 2, everyNthDay: km == 0 ? 4 : 28)
        }
        let analysis = detector.analyse(in: lib.assets)
        #expect(analysis.detectedHome.map { GeoMath.distance($0.center, Self.munich) < 15_000 } == true)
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
