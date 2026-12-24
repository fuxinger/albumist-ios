import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Z466: many open the app on the way home, before the first photo there. A stay at a town of an earlier holiday counted as time away
/// only between two days at the same home, and there was no day after it yet: the holiday just over was no trip.
extension TripShortStaysAwayTests {
    static func trips(_ assets: [AssetSnapshot], _ hours: Int) -> Set<Set<AssetID>> {
        Set(TripShortStaysAwayTests().detector.analyse(in: TripShortStaysAwayTests().later(assets, hours: hours)).trips.map { Set($0.geotaggedAssetIDs) })
    }

    /// A week in Rome in July and another one in September, seen on the way home, after a photo at home and weeks later.
    @Test(arguments: [0, 5, 11, 17])
    func aSecondHolidayInOneTownIsATripBeforeTheFirstPhotoAtHome(hoursLater: Int) {
        for until in ["2025-09-09", "2025-09-18", "2025-11-30"] {
            let life = Life(atHome: [Days(Places.munich, "2025-01-01", until, 3)],
                            holidays: [Days(Places.rome, "2025-07-20", "2025-07-26", 5), Days(Places.rome, "2025-09-10", "2025-09-16", 5)])
            #expect(Self.trips(life.assets, hoursLater) == Set(life.trips), "photos at home until \(until)")
        }
    }

    /// The same round through two towns twice, the second time seen in the second town: the town before it is no home either.
    @Test(arguments: [0, 5, 11, 17])
    func aSecondRoundThroughTwoTownsIsOneTripOnTheWay(hoursLater: Int) {
        let life = Life(atHome: [Days(Places.munich, "2025-01-01", "2025-09-07", 3)],
                        journeys: [[Days(Places.rome, "2025-06-20", "2025-06-24", 5), Days(Places.athens, "2025-06-25", "2025-06-29", 5)],
                                   [Days(Places.rome, "2025-09-08", "2025-09-12", 5), Days(Places.athens, "2025-09-13", "2025-09-17", 5)]])
        #expect(Self.trips(life.assets, hoursLater) == Set(life.trips))
    }

    /// Moved to a town visited before: the first three weeks look like a journey, as at any new home (the same without the visits), then
    /// nothing there is in a trip. Before Z466 the visits made it home at once (docs/KNOWN_LIMITATIONS.md).
    @Test(arguments: [0, 5, 11, 17])
    func theFirstWeeksAtANewHomeAreATripWhetherVisitedBeforeOrNot(hoursLater: Int) {
        let visits = [Days(Places.munich, "2025-06-10", "2025-06-13", 4), Days(Places.munich, "2025-07-15", "2025-07-18", 4)]
        for (until, isTrip) in [("2025-09-15", true), ("2025-09-24", false), ("2025-10-10", false), ("2025-12-20", false)] {
            for before in [visits, []] {
                let life = Life(atHome: [Days(Places.berlin, "2025-01-01", "2025-08-31", 2), Days(Places.munich, "2025-09-01", until, 1)], holidays: before)
                // The last photo in Berlin is of 30 or 31 August.
                let atHome = Set(life.assets.filter { $0.creationDate! > Fixture.date("2025-09-01") }.map(\.id))
                #expect(atHome.count >= 14)
                let found = Self.trips(life.assets, hoursLater).filter { !$0.isDisjoint(with: atHome) }
                #expect(found == (isTrip ? [atHome] : []), "\(before.count) visits, at the new home until \(until)")
            }
        }
    }

