import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// A town of holidays taken for a home on other days (Z327), and what attempts to correct it broke (reviews of 21. and
/// 22.12.2026; the last one in `TripShortStaysAwayTests+HolidayTowns.swift`).
extension TripShortStaysAwayTests {
    /// A trip to Paris and, after two days without a photo, on to Barcelona, a second holiday in Paris four months later, at
    /// home in Berlin one photo every four days (random library seed 2780025, Z327). On some clocks the two holidays made
    /// Paris a home on the two days in Barcelona, and on no day in Paris: the way from Paris to Barcelona passed "home",
    /// and one trip was two. It is one trip on every clock (E30-69 (2)): a town habitual on none of its own days is so on no
    /// other day where there is another habitual place.
    @Test(arguments: [0, 1, 5, 7, 11, 13, 17, 23])
    func aTownOfTwoHolidaysIsNoHomeOnTheDaysAfterOne(hoursLater: Int) throws {
        var lib = LibraryBuilder()
        let paris = [("2024-08-02", "2024-08-10", 5), ("2024-12-03", "2024-12-10", 20)], barcelona = ("2024-08-13", "2024-08-14", 18)
        lib.daily(from: "2023-09-01", to: "2026-06-30", at: Places.berlin, perDay: 1, everyNthDay: 4, hour: 18,
                  skipping: (paris + [barcelona]).map { ($0.0, $0.1) })
        let stays = paris.map { lib.daily(from: $0.0, to: $0.1, at: Places.paris, perDay: $0.2, hour: 9) }
        let after = lib.daily(from: barcelona.0, to: barcelona.1, at: Places.barcelona, perDay: barcelona.2, hour: 9)
        let analysis = detector.analyse(in: later(lib.assets, hours: hoursLater))
        #expect(name(try #require(analysis.detectedHome).center) == "Berlin")
        #expect(Set(analysis.trips.map { Set($0.geotaggedAssetIDs) }) == [Set(stays[0] + after), Set(stays[1])])
    }

    /// Two days in Johor Bahru in July, five in Singapur, 22 km away, in September with a day trip to Johor Bahru, at home in
    /// Munich a photo now and then (random library sparse 13002, reduced to its days). The day trip spreads the three days in
    /// Johor Bahru over ten weeks, a quarter of the photo days there: it is home on the day trip and on the days in Singapur,
    /// within the home radius. The first photo at home afterwards shows that the user came back, and the holiday is a trip.
    /// While the library still ends on that day trip, the holiday is in no trip: a known limit, not a wanted one
    /// (docs/KNOWN_LIMITATIONS.md); leaving out the town of an open stay too made the home wrong in other random lives.
    @Test(arguments: [false, true])
    func aHolidayNextToTheTownOfAnEarlierOneIsATripOnceHome(backHome: Bool) throws {
        var lib = LibraryBuilder()
        let johor = GeoCoordinate(latitude: 1.4655, longitude: 103.7578), singapore = GeoCoordinate(latitude: 1.28967, longitude: 103.85007)
        let atHome = [("2025-05-02", "2025-05-05"), ("2025-05-28", "2025-05-29"), ("2025-07-21", "2025-07-21"), ("2025-08-27", "2025-08-28")]
        for days in atHome + (backHome ? [("2025-09-26", "2025-09-26")] : []) {
            lib.daily(from: days.0, to: days.1, at: Places.munich, perDay: 1, hour: 12)
        }
        let july = lib.daily(from: "2025-07-04", to: "2025-07-05", at: johor, perDay: 5, hour: 9)
        let september = lib.daily(from: "2025-09-08", to: "2025-09-11", at: singapore, perDay: 5, hour: 9)
            + lib.daily(from: "2025-09-12", to: "2025-09-12", at: johor, perDay: 5, hour: 9)
        let analysis = detector.analyse(in: lib.assets)
        #expect(name(try #require(analysis.detectedHome).center) == "München")
        withKnownIssue("Z327: Johor Bahru is home on the days in Singapur until the next photo at home") {
            #expect(analysis.trips.map { Set($0.geotaggedAssetIDs) } == [Set(july), Set(september)])
        } when: { !backHome }
    }

