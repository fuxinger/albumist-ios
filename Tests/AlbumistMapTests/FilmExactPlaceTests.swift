import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap
import AlbumistTestSupport

/// The new film lands exactly where a stop's best photo was taken, asks Apple for „Umsehen“ there and leads its line over
/// the photos between two stops: only over photos the map draws (`DrawnPhotos`), so never near today's home or at a photo
/// out of the plane window, and never farther from the stop it names than `FilmJourney.leadReach` (second check of the
/// film update, 22.12.2026, S1 and M1: no test took this way).
@Suite("Trip film: exact landings")
struct FilmExactPlaceTests {
    typealias World = MapSummaryTests.World

    /// A trip's film as the app makes it from the map's work (`WorldMapData.lookedPhotos`, `FilmRequest(journey:)`).
    struct Film {
        let geometry: TripGeometry
        let photos: TripPhotos
        let journey: FilmJourney
        let stops: [TripFlight.Stop]
        /// Its line between the stops (`FilmJourneyProfile.vias`), by leg.
        let vias: [[GeoCoordinate]]
        var line: [GeoCoordinate] { vias.flatMap { $0 } }

        init(geometry: TripGeometry, ownFacts: [AssetFacts], drawn: DrawnPhotos) {
            self.geometry = geometry
            var photos = TripPhotos.collect(geometry: geometry, ownFacts: ownFacts)
            photos.locations = TripPhotos.locations(of: ownFacts, drawn: drawn)
            photos.looks = TripPhotos.looks(of: ownFacts)
            self.photos = photos
            journey = FilmJourney(geometry: geometry, photos: photos, choices: 3)
            stops = TripFlight.stops(of: journey.stations, geometry: geometry, leadCoordinates: journey.leadCoordinates)
            vias = journey.routeWaypoints(geometry: geometry, photos: photos)
        }

        init(_ id: AlbumistID, of input: MapInput) throws {
            let made = MapSummary.make(input)
            self.init(geometry: try #require(made.summary.trip(id)).geometry, ownFacts: input.facts.filter { $0.tripID == id }, drawn: made.drawn)
        }

        /// Every point the film flies to or draws.
        var points: [GeoCoordinate] { stops.flatMap { [$0.coordinate, $0.focusCoordinate] } + line }
        /// How far each stop's exact landing lies from the stop.
        var asides: [Double] { stops.map { GeoMath.distance($0.focusCoordinate, $0.coordinate) } }
    }