    /// Moved a few months ago, a photo day with six photos at the new home every three weeks and more, the last one today: each is a stay
    /// of its own, and the user was at the old home far more in the year before. They came from this very place, so it is no journey, and
    /// home stays the new one (second check, M1). `from`: the first of these days that is none; the ones before look like a journey
    /// as at any new home.
    @Test(arguments: [0, 5, 11, 17])
    func aRarePhotoAtANewHomeIsNoTripTheSameDay(hoursLater: Int) {
        for (before, every, from) in [(1, 25, 4), (2, 30, 3), (3, 23, 3), (3, 25, 3), (7, 22, 2), (7, 25, 2), (7, 30, 2)] {
            var lib = LibraryBuilder()
            lib.daily(from: "2024-01-01", to: text(day("2024-01-01", 239)), at: Places.berlin, perDay: 2, everyNthDay: before, hour: 18)
            for index in 0..<7 {
                let today = text(day("2024-01-01", 244 + index * every))
                let photos = lib.daily(from: today, to: today, at: Places.munich, perDay: 6, hour: 18)
                guard index >= from else { continue }
                let trips = detector.analyse(in: later(lib.assets, hours: hoursLater)).trips
                #expect(trips.allSatisfy { Set($0.geotaggedAssetIDs).isDisjoint(with: photos) }, "every \(before), then every \(every), day \(index)")
            }
        }
    }

    /// At home in Berlin a few photo days in blocks, in the last year longer at one other place: coming home is no journey, and home stays
    /// Berlin (second check, S1; libraries its random search found). In the third one the year before begins at the other place, in the
    /// fourth all photos do.
    @Test(arguments: [0, 5, 11, 17])
    func comingHomeToFewPhotosIsNoTrip(hoursLater: Int) throws {
        let berlin = Places.berlin, hamburg = Places.hamburg
        let libraries: [[Stay]] = [
            [Stay(berlin, "2024-01-06", "2024-01-06", 1), Stay(berlin, "2024-03-21", "2024-03-24", 1), Stay(berlin, "2024-05-07", "2024-05-10", 1),
             Stay(hamburg, "2024-05-15", "2024-05-17", 1), Stay(hamburg, "2024-05-19", "2024-05-31", 2), Stay(hamburg, "2024-07-02", "2024-07-08", 3),
             Stay(berlin, "2024-08-22", "2024-08-24", 1)],
            [Stay(berlin, "2024-06-25", "2024-06-27", 1), Stay(berlin, "2024-08-06", "2024-08-06", 1), Stay(berlin, "2024-09-12", "2024-09-14", 1),
             Stay(berlin, "2024-11-02", "2024-11-02", 1), Stay(berlin, "2024-12-31", "2025-01-02", 1), Stay(hamburg, "2025-01-18", "2025-02-05", 3),
             Stay(berlin, "2025-02-08", "2025-02-08", 1), Stay(hamburg, "2025-03-13", "2025-03-24", 1), Stay(berlin, "2025-05-19", "2025-05-20", 1),
             Stay(hamburg, "2025-08-22", "2025-08-28", 2), Stay(berlin, "2025-09-14", "2025-09-16", 1)],
            [Stay(berlin, "2024-01-20", "2024-01-24", 1), Stay(berlin, "2024-02-26", "2024-02-28", 1), Stay(hamburg, "2024-04-21", "2024-05-09", 1),
             Stay(hamburg, "2024-05-31", "2024-06-09", 1), Stay(berlin, "2024-06-25", "2024-06-26", 1), Stay(berlin, "2024-10-08", "2024-10-15", 1),
             Stay(berlin, "2024-12-07", "2024-12-09", 1), Stay(hamburg, "2025-01-02", "2025-01-03", 1), Stay(berlin, "2025-01-31", "2025-02-02", 1),
             Stay(hamburg, "2025-02-22", "2025-03-04", 2), Stay(berlin, "2025-03-07", "2025-03-09", 1)],
            [Stay(hamburg, "2024-01-01", "2024-01-07", 1), Stay(berlin, "2024-01-12", "2024-01-20", 1), Stay(Places.munich, "2024-03-02", "2024-03-14", 3),
             Stay(berlin, "2024-04-16", "2024-04-22", 1), Stay(Places.munich, "2024-05-19", "2024-05-23", 2), Stay(hamburg, "2024-06-14", "2024-06-28", 1),
             Stay(berlin, "2024-07-02", "2024-07-04", 1)],
        ]
        for (number, stays) in libraries.enumerated() {
            var lib = LibraryBuilder()
            for stay in stays.dropLast() {
                lib.daily(from: stay.from, to: stay.to, at: stay.town, perDay: 4, everyNthDay: stay.every, hour: stay.town == berlin ? 18 : 12)
            }
            var home = Set<AssetID>()
            for index in 0..<3 {
                let today = text(day(stays.last!.from, index))
                home.formUnion(lib.daily(from: today, to: today, at: berlin, perDay: 6, hour: 18))
                // A single day back after two weeks there can look like a trip in the fourth library, as before Z466.
                guard number < 3 || index > 0 else { continue }
                let analysis = detector.analyse(in: later(lib.assets, hours: hoursLater))
                #expect(name(try #require(analysis.detectedHome).center) == "Berlin", "library \(number), day \(index)")
                #expect(analysis.trips.allSatisfy { home.isDisjoint(with: $0.geotaggedAssetIDs) }, "library \(number), day \(index)")
            }
        }
    }

