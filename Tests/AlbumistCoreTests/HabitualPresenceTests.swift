import Testing
@testable import AlbumistCore

/// The rule for which of two places a time belongs to (Z218, `HabitualArea.Presence`).
///
/// The days around the photo days first, every day at most three days from one of them, then the
/// photo days. Pinned here, so that a change of the reach or of the order shows (Fable K4, 15.12.2026).
@Suite("Presence at a place (Z218)")
struct HabitualPresenceTests {
    typealias Presence = HabitualArea.Presence

    @Test func onePhotoDayStandsForTheWeekAroundIt() {
        #expect(Presence(dayNumbers: [100]) == Presence(daysAround: 7, days: 1))
        #expect(Presence(dayNumbers: [Int]()) == Presence(daysAround: 0, days: 0))
    }

    @Test func eightDaysOfHolidayAreFourteenDays() {
        #expect(Presence(dayNumbers: Array(0...7)) == Presence(daysAround: 14, days: 8))
    }

    /// Photo days share the days between them: six days apart they cover 13 days, from seven days
    /// apart two whole weeks.
    @Test func photoDaysInTheSameWeekShareIt() {
        #expect(Presence(dayNumbers: [0, 6]) == Presence(daysAround: 13, days: 2))
        #expect(Presence(dayNumbers: [0, 7]) == Presence(daysAround: 14, days: 2))
        #expect(Presence(dayNumbers: [0, 30]) == Presence(daysAround: 14, days: 2))
    }

    /// A photo day every week covers every day, as many days as a photo every day; only then do the
    /// photo days decide.
    @Test func aPhotoDayEveryWeekIsEveryDay() {
        let weekly = Presence(dayNumbers: Array(stride(from: 0, to: 364, by: 7)))
        let daily = Presence(dayNumbers: Array(0..<358))
        #expect(weekly == Presence(daysAround: 364, days: 52))
        #expect(weekly.daysAround == daily.daysAround)
        #expect(weekly < daily)
    }

    /// Days before 1 January 2001 have negative numbers (`Day.number`).
    @Test func daysBefore2001Count() {
        #expect(Presence(dayNumbers: [-8_000, -7_994]) == Presence(daysAround: 13, days: 2))
    }

    /// The days around decide first, the photo days only between equals; equals are not ahead.
    @Test func daysAroundDecideBeforePhotoDays() {
        #expect(Presence(daysAround: 14, days: 2) < Presence(daysAround: 14, days: 8))
        #expect(Presence(daysAround: 13, days: 100) < Presence(daysAround: 14, days: 1))
        #expect(!(Presence(daysAround: 14, days: 2) < Presence(daysAround: 14, days: 2)))
    }
}
