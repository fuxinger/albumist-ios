import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Review finding P1-14 (core logic, 18.11.2026): three photos with the location of home in
/// the middle of a week in Rome (sent from home and saved, or a family member's photos in a
/// shared library) cut the trip in two albums. A photo from home only means the user came
/// home when they could have got there since the trip's last photo.
@Suite("Trips: photos from home in the middle of a trip (P1-14)")
struct TripHomeInterludeTests {
    let detector = TripDetector(calendar: Fixture.calendar)
    static let airportMunich = GeoCoordinate(latitude: 48.3538, longitude: 11.7861)   // within the home radius
    static let newYork = GeoCoordinate(latitude: 40.7128, longitude: -74.0060)

    /// The reviewer's library: daily life in Munich, Rome from 12 to 19 May 2026 with four
    /// photos a day (10:00, 10:37, 11:14, 11:51), and `homePhotos` photos with the location of
    /// home on 15 May at 10:30, 11:30 and 12:30.
    static func rome(homePhotos: Int) -> (assets: [AssetSnapshot], rome: [AssetID]) {
        var lib = LibraryBuilder()
        _ = lib.daily(from: "2025-01-01", to: "2026-06-30", at: Fixture.Places.munichHome, perDay: 1, skipping: [("2026-05-12", "2026-05-19")])
        let rome = lib.daily(from: "2026-05-12", to: "2026-05-19", at: Fixture.Places.rome, perDay: 4, hour: 10)
        for n in 0..<homePhotos { _ = lib.photo(at: Fixture.date("2026-05-15 1\(n):30"), Fixture.Places.munichHome) }
        return (lib.assets, rome)
    }

    func tripsTouching(_ ids: [AssetID], in assets: [AssetSnapshot]) -> [Set<AssetID>] {
        let wanted = Set(ids)
        return detector.detect(in: assets).map { Set($0.geotaggedAssetIDs) }.filter { !$0.isDisjoint(with: wanted) }
    }

    @Test func photosFromHomeTheUserCannotHaveTakenDoNotCutTheTrip() {
        for count in 0...3 {
            let (assets, rome) = Self.rome(homePhotos: count)
            let trips = tripsTouching(rome, in: assets)
            #expect(trips == [Set(rome)], "\(count) photos from home: \(trips.map(\.count))")
        }
    }

    /// The same in the evening: the last photo in Rome at 11:51, one from home 40 minutes later
    /// and one at 13:00. Rome is 700 km away.
    @Test func aPhotoFromHomeSoonAfterTheTripsLastPhotoOfTheDayDoesNotCutIt() {
        var lib = LibraryBuilder()
        _ = lib.daily(from: "2025-01-01", to: "2026-06-30", at: Fixture.Places.munichHome, perDay: 1, skipping: [("2026-05-12", "2026-05-19")])
        let rome = lib.daily(from: "2026-05-12", to: "2026-05-19", at: Fixture.Places.rome, perDay: 4, hour: 10)
        _ = lib.photo(at: Fixture.date("2026-05-15 12:31"), Fixture.Places.munichHome)
        _ = lib.photo(at: Fixture.date("2026-05-15 13:00"), Fixture.Places.munichHome)
        #expect(tripsTouching(rome, in: lib.assets) == [Set(rome)])
    }

    /// Coming home for two days still makes two trips (the rule of `homeInterludeTolerance`).
    @Test func comingHomeForTwoDaysStillEndsTheTrip() {
        var lib = LibraryBuilder()
        _ = lib.daily(from: "2025-01-01", to: "2026-06-30", at: Fixture.Places.munichHome, perDay: 1, skipping: [("2026-05-12", "2026-05-21")])
        let first = lib.daily(from: "2026-05-12", to: "2026-05-15", at: Fixture.Places.rome, perDay: 4, hour: 10)
        _ = lib.daily(from: "2026-05-16", to: "2026-05-17", at: Fixture.Places.munichHome, perDay: 3, hour: 9)
        let second = lib.daily(from: "2026-05-18", to: "2026-05-21", at: Fixture.Places.rome, perDay: 4, hour: 10)
        #expect(tripsTouching(first + second, in: lib.assets) == [Set(first), Set(second)])
    }

