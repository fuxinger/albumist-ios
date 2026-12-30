import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// What a correction of Z327 must not change: it left the towns of holidays out of the habitual places of other days (until the one
/// rule about home, A249). Two earlier ones went further, and the second checks of 22.12.2026 found trips missing
/// or cut in two and everyday life in trips in the libraries here: one counted the photo days anew without those holidays (S1 to
/// S3), one put the place with the most photo days in where such a town was the only habitual one (the move). Each was right
/// before Z327.
extension TripShortStaysAwayTests {
    /// Days at a place from the first to the last: on a holiday `photos` photos a day from `hour` on, at home one in the evening
    /// every `photos` days.
    struct Days {
        let town: GeoCoordinate, from: String, to: String, photos: Int, hour: Int
        init(_ town: GeoCoordinate, _ from: String, _ to: String, _ photos: Int, hour: Int = 9) {
            (self.town, self.from, self.to, self.photos, self.hour) = (town, from, to, photos, hour)
        }
    }

    /// A library of days at home and holidays, no photo at home on a holiday or on the days right before and after it.
    struct Life {
        let assets: [AssetSnapshot]
        /// The photos of each holiday.
        let trips: [Set<AssetID>]

        init(atHome: [Days], holidays: [Days]) { self.init(atHome: atHome, journeys: holidays.map { [$0] }) }

        /// `journeys`: holidays at one place after the other. `also`: photos at home on any day, one a day.
        init(atHome: [Days], journeys: [[Days]], also: [Days] = []) {
            var lib = LibraryBuilder()
            let away = journeys.map { (text(day($0[0].from, -1)), text(day($0[$0.count - 1].to, 1))) }
            for days in atHome {
                lib.daily(from: days.from, to: days.to, at: days.town, perDay: 1, everyNthDay: days.photos, hour: 18, skipping: away)
            }
            trips = journeys.map { stays in
                Set(stays.flatMap { lib.daily(from: $0.from, to: $0.to, at: $0.town, perDay: $0.photos, hour: $0.hour) })
            }
            for days in also { lib.daily(from: days.from, to: days.to, at: days.town, perDay: 1, hour: days.hour) }
            assets = lib.assets
        }
    }

    /// Moved from Berlin to Munich, a visit to the new town before and to the old one after it (S1): the visits are trips, and their days
    /// take nothing from the life at the same place. While they did, the visit in Munich in August 2023 and the one in Berlin in
    /// February 2024 were in no trip, without a question.
    @Test(arguments: [0, 5, 11, 17])
    func theVisitsAroundAMoveAreTripsBesideTheLifeThere(hoursLater: Int) {
        let weekly = Life(
            atHome: [Days(Places.berlin, "2023-01-01", "2023-08-20", 7), Days(Places.munich, "2023-08-21", "2025-08-26", 7)],
            holidays: [Days(Places.copenhagen, "2023-06-25", "2023-07-08", 6), Days(Places.munich, "2023-08-04", "2023-08-05", 7),
                       Days(Places.rome, "2023-10-17", "2023-10-30", 6), Days(Places.berlin, "2023-11-17", "2023-11-24", 6),
                       Days(Places.paris, "2023-12-16", "2023-12-29", 11)])
        let everyTenDays = Life(
            atHome: [Days(Places.berlin, "2023-01-01", "2024-01-18", 10), Days(Places.munich, "2024-01-19", "2024-09-28", 10)],
            holidays: [Days(Places.istanbul, "2023-10-28", "2023-11-03", 11), Days(Places.munich, "2023-11-28", "2023-11-29", 3),
                       Days(Places.lisbon, "2024-01-07", "2024-01-22", 5), Days(Places.berlin, "2024-02-21", "2024-02-27", 7),
                       Days(Places.athens, "2024-03-22", "2024-03-31", 4)])
        for life in [weekly, everyTenDays] {
            let analysis = detector.analyse(in: later(life.assets, hours: hoursLater))
            #expect(Set(analysis.trips.map { Set($0.geotaggedAssetIDs) }) == Set(life.trips))
        }
    }

