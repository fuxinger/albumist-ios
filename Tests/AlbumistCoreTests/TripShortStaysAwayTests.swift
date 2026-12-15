import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Holidays at a place the user keeps going back to, and homes with few photos (Z193, Z207, Z218,
/// Z219). A short stay away counts as time away when the user was at a then habitual place right
/// before and after it and was there more in the year around it (more days around its photo days,
/// `HabitualArea.Presence`), however often the user comes back (Fuchs 15.12.2026, E30-53: „Nie
/// ausblenden, nachfragen“). From four arrivals within a year on, „Bist du hier öfter?“ asks
/// about the place; „Ja“ makes its stays no trips, „Nein, das sind Reisen“ keeps them trips.
@Suite("Short stays away (Z193, Z207)")
struct TripShortStaysAwayTests {
    let detector = TripDetector(calendar: Fixture.calendar)
    typealias Places = LifePatterns.Places

    /// The places Albumist asks „Bist du hier öfter?“ about, by name, with how many trips each.
    func asked(_ analysis: TripAnalysis) -> [String: Int] {
        let report = RecurringPlaceReport(analysis, trips: analysis.trips, answers: .init())
        return Dictionary(report.candidates.map { (name($0.center), $0.tripIDs.count) }, uniquingKeysWith: +)
    }

    /// The answer „Ja, hier bin ich öfter“ for the place at `center`.
    func oftenHere(_ center: GeoCoordinate) -> RecurringPlaceAnswers {
        RecurringPlaceAnswers().answering(true, at: center, name: nil, date: Fixture.date("2026-12-31"))
    }

    /// The trips, by the town they mostly were in.
    func tripsByTown(_ analysis: TripAnalysis) -> [String: Int] {
        Dictionary(analysis.trips.map { (name($0.centroid), 1) }, uniquingKeysWith: +)
    }

    func name(_ center: GeoCoordinate) -> String {
        guard let near = LifePatterns.table.min(by: { GeoMath.distance(center, $0.0) < GeoMath.distance(center, $1.0) }),
              GeoMath.distance(center, near.0) < 40_000 else { return "?" }
        return near.1.locality ?? "?"
    }

    /// Two holidays in one town a few months apart, by someone with photos at home only every
    /// few days (random library seed 1830): together they were a quarter of the photo days of
    /// those months, over three weeks apart, and the town was home for four months, so neither
    /// holiday was a trip. Each is a stay away the user came back from.
    @Test func twoHolidaysInOneTownAreTwoTripsForASparseHomePhotographer() {
        var lib = LibraryBuilder()
        let holidays = [("2025-03-08", "2025-03-16"), ("2025-06-28", "2025-07-06")]
        lib.daily(from: "2024-06-01", to: "2025-12-31", at: Fixture.Places.munichHome, perDay: 3, everyNthDay: 5, hour: 18, skipping: holidays)
        let stays = holidays.map { lib.daily(from: $0.0, to: $0.1, at: Places.paris, perDay: 20, hour: 9) }
        let trips = detector.detect(in: lib.assets)
        #expect(trips.map(\.kind) == [.vacation, .vacation])
        for (trip, stay) in zip(trips, stays) { #expect(Set(trip.geotaggedAssetIDs) == Set(stay)) }
    }

    /// However often the user comes back to the town of their holidays within a year, every
    /// holiday there is a trip (Fuchs 15.12.2026, E30-53: „Nie ausblenden, nachfragen“). Until
    /// Z207 the town stayed habitual from the fourth arrival on, as it might be a second home, and
    /// none of its holidays was found, without a question. Now „Bist du hier öfter?“ asks about the
    /// town from the fourth arrival on, and only the answer „Ja, hier bin ich öfter“ makes the
    /// stays there no trips. Red before Z207 from four holidays on.
    @Test(arguments: [3, 4, 5, 8])
    func everyHolidayInOneTownIsATripAndFromTheFourthAlbumistAsks(holidays count: Int) {
        var lib = LibraryBuilder()
        let holidays = Array([("2025-02-08", "2025-02-16"), ("2025-05-10", "2025-05-18"), ("2025-08-09", "2025-08-17"),
                              ("2025-11-08", "2025-11-16"), ("2025-01-11", "2025-01-19"), ("2025-04-12", "2025-04-20"),
                              ("2025-07-12", "2025-07-20"), ("2025-10-11", "2025-10-19")].prefix(count))
        lib.daily(from: "2024-06-01", to: "2026-06-30", at: Fixture.Places.munichHome, perDay: 3, everyNthDay: 5, hour: 18, skipping: holidays)
        for holiday in holidays { lib.daily(from: holiday.0, to: holiday.1, at: Places.paris, perDay: 20, hour: 9) }
        let analysis = detector.analyse(in: lib.assets)
        #expect(analysis.trips.filter { $0.kind == .vacation }.count == count, "\(analysis.trips.map(\.start))")
        #expect(tripsByTown(analysis) == ["Paris": count])
        #expect(asked(analysis) == (count >= 4 ? ["Paris": count] : [:]))
        #expect(detector.detect(in: lib.assets, places: oftenHere(Places.paris)).isEmpty)
    }

    /// Moved from Hamburg to Munich in July 2024; in Munich photos on two days every 24 days, one
    /// day in Hamburg every 91 days. Munich is home from autumn 2024 on, the days in Hamburg are trips.
    @Test func aNewHomeWithFewPhotosIsStillHomeAfterAMove() throws {
        var lib = LibraryBuilder()
        lib.daily(from: "2021-01-01", to: "2024-06-30", at: Places.hamburg, perDay: 2, hour: 19)
        lib.stays(every: 24, during: "2024-07-01"..."2026-06-30", days: 2, at: Places.munich, perDay: 6)
        lib.stays(every: 91, during: "2024-09-14"..."2026-06-30", days: 1, at: Places.hamburg, perDay: 8)
        let analysis = detector.analyse(in: lib.assets)
        let home = try #require(analysis.detectedHome)
        #expect(name(home.center) == "München")
        let later = analysis.trips.filter { $0.start > Fixture.date("2024-10-01") }
        #expect(later.count == 7)
        #expect(later.allSatisfy { name($0.centroid) == "Hamburg" }, "\(later.map { name($0.centroid) })")
    }

    /// Lived in Hamburg (photos on two days every 24 days) and visited Munich two days every 91
    /// days, then moved there: everyday life in Hamburg before the move is no trip.
    @Test func everydayLifeBeforeAMoveIsNoTrip() {
        var lib = LibraryBuilder()
        lib.stays(every: 24, during: "2022-01-01"..."2023-12-20", days: 2, at: Places.hamburg, perDay: 6)
        lib.stays(every: 91, during: "2022-02-12"..."2023-12-01", days: 2, at: Places.munich, perDay: 8)
        lib.daily(from: "2024-01-01", to: "2026-12-31", at: Places.munich, perDay: 2, hour: 19)
        let early = detector.analyse(in: lib.assets).trips.filter { $0.start < Fixture.date("2023-10-01") }
        #expect(early.filter { name($0.centroid) == "Hamburg" }.isEmpty, "\(early.count) trips to Hamburg while living there")
    }

    /// Never moved: at home in Munich photos on six days every 45 days, one day with photos in
    /// Hamburg every 30 days (more months with photos than home). Home is Munich, no day there is a trip.
    @Test func aHomeWithPhotosInFewerMonthsThanAPlaceVisitedMonthlyStaysHome() throws {
        var lib = LibraryBuilder()
        lib.stays(every: 45, during: "2023-01-10"..."2025-12-20", days: 6, at: Places.munich, perDay: 3)
        lib.stays(every: 30, during: "2023-01-28"..."2025-12-20", days: 1, at: Places.hamburg, perDay: 8)
        let analysis = detector.analyse(in: lib.assets)
        let home = try #require(analysis.detectedHome)
        #expect(name(home.center) == "München")
        #expect(!analysis.trips.contains { name($0.centroid) == "München" })
    }

    /// At home in Munich six photo days every 30 days, three days with photos in Hamburg every 30
    /// days in between. Until Z207 a place the user is at every month stayed habitual without a
    /// question (second check round 2, Z193). Now the days in Hamburg are trips, Albumist asks
    /// about Hamburg, and the answer „Ja, hier bin ich öfter“ makes them no trips; Munich stays
    /// home throughout (E30-53). The suggestions put such short trips into the album of the town
    /// (E30-50), which asks the same question.
    @Test func aPlaceVisitedEveryMonthIsAskedAboutAndTheAnswerEndsItsTrips() throws {
        var lib = LibraryBuilder()
        lib.stays(every: 30, during: "2023-01-05"..."2025-12-20", days: 6, at: Places.munich, perDay: 3)
        let visits = lib.stays(every: 30, during: "2023-01-20"..."2025-12-20", days: 3, at: Places.hamburg, perDay: 5)
        let analysis = detector.analyse(in: lib.assets)
        #expect(name(try #require(analysis.detectedHome).center) == "München")
        #expect(tripsByTown(analysis) == ["Hamburg": visits], "every one of the \(visits) visits is a trip")
        #expect(asked(analysis) == ["Hamburg": visits])
        let answered = detector.analyse(in: lib.assets, places: oftenHere(Places.hamburg))
        #expect(answered.trips.isEmpty, "\(answered.trips.map { name($0.centroid) })")
        #expect(name(try #require(answered.detectedHome).center) == "München")
    }

    /// At home in Munich two photo days every 30 days, three days in Hamburg in between (more
    /// photo days than Munich). The photos cannot tell which of the two is home: until Z207 both
    /// stayed habitual and every photo was at home. Now Hamburg, with more photo days, is home, the
    /// days in Munich are trips, and Albumist asks about Munich; the answer „Ja, hier bin ich öfter“
    /// makes them no trips (E30-53). Saying in „Dein Zuhause“ that Munich is home turns it round:
    /// then the days in Hamburg are the trips Albumist asks about.
    @Test func aHomeWithFewerPhotoDaysThanAPlaceVisitedMonthlyIsAskedAbout() throws {
        var lib = LibraryBuilder()
        let stretches = lib.stays(every: 30, during: "2023-01-05"..."2025-12-20", days: 2, at: Places.munich, perDay: 3)
        let visits = lib.stays(every: 30, during: "2023-01-20"..."2025-12-20", days: 3, at: Places.hamburg, perDay: 8)
        let analysis = detector.analyse(in: lib.assets)
        #expect(name(try #require(analysis.detectedHome).center) == "Hamburg")
        #expect(tripsByTown(analysis) == ["München": stretches], "every one of the \(stretches) stretches in Munich is a trip")
        #expect(asked(analysis) == ["München": stretches])
        #expect(detector.detect(in: lib.assets, places: oftenHere(Places.munich)).isEmpty)
        let munich = HomeSettings(mode: .confirmed, confirmed: HomePlace(center: Places.munich, components: nil))
        let chosen = detector.analyse(in: lib.assets, home: munich)
        #expect(tripsByTown(chosen) == ["Hamburg": visits], "every one of the \(visits) visits is a trip")
        #expect(asked(chosen) == ["Hamburg": visits])
    }

    /// Four weeks at a site in Hamburg (two photo days a week), then a week at home in Munich (seven
    /// photo days), for three years. Hamburg has more photo days, so it is home and the weeks in
    /// Munich are trips; Albumist asks about Munich, and the answer „Ja, hier bin ich öfter“ makes
    /// them no trips. Until Z207 Munich stayed habitual and nothing was asked (E30-53, the price
    /// of never hiding holidays: docs/KNOWN_LIMITATIONS.md).
    @Test func weeksAtHomeBetweenWeeksAtWorkAreAskedAbout() throws {
        var lib = LibraryBuilder()
        var weeksAtHome = 0
        var start = LifePatterns.day("2023-01-02")
        while start <= LifePatterns.day("2025-12-01") {
            let first = LifePatterns.ymd(start)
            for week in 0..<4 {
                for offset in [1, 3] {
                    let day = LifePatterns.ymd(LifePatterns.day(first, plus: week * 7 + offset))
                    lib.daily(from: day, to: day, at: Places.hamburg, perDay: 3, hour: 18)
                }
            }
            let home = LifePatterns.ymd(LifePatterns.day(first, plus: 28))
            lib.daily(from: home, to: LifePatterns.ymd(LifePatterns.day(home, plus: 6)), at: Places.munich, perDay: 6, hour: 11)
            weeksAtHome += 1
            start = LifePatterns.day(first, plus: 35)
        }
        let analysis = detector.analyse(in: lib.assets)
        #expect(name(try #require(analysis.detectedHome).center) == "Hamburg")
        #expect(tripsByTown(analysis) == ["München": weeksAtHome], "every one of the \(weeksAtHome) weeks at home is a trip")
        #expect(asked(analysis) == ["München": weeksAtHome])
        #expect(detector.detect(in: lib.assets, places: oftenHere(Places.munich)).isEmpty)
    }
}

// MARK: - Which place is the user's, and the answer „Nein“ (Z218, Z219)

/// Fable's second check of Z207 (M1, M2): with photo days deciding which of two places is the
/// user's, a holiday place with more photo days than home stayed habitual, and „Nein, das sind
/// Reisen“ never reached the detection. Since Z218 the days around the photo days decide, since
/// Z219 the answer „Nein“ keeps the stays at its place trips. Red before: the first three (home
/// every 14th day). The others guard the edges: home every 5th day, „Nein“ for the home town, and
/// what still fails (Z223).
extension TripShortStaysAwayTests {
    /// `perYear` holidays of `length` days in Paris in 2024 and in 2025 (15 photos a day), and
    /// `homePerDay` photos at home in Munich on every `homeEvery`th day from 2023 on, to the end of
    /// June 2026.
    func holidayLibrary(homeEvery: Int, homePerDay: Int = 3, perYear: Int, length: Int = 8) -> [AssetSnapshot] {
        let holidays = ["2024-01-08", "2025-01-08"].flatMap { year in
            (0..<perYear).map { index -> (String, String) in
                let first = LifePatterns.ymd(LifePatterns.day(year, plus: index * (360 / perYear)))
                return (first, LifePatterns.ymd(LifePatterns.day(first, plus: length - 1)))
            }
        }
        var lib = LibraryBuilder()
        lib.daily(from: "2023-01-01", to: "2026-06-30", at: Places.munich, perDay: homePerDay, everyNthDay: homeEvery, hour: 18, skipping: holidays)
        for holiday in holidays { lib.daily(from: holiday.0, to: holiday.1, at: Places.paris, perDay: 15, hour: 9) }
        return lib.assets
    }

    /// Photos at home every 14th day and four holidays of eight days a year in Paris: Paris has more
    /// photo days than home (64 to 52 in a year and a half), but home has more days around them, so
    /// all eight holidays are trips and Albumist asks. With photo days deciding, four of them were no
    /// trips and nothing was asked (Z218). Every 5th day at home, as before: all eight.
    @Test(arguments: [14, 5])
    func holidaysAtAPlaceWithMorePhotoDaysThanHomeAreTrips(homeEvery: Int) {
        let analysis = detector.analyse(in: holidayLibrary(homeEvery: homeEvery, perYear: 4))
        #expect(tripsByTown(analysis) == ["Paris": 8])
        #expect(asked(analysis) == ["Paris": 8])
    }

    /// Eight photos at home every 14th day, eight holidays a year in Paris. With photo days deciding,
    /// Paris was the user's, none of the 16 holidays was a trip, and the stretches at home between
    /// them were 34 „trips“ to Munich (Z218, M2). Now all 16 holidays are trips, Albumist asks about
    /// Paris, and nothing in Munich is a trip; the answer „Ja“ for Munich or choosing it in „Dein
    /// Zuhause“ changes nothing.
    @Test func homeWithFewPhotoDaysStaysHomeBetweenManyHolidays() {
        let assets = holidayLibrary(homeEvery: 14, homePerDay: 8, perYear: 8)
        let analysis = detector.analyse(in: assets)
        #expect(tripsByTown(analysis) == ["Paris": 16])
        #expect(asked(analysis) == ["Paris": 16])
        #expect(tripsByTown(detector.analyse(in: assets, places: oftenHere(Places.munich))) == ["Paris": 16])
        let munich = HomeSettings(mode: .confirmed, confirmed: HomePlace(center: Places.munich, components: nil))
        #expect(tripsByTown(detector.analyse(in: assets, home: munich)) == ["Paris": 16])
    }

    /// Two photo days in Munich every 30 days, three in Hamburg in between: Hamburg is the user's,
    /// the stretches in Munich are trips, and Albumist asks about Munich (as in
    /// `aHomeWithFewerPhotoDaysThanAPlaceVisitedMonthlyIsAskedAbout`). Saying „Nein, das sind Reisen“
    /// for Hamburg, or taking back a „Ja“ for it in „Dein Zuhause“, makes the 36 visits there trips
    /// too, whatever the comparison says; until Z219 the answer changed nothing. The stretches in
    /// Munich stay trips, and the question about Munich stays; its answer „Ja“ leaves the visits to
    /// Hamburg as the only trips. An answer only ever keeps trips, it never hides one.
    @Test func theAnswerNoKeepsThePlacesStaysTrips() throws {
        var lib = LibraryBuilder()
        let stretches = lib.stays(every: 30, during: "2023-01-05"..."2025-12-20", days: 2, at: Places.munich, perDay: 3)
        let visits = lib.stays(every: 30, during: "2023-01-20"..."2025-12-20", days: 3, at: Places.hamburg, perDay: 8)
        let date = Fixture.date("2026-12-31")
        let no = RecurringPlaceAnswers().answering(false, at: Places.hamburg, name: nil, date: date)
        let answered = detector.analyse(in: lib.assets, places: no)
        #expect(tripsByTown(answered) == ["Hamburg": visits, "München": stretches])
        let report = RecurringPlaceReport(answered, trips: answered.trips, answers: no)
        #expect(report.candidates.map { name($0.center) } == ["München"], "Hamburg is not asked again")
        let oftenAway = RecurringPlaceAnswers().answering(true, at: Places.hamburg, name: nil, date: date)
        let takenBack = oftenAway.withdrawing(try #require(oftenAway.places.first).id, date: date)
        #expect(tripsByTown(detector.analyse(in: lib.assets, places: takenBack)) == ["Hamburg": visits, "München": stretches])
        let both = no.answering(true, at: Places.munich, name: nil, date: date)
        #expect(tripsByTown(detector.analyse(in: lib.assets, places: both)) == ["Hamburg": visits])
    }

    /// „Nein“ for the town the user lives in (by mistake, or a place there taken back in „Dein
    /// Zuhause“) changes nothing: home is photographed every third day, so it has no short stays,
    /// and the eight holidays in Paris stay the trips.
    @Test func theAnswerNoForTheHomeTownChangesNothing() {
        let assets = holidayLibrary(homeEvery: 3, perYear: 4)
        let no = RecurringPlaceAnswers().answering(false, at: Places.munich, name: nil, date: Fixture.date("2026-12-31"))
        let answered = detector.analyse(in: assets, places: no)
        #expect(tripsByTown(answered) == ["Paris": 8])
        #expect(answered.trips == detector.analyse(in: assets).trips)
    }

    /// Where it still does not hold (Z223): photos at home only every 21st day and eight
    /// holidays a year in Paris. Around the holidays home has too few photo days to be habitual at
    /// all, so Paris is where the user lives then: no holiday is a trip and nothing is asked.
    /// Choosing Munich in „Dein Zuhause“ makes all 16 trips.
    @Test func manyHolidaysAndAHomePhotographedEveryThreeWeeksAreStillHidden() {
        let assets = holidayLibrary(homeEvery: 21, perYear: 8)
        let analysis = detector.analyse(in: assets)
        #expect(analysis.trips.isEmpty)
        #expect(asked(analysis).isEmpty)
        withKnownIssue("Z223: home is not habitual around frequent holidays, the holidays are hidden without a question") {
            #expect(tripsByTown(analysis) == ["Paris": 16])
        }
        let munich = HomeSettings(mode: .confirmed, confirmed: HomePlace(center: Places.munich, components: nil))
        let chosen = detector.analyse(in: assets, home: munich)
        #expect(tripsByTown(chosen) == ["Paris": 16])
        #expect(asked(chosen) == ["Paris": 16])
    }
}

private extension LibraryBuilder {
    /// Stays of `days` days at `place`, one every `cycle` days from the first day of `period` on,
    /// beginning no later than its last day. Returns how many.
    @discardableResult
    mutating func stays(every cycle: Int, during period: ClosedRange<String>, days: Int, at place: GeoCoordinate, perDay: Int) -> Int {
        var count = 0
        var start = LifePatterns.day(period.lowerBound)
        while start <= LifePatterns.day(period.upperBound) {
            let first = LifePatterns.ymd(start), last = LifePatterns.ymd(LifePatterns.day(first, plus: days - 1))
            daily(from: first, to: last, at: place, perDay: perDay, hour: 10)
            count += 1
            start = LifePatterns.day(first, plus: cycle)
        }
        return count
    }
}