    /// A new iPhone, or a library that was begun anew: it starts with a few days in Rome, then come one to three weeks at home. The
    /// place before is no home then, and the photos at home are no trip (found by `aHomeAtAnAirportIsStillCompared`).
    @Test(arguments: [0, 5, 11, 17])
    func aLibraryThatBeginsWithAHolidayHasNoTripAtHome(hoursLater: Int) {
        for (rome, home) in [(3, 5), (3, 12), (3, 20), (10, 7), (16, 14)] {
            var lib = LibraryBuilder()
            lib.daily(from: "2025-05-03", to: text(day("2025-05-03", rome - 1)), at: Places.rome, perDay: 5, hour: 12)
            let back = text(day("2025-05-03", rome + 2)), today = text(day("2025-05-03", rome + 1 + home))
            let photos = Set(lib.daily(from: back, to: today, at: Places.munich, perDay: 4, hour: 18))
            let trips = detector.analyse(in: later(lib.assets, hours: hoursLater)).trips
            #expect(trips.allSatisfy { photos.isDisjoint(with: $0.geotaggedAssetIDs) }, "\(rome) days in Rome, \(home) at home")
        }
    }

    /// So does one with three holidays in one town and little at home between them: what counts are three weeks at home since the last
    /// one, not from the first photo there to the last. Else that town was home on the third day back, its holidays no trips and the
    /// photos at home one (second check of 23.12.2026, A-1). At noon and in the evening of the photos' own clock; in the hours between,
    /// the holiday town, with more photo days than home, counts as home either way (E30-91 R10).
    @Test(arguments: [0, 17])
    func holidaysInOneTownWeeksApartDoNotMakeItHome(hoursLater: Int) throws {
        var lib = LibraryBuilder(), july = Set<AssetID>()
        let holidays = [Stay(Places.munich, "2024-01-01", "2024-01-07", 2), Stay(Places.munich, "2024-03-13", "2024-03-29", 2),
                        Stay(Places.munich, "2024-05-23", "2024-06-02", 2)]
        lib.daily(from: "2024-02-10", to: "2024-02-16", at: Places.berlin, perDay: 5, everyNthDay: 2, hour: 18)
        lib.daily(from: "2024-04-30", to: "2024-04-30", at: Places.berlin, perDay: 5, hour: 18)
        let away = holidays.map { Set(lib.daily(from: $0.from, to: $0.to, at: $0.town, perDay: 5, everyNthDay: $0.every, hour: 12)) }
        for index in 0..<8 {
            let today = text(day("2024-07-10", index))
            july.formUnion(lib.daily(from: today, to: today, at: Places.berlin, perDay: 5, hour: 18))
            guard index > 5 else { continue }
            let analysis = detector.analyse(in: later(lib.assets, hours: hoursLater)), trips = analysis.trips.map { Set($0.geotaggedAssetIDs) }
            #expect(name(try #require(analysis.detectedHome).center) == "Berlin", "until \(today)")
            #expect(trips.contains(away[0]) && trips.contains(away[2]), "until \(today)")
            #expect(trips.allSatisfy { july.isDisjoint(with: $0) }, "until \(today)")
        }
    }

