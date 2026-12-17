import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// "Seit wann" (E30-77) in the worlds of Fable's first round on a2b2ac7 (probes P1–P22, report on the project drive,
/// `sortly-review/bau-seit-wann/fable-r1.md`): years elsewhere photographed rarely or between outings ended no stay,
/// and „Stimmt“ made them trips (S1); weeks in the new town and back before a move, or a semester soon after the first
/// photos, started the stay (M1); holidays at home between two at one place, Christmas at home in a year abroad and a
/// holiday in the first year after a move ended it (M2); a visit, then months in the old town photographed on a few
/// days, started it (P21).
@Suite("Seit wann: Fable round 1 (S1, M1, M2)")
struct HomeStayStartFableTests {
    static let munich = Fixture.Places.munichHome
    static let berlin = HomeStayStartTests.berlin
    static let hamburg = HomeStayStartTests.hamburg
    static let paris = HomeStayStartTests.paris
    static let rome = Fixture.Places.rome
    static let luebeck = GeoCoordinate(latitude: 53.8655, longitude: 10.6866)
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

    func day(_ date: String, plus days: Int) -> String { LifePatterns.ymd(LifePatterns.day(date, plus: days)) }

    // MARK: S1: years elsewhere, however rarely photographed there

    /// Six years in Hamburg photographed every few weeks between years in Munich: the stay in Munich starts at the
    /// return, and „Stimmt“ makes the same trips as the analysis (before: the first move in 2015, the Hamburg years up
    /// to 100 trips).
    @Test(arguments: [7, 22, 28, 60])
    func yearsElsewhereRarelyPhotographedEndTheStay(every: Int) throws {
        var lib = LibraryBuilder()
        lib.daily(from: "2015-01-01", to: "2018-12-31", at: Self.munich, perDay: 2, hour: 19)
        lib.daily(from: "2019-01-01", to: "2024-12-31", at: Self.hamburg, perDay: 6, everyNthDay: every, hour: 12)
        lib.daily(from: "2025-01-01", to: "2026-11-10", at: Self.munich, perDay: 2, hour: 19)
        let since = try #require(start(lib.assets, Self.munich))
        #expect(since == Fixture.date("2025-01-01"))
        #expect(trips(lib.assets, Self.munich, from: since) == trips(lib.assets, Self.munich))
    }

    /// The years elsewhere photographed every few days, in turn in town and on an outing 57 km away: no stretch of days
    /// there is dense enough for a time away, the years still are one.
    @Test(arguments: [2, 3, 6])
    func yearsElsewhereBetweenOutingsEndTheStay(every: Int) {
        var lib = LibraryBuilder()
        lib.daily(from: "2015-01-01", to: "2018-12-31", at: Self.munich, perDay: 2, hour: 19)
        var date = Fixture.date("2019-01-01"), n = 0
        while date <= Fixture.date("2024-12-31") {
            for p in 0..<4 { _ = lib.photo(at: date.addingTimeInterval(Double(12 * 3_600 + p * 900)), n % 2 == 0 ? Self.hamburg : Self.luebeck) }
            date = date.addingTimeInterval(Double(every) * 86_400)
            n += 1
        }
        lib.daily(from: "2025-01-01", to: "2026-11-10", at: Self.munich, perDay: 2, hour: 19)
        #expect(start(lib.assets, Self.munich) == Fixture.date("2025-01-01"))
    }

    /// One day in the new town three years before the move, the old town photographed every two to four weeks: the
    /// stay starts at the move (before, with a photo every 30 days: on the one day, and 38 trips).
    @Test(arguments: [14, 21, 30])
    func oneDayInTheNewTownYearsBeforeTheMove(every: Int) throws {
        var lib = LibraryBuilder()
        let old = lib.daily(from: "2019-01-01", to: "2024-06-30", at: Self.munich, perDay: 6, everyNthDay: every, hour: 12,
                            skipping: [("2021-05-01", "2021-05-01")])
        for p in 0..<6 { _ = lib.photo(at: Fixture.date("2021-05-01 12:00").addingTimeInterval(Double(p) * 600), Self.berlin) }
        lib.daily(from: "2024-07-01", to: "2024-12-31", at: Self.berlin, perDay: 6, everyNthDay: every, hour: 12)
        let since = try #require(start(lib.assets, Self.berlin))
        #expect(since == Fixture.date("2024-07-01"))
        #expect(Set(trips(lib.assets, Self.berlin, from: since).joined()).isDisjoint(with: old))
    }

