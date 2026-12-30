import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// What the picture of one trip shows (A68), and what it never does: nothing near a home, only towns, exactly the places it counts.
struct TripPictureTests {
    typealias Places = MapHandmade.Places

    static func place(_ coordinate: GeoCoordinate, _ town: String?, _ country: String? = "IT", name: String? = nil, photos: Int = 10,
                      covers: [String] = []) -> TripPlace {
        TripPlace(coordinate: coordinate, name: name ?? town, town: town, countryKey: country, photoCount: photos, days: [MapHandmade.sampleDay],
                  coverCandidates: covers.map { AssetID($0) })
    }

    static let florence = place(MapFixture.at(43.77, 11.26), "Florenz", photos: 40, covers: ["f1", "f2"])
    static let siena = place(MapFixture.at(43.318, 11.331), "Siena", photos: 20, covers: ["s1"])
    static let pienza = place(MapFixture.at(43.077, 11.679), "Pienza", photos: 12, covers: ["p1"])

    static func picture(_ trip: MapTrip, _ summary: MapSummary? = nil, counted: [TripFilmStation]? = nil) -> TripPicture? {
        try? MapShare.picture(of: trip.id, in: summary ?? MapHandmade.summary(trips: [trip]), counted: counted).get()
    }

    static func towns(_ picture: TripPicture?) -> [String?] {
        if case .route(let stops, let order)? = picture?.way { return order.map { stops[$0].town } }
        return []
    }

    @Test func aTripShowsItsTownsInTheirOrder() throws {
        let trip = MapHandmade.trip("t", "2025-09-06", [Self.florence, Self.siena, Self.pienza])
        let picture = try #require(Self.picture(trip))
        #expect(Self.towns(picture) == ["Florenz", "Siena", "Pienza"])
        #expect(picture.placeCount == 3)
        #expect(picture.countries == ["IT"])
        #expect(picture.photos.map(\.rawValue) == ["f1", "s1", "p1", "f2"])
    }

    /// The name of a place can be a hotel: the picture says its town, and nothing where no town is known.
    @Test func onlyTownsAreNamed() throws {
        let hotel = Self.place(MapFixture.at(43.467, 11.043), "San Gimignano", name: "Hotel Belvedere")
        let nowhere = Self.place(MapFixture.at(43.2, 11.5), nil, name: "Parkplatz am See")
        let picture = Self.picture(MapHandmade.trip("t", "2025-09-06", [Self.florence, hotel, nowhere]))
        #expect(Self.towns(picture) == ["Florenz", "San Gimignano", nil])
        #expect(picture?.placeCount == 3)
    }

    /// The model's town comes from the photos' towns, beside a name that is a sight.
    @Test func aPlaceKeepsItsTownBesideASight() {
        let photos = (0..<4).map { index in
            MapFixture.photo("a\(index)", at: MapFixture.date("2025-09-06").addingTimeInterval(Double(index) * 600), MapFixture.at(43.77, 11.26), country: "IT",
                             town: "Florenz", pointOfInterest: "Ponte Vecchio", trip: AlbumistID("t"))
        }
        let geometry = TripGeometry.build(trip: MapFixture.trip(AlbumistID("t"), photos), facts: photos, airborne: [], timeZone: MapFixture.utc)
        #expect(geometry.places.first?.name == "Ponte Vecchio")
        #expect(geometry.places.first?.town == "Florenz")
    }

    // MARK: Home

    @Test func nothingNearHomeIsOnIt() throws {
        // The way out and back over a place 38 km from home.
        let near = Self.place(Places.straubing, "Straubing", "DE", photos: 90, covers: ["home"])
        let trip = MapHandmade.trip("t", "2025-09-06", [near, Self.florence, Self.siena], visits: [0, 1, 2, 0], medoid: Self.florence.coordinate)
        let picture = try #require(Self.picture(trip))
        #expect(Self.towns(picture) == ["Florenz", "Siena"])
        #expect(!picture.photos.contains(AssetID("home")))
    }

    @Test func aTripNearHomeHasNoPictureAndSaysWhy() {
        let trip = MapHandmade.trip("t", "2025-09-06", [Self.place(Places.straubing, "Straubing", "DE")])
        #expect(MapShare.picture(of: trip.id, in: MapHandmade.summary(trips: [trip])) == .failure(.nearHome))
        // Near a home the user had before, near the one they had moved to at a trip's end, or near any home Albumist knows of.
        let north = MapHandmade.trip("n", "2025-09-06", [Self.place(Places.lueneburg, "Lüneburg", "DE")])
        var mover = MapHandmade.trip("m", "2019-01-01", [Self.florence], home: MapHandmade.home)
        #expect(Self.picture(north, MapHandmade.summary(trips: [north, mover])) != nil)
        mover.homeAtEnd = MapHandmade.hamburgHome
        #expect(MapShare.picture(of: north.id, in: MapHandmade.summary(trips: [north, mover])) == .failure(.nearHome))
        var known = MapHandmade.summary(trips: [north])
        known.everyHome = [MapHandmade.hamburgHome.coordinate]
        #expect(MapShare.picture(of: north.id, in: known) == .failure(.nearHome))
    }