    /// Moved in December, New Year at the old home, then every third day at the new one: from the second week of January on that is no
    /// journey, though the days there in December were fewer than three weeks (second check of 23.12.2026, A-2). Up to the 23rd: with
    /// the fourth week the new home is a long stay, as before Z466.
    @Test(arguments: [0, 11, 17])
    func newYearAtTheOldHomeDoesNotMakeTheNewOneAHoliday(hoursLater: Int) {
        var lib = LibraryBuilder()
        lib.daily(from: "2024-01-01", to: "2024-11-30", at: Places.berlin, perDay: 4, everyNthDay: 3, hour: 18)
        lib.daily(from: "2024-12-03", to: "2024-12-13", at: Places.munich, perDay: 4, everyNthDay: 2, hour: 18)
        lib.daily(from: "2024-12-31", to: "2024-12-31", at: Places.berlin, perDay: 4, hour: 18)
        var home = Set<AssetID>()
        for index in 0..<5 {
            let today = text(day("2025-01-11", index * 3))
            home.formUnion(lib.daily(from: today, to: today, at: Places.munich, perDay: 4, hour: 18))
            let trips = detector.analyse(in: later(lib.assets, hours: hoursLater)).trips
            #expect(trips.allSatisfy { home.isDisjoint(with: $0.geotaggedAssetIDs) }, "until \(today)")
        }
    }

    /// Moved to Berlin in spring, then twice on holiday in Lisbon: in the year before the second one the user was at most at the old home,
    /// since the first one at the new one, and that is where they go back to (expected case Z466-13).
    @Test(arguments: [0, 5, 11, 17])
    func aSecondHolidayAfterAMoveIsATripBeforeTheFirstPhotoAtHome(hoursLater: Int) {
        var lib = LibraryBuilder()
        let holidays = [("2025-06-07", "2025-06-14"), ("2025-08-16", "2025-08-23")]
        lib.daily(from: "2024-09-01", to: "2025-03-31", at: Places.munich, perDay: 2, everyNthDay: 3, hour: 18)
        lib.daily(from: "2025-04-01", to: "2025-08-15", at: Places.berlin, perDay: 2, everyNthDay: 3, hour: 18, skipping: holidays)
        let trips = holidays.map { Set(lib.daily(from: $0.0, to: $0.1, at: Places.rome, perDay: 5, hour: 12)) }
        #expect(Self.trips(lib.assets, hoursLater) == Set(trips))
    }

    /// Two holidays in one town with ten days at home between: one long stay there with days at home, and with nothing after it neither
    /// was a trip, the first one neither (expected case Z466-17). The same with the second one still going on.
    @Test(arguments: [0, 5, 11, 17])
    func twoHolidaysCloseTogetherAreTripsBeforeTheFirstPhotoAtHome(hoursLater: Int) {
        for until in ["2025-08-22", "2025-08-27"] {
            let life = Life(atHome: [Days(Places.munich, "2025-01-01", "2025-08-19", 2)],
                            holidays: [Days(Places.athens, "2025-08-02", "2025-08-09", 5), Days(Places.athens, "2025-08-20", until, 5)])
            #expect(Self.trips(life.assets, hoursLater) == Set(life.trips), "until \(until)")
        }
    }