    /// The same with a tour whose last stop is near home (F1-K1 of ChatGPT's FF1 specification,
    /// A124-R): Rome, Florence, two days in Salzburg (115 km from Munich), two days at home, then
    /// Rome again, four photos a day (10, 13, 16 and 19 o'clock summer time). Two holidays of four
    /// days with 16 photos each; Salzburg is no trip of its own, the photos at home none at all.
    @Test func comingHomeFromATourEndingNearHomeStillEndsTheTrip() {
        var lib = LibraryBuilder()
        _ = lib.daily(from: "2025-01-01", to: "2026-06-30", at: Fixture.Places.munichHome, perDay: 1, skipping: [("2026-05-12", "2026-05-21")])
        let salzburg = GeoCoordinate(latitude: 47.8095, longitude: 13.0550)
        func day(_ date: String, _ place: GeoCoordinate, hours: [Int] = [8, 11, 14, 17]) -> [AssetID] {
            hours.map { lib.photo(at: Fixture.date("\(date) \($0):00"), place) }   // UTC: 10, 13, 16, 19 o'clock in May
        }
        let first = day("2026-05-12", Fixture.Places.rome) + day("2026-05-13", Fixture.Places.florence)
            + day("2026-05-14", salzburg) + day("2026-05-15", salzburg)
        let home = day("2026-05-16", Fixture.Places.munichHome, hours: [7, 10, 16]) + day("2026-05-17", Fixture.Places.munichHome, hours: [7, 10, 16])
        let second = ["2026-05-18", "2026-05-19", "2026-05-20", "2026-05-21"].flatMap { day($0, Fixture.Places.rome) }
        let trips = detector.detect(in: lib.assets).filter { !Set($0.allAssetIDs).isDisjoint(with: first + home + second) }
        #expect(trips.map { Set($0.geotaggedAssetIDs) } == [Set(first), Set(second)])
        #expect(trips.map(\.kind) == [.vacation, .vacation])
        #expect(trips.allSatisfy { Set($0.allAssetIDs).isDisjoint(with: home) })
    }

    /// A flight home: the last photo at the gate in Rome, the next at Munich airport 1 h 40 min
    /// later, a night at home, and off to Naples the next morning. The airport photo is a real
    /// way home, so the two trips stay two.
    @Test func aFlightHomeIsAWayHome() {
        var lib = LibraryBuilder()
        _ = lib.daily(from: "2025-01-01", to: "2026-06-30", at: Fixture.Places.munichHome, perDay: 1, skipping: [("2026-05-12", "2026-05-20")])
        var rome = lib.daily(from: "2026-05-12", to: "2026-05-14", at: Fixture.Places.rome, perDay: 4, hour: 10)
        rome.append(lib.photo(at: Fixture.date("2026-05-15 09:00"), Fixture.Places.rome))
        _ = lib.photo(at: Fixture.date("2026-05-15 10:40"), Self.airportMunich)
        let naples = lib.daily(from: "2026-05-16", to: "2026-05-20", at: Fixture.Places.naples, perDay: 4, hour: 8)
        #expect(tripsTouching(rome + naples, in: lib.assets) == [Set(rome), Set(naples)])
    }

    /// A long-haul flight: the last photo in New York, the first one at home 9 hours later, a
    /// day at home, and a weekend in Rome after it.
    @Test func aLongFlightHomeIsAWayHome() {
        var lib = LibraryBuilder()
        _ = lib.daily(from: "2025-01-01", to: "2026-06-30", at: Fixture.Places.munichHome, perDay: 1, skipping: [("2026-05-02", "2026-05-17")])
        var newYork = lib.daily(from: "2026-05-02", to: "2026-05-10", at: Self.newYork, perDay: 4, hour: 14)
        newYork.append(lib.photo(at: Fixture.date("2026-05-10 22:00"), Self.newYork))
        _ = lib.photo(at: Fixture.date("2026-05-11 07:00"), Self.airportMunich)
        _ = lib.photo(at: Fixture.date("2026-05-11 19:00"), Fixture.Places.munichHome)
        let rome = lib.daily(from: "2026-05-12", to: "2026-05-14", at: Fixture.Places.rome, perDay: 4, hour: 10)
        #expect(tripsTouching(newYork + rome, in: lib.assets) == [Set(newYork), Set(rome)])
    }