    @Test func aTripTheMapDoesNotKnowHasNoPicture() {
        let trip = MapHandmade.trip("t", "2025-09-06", [Self.florence])
        #expect(MapShare.picture(of: AlbumistID("other"), in: MapHandmade.summary(trips: [trip])) == .failure(.placeUnknown))
        let nowhere = MapHandmade.trip("n", "2025-09-06", [])
        #expect(MapShare.picture(of: nowhere.id, in: MapHandmade.summary(trips: [nowhere])) == .failure(.placeUnknown))
    }

    // MARK: One town, or none

    @Test func placesCloseTogetherAreOneTown() throws {
        // Lisbon with Sintra, 23 km away.
        let lisbon = Self.place(MapFixture.at(38.72, -9.14), "Lissabon", "PT", photos: 60)
        let sintra = Self.place(MapFixture.at(38.80, -9.38), "Sintra", "PT", photos: 26)
        let picture = try #require(Self.picture(MapHandmade.trip("t", "2026-05-01", [sintra, lisbon])))
        #expect(picture.way == .town(TripPicture.Stop(town: "Lissabon", coordinate: lisbon.coordinate), country: "PT"))
        #expect(picture.placeCount == nil)
        // One place alone is the same.
        let alone = try #require(Self.picture(MapHandmade.trip("t", "2026-05-01", [lisbon])))
        #expect(alone.way == picture.way)
    }

    /// Three places in a row, each near the next, the ends 50 km apart: a route.
    @Test func aRowOfPlacesIsARoute() {
        let row = [43.0, 43.22, 43.44].map { Self.place(MapFixture.at($0, 11.3), "Ort \($0)") }
        #expect(Self.picture(MapHandmade.trip("t", "2025-09-06", row))?.placeCount == 3)
        // Also when the first one is the middle of them.
        #expect(Self.picture(MapHandmade.trip("t", "2025-09-06", [row[1], row[0], row[2]]))?.placeCount == 3)
    }

    @Test func aTripWithoutAPlaceShowsNoWay() throws {
        let trip = MapHandmade.trip("t", "2025-09-06", [], medoid: Places.hvar, countryPhotos: ["HR": 4])
        let picture = try #require(Self.picture(trip))
        #expect(picture.way == .none)
        #expect(picture.countries == ["HR"])
        #expect(picture.placeCount == nil)
    }

    /// A disputed area is nobody's country (Fuchs 18.11.2026): neither its name nor an outline.
    @Test func aDisputedAreaHasNoCountry() throws {
        let trip = MapHandmade.trip("t", "2025-09-06", [Self.place(MapFixture.at(45.0, 34.1), "Simferopol", "disputed-crimea")])
        let picture = try #require(Self.picture(trip))
        #expect(picture.way == .none)
        #expect(picture.countries.isEmpty)
    }

    // MARK: The places the app counts

    static func station(_ places: [Int], main: Int) -> TripFilmStation {
        TripFilmStation(coordinate: MapFixture.at(43, 11), placeIndices: places, mainPlaceIndex: main, photoCount: 1)
    }

    @Test func itShowsThePlacesTheAppCounts() throws {
        let gas = Self.place(MapFixture.at(43.5, 11.9), "Arezzo", photos: 3)
        let trip = MapHandmade.trip("t", "2025-09-06", [Self.florence, gas, Self.siena, Self.pienza], visits: [0, 1, 2, 3, 0])
        // Arezzo is not counted; Siena and Pienza are one stop of the film, called after Pienza; Florence is there twice.
        let counted = [Self.station([0], main: 0), Self.station([2, 3], main: 3), Self.station([0], main: 0)]
        let picture = Self.picture(trip, counted: counted)
        #expect(Self.towns(picture) == ["Florenz", "Pienza", "Florenz"])
        #expect(picture?.placeCount == 2)
        // Nothing counted yet: all of them.
        #expect(Self.picture(trip, counted: [])?.placeCount == 4)
    }