    /// Three holidays in Paris, each going on to London, 44 days in Paris with photos in a year, at home in Berlin one photo
    /// every 45 days. On most days neither place is habitual, and home is then the place with the most photo days: Paris, so
    /// only the days in London are trips. A known limit, not a wanted one (docs/KNOWN_LIMITATIONS.md): home by the time spent
    /// at a place instead of the photo days corrected this case and made a holiday town home in others (the two tests below).
    @Test(arguments: [0, 5, 11, 17])
    func aHomePhotographedEverySixWeeksIsHomeAmongHolidaysFullOfPhotos(hoursLater: Int) {
        var lib = LibraryBuilder()
        let paris = [("2023-03-26", "2023-04-06", 10), ("2023-05-26", "2023-06-09", 3), ("2023-11-07", "2023-11-19", 3)]
        let london = [("2023-04-07", "2023-04-10", 7), ("2023-06-10", "2023-06-13", 16), ("2023-11-20", "2023-11-26", 15)]
        lib.daily(from: "2023-01-01", to: "2024-05-15", at: Places.berlin, perDay: 1, everyNthDay: 45, hour: 18,
                  skipping: [("2023-03-25", "2023-04-11"), ("2023-05-25", "2023-06-14"), ("2023-11-06", "2023-11-27")])
        let trips = zip(paris, london).map { first, second in
            Set(lib.daily(from: first.0, to: first.1, at: Places.paris, perDay: first.2, hour: 9)
                + lib.daily(from: second.0, to: second.1, at: Places.london, perDay: second.2, hour: 9))
        }
        let analysis = detector.analyse(in: later(lib.assets, hours: hoursLater))
        withKnownIssue("Home with a photo every 45 days loses to a town with many photo days on holiday") {
            #expect(Set(analysis.trips.map { Set($0.geotaggedAssetIDs) }) == Set(trips))
        }
    }

    /// Photo days at home in Berlin beside the five of a year, by day and hour.
    static let moreDaysAtHome: [[(day: String, hour: Int)]] = [
        [], [("2023-03-14", 9)], [("2023-03-14", 9), ("2023-03-15", 9)], [("2023-03-15", 9)], [("2023-03-19", 9)],
        [("2023-03-12", 23)], [("2023-03-14", 9), ("2023-08-14", 9)], [("2023-01-22", 9)], [("2023-11-24", 9)],
        [("2023-01-22", 9), ("2023-03-14", 9), ("2023-08-14", 9), ("2023-10-04", 9), ("2023-11-24", 9)]
    ]

    /// Five photo days at home in Berlin in a year, some with another one close by, a day in Vienna before them and two weeks
    /// there in September. While home was the place with the most time spent there, days in Berlin in March counted as time away
    /// from Vienna: Vienna was home, and both trips were gone without a question (Fable reviews of Z327 on 22.12.2026, S1; first
    /// corrected for a single photo day only, two in one week still lost both).
    @Test(arguments: moreDaysAtHome.indices, [0, 5, 11, 17])
    func aHomeOfFivePhotoDaysStaysHomeBesideTwoHolidaysInOneTown(more: Int, hoursLater: Int) {
        var lib = LibraryBuilder()
        let atHome = ["2023-01-21", "2023-03-13", "2023-08-13", "2023-10-03", "2023-11-23"].map { (day: $0, hour: 9) }
        for photo in atHome + Self.moreDaysAtHome[more] {
            lib.daily(from: photo.day, to: photo.day, at: Places.berlin, perDay: 1, hour: photo.hour)
        }
        let first = lib.daily(from: "2023-01-05", to: "2023-01-05", at: Places.vienna, perDay: 10, hour: 9)
        let second = lib.daily(from: "2023-09-10", to: "2023-09-24", at: Places.vienna, perDay: 2, hour: 9)
        let analysis = detector.analyse(in: later(lib.assets, hours: hoursLater))
        // With so few days at home, where that is can stay open; it is never Vienna.
        #expect(analysis.detectedHome.map { GeoMath.distance($0.center, Places.vienna) > 100_000 } != false)
        withKnownIssue("With the last day at home doubled one of the two is missing, as before Z327") {
            #expect(Set(analysis.trips.map { Set($0.geotaggedAssetIDs) }) == [Set(first), Set(second)])
        } when: { Self.moreDaysAtHome[more].first?.day == "2023-11-24" }
    }

