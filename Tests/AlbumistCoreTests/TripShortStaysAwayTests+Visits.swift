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
/// where the user was back longer than there and the town was habitual during one of them.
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

extension TripShortStaysAwayTests {
    /// Someone who photographs at home only every two or three weeks and is with their family in
    /// Frankfurt three days every month (like the measured family „sparse“, Z218): photo days at
    /// home under three weeks apart are long stays at home with the visits to the family between.
    /// Their days at home are no visits away from the family where the user is at home more in the
    /// year around them (`HabitualArea.Presence`) or at home most over the whole library. Pinned
    /// over 40 such libraries, the trips to the home town that the question about it holds: 21
    /// before Z255, 26 with visits away without these two rules, 24 with the first alone (16.12.2026).
    @Test func rarePhotosAtHomeBetweenMonthlyFamilyVisitsStayHome() {
        var trips = 0, questions = 0
        for seed in 1...40 {
            let analysis = detector.analyse(in: Self.rareHomePhotosAndMonthlyFamily(seed: seed))
            trips += tripsByTown(analysis)["München"] ?? 0
            questions += asked(analysis)["München"] ?? 0
        }
        let counted: [Int] = [trips, questions]
        #expect(counted == [23, 23], "trips to the home town, trips the questions about it hold")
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
