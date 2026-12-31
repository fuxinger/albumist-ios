import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// A157, N1: random timelines like those of people who take few photos (E30-101: of 494 real ones the night's pass found a
/// fault in 4, 23.12.2026). A home or none, some places near and far seen again and again, a day here and a week there: the home
/// such a library shows rests on a handful of photo days, and where midnight falls can make another place of it, or none.
/// The trips that move with it are counted apart (`SelfCheckDetection.photosWithAnotherHome`); without this rule one timeline in
/// ten had a fault, with it none of 5,000.
struct SparseTimelineTests {
    /// The timeline of `seed`, its photos in time order.
    static func timeline(_ seed: Int) -> [AssetSnapshot] {
        var random = SelfCheckRandom(state: UInt64(seed) &* 0x9E37_79B9_7F4A_7C15 &+ 77)
        func some(_ low: Double, _ high: Double) -> Double { Double.random(in: low...high, using: &random) }
        let home = GeoCoordinate(latitude: some(30, 60), longitude: some(-120, 140))
        var places = [(center: home, weight: some(0, 1) < 0.25 ? 0 : some(0.5, 12))]
        for _ in 0..<Int.random(in: 1...8, using: &random) {
            let kind = some(0, 1), kilometers = kind < 0.35 ? some(20, 120) : kind < 0.7 ? some(120, 600) : some(600, 9_000)
            places.append((moved(home, by: kilometers, some(0, 360)), some(0.2, 3)))
        }
        for place in places.dropFirst() where some(0, 1) < 0.3 { places.append((moved(place.center, by: some(20, 260), some(0, 360)), some(0.2, 3))) }
        let weights = places.reduce(0) { $0 + $1.weight }, pauses: [Double] = [2, 5, 12, 30]
        let pause = pauses[Int.random(in: 0..<pauses.count, using: &random)]
        var date = Fixture.date("2012-01-05").addingTimeInterval(some(0, 300) * 86_400), photos: [AssetSnapshot] = []
        for _ in 0..<Int.random(in: 4...60, using: &random) {
            let days = some(0, 1) < 0.5 ? some(0.2, 4) : -log(some(0.001, 1)) * pause
            date += days * 86_400
            var rest = some(0, weights), index = 0
            while index < places.count - 1, rest > places[index].weight { rest -= places[index].weight; index += 1 }
            for day in 0..<(some(0, 1) < 0.55 ? 1 : Int.random(in: 1...7, using: &random)) {
                let midnight = Fixture.calendar.startOfDay(for: date) + Double(day) * 86_400
                let town = moved(places[index].center, by: some(0, 8), some(0, 360))
                var hour = some(0, 1) < 0.8 ? some(8, 23) : some(0, 24)
                for _ in 0..<Int.random(in: 1...6, using: &random) {
                    // Whole seconds and some ten metres, so that every machine draws the same timeline.
                    photos.append(AssetSnapshot(id: AssetID("p\(photos.count)"), creationDate: midnight + (hour * 3_600).rounded(),
                                                location: moved(town, by: some(0, 3), some(0, 360))))
                    hour += some(0.02, 1.5)
                }
            }
            date = max(date, photos.last?.creationDate ?? date)
        }
        return photos
    }

    private static func moved(_ place: GeoCoordinate, by kilometers: Double, _ degrees: Double) -> GeoCoordinate {
        let angle = degrees * .pi / 180, round = { (value: Double) in (value * 10_000).rounded() / 10_000 }
        let latitude = max(-65, min(65, place.latitude + kilometers * cos(angle) / 111.2))
        let longitude = place.longitude + kilometers * sin(angle) / (111.2 * cos(place.latitude * .pi / 180))
        return GeoCoordinate(latitude: round(latitude), longitude: round(longitude > 180 ? longitude - 360 : longitude < -180 ? longitude + 360 : longitude))
    }

    static func detection(_ seed: Int) -> SelfCheckDetection { SelfCheckDetection(assets: timeline(seed), calendar: Fixture.calendar) }