    /// At home in Berlin photographed only in five blocks of nine days, half a year of four days a week in Hamburg (S2). The photos cannot
    /// tell the five blocks from holidays in one flat (`someMonthsAtHomeBesideTheFlatAreHome`, and holidays are trips, E30-172), so Hamburg
    /// counts as home until „Dein Zuhause?“ is answered. With the answer none of the photos at home is in a trip.
    @Test(arguments: [0, 5, 11, 17])
    func theDaysAtHomeBesideAWeeklyCommuteAreNoHolidaysOnceAnswered(hoursLater: Int) throws {
        var lib = LibraryBuilder()
        let blocks = [("2023-03-31", "2023-04-08", 1), ("2023-07-20", "2023-07-28", 2), ("2023-11-08", "2023-11-09", 1), ("2023-11-14", "2023-11-16", 1),
                      ("2024-02-27", "2024-03-06", 2), ("2024-06-17", "2024-06-25", 1)]
        let home = blocks.flatMap { lib.daily(from: $0.0, to: $0.1, at: Places.berlin, perDay: $0.2, hour: 18) }
        let lisbon = lib.daily(from: "2023-02-20", to: "2023-02-27", at: Places.lisbon, perDay: 19, hour: 9)
        for week in 0..<26 {
            let first = day("2023-08-18", week * 7), last = day("2023-08-21", week * 7)
            lib.daily(from: text(first), to: text(last), at: Places.hamburg, perDay: 2, hour: 9)
        }
        let assets = later(lib.assets, hours: hoursLater), berlin = HomePlace(center: Places.berlin, components: nil)
        let unanswered = detector.analyse(in: assets)
        #expect(name(try #require(unanswered.detectedHome).center) == "Hamburg")
        #expect(unanswered.trips.map { Set($0.geotaggedAssetIDs) }.contains(Set(lisbon)))
        let answered = detector.analyse(in: assets, home: HomeSettings().choosing(berlin, from: nil, date: Fixture.date("2024-07-01")))
        let trips = answered.trips.map { Set($0.geotaggedAssetIDs) }
        #expect(trips.contains(Set(lisbon)))
        #expect(trips.allSatisfy { $0.isDisjoint(with: home) })
    }

    /// Holidays in two towns in turn, at home in Berlin a photo every 26 or 54 days (S3): each is a trip. While the days in Paris did
    /// not count, no place was habitual in October 2023 and the most photo days were in Vienna: 224 photos there were in no trip.
    @Test(arguments: [0, 5, 11, 17])
    func holidaysInTwoTownsInTurnAreAllTrips(hoursLater: Int) {
        let viennaAndParis = Life(
            atHome: [Days(Places.berlin, "2023-01-01", "2025-06-23", 26)],
            holidays: [Days(Places.paris, "2023-07-13", "2023-07-19", 7), Days(Places.vienna, "2023-10-12", "2023-10-25", 16),
                       Days(Places.paris, "2024-01-08", "2024-01-14", 13), Days(Places.vienna, "2024-06-10", "2024-06-30", 6)])
        let istanbulAndRome = Life(
            atHome: [Days(Places.berlin, "2023-01-01", "2025-06-28", 54)],
            holidays: [Days(Places.istanbul, "2023-06-18", "2023-06-24", 8), Days(Places.rome, "2023-09-17", "2023-09-20", 6),
                       Days(Places.istanbul, "2023-12-04", "2023-12-17", 17), Days(Places.rome, "2024-04-15", "2024-04-17", 9),
                       Days(Places.rome, "2024-09-07", "2024-09-20", 5), Days(Places.rome, "2025-04-13", "2025-04-15", 9)])
        for life in [viennaAndParis, istanbulAndRome] {
            let analysis = detector.analyse(in: later(life.assets, hours: hoursLater))
            #expect(Set(analysis.trips.map { Set($0.geotaggedAssetIDs) }) == Set(life.trips))
        }
    }