    /// The H5 user (home every 30 days, five holidays of eight days in Paris a year) lived in Hamburg for three years
    /// between years in Munich: the stay starts on the first day back. The town photographed once a month is where they
    /// lived, not Paris with eight photo days a holiday.
    @Test func anH5UserBackAfterThreeYearsElsewhere() {
        var lib = LibraryBuilder()
        func year(_ year: Int, home: GeoCoordinate) {
            let first = Fixture.date("\(year)-01-01")
            let holidays = Set([10, 76, 142, 208, 274].flatMap { $0..<($0 + 8) })
            for d in stride(from: 0, through: 364, by: 30) where !holidays.contains(d) {
                for p in 0..<6 { _ = lib.photo(at: first.addingTimeInterval(Double(d * 86_400 + 10 * 3_600 + p * 600)), home) }
            }
            for d in holidays.sorted() {
                for h in 10..<18 { _ = lib.photo(at: first.addingTimeInterval(Double(d * 86_400 + h * 3_600)), Self.paris) }
            }
        }
        for (y, home) in [(2019, Self.munich), (2020, Self.munich), (2021, Self.hamburg), (2022, Self.hamburg), (2023, Self.hamburg),
                          (2024, Self.munich), (2025, Self.munich)] { year(y, home: home) }
        #expect(start(lib.assets, Self.munich) == Fixture.date("2024-01-01"))
    }

    // MARK: M1: weeks in the new town before the move, a semester soon after the first photos

    /// Years in Munich, then weeks in Berlin and back twice (moving bit by bit), then the move: the stay starts at the
    /// move, and the last weeks in Munich are no trip (before: from the second stay in Berlin, the 60 or 90 days in
    /// Munich one trip).
    @Test(arguments: [(30, 20, 25, 60), (30, 20, 25, 90), (21, 14, 21, 45), (14, 14, 14, 30), (30, 40, 25, 60)])
    func weeksInTheNewTownTwiceBeforeTheMove(b1: Int, a1: Int, b2: Int, a2: Int) throws {
        var lib = LibraryBuilder()
        lib.daily(from: "2019-01-01", to: "2023-06-30", at: Self.munich, perDay: 2, hour: 19)
        var from = "2023-07-01", last: [AssetID] = []
        for (days, place) in [(b1, Self.berlin), (a1, Self.munich), (b2, Self.berlin), (a2, Self.munich)] {
            last = lib.daily(from: from, to: day(from, plus: days - 1), at: place, perDay: 2, hour: 19)
            from = day(from, plus: days)
        }
        lib.daily(from: from, to: "2024-12-31", at: Self.berlin, perDay: 2, hour: 19)
        let since = try #require(start(lib.assets, Self.berlin))
        #expect(since == Fixture.date(from))
        #expect(Set(trips(lib.assets, Self.berlin, from: since).joined()).isDisjoint(with: last))
    }

    /// The library starts some weeks or months before a semester in Berlin, then ten months back in Munich, then the
    /// move: the semester does not start the stay (before: when the library started less than the semester's length
    /// before it, and the ten months were one trip of 610 photos).
    @Test(arguments: [59, 120, 152, 153, 200, 400])
    func aSemesterSoonAfterTheFirstPhotos(before: Int) throws {
        var lib = LibraryBuilder()
        lib.daily(from: day("2023-03-01", plus: -before), to: "2023-02-28", at: Self.munich, perDay: 2, hour: 19)
        lib.daily(from: "2023-03-01", to: "2023-07-31", at: Self.berlin, perDay: 2, hour: 19)
        let back = lib.daily(from: "2023-08-01", to: "2024-05-31", at: Self.munich, perDay: 2, hour: 19)
        lib.daily(from: "2024-06-01", to: "2024-12-31", at: Self.berlin, perDay: 2, hour: 19)
        let since = try #require(start(lib.assets, Self.berlin))
        #expect(since == Fixture.date("2024-06-01"))
        #expect(Set(trips(lib.assets, Self.berlin, from: since).joined()).isDisjoint(with: back))
    }

