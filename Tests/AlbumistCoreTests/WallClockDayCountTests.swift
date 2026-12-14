import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Day counts on the wall clock (Z191, second check of Z190 on 14.12.2026): where a clock change
/// skips midnight (Santiago in September, the Azores in March, Cairo in April), that day begins
/// at 01:00 and is 23 hours long, and counting from midnight to midnight with `Calendar` lost a
/// day in the atlas, the trip timeline, the finish time of the analysis and the start page.
@Suite("Day counts on the wall clock (Z191)")
struct WallClockDayCountTests {
    static func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    static func date(_ zone: String, _ year: Int, _ month: Int, _ day: Int, _ hour: Int) -> Date {
        calendar(zone).date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    /// The day after a skipped midnight is one day after the day before it, and one before the next.
    @Test(arguments: [("America/Santiago", 2026, 9, 6, 1), ("Atlantic/Azores", 2026, 3, 29, 1),
                      ("Africa/Cairo", 2026, 4, 24, 1), ("Europe/Berlin", 2026, 3, 29, 0)])
    func aDayThatBeginsAtOneIsOneDay(zone: String, year: Int, month: Int, day: Int, firstHour: Int) throws {
        let calendar = Self.calendar(zone), timeZone = calendar.timeZone
        let jump = Self.date(zone, year, month, day, 10)
        #expect(calendar.component(.hour, from: calendar.startOfDay(for: jump)) == firstHour)
        let before = Self.date(zone, year, month, day - 1, 10), after = Self.date(zone, year, month, day + 1, 10)
        #expect(LocalTime.days(from: before, to: jump, in: timeZone) == 1)
        #expect(LocalTime.days(from: jump, to: after, in: timeZone) == 1)
        #expect(LocalTime.days(from: jump, to: jump.addingTimeInterval(13 * 3_600), in: timeZone) == 0)
        #expect(LocalTime.days(from: after, to: before, in: timeZone) == -2)
        // The trip timeline: one day without photos between the day before and the day after.
        let twoAfter = Self.date(zone, year, month, day + 2, 10)
        #expect(TripTimeline.quietDays(from: jump, to: twoAfter, calendar: calendar) == 1)
        #expect(TripTimeline.quietDays(from: jump, to: after, calendar: calendar) == 0)
    }

    /// A trip from the day after the skipped midnight to the next is two days in the atlas.
    @Test func theAtlasCountsATripOverASkippedMidnightInFull() {
        let zone = "America/Santiago", trip = AlbumistID("trip-chile")
        let times = [Self.date(zone, 2026, 9, 6, 12), Self.date(zone, 2026, 9, 6, 18), Self.date(zone, 2026, 9, 7, 12)]
        let facts = times.enumerated().map { index, date in
            AssetFacts(asset: AssetSnapshot(id: AssetID("chile-\(index)"), creationDate: date),
                       place: PlaceComponents(isoCountryCode: "CL", country: "Chile", locality: "Santiago"),
                       tripID: trip, contentKnown: true)
        }
        let atlas = TravelAtlas.compute(facts: facts, calendar: Self.calendar(zone))
        #expect(atlas.longestTripDays == 2)
        #expect(atlas.trips.first?.days == 2)
    }

    /// Days apart are counted on the wall clock only (`LocalTime.days` or the wall calendar of
    /// `LocalTime.wallCalendar`, as `TripDetector` does), never from midnight to midnight of a
    /// calendar with a zone. The start page builds only on the Mac, so its code is read here.
    @Test func dayDifferencesAreCountedOnTheWallClockEverywhere() throws {
        let regex = try NSRegularExpression(pattern: "(\\w+)\\s*\\.dateComponents\\(\\s*\\[\\.day\\]")
        var found: [String] = []
        for file in AppSource.swiftFiles(under: "Sources") + AppSource.swiftFiles(under: "App") {
            let code = AppSource.code(try AppSource.read(file)) as NSString
            for match in regex.matches(in: code as String, range: NSRange(location: 0, length: code.length)) {
                found.append("\(file): \(code.substring(with: match.range(at: 1)))")
            }
        }
        #expect(found == ["Sources/AlbumistCore/Trips/TripDetector.swift: wall"])
    }
}