    /// Moved from Berlin to Munich, at home there a photo every two, three or four weeks, two holidays in Vienna, and between them a
    /// journey that passes Berlin or goes there. Vienna is habitual on its days. While the place with the most photo days stood in
    /// for it, that was the old home in Berlin: "home in between", and the journey was two trips (second check, round 2).
    @Test(arguments: [0, 5, 11, 17])
    func aJourneyPastTheOldHomeStaysOneTrip(hoursLater: Int) {
        let copenhagenAndPrague = Life(
            atHome: [Days(Places.berlin, "2021-06-01", "2023-02-28", 7), Days(Places.munich, "2023-03-02", "2024-12-31", 14)],
            journeys: [[Days(Places.vienna, "2023-10-01", "2023-10-14", 8)], [Days(Places.athens, "2023-11-05", "2023-11-18", 8)],
                       [Days(Places.copenhagen, "2023-12-15", "2023-12-18", 10), Days(Places.prague, "2023-12-19", "2023-12-22", 10)],
                       [Days(Places.rome, "2024-01-10", "2024-01-27", 8)], [Days(Places.vienna, "2024-03-01", "2024-03-14", 8)]])
        let hamburgAndPrague = Life(
            atHome: [Days(Places.berlin, "2021-06-01", "2023-02-28", 7), Days(Places.munich, "2023-03-02", "2024-12-31", 21)],
            journeys: [[Days(Places.vienna, "2023-09-30", "2023-10-13", 8)],
                       [Days(Places.hamburg, "2023-12-15", "2023-12-18", 10), Days(Places.prague, "2023-12-19", "2023-12-22", 10)],
                       [Days(Places.rome, "2024-01-20", "2024-01-31", 8)], [Days(Places.vienna, "2024-03-01", "2024-03-14", 8)]])
        // On the day of travel photos in both towns: those in Berlin were in no trip.
        let milanAndBerlin = Life(
            atHome: [Days(Places.berlin, "2022-01-01", "2023-02-28", 7), Days(Places.munich, "2023-03-06", "2024-12-31", 30)],
            journeys: [[Days(Places.vienna, "2023-10-01", "2023-10-10", 8)],
                       [Days(Places.milan, "2023-12-16", "2023-12-18", 10), Days(Places.berlin, "2023-12-18", "2023-12-21", 4, hour: 18)],
                       [Days(Places.rome, "2024-01-20", "2024-01-31", 8)], [Days(Places.vienna, "2024-03-01", "2024-03-10", 8)]])
        for life in [copenhagenAndPrague, hamburgAndPrague, milanAndBerlin] {
            let analysis = detector.analyse(in: later(life.assets, hours: hoursLater))
            #expect(analysis.detectedHome.map { name($0.center) } == "München")
            #expect(Set(analysis.trips.map { Set($0.geotaggedAssetIDs) }) == Set(life.trips))
        }
    }

    /// Moved from Berlin to a place 19 km from Athens, where two holidays had been shortly before, at home there a photo every seven days
    /// (third check, S1): everyday life there is in no trip. While the town left its days too, the old home was the only habitual
    /// place in the first weeks, and nine days at the new home were one trip.
    @Test(arguments: [0, 5, 11, 17])
    func lifeNextToATownOfFormerHolidaysIsNoTrip(hoursLater: Int) {
        let newHome = GeoCoordinate(latitude: 38.1433, longitude: 23.5466)
        let nextToAthens = Life(
            atHome: [Days(Places.berlin, "2022-01-01", "2022-09-18", 2), Days(newHome, "2022-09-20", "2022-11-18", 7)],
            holidays: [Days(Places.athens, "2022-07-10", "2022-07-16", 4), Days(Places.athens, "2022-07-30", "2022-08-12", 4)])
        let analysis = detector.analyse(in: later(nextToAthens.assets, hours: hoursLater)), holidays = Set(nextToAthens.trips.joined())
        #expect(analysis.trips.allSatisfy { holidays.isSuperset(of: $0.geotaggedAssetIDs) })
    }

