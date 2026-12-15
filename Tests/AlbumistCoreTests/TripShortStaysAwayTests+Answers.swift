import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

// MARK: - Which place is the user's, and the answer „Nein“ (Z218, Z219)

/// Which place is the user's, and the answer „Nein, das sind Reisen“ (Z218, Z219, Z223, Z224).
///
/// Fable's second check of Z207 (M1, M2): with photo days deciding which of two places is the
/// user's, a holiday place with more photo days than home stayed habitual, and „Nein, das sind
/// Reisen“ never reached the detection. Since Z218 the days around the photo days decide
/// (`HabitualArea.Presence`, pinned in `HabitualPresenceTests`); since Z219 the answer „Nein“ keeps
/// the stays at its place trips, but never at the place the user is at most over the whole
/// library. Fable's second check of Z218/Z219 (M1 to M3) added the edges: the home town, the
/// place the user is at most, the newest holidays where home is rarely habitual (Z223) and a move
/// to the place answered „Nein“ (Z224).
extension TripShortStaysAwayTests {
    /// `perYear` holidays of `length` days in Paris in 2024 and in 2025 (15 photos a day), and
    /// `homePerDay` photos at home in Munich on every `homeEvery`th day from 2023 on, to the end of
    /// June 2026. With `upTo`, only the first `upTo` holidays, and home until 12 days after the last.
    func holidayLibrary(homeEvery: Int, homePerDay: Int = 3, perYear: Int, length: Int = 8, upTo: Int? = nil) -> [AssetSnapshot] {
        let all = ["2024-01-08", "2025-01-08"].flatMap { year in
            (0..<perYear).map { index -> (String, String) in
                let first = LifePatterns.ymd(LifePatterns.day(year, plus: index * (360 / perYear)))
                return (first, LifePatterns.ymd(LifePatterns.day(first, plus: length - 1)))
            }
        }
        let holidays = Array(all.prefix(upTo ?? all.count))
        var end = "2026-06-30"
        if upTo != nil, let last = holidays.last { end = LifePatterns.ymd(LifePatterns.day(last.1, plus: 12)) }
        var lib = LibraryBuilder()
        lib.daily(from: "2023-01-01", to: end, at: Places.munich, perDay: homePerDay, everyNthDay: homeEvery, hour: 18, skipping: holidays)
        for holiday in holidays { lib.daily(from: holiday.0, to: holiday.1, at: Places.paris, perDay: 15, hour: 9) }
        return lib.assets
    }

    /// A library with stays in Munich and in Hamburg, and how many of each.
    struct TwoPlaces {
        var assets: [AssetSnapshot]
        var munich: Int
        var hamburg: Int
    }

    /// Photos in Munich every second day in 2023 (three a day), then from 2024 on a stay of
    /// `munichDays` days in Munich (three photos a day) and one of three days in Hamburg (eight a
    /// day), each every 30 days, to the end of 2025.
    func alternating(munichDays: Int) -> TwoPlaces {
        var lib = LibraryBuilder()
        lib.daily(from: "2023-01-01", to: "2023-12-31", at: Places.munich, perDay: 3, everyNthDay: 2, hour: 18)
        let munich = lib.stays(every: 30, during: "2024-01-05"..."2025-12-20", days: munichDays, at: Places.munich, perDay: 3)
        let hamburg = lib.stays(every: 30, during: "2024-01-20"..."2025-12-20", days: 3, at: Places.hamburg, perDay: 8)
        return TwoPlaces(assets: lib.assets, munich: munich, hamburg: hamburg)
    }

    /// The point `km` kilometres north of `place`.
    func north(of place: GeoCoordinate, km: Double) -> GeoCoordinate {
        GeoCoordinate(latitude: place.latitude + km * 1_000 / GeoMath.metersPerDegreeLatitude, longitude: place.longitude)
    }

