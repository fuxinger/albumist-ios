import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap
@testable import AlbumistSunWidget

/// What the sun widget shows in another time zone than the one its plan was made in (BEFUNDE Z781).
extension SunWidgetTimelineTests {
    /// What the widget shows from when to when over some days, iOS asking exactly when it was told to.
    static func played(_ plan: SunWidgetPlan, from start: Date, days: Double, calendar: Calendar) -> [(entry: SunWidgetTimeline.Entry, until: Date)] {
        var now = start, out: [(SunWidgetTimeline.Entry, Date)] = []
        while now < start + days * 86_400 {
            let answer = SunWidgetTimeline.answer(at: now, size: .large, plan: plan, sunk: nil, events: [], calendar: calendar)
            let times = answer.entries.map(\.date).filter { $0 < answer.again } + [answer.again]
            #expect(answer.again > now && times == times.sorted() && answer.entries.count <= SunWidgetTimeline.most)
            for (entry, until) in zip(answer.entries, times.dropFirst()) { out.append((entry, until)) }
            now = answer.again
        }
        return out
    }

    /// The plan Albumist wrote in Germany on that morning, with two months of the sun.
    static func home(_ month: Int, _ day: Int, showsAppointments: Bool = false) throws -> (opened: Date, plan: SunWidgetPlan) {
        let opened = try #require(calendar.date(from: DateComponents(year: 2027, month: month, day: day, hour: 9)))
        let days = (0..<60).compactMap { calendar.date(byAdding: .day, value: $0, to: opened) }
            .map { SunWidgetDay(holding: $0, home: GeoCoordinate(latitude: 50, longitude: 10), calendar: calendar).plan }
        return (opened, SunWidgetPlan(days: days, scenes: [.large: [scene("a"), scene("b")]], firstDay: calendar.startOfDay(for: opened),
                                      showsAppointments: showsAppointments, isGerman: true))
    }

    static let places = ["Europe/London", "Atlantic/Canary", "Europe/Istanbul", "Asia/Dubai", "Asia/Kathmandu", "Asia/Bangkok", "Asia/Tokyo",
                         "Pacific/Auckland", "America/New_York", "America/Los_Angeles", "Pacific/Honolulu", "Europe/Berlin"]

    /// He flies away without opening Albumist there. Yesterday's date stood on the sun for up to eight hours, and a flight of today was called
    /// tomorrow's (BEFUNDE Z781).
    @Test("At midnight where the iPhone is the date changes, to the second, whatever time zone Albumist was last open in", arguments: places)
    func midnightAway(_ name: String) throws {
        let there = try SunWidgetDayTests.calendar(name)
        for (month, day) in [(1, 12), (3, 26), (6, 20), (10, 29)] {
            for appointments in [true, false] {
                let (opened, plan) = try Self.home(month, day, showsAppointments: appointments)
                for (entry, until) in Self.played(plan, from: opened + 3 * 86_400, days: 7, calendar: there) {
                    let next = try #require(there.date(byAdding: .day, value: 1, to: there.startOfDay(for: entry.date)))
                    #expect(until <= next, "\(entry.date) stands until \(until)")
                }
            }
        }
    }

    @Test("Away from home the widget says what Albumist itself would write there", arguments: places)
    func dayAway(_ name: String) throws {
        let there = try SunWidgetDayTests.calendar(name)
        for (month, day) in [(1, 12), (6, 20)] {
            let (opened, plan) = try Self.home(month, day)
            for hour in stride(from: 0.0, to: 72, by: 1.5) {
                let now = opened + 3 * 86_400 + hour * 3_600, shown = try #require(plan.day(at: now, calendar: there))
                #expect(shown == SunWidgetDay(holding: now, home: GeoCoordinate(latitude: 50, longitude: 10), calendar: there).plan, "\(now)")
            }
        }
        // At noon in Bangkok it showed the night, and a sunrise in the afternoon.
        let (opened, plan) = try Self.home(1, 12), noon = there.startOfDay(for: opened + 2 * 86_400) + 12 * 3_600
        let entry = SunWidgetTimeline.answer(at: noon, size: .large, plan: plan, sunk: nil, events: [], calendar: there).entries[0]
        #expect((2...6).contains(entry.picture))
        #expect(plan.day(at: opened + 90 * 86_400, calendar: there) == nil, "a plan that ended has ended everywhere")
    }
}
