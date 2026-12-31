import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// "Seit wann" (E30-77) in the worlds of Fable's second round on 7919a17 (probes Q1–Q9, report on the project drive,
/// `sortly-review/bau-seit-wann/fable-r2.md`): years in another town, photographed rarely or between outings, with a day
/// or a few here every Christmas or so, ended no stay, and „Stimmt“ made those years trips (S1); weeks in the new town,
/// back in the old town and a holiday longer than the days there started the stay before the move (M3). Living
/// elsewhere for over a year now ends the stay, however rarely photographed (`HomeStayHistory.residenceEnd`).
@Suite("Seit wann: living elsewhere for over a year (Fable round 2)")
struct HomeStayStartResidenceTests {
    static let munich = Fixture.Places.munichHome
    static let berlin = HomeStayStartTests.berlin
    static let hamburg = HomeStayStartTests.hamburg
    static let paris = HomeStayStartTests.paris
    static let luebeck = HomeStayStartFableTests.luebeck
    static let izmir = GeoCoordinate(latitude: 38.4237, longitude: 27.1428)
    let detector = TripDetector(calendar: Fixture.calendar)
    let now = Fixture.date("2026-11-16")

    func start(_ assets: [AssetSnapshot], _ center: GeoCoordinate) -> Date? {
        HomeCandidates.stayStart(near: center, assets: assets, calendar: Fixture.calendar)
    }

    /// The trips with the home `center` from `since` („Stimmt“), or the analysis' own without it.
    func trips(_ assets: [AssetSnapshot], _ center: GeoCoordinate, from since: Date? = nil) -> [[AssetID]] {
        guard let since else { return detector.analyse(in: assets).trips.map(\.allAssetIDs) }
        let home = HomeSettings().choosing(HomePlace(center: center, components: nil), from: since, date: now)
        return detector.analyse(in: assets, home: home).trips.map(\.allAssetIDs)
    }

    /// How many of `photos` are on `trips`.
    func onTrips(_ photos: [AssetID], _ trips: [[AssetID]]) -> Int {
        Set(trips.flatMap { $0 }).intersection(photos).count
    }

    func day(_ date: String, plus days: Int) -> String { LifePatterns.ymd(LifePatterns.day(date, plus: days)) }

    // MARK: S1: years elsewhere with a day or a few here now and then

    /// Six years in Hamburg photographed every 22 to 60 days, one or three days in Munich every Christmas: the stay in
    /// Munich starts at the return, and „Stimmt“ makes the same trips as the analysis (before: the first move in 2015,
    /// up to 100 trips of the Hamburg years).
    @Test(arguments: [22, 28, 60], [1, 3])
    func yearsElsewhereWithDaysHereEachChristmasEndTheStay(every: Int, visit: Int) throws {
        var lib = LibraryBuilder()
        lib.daily(from: "2015-01-01", to: "2018-12-31", at: Self.munich, perDay: 2, hour: 19)
        let visits = (2019...2023).map { ("\($0)-12-24", day("\($0)-12-24", plus: visit - 1)) }
        lib.daily(from: "2019-01-01", to: "2024-12-31", at: Self.hamburg, perDay: 6, everyNthDay: every, hour: 12, skipping: visits)
        for (a, b) in visits { lib.daily(from: a, to: b, at: Self.munich, perDay: 3, hour: 15) }
        lib.daily(from: "2025-01-01", to: "2026-11-10", at: Self.munich, perDay: 2, hour: 19)
        let since = try #require(start(lib.assets, Self.munich))
        #expect(since == Fixture.date("2025-01-01"))
        #expect(trips(lib.assets, Self.munich, from: since) == trips(lib.assets, Self.munich))
    }

    /// A day in Munich every 330 to 420 days instead of each Christmas.
    @Test(arguments: [(22, 330), (22, 365), (60, 365), (60, 420), (30, 395)])
    func yearsElsewhereWithADayHereEveryYearOrSo(every: Int, gap: Int) throws {
        var lib = LibraryBuilder()
        lib.daily(from: "2015-01-01", to: "2018-12-31", at: Self.munich, perDay: 2, hour: 19)
        var visits: [(String, String)] = []
        var visit = day("2019-01-01", plus: gap - 10)
        while visit < "2024-12-01" { visits.append((visit, visit)); visit = day(visit, plus: gap) }
        lib.daily(from: "2019-01-01", to: "2024-12-31", at: Self.hamburg, perDay: 6, everyNthDay: every, hour: 12, skipping: visits)
        for (a, _) in visits { for q in 0..<3 { _ = lib.photo(at: Fixture.date("\(a) 15:00").addingTimeInterval(Double(q) * 600), Self.munich) } }
        lib.daily(from: "2025-01-01", to: "2026-11-10", at: Self.munich, perDay: 2, hour: 19)
        let since = try #require(start(lib.assets, Self.munich))
        #expect(since == Fixture.date("2025-01-01"))
        #expect(trips(lib.assets, Self.munich, from: since) == trips(lib.assets, Self.munich))
    }