    /// The hours of the night's pass and every photo twice, on the timelines that found each part of the rule: a day out at the
    /// 150 km (1584) and a stay at the 300 km from home (1081), home on the way (150), a time away split by a move (7066), the
    /// home of the date at the limit of days (71), a trip beside one at that limit (16228), every photo twice (5052).
    @Test(arguments: [71, 150, 1081, 1584, 5052, 7066, 16228])
    func anotherHomeIsNoFault(_ seed: Int) throws { try noFault(in: seed) }

    /// Others with every push; more with `ALBUMIST_SPARSE_TIMELINES` (their number) and `ALBUMIST_SELFCHECK_FIRST_SEED`.
    @Test func noFaultInAnyTimeline() throws {
        let settings = ProcessInfo.processInfo.environment
        let first = settings["ALBUMIST_SELFCHECK_FIRST_SEED"].flatMap(Int.init) ?? 20_001
        for seed in first..<(first + (settings["ALBUMIST_SPARSE_TIMELINES"].flatMap(Int.init) ?? 12)) { try noFault(in: seed) }
    }

    private func noFault(in seed: Int) throws {
        let detection = Self.detection(seed), before = try detection.baseline()
        for change in SelfCheckDetection.hours.map(SelfCheckDetection.Change.hoursLater) + [.everyPhotoTwice] {
            do {
                let found = try detection.difference(after: change, from: before, homeMayChange: true)
                #expect(found.isEmpty, "timeline \(seed), \(change): \(found)")
            } catch is SelfCheckDetection.NothingToCompare {}
        }
    }

    /// After „Kein Zuhause“ the place lived at decides as a home does, but no photo is said to be at home: two hours later the
    /// trips around it are others.
    @Test func thePlaceLivedAtMayMoveToo() throws {
        var home = HomeSettings()
        home.mode = .none
        let detection = SelfCheckDetection(assets: Self.timeline(1_181), calendar: Fixture.calendar, home: home), before = try detection.baseline()
        let found = try detection.difference(after: .hoursLater(2), from: before, homeMayChange: true)
        #expect(before.atHome.isEmpty && found.isEmpty && found.byHome > 0, "\(found)")
    }

    /// The rule asks the detection's own home: `homes` says the same of every photo as the trips it found.
    @Test(arguments: [71, 150, 1081, 1584, 5052, 7066, 16228])
    func theHomeIsTheOneOfTheDetection(_ seed: Int) throws {
        let detection = Self.detection(seed), photos = detection.located, homes = detection.homes(photos)
        let atHome = Set(photos.filter { homes.distanceToHome($0.usableLocation!, at: $0.creationDate!) <= detection.configuration.homeRadiusMeters }.map(\.id))
        #expect(try detection.baseline().atHome == atHome)
    }

    /// The smallest one: a photo a week in one town from 1 July to 3 August, half past eleven at night, and one evening elsewhere. An hour
    /// later the last one is of 4 August, the five weeks a home needs are full (`HabitualArea.livingDays`), and only the
    /// evening is a trip. No photo of it is at home on either side.
    @Test func aHomeThatComesAndGoesWithTheClock() throws {
        var builder = LibraryBuilder()
        let town = GeoCoordinate(latitude: 42.9, longitude: 66.4), away = GeoCoordinate(latitude: 65, longitude: 6)
        for date in ["2012-07-01 03:00", "2012-07-08 03:00", "2012-07-15 03:00", "2012-07-22 03:00", "2012-07-29 03:00", "2012-08-03 23:30"] {
            builder.photo(at: Self.berlin(date), town, jitterMeters: 0)
        }
        for time in ["19:10", "20:00", "20:15", "21:00", "21:30"] { builder.photo(at: Self.berlin("2012-07-14 " + time), away, jitterMeters: 0) }
        let detection = SelfCheckDetection(assets: builder.assets, calendar: Self.berlinCalendar), before = try detection.baseline()
        let found = try detection.difference(after: .hoursLater(1), from: before, homeMayChange: true)
        #expect(found.isEmpty && found.byHome > 0, "\(found)")
        // Without the answer of another home it is a fault: a trip nobody can explain.
        #expect(try !detection.difference(after: .hoursLater(1), from: before).isEmpty)
    }