    /// At home in Berlin photos in one block of nine days a year, four holidays in Milan in the first year (random life 1266 of
    /// the second check). The first correction made the block of June time away from Milan: Milan was home, the later blocks in
    /// Berlin were trips, and the first day in Milan was none. The other holidays are missing for a reason of their own: around
    /// them the user was more in Milan than at home (Z223, docs/KNOWN_LIMITATIONS.md), and the block between them is a trip home
    /// (Z278).
    @Test(arguments: [0, 5, 11, 17])
    func aHomePhotographedInOneBlockAYearStaysHomeBesideHolidaysInOneTown(hoursLater: Int) throws {
        var lib = LibraryBuilder()
        let june = lib.daily(from: "2023-06-14", to: "2023-06-22", at: Places.berlin, perDay: 1, hour: 9)
        let nextYears = lib.daily(from: "2024-04-29", to: "2024-05-07", at: Places.berlin, perDay: 1, hour: 9)
            + lib.daily(from: "2025-03-15", to: "2025-03-23", at: Places.berlin, perDay: 1, hour: 9)
        let holidays = [("2023-04-08", "2023-04-08", 16), ("2023-08-24", "2023-08-31", 13), ("2023-11-24", "2023-11-26", 11),
                        ("2023-12-24", "2023-12-26", 17)].map { Set(lib.daily(from: $0.0, to: $0.1, at: Places.milan, perDay: $0.2, hour: 9)) }
        let analysis = detector.analyse(in: later(lib.assets, hours: hoursLater))
        let trips = analysis.trips.map { Set($0.geotaggedAssetIDs) }
        #expect(name(try #require(analysis.detectedHome).center) == "Berlin")
        #expect(trips.contains(holidays[0]))
        #expect(trips.allSatisfy { $0.isDisjoint(with: nextYears) })
        withKnownIssue("Z223, Z278: around these holidays the user was more in Milan than at home") {
            #expect(holidays.allSatisfy(trips.contains) && trips.allSatisfy { $0.isDisjoint(with: june) })
        }
    }

    /// Moved from Berlin to Munich in June, a photo at home about once a month, four days back in Berlin three weeks later.
    /// Over the whole library Berlin has the most photo days, and in Munich there are too few photos yet for a home during
    /// the visit: it counts as days at home and is no trip, without a question, as before Z327. A known limit, not a wanted
    /// one: the test says when it is gone (docs/KNOWN_LIMITATIONS.md).
    @Test func aVisitToTheOldHomeAfterAMoveWithFewPhotosCanBeMissing() throws {
        var lib = LibraryBuilder()
        lib.daily(from: "2023-01-01", to: "2024-05-27", at: Places.berlin, perDay: 1, everyNthDay: 32, hour: 18)
        lib.daily(from: "2024-06-28", to: "2025-01-06", at: Places.munich, perDay: 1, everyNthDay: 32, hour: 18)
        let visit = lib.daily(from: "2024-07-16", to: "2024-07-19", at: Places.berlin, perDay: 7, hour: 9)
        let analysis = detector.analyse(in: lib.assets)
        #expect(name(try #require(analysis.detectedHome).center) == "München")
        withKnownIssue("A visit to the old home soon after a move is missing where home is photographed once a month") {
            #expect(analysis.trips.map { Set($0.geotaggedAssetIDs) } == [Set(visit)])
        }
    }