    // MARK: Second review: photos from home later on the day, the trip going on next morning

    /// The reviewer's second library: Rome as above (last photo of 15 May at 11:51, the next one
    /// at 10:00 on 16 May) and photos with the location of home on 15 May at `times`.
    static func rome(homeAt times: [String]) -> (assets: [AssetSnapshot], rome: [AssetID]) {
        var lib = LibraryBuilder()
        _ = lib.daily(from: "2025-01-01", to: "2026-06-30", at: Fixture.Places.munichHome, perDay: 1, skipping: [("2026-05-12", "2026-05-19")])
        let rome = lib.daily(from: "2026-05-12", to: "2026-05-19", at: Fixture.Places.rome, perDay: 4, hour: 10)
        for time in times { _ = lib.photo(at: Fixture.date("2026-05-15 \(time)"), Fixture.Places.munichHome) }
        return (lib.assets, rome)
    }

    /// Home photos in the afternoon and evening, Rome again the next morning: the user would have
    /// had to fly home and back overnight to the same place; one trip (was 16 + 16).
    @Test func photosFromHomeLaterOnTheDayDoNotCutTheTrip() {
        for times in [["13:20"], ["21:00"], ["18:00"], ["13:20", "14:00", "18:00", "21:00"]] {
            let (assets, rome) = Self.rome(homeAt: times)
            let trips = tripsTouching(rome, in: assets)
            #expect(trips == [Set(rome)], "home at \(times): \(trips.map(\.count))")
        }
    }

    /// A night at home that the photos show (evening and next morning at home), with time to get
    /// back to Rome before its next photo: two trips.
    @Test func aNightAtHomeShownByThePhotosEndsTheTrip() {
        var lib = LibraryBuilder()
        _ = lib.daily(from: "2025-01-01", to: "2026-06-30", at: Fixture.Places.munichHome, perDay: 1, skipping: [("2026-05-12", "2026-05-21")])
        let first = lib.daily(from: "2026-05-12", to: "2026-05-15", at: Fixture.Places.rome, perDay: 4, hour: 10)
        _ = lib.photo(at: Fixture.date("2026-05-15 20:00"), Fixture.Places.munichHome)
        _ = lib.photo(at: Fixture.date("2026-05-16 08:00"), Fixture.Places.munichHome)
        var second = [lib.photo(at: Fixture.date("2026-05-16 18:00"), Fixture.Places.rome)]
        second += lib.daily(from: "2026-05-17", to: "2026-05-21", at: Fixture.Places.rome, perDay: 4, hour: 10)
        #expect(tripsTouching(first + second, in: lib.assets) == [Set(first), Set(second)])
    }

    /// Third review: a whole day at home (photos only at home that day, none on the trip) between
    /// two days in Rome is a night at home, whenever on that day the photos were taken. Rome on
    /// Friday and Sunday, three photos at home on Saturday 10:00-19:00: 16 + 36 photos before
    /// f103cf5, then one trip of 52.
    @Test func aWholeDayAtHomeBetweenTwoDaysOnTheTripEndsIt() {
        for times in [["10:00", "15:00", "19:00"], ["12:00"], ["10:00", "19:00"]] {
            var lib = LibraryBuilder()
            _ = lib.daily(from: "2025-01-01", to: "2026-06-30", at: Fixture.Places.munichHome, perDay: 1, skipping: [("2026-05-12", "2026-05-25")])
            let first = lib.daily(from: "2026-05-12", to: "2026-05-15", at: Fixture.Places.rome, perDay: 4, hour: 10)
            for t in times { _ = lib.photo(at: Fixture.date("2026-05-16 \(t)"), Fixture.Places.munichHome) }
            let second = lib.daily(from: "2026-05-17", to: "2026-05-25", at: Fixture.Places.rome, perDay: 4, hour: 10)
            let trips = tripsTouching(first + second, in: lib.assets)
            #expect(trips == [Set(first), Set(second)], "home on Saturday at \(times): \(trips.map(\.count))")
        }
    }

