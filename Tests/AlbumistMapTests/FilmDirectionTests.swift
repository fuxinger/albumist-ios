import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap
import AlbumistTestSupport

/// The new film's direction from the trip's own data (E30-42, `FilmDirection`): across trips of 2, 6, 14 and 30 places,
/// with revisits, without and with only favourites, without beauty, with places without a photo and with very unequal
/// numbers of photos. Test data only, no real trip (the places of Tuscany are public towns).
@Suite("Trip film: the new film's direction")
struct FilmDirectionTests {
    static let start = Date(timeIntervalSince1970: 1_757_142_000)

    /// A place's looks: `photos` photos `minutes` apart on day `day`, the first `favorites` favourites, the best as
    /// beautiful as `beauty` (the rest a little less), in `motifs` groups of keywords that share nothing.
    static func place(_ coordinate: GeoCoordinate, photos: Int, favorites: Int = 0, beauty: Double? = 0.4, motifs: Int = 3,
                      day: Int = 0, minutes: Double = 15) -> FilmDirection.Place {
        let looks: [PhotoPair.Look?] = (0..<photos).map { index in
            PhotoPair.Look(taken: start.addingTimeInterval(Double(day) * 86_400 + Double(index) * minutes * 60),
                           keywords: ["motif\(index % max(motifs, 1))", "kind\(index % max(motifs, 1))"], aspect: index % 2 == 0 ? 1.5 : 0.75,
                           favorite: index < favorites, beauty: beauty.map { index == 0 ? $0 : min($0, 0.1) })
        }
        return FilmDirection.Place(coordinate: coordinate, looks: looks, stay: Double(max(photos - 1, 0)) * minutes * 60)
    }

    /// `count` places `km` apart, east and north-east by turns.
    static func coordinates(_ count: Int, km: Double = 25) -> [GeoCoordinate] {
        var here = GeoCoordinate(latitude: 43.0925, longitude: 11.7808), all: [GeoCoordinate] = []
        for index in 0..<count {
            all.append(here)
            let bearing = (index % 2 == 0 ? 80.0 : 20.0) * .pi / 180
            here = AzimuthalEquidistantProjection(center: here).unproject(x: km * 1_000 * sin(bearing), y: km * 1_000 * cos(bearing))
        }
        return all
    }

    static func places(_ photos: [Int], favorites: [Int: Int] = [:], beauty: Double? = 0.4, km: Double = 25,
                       at coordinates: [GeoCoordinate]? = nil) -> [FilmDirection.Place] {
        zip(coordinates ?? Self.coordinates(photos.count, km: km), photos).enumerated().map { index, entry in
            place(entry.0, photos: entry.1, favorites: favorites[index] ?? 0, beauty: beauty, day: index)
        }
    }

