import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap
import AlbumistTestSupport

/// Faults a trip of everyday life can meet, found by the code check of 31.12.2026 (A288; findings Z819 to Z823 and Z834): each was red before.
@Suite("Trip film: what everyday trips showed wrong")
struct FilmEverydayTests {
    typealias Places = MapFixture.Places

    /// What the app does before a film: the trip's photos with their looks and places.
    struct Made {
        let geometry: TripGeometry, photos: TripPhotos, facts: [AssetFacts]
    }

    static func film(_ facts: [AssetFacts]) -> Made {
        let own = MapFixture.members(facts, of: AlbumistID("trip")), geometry = TripGeometryTests.build(facts)
        var photos = TripPhotos.collect(geometry: geometry, ownFacts: own, looks: true)
        photos.locations = TripPhotos.locations(of: own, drawn: DrawnPhotos())
        return Made(geometry: geometry, photos: photos, facts: own)
    }

    // MARK: Whether there is a film (Z819)

    /// Mornings at the hotel, afternoons at one other place, for `days` days.
    static func commuting(days: Int, kilometres: Double) -> [AssetFacts] {
        let hotel = MapFixture.at(46.5, 11.3), other = TripGeometryTests.offset(hotel, east: kilometres * 1_000)
        return (0..<days).flatMap { index -> [AssetFacts] in
            let day = String(format: "2026-02-%02d", index + 1)
            return MapFixture.burst("m\(index)", count: 4, at: hotel, day: day, hour: 8, country: "IT", town: "Adorf", timeZone: "UTC")
                + MapFixture.burst("a\(index)", count: 4, at: other, day: day, hour: 14, country: "IT", town: "Bdorf", timeZone: "UTC")
        }
    }

    @Test("A holiday between the hotel and one other place has a film however many days it lasts", arguments: [7, 8, 14], [12.0, 30, 120])
    func hotelAndOnePlace(days: Int, kilometres: Double) {
        let made = Self.film(Self.commuting(days: days, kilometres: kilometres)), geometry = made.geometry
        let film = TripFilm(geometry: geometry, ownFacts: made.facts)
        #expect(film.kind == .film)
        #expect(FilmJourney(geometry: geometry, photos: made.photos, choices: 3).stations.count >= 2)
        // The list under the button still has at most fourteen.
        #expect(film.stations.count <= TripFilm.maximumStations)
    }

    @Test("Without a second place there is still none, however long it lasts")
    func onePlace() {
        let facts = Self.commuting(days: 14, kilometres: 3)
        #expect(TripFilm(geometry: TripGeometryTests.build(facts), ownFacts: MapFixture.members(facts, of: AlbumistID("trip"))).kind == .photoStory)
    }

    // MARK: Which visit a photo belongs to (Z820)

    /// Three photos an hour from `hour` on at one place; the visit whose photos are `liked` has the better ones.
    static func three(_ prefix: String, _ hour: Int, at place: GeoCoordinate, liked: Bool, day: String = "2026-10-15") -> [AssetFacts] {
        (0..<3).map { index in
            let taken = MapFixture.date(day).addingTimeInterval(Double(hour) * 3_600 + Double(index) * 300)
            var fact = MapFixture.photo("\(prefix)-\(index)", at: taken, place, country: "DE", town: prefix == "b" ? "Bdorf" : "Adorf", timeZone: "UTC",
                                        favorite: liked)
            (fact.keywords, fact.aestheticsScore) = (["motif\(index)", "kind\(index)"], 0.4)
            return fact
        }
    }

