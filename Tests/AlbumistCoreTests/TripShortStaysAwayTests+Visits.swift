import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Holidays at one place under three weeks apart, with days at home between (Z255, Z231).
///
/// Photo days at one place under three weeks apart are one stay there (`HabitualArea.stayGap`), so a
/// Christmas visit home does not end a semester abroad. Two or more holidays in one town were joined
/// that way to a stay of three weeks or more: with the days at home between it was no stay away (more
/// than one photo day in five at home), and it was too long for a short stay away (Z193). Where the
/// holidays then made up a quarter of the photo days around them, the town was habitual and none of
/// them was a trip, without a question. Now each holiday in such a stay is a stay away of its own,
/// however long the user was back between them, where the town was habitual during one of them.
extension TripShortStaysAwayTests {
    /// The photos of `assets`, all `hours` later (the same library on another clock).
    func later(_ assets: [AssetSnapshot], hours: Int) -> [AssetSnapshot] {
        assets.map { asset in
            var moved = asset
            moved.creationDate = asset.creationDate?.addingTimeInterval(TimeInterval(hours) * 3_600)
            return moved
        }
    }

    /// Four trips to Sydney within three months (4, 9, 6 and 4 days), at home in Vienna one photo every
    /// four days (random library seed 261320, Z255). The first two and the last two were joined to stays
    /// of four weeks; Sydney was habitual from September to November and none of the four was a trip.
    /// Now every one is a trip with all its photos, whatever hour the day starts at, Albumist asks about
    /// Sydney from the fourth arrival on, and the answer „Ja, hier bin ich öfter“ makes them no trips.
    @Test(arguments: [0, 1, 2, 10])
    func fourTripsToOneFarPlaceInThreeMonthsAreFourTrips(hoursLater: Int) throws {
        var lib = LibraryBuilder()
        let holidays = [("2025-09-10", "2025-09-13", 7), ("2025-10-02", "2025-10-10", 18), ("2025-11-02", "2025-11-07", 17),
                        ("2025-11-26", "2025-11-29", 13)]
        lib.daily(from: "2024-06-01", to: "2026-03-31", at: Places.vienna, perDay: 1, everyNthDay: 4, hour: 18,
                  skipping: holidays.map { ($0.0, $0.1) })
        let stays = holidays.map { lib.daily(from: $0.0, to: $0.1, at: Places.sydney, perDay: $0.2, hour: 9) }
        let assets = later(lib.assets, hours: hoursLater)
        let analysis = detector.analyse(in: assets)
        #expect(name(try #require(analysis.detectedHome).center) == "Wien")
        #expect(tripsByTown(analysis) == ["Sydney": 4], "\(analysis.trips.map { ($0.start, $0.geotaggedAssetIDs.count) })")
        for stay in stays {
            #expect(analysis.trips.contains { Set($0.geotaggedAssetIDs) == Set(stay) }, "a trip with the \(stay.count) photos")
        }
        #expect(asked(analysis) == ["Sydney": 4])
        #expect(detector.detect(in: assets, places: oftenHere(Places.sydney)).isEmpty)
    }

    /// Two holidays in Sydney 17 days apart (8 and 5 days), with five days in Rome and days at home in
    /// Munich between, two earlier holidays in Sydney that spring, at home one photo day in three
    /// (random library seed 188395, Z231). Joined, the two were a stay of 30 photo days with 5 at home:
    /// one too many for a stay away on the clock of the home (+1 and +2 hours), and on that clock
    /// Sydney was habitual and both holidays vanished. Now all four are trips on every clock.
    @Test(arguments: [0, 1, 2])
    func twoHolidaysInOneTownUnderThreeWeeksApartAreTwoTrips(hoursLater: Int) throws {
        var lib = LibraryBuilder()
        let sydney = [("2024-02-13", "2024-02-17", 14), ("2024-03-12", "2024-03-19", 6), ("2024-05-11", "2024-05-18", 25),
                      ("2024-06-05", "2024-06-09", 10)]
        let elsewhere = [("2024-01-13", "2024-01-17", Places.athens), ("2024-01-20", "2024-01-23", Places.lisbon),
                         ("2024-02-04", "2024-02-09", Places.prague), ("2024-05-21", "2024-05-25", Places.rome),
                         ("2024-06-12", "2024-06-16", Places.barcelona)]
        let away = sydney.map { ($0.0, $0.1) } + elsewhere.map { ($0.0, $0.1) }
        lib.daily(from: "2023-06-01", to: "2026-03-31", at: Places.munich, perDay: 3, everyNthDay: 3, hour: 18, skipping: away)
        let stays = sydney.map { lib.daily(from: $0.0, to: $0.1, at: Places.sydney, perDay: $0.2, hour: 9) }
        for trip in elsewhere { lib.daily(from: trip.0, to: trip.1, at: trip.2, perDay: 12, hour: 9) }
        let analysis = detector.analyse(in: later(lib.assets, hours: hoursLater))
        #expect(name(try #require(analysis.detectedHome).center) == "München")
        #expect(tripsByTown(analysis)["Sydney"] == 4, "\(tripsByTown(analysis))")
        for stay in stays {
            #expect(analysis.trips.contains { Set($0.geotaggedAssetIDs) == Set(stay) }, "a trip with the \(stay.count) photos")
        }
    }
}

