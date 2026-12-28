import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Rules Fuchs decided for the random libraries (17.12.2026, E30-91; 22.12.2026, E30-106) and the findings of the
/// permanent test about them, each in its smallest library.
@Suite("Trips: decided rules in their smallest case")
struct TripDecidedRulesTests {
    static let home = Fixture.Places.munichHome
    /// Augsburg, 57 km from Munich.
    static let work = GeoCoordinate(latitude: 48.3705, longitude: 10.8978)
    let detector = TripDetector(calendar: Fixture.calendar)

    /// Photos at home from January to June 2025 (1 January is a Wednesday) at 8:00 or, with `evenings`, at 7:00 and 21:00,
    /// and `perDay` photos from 10:00 on at `place` on the days `isThere` names (0 is Monday): the trips and the questions.
    func analysed(perDay: Int, at place: GeoCoordinate, evenings: Bool, on isThere: (_ day: Int, _ weekday: Int) -> Bool) -> (trips: Int, asked: Int) {
        var lib = LibraryBuilder()
        for day in 0..<180 {
            let start = Fixture.date("2025-01-01").addingTimeInterval(Double(day) * 86_400)
            for hour in evenings ? [7, 21] : [8, 8 + 2.0 / 3] { _ = lib.photo(at: start.addingTimeInterval(hour * 3_600), Self.home) }
            guard isThere(day, (day + 2) % 7) else { continue }
            for photo in 0..<perDay { _ = lib.photo(at: start.addingTimeInterval(Double(10 + photo) * 3_600), place) }
        }
        let analysis = detector.analyse(in: lib.assets)
        return (analysis.trips.count, RecurringPlaceReport(analysis, trips: analysis.trips, answers: .init()).candidates.count)
    }

    func asked(perDay: Int, on isThere: (_ day: Int, _ weekday: Int) -> Bool) -> Int {
        analysed(perDay: perDay, at: Self.work, evenings: false, on: isThere).asked
    }

    /// R7: „Du pendelst täglich zur Arbeit an denselben Ort … keine Frage“, however many photos a day.
    @Test(arguments: [5, 6, 8])
    func noQuestionAboutACommute(perDay: Int) {
        #expect(asked(perDay: perDay) { _, weekday in weekday < 5 } == 0)
        #expect(asked(perDay: perDay) { _, weekday in weekday < 3 } == 0)
    }

    /// The same for a few weeks only, where the place is no everyday place and each day there is a trip: only the rule about
    /// commuting keeps the question away. With one day less a week it is asked.
    @Test func noQuestionAboutAFewWeeksOfCommuting() {
        let threeWeeks = analysed(perDay: 6, at: Self.work, evenings: true) { day, weekday in weekday < 5 && (40..<61).contains(day) }
        #expect(threeWeeks == (15, 0))
        let threeDays = analysed(perDay: 6, at: Self.work, evenings: true) { day, weekday in weekday < 3 && (40..<82).contains(day) }
        #expect(threeDays == (18, 0))
        let twoDays = analysed(perDay: 6, at: Self.work, evenings: true) { day, weekday in weekday < 2 && (40..<82).contains(day) }
        #expect(twoDays == (12, 1))
    }

    /// Not a commute: every Saturday at the lake, also with one week of holidays with four days there; every other
    /// weekend at the parents'.
    @Test func theQuestionStaysForPlacesOneGoesToForPleasure() {
        #expect(asked(perDay: 6) { _, weekday in weekday == 5 } == 1)
        #expect(asked(perDay: 6) { day, weekday in weekday == 5 || (100..<104).contains(day) } == 1)
        #expect(asked(perDay: 6) { day, weekday in weekday >= 5 && (day + 2) / 7 % 2 == 0 } == 1)
    }

    /// Z348: one town is one stop wherever it lies. The stops were squares of 25 km, so a town at the corner of four of them
    /// was three or four stops and its trip a „Roadtrip“ („Westkap-Roadtrip“ instead of „Kapstadt“).
    @Test(arguments: [("Kapstadt", -33.9249, 18.4241), ("Maastricht", 50.8514, 5.6910), ("Rom", 41.9028, 12.4964)])
    func aTownIsOneStopWhereverItLies(town: String, latitude: Double, longitude: Double) {
        // Four evenings five kilometres north, east, south and west of the middle, on every spot of a 25-km square.
        for north in stride(from: 0.0, to: 0.24, by: 0.04) {
            for east in stride(from: 0.0, to: 0.24, by: 0.04) {
                let middle = GeoCoordinate(latitude: latitude + north, longitude: longitude + east)
                let photos = (0..<4).map { evening in
                    (date: Fixture.date("2025-05-10 20:00").addingTimeInterval(Double(evening) * 86_400),
                     place: Self.moved(middle, north: [5, 0, -5, 0][evening], east: [0, 5, 0, -5][evening]))
                }
                let (kind, stops) = TripDetector.classify(dates: photos.map(\.date), coordinates: photos.map(\.place), calendar: Fixture.calendar)
                #expect(stops == 1 && kind != .roadTrip, "\(town) \(north) \(east): \(kind), \(stops) stops")
            }
        }
    }