    /// S1: in October 2023 a trip through Bavaria with a visit to the flat the user moves into in 2024, its photo a
    /// favourite. The map draws nothing within the rounding of today's home; the film flew to 14 m from the flat, and its
    /// line ran there too.
    @Test func theFilmStaysAwayFromTodaysHomeVisitedBeforeMovingIn() throws {
        var world = World(homeUntil2024: World.hamburg)
        let id = AlbumistID("bavaria"), flat = World.home
        var photos = MapFixture.burst("nue", count: 10, at: MapFixture.at(49.4521, 11.0767), day: "2023-10-13", country: "DE", town: "Nürnberg")
        photos += MapFixture.burst("kel", count: 8, at: MapFixture.at(48.9180, 11.8720), day: "2023-10-14", hour: 9, country: "DE", town: "Kelheim")
        var visit = MapFixture.burst("flat", count: 4, at: flat, day: "2023-10-14", hour: 15, jitterMeters: 30, country: "DE", town: "Regensburg")
        visit[0].asset.isFavorite = true
        photos += visit
        photos += MapFixture.burst("pas", count: 10, at: World.passau, day: "2023-10-15", country: "DE", town: "Passau")
        let members = MapFixture.members(photos, of: id)
        world.facts += members
        world.trips.append(MapFixture.trip(id, members))

        let film = try Film(id, of: world.input())
        // The case itself: the favourite of the flat leads the stop at Kelheim, and its photos lie between two stops.
        #expect(film.stops.count == 3 && film.journey.best[1].first == visit[0].id)
        #expect(film.photos.locations.count == 28 && visit.allSatisfy { film.photos.locations[$0.id] == nil })
        for point in film.points { #expect(GeoMath.distance(point, flat) > MapHome.maximumRoundingMeters, "\(point)") }
        // The other stops still land exactly at their best photo.
        #expect(film.stops[0].focusCoordinate == film.photos.locations[film.journey.best[0][0]])
        #expect(film.stops[2].focusCoordinate == film.photos.locations[film.journey.best[2][0]])
        // „Kein Zuhause“: there is no home to keep away from, on the map as in the film.
        let without = try Film(id, of: world.input(settings: HomeSettings(mode: .none), detected: nil))
        #expect(visit.allSatisfy { without.photos.locations[$0.id] != nil })
    }

    /// M1: two photos out of the plane window are favourites. They still show at the place nearest to them, but the film
    /// lands at its stop, not 1,563 km beside Vík under the name of Vík, and draws no line over them.
    @Test func aPhotoOutOfThePlaneWindowIsNoPlaceToLand() throws {
        var world = World()
        let favourites: Set<AssetID> = ["window-1", "window-3"]
        for index in world.facts.indices where favourites.contains(world.facts[index].id) { world.facts[index].asset.isFavorite = true }
        let film = try Film(World.iceland, of: world.input())
        #expect(film.journey.best.contains { favourites.contains($0.first ?? "") })
        #expect(film.photos.locations.keys.allSatisfy { !World.window.contains($0) })
        #expect(film.asides.allSatisfy { $0 <= FilmJourney.leadReach }, "\(film.asides)")
        for point in film.points { #expect(point.latitude > 63 && point.longitude < -13, "not in Iceland: \(point)") }
    }

    /// The film lands exactly at the photo that leads a stop up to `leadReach` away (a beach outside the town), at the next
    /// best one where the first was taken farther away (a stop on the road, however near the next place is), and at the stop
    /// itself where none was taken near it.
    @Test func aPhotoFarFromItsStopIsNoPlaceToLand() throws {
        let places = [MapFixture.Places.lisbon, MapFixture.Places.porto, MapFixture.Places.rome]
        let geometry = PlaybackFixture.geometry((0..<3).map { (places[$0], $0) })
        func beside(_ place: GeoCoordinate, _ meters: Double) -> GeoCoordinate {
            AzimuthalEquidistantProjection(center: place).unproject(x: meters * sin(0.4), y: meters * cos(0.4))
        }
        let away: [[Double]] = [[4_000, 0, 0, 0], [25_000, 800, 0, 0], [9_000, 7_000, 25_000]]
        var facts: [AssetFacts] = []
        for (place, meters) in away.enumerated() {
            var photos = FilmJourneyTests.facts("p\(place)", meters.count, at: places[place], day: place, trip: geometry.id, favorites: 1)
            for (index, distance) in meters.enumerated() {
                photos[index].asset.location = beside(places[place], distance)
                photos[index].aestheticsScore = 0.8 - Double(index) * 0.1
            }
            facts += photos
        }
        let film = Film(geometry: geometry, ownFacts: facts, drawn: DrawnPhotos())
        // Each photo is at the place it was made for, the best first.
        #expect(film.journey.best.map { $0.map(\.rawValue) } == [["p0-0", "p0-1", "p0-2"], ["p1-0", "p1-1", "p1-2"], ["p2-0", "p2-1", "p2-2"]])
        #expect(film.asides.map { ($0 / 10).rounded() * 10 } == [4_000, 800, 0])
        #expect(film.journey.leadCoordinates == [facts[0], facts[5]].map { $0.asset.location } + [places[2]])
    }

    /// Over a whole library with a move, flights, layovers and photos on the road: the film knows the place of exactly the
    /// photos the map draws, each trip, and lands at none far from its stop or near today's home.
    @Test func everyFilmOfALibraryLandsWhereTheMapDraws() throws {
        var library = MapLibrary(count: 12_000)
        for index in library.facts.indices where index % 20 == 0 { library.facts[index].asset.isFavorite = true }
        let input = MapInput(facts: library.facts, trips: library.trips, homeSettings: library.homeSettings,
                             detectedHome: DetectedHome(center: MapFixture.Places.regensburg, since: MapLibrary.movedOn, photoDays: 400),
                             calendar: MapFixture.calendar, now: MapFixture.date("2026-11-20"))
        let home = try #require(MapSummary.exactHomeToday(input))
        let made = MapSummary.make(input)
        #expect(made.summary == MapSummary.build(input))
        let factsByTrip = Dictionary(grouping: input.facts.filter { $0.tripID != nil }) { $0.tripID! }
        var landings = 0, exact = 0, leftOut = 0, roads = 0
        for trip in made.summary.trips {
            let own = factsByTrip[trip.id] ?? []
            let film = Film(geometry: trip.geometry, ownFacts: own, drawn: made.drawn)
            leftOut += own.count { $0.asset.usableLocation != nil && film.photos.locations[$0.id] == nil }
            #expect(film.photos.locations.count == trip.geometry.dayCounts.reduce(0) { $0 + $1.photoCount }, "\(trip.id)")
            #expect(film.asides.allSatisfy { $0 <= FilmJourney.leadReach }, "\(trip.id): \(film.asides)")
            #expect(film.points.allSatisfy { GeoMath.distance($0, home) > MapHome.maximumRoundingMeters }, "\(trip.id)")
            // Nor does Apple's map hear of a place near a home when the film asks for the roads (`FilmRoads`).
            let asks = FilmRoadAsk.all(film.stops, vias: film.vias, home: trip.home?.coordinate)
            for end in asks.flatMap({ [$0.from, $0.to] }) {
                #expect(GeoMath.distance(end, home) > MapHome.maximumRoundingMeters, "\(trip.id)")
                if let own = trip.home?.coordinate { #expect(GeoMath.distance(end, own) > 2 * MapHome.maximumRoundingMeters, "\(trip.id)") }
            }
            roads += asks.count
            landings += film.stops.count
            exact += film.asides.count { $0 > 0 }
        }
        print("FILM_LANDINGS trips \(made.summary.trips.count), landings \(landings), at a photo beside the place's point \(exact), "
              + "photos with a place left out \(leftOut), roads asked for \(roads)")
        #expect(landings >= 100 && exact >= landings / 2 && leftOut >= 100 && roads >= 50)
    }
}