    /// Two trips to Vienna and on to Milan and a third to Vienna alone within five months, at home in Berlin a photo only
    /// every few weeks. Each is one trip (E30-69 (2)). While a correction also took a town for habitual that was so on any
    /// day within 120 days of the stay, the days in Milan became time away from Vienna, Vienna was home on them, and both
    /// trips were cut there (Fable review of Z327, S1).
    @Test(arguments: [21, 30, 45], [0, 5, 11, 17])
    func aTripToTwoTownsTwiceIsOneTripEach(homePhotoEvery days: Int, hoursLater: Int) throws {
        var lib = LibraryBuilder()
        let vienna = [("2023-04-26", "2023-05-10", 6), ("2023-08-08", "2023-08-11", 6), ("2023-09-04", "2023-09-13", 4)]
        let milan = [("2023-05-12", "2023-05-15", 4), ("2023-08-13", "2023-08-16", 8)]
        lib.daily(from: "2023-01-01", to: "2024-08-02", at: Places.berlin, perDay: 1, everyNthDay: days, hour: 18,
                  skipping: [("2023-04-25", "2023-05-16"), ("2023-08-07", "2023-08-17"), ("2023-09-03", "2023-09-14")])
        let inVienna = vienna.map { lib.daily(from: $0.0, to: $0.1, at: Places.vienna, perDay: $0.2, hour: 9) }
        let inMilan = milan.map { lib.daily(from: $0.0, to: $0.1, at: Places.milan, perDay: $0.2, hour: 9) }
        let analysis = detector.analyse(in: later(lib.assets, hours: hoursLater))
        #expect(name(try #require(analysis.detectedHome).center) == "Berlin")
        withKnownIssue("Z347: with a photo at home every 45 days the first of the two is cut on this clock, as before Z327") {
            #expect(Set(analysis.trips.map { Set($0.geotaggedAssetIDs) })
                    == [Set(inVienna[0] + inMilan[0]), Set(inVienna[1] + inMilan[1]), Set(inVienna[2])])
        } when: { days == 45 && hoursLater == 11 }
    }

    /// Moved from Berlin to Munich in June, a photo at home every week, much of the spring in London, three days back in
    /// Berlin in July. The days back are a trip and take nothing from the everyday life in Berlin before the move: none of
    /// its photos is in a trip (Fable review of Z327, M2: with the 120 days around the stay, two "trips" of them, up to 172
    /// days before the move).
    @Test(arguments: [0, 5, 17])
    func aVisitAfterAMoveLeavesTheLifeBeforeItAtHome(hoursLater: Int) throws {
        var lib = LibraryBuilder()
        let before = ("2023-03-17", "2023-03-20"), back = ("2023-07-14", "2023-07-16")
        let london = [("2023-04-23", "2023-05-07", 4), ("2023-05-20", "2023-06-03", 12), ("2023-06-15", "2023-06-24", 16), ("2023-07-05", "2023-07-06", 11)]
        let paris = [("2023-05-09", "2023-05-13", 4), ("2023-06-05", "2023-06-06", 3), ("2023-06-25", "2023-06-26", 12)]
        // No photo at home on the days away and right before and after them.
        let away = [("2023-03-16", "2023-03-21"), ("2023-04-22", "2023-05-14"), ("2023-05-19", "2023-06-07"), ("2023-06-14", "2023-06-27"),
                    ("2023-07-04", "2023-07-07"), ("2023-07-13", "2023-07-17")]
        let everyday = lib.daily(from: "2023-01-01", to: "2023-06-21", at: Places.berlin, perDay: 1, everyNthDay: 7, hour: 18, skipping: away)
            + lib.daily(from: "2023-06-25", to: "2024-09-15", at: Places.munich, perDay: 1, everyNthDay: 7, hour: 18, skipping: away)
        lib.daily(from: before.0, to: before.1, at: Places.munich, perDay: 10, hour: 9)
        let visit = lib.daily(from: back.0, to: back.1, at: Places.berlin, perDay: 7, hour: 9)
        for stay in london { lib.daily(from: stay.0, to: stay.1, at: Places.london, perDay: stay.2, hour: 9) }
        for stay in paris { lib.daily(from: stay.0, to: stay.1, at: Places.paris, perDay: stay.2, hour: 9) }
        let analysis = detector.analyse(in: later(lib.assets, hours: hoursLater))
        #expect(name(try #require(analysis.detectedHome).center) == "München")
        #expect(analysis.trips.contains { Set($0.geotaggedAssetIDs) == Set(visit) })
        for trip in analysis.trips {
            #expect(Set(trip.geotaggedAssetIDs).isDisjoint(with: everyday), "\(name(trip.centroid)) \(trip.start)")
        }
    }

    /// Six holidays in Lisbon and two in Vienna within two and a half years, at home in Berlin one photo every 35 days. Each
    /// is one trip, Vienna and right after it Lisbon in 2024 are one. While the holidays in Lisbon became time away from
    /// home in another correction, Vienna was home on those days, and a holiday there was cut or gone (Fable review 2 of
    /// Z327, S1).
    @Test(arguments: [0, 5, 11, 17])
    func theHolidaysInOneTownMakeNoHomeOfAnother(hoursLater: Int) throws {
        var lib = LibraryBuilder()
        let lisbon = [("2023-03-14", "2023-03-16", 16), ("2023-04-27", "2023-05-02", 13), ("2024-01-10", "2024-01-13", 12),
                      ("2024-07-09", "2024-07-12", 14), ("2024-11-18", "2024-12-02", 3), ("2025-05-16", "2025-05-30", 16)]
        let vienna = [("2023-05-31", "2023-06-13", 11), ("2024-06-26", "2024-07-08", 2)]
        // No photo at home on the days away and right before and after them.
        let away = [("2023-03-13", "2023-03-17"), ("2023-04-26", "2023-05-03"), ("2023-05-30", "2023-06-14"), ("2024-01-09", "2024-01-14"),
                    ("2024-06-25", "2024-07-13"), ("2024-11-17", "2024-12-03"), ("2025-05-15", "2025-05-31")]
        lib.daily(from: "2023-01-01", to: "2025-08-10", at: Places.berlin, perDay: 1, everyNthDay: 35, hour: 18, skipping: away)
        let inLisbon = lisbon.map { lib.daily(from: $0.0, to: $0.1, at: Places.lisbon, perDay: $0.2, hour: 9) }
        let inVienna = vienna.map { lib.daily(from: $0.0, to: $0.1, at: Places.vienna, perDay: $0.2, hour: 9) }
        let analysis = detector.analyse(in: later(lib.assets, hours: hoursLater))
        let single = [0, 1, 2, 4, 5].map { Set(inLisbon[$0]) } + [Set(inVienna[0])]
        #expect(Set(analysis.trips.map { Set($0.geotaggedAssetIDs) }) == Set(single + [Set(inVienna[1] + inLisbon[3])]))
    }
}