    /// Four towns 60 km apart, a night each, are still a road trip.
    @Test func aRoadTripStaysOne() {
        let start = GeoCoordinate(latitude: 43.0, longitude: 11.0)
        let photos = (0..<4).map { day in
            (Fixture.date("2025-05-10 20:00").addingTimeInterval(Double(day) * 86_400), Self.moved(start, north: Double(day) * 60, east: 0))
        }
        let (kind, stops) = TripDetector.classify(dates: photos.map(\.0), coordinates: photos.map(\.1), calendar: Fixture.calendar)
        #expect(kind == .roadTrip && stops == 4)
    }

    /// A life on the road is one trip however many photos it has (E30-106 rule 1), and finding it takes time in step with
    /// them: every photo copied the whole trip so far, 53 s for 50,000 (second check of 22.12.2026, M2). The same days with
    /// more photos a day, because the destinations of a stay compare each of its days with each (`RecurringPlaces.places`).
    /// The time this thread works, not the clock on the wall: beside 3,000 other tests that one also counts the waiting for a
    /// core, 0.42 s to 4.03 s once (Z544).
    @Test func aLifeOnTheRoadTakesTimeInStepWithItsPhotos() {
        func seconds(perDay: Int) -> Double {
            var lib = LibraryBuilder()
            let start = Fixture.date("2015-01-01 09:00")
            for photo in 0..<500 * perDay {
                let day = photo / perDay
                let place = GeoCoordinate(latitude: 40 + Double(day % 40) * 0.4, longitude: Double(day / 40 % 5) * 0.6)
                _ = lib.photo(at: start.addingTimeInterval(Double(day) * 86_400 + Double(photo % perDay) * 300), place)
            }
            let noHome = HomeSettings().withoutHome(date: start), begin = Self.threadSeconds()
            let trips = detector.analyse(in: lib.assets, home: noHome).trips
            let seconds = Self.threadSeconds() - begin
            #expect(trips.count == 1 && trips.first?.geotaggedAssetIDs.count == 500 * perDay)
            return seconds
        }
        // Four times the photos took fourteen times as long.
        let short = seconds(perDay: 20), long = seconds(perDay: 80)
        print("LIFE_ON_THE_ROAD \(short) s for 10,000 photos, \(long) s for 40,000")
        #expect(long < short * 8, "\(short) s for 10,000 photos, \(long) s for 40,000")
    }

    /// CPU time the calling thread has used; `analyse` runs on one thread.
    static func threadSeconds() -> Double {
        var time = timespec()
        clock_gettime(CLOCK_THREAD_CPUTIME_ID, &time)
        return Double(time.tv_sec) + Double(time.tv_nsec) / 1_000_000_000
    }

    static func moved(_ place: GeoCoordinate, north: Double, east: Double) -> GeoCoordinate {
        GeoCoordinate(latitude: place.latitude + north / 111.2,
                      longitude: place.longitude + east / (111.2 * cos(place.latitude * .pi / 180)))
    }

    /// Z379: a visit is a trip as a whole or not at all. Whether the second home counted as home was decided day by day, so
    /// a visit could lose its last day. Two homes 400 km apart, the second one every other weekend from Friday to Sunday,
    /// and more or fewer days with photos at the first (`every`): somewhere the second holds just a quarter of the days.
    @Test(arguments: [1, 2, 3, 4], [0, 1, 2])
    func aVisitIsATripAsAWholeOrNotAtAll(every: Int, change: Int) {
        let second = Self.moved(Self.home, north: 400, east: 0)
        var lib = LibraryBuilder()
        var visits: [[AssetID]] = []
        for day in 0..<540 {
            let start = Fixture.date("2024-01-01").addingTimeInterval(Double(day) * 86_400)
            if day % 14 >= 11 {
                if day % 14 == 11 { visits.append([]) }
                for photo in 0..<4 {
                    visits[visits.count - 1].append(lib.photo(at: start.addingTimeInterval(Double(10 + photo * 2) * 3_600), second))
                }
            } else if day % (day < 270 ? every : every + change) == 0 {
                _ = lib.photo(at: start.addingTimeInterval(19 * 3_600), Self.home)
            }
        }
        let onTrips = Set(detector.detect(in: lib.assets).flatMap(\.geotaggedAssetIDs))
        for (index, visit) in visits.enumerated() {
            let there = visit.filter(onTrips.contains).count
            #expect(there == 0 || there == visit.count, "visit \(index): \(there) of \(visit.count)")
        }
    }
}
