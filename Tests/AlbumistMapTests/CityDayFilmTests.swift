import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Film review 4.12.2026, probe 1 „Ein Tag in deinem Leben“ (A91; Fuchs 4.12.2026, decision 8: no forced camera flights,
/// also trips to one place): a day in one town as a film of about 30 s along the day's time, not its way. The words of the
/// time of day only on known clocks, the map only of the town and with no way between its points, never all photos.
@Suite("City day film („Ein Tag in deinem Leben“)")
struct CityDayFilmTests {
    typealias Photo = CityDayFilm.Photo

    /// Test data, not a real day: a Saturday in Lisbon (18 May 2019, the town's own clock), the six photos the Mac proof
    /// shows (`FilmProofTests.testStadtfilm`) and 35 more of the same day that the film leaves out (41 in all). The places
    /// are public squares and streets of the old town; the times are made up for the test.
    static let lisbon = TimeZone(identifier: "Europe/Lisbon")!
    struct Shot {
        var hour: Int
        var minute: Int
        var rank: Int
        var latitude: Double
        var longitude: Double
    }

    static let shownAt = [
        Shot(hour: 8, minute: 40, rank: 2, latitude: 38.7155, longitude: -9.1442),   // 0 the first photo of the day
        Shot(hour: 9, minute: 25, rank: 4, latitude: 38.7115, longitude: -9.1300),   // 1 an early moment
        Shot(hour: 10, minute: 5, rank: 3, latitude: 38.7108, longitude: -9.1458),   // 2 an early moment
        Shot(hour: 13, minute: 5, rank: 0, latitude: 38.7105, longitude: -9.1380),   // 3 the main photo of the middle of the day
        Shot(hour: 18, minute: 40, rank: 1, latitude: 38.7160, longitude: -9.1315),  // 4 a late photo
        Shot(hour: 19, minute: 15, rank: 5, latitude: 38.7128, longitude: -9.1440),  // 5 a second late photo
    ]

    static func taken(_ hour: Int, _ minute: Int, zone: TimeZone = lisbon) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar.date(from: DateComponents(year: 2019, month: 5, day: 18, hour: hour, minute: minute))!
    }

    /// The 41 photos of the test day; `zone` nil where a test takes the clocks away.
    static func day(zone: TimeZone? = lisbon) -> [Photo] {
        var photos = shownAt.map { Photo(taken: taken($0.hour, $0.minute), zone: zone, location: GeoCoordinate(latitude: $0.latitude, longitude: $0.longitude),
                                         rank: $0.rank) }
        // 35 more, from 8:50 to 21:18, worse in the showing order, at a few spots near the ones above.
        for number in 0..<35 {
            let minutes = 8 * 60 + 50 + number * 22
            let spot = shownAt[number % shownAt.count]
            photos.append(Photo(taken: taken(minutes / 60, minutes % 60), zone: zone,
                                location: GeoCoordinate(latitude: spot.latitude + 0.0012 * Double(number % 3), longitude: spot.longitude),
                                rank: 6 + number))
        }
        return photos
    }

    @Test("The test day: 30 s in the probe's order, six of its 41 photos, each word where its clock says so")
    func theProbesDay() throws {
        let film = try #require(CityDayFilm(photos: Self.day()))
        let scenes = film.scenes.map(\.scene)
        #expect(scenes == [.opening(0), .map, .moments([1, 2], .morning), .moments([3], .midday), .moments([4, 5], .evening), .page([0, 3, 4])])
        #expect(film.scenes.map(\.start) == [0, 3, 6, 12, 18, 24])
        #expect(film.length == 30)
        #expect(film.shown == [0, 1, 2, 3, 4, 5])
        #expect(film.count == 41)
        // The day's hours on its own clock: from 8:40 to the last photo at 21:18.
        let clock = try #require(film.firstClock), last = try #require(film.lastClock)
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        #expect(utc.dateComponents([.hour, .minute], from: clock) == DateComponents(hour: 8, minute: 40))
        #expect(utc.dateComponents([.hour, .minute], from: last) == DateComponents(hour: 21, minute: 18))
    }

    @Test("Without a sure clock the film keeps the day's order and photos but names no time and no hours")
    func noClockNoWords() throws {
        let film = try #require(CityDayFilm(photos: Self.day(zone: nil)))
        let known = try #require(CityDayFilm(photos: Self.day()))
        #expect(film.shown == known.shown)
        #expect(film.scenes.map(\.start) == known.scenes.map(\.start))
        for timed in film.scenes {
            if case .moments(_, let word) = timed.scene { #expect(word == nil) }
        }
        #expect(film.firstClock == nil && film.lastClock == nil)
        // One photo of a moment without its clock takes that moment's word, not the others'.
        var photos = Self.day()
        photos[2].zone = nil
        let one = try #require(CityDayFilm(photos: photos))
        #expect(one.scenes.map(\.scene)[2...4] == [.moments([1, 2], nil), .moments([3], .midday), .moments([4, 5], .evening)])
    }

    @Test("A word only inside its part of the day, and never the same word twice in a row")
    func wordsOnlyWhereTrue() throws {
        var photos = Self.day()
        photos[3].taken = Self.taken(15, 30)
        let afternoon = try #require(CityDayFilm(photos: photos))
        #expect(afternoon.scenes.map(\.scene)[3] == .moments([3], nil))
        photos[3].taken = Self.taken(18, 5)
        photos[4].taken = Self.taken(19, 0)
        photos[5].taken = Self.taken(19, 40)
        let evening = try #require(CityDayFilm(photos: photos))
        let words = evening.scenes.compactMap { timed -> CityDayFilm.Daypart?? in
            if case .moments(_, let word) = timed.scene { return word }
            return nil
        }
        #expect(!zip(words, words.dropFirst()).contains { $0 != nil && $0 == $1 })
        for part in CityDayFilm.Daypart.allCases {
            #expect(part.hours.lowerBound >= 5 && part.hours.upperBound <= 23)
        }
    }

    @Test("The map shows only the town: every point inside, each spot once, never narrower than 1.2 km, no way")
    func theTownsMap() throws {
        let film = try #require(CityDayFilm(photos: Self.day()))
        let region = try #require(film.region)
        #expect(film.points.allSatisfy(region.contains))
        for (number, point) in film.points.enumerated() {
            #expect(!film.points[(number + 1)...].contains { GeoMath.distance($0, point) < CityDayFilm.samePoint })
        }
        #expect(region.latitudeSpan * 111_320 >= CityDayFilm.narrowest - 1)
        // The old town of the test day spans about 1.6 by 0.8 km: the map stays below 3 km, so it shows the town only.
        #expect(region.latitudeSpan * 111_320 < 3_000 && region.longitudeSpan * 111_320 * cos(38.71 * .pi / 180) < 3_000)
        let start = try #require(film.mapStart)
        #expect(abs(start.latitudeSpan / region.latitudeSpan - CityDayFilm.widerStart) < 1e-9)
        // A photo a few metres from another is the same point.
        var photos = Self.day()
        photos.append(Photo(taken: Self.taken(20, 0), zone: Self.lisbon, location: GeoCoordinate(latitude: 38.71552, longitude: -9.14422), rank: 99))
        #expect(try #require(CityDayFilm(photos: photos)).points.count == film.points.count)
    }

    @Test("Never a black moment: a photo, the map or the page always covers the screen, and each change takes one")
    func neverEmpty() throws {
        for calm in [false, true] {
            let film = try #require(CityDayFilm(photos: Self.day(), calm: calm))
            var t = 0.45
            while t <= film.length + 1 {
                let frame = film.frame(at: t)
                let cover = frame.photos.map(\.opacity).reduce(0, +) + frame.map + frame.page
                #expect(cover >= 0.999, "calm \(calm) at \(t): \(cover)")
                t += 0.05
            }
        }
    }

    @Test("Every photo stands whole long enough, the words and the town at least 2 s, the page then stands")
    func readingTimes() throws {
        for calm in [false, true] {
            let film = try #require(CityDayFilm(photos: Self.day(), calm: calm))
            var whole: [Int: Double] = [:], words = 0.0, title = 0.0
            var t = 0.0
            let step = 0.01
            while t <= film.length + 2 {
                let frame = film.frame(at: t)
                for layer in frame.photos where layer.opacity >= 0.999 { whole[layer.photo, default: 0] += step }
                if frame.wordsOpacity >= 0.999 { words += step }
                if frame.title >= 0.999 { title += step }
                t += step
            }
            for photo in [1, 2, 4, 5] { #expect(whole[photo, default: 0] >= 3 - film.change - 0.02, "calm \(calm), photo \(photo)") }
            #expect(whole[3, default: 0] >= 6 - film.change - 0.02)
            #expect(words >= 3 * 4.5, "three words of at least 4.5 s each, calm \(calm)")
            #expect(title >= 4)
            #expect(film.frame(at: film.length + 10).page == 1 && film.frame(at: film.length + 10).pageSettled == 1)
        }
    }

    @Test("The calm version cross-fades: the map stands, no photo rises; the other version changes in 0.4 s")
    func calmVersion() throws {
        let calm = try #require(CityDayFilm(photos: Self.day(), calm: true))
        let moving = try #require(CityDayFilm(photos: Self.day()))
        #expect(calm.change == 0.8 && moving.change == 0.4)
        #expect(calm.mapStart == calm.region)
        var t = 0.0
        while t <= calm.length {
            let frame = calm.frame(at: t)
            #expect(frame.mapSettled == 1 && frame.pageSettled == 1)
            #expect(frame.photos.allSatisfy { $0.rise == 0 })
            t += 0.05
        }
        #expect(moving.frame(at: 3.2).mapSettled < 0.1 && moving.frame(at: 5.5).mapSettled == 1)
        #expect(moving.frame(at: 8.85).photos.contains { $0.photo == 2 && $0.rise > 0 })
        #expect(moving.scenes.map(\.scene) == calm.scenes.map(\.scene))
    }

    @Test("A short visit to one place: a shorter film without empty scenes; no location, no map; fewer than 3 photos, none")
    func smallDays() throws {
        let place = GeoCoordinate(latitude: 38.7105, longitude: -9.1380)
        let visit = [9, 19, 29].map { Photo(taken: Self.taken(14, $0), zone: Self.lisbon, location: place, rank: $0) }
        let short = try #require(CityDayFilm(photos: visit))
        #expect(short.scenes.map(\.scene) == [.opening(0), .map, .moments([1], .midday), .moments([2], nil), .page([0, 1, 2])])
        #expect(short.length == 22)
        #expect(short.points.count == 1)
        let unplaced = try #require(CityDayFilm(photos: Self.day().map { Photo(taken: $0.taken, zone: $0.zone, location: nil, rank: $0.rank) }))
        #expect(unplaced.region == nil && !unplaced.scenes.contains { $0.scene == .map })
        #expect(unplaced.length == 27)
        #expect(CityDayFilm(photos: Array(visit.prefix(2))) == nil)
    }
}
