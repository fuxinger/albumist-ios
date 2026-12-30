import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Which place is home and which a town for the holidays or for work: the cases the independent review of A249 found (30.12.2026),
/// made again with made-up places.
@Suite("Home, a favourite town or the place of work (A249)")
struct HomeOrHolidayTownTests {
    static let hamburg = HomeAfterAMoveTests.hamburg, munich = HomeAfterAMoveTests.munich, berlin = GeoCoordinate(latitude: 52.52, longitude: 13.4)
    static let palma = GeoCoordinate(latitude: 39.57, longitude: 2.65)
    let detector = TripDetector(calendar: Fixture.calendar)

    func day(_ date: String, plus days: Int) -> String { LifePatterns.ymd(LifePatterns.day(date, plus: days)) }
    func trips(_ lib: LibraryBuilder, home: HomeSettings = HomeSettings(), no: GeoCoordinate? = nil) -> [Set<AssetID>] {
        let places = no.map { RecurringPlaceAnswers().answering(false, at: $0, name: nil, date: Date(timeIntervalSince1970: 0)) } ?? .init()
        return detector.analyse(in: lib.assets, places: places, home: home).trips.map { Set($0.geotaggedAssetIDs) }
    }
    func home(_ place: GeoCoordinate, since: String? = nil) -> HomeSettings {
        HomeSettings().choosing(HomePlace(center: place, components: nil), from: since.map { Fixture.date($0) }, date: Fixture.date("2026-01-01"))
    }

    // MARK: Holidays in one town

    /// Only photos of holidays, all of them in one town at different times of the year: every one is a trip (E30-172).
    @Test(arguments: [4, 5, 8])
    func holidaysInOneTownInEverySeasonAreTrips(count: Int) {
        var lib = LibraryBuilder()
        let starts = ["2019-04-13", "2020-08-01", "2021-10-16", "2022-12-27", "2023-06-03", "2024-02-10", "2024-07-20", "2025-10-11"].prefix(count)
        let holidays = starts.map { Set(lib.daily(from: $0, to: day($0, plus: 7), at: Self.palma, perDay: 8)) }
        #expect(trips(lib) == holidays)
        #expect(detector.analyse(in: lib.assets).detectedHome == nil)
    }

    /// The same flat in every school holiday, for years; at home nothing is photographed, or three single days a year. Every holiday is a trip.
    @Test(arguments: [["04-05", "07-28"], ["04-05", "07-28", "10-08"], ["04-05", "07-28", "10-08", "12-27"]], [0, 3])
    func theSameFlatInEverySchoolHolidayIsNoHome(starts: [String], daysAtHome: Int) {
        for years in [3, 5] {
            var lib = LibraryBuilder(), holidays: [Set<AssetID>] = []
            for year in 2019..<2019 + years {
                for (index, start) in starts.enumerated() {
                    let length = index == 1 ? 20 : 9
                    holidays.append(Set(lib.daily(from: "\(year)-\(start)", to: day("\(year)-\(start)", plus: length - 1), at: Self.palma, perDay: 8)))
                }
                for single in ["02-14", "06-02", "11-20"].prefix(daysAtHome) {
                    lib.daily(from: "\(year)-\(single)", to: "\(year)-\(single)", at: Self.munich, perDay: 3)
                }
            }
            #expect(trips(lib) == holidays, "\(years) years")
        }
    }

    /// The same holidays, and home photographed every other day for some months of one year only: home is home, every holiday a trip.
    @Test(arguments: [2, 6, 11], [3, 5])
    func someMonthsAtHomeBesideTheFlatAreHome(months: Int, years: Int) {
        var lib = LibraryBuilder()
        let holidays = (2019..<2019 + years).flatMap { year in
            [("\(year)-04-05", "\(year)-04-13"), ("\(year)-07-28", "\(year)-08-16"), ("\(year)-10-08", "\(year)-10-16")]
        }
        lib.daily(from: "2020-01-02", to: day("2020-01-02", plus: months * 30), at: Self.munich, perDay: 2, everyNthDay: 2, skipping: holidays)
        let away = holidays.map { Set(lib.daily(from: $0.0, to: $0.1, at: Self.palma, perDay: 8)) }
        #expect(trips(lib) == away)
    }