    /// Hamburg and an outing to Lübeck in turn every few days, three days in Munich every Christmas, back in October.
    @Test(arguments: [2, 3, 4, 6])
    func yearsBetweenOutingsWithChristmasHereEndTheStay(every: Int) throws {
        var lib = LibraryBuilder()
        lib.daily(from: "2015-01-01", to: "2018-12-31", at: Self.munich, perDay: 2, hour: 19)
        var date = Fixture.date("2019-01-01"), n = 0
        while date <= Fixture.date("2024-09-30") {
            if ["12-24", "12-25", "12-26"].contains(LifePatterns.ymd(date).suffix(5)) {
                for q in 0..<3 { _ = lib.photo(at: date.addingTimeInterval(Double(15 * 3_600 + q * 900)), Self.munich) }
            } else if n % every == 0 {
                let place = (n / every).isMultiple(of: 2) ? Self.hamburg : Self.luebeck
                for q in 0..<4 { _ = lib.photo(at: date.addingTimeInterval(Double(12 * 3_600 + q * 900)), place) }
            }
            date = date.addingTimeInterval(86_400); n += 1
        }
        lib.daily(from: "2024-10-01", to: "2026-11-10", at: Self.munich, perDay: 2, hour: 19)
        let since = try #require(start(lib.assets, Self.munich))
        #expect(since == Fixture.date("2024-10-01"))
        #expect(trips(lib.assets, Self.munich, from: since) == trips(lib.assets, Self.munich))
    }

    /// The user of the sollwerte H5 (a photo at home every 30 days, five holidays of 8 days in Paris a year), three years
    /// in Hamburg with a day in Munich at Christmas: back in Munich on 1 January 2024, and „Stimmt“ puts no photo of the
    /// Hamburg years on a trip that the analysis does not.
    @Test func anH5UserWithADayHereAtChristmasInTheYearsAway() throws {
        var lib = LibraryBuilder()
        func year(_ year: Int, home: GeoCoordinate, visit: Bool) -> [AssetID] {
            var ids: [AssetID] = []
            let first = Fixture.date("\(year)-01-01")
            let holidays = Set([10, 76, 142, 208, 274].flatMap { $0..<($0 + 8) })
            for d in stride(from: 0, through: 364, by: 30) where !holidays.contains(d) {
                for p in 0..<6 { ids.append(lib.photo(at: first.addingTimeInterval(Double(d * 86_400 + 10 * 3_600 + p * 600)), home)) }
            }
            for d in holidays.sorted() { for h in 10..<18 { _ = lib.photo(at: first.addingTimeInterval(Double(d * 86_400 + h * 3_600)), Self.paris) } }
            if visit { for p in 0..<4 { _ = lib.photo(at: first.addingTimeInterval(Double(357 * 86_400 + 15 * 3_600 + p * 600)), Self.munich) } }
            return ids
        }
        _ = year(2019, home: Self.munich, visit: false)
        _ = year(2020, home: Self.munich, visit: false)
        let hamburg = year(2021, home: Self.hamburg, visit: true) + year(2022, home: Self.hamburg, visit: true)
            + year(2023, home: Self.hamburg, visit: false)
        _ = year(2024, home: Self.munich, visit: false)
        _ = year(2025, home: Self.munich, visit: false)
        let since = try #require(start(lib.assets, Self.munich))
        #expect(since == Fixture.date("2024-01-01"))
        #expect(onTrips(hamburg, trips(lib.assets, Self.munich, from: since)) == onTrips(hamburg, trips(lib.assets, Self.munich)))
    }