    @Test("Back at the same place after an outing of a few hours: the first stop has the photos from before it, the last those from after",
          arguments: [(14, 19), (9, 13), (8, 20)], [true, false])
    func backTheSameDay(hours: (Int, Int), laterIsBetter: Bool) throws {
        let place = MapFixture.at(48, 11), outing = TripGeometryTests.offset(place, east: 30_000)
        let facts = Self.three("before", hours.0, at: place, liked: !laterIsBetter) + Self.three("b", (hours.0 + hours.1) / 2, at: outing, liked: false)
            + Self.three("after", hours.1, at: place, liked: laterIsBetter)
        let made = Self.film(facts)
        let journey = FilmJourney(geometry: made.geometry, photos: made.photos, choices: 3)
        #expect(journey.stations.map(\.mainPlaceIndex).count == 3)
        let first = try #require(journey.best.first), last = try #require(journey.best.last)
        #expect(first.count == 3 && first.allSatisfy { $0.rawValue.hasPrefix("before") }, "\(first)")
        #expect(last.count == 3 && last.allSatisfy { $0.rawValue.hasPrefix("after") }, "\(last)")
        // The map's light too.
        let moments = journey.stopMoments.compactMap { $0 }
        #expect(moments.count == 3 && zip(moments, moments.dropFirst()).allSatisfy { $0 < $1 }, "\(moments)")
    }

    @Test("Visits whose times touch or lie in each other keep their own photos")
    func windowsThatTouch() {
        let start = MapFixture.date("2026-10-15"), ids = (0..<24).map { AssetID("h\($0)") }
        let looks = Dictionary(uniqueKeysWithValues: ids.indices.map {
            (ids[$0], PhotoPair.Look(taken: start.addingTimeInterval(Double($0) * 3_600), keywords: [], aspect: 1.33, beauty: 0.5))
        })
        func visit(_ place: Int, _ from: Int, _ to: Int) -> FilmRoundTrip.StationVisit {
            let station = TripFilmStation(coordinate: Places.tokyo, placeIndices: [place], mainPlaceIndex: place, photoCount: 3)
            return .init(station: station, window: start.addingTimeInterval(Double(from) * 3_600)...start.addingTimeInterval(Double(to) * 3_600))
        }
        func hours(_ visits: [FilmRoundTrip.StationVisit]) -> [ClosedRange<Int>?] {
            FilmRoundTrip.scopedPhotos(visits: visits, baseShown: visits.map { _ in ids }, looks: looks).map { shown in
                let found = shown.compactMap { ids.firstIndex(of: $0) }
                return found.min().flatMap { low in found.max().map { low...$0 } }
            }
        }
        // Half way between them; beyond its first and last visit a place still has its six hours.
        #expect(hours([visit(0, 8, 9), visit(1, 11, 11), visit(0, 13, 14)]) == [2...11, 0...23, 11...20])
        // One that begins before the other has ended loses nothing of its own.
        #expect(hours([visit(0, 8, 12), visit(1, 9, 9), visit(0, 11, 14)]) == [2...18, 0...23, 5...20])
        // With a day between them it is as before.
        #expect(hours([visit(0, 0, 1), visit(1, 9, 9), visit(0, 22, 23)]) == [0...7, 0...23, 16...23])
    }

    // MARK: The last picture (Z821)

    static func last(_ points: [GeoCoordinate], roads: [[GeoCoordinate]]) -> (finale: TripFlight.Finale, seen: [(x: Double, y: Double)?]) {
        let route = FilmRoute(points, roads: roads), lens = FilmLens.phone
        let finale = TripFlight.finaleView(stops: points.map { TripFlight.Stop(coordinate: $0) }, home: nil, lens: lens, vias: route.legs.flatMap(\.spread))
        let camera = TripFlight.camera(looking: finale.target, height: 0, distance: finale.distance, pitch: finale.pitch, heading: 0)
        return (finale, points.map { lens.project($0, camera: camera) })
    }

    /// A latitude and three places on it, a road between the first two.
    static let withRoad: [(latitude: Double, longitudes: [Double])] = [
        (21.5, [39.2, 39.6, 101.4]), (46.0, [10.0, 10.65, 20.65]), (46.0, [10.0, 10.65, 40.65]), (30.0, [0.0, 0.5, 80.5]), (46.0, [10.0, 10.65, -3.0])
    ]