    /// Whoever takes hardly any photos at home (E30-91 R10): two favourite towns in turn, in Berlin a photo day a month. While a holiday in
    /// one of them ends, the last one in the other stays the trip it was on every day before. On the last days in Munich it was gone
    /// until the first photo at home (second check of 24.12.2026, S-1; its library by the days since 1 January 2024).
    @Test(arguments: [0, 5, 11, 17])
    func aTripBeforeStaysWhileAnotherHolidayEnds(hoursLater: Int) {
        var lib = LibraryBuilder()
        func photos(_ numbers: [Int], at place: GeoCoordinate) -> Set<AssetID> {
            Set(numbers.flatMap { number -> [AssetID] in
                let today = text(day("2024-01-01", number))
                return lib.daily(from: today, to: today, at: place, perDay: 5, hour: place == Places.berlin ? 18 : 10)
            })
        }
        _ = photos([27, 65, 100, 133, 170, 198, 238, 268, 306, 369, 393], at: Places.berlin)
        _ = photos([30, 31, 32, 33, 34, 36, 37, 38, 39, 174, 175, 178, 179, 181, 182], at: Places.munich)
        _ = photos([72, 73, 75, 77, 78, 79], at: Places.rome)
        let december = photos([337, 338, 339, 340, 341, 342, 343, 345, 346, 347, 348], at: Places.rome)
        for today in 401...409 {
            _ = photos([today], at: Places.munich)
            #expect(Self.trips(lib.assets, hoursLater).contains(december), "day \(today)")
        }
        _ = photos([423], at: Places.berlin)
        #expect(Self.trips(lib.assets, hoursLater).contains(december), "back home")
    }

    /// The same between two holidays in one town less than three weeks apart: a journey to the town with the most photo days stays while
    /// the second one ends (second check of 24.12.2026, round 2).
    @Test(arguments: [0, 5, 11, 17])
    func aTripBetweenTwoHolidaysInOneTownStays(hoursLater: Int) {
        var lib = LibraryBuilder()
        func photos(_ numbers: [Int], at place: GeoCoordinate) -> Set<AssetID> {
            Set(numbers.flatMap { number -> [AssetID] in
                let today = text(day("2024-01-01", number))
                return lib.daily(from: today, to: today, at: place, perDay: 5, hour: place == Places.berlin ? 18 : 10)
            })
        }
        _ = photos([5, 40, 110, 145, 180, 215, 250, 285, 320, 355, 390, 425, 460, 495, 530, 565, 617], at: Places.berlin)
        _ = photos(Array(60...75) + Array(330...345), at: Places.athens)
        _ = photos(Array(600...605), at: Places.rome)
        let between = photos(Array(610...614), at: Places.athens)
        for today in 620...624 {
            _ = photos([today], at: Places.rome)
            #expect(Self.trips(lib.assets, hoursLater).contains { between.isSubset(of: $0) }, "day \(today)")
        }
    }

    /// Moved to Munich, for three days in the old town every week: three weeks after the move Munich is home, and the weeks there are no
    /// holidays because of the visits (second check of 24.12.2026, M-1).
    @Test(arguments: [0, 5, 11, 17])
    func aNewHomeWithVisitsToTheOldOneIsNoRowOfHolidays(hoursLater: Int) {
        var lib = LibraryBuilder()
        lib.daily(from: "2025-01-01", to: "2025-08-30", at: Places.berlin, perDay: 3, everyNthDay: 4, hour: 18)
        var home = Set<AssetID>()
        for (from, to) in [("2025-09-01", "2025-09-05"), ("2025-09-08", "2025-09-12"), ("2025-09-15", "2025-09-19"), ("2025-09-22", "2025-09-24")] {
            home.formUnion(lib.daily(from: from, to: to, at: Places.munich, perDay: 3, hour: 18))
        }
        for day in ["2025-09-06", "2025-09-07", "2025-09-13", "2025-09-14", "2025-09-20", "2025-09-21"] {
            lib.daily(from: day, to: day, at: Places.berlin, perDay: 3, hour: 10)
        }
        #expect(Self.trips(lib.assets, hoursLater).allSatisfy { home.isDisjoint(with: $0) })
    }