/// How long the user was back between the visits no longer decides (second check of Z255, Fable F1,
/// F2, F3, F5).
extension TripShortStaysAwayTests {
    /// Four holidays of six days in Sydney with six, eight or ten days at home in Vienna between, at
    /// home one photo every three days. With eight days the user was back as long as there: while
    /// only visits the user was back from longer than there counted, Sydney was then habitual and
    /// none of the four was a trip, without a question, while with six or ten days all four were;
    /// eleven hours later on the clock it could be the other way round. Now all four are trips with
    /// all their photos on both clocks, and Albumist asks about Sydney.
    @Test(arguments: [6, 8, 10], [0, 11])
    func fourHolidaysCloseTogetherAreFourTripsHoweverLongTheUserIsBack(daysAtHome: Int, hoursLater: Int) {
        var lib = LibraryBuilder()
        var holidays: [(String, String)] = []
        var start = LifePatterns.day("2025-06-03")
        for _ in 0..<4 {
            let first = LifePatterns.ymd(start), last = LifePatterns.ymd(LifePatterns.day(first, plus: 5))
            holidays.append((first, last))
            start = LifePatterns.day(last, plus: daysAtHome + 1)
        }
        lib.daily(from: "2024-01-01", to: "2026-12-31", at: Places.vienna, perDay: 1, everyNthDay: 3, hour: 18, skipping: holidays)
        let stays = holidays.map { lib.daily(from: $0.0, to: $0.1, at: Places.sydney, perDay: 12, hour: 9) }
        let analysis = detector.analyse(in: later(lib.assets, hours: hoursLater))
        #expect(tripsByTown(analysis) == ["Sydney": 4], "\(analysis.trips.map { ($0.start, $0.geotaggedAssetIDs.count) })")
        for stay in stays {
            #expect(analysis.trips.contains { Set($0.geotaggedAssetIDs) == Set(stay) }, "a trip with the \(stay.count) photos")
        }
        #expect(asked(analysis) == ["Sydney": 4])
    }