    /// Two quarters of one city are one dot with one name; two towns of the same name far apart stay two.
    @Test func oneCityIsOneDot() {
        let old = Self.place(MapFixture.at(41.90, 12.49), "Rom", photos: 30), south = Self.place(MapFixture.at(41.80, 12.59), "Rom", photos: 5)
        #expect(Self.towns(Self.picture(MapHandmade.trip("t", "2025-09-06", [old, south, Self.siena]))) == ["Rom", "Siena"])
        let north = Self.place(MapFixture.at(53.4, 9.9), "Neustadt", "FR"), other = Self.place(MapFixture.at(43.4, 3.9), "Neustadt", "FR")
        #expect(Self.picture(MapHandmade.trip("t", "2025-09-06", [north, other]))?.placeCount == 2)
    }

    /// A place the route leaves out still has its dot: "Orte" counts exactly the dots.
    @Test func aPlaceOffTheRouteHasItsDot() throws {
        let trip = MapHandmade.trip("t", "2025-09-06", [Self.florence, Self.siena, Self.pienza], visits: [0, 2])
        let picture = try #require(Self.picture(trip))
        #expect(Set(Self.towns(picture)) == ["Florenz", "Siena", "Pienza"])
        #expect(picture.placeCount == 3)
    }

    // MARK: Photos

    /// Through all photos of a trip: no paper, no card, no screenshot, no video, none nobody has looked at, and none near home.
    @Test func onlySafePhotosCanBeTaken() {
        let day = MapFixture.date("2025-09-06"), tuscany = MapFixture.at(43.77, 11.26)
        func photo(_ id: String, _ place: GeoCoordinate? = tuscany, atHome: Bool = false, analysed: Bool = true, kind: MediaKind = .image) -> AssetFacts {
            MapFixture.photo(id, at: day, place, atHome: atHome, analysed: analysed, kind: kind)
        }
        var paper = photo("passport")
        paper.looksLikeDocument = true
        var card = photo("card")
        card.recognizedText = "Visa Debit 4929 1234"
        var shot = photo("screenshot")
        shot.asset.subtypes = [.screenshot]
        var blurred = photo("blurred")
        blurred.aestheticsScore = -0.9
        let all = [photo("good"), photo("no place", nil), paper, card, shot, blurred, photo("video", kind: .video), photo("not looked at", analysed: false),
                   photo("at home", nil, atHome: true), photo("near home", Places.straubing)]
        let taken = MapShare.photosToTake(all, in: MapHandmade.summary(trips: [])).map(\.id.rawValue)
        #expect(taken == ["good", "no place", "blurred"])
    }

    /// Two stations of the film in one city are one dot, called as the first of them.
    @Test func twoStationsInOneCityAreOneDot() throws {
        let west = Self.place(MapFixture.at(48.85, 2.29), "Paris", "FR", photos: 5), east = Self.place(MapFixture.at(48.87, 2.38), "Paris", "FR", photos: 50)
        let rome = Self.place(MapFixture.at(41.9, 12.5), "Rom")
        let trip = MapHandmade.trip("t", "2025-09-06", [west, east, rome])
        let picture = try #require(Self.picture(trip, counted: [Self.station([0], main: 0), Self.station([1], main: 1), Self.station([2], main: 2)]))
        guard case .route(let stops, let order) = picture.way else { return #expect(Bool(false), "no route") }
        #expect(stops.map(\.town) == ["Paris", "Rom"])
        #expect(stops.first?.coordinate == west.coordinate)
        #expect(order == [0, 1])
    }

    // MARK: The diagnostic report

    /// Counts and times only: no name of a place gets into the report.
    @Test func theReportSaysNoNames() throws {
        let trip = MapHandmade.trip("t", "2025-09-06", [Self.florence, Self.siena, Self.pienza])
        let way = try #require(Self.picture(trip)).way
        guard case .route(let stops, let order) = way else { return #expect(Bool(false), "no route") }
        let drawing = TripPictureRoute.drawing(stops: stops, order: order, in: .underPhoto) { text, size in Double(text.count) * size * 0.55 }
        var measured = TripPictureMeasurement(way, drawing: drawing)
        #expect(measured.line == "Trip picture shared: route, 3 places, 3 named; no photo; 0 KB in 0 ms")
        (measured.photo, measured.pixels, measured.kilobytes, measured.milliseconds) = (.offered, 1620, 700, 240)
        #expect(measured.line == "Trip picture shared: route, 3 places, 3 named; photo offered (1620 px); 700 KB in 240 ms")
        let town = TripPictureMeasurement(.town(stops[0], country: "IT"), drawing: TripPictureDrawing())
        #expect(town.line == "Trip picture shared: one town; no photo; 0 KB in 0 ms")
        #expect(TripPictureMeasurement(.none, drawing: TripPictureDrawing()).line == "Trip picture shared: no place; no photo; 0 KB in 0 ms")
        #expect(try JSONDecoder().decode(TripPictureMeasurement.self, from: JSONEncoder().encode(measured)) == measured)
    }
}
