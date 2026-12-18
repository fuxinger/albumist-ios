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

    /// The solar clock of a place: a whole hour for every 15° of longitude, the nearest whole hour in between. At 45°
    /// north the date line is 180° itself; a place on it counts with Asia.
    @Test(arguments: [
        (0.0, "2025-01-01 23:30", 0), (7.4, "2025-01-01 23:30", 0), (7.6, "2025-01-01 23:30", 1),
        (-20.0, "2025-01-01 00:30", -1), (180.0, "2025-01-01 12:00", 1), (-179.0, "2025-01-01 11:59", -1),
        (-180.0, "2025-01-01 11:59", 0),
    ])
    func theSolarClockOfAPlace(longitude: Double, utc: String, day: Int) {
        let date = Fixture.date(utc)
        #expect(TripDetector.solarDay(date, at: GeoCoordinate(latitude: 45, longitude: longitude)) - LocalTime.day(date) == day)
    }

    /// The solar clock against the legal clock where the date line leaves 180°: east of it Samoa, Tokelau, Tonga, Fiji's
    /// eastern islands, Kiribati's Line Islands, the Chatham Islands and Chukotka count their days with Asia, west of it
    /// the western Aleutians with America (`DateLine`). Read from the longitude alone they were a whole day off (Fable
    /// review of Z290 round 2, M4); now within three hours of the legal clock, in winter and in summer.
    @Test(arguments: [
        ("Pacific/Apia", -13.83, -171.76), ("Pacific/Pago_Pago", -14.28, -170.70), ("Pacific/Fakaofo", -9.38, -171.25),
        ("Pacific/Kiritimati", 1.87, -157.40), ("Pacific/Honolulu", 21.30, -157.86), ("Pacific/Fiji", -18.14, 178.44),
        ("Pacific/Fiji", -18.20, -178.80), ("Pacific/Tongatapu", -21.14, -175.20), ("Pacific/Niue", -19.05, -169.87),
        ("Pacific/Rarotonga", -21.20, -159.80), ("Pacific/Chatham", -43.95, -176.56), ("Pacific/Auckland", -36.85, 174.76),
        ("America/Adak", 51.88, -176.65), ("America/Adak", 52.90, 173.20), ("Asia/Anadyr", 66.16, -169.80),
        ("Asia/Anadyr", 65.78, -169.06), ("America/Nome", 65.75, -168.95), ("Asia/Tokyo", 35.68, 139.69),
        ("America/Los_Angeles", 34.05, -118.24), ("Europe/Berlin", 52.52, 13.40), ("America/New_York", 40.70, -74.00),
    ])
    func theSolarClockKeepsTheSideOfTheDateLine(zone: String, latitude: Double, longitude: Double) throws {
        let legal = try #require(TimeZone(identifier: zone))
        let solar = TripDetector.solarHours(at: GeoCoordinate(latitude: latitude, longitude: longitude))
        for date in [Fixture.date("2025-01-15 12:00"), Fixture.date("2025-07-15 12:00")] {
            let hours = Double(legal.secondsFromGMT(for: date)) / 3_600
            #expect(abs(solar - hours) <= 3, "\(zone): \(solar) hours against \(hours)")
        }
    }

    /// An island of Fiji (17.8° south) or Samoa (13.8° south, the only one here at 171.8° west).
    static func island(_ longitude: Double) -> GeoCoordinate {
        GeoCoordinate(latitude: longitude == -171.8 ? -13.8 : -17.8, longitude: longitude)
    }

    /// Islands of one country on both sides of 180° and islands east of it that count with Asia: the days on their legal
    /// clocks decide (Fable review of Z290 round 2, M4: D1, D2, E1, E2, S1, S2; C1 and C2 west of 180° for comparison).
    @Test(arguments: [
        (178.0, -178.8, "2024-12-31 22:00", "2025-01-05 22:00", 2),   // D1: 1 to 6 January there, four days
        (-178.8, 178.0, "2024-12-31 22:00", "2025-01-04 22:00", 1),   // D2: 1 to 5 January there, three days
        (174.0, 178.0, "2024-12-31 22:00", "2025-01-05 22:00", 2),    // C1
        (174.0, 178.0, "2024-12-31 22:00", "2025-01-04 22:00", 1),    // C2
        (178.0, -178.8, "2024-12-31 14:05", "2025-01-06 11:50", 2),   // E2: 1 January 02:05 to 6 January 23:50 there
        (-178.8, 178.0, "2025-01-01 11:55", "2025-01-04 12:05", 1),   // E1: 23:55 on 1 January to 00:05 on 5 January there
        (177.4, -171.8, "2024-12-31 22:00", "2025-01-05 21:00", 2),   // S1: Fiji (UTC+12) to Samoa (UTC+13), four days
        (-171.8, 177.4, "2024-12-31 21:00", "2025-01-04 22:00", 1),   // S2: back, three days
    ])
    func islandsAcrossTheDateLineCountTheirOwnDays(first: Double, second: Double, last: String, next: String, trips: Int) throws {
        let world = Self.library(last: last, next: next, first: Self.island(first), second: Self.island(second))
        for home in ["UTC", "Pacific/Fiji", "Europe/Berlin"] {
            #expect(Self.trips(world.assets, touching: world.first + world.second, calendar: try Self.homeClock(home)).count == trips)
        }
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
