import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Holidays that made their own place habitual, and homes with few photos that must stay home
/// (Z193, 14.12.2026). A short stay away counts as time away only at a place the user was at
/// fewer than four times a year, when they were at a then habitual place right before and after
/// it, and that place has more photo days around it.
@Suite("Short stays away (Z193)")
struct TripShortStaysAwayTests {
    let detector = TripDetector(calendar: Fixture.calendar)
    typealias Places = LifePatterns.Places

    func name(_ center: GeoCoordinate) -> String {
        guard let near = LifePatterns.table.min(by: { GeoMath.distance(center, $0.0) < GeoMath.distance(center, $1.0) }),
              GeoMath.distance(center, near.0) < 40_000 else { return "?" }
        return near.1.locality ?? "?"
    }

    /// Two holidays in one town a few months apart, by someone with photos at home only every
    /// few days (random library seed 1830): together they were a quarter of the photo days of
    /// those months, over three weeks apart, and the town was home for four months, so neither
    /// holiday was a trip. Each is a stay away the user came back from.
    @Test func twoHolidaysInOneTownAreTwoTripsForASparseHomePhotographer() {
        var lib = LibraryBuilder()
        let holidays = [("2025-03-08", "2025-03-16"), ("2025-06-28", "2025-07-06")]
        lib.daily(from: "2024-06-01", to: "2025-12-31", at: Fixture.Places.munichHome, perDay: 3, everyNthDay: 5, hour: 18, skipping: holidays)
        let stays = holidays.map { lib.daily(from: $0.0, to: $0.1, at: Places.paris, perDay: 20, hour: 9) }
        let trips = detector.detect(in: lib.assets)
        #expect(trips.map(\.kind) == [.vacation, .vacation])
        for (trip, stay) in zip(trips, stays) { #expect(Set(trip.geotaggedAssetIDs) == Set(stay)) }
    }

    /// Three holidays in one town within a year are three trips. With a fourth arrival there in
    /// the same year the town stays habitual, as a place one is often at may be a second home, and
    /// none of them is found; „Bist du hier öfter?“ does not ask either, as it asks only about
    /// time away. The limit Z193 keeps (docs/KNOWN_LIMITATIONS.md).
    @Test(arguments: [(3, 3), (4, 0)])
    func holidaysInOneTownAreTripsUpToThreeArrivalsAYear(holidays count: Int, trips expected: Int) {
        var lib = LibraryBuilder()
        let holidays = Array([("2025-02-08", "2025-02-16"), ("2025-05-10", "2025-05-18"), ("2025-08-09", "2025-08-17"),
                              ("2025-11-08", "2025-11-16")].prefix(count))
        lib.daily(from: "2024-06-01", to: "2026-06-30", at: Fixture.Places.munichHome, perDay: 3, everyNthDay: 5, hour: 18, skipping: holidays)
        for holiday in holidays { lib.daily(from: holiday.0, to: holiday.1, at: Places.paris, perDay: 20, hour: 9) }
        let trips = detector.detect(in: lib.assets).filter { $0.kind == .vacation }
        #expect(trips.count == expected, "\(trips.map(\.start))")
    }

    /// Moved from Hamburg to Munich in July 2024; in Munich photos on two days every 24 days, one
    /// day in Hamburg every 91 days. Munich is home from autumn 2024 on, the days in Hamburg are trips.
    @Test func aNewHomeWithFewPhotosIsStillHomeAfterAMove() throws {
        var lib = LibraryBuilder()
        lib.daily(from: "2021-01-01", to: "2024-06-30", at: Places.hamburg, perDay: 2, hour: 19)
        lib.stays(every: 24, during: "2024-07-01"..."2026-06-30", days: 2, at: Places.munich, perDay: 6)
        lib.stays(every: 91, during: "2024-09-14"..."2026-06-30", days: 1, at: Places.hamburg, perDay: 8)
        let analysis = detector.analyse(in: lib.assets)
        let home = try #require(analysis.detectedHome)
        #expect(name(home.center) == "München")
        let later = analysis.trips.filter { $0.start > Fixture.date("2024-10-01") }
        #expect(later.count == 7)
        #expect(later.allSatisfy { name($0.centroid) == "Hamburg" }, "\(later.map { name($0.centroid) })")
    }

    /// Lived in Hamburg (photos on two days every 24 days) and visited Munich two days every 91
    /// days, then moved there: everyday life in Hamburg before the move is no trip.
    @Test func everydayLifeBeforeAMoveIsNoTrip() {
        var lib = LibraryBuilder()
        lib.stays(every: 24, during: "2022-01-01"..."2023-12-20", days: 2, at: Places.hamburg, perDay: 6)
        lib.stays(every: 91, during: "2022-02-12"..."2023-12-01", days: 2, at: Places.munich, perDay: 8)
        lib.daily(from: "2024-01-01", to: "2026-12-31", at: Places.munich, perDay: 2, hour: 19)
        let early = detector.analyse(in: lib.assets).trips.filter { $0.start < Fixture.date("2023-10-01") }
        #expect(early.filter { name($0.centroid) == "Hamburg" }.isEmpty, "\(early.count) trips to Hamburg while living there")
    }

    /// Never moved: at home in Munich photos on six days every 45 days, one day with photos in
    /// Hamburg every 30 days (more months with photos than home). Home is Munich, no day there is a trip.
    @Test func aHomeWithPhotosInFewerMonthsThanAPlaceVisitedMonthlyStaysHome() throws {
        var lib = LibraryBuilder()
        lib.stays(every: 45, during: "2023-01-10"..."2025-12-20", days: 6, at: Places.munich, perDay: 3)
        lib.stays(every: 30, during: "2023-01-28"..."2025-12-20", days: 1, at: Places.hamburg, perDay: 8)
        let analysis = detector.analyse(in: lib.assets)
        let home = try #require(analysis.detectedHome)
        #expect(name(home.center) == "München")
        #expect(!analysis.trips.contains { name($0.centroid) == "München" })
    }

    /// At home in Munich six photo days every 30 days, three days with photos in Hamburg every 30
    /// days in between: both places hold a quarter of the photo days and stay habitual, as before.
    /// A place the user is at every month is no place of holidays (second check round 2, Z193).
    @Test func twoPlacesVisitedEveryMonthStayHabitual() throws {
        var lib = LibraryBuilder()
        lib.stays(every: 30, during: "2023-01-05"..."2025-12-20", days: 6, at: Places.munich, perDay: 3)
        lib.stays(every: 30, during: "2023-01-20"..."2025-12-20", days: 3, at: Places.hamburg, perDay: 5)
        let analysis = detector.analyse(in: lib.assets)
        let home = try #require(analysis.detectedHome)
        #expect(name(home.center) == "München")
        #expect(analysis.trips.isEmpty, "\(analysis.trips.map { name($0.centroid) })")
    }

    /// At home in Munich two photo days every 30 days, three days in Hamburg in between (more
    /// photo days than home): the days at home are no trips, every photo is at home, as before.
    @Test func aHomeWithFewerPhotoDaysThanAPlaceVisitedMonthlyIsNoTrip() {
        var lib = LibraryBuilder()
        lib.stays(every: 30, during: "2023-01-05"..."2025-12-20", days: 2, at: Places.munich, perDay: 3)
        lib.stays(every: 30, during: "2023-01-20"..."2025-12-20", days: 3, at: Places.hamburg, perDay: 8)
        let analysis = detector.analyse(in: lib.assets)
        #expect(!analysis.trips.contains { name($0.centroid) == "München" }, "\(analysis.trips.count) trips")
        #expect(analysis.atHome.count == lib.assets.count)
    }

    /// Four weeks at a site in Hamburg (two photo days a week), then a week at home in Munich (seven
    /// photo days), for three years: the weeks at home are no trips.
    @Test func weeksAtHomeBetweenWeeksAtWorkAreNoTrips() {
        var lib = LibraryBuilder()
        var start = LifePatterns.day("2023-01-02")
        while start <= LifePatterns.day("2025-12-01") {
            let first = LifePatterns.ymd(start)
            for week in 0..<4 {
                for offset in [1, 3] {
                    let day = LifePatterns.ymd(LifePatterns.day(first, plus: week * 7 + offset))
                    lib.daily(from: day, to: day, at: Places.hamburg, perDay: 3, hour: 18)
                }
            }
            let home = LifePatterns.ymd(LifePatterns.day(first, plus: 28))
            lib.daily(from: home, to: LifePatterns.ymd(LifePatterns.day(home, plus: 6)), at: Places.munich, perDay: 6, hour: 11)
            start = LifePatterns.day(first, plus: 35)
        }
        let analysis = detector.analyse(in: lib.assets)
        #expect(!analysis.trips.contains { name($0.centroid) == "München" }, "\(analysis.trips.count) trips")
    }
}

private extension LibraryBuilder {
    /// Stays of `days` days at `place`, one every `cycle` days from the first day of `period` on,
    /// beginning no later than its last day.
    mutating func stays(every cycle: Int, during period: ClosedRange<String>, days: Int, at place: GeoCoordinate, perDay: Int) {
        var start = LifePatterns.day(period.lowerBound)
        while start <= LifePatterns.day(period.upperBound) {
            let first = LifePatterns.ymd(start), last = LifePatterns.ymd(LifePatterns.day(first, plus: days - 1))
            daily(from: first, to: last, at: place, perDay: perDay, hour: 10)
            start = LifePatterns.day(first, plus: cycle)
        }
    }
}