    /// A weekend at home between two trips, with a photo at home only on the Friday evening:
    /// two trips, whether the next one goes elsewhere or back to Rome.
    @Test func aWeekendAtHomeBetweenTwoTripsEndsTheFirst() {
        for next in [Fixture.Places.naples, Fixture.Places.rome] {
            var lib = LibraryBuilder()
            _ = lib.daily(from: "2025-01-01", to: "2026-06-30", at: Fixture.Places.munichHome, perDay: 1, skipping: [("2026-05-12", "2026-05-21")])
            let rome = lib.daily(from: "2026-05-12", to: "2026-05-15", at: Fixture.Places.rome, perDay: 4, hour: 10)
            _ = lib.photo(at: Fixture.date("2026-05-15 21:00"), Fixture.Places.munichHome)
            let second = lib.daily(from: "2026-05-18", to: "2026-05-21", at: next, perDay: 4, hour: 10)
            #expect(tripsTouching(rome + second, in: lib.assets) == [Set(rome), Set(second)], "\(next)")
        }
    }

    // MARK: Z296: where midnight falls does not decide (A148 F2)

    /// A stay at home between two stays in Rome: the photos at home, the first photo in Rome again
    /// and the day from which Rome has four a day until 23 May; one trip or two. `hour`: Rome has
    /// four photos a day from then on until 15 May (10:00 to 11:51; from 8, the last at 09:51).
    struct StayAtHome {
        let home: [String]
        let back: String
        let then: String
        let trips: Int
        var hour = 10
    }

    /// Rome from 12 to 15 May, `stay` and Rome again, every photo of the library `hours` later; the
    /// trips that touch the photos in Rome and what they should be.
    func romeTwice(_ stay: StayAtHome, hours: Int) -> (found: [Set<AssetID>], expected: [Set<AssetID>]) {
        var lib = LibraryBuilder()
        _ = lib.daily(from: "2025-01-01", to: "2026-06-30", at: Fixture.Places.munichHome, perDay: 1, skipping: [("2026-05-12", "2026-05-23")])
        let first = lib.daily(from: "2026-05-12", to: "2026-05-15", at: Fixture.Places.rome, perDay: 4, hour: stay.hour)
        for time in stay.home { _ = lib.photo(at: Fixture.date(time), Fixture.Places.munichHome) }
        let second = [lib.photo(at: Fixture.date(stay.back), Fixture.Places.rome)]
            + lib.daily(from: stay.then, to: "2026-05-23", at: Fixture.Places.rome, perDay: 4, hour: 10)
        let assets = lib.assets.map { asset in
            var asset = asset
            asset.creationDate = asset.creationDate?.addingTimeInterval(TimeInterval(hours) * 3_600)
            return asset
        }
        return (tripsTouching(first + second, in: assets), stay.trips == 2 ? [Set(first), Set(second)] : [Set(first + second)])
    }

    /// The test thread's trip pairs (K7, seeds 12 and 20, Z296): the same photos some hours later give the same trips.
    /// Days of the clock decided before: a single photo at home 23.5 hours before Rome again made two trips at most hours
    /// and one where the next photo came at 23:45 (the photo at home then on its day); photos at home in the evening and
    /// the next morning made two trips or one by the hour. Now the time the user can have been at home decides: four
    /// days and more are two trips at every hour; flying home in the evening and back the next morning is one trip at
    /// every hour, also with photos at home in the evening and in the morning. Photos from home on the afternoon of the
    /// trip's last photo stay one trip with Rome again a little more than a day later (Fable review of Z296, S1: C1 the
    /// photos of the second review with Rome until 09:51 and again at 10:00, C2 Rome again at noon, C3 one photo). The
    /// limit stays where a whole day at home was possible (round 2, M1): the photos of the second review with Rome until
    /// 08:51 and again 26 h 39 min later are two trips, one photo at home with Rome again 26 h 29 min later one.
    @Test func whereMidnightFallsDoesNotDecideAStayAtHome() {
        let stays = [
            StayAtHome(home: ["2026-05-19 10:15"], back: "2026-05-20 09:45", then: "2026-05-21", trips: 2),
            StayAtHome(home: ["2026-05-15 13:20", "2026-05-15 21:00"], back: "2026-05-16 10:00", then: "2026-05-17", trips: 1),
            StayAtHome(home: ["2026-05-15 20:00", "2026-05-16 08:00"], back: "2026-05-16 10:00", then: "2026-05-17", trips: 1),
            StayAtHome(home: ["2026-05-15 13:20", "2026-05-15 14:00", "2026-05-15 18:00", "2026-05-15 21:00"], back: "2026-05-16 10:00",
                       then: "2026-05-17", trips: 1, hour: 8),
            StayAtHome(home: ["2026-05-15 13:20", "2026-05-15 21:00"], back: "2026-05-16 12:00", then: "2026-05-17", trips: 1),
            StayAtHome(home: ["2026-05-15 18:00"], back: "2026-05-16 12:30", then: "2026-05-17", trips: 1),
            StayAtHome(home: ["2026-05-15 13:20", "2026-05-15 14:00", "2026-05-15 18:00", "2026-05-15 21:00"], back: "2026-05-16 11:30",
                       then: "2026-05-17", trips: 2, hour: 7),
            StayAtHome(home: ["2026-05-15 13:20"], back: "2026-05-16 14:20", then: "2026-05-17", trips: 1),
        ]
        for stay in stays {
            for hours in 0..<24 {
                let (found, expected) = romeTwice(stay, hours: hours)
                #expect(found == expected, "home at \(stay.home), Rome again \(stay.back), \(hours) hours later: \(found.map(\.count))")
            }
        }
    }

