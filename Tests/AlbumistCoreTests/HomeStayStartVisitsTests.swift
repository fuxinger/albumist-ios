import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// "Seit wann" (E30-77, E30-83) in the worlds of Fable's third round on a39ac1c (report on the project drive,
/// `sortly-review/bau-seit-wann/fable-r3.md`): years in another town photographed every six to eight weeks with several
/// visits here a year, or with weekends there before or after those years (S1: the proposal was the first move-in, and
/// „Stimmt“ made the everyday photos of those years trips); visits to the old town or a third place after a move, and
/// days at the place of a year abroad just before or after it (M1, M3: a later month, up to the day after the last
/// visit). The time living elsewhere is now the stretch of calendar months in which the place there has photos in more
/// months than this one (`HomeStayHistory.residenceEnd`); in doubt the later date (M2, Z289; Fuchs 17.12.2026, E30-89).
@Suite("Seit wann: visits here and there (Fable round 3)")
struct HomeStayStartVisitsTests {
    static let munich = Fixture.Places.munichHome
    static let berlin = HomeStayStartTests.berlin
    static let hamburg = HomeStayStartTests.hamburg
    static let paris = HomeStayStartTests.paris
    let r = HomeStayStartResidenceTests()

    /// A weekend (two days) every `gap` days from `from` to before `to`.
    func weekends(every gap: Int, from: String, to: String) -> [(String, String)] {
        var result: [(String, String)] = [], d = from
        while d < to { result.append((d, r.day(d, plus: 1))); d = r.day(d, plus: gap) }
        return result
    }

    // MARK: S1: years elsewhere with several visits here a year

    /// Six years in Hamburg photographed every 45 or 60 days, three or four visits of one or three days here a year: the
    /// stay starts at the return, and „Stimmt“ puts no more of the Hamburg photos on trips than the analysis does (on
    /// a39ac1c the first move-in in 2015, and all of them).
    @Test(arguments: [(60, 4, 1), (60, 4, 3), (45, 4, 3), (60, 3, 3)])
    func yearsElsewhereWithSeveralVisitsHereAYear(every: Int, visits: Int, days: Int) throws {
        var lib = LibraryBuilder()
        lib.daily(from: "2015-01-01", to: "2018-12-31", at: Self.munich, perDay: 2, hour: 19)
        var here: [(String, String)] = []
        for year in 2019...2024 {
            for d in ["12-24", "04-10", "08-01", "10-20"].prefix(visits) where !(year == 2024 && d == "12-24") {
                here.append(("\(year)-\(d)", r.day("\(year)-\(d)", plus: days - 1)))
            }
        }
        let other = lib.daily(from: "2019-01-01", to: "2024-12-31", at: Self.hamburg, perDay: 6, everyNthDay: every, hour: 12, skipping: here)
        for (a, b) in here { lib.daily(from: a, to: b, at: Self.munich, perDay: 3, hour: 15) }
        lib.daily(from: "2025-01-01", to: "2026-11-10", at: Self.munich, perDay: 2, hour: 19)
        let since = try #require(r.start(lib.assets, Self.munich))
        #expect(since == Fixture.date("2025-01-01"))
        #expect(r.onTrips(other, r.trips(lib.assets, Self.munich, from: since)) == r.onTrips(other, r.trips(lib.assets, Self.munich)))
    }