    /// The first photos are the semester: like a year away from home and back (G4 `temporary-364`, January 2022), the
    /// first day stays proposed. The analysis makes the ten months in Munich a trip with or without it.
    @Test func aSemesterAsTheFirstPhotosIsLikeAYearAway() throws {
        var lib = LibraryBuilder()
        lib.daily(from: "2023-03-01", to: "2023-07-31", at: Self.berlin, perDay: 2, hour: 19)
        lib.daily(from: "2023-08-01", to: "2024-05-31", at: Self.munich, perDay: 2, hour: 19)
        lib.daily(from: "2024-06-01", to: "2024-12-31", at: Self.berlin, perDay: 2, hour: 19)
        let since = try #require(start(lib.assets, Self.berlin))
        #expect(since == Fixture.date("2023-03-01"))
        #expect(trips(lib.assets, Self.berlin, from: since) == trips(lib.assets, Self.berlin))
    }

    // MARK: M2: holidays, Christmas at home in a year abroad, the first year after a move

    /// Ten months in Rome with two to three weeks at home over Christmas between: one time away, the first move stays
    /// (before: the stay started after the year abroad).
    @Test(arguments: [0, 14, 18, 21])
    func christmasAtHomeInAYearAbroad(visit: Int) {
        var lib = LibraryBuilder()
        lib.daily(from: "2018-01-01", to: "2022-08-31", at: Self.munich, perDay: 2, hour: 19)
        lib.daily(from: "2022-09-01", to: "2022-12-19", at: Self.rome, perDay: 2, hour: 19)
        if visit > 0 { lib.daily(from: "2022-12-20", to: day("2022-12-20", plus: visit - 1), at: Self.munich, perDay: 2, hour: 19) }
        lib.daily(from: day("2022-12-20", plus: visit), to: "2023-06-30", at: Self.rome, perDay: 2, hour: 19)
        lib.daily(from: "2023-07-01", to: "2024-12-31", at: Self.munich, perDay: 2, hour: 19)
        #expect(start(lib.assets, Self.munich) == Fixture.date("2018-01-01"))
    }

    /// Two holidays of two to four weeks in one summer, in Paris and Rome or twice in Rome, with ten days to a month at
    /// home between: the first move stays (before: the stay started after the second holiday).
    @Test(arguments: [(21, 10), (21, 15), (21, 19), (21, 20), (21, 30), (16, 14), (28, 20)], [false, true])
    func twoHolidaysWithAFewWeeksAtHomeBetween(holiday: (Int, Int), samePlace: Bool) {
        let (length, home) = holiday
        var lib = LibraryBuilder()
        let a = "2023-07-01", aEnd = day(a, plus: length - 1), b = day(a, plus: length + home), bEnd = day(b, plus: length - 1)
        lib.daily(from: "2018-01-01", to: "2024-12-31", at: Self.munich, perDay: 2, hour: 19, skipping: [(a, aEnd), (b, bEnd)])
        lib.daily(from: a, to: aEnd, at: samePlace ? Self.rome : Self.paris, perDay: 8, hour: 10)
        lib.daily(from: b, to: bEnd, at: Self.rome, perDay: 8, hour: 10)
        #expect(start(lib.assets, Self.munich) == Fixture.date("2018-01-01"))
    }

    /// The move to Berlin on 1 July 2024 from years in Munich, a holiday of two or three weeks in Rome in the first
    /// year: the stay starts at the move (before: after the holiday).
    @Test(arguments: [(21, 60), (21, 240), (21, 340), (21, 380), (14, 240), (16, 240)])
    func aHolidayInTheFirstYearAfterTheMove(holiday: Int, after: Int) {
        var lib = LibraryBuilder()
        lib.daily(from: "2019-01-01", to: "2024-06-30", at: Self.munich, perDay: 2, hour: 19)
        let a = day("2024-07-01", plus: after), b = day(a, plus: holiday - 1)
        lib.daily(from: "2024-07-01", to: "2026-06-30", at: Self.berlin, perDay: 2, hour: 19, skipping: [(a, b)])
        lib.daily(from: a, to: b, at: Self.rome, perDay: 6, hour: 10)
        #expect(start(lib.assets, Self.berlin) == Fixture.date("2024-07-01"))
    }