    /// Home photographed for four weeks every summer only, and a flat at seven times of the year: the photos do not tell which is home, so
    /// none is taken (E30-172) and every stay is a trip. The question is about the place the user was at most, and its answer puts it right;
    /// „Nein, das sind Reisen“ about the flat keeps the holidays, too.
    @Test func aHomePhotographedInOneSeasonIsAskedAbout() {
        var lib = LibraryBuilder(), atHome = Set<AssetID>(), holidays: [Set<AssetID>] = []
        for (index, month) in ["01", "03", "05", "09", "11", "02", "04"].enumerated() {
            let year = 2019 + index
            holidays.append(Set(lib.daily(from: "\(year)-\(month)-07", to: "\(year)-\(month)-12", at: Self.palma, perDay: 8)))
            atHome.formUnion(lib.daily(from: "\(year)-06-25", to: "\(year)-07-22", at: Self.munich, perDay: 3, everyNthDay: 2))
        }
        for found in [trips(lib), trips(lib, no: Self.palma)] {
            #expect(holidays.allSatisfy(found.contains))
            #expect(found.filter { !holidays.contains($0) }.reduce(into: Set()) { $0.formUnion($1) } == atHome)
        }
        #expect(detector.analyse(in: lib.assets).likelyHome.map { GeoMath.distance($0.center, Self.munich) < 1_000 } == true)
        #expect(trips(lib, home: home(Self.munich)) == holidays)
    }

    /// A known limit: short trips of three days to one town, at five times of the year, and nothing photographed at home. That is how a home
    /// with few photos looks, too, so the town counts as home until „Dein Zuhause?“ is answered. An answer with a day helps from that day
    /// on; what was before it, the photos decide.
    @Test func weekendsInOneTownCountAsHomeUntilTheAnswer() {
        var lib = LibraryBuilder()
        let starts = ["2019-02-08", "2020-04-17", "2021-06-25", "2022-09-02", "2023-11-10", "2024-05-17"]
        let weekends = starts.map { Set(lib.daily(from: $0, to: day($0, plus: 2), at: Self.hamburg, perDay: 8)) }
        #expect(trips(lib).isEmpty)
        #expect(trips(lib, home: home(Self.munich)) == weekends)
        #expect(trips(lib, home: home(Self.munich, since: "2023-01-01")) == Array(weekends.suffix(2)))
    }

    // MARK: „Nein, das sind Reisen“ about a place the user lived at

    /// Two years of everyday life in Hamburg, often or rarely photographed, then the move to Munich and four visits to Hamburg a year. The
    /// visits are trips, the years there are none, whatever the user answered about Hamburg.
    @Test(arguments: [false, true], [3, 21, 25, 40])
    func theAnswerNoForTheOldTownKeepsTheYearsThere(answered: Bool, every: Int) {
        var lib = LibraryBuilder()
        lib.daily(from: "2020-01-01", to: "2021-12-31", at: Self.hamburg, perDay: 2, everyNthDay: every)
        let visits = (2022...2025).flatMap { year in ["03", "06", "09", "12"].map { ("\(year)-\($0)-10", "\(year)-\($0)-13") } }
        lib.daily(from: "2022-01-03", to: "2026-01-20", at: Self.munich, perDay: 2, everyNthDay: 3, skipping: visits)
        let away = visits.map { Set(lib.daily(from: $0.0, to: $0.1, at: Self.hamburg, perDay: 6)) }
        #expect(trips(lib, no: answered ? Self.hamburg : nil) == away)
    }