    /// Five months mostly in Hamburg: stays of two and a half weeks there, with three days at home
    /// in Munich between, by someone who otherwise photographs at home only every eight weeks. Every
    /// stay is a visit within one long stay in Hamburg the user came back from, but Hamburg is where
    /// the user is more in the year around them (`HabitualArea.Presence`, as for short stays, Z218):
    /// no trip and no question, Hamburg is everyday life then. The answer „Nein, das sind Reisen“ for
    /// Hamburg makes all eight trips (Z219). Before, no test noticed when either rule was missing.
    @Test func monthsMostlyAtAnotherPlaceAreTripsOnlyWhenTheUserSaysSo() {
        var lib = LibraryBuilder()
        let cycle = 22, cycles = 8, first = "2025-03-03"
        let last = LifePatterns.ymd(LifePatterns.day(first, plus: cycle * cycles - 1))
        lib.daily(from: "2019-01-01", to: "2026-12-31", at: Places.munich, perDay: 2, everyNthDay: 56, hour: 18, skipping: [(first, last)])
        var stays: [[AssetID]] = []
        for index in 0..<cycles {
            var stay: [AssetID] = []
            for offset in stride(from: 0, through: 16, by: 2) {
                let day = LifePatterns.ymd(LifePatterns.day(first, plus: index * cycle + offset))
                stay += lib.daily(from: day, to: day, at: Places.hamburg, perDay: 4, hour: 12)
            }
            stays.append(stay)
            let home = LifePatterns.ymd(LifePatterns.day(first, plus: index * cycle + 18))
            let back = LifePatterns.ymd(LifePatterns.day(first, plus: index * cycle + 20))
            lib.daily(from: home, to: back, at: Places.munich, perDay: 2, hour: 19)
        }
        let unanswered = detector.analyse(in: lib.assets)
        #expect(tripsByTown(unanswered).isEmpty, "\(tripsByTown(unanswered))")
        #expect(asked(unanswered).isEmpty)
        let no = RecurringPlaceAnswers().answering(false, at: Places.hamburg, name: nil, date: Fixture.date("2026-12-31"))
        let answered = detector.analyse(in: lib.assets, places: no)
        #expect(tripsByTown(answered) == ["Hamburg": cycles], "\(tripsByTown(answered))")
        for stay in stays {
            #expect(answered.trips.contains { Set($0.geotaggedAssetIDs) == Set(stay) }, "a trip with the \(stay.count) photos")
        }
    }

    /// Half a year of work in Hamburg, there Monday or Tuesday to Thursday, at home in Munich at the
    /// weekends, at home a photo every day before and after. The photos cannot tell this from holidays
    /// close together: every week is a trip, Albumist asks about Hamburg, and „Ja, hier bin ich öfter“
    /// makes them no trips. While only visits the user was back from longer than there counted, one
    /// photo day a week more or less decided between none and 26, without a question either way.
    @Test(arguments: [[0, 1, 2, 3], [1, 2, 3]])
    func aWeeklyCommuteOfHalfAYearIsAskedAbout(workDays: [Int]) {
        var lib = LibraryBuilder()
        let first = "2025-03-03", weeks = 26
        let last = LifePatterns.ymd(LifePatterns.day(first, plus: weeks * 7 - 1))
        lib.daily(from: "2024-01-01", to: "2026-12-31", at: Places.munich, perDay: 1, hour: 18, skipping: [(first, last)])
        var stays: [[AssetID]] = []
        for week in 0..<weeks {
            var stay: [AssetID] = []
            for offset in workDays {
                let day = LifePatterns.ymd(LifePatterns.day(first, plus: week * 7 + offset))
                stay += lib.daily(from: day, to: day, at: Places.hamburg, perDay: 3, hour: 12)
            }
            stays.append(stay)
            for offset in [5, 6] {
                let day = LifePatterns.ymd(LifePatterns.day(first, plus: week * 7 + offset))
                lib.daily(from: day, to: day, at: Places.munich, perDay: 2, hour: 15)
            }
        }
        let analysis = detector.analyse(in: lib.assets)
        #expect(tripsByTown(analysis) == ["Hamburg": weeks], "\(tripsByTown(analysis))")
        for stay in stays {
            #expect(analysis.trips.contains { Set($0.geotaggedAssetIDs) == Set(stay) }, "a trip with the \(stay.count) photos")
        }
        #expect(asked(analysis) == ["Hamburg": weeks])
        #expect(detector.detect(in: lib.assets, places: oftenHere(Places.hamburg)).isEmpty)
    }