    /// The H5 worlds with holidays of two or three weeks (home every two, three or four weeks): the stay starts on the
    /// first day at home (before: in 17 of 36 after a holiday, in one of them losing the 504 holiday photos).
    @Test(arguments: [14, 21, 30], [15, 16, 21])
    func rareHomePhotosAndLongerHolidays(every: Int, length: Int) {
        for starts in [[10, 70], [10, 100, 190, 280], [40, 80], [150, 200, 250]] {
            let world = H5World(name: "fable-p5b", starts: starts, length: length, every: every)
            #expect(start(world.library().assets, Self.munich) == Fixture.date("2024-01-01"), "holidays from \(starts)")
        }
    }

    /// Trips of 15 days every four weeks, each to another city in turn, for three years: none ends the stay.
    @Test func aTripEveryFourWeeksForYears() {
        var lib = LibraryBuilder()
        let first = Fixture.date("2021-01-01")
        for d in 0..<(3 * 365) {
            let away = d % 29 < 15
            let place = away ? [Self.paris, Self.rome, Self.hamburg][(d / 29) % 3] : Self.munich
            for p in 0..<2 { _ = lib.photo(at: first.addingTimeInterval(Double(d * 86_400 + 9 * 3_600 + p * 600)), place) }
        }
        #expect(start(lib.assets, Self.munich) == Fixture.date("2021-01-16"))
    }