    /// Two years in the old town, photographed every few days in turn with an outing, four days in the new town each
    /// March, then the move: the stay starts at the move (before: at the first visit, up to 708 photos of the old town
    /// on trips).
    @Test(arguments: [2, 3, 4, 7])
    func visitsEachSpringFromAnOldTownBetweenOutings(every: Int) throws {
        var lib = LibraryBuilder()
        var date = Fixture.date("2022-06-01"), n = 0
        let visits = [Fixture.date("2023-03-10")...Fixture.date("2023-03-13"), Fixture.date("2024-03-10")...Fixture.date("2024-03-13")]
        while date <= Fixture.date("2024-06-30") {
            if !visits.contains(where: { $0.contains(date) }) {
                let place = n.isMultiple(of: 2) ? Self.munich : LifePatterns.Places.garmisch
                for q in 0..<3 { _ = lib.photo(at: date.addingTimeInterval(Double(12 * 3_600 + q * 900)), place) }
            }
            date = date.addingTimeInterval(Double(every) * 86_400); n += 1
        }
        lib.daily(from: "2023-03-10", to: "2023-03-13", at: Self.berlin, perDay: 3, hour: 10)
        lib.daily(from: "2024-03-10", to: "2024-03-13", at: Self.berlin, perDay: 3, hour: 10)
        lib.daily(from: "2024-07-01", to: "2024-12-31", at: Self.berlin, perDay: 2, hour: 19)
        let since = try #require(start(lib.assets, Self.berlin))
        #expect(since == Fixture.date("2024-07-01"))
        #expect(trips(lib.assets, Self.berlin, from: since) == trips(lib.assets, Self.berlin))
    }

    // MARK: M3: weeks in the new town, back in the old town, a holiday, then the move

    /// Years in Munich, weeks in Berlin, days back in Munich, a holiday at the lake longer than those, then the move:
    /// the stay starts at the move. Two months in Berlin are everyday life there, with „Stimmt“ as without; a month before the day
    /// the user moved in is a visit (Fuchs 17.12.2026, E30-91 R9), and the days back in Munich are at home.
    @Test(arguments: [(60, 20, 25), (30, 20, 25), (21, 14, 21), (60, 30, 35)])
    func weeksInTheNewTownThenTheOldTownAndAHoliday(new: Int, old: Int, holiday: Int) throws {
        var lib = LibraryBuilder()
        lib.daily(from: "2019-01-01", to: "2023-06-30", at: Self.munich, perDay: 2, hour: 19)
        var from = "2023-07-01"
        let weeks = lib.daily(from: from, to: day(from, plus: new - 1), at: Self.berlin, perDay: 2, hour: 19)
        from = day(from, plus: new)
        lib.daily(from: from, to: day(from, plus: old - 1), at: Self.munich, perDay: 2, hour: 19)
        from = day(from, plus: old)
        let lake = lib.daily(from: from, to: day(from, plus: holiday - 1), at: Fixture.Places.gardaLake, perDay: 6, hour: 10)
        from = day(from, plus: holiday)
        lib.daily(from: from, to: "2024-12-31", at: Self.berlin, perDay: 2, hour: 19)
        let since = try #require(start(lib.assets, Self.berlin))
        #expect(since == Fixture.date(from))
        #expect(trips(lib.assets, Self.berlin, from: since) == (new >= HabitualArea.livingDays ? trips(lib.assets, Self.berlin) : [weeks, lake]))
    }

    /// Four months in Berlin are living there (`HomeCandidates.shortTimeAwayDays`): the stay starts with them, and the
    /// days back in Munich after them are a trip (Fable round 2: the earlier date is as defensible here).
    @Test func fourMonthsInTheNewTownAreLivingThere() throws {
        var lib = LibraryBuilder()
        lib.daily(from: "2019-01-01", to: "2023-06-30", at: Self.munich, perDay: 2, hour: 19)
        lib.daily(from: "2023-07-01", to: "2023-10-28", at: Self.berlin, perDay: 2, hour: 19)
        lib.daily(from: "2023-10-29", to: "2023-11-17", at: Self.munich, perDay: 2, hour: 19)
        lib.daily(from: "2023-11-18", to: "2023-12-12", at: Fixture.Places.gardaLake, perDay: 6, hour: 10)
        lib.daily(from: "2023-12-13", to: "2024-12-31", at: Self.berlin, perDay: 2, hour: 19)
        #expect(start(lib.assets, Self.berlin) == Fixture.date("2023-07-01"))
    }

    // MARK: Not too late: a stay of months here ends the time at the other place