    /// A move from Munich to Hamburg, back in Munich three days in every twelve. While the newest photo
    /// is at the old home, the photos cannot tell the stretches at the new one from holidays close
    /// together: they are trips, Albumist asks about Hamburg, and „Ja, hier bin ich öfter“ makes them
    /// no trips (Fuchs 16.12.2026, E30-72: „Immer Reisen, mit Rückfrage“). With a photo at the new
    /// home after the last visit, Hamburg is home and none is a trip. Not yet what it should be:
    /// the trips come and go with the visits (Befund Z259; second check of Z255, Fable R2-1).
    @Test(arguments: [true, false])
    func afterAMoveTheNewHomeIsAskedAboutWhileTheNewestPhotoIsAtTheOldOne(endsAtTheOldHome: Bool) {
        var lib = LibraryBuilder()
        let move = "2025-03-02", cycles = 20
        let day = { (offset: Int) in LifePatterns.ymd(LifePatterns.day(move, plus: offset)) }
        lib.daily(from: "2023-01-01", to: "2025-03-01", at: Places.munich, perDay: 2, hour: 18)
        var stays: [[AssetID]] = []
        for cycle in 0..<cycles {
            let start = cycle * 12
            stays.append(lib.daily(from: day(start), to: day(start + 8), at: Places.hamburg, perDay: 3, hour: 12))
            lib.daily(from: day(start + 9), to: day(start + 11), at: Places.munich, perDay: 3, hour: 19)
        }
        if !endsAtTheOldHome { lib.daily(from: day(cycles * 12), to: day(cycles * 12 + 4), at: Places.hamburg, perDay: 3, hour: 12) }
        let analysis = detector.analyse(in: lib.assets)
        guard endsAtTheOldHome else {
            #expect(tripsByTown(analysis)["Hamburg"] == nil, "\(tripsByTown(analysis))")
            #expect(asked(analysis)["Hamburg"] == nil, "\(asked(analysis))")
            return
        }
        #expect(tripsByTown(analysis) == ["Hamburg": cycles], "\(tripsByTown(analysis))")
        for stay in stays {
            #expect(analysis.trips.contains { Set($0.geotaggedAssetIDs) == Set(stay) }, "a trip with the \(stay.count) photos")
        }
        #expect(asked(analysis) == ["Hamburg": cycles], "\(asked(analysis))")
        #expect(tripsByTown(detector.analyse(in: lib.assets, places: oftenHere(Places.hamburg)))["Hamburg"] == nil)
    }
}

extension TripShortStaysAwayTests {
    /// Someone who photographs at home only every two or three weeks and is with their family in
    /// Frankfurt three days every month (like the measured family „sparse“, Z218): photo days at
    /// home under three weeks apart are long stays at home with the visits to the family between.
    /// Their days at home are no visits away from the family where the user is at home more in the
    /// year around them (`HabitualArea.Presence`) or at home most over the whole library. Where the
    /// family wins, a stretch at home can be a trip to the home town, but never without the question
    /// about it. Pinned over 40 such libraries, the trips to the home town, all held by the question:
    /// 21 before Z255, 27 now; 31 without the rule about the place the user is at most, 28 without the
    /// comparison, 44 without both (16.12.2026).
    @Test func tripsToTheHomeTownOfARareHomePhotographerAreAllAskedAbout() {
        var trips = 0, questions = 0
        for seed in 1...40 {
            let analysis = detector.analyse(in: Self.rareHomePhotosAndMonthlyFamily(seed: seed))
            trips += tripsByTown(analysis)["München"] ?? 0
            questions += asked(analysis)["München"] ?? 0
        }
        let counted: [Int] = [trips, questions]
        #expect(counted == [27, 27], "trips to the home town, trips the questions about it hold")
    }

    /// Photo days at home in Munich with gaps of 1 to 27, 35 or 43 days (on average every 14, 18 or
    /// 22 days), one to three photos each, and three days with five photos in Frankfurt every 30 days,
    /// over almost three years.
    static func rareHomePhotosAndMonthlyFamily(seed: Int) -> [AssetSnapshot] {
        var random = SeededRandom(seed: UInt64(seed))
        let gap = [14, 18, 22][seed % 3], first = Fixture.date("2023-06-01")
        var lib = LibraryBuilder()
        let visits = stride(from: Int(random.next() % 30), to: 1_000, by: 30).map { $0...($0 + 2) }
        var day = Int(random.next() % UInt64(gap))
        while day < 1_030 {
            if !visits.contains(where: { $0.contains(day) }) {
                for photo in 0..<Int(1 + random.next() % 3) {
                    _ = lib.photo(at: first + Double(day * 86_400 + 18 * 3_600 + photo * 60), Places.munich)
                }
            }
            day += Int(1 + random.next() % UInt64(2 * gap - 1))
        }
        for visit in visits {
            for day in visit {
                for photo in 0..<5 { _ = lib.photo(at: first + Double(day * 86_400 + 10 * 3_600 + photo * 600), Places.frankfurt) }
            }
        }
        return lib.assets
    }
}