    /// „Dein Zuhause“: Munich, from `date` on (for the whole library without one).
    func munichAsHome(from date: Date? = nil) -> HomeSettings {
        HomeSettings(mode: .confirmed, confirmed: HomePlace(center: Places.munich, components: nil), confirmedFrom: date)
    }

    /// Photos at home every 14th day and four holidays of eight days a year in Paris: Paris has more
    /// photo days than home (64 to 52 in a year and a half), but home has more days around them, so
    /// all eight holidays are trips and Albumist asks. With photo days deciding, four of them were no
    /// trips and nothing was asked (Z218). Every 5th day at home, more photo days than Paris: all
    /// eight, as before.
    @Test(arguments: [14, 5])
    func holidaysAreTripsWhetherHomeHasMoreOrFewerPhotoDays(homeEvery: Int) {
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
        #expect(tripsByTown(detector.analyse(in: assets, home: munichAsHome())) == ["Paris": 16])
    }

    /// Munich every second day for a year, then stays of three days every 30 days in Munich and in
    /// Hamburg, with more photos in Hamburg. While the year in Munich is near, Munich is the user's
    /// and the 12 visits to Hamburg in 2024 are trips; in 2025 the two places are alike, and the
    /// other 12 are not. Albumist asks about Hamburg. „Nein, das sind Reisen“, or taking back a „Ja“
    /// for Hamburg in „Dein Zuhause“, makes all 24 trips: Munich stays the user's, and the question
    /// does not come back. Until Z219 the answer changed nothing. An answer only ever keeps trips,
    /// it never hides one.
    @Test func theAnswerNoKeepsThePlacesStaysTrips() throws {
        let library = alternating(munichDays: 3)
        #expect(library.hamburg == 24)
        let unanswered = detector.analyse(in: library.assets)
        #expect(tripsByTown(unanswered) == ["Hamburg": 12])
        #expect(unanswered.trips.allSatisfy { $0.start < Fixture.date("2025-01-01") }, "the visits in 2024")
        #expect(asked(unanswered) == ["Hamburg": 12])
        let date = Fixture.date("2026-12-31")
        let no = RecurringPlaceAnswers().answering(false, at: Places.hamburg, name: nil, date: date)
        let answered = detector.analyse(in: library.assets, places: no)
        #expect(tripsByTown(answered) == ["Hamburg": 24])
        #expect(name(try #require(answered.detectedHome).center) == "München")
        #expect(RecurringPlaceReport(answered, trips: answered.trips, answers: no).candidates.isEmpty, "Hamburg is not asked again")
        let oftenAway = RecurringPlaceAnswers().answering(true, at: Places.hamburg, name: nil, date: date)
        let takenBack = oftenAway.withdrawing(try #require(oftenAway.places.first).id, date: date)
        #expect(tripsByTown(detector.analyse(in: library.assets, places: takenBack)) == ["Hamburg": 24])
    }

    /// The same with two days in Munich (Fable K2): without an answer, 10 visits to Hamburg and 12
    /// stays in Munich are trips. After „Nein“ for Hamburg all 24 visits are trips, and the 12 stays
    /// in Munich still are, where Hamburg is ahead: for a while nearly everything is a trip
    /// (BEFUNDE Z226). Albumist then asks about Munich; its answer „Ja“ leaves the 24 visits to
    /// Hamburg as the only trips.
    @Test func theAnswerNoLeavesTheOtherPlaceToItsOwnQuestion() {
        let library = alternating(munichDays: 2)
        #expect(tripsByTown(detector.analyse(in: library.assets)) == ["Hamburg": 10, "München": 12])
        let date = Fixture.date("2026-12-31")
        let no = RecurringPlaceAnswers().answering(false, at: Places.hamburg, name: nil, date: date)
        let answered = detector.analyse(in: library.assets, places: no)
        #expect(tripsByTown(answered) == ["Hamburg": 24, "München": 12])
        #expect(RecurringPlaceReport(answered, trips: answered.trips, answers: no).candidates.map { name($0.center) } == ["München"])
        let both = no.answering(true, at: Places.munich, name: nil, date: date)
        #expect(tripsByTown(detector.analyse(in: library.assets, places: both)) == ["Hamburg": 24])
    }

    /// „Nein“ for the town the user lives in, by mistake or for a place there taken back in „Dein
    /// Zuhause“ (a place of work 8 km from home), changes nothing (Fable M2): Munich is the place the
    /// user is at most, so the stretches at home between the holidays never turn into trips, also
    /// with few photo days at home (every 14th day, 16 holidays). Before, the second library got
    /// trips to Munich from either answer.
    @Test(arguments: [(3, 3, 4), (14, 8, 8)])
    func theAnswerNoForTheHomeTownChangesNothing(homeEvery: Int, homePerDay: Int, perYear: Int) throws {
        let assets = holidayLibrary(homeEvery: homeEvery, homePerDay: homePerDay, perYear: perYear)
        let unanswered = detector.analyse(in: assets)
        #expect(tripsByTown(unanswered) == ["Paris": 2 * perYear])
        let date = Fixture.date("2026-12-31")
        let no = RecurringPlaceAnswers().answering(false, at: Places.munich, name: nil, date: date)
        #expect(detector.analyse(in: assets, places: no).trips == unanswered.trips)
        let work = RecurringPlaceAnswers().addingPersonalPlace(at: north(of: Places.munich, km: 8), name: "Arbeit", kind: .work, label: nil, date: date)
        let takenBack = work.withdrawing(try #require(work.places.first).id, date: date)
        #expect(detector.analyse(in: assets, places: takenBack).trips == unanswered.trips)
    }

    /// Two photo days in Munich every 30 days, three in Hamburg in between: Hamburg is the place the
    /// user is at most, the stretches in Munich are trips, and Albumist asks about Munich. „Nein,
    /// das sind Reisen“ for Hamburg (given when the library looked different, or a „Ja“ taken back)
    /// changes nothing: the stays at the place the user is at most never become trips by an answer
    /// (Fable M2). Munich chosen in „Dein Zuhause“ makes the visits to Hamburg the trips.
    @Test func theAnswerNoForThePlaceTheUserIsMostAtChangesNothing() {
        var lib = LibraryBuilder()
        let stretches = lib.stays(every: 30, during: "2023-01-05"..."2025-12-20", days: 2, at: Places.munich, perDay: 3)
        let visits = lib.stays(every: 30, during: "2023-01-20"..."2025-12-20", days: 3, at: Places.hamburg, perDay: 8)
        let unanswered = detector.analyse(in: lib.assets)
        #expect(tripsByTown(unanswered) == ["München": stretches])
        let no = RecurringPlaceAnswers().answering(false, at: Places.hamburg, name: nil, date: Fixture.date("2026-12-31"))
        let answered = detector.analyse(in: lib.assets, places: no)
        #expect(answered.trips == unanswered.trips)
        #expect(RecurringPlaceReport(answered, trips: answered.trips, answers: no).candidates.map { name($0.center) } == ["München"])
        #expect(tripsByTown(detector.analyse(in: lib.assets, places: no, home: munichAsHome())) == ["Hamburg": visits])
    }

    /// Where „Nein“ does not hold yet (Fable M1, Z223): photos at home every 14th day and eight
    /// holidays a year in Paris. After five holidays Albumist asks about Paris, and the user says
    /// „Nein, das sind Reisen“. Of all 16 holidays, 12 are trips with or without the answer: around
    /// the newest ones home has too few photo days to be habitual, so Paris is where the user is
    /// then, and the answer cannot keep them trips. Munich chosen in „Dein Zuhause“ makes all 16.
    @Test func theAnswerNoDoesNotYetKeepTheNewestHolidaysWhereHomeIsRarelyHabitual() {
        let early = detector.analyse(in: holidayLibrary(homeEvery: 14, perYear: 8, upTo: 5))
        #expect(tripsByTown(early) == ["Paris": 5])
        #expect(asked(early) == ["Paris": 5])
        let assets = holidayLibrary(homeEvery: 14, perYear: 8, upTo: 16)
        let no = RecurringPlaceAnswers().answering(false, at: Places.paris, name: nil, date: Fixture.date("2024-12-31"))
        let answered = detector.analyse(in: assets, places: no)
        #expect(tripsByTown(answered) == ["Paris": 12])
        #expect(answered.trips.allSatisfy { $0.start < Fixture.date("2025-07-01") }, "the four newest are missing")
        #expect(answered.trips == detector.analyse(in: assets).trips)
        withKnownIssue("Z223: home is not habitual around the newest holidays, the answer „Nein“ cannot keep them trips") {
            #expect(tripsByTown(answered) == ["Paris": 16])
        }
        #expect(tripsByTown(detector.analyse(in: assets, places: no, home: munichAsHome())) == ["Paris": 16])
    }

    /// A move to the place answered „Nein“ (Fable M3, Z224, a question for Fuchs): photos in Hamburg
    /// every third day for three years, four holidays in Munich in 2022 (Albumist asks, the user
    /// says „Nein, das sind Reisen“), then the move to Munich, with three photo days there and two in
    /// Hamburg every 30 days. Hamburg is still the place the user is at most over the whole library,
    /// so the answer holds: every stay in Munich is a trip, 34, and Albumist asks about Hamburg.
    /// Without the answer, 15 are. „Ja“ for Munich leaves 18 visits to Hamburg as the trips; Munich
    /// in „Dein Zuhause“ from the move on leaves the four holidays and all 29 visits to Hamburg.
    @Test func aMoveToThePlaceAnsweredNoKeepsItsStaysTrips() throws {
        var lib = LibraryBuilder()
        let holidays = ["2022-03-05", "2022-06-04", "2022-09-03", "2022-12-03"].map { ($0, LifePatterns.ymd(LifePatterns.day($0, plus: 3))) }
        lib.daily(from: "2021-01-01", to: "2023-12-31", at: Places.hamburg, perDay: 2, everyNthDay: 3, hour: 19, skipping: holidays)
        for holiday in holidays { lib.daily(from: holiday.0, to: holiday.1, at: Places.munich, perDay: 10, hour: 9) }
        let before = detector.analyse(in: lib.assets)
        #expect(tripsByTown(before) == ["München": 4])
        #expect(asked(before) == ["München": 4])
        let inMunich = lib.stays(every: 30, during: "2024-01-05"..."2026-06-01", days: 3, at: Places.munich, perDay: 4)
        let visits = lib.stays(every: 30, during: "2024-01-20"..."2026-06-01", days: 2, at: Places.hamburg, perDay: 4)
        let unanswered = detector.analyse(in: lib.assets)
        #expect(tripsByTown(unanswered) == ["Hamburg": 18, "München": 15])
        #expect(name(try #require(unanswered.detectedHome).center) == "München")
        let no = RecurringPlaceAnswers().answering(false, at: Places.munich, name: nil, date: Fixture.date("2023-01-31"))
        let answered = detector.analyse(in: lib.assets, places: no)
        #expect(tripsByTown(answered) == ["Hamburg": 18, "München": 4 + inMunich])
        #expect(RecurringPlaceReport(answered, trips: answered.trips, answers: no).candidates.map { name($0.center) } == ["Hamburg"])
        let yes = no.answering(true, at: Places.munich, name: nil, date: Fixture.date("2026-06-30"))
        #expect(tripsByTown(detector.analyse(in: lib.assets, places: yes)) == ["Hamburg": 18])
        let moved = munichAsHome(from: Fixture.date("2024-01-01"))
        #expect(tripsByTown(detector.analyse(in: lib.assets, places: no, home: moved)) == ["Hamburg": visits, "München": 4])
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
        let chosen = detector.analyse(in: assets, home: munichAsHome())
        #expect(tripsByTown(chosen) == ["Paris": 16])
        #expect(asked(chosen) == ["Paris": 16])
    }
}

extension LibraryBuilder {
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
