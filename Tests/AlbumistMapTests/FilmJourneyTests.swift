import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// The new film of a real trip (E30-42, `FilmJourney`): the trip's places, the photos the film may show at each, the
/// direction for them and what the app loads. Test data only (the places of Tuscany are public towns).
@Suite("Trip film: the new film of a trip")
struct FilmJourneyTests {
    static let noon = Date(timeIntervalSince1970: 1_757_678_400)

    /// `count` photos at `place` on day `day`, `minutes` apart, the best `beauty`, keywords in three groups by turns.
    static func facts(_ id: String, _ count: Int, at place: GeoCoordinate, day: Int, trip: AlbumistID, beauty: Double? = 0.4,
                      favorites: Int = 0, minutes: Double = 20, screenshots: Bool = false) -> [AssetFacts] {
        (0..<count).map { index in
            let taken = noon.addingTimeInterval(Double(day) * 86_400 + Double(index) * minutes * 60)
            let asset = AssetSnapshot(id: AssetID("\(id)-\(index)"), subtypes: screenshots ? [.screenshot] : [], creationDate: taken,
                                      location: place, pixelWidth: index % 2 == 0 ? 4032 : 3024, pixelHeight: index % 2 == 0 ? 3024 : 4032,
                                      isFavorite: index < favorites)
            var fact = AssetFacts(asset: asset, tripID: trip, keywords: ["motif\(index % 3)", "kind\(index % 3)"], contentKnown: true)
            fact.aestheticsScore = beauty.map { index == 0 ? $0 : min($0, 0.1) }
            return fact
        }
    }

    static let tuscany = TripFlightCruiseTests.tuscany.map(\.coordinate)

    @Test("Places with photos land; a place of screenshots only lies on the line; two photos only where both are good")
    func placesAndPhotos() throws {
        var geometry = PlaybackFixture.geometry((0..<4).map { (Self.tuscany[$0], $0) })
        let id = geometry.id
        var facts = Self.facts("a", 12, at: Self.tuscany[0], day: 0, trip: id)
        facts += Self.facts("b", 5, at: Self.tuscany[1], day: 1, trip: id, screenshots: true)
        facts += Self.facts("c", 30, at: Self.tuscany[2], day: 2, trip: id, beauty: 0.6)
        facts += Self.facts("d", 20, at: Self.tuscany[3], day: 3, trip: id, beauty: -0.4)
        // The trip's days as the map counts them: day 2 the busiest, at Ripa d'Orcia's place.
        geometry.dayCounts = [12, 0, 30, 20].enumerated().map { day, photos in
            TripDay(day: LocalDay(dayNumber: PlaybackFixture.firstDay.dayNumber + day), photoCount: photos, placeIndex: day)
        }
        let photos = TripPhotos.collect(geometry: geometry, facts: facts, looks: true)
        let journey = FilmJourney(geometry: geometry, photos: photos, choices: 3)
        #expect(journey.places.count == 4)
        // The screenshots' place never lands (A70): it lies on the line from the first to the third.
        #expect(journey.direction.stops == [0, 2, 3] && journey.direction.passing.isEmpty)
        #expect(journey.vias(geometry: geometry) == [[Self.tuscany[1]], []])
        #expect(journey.direction.placeCount == 4 && journey.stations.map(\.mainPlaceIndex) == [0, 2, 3])
        // What the film loads: each stop's best three, never a screenshot.
        #expect(journey.best.map(\.count) == [3, 3, 3])
        #expect(journey.best.joined().allSatisfy { !$0.rawValue.hasPrefix("b-") })
        // Two photos only at the main stops (the two with the most photos) where both are good: the fourth place's best is
        // not (beauty -0.4), so only the third place shows two.
        #expect(Set(journey.pairs.keys) == [1] && Set(journey.seconds.keys) == [1])
        // Its best photo (landscape) and the next one 20 minutes later with other motifs (portrait).
        #expect(journey.pairs[1] == PhotoPair(first: 4032.0 / 3024, second: 3024.0 / 4032) && journey.seconds[1] == AssetID("c-1"))
        for (stop, second) in journey.seconds {
            #expect(journey.best[stop].contains(second) && journey.best[stop].first != second)
        }
        // The busiest day was at the third place, which lands: the second stop.
        #expect(journey.direction.busiestDay == 30 && journey.direction.busiestStop == 1)
        #expect(journey.direction.mostPhotos == 1)
    }