    /// Two years in Hamburg (a photo day every 22 days, a day here each Christmas), and before or after them a weekend
    /// there every 30 days for one or two years: the stay starts at the return or at the Christmas visit just before it, with the trips
    /// the analysis finds itself. From the Christmas visit on, the one day in Hamburg after it, 27 December, is a trip, too; all others
    /// are the same as from the return (on a39ac1c the first move-in in 2015 and the Hamburg photos on trips, or with the weekends
    /// after the return a December a year later; until the one rule about home, A249, eight more days in Hamburg were trips).
    @Test(arguments: [(24, 0), (0, 24), (12, 12)])
    func weekendsInTheOtherTownBeforeOrAfterTheYearsThere(before: Int, after: Int) throws {
        var lib = LibraryBuilder()
        let visits = weekends(every: 30, from: r.day("2019-01-01", plus: -30 * before), to: before > 0 ? "2018-12-20" : "2015-01-01")
            + weekends(every: 30, from: "2021-02-06", to: after > 0 ? r.day("2021-01-01", plus: 30 * after) : "2021-02-06")
        lib.daily(from: "2015-01-01", to: "2018-12-31", at: Self.munich, perDay: 2, hour: 19, skipping: visits)
        let christmas = [("2019-12-24", "2019-12-24"), ("2020-12-24", "2020-12-24")]
        let there = lib.daily(from: "2019-01-01", to: "2020-12-31", at: Self.hamburg, perDay: 6, everyNthDay: 22, hour: 12, skipping: christmas)
        for (a, b) in christmas { lib.daily(from: a, to: b, at: Self.munich, perDay: 3, hour: 15) }
        lib.daily(from: "2021-01-01", to: "2026-11-10", at: Self.munich, perDay: 2, hour: 19, skipping: visits)
        for (a, b) in visits { lib.daily(from: a, to: b, at: Self.hamburg, perDay: 4, hour: 11) }
        let since = try #require(r.start(lib.assets, Self.munich))
        #expect(since >= Fixture.date("2020-12-24") && since <= Fixture.date("2021-01-01"))
        let trips = r.trips(lib.assets, Self.munich, from: since), fromTheReturn = r.trips(lib.assets, Self.munich, from: Fixture.date("2021-01-01"))
        #expect(trips == r.trips(lib.assets, Self.munich))
        #expect(trips.filter { Set($0) != Set(there.suffix(6)) } == fromTheReturn)
        #expect(r.onTrips(there, fromTheReturn) == 0)
    }

    // MARK: M1, M3: visits there after a move or around a year abroad

    /// Moved from Munich to Berlin, since then a day or two in Munich every 30 to 85 days, or one day 10 to 89 days after
    /// the move: the stay starts at the move (on a39ac1c the day after the last visit), and „Stimmt“ makes the visits trips.
    @Test(arguments: [(30, 1, false), (60, 2, false), (85, 1, false), (10, 1, true), (89, 1, true)])
    func daysInTheOldTownAfterTheMove(gap: Int, days: Int, once: Bool) throws {
        var lib = LibraryBuilder()
        lib.daily(from: "2019-01-01", to: "2024-06-30", at: Self.munich, perDay: 2, hour: 19)
        var visits: [(String, String)] = [], d = r.day("2024-07-01", plus: gap)
        while d < "2026-10-01" { visits.append((d, r.day(d, plus: days - 1))); d = once ? "2026-10-01" : r.day(d, plus: gap) }
        lib.daily(from: "2024-07-01", to: "2026-11-10", at: Self.berlin, perDay: 2, hour: 19, skipping: visits)
        var there: [AssetID] = []
        for (a, b) in visits { there += lib.daily(from: a, to: b, at: Self.munich, perDay: 5, hour: 11) }
        let since = try #require(r.start(lib.assets, Self.berlin))
        #expect(since == Fixture.date("2024-07-01"))
        #expect(r.onTrips(there, r.trips(lib.assets, Self.berlin, from: since)) == there.count)
    }

    /// Moved from Munich to Berlin, and all the time, before and after, a weekend in Hamburg every 30 days; or six years
    /// in Hamburg and back in Munich, with a weekend in Berlin every 30 days all the time: the stay starts at the move or
    /// the return (on a39ac1c the day after the last weekend there).
    @Test(arguments: [1, 7])
    func aThirdPlaceVisitedAllTheTime(every: Int) throws {
        var lib = LibraryBuilder()
        let away = weekends(every: 30, from: "2019-01-12", to: "2026-10-25")
        lib.daily(from: "2019-01-01", to: "2024-06-30", at: Self.munich, perDay: 2, everyNthDay: every, hour: 19, skipping: away)
        lib.daily(from: "2024-07-01", to: "2026-11-10", at: Self.berlin, perDay: 2, everyNthDay: every, hour: 19, skipping: away)
        for (a, b) in away { lib.daily(from: a, to: b, at: Self.hamburg, perDay: 5, hour: 11) }
        #expect(r.start(lib.assets, Self.berlin) == Fixture.date("2024-07-01"))

        var back = LibraryBuilder()
        back.daily(from: "2015-01-01", to: "2018-12-31", at: Self.munich, perDay: 2, hour: 19)
        back.daily(from: "2019-01-01", to: "2024-12-31", at: Self.hamburg, perDay: 4, everyNthDay: every == 1 ? 1 : 22, hour: 12, skipping: away)
        back.daily(from: "2025-01-01", to: "2026-11-10", at: Self.munich, perDay: 2, hour: 19, skipping: away)
        for (a, b) in away { back.daily(from: a, to: b, at: Self.berlin, perDay: 5, hour: 11) }
        #expect(r.start(back.assets, Self.munich) == Fixture.date("2025-01-01"))
    }