    /// Three weeks of holiday soon after the move: the month of the move stays (with fewer than three weeks in Berlin
    /// before it, the date moves to the day after the holiday, still in July, the trips unchanged).
    @Test(arguments: [(1, 21), (9, 14), (9, 15), (9, 21), (20, 21)])
    func aHolidaySoonAfterTheMoveKeepsTheMonth(home: Int, holiday: Int) throws {
        var lib = LibraryBuilder()
        lib.daily(from: "2022-01-01", to: "2024-06-30", at: Self.munich, perDay: 2, hour: 19)
        lib.daily(from: "2024-07-01", to: day("2024-07-01", plus: home - 1), at: Self.berlin, perDay: 2, hour: 19)
        lib.daily(from: day("2024-07-01", plus: home), to: day("2024-07-01", plus: home + holiday - 1), at: Self.rome, perDay: 6, hour: 10)
        lib.daily(from: day("2024-07-01", plus: home + holiday), to: "2024-12-31", at: Self.berlin, perDay: 2, hour: 19)
        let since = try #require(start(lib.assets, Self.berlin))
        let month = Fixture.calendar.dateComponents([.year, .month], from: since)
        #expect(month.year == 2024 && month.month == 7)
        #expect(trips(lib.assets, Self.berlin, from: since) == trips(lib.assets, Self.berlin, from: Fixture.date("2024-07-01")))
        if home >= 20 { #expect(since == Fixture.date("2024-07-01")) }
    }

    // MARK: P21: a visit, then months in the old town photographed on a few days

    /// Munich every week, three days in Berlin in March, then until the move in July Munich and outings from there on a
    /// few days (`AfterTheVisit`): the stay starts with the first photo in Berlin from July on, and the days in Munich
    /// after the visit are no trip.
    @Test(arguments: AfterTheVisit.allCases)
    func aVisitThenMonthsInTheOldTownOnAFewDays(after: AfterTheVisit) throws {
        var lib = LibraryBuilder()
        lib.daily(from: "2022-01-01", to: "2024-03-08", at: Self.munich, perDay: 2, everyNthDay: 7, hour: 19)
        lib.daily(from: "2024-03-10", to: "2024-03-12", at: Self.berlin, perDay: 3, hour: 10)
        var old: [AssetID] = []
        for date in after.oldTown { old.append(lib.photo(at: Fixture.date("\(date) 12:00"), Self.munich)) }
        if after == .twoWeeksInTheOldTown { old += lib.daily(from: "2024-05-01", to: "2024-05-16", at: Self.munich, perDay: 2, hour: 19) }
        if after == .aHolidayAtTheLake { lib.daily(from: "2024-05-10", to: "2024-05-30", at: Fixture.Places.gardaLake, perDay: 6, hour: 10) }
        for (date, place) in after.outings { _ = lib.photo(at: Fixture.date("\(date) 12:00"), place) }
        lib.daily(from: "2024-07-03", to: "2024-12-31", at: Self.berlin, perDay: 2, everyNthDay: 9, hour: 19)
        let since = try #require(start(lib.assets, Self.berlin))
        #expect(since == Fixture.date("2024-07-03"))
        #expect(Set(trips(lib.assets, Self.berlin, from: since).joined()).isDisjoint(with: old))
    }

    /// Two months in Munich (every third day, an outing to Garmisch on the first and the last day), three days in Berlin
    /// in March, three weeks in Munich in April, the move on 1 May: as many months in Garmisch as in Munich, but Munich on
    /// more days, so the user was back in Munich after the visit, and the stay starts at the move.
    @Test func theTownOnMoreDaysOfAsManyMonthsIsWhereTheUserWas() {
        var lib = LibraryBuilder()
        lib.daily(from: "2024-01-01", to: "2024-02-28", at: Self.munich, perDay: 2, everyNthDay: 3, hour: 19, skipping: [("2024-01-01", "2024-01-01")])
        for date in ["2024-01-01", "2024-02-29"] { _ = lib.photo(at: Fixture.date("\(date) 12:00"), LifePatterns.Places.garmisch) }
        lib.daily(from: "2024-03-10", to: "2024-03-12", at: Self.berlin, perDay: 3, hour: 10)
        lib.daily(from: "2024-04-01", to: "2024-04-21", at: Self.munich, perDay: 2, hour: 19)
        lib.daily(from: "2024-05-01", to: "2024-12-31", at: Self.berlin, perDay: 2, hour: 19)
        #expect(start(lib.assets, Self.berlin) == Fixture.date("2024-05-01"))
    }

    // MARK: The bound of a year, wherever the user was

    /// 350 days in Rome and three weeks of travel right after: more than a year elsewhere, so the stay starts at the
    /// return (the analysis makes the year in Rome a time away of its own; the trips are the same with the date).
    @Test func aYearAbroadAndThreeWeeksOfTravelAreMoreThanAYear() throws {
        var lib = LibraryBuilder()
        lib.daily(from: "2018-01-01", to: "2022-08-31", at: Self.munich, perDay: 2, hour: 19)
        lib.daily(from: "2022-09-01", to: day("2022-09-01", plus: 349), at: Self.rome, perDay: 2, hour: 19)
        let back = day("2022-09-01", plus: 350)
        for n in 0..<21 {
            let place = [Self.paris, LifePatterns.Places.lisbon, LifePatterns.Places.barcelona][n / 7 % 3]
            for p in 0..<4 { _ = lib.photo(at: Fixture.date(back).addingTimeInterval(Double(n * 86_400 + 10 * 3_600 + p * 900)), place) }
        }
        lib.daily(from: day(back, plus: 21), to: "2024-12-31", at: Self.munich, perDay: 2, hour: 19)
        let since = try #require(start(lib.assets, Self.munich))
        #expect(since == Fixture.date(day(back, plus: 21)))
        #expect(trips(lib.assets, Self.munich, from: since) == trips(lib.assets, Self.munich))
    }
}

/// What follows a visit of three days to the new town before the move (Fable round 1, probe P21).
enum AfterTheVisit: String, CaseIterable, Sendable {
    /// Two weeks in the old town photographed every day in May, else a few days: back where the user came from
    /// (`HomeStayHistory.isVisit`).
    case twoWeeksInTheOldTown
    /// Three weeks of holiday at Lake Garda in May, the old town on two days: more than 90 days without a photo in the
    /// new town after a stay of three days there.
    case aHolidayAtTheLake
    /// The old town on one day, outings from there on three: weeks away that include the old town
    /// (`HomeStayHistory.weeksAway`).
    case fewDays

    var oldTown: [String] {
        switch self {
        case .twoWeeksInTheOldTown: ["2024-04-05", "2024-04-25", "2024-05-21", "2024-05-31"]
        case .aHolidayAtTheLake: ["2024-04-05", "2024-06-12"]
        case .fewDays: ["2024-04-20"]
        }
    }

    var outings: [(String, GeoCoordinate)] {
        switch self {
        case .twoWeeksInTheOldTown: [("2024-04-20", LifePatterns.Places.zurich), ("2024-06-08", Fixture.Places.gardaLake)]
        case .aHolidayAtTheLake: [("2024-06-22", LifePatterns.Places.garmisch)]
        case .fewDays: [("2024-04-02", LifePatterns.Places.zurich), ("2024-05-15", Fixture.Places.gardaLake), ("2024-06-10", LifePatterns.Places.garmisch)]
        }
    }
}