    /// Moved to Munich seven weeks ago, then on holiday in a town visited from the old home in summer: home stays Munich, on the way back
    /// too (second check of 24.12.2026, round 2).
    @Test(arguments: [0, 5, 11, 17])
    func theFirstHolidayAfterAMoveDoesNotBringTheOldHomeBack(hoursLater: Int) throws {
        let summer = ("2024-08-03", "2024-08-13")
        for until in ["2024-11-05", "2024-11-12"] {
            var lib = LibraryBuilder()
            lib.daily(from: "2024-01-01", to: "2024-09-14", at: Places.berlin, perDay: 3, everyNthDay: 7, hour: 18, skipping: [summer])
            lib.daily(from: summer.0, to: summer.1, at: Places.athens, perDay: 5, hour: 10)
            lib.daily(from: "2024-09-15", to: "2024-10-31", at: Places.munich, perDay: 3, everyNthDay: 2, hour: 18)
            let holiday = Set(lib.daily(from: "2024-11-02", to: until, at: Places.athens, perDay: 5, hour: 10))
            let analysis = detector.analyse(in: later(lib.assets, hours: hoursLater))
            #expect(name(try #require(analysis.detectedHome).center) == "München", "until \(until)")
            #expect(analysis.trips.contains { Set($0.geotaggedAssetIDs) == holiday }, "until \(until)")
        }
    }

    /// Moved from Berlin to a town with few photo days there, then a visit to Berlin: the first photo back at the new home is of no trip,
    /// neither are the days before the visit, and home stays the new town (second check, round 2: libraries 8 and 4 of its random
    /// search, by the days since 1 January 2024). Photo days there weeks apart, none in Berlin between, are no holidays.
    @Test(arguments: [0, 1])
    func backHomeFromTheOldTownIsNoTrip(library: Int) throws {
        let new = GeoCoordinate(latitude: 52.4125, longitude: 12.5316)
        let berlin = [[5, 12, 18, 24, 32, 37, 45, 50, 59, 65, 74, 79, 86, 91, 99, 106, 113, 122, 128, 136, 144, 150, 158, 164, 173, 180, 187, 196,
                       201, 208, 217, 223, 230, 238, 245, 252, 261, 270, 276, 285, 291, 299, 305, 314, 321, 327, 336, 343, 349, 355, 360, 365, 370, 375],
                      Array(stride(from: 2, through: 323, by: 3))][library]
        let there = [[(389, 6), (415, 1), (442, 2), (467, 4), (517, 6)], [(332, 3), (357, 1), (383, 2), (408, 5), (433, 1), (459, 2)]][library]
        let visit = [Array(480...489) + [491], Array(439...443)][library]
        var lib = LibraryBuilder()
        func photos(_ count: Int, on number: Int, at place: GeoCoordinate, hour: Int) -> [AssetID] {
            lib.daily(from: text(day("2024-01-01", number)), to: text(day("2024-01-01", number)), at: place, perDay: count, hour: hour)
        }
        for number in berlin { _ = photos(3, on: number, at: Places.berlin, hour: 18) }
        for number in visit { _ = photos(6, on: number, at: Places.berlin, hour: 10) }
        // The first day there looks like a journey, as at any new home.
        _ = photos(there[0].1, on: there[0].0, at: new, hour: 18)
        let home = Set(there.dropFirst().flatMap { photos($0.1, on: $0.0, at: new, hour: 18) })
        let analysis = detector.analyse(in: lib.assets)
        #expect(GeoMath.distance(try #require(analysis.detectedHome).center, new) < 5_000)
        #expect(analysis.trips.allSatisfy { home.isDisjoint(with: $0.geotaggedAssetIDs) })
    }
}

/// Photos at `town` every so many days from one day to another.
private struct Stay {
    let town: GeoCoordinate, from: String, to: String, every: Int

    init(_ town: GeoCoordinate, _ from: String, _ to: String, _ every: Int) {
        (self.town, self.from, self.to, self.every) = (town, from, to, every)
    }
}

/// `days` after a date like "2025-04-01".
private func day(_ date: String, _ days: Int) -> Date {
    Fixture.calendar.date(byAdding: .day, value: days, to: Fixture.date(date))!
}

private func text(_ date: Date) -> String {
    let c = Fixture.calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
}