    /// The rules every direction keeps, whatever the trip.
    static func checkRules(_ direction: FilmDirection, _ places: [FilmDirection.Place], _ label: String) {
        let stops = direction.stops
        #expect(zip(stops, stops.dropFirst()).allSatisfy { $0 < $1 }, "\(label): stops out of order")
        let landings = stops.indices.filter { !direction.passing.contains($0) }
        #expect(landings.count <= FilmChoice.mostLandings || stops.count <= FilmChoice.mostLandings, "\(label): \(landings.count) landings")
        #expect(direction.passing.count <= FilmChoice.mostSides, "\(label)")
        for side in direction.passing {
            #expect(side > 0 && side < stops.count - 1, "\(label): the first or last place passed")
            #expect(!direction.passing.contains(side + 1), "\(label): two side places in a row")
        }
        // Every place a scene, not the big trip's choice: never a favourite passed (`TripFlight.sidePlaces`).
        if !direction.bigTrip {
            #expect(direction.vias.joined().allSatisfy { places[$0].photos == 0 }, "\(label): a place with photos only on the line")
            #expect(direction.passing.allSatisfy { places[stops[$0]].favorites == 0 }, "\(label): a favourite passed")
        }
        // Every place from the first stop to the last is a stop or lies on the line; none with a photo is lost between.
        #expect(direction.vias.count == max(stops.count - 1, 0))
        let onTheWay = (stops + direction.vias.flatMap { $0 }).sorted()
        #expect(onTheWay == Array((stops.first ?? 0)..<((stops.last ?? -1) + 1)), "\(label)")
        #expect(direction.placeCount == onTheWay.count)
        if places.filter({ $0.photos > 0 }).count >= 2 { #expect(stops.allSatisfy { places[$0].photos > 0 }, "\(label): a stop without a photo") }
        // The high point, the pairs, the most photos and the busiest day only at landings.
        for stop in [direction.highlight, direction.mostPhotos, direction.busiestStop].compactMap({ $0 }) + Array(direction.seconds.keys) {
            #expect(!direction.passing.contains(stop), "\(label): stop \(stop) passed")
        }
    }

    // MARK: Trips

    @Test("Two places: both land, nothing passed, no high point")
    func twoPlaces() {
        let places = Self.places([40, 12])
        let direction = FilmDirection(places: places)
        Self.checkRules(direction, places, "2")
        #expect(direction.stops == [0, 1] && direction.passing.isEmpty && direction.highlight == nil && direction.placeCount == 2)
    }

    /// The probe's Tuscany (film review 4.12.2026, „Gesamtfilm“): 58, 61, 24, 87, 31 and 51 photos.
    static let tuscanyPhotos = [58, 61, 24, 87, 31, 51]

    @Test("Six places (the probe's Tuscany): Montalcino and San Gimignano passed, Siena the high point only with a clear lead")
    func tuscany() throws {
        // By photos alone Siena weighs 1.19 times as much as San Quirico: no high point forced (decision 9), unlike the
        // probe, whose high point was set by the count alone (`TripFlight.highPoint(photos:)`).
        let tuscany = TripFlightCruiseTests.tuscany
        let plain = Self.places(Self.tuscanyPhotos, at: tuscany.map(\.coordinate))
        let byCount = FilmDirection(places: plain)
        Self.checkRules(byCount, plain, "tuscany")
        #expect(byCount.stops == [0, 1, 2, 3, 4, 5] && byCount.passing == [2, 4] && byCount.highlight == nil)
        #expect(byCount.mostPhotos == 3)
        // Two favourites in Siena give it the lead: the probe's film, with San Quirico's two photos and the busiest day there.
        // (The three best photos of Montepulciano and Siena were taken within 8 minutes: not different, one photo each.)
        var places = Self.places(Self.tuscanyPhotos, favorites: [3: 2], at: tuscany.map(\.coordinate))
        places[0] = Self.place(places[0].coordinate, photos: 58, day: 0, minutes: 4)
        places[1] = Self.place(places[1].coordinate, photos: 61, beauty: 0.6, day: 1)
        places[3] = Self.place(places[3].coordinate, photos: 87, favorites: 2, day: 3, minutes: 4)
        let days = (0..<6).map { FilmDirection.Day(photos: $0 == 3 ? 87 : 40, place: $0) }
        let direction = FilmDirection(places: places, days: days)
        Self.checkRules(direction, places, "tuscany, favourites")
        #expect(direction.passing == [2, 4] && direction.highlight == 3 && direction.mostPhotos == 3)
        #expect(direction.busiestDay == 87 && direction.busiestStop == 3)
        #expect(direction.seconds == [1: 1], "San Quirico shows its second best photo second: \(direction.seconds)")
        // The film: the probe's (`TripFlightCombinedTests.length`), 82 to 89 s to the buttons (Fuchs: rund 80 bis 85 s; v6
        // adds a calm moment at each landing and a longer high point: about 86 s).
        let flight = Self.flight(direction, places, heights: tuscany.map(\.height))
        let total = flight.endButtonsTime - flight.start
        print("FILM_DIRECTION tuscany: \(String(format: "%.1f", total)) s to the buttons, passed \(flight.passing.sorted())")
        #expect(flight.edition == .journey && flight.highlight == 3 && Set(flight.pairs.keys) == Set(direction.seconds.keys))
        #expect(flight.visits.filter { $0.pass != nil }.count == 2)
        #expect(total >= 82 && total <= 89, "\(total) s")
    }

    @Test("Fourteen places: at most six land and four are passed, the rest lie on the line; the film stays near two minutes")
    func fourteenPlaces() {
        let photos = [120, 14, 22, 9, 64, 30, 11, 18, 140, 25, 8, 40, 16, 90]
        let places = Self.places(photos, favorites: [0: 2, 8: 6, 13: 3])
        let direction = FilmDirection(places: places)
        Self.checkRules(direction, places, "14")
        let landings = direction.stops.indices.filter { !direction.passing.contains($0) }
        #expect(landings.count == FilmChoice.mostLandings && direction.stops.first == 0 && direction.stops.last == 13)
        #expect(direction.vias.flatMap { $0 }.count == 14 - direction.stops.count && direction.placeCount == 14)
        #expect(direction.highlight.map { direction.stops[$0] } == 8, "the place with six favourites and the most photos")
        let flight = Self.flight(direction, places)
        let total = flight.endButtonsTime - flight.start
        print("FILM_DIRECTION 14 places: \(String(format: "%.1f", total)) s to the buttons, \(direction.stops.count) stops")
        #expect(total < 140)
    }

    @Test("Thirty places (the big trip): Siena the high point, Florence first and Montepulciano last, nothing left out")
    func thirtyPlaces() {
        let places = BigTripSample.places.enumerated().map { index, place in
            let motifs = max(Int((place.variety * Double(FilmDirection.varietyFull)).rounded()), 1)
            return Self.place(place.coordinate, photos: place.photos, favorites: place.favorites, beauty: 2 * place.quality - 1,
                              motifs: motifs, day: place.day + index % 2)
        }
        let siena = BigTripSample.places.firstIndex { $0.name == BigTripSample.busiestPlace } ?? -1
        let days = BigTripSample.places.indices.map { FilmDirection.Day(photos: $0 == siena ? BigTripSample.busiestDay : 60, place: $0) }
        let direction = FilmDirection(places: places, days: days)
        Self.checkRules(direction, places, "30")
        #expect(direction.stops.first == 0 && direction.stops.last == 29 && direction.placeCount == 30)
        #expect(direction.highlight.map { direction.stops[$0] } == siena && direction.mostPhotos.map { direction.stops[$0] } == siena)
        #expect(direction.busiestStop.map { direction.stops[$0] } == siena && direction.busiestDay == BigTripSample.busiestDay)
        let flight = Self.flight(direction, places, heights: BigTripSample.places.map(\.height))
        let total = flight.endButtonsTime - flight.start
        print("FILM_DIRECTION 30 places: \(String(format: "%.1f", total)) s to the buttons, \(direction.stops.count) stops, "
              + "\(direction.vias.flatMap { $0 }.count) on the line")
        // The big trip's choice, as the probe's film (`FilmBigTripTests`): its landings and side places.
        let probe = FilmChoice.choose(BigTripSample.places.map {
            FilmPlace(coordinate: $0.coordinate, photos: $0.photos, favorites: $0.favorites, quality: $0.quality, variety: $0.variety)
        })
        #expect(direction.stops == probe.stops && direction.passing == probe.passing && direction.highlight == probe.highPoint)
        #expect(flight.route.legs.flatMap(\.vias).count == direction.vias.flatMap { $0 }.count)
        // As the probe's film (`FilmBigTripTests`: 100 to 140 s to the buttons; decision 2: about 120 s).
        #expect(total > 100 && total < 140, "\(total) s")
    }

    @Test("Revisits: there and back, and to and fro, keep every visit in the trip's order; never one merged away")
    func revisits() {
        let a = GeoCoordinate(latitude: 43.3188, longitude: 11.3308), b = GeoCoordinate(latitude: 43.4677, longitude: 11.0432)
        let c = GeoCoordinate(latitude: 43.7696, longitude: 11.2558)
        let back = [a, b, c, b, a].enumerated().map { Self.place($1, photos: [50, 12, 80, 9, 30][$0], day: $0) }
        let there = FilmDirection(places: back)
        Self.checkRules(there, back, "there and back")
        #expect(there.stops == [0, 1, 2, 3, 4] && there.passing.count <= 1)
        let flight = Self.flight(there, back)
        #expect(flight.stops.map(\.coordinate) == [a, b, c, b, a] && flight.duration > 0)
        let commute = [a, b, a, b, a, b, a].enumerated().map { Self.place($1, photos: [30, 22, 18, 25, 16, 21, 28][$0], day: $0) }
        let fro = FilmDirection(places: commute)
        Self.checkRules(fro, commute, "to and fro")
        #expect(fro.stops == Array(0..<7) && !fro.passing.isEmpty)
        #expect(Self.flight(fro, commute).stops.count == 7)
    }

    @Test("Without favourites the high point needs the lead by photos; with only favourites nothing is passed")
    func favourites() {
        let none = Self.places([200, 30, 20, 40, 25, 60, 35])
        let noFavourites = FilmDirection(places: none)
        Self.checkRules(noFavourites, none, "no favourites")
        #expect(noFavourites.highlight == 0, "200 photos against 60: \(String(describing: noFavourites.highlight))")
        let even = FilmDirection(places: Self.places([60, 50, 30, 55, 40]))
        #expect(even.highlight == nil, "60 against 55 photos: no high point")
        // Only favourites: up to six places all land, none passed; a longer trip lands its six heaviest, passes at most four
        // and lays the rest on the line.
        let five = Self.places([30, 12, 25, 9, 40], favorites: [0: 3, 1: 1, 2: 2, 3: 1, 4: 4])
        let fiveFavourites = FilmDirection(places: five)
        Self.checkRules(fiveFavourites, five, "only favourites, five")
        #expect(fiveFavourites.stops == [0, 1, 2, 3, 4] && fiveFavourites.passing.isEmpty)
        let photos = [30, 12, 25, 9, 40, 14, 22, 18, 35, 11]
        let all = Self.places(photos, favorites: Dictionary(uniqueKeysWithValues: photos.indices.map { ($0, 3) }))
        let onlyFavourites = FilmDirection(places: all)
        Self.checkRules(onlyFavourites, all, "only favourites")
        #expect(onlyFavourites.stops.count - onlyFavourites.passing.count == FilmChoice.mostLandings)
    }

    @Test("Without beauty from the analysis: no two photos, the places weighed in the middle")
    func noBeauty() {
        let places = Self.places(Self.tuscanyPhotos, beauty: nil)
        let direction = FilmDirection(places: places)
        Self.checkRules(direction, places, "no beauty")
        #expect(direction.seconds.isEmpty && places.allSatisfy { $0.quality == nil })
        #expect(direction.stops == [0, 1, 2, 3, 4, 5] && direction.passing == [2, 4])
        // One photo below the middle at a main stop: one photo there too.
        var weak = Self.places(Self.tuscanyPhotos)
        weak[3] = Self.place(weak[3].coordinate, photos: 87, beauty: -0.3, day: 3)
        #expect(FilmDirection(places: weak).seconds[3] == nil)
        #expect(FilmDirection(places: Self.places(Self.tuscanyPhotos)).seconds[3] == 1)
    }

    @Test("Places without a photo (A70: screenshots and documents never count): never a stop; between stops on the line")
    func placesWithoutPhotos() {
        let places = Self.places([0, 30, 0, 0, 45, 12, 0, 60, 0])
        let direction = FilmDirection(places: places)
        Self.checkRules(direction, places, "without photos")
        #expect(direction.stops == [1, 4, 5, 7] && direction.vias == [[2, 3], [], [6]])
        #expect(direction.placeCount == 7, "the first and the last place, without a photo, are left out")
        // A trip with a single place with photos keeps its places: no film without them.
        let one = Self.places([0, 20, 0])
        #expect(FilmDirection(places: one).stops == [0, 1, 2])
    }

    @Test("Very unequal photos: the fewest are passed, the most is the high point and says so")
    func unequalPhotos() {
        let places = Self.places([500, 3, 2, 4, 1, 300, 2])
        let direction = FilmDirection(places: places)
        Self.checkRules(direction, places, "unequal")
        #expect(direction.highlight == 0 && direction.mostPhotos == 0)
        #expect(direction.passing.allSatisfy { places[direction.stops[$0]].photos <= 3 })
        // A tie: no „die meisten Fotos“, no busiest day.
        let tie = FilmDirection(places: Self.places([80, 20, 80]), days: [.init(photos: 50, place: 0), .init(photos: 50, place: 2)])
        #expect(tie.mostPhotos == nil && tie.busiestDay == nil && tie.busiestStop == nil)
    }

    @Test("Across many trips the rules hold and the scenes stay limited")
    func manyTrips() {
        var seed: UInt64 = 7
        func next(_ bound: Int) -> Int {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((seed >> 33) % UInt64(bound))
        }
        for count in 2...40 {
            let photos = (0..<count).map { _ in next(5) == 0 ? 0 : 1 + next(150) }
            let favorites = Dictionary(uniqueKeysWithValues: (0..<count).compactMap { next(4) == 0 ? ($0, 1 + next(5)) : nil })
            let places = Self.places(photos, favorites: favorites, km: 10 + Double(next(40)))
            let direction = FilmDirection(places: places, days: (0..<count).map { .init(photos: photos[$0], place: $0) })
            Self.checkRules(direction, places, "\(count) places \(photos)")
        }
    }

    // MARK: The film

    /// The new film of `direction` as the app makes it (`FilmRequest`), without home.
    static func flight(_ direction: FilmDirection, _ places: [FilmDirection.Place], heights: [Double]? = nil) -> TripFlight {
        let stops = direction.stops.map { TripFlight.Stop(coordinate: places[$0].coordinate, height: heights?[$0] ?? 300) }
        var pairs: [Int: PhotoPair] = [:]
        for (stop, second) in direction.seconds {
            let looks = places[direction.stops[stop]].shown
            if let first = looks[0], let other = looks[second] { pairs[stop] = PhotoPair(first: first.aspect, second: other.aspect) }
        }
        return TripFlight(stops: stops, home: nil, bloom: FilmDirection.bloom, pairs: pairs, opening: FilmDirection.opening,
                          ending: FilmDirection.ending, legLines: true, highlight: direction.highlight, lineupPhotos: true, ride: true,
                          passing: direction.passing, combined: true, beginning: FilmDirection.beginning,
                          vias: direction.vias.map { $0.map { places[$0].coordinate } }, edition: .journey)
    }
}