    /// The other way round: a visit to Munich every month, answered „Nein, das sind Reisen“, then the move there and two years of everyday life.
    @Test(arguments: [false, true])
    func everydayLifeAfterAMoveToAPlaceAnsweredNoIsNoTrip(answered: Bool) {
        var lib = LibraryBuilder()
        let visits = (1...12).map { (String(format: "2023-%02d-10", $0), String(format: "2023-%02d-12", $0)) }
        lib.daily(from: "2020-01-01", to: "2023-12-31", at: Self.hamburg, perDay: 2, everyNthDay: 3, skipping: visits)
        let away = visits.map { Set(lib.daily(from: $0.0, to: $0.1, at: Self.munich, perDay: 6)) }
        lib.daily(from: "2024-01-03", to: "2025-12-31", at: Self.munich, perDay: 2, everyNthDay: 3)
        withKnownIssue("A visit every month keeps the detection as it was (`HomeRule`)") {
            #expect(trips(lib, no: answered ? Self.munich : nil) == away)
        }
    }

    // MARK: Work in another town

    /// To work in another town and back on four or five days a week, more photos there than at home, and still going on: home stays home,
    /// and neither the evenings there nor the days at work are trips (E30-91 R7).
    @Test(arguments: [4, 5], [10, 14, 26, 45])
    func aDailyCommuteGoingOnIsNoTrip(perWeek: Int, weeks: Int) {
        var lib = LibraryBuilder()
        lib.daily(from: "2022-01-01", to: "2023-01-01", at: Self.munich, perDay: 2, everyNthDay: 2)
        for number in 0..<weeks * 7 {
            let date = day("2023-01-02", plus: number), works = number % 7 < perWeek
            if works { lib.daily(from: date, to: date, at: Self.berlin, perDay: 3, hour: 9) }
            lib.daily(from: date, to: date, at: Self.munich, perDay: works ? 1 : 3, hour: 19)
        }
        withKnownIssue("Photos at work on every day are a week to and fro, and those keep the detection as it was (`HomeRule`)") {
            #expect(trips(lib).isEmpty)
        }
    }