    /// The day at home counts from coming home to leaving again, each way as fast as it goes (Fable review of Z296, S1
    /// and C4): Rome 1 h 17 min from home, New York 7 h 43 min, a photo at home 12 hours after the trip's last one. The
    /// trip ends only where the user can have stayed at home 24 hours; 25 hours between two photos in New York leave
    /// fewer than 10 at home.
    @Test func aDayAtHomeCountsTheWayThereAndBack() {
        let last = Fixture.date("2026-05-15 15:00")
        let home = [(date: last.addingTimeInterval(12 * 3_600), coordinate: Fixture.Places.munichHome)]
        for place in [Fixture.Places.rome, Self.newYork] {
            let way = TripDetector.minimumTravelTime(meters: GeoMath.distance(place, Fixture.Places.munichHome))
            for (minutes, ends) in [(-5, false), (5, true)] {
                let next = last.addingTimeInterval(TripDetector.dayAtHome + 2 * way + TimeInterval(minutes * 60))
                #expect(detector.cameHome(after: last, from: place, photos: home, before: next, at: place, resuming: true) == ends,
                        "\(place), \(minutes) minutes off the day at home")
            }
        }
        let next = last.addingTimeInterval(25 * 3_600)
        #expect(!detector.cameHome(after: last, from: Self.newYork, photos: home, before: next, at: Self.newYork, resuming: true))
    }

    /// The 36 hours from the first photo at home still end a trip far away where no whole day at home fits between
    /// the ways (DECISIONS, second review; Fable review of Z296, round 2, K1): Sydney is 18 h 36 min from home, a photo
    /// at home 10 minutes after the earliest arrival, Rome-like resuming 55 hours after the trip's last photo ends the
    /// trip, 54 hours does not.
    @Test func thirtySixHoursAfterTheFirstPhotoAtHomeEndATripFarAway() {
        let last = Fixture.date("2026-05-15 15:00"), sydney = Fixture.Places.sydney
        let way = TripDetector.minimumTravelTime(meters: GeoMath.distance(sydney, Fixture.Places.munichHome))
        let home = [(date: last.addingTimeInterval(way + 600), coordinate: Fixture.Places.munichHome)]
        for (hours, ends) in [(54.0, false), (55.0, true)] {
            let next = last.addingTimeInterval(hours * 3_600)
            #expect(next.timeIntervalSince(last) - 2 * way < TripDetector.dayAtHome)
            #expect(detector.cameHome(after: last, from: sydney, photos: home, before: next, at: sydney, resuming: true) == ends, "\(hours) hours")
        }
    }

    @Test func theFastestWayHome() {
        // 700 km: not in 40 minutes, but in an hour and a half by plane.
        #expect(TripDetector.minimumTravelTime(meters: 700_000) > 40 * 60)
        #expect(TripDetector.minimumTravelTime(meters: 700_000) < 90 * 60)
        // 50 km on the ground: a quarter of an hour.
        #expect(TripDetector.minimumTravelTime(meters: 50_000) < 15 * 60)
        #expect(TripDetector.minimumTravelTime(meters: 0) == 0)
    }
}