    @Test("There and back: both visits land, and the busiest day at the place visited twice names no stop")
    func thereAndBack() {
        var geometry = PlaybackFixture.geometry([(Self.tuscany[0], 0), (Self.tuscany[3], 1)])
        // Back at the first place on day 2: the same place, a second visit.
        let back = LocalDay(dayNumber: PlaybackFixture.firstDay.dayNumber + 2)
        let arrival = Date(timeIntervalSince1970: Double(back.dayNumber) * 86_400 + 9 * 3_600)
        geometry.route.append(RoutePoint(placeIndex: 0, arrival: arrival, departure: arrival.addingTimeInterval(1_800), day: back))
        geometry.places[0].days.append(back)
        geometry.dayCounts = [(0, 10), (1, 12), (2, 40)].map { day, photos in
            TripDay(day: LocalDay(dayNumber: PlaybackFixture.firstDay.dayNumber + day), photoCount: photos, placeIndex: day == 1 ? 1 : 0)
        }
        let id = geometry.id
        let facts = Self.facts("a", 10, at: Self.tuscany[0], day: 0, trip: id) + Self.facts("b", 12, at: Self.tuscany[3], day: 1, trip: id)
            + Self.facts("a2", 40, at: Self.tuscany[0], day: 2, trip: id)
        let journey = FilmJourney(geometry: geometry, photos: TripPhotos.collect(geometry: geometry, facts: facts, looks: true), choices: 3)
        #expect(journey.places.map(\.placeIndices) == [[0], [1], [0]])
        #expect(journey.direction.stops == [0, 1, 2])
        // Which visit the 40 photos belong to is not sure from the places alone: no „Dein längster Tag“ at a stop.
        #expect(journey.direction.busiestDay == 40 && journey.direction.busiestStop == nil)
    }

    @Test("More than fourteen places: none merged, at most six land and four are passed, the rest on the line")
    func manyPlaces() {
        // Twenty places 30 km apart along the Apennines, a day each, each with its own photos.
        var here = Self.tuscany[0], points: [(GeoCoordinate, Int)] = []
        for day in 0..<20 {
            points.append((here, day))
            here = AzimuthalEquidistantProjection(center: here).unproject(x: 30_000 * sin(0.6), y: 30_000 * cos(0.6))
        }
        let geometry = PlaybackFixture.geometry(points)
        let facts = points.enumerated().flatMap { index, point in
            Self.facts("p\(index)", 6 + (index * 7) % 23, at: point.0, day: point.1, trip: geometry.id, favorites: index == 9 ? 3 : 0)
        }
        let journey = FilmJourney(geometry: geometry, photos: TripPhotos.collect(geometry: geometry, facts: facts, looks: true), choices: 3)
        #expect(journey.places.count == 20 && TripFilm(geometry: geometry).stations.count <= TripFilm.maximumStations)
        let direction = journey.direction
        #expect(direction.bigTrip && direction.stops.first == 0 && direction.stops.last == 19)
        #expect(direction.stops.count - direction.passing.count <= FilmChoice.mostLandings && direction.passing.count <= FilmChoice.mostSides)
        #expect(direction.placeCount == 20 && direction.vias.joined().count == 20 - direction.stops.count)
        #expect(journey.best.count == direction.stops.count && journey.vias(geometry: geometry).count == direction.stops.count - 1)
    }
}