    /// Moved from Munich to Berlin, two weeks back in Munich half a year later, or every Christmas since: the months in
    /// Berlin between end the time in Munich, so the stay starts at the move.
    @Test func twoWeeksInTheOldTownHalfAYearAfterTheMove() throws {
        var lib = LibraryBuilder()
        lib.daily(from: "2019-01-01", to: "2024-06-30", at: Self.munich, perDay: 2, hour: 19)
        let a = day("2024-07-01", plus: 170), b = day(a, plus: 13)
        lib.daily(from: "2024-07-01", to: "2026-06-30", at: Self.berlin, perDay: 2, hour: 19, skipping: [(a, b)])
        lib.daily(from: a, to: b, at: Self.munich, perDay: 6, hour: 10)
        #expect(start(lib.assets, Self.berlin) == Fixture.date("2024-07-01"))
    }

    @Test(arguments: [Fixture.Places.munichHome, HomeStayStartResidenceTests.izmir])
    func twoWeeksInTheOldHomeTownEveryChristmas(old: GeoCoordinate) throws {
        var lib = LibraryBuilder()
        let christmas = (2019...2025).map { ("\($0)-12-23", day("\($0)-12-23", plus: 13)) }
        lib.daily(from: "2015-01-01", to: "2019-06-30", at: old, perDay: 2, hour: 19)
        lib.daily(from: "2019-07-01", to: "2026-11-10", at: Self.berlin, perDay: 2, hour: 19, skipping: christmas)
        for (a, b) in christmas { lib.daily(from: a, to: b, at: old, perDay: 5, hour: 11) }
        #expect(start(lib.assets, Self.berlin) == Fixture.date("2019-07-01"))
    }

    // MARK: Z286: a visit to the old town soon after the move

    /// Two days in the old town at the start of a trip in the first two months after the move: the stay starts at the
    /// move (Fable round 3: a month with photos here and there does not carry the time in the old town on; before, the
    /// end of that visit, a later month, Z286), and „Stimmt“ makes the whole trip a trip and none of the years before.
    @Test(arguments: [(20, 35), (60, 35), (20, 20)])
    func aTripThroughTheOldTownSoonAfterTheMove(home: Int, trip: Int) throws {
        var lib = LibraryBuilder()
        let everyday = lib.daily(from: "2022-01-01", to: "2024-06-30", at: Self.munich, perDay: 2, hour: 19)
        lib.daily(from: "2024-07-01", to: day("2024-07-01", plus: home - 1), at: Self.berlin, perDay: 2, hour: 19)
        let t0 = day("2024-07-01", plus: home)
        let italy = [Fixture.Places.rome, Fixture.Places.florence, Fixture.Places.naples, Fixture.Places.gardaLake]
        var away: [AssetID] = []
        for n in 0..<trip {
            let place = n < 2 ? Self.munich : italy[(n / 7) % 4]
            for p in 0..<4 { away.append(lib.photo(at: Fixture.date(t0).addingTimeInterval(Double(n * 86_400 + 10 * 3_600 + p * 900)), place)) }
        }
        lib.daily(from: day(t0, plus: trip), to: "2025-06-30", at: Self.berlin, perDay: 2, hour: 19)
        let since = try #require(start(lib.assets, Self.berlin))
        #expect(since == Fixture.date("2024-07-01"))
        let picked = trips(lib.assets, Self.berlin, from: since)
        #expect(onTrips(away, picked) == away.count)
        #expect(onTrips(everyday, picked) == 0)
    }

    // MARK: Known issue Z286: weeks in the old home town within a year of the move

    /// Two weeks and more in the old home town within a year of the move: the proposal is the end of those weeks, a later
    /// month (Z286). „Stimmt“ makes the analysis' own trips, and the month stays visible and changeable.
    @Test(arguments: [(21, 60), (15, 170), (21, 240), (16, 340)])
    func weeksInTheOldTownWithinAYearOfTheMove(holiday: Int, after: Int) throws {
        var lib = LibraryBuilder()
        lib.daily(from: "2019-01-01", to: "2024-06-30", at: Self.munich, perDay: 2, hour: 19)
        let a = day("2024-07-01", plus: after), b = day(a, plus: holiday - 1)
        lib.daily(from: "2024-07-01", to: "2026-06-30", at: Self.berlin, perDay: 2, hour: 19, skipping: [(a, b)])
        lib.daily(from: a, to: b, at: Self.munich, perDay: 6, hour: 10)
        let since = try #require(start(lib.assets, Self.berlin))
        withKnownIssue("Z286: weeks in the old home town within a year of the move end the stay") {
            #expect(since == Fixture.date("2024-07-01"))
        }
        #expect(trips(lib.assets, Self.berlin, from: since) == trips(lib.assets, Self.berlin))
    }
}