    /// The same next to Barcelona, at home there six photos every five weeks, and in the third month a visit to the old home in Berlin:
    /// the first weeks at the new home lie between two stays in Berlin like a visit, but it is home later in the library. (With the clock
    /// five hours ahead the town is habitual on no day, so the rule has nothing to leave out.)
    @Test(arguments: [0, 8, 11, 17])
    func theFirstWeeksAtANewHomeAreNoVisit(hoursLater: Int) {
        var lib = LibraryBuilder()
        let barcelona = GeoCoordinate(latitude: 41.3874, longitude: 2.1686), newHome = GeoCoordinate(latitude: 41.3178, longitude: 2.4514)
        let holidays = [("2022-05-30", "2022-06-01", Places.paris, 4), ("2022-10-21", "2022-11-03", barcelona, 6), ("2022-12-01", "2022-12-05", barcelona, 11),
                        ("2023-03-07", "2023-03-11", Places.berlin, 10), ("2023-09-22", "2023-09-24", Places.paris, 6)]
        lib.daily(from: "2022-01-01", to: "2022-12-30", at: Places.berlin, perDay: 3, everyNthDay: 2, hour: 18, skipping: holidays.map { ($0.0, $0.1) })
        // Not on 12 March, the day after that visit: a day there is still a trip then, as after any move (docs/KNOWN_LIMITATIONS.md).
        let life = Set(lib.daily(from: "2023-01-01", to: "2023-10-27", at: newHome, perDay: 6, everyNthDay: 35, hour: 9,
                                 skipping: [("2023-03-12", "2023-03-12")]))
        for (from, to, town, photos) in holidays { lib.daily(from: from, to: to, at: town, perDay: photos, hour: 9) }
        let analysis = detector.analyse(in: later(lib.assets, hours: hoursLater))
        #expect(analysis.trips.allSatisfy { life.isDisjoint(with: $0.geotaggedAssetIDs) })
    }

    /// The days at a new home 24 km from Athens without a place of their own (fourth check, S1a and S1b), each right before Z327: the
    /// only photo day there so far (a trip still, as after any move: nobody knows yet, docs/KNOWN_LIMITATIONS.md), a day out 18 km
    /// away, and the mornings and evenings at home on the days of a journey to Paris.
    @Test(arguments: [0, 5, 17])
    func everyPhotoAtTheNewHomeIsEverydayLife(hoursLater: Int) {
        let newHome = GeoCoordinate(latitude: 38.1433, longitude: 23.5466), dayOut = GeoCoordinate(latitude: 38.1478, longitude: 23.7557)
        let before = [Days(Places.berlin, "2022-01-01", "2022-09-18", 2)], weekly = [Days(newHome, "2022-09-20", "2022-11-18", 7)]
        let inAthens = [Days(Places.athens, "2022-07-10", "2022-07-16", 4), Days(Places.athens, "2022-07-30", "2022-08-12", 4)]
        let holidays = inAthens.map { [$0] }
        func photos(_ town: GeoCoordinate, _ date: String, _ hours: [Int]) -> [Days] { hours.map { Days(town, date, date, 1, hour: $0) } }
        let paris = [Days(Places.paris, "2022-10-20", "2022-10-20", 8, hour: 14), Days(Places.paris, "2022-10-21", "2022-10-23", 8),
                     Days(Places.paris, "2022-10-24", "2022-10-24", 8, hour: 8)]
        for (name, life) in [
            ("one day", Life(atHome: before, journeys: holidays + [photos(newHome, "2022-09-20", Array(9...17))], also: [])),
            ("day out", Life(atHome: before + weekly, journeys: holidays, also: photos(dayOut, "2022-10-08", Array(14...18)))),
            ("journey", Life(atHome: before + weekly, journeys: holidays + [paris],
                             also: photos(newHome, "2022-10-20", [6, 10]) + photos(newHome, "2022-10-24", [19, 23])))
        ] {
            let analysis = detector.analyse(in: later(life.assets, hours: hoursLater))
            #expect(Set(analysis.trips.map { Set($0.geotaggedAssetIDs) }) == Set(life.trips), "\(name)")
        }
    }

