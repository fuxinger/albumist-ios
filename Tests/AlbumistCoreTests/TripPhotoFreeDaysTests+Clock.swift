import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// The days without a photo are read on each photo's own clock, not on the home clock (Fable review of Z290, M1): on the
/// home clock an evening photo in America or a morning photo in Asia fell on the neighbouring day, so at the border of
/// three and four days the trips depended on where home was and changed with the home clock.
extension TripPhotoFreeDaysTests {
    /// Two places in the Pacific and on the American west coast, 155° and 120° west: UTC-10 and UTC-8.
    static let islands = GeoCoordinate(latitude: 20, longitude: -155)
    static let coast = GeoCoordinate(latitude: 35, longitude: -120)

    static func homeClock(_ identifier: String) throws -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: identifier))
        return calendar
    }

    /// Last photo on the islands at 09:00 there on 1 January, next on the coast at 20:00 there on 5 January: three days
    /// without a photo there (2 to 4 January), 105 hours, one trip; on the clock of Berlin they are four days. Last photo
    /// at 20:00 there on 1 January, next at 09:00 there on 6 January: four days there, two trips; three days in Berlin.
    /// Whatever the home clock, the same trips.
    @Test(arguments: ["UTC", "Europe/Berlin", "Asia/Tokyo", "America/Los_Angeles"])
    func theDaysCountOnThePlacesClocksWhateverTheHomeClock(home: String) throws {
        let clock = try Self.homeClock(home)
        let three = Self.library(last: "2025-01-01 19:00", next: "2025-01-06 04:00", first: Self.islands, second: Self.coast)
        #expect(Self.trips(three.assets, touching: three.first + three.second, calendar: clock) == [Set(three.first + three.second)])
        let four = Self.library(last: "2025-01-02 06:00", next: "2025-01-06 17:00", first: Self.islands, second: Self.coast)
        #expect(Self.trips(four.assets, touching: four.first + four.second, calendar: clock) == [Set(four.first), Set(four.second)])
    }

    /// A clock change at home changes nothing either: in Berlin the clocks go forward on Sunday 30 March 2025.
    @Test func aClockChangeAtHomeChangesNothing() throws {
        let berlin = try Self.homeClock("Europe/Berlin")
        var lib = LibraryBuilder()
        _ = lib.daily(from: "2025-01-01", to: "2025-05-31", at: Self.home, perDay: 1, skipping: [("2025-03-28", "2025-04-07")])
        var first = lib.daily(from: "2025-03-28", to: "2025-03-28", at: Self.first, perDay: 4, hour: 10)
        first.append(lib.photo(at: Fixture.date("2025-03-28 23:04"), Self.first))     // 29 March 00:04 there
        let second = lib.daily(from: "2025-04-02", to: "2025-04-06", at: Self.second, perDay: 4, hour: 10)
            + [lib.photo(at: Fixture.date("2025-04-01 21:00"), Self.second)]             // 1 April 23:00 there
        #expect(Self.trips(lib.assets, touching: first + second, calendar: berlin) == [Set(first + second)])
        #expect(Self.trips(lib.assets, touching: first + second) == [Set(first + second)])
    }

    /// The solar clock of a place: a whole hour for every 15° of longitude, the nearest whole hour in between.
    @Test(arguments: [
        (0.0, "2025-01-01 23:30", 0), (7.4, "2025-01-01 23:30", 0), (7.6, "2025-01-01 23:30", 1),
        (-20.0, "2025-01-01 00:30", -1), (180.0, "2025-01-01 12:00", 1), (-180.0, "2025-01-01 11:59", -1),
    ])
    func theSolarClockOfAPlace(longitude: Double, utc: String, day: Int) {
        let date = Fixture.date(utc)
        #expect(TripDetector.solarDay(date, at: GeoCoordinate(latitude: 45, longitude: longitude)) - LocalTime.day(date) == day)
    }

    /// `maxGap` in days for the day rule: whole days, never a crash on a value no day count reaches.
    @Test func maxGapInWholeDays() {
        var configuration = TripDetector.Configuration()
        #expect(configuration.maxPhotoFreeDays == 3)
        configuration.maxGap = 3.9 * 86_400
        #expect(configuration.maxPhotoFreeDays == 3)
        configuration.maxGap = .infinity
        #expect(configuration.maxPhotoFreeDays == .max)
        configuration.maxGap = -86_400
        #expect(configuration.maxPhotoFreeDays == 0)
        configuration.maxGap = .nan
        #expect(configuration.maxPhotoFreeDays == 0)
        #expect(configuration.farApartMeters == 150_000)
    }
}