    /// Found on one of the 494 real timelines (28.12.2026): someone who moves house. An evening abroad, a last photo in the old home
    /// late at night, the first one in the new home early the next morning, then days elsewhere. Five hours later both are of one day,
    /// the old home's; it is the day of the move all the same, and nothing changes (`HabitualArea.moves`, A249).
    @Test func theDayOfTheMoveIsAtHomeWhateverTheClock() throws {
        var builder = LibraryBuilder()
        builder.daily(from: "2012-06-01", to: "2012-11-18", at: Self.old, perDay: 1, everyNthDay: 5)
        builder.photo(at: Fixture.date("2012-11-20 12:00"), GeoCoordinate(latitude: -38, longitude: -35), jitterMeters: 0)
        builder.photo(at: Fixture.date("2012-11-20 22:00"), Self.old, jitterMeters: 0)
        let first = builder.photo(at: Fixture.date("2012-11-21 03:00"), Self.next, jitterMeters: 0), elsewhere = Self.elsewhere(on: 28, in: &builder)
        builder.daily(from: "2012-12-02", to: "2013-04-01", at: Self.next, perDay: 1, everyNthDay: 5)
        let detection = SelfCheckDetection(assets: builder.assets, calendar: Fixture.calendar), before = try detection.baseline()
        #expect(before.atHome.contains(first) && before.trips.contains(elsewhere))
        #expect(try detection.difference(after: .hoursLater(5), from: before).isEmpty)
    }

    /// A photo at the new home in the evening, and after midnight the last one at the old home, three weeks before the next days at the new
    /// one: the evening is one of the journey. Five hours later both are of one day, the day of the move, and it is at home. The day
    /// elsewhere after it is away from home on both sides, but the photo it goes on from is another one, so its first counts as changed.
    @Test func aPhotoBetweenTwoTripsIsAtHomeOnOneSideOnly() throws {
        var builder = LibraryBuilder()
        builder.daily(from: "2012-06-01", to: "2012-11-05", at: Self.old, perDay: 1, everyNthDay: 5)
        builder.daily(from: "2012-11-09", to: "2012-11-11", at: GeoCoordinate(latitude: -38, longitude: -35), perDay: 3)
        let between = builder.photo(at: Fixture.date("2012-11-11 20:00"), Self.next, jitterMeters: 0)
        builder.photo(at: Fixture.date("2012-11-12 00:30"), Self.old, jitterMeters: 0)
        let elsewhere = Self.elsewhere(on: 14, in: &builder)
        builder.daily(from: "2012-12-03", to: "2013-04-01", at: Self.next, perDay: 1, everyNthDay: 5)
        let detection = SelfCheckDetection(assets: builder.assets, calendar: Fixture.calendar), before = try detection.baseline()
        #expect(!before.atHome.contains(between) && before.trips.contains { $0.contains(between) })
        #expect(detection.photosWithAnotherHome(after: .hoursLater(5)) == [between, try #require(elsewhere.min())])
        let found = try detection.difference(after: .hoursLater(5), from: before, homeMayChange: true)
        #expect(found.isEmpty && found.byHome > 0, "\(found)")
    }

    private static let old = GeoCoordinate(latitude: -1.1, longitude: -71.3), next = GeoCoordinate(latitude: -14.1, longitude: -60.2)

    /// A day of November elsewhere, six photos.
    private static func elsewhere(on day: Int, in builder: inout LibraryBuilder) -> Set<AssetID> {
        Set((12...17).map { hour in
            builder.photo(at: Fixture.date("2012-11-\(day) \(hour):00"), GeoCoordinate(latitude: -16, longitude: -50), jitterMeters: 0)
        })
    }

    private static let berlinCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin") ?? .gmt
        return calendar
    }()

    private static func berlin(_ text: String) -> Date { Fixture.date(text).addingTimeInterval(-7_200) }
}