    @Test("A stretch by road moves the last picture of the trip not at all", arguments: withRoad)
    func roadsDoNotPull(latitude: Double, longitudes: [Double]) throws {
        let points = longitudes.map { GeoCoordinate(latitude: latitude, longitude: $0) }, lens = FilmLens.phone
        let plain = Self.last(points, roads: []), road = Self.last(points, roads: [[points[0], points[1]], []])
        for spot in road.seen {
            let at = try #require(spot, "a stop lies behind the Earth")
            #expect(at.x >= 0 && at.x <= lens.width && at.y >= 0 && at.y <= lens.height, "a stop at \(at) of \(lens.width) x \(lens.height)")
        }
        #expect(abs(road.finale.distance / plain.finale.distance - 1) < 0.02, "\(road.finale.distance) instead of \(plain.finale.distance) m")
        #expect(road.finale.fits == plain.finale.fits)
    }

    @Test("Two places near each other and a last one far round the globe: the last picture shows that one, with a road and without", arguments: [
        GeoCoordinate(latitude: -41.3, longitude: 174.8), GeoCoordinate(latitude: 35.7, longitude: 139.7), GeoCoordinate(latitude: -33.9, longitude: 151.2)
    ], [true, false])
    func turnsToTheLast(last: GeoCoordinate, hasRoad: Bool) throws {
        let points = [GeoCoordinate(latitude: 40.4, longitude: -3.7), GeoCoordinate(latitude: 41, longitude: -4.1), last]
        let road = Self.last(points, roads: hasRoad ? [[points[0], points[1]], []] : [])
        #expect(!road.finale.fits)
        let end = try #require(road.seen[2])
        #expect(end.x >= 0 && end.x <= FilmLens.phone.width && end.y >= 0 && end.y <= FilmLens.phone.height, "\(end)")
    }

    // MARK: The order of the places (Z834)

    @Test("Over the date line the film goes the way the trip went")
    func overTheDateLine() {
        let tokyo = MapFixture.burst("tokyo", count: 4, at: Places.tokyo, day: "2023-06-14", hour: 23, country: "JP", town: "Tokyo", timeZone: "Asia/Tokyo")
        let honolulu = MapFixture.burst("honolulu", count: 4, at: Places.honolulu, day: "2023-06-15", hour: 6, country: "US", town: "Honolulu",
                                        timeZone: "Pacific/Honolulu")
        let made = Self.film(honolulu + tokyo), geometry = made.geometry
        let journey = FilmJourney(geometry: geometry, photos: made.photos, choices: 3)
        #expect(geometry.route.map(\.placeIndex) == [0, 1])
        #expect(journey.stations.map(\.mainPlaceIndex) == [0, 1])
        #expect(TripFilm(geometry: geometry).stations.map(\.mainPlaceIndex) == [0, 1])
        // Each keeps the day the calendar there said.
        #expect(journey.stations.map(\.firstDay) == geometry.route.map(\.day))
    }

    @Test("Half a year by turns at two places: every photo is with its place at once")
    func manyVisits() {
        let visits = 400, all = (0..<2).map { place in (0..<10_000).map { AssetID("p\(place)-\($0)") } }
        let photos = TripPhotos(all: all[0] + all[1], byPlace: all, film: all[0] + all[1])
        var taken: [[AssetID]] = []
        let took = ContinuousClock().measure { taken = photos.taken(ofStations: (0..<visits).map { [$0 % 2] }) }
        #expect(taken.count == visits && taken[0] == all[0] && taken[1] == all[1] && taken[visits - 1] == all[1])
        #expect(TimingLimit.holds(took, under: .seconds(4), "a trip's photos at \(visits) visits"))
    }

    // MARK: The album (Z823)

    @Test("The line runs over the page only where the country is: without one the open page stays calm", arguments: [TravelBookScore.Version.short, .long])
    func noLineWithoutACountry(version: TravelBookScore.Version) {
        var opening = TravelBookPictureTests.opening(version, landing: .middle)
        let score = opening.score, times = stride(from: score.rises, through: score.rises + 9 / score.pace, by: 0.05)
        func drawn(_ opening: TravelBookOpening) -> [Float] {
            times.map { opening.frame(at: $0, clock: TravelBookClock(score: score), aspect: 402.0 / 874).values.way.x }
        }
        #expect(opening.country != nil && drawn(opening).max() ?? 0 > 1, "with the country the whole line comes")
        opening.country = nil
        #expect(drawn(opening).allSatisfy { $0 == 0 })
    }
}
