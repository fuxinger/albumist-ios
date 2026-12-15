import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Holidays at a place the user keeps going back to, and homes with few photos (Z193, Z207).
/// A short stay away counts as time away when the user was at a then habitual place right before
/// and after it and that place has more photo days around it, however often the user comes back
/// (Fuchs 15.12.2026, E30-53: „Nie ausblenden, nachfragen“). From four arrivals within a year
/// on, „Bist du hier öfter?“ asks about the place; only the answer makes its stays no trips.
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

// MARK: - Known edges (Z218, Z219)

/// Where „immer Reisen, nachfragen“ does not hold yet (Fable, second check of Z207, M1 and M2): a
/// short stay away still needs a place with more photo days around it, so a holiday place with
/// more photo days than home stays habitual. Each test pins what happens today and holds what
/// E30-53 asks for as a known issue: when the edge moves, the test turns red.
extension TripShortStaysAwayTests {
    /// `perYear` holidays of `length` days in Paris in 2024 and in 2025 (15 photos a day), and
    /// `homePerDay` photos at home in Munich on every `homeEvery`th day from 2023 on, up to twelve
    /// days after the last of the first `upTo` holidays, or to the end of June 2026.
    func holidayLibrary(homeEvery: Int, homePerDay: Int = 3, perYear: Int, length: Int = 8, upTo: Int? = nil) -> [AssetSnapshot] {
        let holidays = ["2024-01-08", "2025-01-08"].flatMap { year in
            (0..<perYear).map { index -> (String, String) in
                let first = LifePatterns.ymd(LifePatterns.day(year, plus: index * (360 / perYear)))
                return (first, LifePatterns.ymd(LifePatterns.day(first, plus: length - 1)))
            }
        }.prefix(upTo ?? .max)
        let last = upTo == nil ? "2026-06-30" : LifePatterns.ymd(LifePatterns.day(holidays.last?.1 ?? "2026-06-30", plus: 12))
        var lib = LibraryBuilder()
        lib.daily(from: "2023-01-01", to: last, at: Places.munich, perDay: homePerDay, everyNthDay: homeEvery, hour: 18, skipping: Array(holidays))
        for holiday in holidays { lib.daily(from: holiday.0, to: holiday.1, at: Places.paris, perDay: 15, hour: 9) }
        return lib.assets
    }

    /// Photos at home every 14th day and four holidays of eight days a year in Paris: Paris has more
    /// photo days than home, so four of the eight holidays are no trips, and nothing is asked
    /// (Z218). With photos at home every 5th day all eight are trips and Albumist asks.
    @Test func holidaysAtAPlaceWithMorePhotoDaysThanHomeAreStillHidden() {
        let analysis = detector.analyse(in: holidayLibrary(homeEvery: 14, perYear: 4))
        #expect(tripsByTown(analysis) == ["Paris": 4])
        #expect(asked(analysis).isEmpty)
        withKnownIssue("Z218: Paris has more photo days than home, half the holidays are hidden without a question") {
            #expect(tripsByTown(analysis) == ["Paris": 8])
            #expect(asked(analysis) == ["Paris": 8])
        }
        let often = detector.analyse(in: holidayLibrary(homeEvery: 5, perYear: 4))
        #expect(tripsByTown(often) == ["Paris": 8])
        #expect(asked(often) == ["Paris": 8])
    }

    /// Six holidays a year in Paris, photos at home every 10th day. After five holidays all five
    /// are trips and Albumist asks; the user says „Nein, das sind Reisen“. That answer never reaches
    /// the detection: as holidays there go on, Paris gains more photo days than home, and of twelve
    /// holidays only two are trips (Z219), the same as without the answer (Z218).
    @Test func theAnswerNoDoesNotKeepLaterHolidaysTrips() {
        let early = detector.analyse(in: holidayLibrary(homeEvery: 10, perYear: 6, upTo: 5))
        #expect(tripsByTown(early) == ["Paris": 5])
        #expect(asked(early) == ["Paris": 5])
        let assets = holidayLibrary(homeEvery: 10, perYear: 6, upTo: 12)
        let no = RecurringPlaceAnswers().answering(false, at: Places.paris, name: nil, date: Fixture.date("2024-12-31"))
        let answered = detector.analyse(in: assets, places: no)
        #expect(tripsByTown(answered) == ["Paris": 2])
        #expect(tripsByTown(detector.analyse(in: assets)) == ["Paris": 2])
        withKnownIssue("Z219: after „Nein, das sind Reisen“ ten of twelve holidays in Paris are no trips") {
            #expect(tripsByTown(answered) == ["Paris": 12])
        }
    }

    /// Eight photos at home every 14th day, eight holidays a year in Paris: Paris is habitual, none
    /// of the 16 holidays is a trip, and the stretches at home between them are „trips“ to Munich,
    /// which Albumist asks about (Z218). The answer „Ja“ for Munich ends those, but brings no
    /// holiday back; choosing Munich in „Dein Zuhause“ does.
    @Test func homeWithFewPhotoDaysCanTurnIntoTheTrips() {
        let assets = holidayLibrary(homeEvery: 14, homePerDay: 8, perYear: 8)
        let analysis = detector.analyse(in: assets)
        #expect(tripsByTown(analysis) == ["München": 34])
        #expect(asked(analysis) == ["München": 34])
        #expect(detector.analyse(in: assets, places: oftenHere(Places.munich)).trips.isEmpty)
        let munich = HomeSettings(mode: .confirmed, confirmed: HomePlace(center: Places.munich, components: nil))
        let chosen = detector.analyse(in: assets, home: munich)
        #expect(tripsByTown(chosen) == ["Paris": 16])
        #expect(asked(chosen) == ["Paris": 16])
        withKnownIssue("Z218: Paris has more photo days than home, home turns into the trips") {
            #expect(tripsByTown(analysis) == ["Paris": 16])
        }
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