    /// A year abroad (364 days in Paris) with two days there 60 days before it or 30 or 60 days after it, or ten months in
    /// Hamburg with two days there 80 days after the return: the stay starts at the first move-in (E30-77; on a39ac1c the
    /// return or the day after those two days).
    @Test(arguments: [(60, 0), (0, 30), (0, 60)])
    func aYearAbroadWithTwoDaysThereBeforeOrAfter(before: Int, after: Int) throws {
        var lib = LibraryBuilder()
        let leave = "2022-09-01", back = r.day(leave, plus: 364)
        var there: [(String, String)] = []
        if before > 0 { let d = r.day(leave, plus: -before); there.append((d, r.day(d, plus: 1))) }
        if after > 0 { let d = r.day(back, plus: after); there.append((d, r.day(d, plus: 1))) }
        lib.daily(from: "2020-01-01", to: r.day(leave, plus: -1), at: Self.munich, perDay: 2, hour: 19, skipping: there)
        lib.daily(from: leave, to: r.day(back, plus: -1), at: Self.paris, perDay: 3, hour: 12)
        lib.daily(from: back, to: "2026-11-10", at: Self.munich, perDay: 2, hour: 19, skipping: there)
        for (a, b) in there { lib.daily(from: a, to: b, at: Self.paris, perDay: 4, hour: 11) }
        #expect(r.start(lib.assets, Self.munich) == Fixture.date("2020-01-01"))

        var months = LibraryBuilder()
        let v = r.day("2019-11-01", plus: 80)
        months.daily(from: "2015-01-01", to: "2018-12-31", at: Self.munich, perDay: 2, hour: 19)
        months.daily(from: "2019-01-01", to: "2019-10-31", at: Self.hamburg, perDay: 3, hour: 12)
        months.daily(from: "2019-11-01", to: "2026-11-10", at: Self.munich, perDay: 2, hour: 19, skipping: [(v, r.day(v, plus: 1))])
        months.daily(from: v, to: r.day(v, plus: 1), at: Self.hamburg, perDay: 4, hour: 11)
        #expect(r.start(months.assets, Self.munich) == Fixture.date("2015-01-01"))
    }

    // MARK: Z289: in doubt the later date (Fuchs 17.12.2026, E30-89)

    /// Home photographed every 30 days, nine holidays of eight days a year in Paris, 2019 to 2025: Paris has photos in more
    /// months than home, so the proposal is after the last holiday (Z289, as on main before E30-77; on a39ac1c the first
    /// move-in). So decided by Fuchs on 17.12.2026 (E30-89, „Ja, im Zweifel später“): too early would make the everyday
    /// photos of years elsewhere trips (S1), too late is like no answer, and the user sees the month and can change it.
    /// „Stimmt“ puts no holiday photo on a trip the analysis does not.
    @Test func manyHolidaysAtOnePlaceAndAPhotoAtHomeEachMonth() throws {
        var lib = LibraryBuilder()
        var holiday: [AssetID] = []
        var lastHoliday = Date.distantPast
        for year in 2019...2025 {
            let first = Fixture.date("\(year)-01-01")
            let away = Set([10, 50, 90, 130, 170, 210, 250, 290, 330].flatMap { $0..<($0 + 8) })
            for d in stride(from: 0, through: 364, by: 30) where !away.contains(d) {
                for p in 0..<6 { _ = lib.photo(at: first.addingTimeInterval(Double(d * 86_400 + 10 * 3_600 + p * 600)), Self.munich) }
            }
            for d in away.sorted() {
                for h in 10..<18 {
                    let at = first.addingTimeInterval(Double(d * 86_400 + h * 3_600))
                    holiday.append(lib.photo(at: at, Self.paris))
                    lastHoliday = max(lastHoliday, at)
                }
            }
        }
        let since = try #require(r.start(lib.assets, Self.munich))
        #expect(since > lastHoliday, "in doubt the later date (E30-89): \(since), last holiday \(lastHoliday)")
        #expect(r.onTrips(holiday, r.trips(lib.assets, Self.munich, from: since)) <= r.onTrips(holiday, r.trips(lib.assets, Self.munich)))
    }
}