    /// The first weeks after a move next to a town of former holidays (fifth check, S2 and S3), right before Z327 too: two journeys two
    /// days apart stay two, and the evening photos of the day of the move are no trip.
    @Test(arguments: [0, 5, 11, 17])
    func theFirstWeeksAfterAMoveStayAsTheyWere(hoursLater: Int) {
        let nextToMunich = GeoCoordinate(latitude: 48.3400, longitude: 11.4600), nextToAthens = GeoCoordinate(latitude: 38.1433, longitude: 23.5466)
        func life(from town: GeoCoordinate, to newHome: GeoCoordinate, _ journeys: [[Days]], also: [Days]) -> Life {
            Life(atHome: [Days(Places.berlin, "2022-01-01", "2022-09-17", 2), Days(newHome, "2022-09-20", "2022-11-18", 7)],
                 journeys: [[Days(town, "2022-07-10", "2022-07-16", 4)], [Days(town, "2022-07-30", "2022-08-12", 4)]] + journeys, also: also)
        }
        let journeys = [[Days(Places.zurich, "2022-10-07", "2022-10-09", 7)], [Days(Places.vienna, "2022-10-11", "2022-10-13", 7)]]
        let dayOfTheMove = [Days(Places.berlin, "2022-09-19", "2022-09-19", 1, hour: 7), Days(Places.berlin, "2022-09-19", "2022-09-19", 1, hour: 9)]
            + (17...21).map { Days(nextToAthens, "2022-09-19", "2022-09-19", 1, hour: $0) }
        for life in [life(from: Places.munich, to: nextToMunich, journeys, also: []),
                     life(from: Places.athens, to: nextToAthens, [], also: dayOfTheMove)] {
            let analysis = detector.analyse(in: later(life.assets, hours: hoursLater))
            #expect(Set(analysis.trips.map { Set($0.geotaggedAssetIDs) }) == Set(life.trips))
        }
    }

    /// A day in the next town, six days in Rome and a day in the next town again (fourth check, M1): one trip, though the stay in the
    /// next town is less than half of its days. Rome, the town of many holidays, made the last day one at home.
    @Test(arguments: [0, 5, 17])
    func aJourneyFromTheNextTownAndBackToItIsWhole(hoursLater: Int) {
        let nextTown = GeoCoordinate(latitude: 41.6780, longitude: 12.5314)
        let inRome = [("2022-06-12", "2022-06-16", 8), ("2023-03-17", "2023-03-19", 5), ("2023-10-15", "2023-10-28", 11), ("2023-12-14", "2023-12-20", 12),
                      ("2024-03-12", "2024-03-14", 7), ("2024-05-05", "2024-05-07", 8), ("2024-09-04", "2024-09-17", 10)]
        let life = Life(atHome: [Days(Places.berlin, "2022-01-01", "2024-11-28", 5)], journeys: inRome.map { [Days(Places.rome, $0.0, $0.1, $0.2)] } + [
            [Days(nextTown, "2023-03-27", "2023-03-28", 5)],
            [Days(nextTown, "2024-01-01", "2024-01-01", 6), Days(Places.rome, "2024-01-02", "2024-01-07", 9), Days(nextTown, "2024-01-08", "2024-01-08", 6)]])
        let analysis = detector.analyse(in: later(life.assets, hours: hoursLater))
        #expect(Set(analysis.trips.map { Set($0.geotaggedAssetIDs) }) == Set(life.trips))
    }
}

private func day(_ date: String, _ days: Int) -> Date {
    Fixture.calendar.date(byAdding: .day, value: days, to: Fixture.date(date))!
}

private func text(_ date: Date) -> String {
    let c = Fixture.calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
}
