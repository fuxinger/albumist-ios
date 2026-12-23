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
        /// What it saw on the way of each leg (`FilmJourneyProfile.seen`).
        let seen: [[GeoCoordinate]]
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
            seen = journey.seenOnTheWay(geometry: geometry, photos: photos)
        }

        init(_ id: AlbumistID, of input: MapInput) throws {
            let made = MapSummary.make(input)
            self.init(geometry: try #require(made.summary.trip(id)).geometry, ownFacts: input.facts.filter { $0.tripID == id }, drawn: made.drawn)
        }

        /// The roads it asks Apple's map for (`FilmJourneyProfile.landings`, `FilmRoads.between`).
        func asks(homes: [GeoCoordinate]?) -> [FilmRoadAsk] {
            let landings = FilmLandings(stops, passing: journey.direction.passing, highlight: journey.direction.highlight, pairs: journey.pairs, combined: true)
            return FilmRoadAsk.all(landings, seen: seen, homes: homes)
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

    /// Z469, Z470: the same trip from Nürnberg to Passau, with single photos at the roadside, two of them 11 km either side of the town
    /// the user moves to in 2024. The smooth line through them passes that town: Apple's map was asked for a way that ends 3 km from
    /// today's home, and for ways to places nobody took a photo at. Now only to where the map draws a photo, and near neither home.
    @Test func theRoadsAreAskedForOnlyWherePhotosWereTakenAndStayAwayFromBothHomes() throws {
        var world = World(homeUntil2024: World.hamburg)
        let id = AlbumistID("bavaria"), plane = AzimuthalEquidistantProjection(center: World.home)
        var photos = MapFixture.burst("nue", count: 10, at: MapFixture.at(49.4521, 11.0767), day: "2023-10-13", country: "DE", town: "Nürnberg")
        for (index, place) in [(-45_000.0, 30_000.0), (-9_000, 6_000), (9_000, -6_000), (60_000, -30_000)].enumerated() {
            photos += MapFixture.burst("roadside\(index)", count: 1, at: plane.unproject(x: place.0, y: place.1), day: "2023-10-14", hour: 9 + index,
                                       jitterMeters: 1, country: "DE", town: "\(index)")
        }
        photos += MapFixture.burst("pas", count: 10, at: World.passau, day: "2023-10-15", country: "DE", town: "Passau")
        let members = MapFixture.members(photos, of: id)
        // Nobody is at home in Hamburg on these days: the photos at the roadside would count as taken in flight.
        world.facts.removeAll { MapFixture.date("2023-10-13")...MapFixture.date("2023-10-16") ~= $0.asset.creationDate! }
        world.facts += members
        world.trips.append(MapFixture.trip(id, members))

        let input = world.input(), made = MapSummary.make(input), trip = try #require(made.summary.trip(id)), film = try Film(id, of: input)
        let today = try #require(MapSummary.exactHomeToday(input)), homes = try #require(made.summary.homes(of: trip))
        #expect(Set(homes) == [MapHome.rounded(World.hamburg), MapHome.rounded(today)])
        // The case itself: the line passes nearer to today's home than any photo, and has bends where none was taken.
        let drawn = Set(film.photos.locations.values)
        #expect(film.stops.count == 2 && film.line.contains { GeoMath.distance($0, today) < MapHome.maximumRoundingMeters && !drawn.contains($0) })
        let asks = film.asks(homes: homes)
        #expect(asks.count >= 3, "through the two photos far from home: \(asks.count)")
        for end in asks.flatMap({ [$0.from, $0.to] }) {
            #expect(drawn.contains(end) && GeoMath.distance(end, today) > MapHome.maximumRoundingMeters)
        }
        // Before the move the line may pass there; the home of the trip's time alone would let it.
        #expect(film.asks(homes: [homes[0]]).count > asks.count)
        // „Kein Zuhause“, or none known at the trip's time: no road is asked for, as it could pass one.
        let without = MapSummary.make(world.input(settings: HomeSettings(mode: .none), detected: nil)).summary
        #expect(try without.homes(of: #require(without.trip(id))) == nil)
        var before = trip
        before.home = nil
        #expect(made.summary.homes(of: before) == nil && film.asks(homes: nil).isEmpty)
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
        var landings = 0, exact = 0, leftOut = 0, roads = 0, homeless = 0
        for trip in made.summary.trips {
            let own = factsByTrip[trip.id] ?? []
            let film = Film(geometry: trip.geometry, ownFacts: own, drawn: made.drawn)
            leftOut += own.count { $0.asset.usableLocation != nil && film.photos.locations[$0.id] == nil }
            #expect(film.photos.locations.count == trip.geometry.dayCounts.reduce(0) { $0 + $1.photoCount }, "\(trip.id)")
            #expect(film.asides.allSatisfy { $0 <= FilmJourney.leadReach }, "\(trip.id): \(film.asides)")
            #expect(film.points.allSatisfy { GeoMath.distance($0, home) > MapHome.maximumRoundingMeters }, "\(trip.id)")
            // Nor does Apple's map hear of a place near a home when the film asks for the roads (`FilmRoads`), or of any other but
            // those of photos the map draws.
            let homes = made.summary.homes(of: trip), asks = film.asks(homes: homes), drawn = Set(film.photos.locations.values)
            for end in asks.flatMap({ [$0.from, $0.to] }) {
                #expect(drawn.contains(end) && GeoMath.distance(end, home) > MapHome.maximumRoundingMeters, "\(trip.id)")
                for home in homes ?? [] { #expect(GeoMath.distance(end, home) > FilmRoadAsk.nearHome, "\(trip.id)") }
            }
            homeless += homes == nil ? 1 : 0
            roads += asks.count
            landings += film.stops.count
            exact += film.asides.count { $0 > 0 }
        }
        print("FILM_LANDINGS trips \(made.summary.trips.count), landings \(landings), at a photo beside the place's point \(exact), "
              + "photos with a place left out \(leftOut), roads asked for \(roads), trips without a known home \(homeless)")
        #expect(landings >= 100 && exact >= landings / 2 && leftOut >= 100 && roads >= 50)
    }
}