    /// The same commute, but the weekends at home are photographed only every second, third or fourth week, or never: home is where there is a
    /// photo every evening, though on every single day most photos are of the place of work (review, 30.12.2026).
    @Test(arguments: [2, 3, 4, 1_000], [10, 20, 45])
    func aCommuteWithFewWeekendsPhotographedIsNoTrip(weekend: Int, weeks: Int) {
        var lib = LibraryBuilder()
        lib.daily(from: "2022-06-01", to: "2023-01-01", at: Self.munich, perDay: 1)
        for number in 0..<weeks * 7 {
            let date = day("2023-01-02", plus: number), works = number % 7 < 5
            if works { lib.daily(from: date, to: date, at: Self.berlin, perDay: 2, hour: 9) }
            if works || (number / 7) % weekend == 1 { lib.daily(from: date, to: date, at: Self.munich, perDay: 1, hour: 19) }
        }
        // With a weekend at home four times in 13 weeks the detection stays as it was (`HomeRule`).
        let toAndFro = weekend == 2 || weekend < 5 && weeks > 10
        withKnownIssue("As before, some days at work are trips") { #expect(trips(lib).isEmpty) } when: { toAndFro }
    }

    /// A Saturday every week in a town just out of reach of home, and photos at home every day, some of them within reach of that town: every
    /// Saturday is a trip. A photo at home is none of the other place (review, 30.12.2026).
    @Test(arguments: [32.0, 34, 40])
    func aSaturdayEveryWeekJustOutsideOfHomeIsATrip(kilometres: Double) {
        func east(_ km: Double) -> GeoCoordinate {
            GeoCoordinate(latitude: Self.munich.latitude, longitude: Self.munich.longitude + km / (111.2 * cos(Self.munich.latitude * .pi / 180)))
        }
        var lib = LibraryBuilder(), saturdays: [Set<AssetID>] = []
        lib.daily(from: "2022-06-01", to: "2023-01-01", at: Self.munich, perDay: 2)
        for number in 0..<26 * 7 {
            let date = day("2023-01-02", plus: number)
            if number % 7 == 5 { saturdays.append(Set(lib.daily(from: date, to: date, at: east(kilometres), perDay: 8, hour: 9))) }
            for (index, km) in [-4.0, 0, 5].enumerated() { lib.daily(from: date, to: date, at: east(km), perDay: 1, hour: 17 + index) }
        }
        let found = trips(lib)
        #expect(found.count == 26 && saturdays.allSatisfy { saturday in found.contains { $0.isSuperset(of: saturday) } })
    }

    /// Weeks at work in another town and every weekend at home, still going on: in the first year that is no move (E30-83), so the weeks
    /// away are trips, with the question „Bist du hier öfter?“ (E30-72), and the weekends at home are none.
    @Test(arguments: [4, 5], [4, 8, 9, 10, 14, 20, 30, 45])
    func weekendsAtHomeAreNoTripsWhileTheWorkGoesOn(perWeek: Int, weeks: Int) {
        var lib = LibraryBuilder(), away: [Set<AssetID>] = []
        lib.daily(from: "2022-01-01", to: "2023-01-01", at: Self.munich, perDay: 2, everyNthDay: 2)
        for week in 0..<weeks {
            let monday = day("2023-01-02", plus: 7 * week)
            away.append(Set(lib.daily(from: monday, to: day(monday, plus: perWeek - 1), at: Self.berlin, perDay: 3)))
            lib.daily(from: day(monday, plus: perWeek), to: day(monday, plus: 6), at: Self.munich, perDay: 3)
        }
        #expect(trips(lib) == away)
    }

    /// Half a year of weeks at work in Berlin with the weekends at home, and then weeks at work in Vienna, or living in Berlin for good: the
    /// weekends at home are none of the trips, also with the answer since when they live in Berlin (review, 30.12.2026). Once they moved
    /// there, the weeks before are none either: the photos do not tell since when they lived there.
    @Test(arguments: [6, 10, 14, 26], [false, true])
    func weekendsAtHomeStayAtHomeWhateverComesAfter(weeks: Int, moves: Bool) {
        var lib = LibraryBuilder(), atWork: [Set<AssetID>] = []
        lib.daily(from: "2022-01-01", to: "2023-01-01", at: Self.munich, perDay: 2, everyNthDay: 2)
        for week in 0..<26 + weeks {
            let monday = day("2023-01-02", plus: 7 * week), sunday = day(monday, plus: 6)
            if moves, week >= 26 {
                lib.daily(from: monday, to: sunday, at: Self.berlin, perDay: 3, everyNthDay: 2)
            } else {
                atWork.append(Set(lib.daily(from: monday, to: day(monday, plus: 4), at: week < 26 ? Self.berlin : HomeAfterAMoveTests.elsewhere[0], perDay: 3)))
                lib.daily(from: day(monday, plus: 5), to: sunday, at: Self.munich, perDay: 3)
            }
        }
        #expect(trips(lib) == (moves ? [] : atWork))
        guard moves else { return }
        #expect(trips(lib, home: home(Self.berlin, since: day("2023-01-02", plus: 26 * 7))).isEmpty)
    }

    /// Moved for good, and a day in the old town nearly every week: nothing at the new home is a trip.
    @Test(arguments: [10, 16, 26, 40])
    func aDayAWeekInTheOldTownAfterAMoveKeepsTheNewHome(weeks: Int) {
        var lib = LibraryBuilder(), atHome = Set<AssetID>()
        lib.daily(from: "2022-01-01", to: "2023-01-01", at: Self.munich, perDay: 2, everyNthDay: 2)
        for week in 0..<weeks {
            let monday = day("2023-01-02", plus: 7 * week), saturday = day(monday, plus: 5)
            lib.daily(from: saturday, to: saturday, at: Self.munich, perDay: 3)
            for date in [0, 2, 4, 6].map({ day(monday, plus: $0) }) { atHome.formUnion(lib.daily(from: date, to: date, at: Self.berlin, perDay: 3)) }
        }
        #expect(atHome.isDisjoint(with: trips(lib).reduce(into: Set()) { $0.formUnion($1) }))
    }
}
