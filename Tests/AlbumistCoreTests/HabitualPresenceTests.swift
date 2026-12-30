import Testing
@testable import AlbumistCore

/// How many days the user was at a place (Z218, `HabitualArea.presence`): the days around the photo days, every day at most three days
/// from one of them. Pinned here, so that a change of the reach shows (Fable K4, 15.12.2026).
@Suite("Presence at a place (Z218)")
struct HabitualPresenceTests {
    /// Photo days share the days between them: six days apart they cover 13 days, from seven days apart two whole weeks. Days before
    /// 1 January 2001 have negative numbers (`Day.number`).
    @Test(arguments: [
        ([], 0), ([100], 7), (Array(0...7), 14), ([0, 6], 13), ([0, 7], 14), ([0, 30], 14), ([-8_000, -7_994], 13),
    ])
    func photoDaysStandForTheWeekAroundThem(numbers: [Int], days: Int) {
        #expect(HabitualArea.presence(numbers) == days)
    }

    /// A photo day every week covers every day, as many days as a photo every day.
    @Test func aPhotoDayEveryWeekIsEveryDay() {
        #expect(HabitualArea.presence(Array(stride(from: 0, to: 364, by: 7))) == 364)
        #expect(HabitualArea.presence(Array(0..<358)) == 364)
    }

    /// The days around decide first which place the user is mostly at, the photo days only between equals: eight holidays of a week
    /// full of photos against a photo day every two weeks at home, and a second place with a photo day a week more.
    @Test func daysAroundDecideBeforePhotoDays() {
        #expect(HabitualArea.presence(Array(stride(from: 0, to: 364, by: 14))) == 182)
        #expect(HabitualArea.presence((0..<8).flatMap { start in (0..<7).map { start * 45 + $0 } }) == 104)
    }
}
