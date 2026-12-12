import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// "Reise abspielen" for laypeople (Fuchs, 26.11.2026; 30.11.2026 "Ja, alles für 1.0"): places
/// closer than the trip's station radius are one station (25 km on a large trip, down to 8 km on
/// a small one), the film from 2 different stations, a camera that travels with it.
@Suite("Trip film")
struct TripFilmTests {
    typealias Fixture = PlaybackFixture
    static let florenz = Fixture.at(43.7696, 11.2558), fiesole = Fixture.at(43.8066, 11.2936), sanGimignano = Fixture.at(43.4677, 11.0431)
    static let siena = Fixture.at(43.3188, 11.3308), pisa = Fixture.at(43.7228, 10.4017)
    static let riva = Fixture.at(45.8858, 10.8413), malcesine = Fixture.at(45.7640, 10.8088), verona = Fixture.at(45.4384, 10.9916)
    static let wien = Fixture.at(48.2082, 16.3738), schoenbrunn = Fixture.at(48.1845, 16.3122)

    /// A point `km` kilometres east of `origin` (on its latitude).
    static func east(of origin: GeoCoordinate, km: Double) -> GeoCoordinate {
        Fixture.at(origin.latitude, origin.longitude + km * 1_000 / (GeoMath.metersPerDegreeLatitude * cos(origin.latitude * .pi / 180)))
    }

    static func film(_ points: [GeoCoordinate]) -> TripFilm {
        TripFilm(geometry: Fixture.geometry(points.enumerated().map { ($0.element, $0.offset) }))
    }

    @Test("Places 4 km apart are one station with all their photos")
    func closePlacesMerge() {
        let film = Self.film([Self.florenz, Self.fiesole])
        #expect(film.stations.count == 1)
        #expect(film.stations[0].placeIndices == [0, 1])
        #expect(film.stations[0].photoCount == 20)
        #expect(film.kind == .photoStory)
    }

    @Test("On a large trip 24 km is one station and 26 km are two; a small trip keeps 12 km apart")
    func stationRadius() {
        let origin = Fixture.at(47, 11)
        let far = Self.east(of: origin, km: 400)
        #expect(Self.film([origin, Self.east(of: origin, km: 24), far]).stations.count == 2)
        #expect(Self.film([origin, Self.east(of: origin, km: 26), far]).stations.count == 3)
        #expect(TripFilm(geometry: Fixture.geometry([(origin, 0), (far, 1)])).stationRadiusMeters == TripFilm.stationRadiusMeters)
        // Fuchs' iPhone 30.11.2026: few trips could be played. A small trip's places stay apart.
        #expect(Self.film([origin, Self.east(of: origin, km: 12)]).stations.count == 2)
        #expect(Self.film([origin, Self.east(of: origin, km: 6)]).stations.count == 1)
        #expect(Self.film([origin, Self.east(of: origin, km: 12)]).stationRadiusMeters == TripFilm.smallestStationRadiusMeters)
    }

    @Test("A beach week with a day on an island 30 km away plays as a film")
    func beachWithIsland() {
        let aoNang = Fixture.at(8.0319, 98.8222), railay = Fixture.at(8.0110, 98.8380), island = Fixture.at(7.7407, 98.7784)
        let film = Self.film([aoNang, railay, island, aoNang])
        #expect(film.stations.map(\.placeIndices) == [[0, 1], [2], [3]])
        #expect(film.kind == .film)
    }

    @Test("Toskana: Fiesole joins Florenz, four stations, a film")
    func tuscany() {
        let film = Self.film([Self.florenz, Self.fiesole, Self.sanGimignano, Self.siena, Self.pisa])
        #expect(film.stations.map(\.placeIndices) == [[0, 1], [2], [3], [4]])
        #expect(film.kind == .film)
    }

    @Test("Gardasee: Riva, Malcesine (14 km) and Verona are three stations on this small trip: a film")
    func gardaLake() {
        let film = Self.film([Self.riva, Self.malcesine, Self.verona])
        #expect(film.stations.count == 3)
        #expect(film.kind == .film)
    }

    @Test("A city trip is a photo story")
    func cityTrip() {
        #expect(Self.film([Self.wien, Self.schoenbrunn]).kind == .photoStory)
        #expect(Self.film([Self.wien]).kind == .photoStory)
    }

    @Test("There and back counts the start once: two different stations, a film")
    func thereAndBack() {
        let a = Fixture.at(47, 11)
        let film = Self.film([a, Self.east(of: a, km: 100), a])
        #expect(film.stations.count == 3)
        #expect(TripFilm.differentStations(film.stations, radius: film.stationRadiusMeters) == 2)
        #expect(film.kind == .film)
    }

    @Test("Only places visited one after another merge; a station never swallows a far later place")
    func onlyNeighboursMerge() {
        let a = Fixture.at(47, 11)
        // 0, 15, 30, 45, 60 km and a place 400 km away (a large trip: 25 km): the middle of the
        // first station moves on as places join it.
        let film = Self.film((0..<5).map { Self.east(of: a, km: Double($0) * 15) } + [Self.east(of: a, km: 400)])
        #expect(film.stations.map(\.placeIndices) == [[0, 1, 2], [3, 4], [5]])
        #expect(film.kind == .film)
    }

    @Test("The view shows a region, never a town")
    func regionScale() {
        let tuscany = Self.film([Self.florenz, Self.sanGimignano, Self.siena])
        #expect(tuscany.viewWidthMeters >= TripFilm.minimumViewMeters)
        let norway = Self.film([Fixture.at(59.9139, 10.7522), Fixture.at(62.1008, 7.2059), Fixture.at(60.3913, 5.3221)])
        #expect(norway.viewWidthMeters > TripFilm.minimumViewMeters)
        for station in norway.stations {
            #expect(GeoMath.distance(norway.center, station.coordinate) <= norway.viewWidthMeters / 2)
        }
    }

    @Test("A station is named after its place with the most photos")
    func stationName() {
        var geometry = Fixture.geometry([(Self.fiesole, 0), (Self.florenz, 0)])
        geometry.places[1].photoCount = 40
        #expect(TripFilm(geometry: geometry).stations[0].mainPlaceIndex == 1)
    }

    @Test("Places the route leaves out still count; places off the map are skipped")
    func placesOffRoute() {
        var geometry = Fixture.geometry([(Self.florenz, 0), (Self.siena, 1), (Self.pisa, 2)])
        geometry.route.removeLast()
        geometry.places.append(TripPlace(coordinate: Fixture.at(.nan, 0), name: "kaputt", countryKey: nil, photoCount: 5, days: [], coverCandidates: []))
        let film = TripFilm(geometry: geometry)
        #expect(film.stations.map(\.placeIndices) == [[0], [1], [2]])
    }

    @Test("A place the route leaves out joins on its own day, not at the end")
    func offRouteInTime() {
        var geometry = Fixture.geometry([(Self.florenz, 0), (Self.siena, 2), (Self.pisa, 4)])
        geometry.route.remove(at: 1)
        let film = TripFilm(geometry: geometry)
        #expect(film.stations.map(\.placeIndices) == [[0], [1], [2]])
    }

    @Test("The film runs in order: fly in, then each station reached, then the end")
    func timeline() {
        let film = Self.film([Self.florenz, Self.sanGimignano, Self.siena, Self.pisa])
        #expect(film.frame(at: 0).phase == .flyingIn(progress: 0))
        #expect(film.frame(at: TripFilm.flyInSeconds).phase == .atStation(0, progress: 0))
        #expect(film.frame(at: film.duration).phase == .finished)
        var reached = 0
        for step in 0...600 {
            let frame = film.frame(at: film.duration * Double(step) / 600)
            #expect(frame.reachedStations >= reached)
            reached = frame.reachedStations
        }
        #expect(reached == 4)
        if case .travelling(let to, let progress) = film.frame(at: (film.timeline[1].legStart + film.timeline[1].arrival) / 2).phase {
            #expect(to == 1)
            #expect(abs(progress - 0.5) < 1e-9)
        } else {
            Issue.record("expected travelling to station 1")
        }
    }

    @Test("A long trip plays in about a minute: its places merge into at most 14 stations, none hurried")
    func longTrip() {
        let a = Fixture.at(40, 0)
        let film = Self.film((0..<40).map { Self.east(of: a, km: Double($0) * 60) })
        #expect(film.stations.count <= TripFilm.maximumStations)
        #expect(film.stationRadiusMeters > TripFilm.stationRadiusMeters)
        #expect(film.duration <= TripFilm.maximumSeconds * 1.25)
        #expect(film.duration > TripFilm.maximumSeconds - 1e-6)
    }

    @Test("A trip without places has no film")
    func empty() {
        let film = Self.film([])
        #expect(film.stations.isEmpty)
        #expect(film.kind == .photoStory)
        #expect(film.frame(at: 1).phase == .finished)
    }
}

@Suite("Map tap action")
struct MapTapActionTests {
    static let trip = AlbumistID("t1")

    static func pin(_ id: String, _ level: MapPinLevel, _ lat: Double, _ lon: Double, country: String? = nil, region: WorldRegion? = nil,
                    trip: AlbumistID? = nil, place: Int? = nil) -> MapPin {
        MapPin(id: id, level: level, coordinate: GeoCoordinate(latitude: lat, longitude: lon), countryKey: country, region: region, tripID: trip,
               placeIndex: place, count: 1)
    }

    @Test("Every pin kind does something")
    func everyKind() {
        #expect(MapTapAction.action(for: Self.pin("r", .worldRegion, 45, 10, region: .southernEurope)) == .showRegion(.southernEurope))
        #expect(MapTapAction.action(for: Self.pin("c", .country, 45, 10, country: "IT")) == .showCountry("IT"))
        #expect(MapTapAction.action(for: Self.pin("t", .trip, 45, 10, trip: Self.trip)) == .showTrip(Self.trip))
        #expect(MapTapAction.action(for: Self.pin("p", .place, 45, 10, trip: Self.trip, place: 3)) == .showPlace(trip: Self.trip, placeIndex: 3))
        #expect(MapTapAction.action(for: Self.pin("p", .place, 45, 10, trip: Self.trip)) == .showTrip(Self.trip))
    }

    @Test("A pin missing its data zooms in on itself instead of doing nothing")
    func missingData() {
        for level in MapPinLevel.allCases {
            guard case .zoom(let focus) = MapTapAction.action(for: Self.pin("x", level, 45, 10)) else {
                Issue.record("\(level) should zoom"); continue
            }
            #expect(GeoMath.distance(focus.center, GeoCoordinate(latitude: 45, longitude: 10)) < 1)
            #expect(focus.radiusMeters == MapTapAction.minimumZoomRadiusMeters)
        }
    }

    @Test("A group zooms in so that all its pins are in view")
    func groupZooms() {
        let a = Self.pin("a", .place, 43.77, 11.26, trip: Self.trip, place: 0)
        let b = Self.pin("b", .place, 43.32, 11.33, trip: Self.trip, place: 1)
        let group = MapPinGroup(pin: a, memberIDs: ["a", "b"])
        guard case .zoom(let focus) = MapTapAction.action(for: group, pins: ["a": a, "b": b]) else {
            Issue.record("expected zoom"); return
        }
        for p in [a, b] { #expect(GeoMath.distance(focus.center, p.coordinate) < focus.radiusMeters) }
        // Pins on one spot: a tap opens them instead of zooming in for ever.
        let a2 = Self.pin("a2", .place, 43.77, 11.26, trip: Self.trip, place: 4)
        #expect(MapTapAction.action(for: MapPinGroup(pin: a, memberIDs: ["a", "a2"]), pins: ["a": a, "a2": a2]) == .showTrip(Self.trip))
        var other = Self.pin("o", .trip, 43.77, 11.26, trip: AlbumistID("t2"))
        other.count = 50
        let first = Self.pin("f", .trip, 43.77, 11.26, trip: Self.trip)
        #expect(MapTapAction.action(for: MapPinGroup(pin: first, memberIDs: ["f", "o"]), pins: ["f": first, "o": other]) == .showTrip(AlbumistID("t2")))
        // A group of one opens its pin.
        #expect(MapTapAction.action(for: MapPinGroup(pin: a, memberIDs: ["a"]), pins: ["a": a]) == .showPlace(trip: Self.trip, placeIndex: 0))
    }
}

@Suite("Trip photos")
struct TripPhotosTests {
    typealias Fixture = PlaybackFixture

    static func fact(_ id: String, _ minute: Int?, at coordinate: GeoCoordinate?, trip: String = "playback-test") -> AssetFacts {
        let date = minute.map { Date(timeIntervalSince1970: 1_700_000_000 + Double($0) * 60) }
        return AssetFacts(asset: AssetSnapshot(id: AssetID(id), kind: .image, creationDate: date, location: coordinate),
                   place: nil, placeSource: nil, tripID: AlbumistID(trip), contentKnown: true)
    }

    @Test("Each photo goes to its nearest place; all in time order; other trips left out")
    func assignment() {
        let geometry = Fixture.geometry([(TripFilmTests.florenz, 0), (TripFilmTests.fiesole, 0), (TripFilmTests.siena, 1)])
        let facts = [
            Self.fact("siena", 30, at: Fixture.at(43.32, 11.33)),
            Self.fact("florenz", 10, at: Fixture.at(43.77, 11.25)),
            Self.fact("fiesole", 20, at: Fixture.at(43.806, 11.29)),
            Self.fact("ohne-ort", 25, at: nil),
            Self.fact("ohne-datum", nil, at: Fixture.at(43.77, 11.25)),
            Self.fact("fremd", 15, at: Fixture.at(43.77, 11.25), trip: "andere"),
        ]
        let photos = TripPhotos.collect(geometry: geometry, facts: facts)
        #expect(photos.all.map(\.rawValue) == ["florenz", "fiesole", "ohne-ort", "siena", "ohne-datum"])
        #expect(photos.byPlace.map { $0.map(\.rawValue) } == [["florenz", "ohne-datum"], ["fiesole"], ["siena"]])
        // A station of Florenz and Fiesole shows both places' photos in time order.
        let station = TripFilm(geometry: geometry).stations[0]
        #expect(photos.photos(ofPlaces: station.placeIndices).map(\.rawValue) == ["florenz", "fiesole", "ohne-datum"])
        #expect(photos.photos(ofPlaces: [7]).isEmpty)
    }

    /// Fuchs' iPhone 30.11.2026: the film showed a station's first three photos by time, and the
    /// trip's thumbnail was its first photo, whatever they were (a screenshot of a ticket, a
    /// bank card). Test gap: no test said which photos the map picks to show.
    @Test("The map shows the best photos first: favourites, then ordinary photos; never a sensitive document")
    func theBestPhotosFirst() {
        let geometry = Fixture.geometry([(TripFilmTests.florenz, 0), (TripFilmTests.siena, 1)])
        let florenz = Fixture.at(43.77, 11.25), siena = Fixture.at(43.32, 11.33)
        func fact(_ id: String, _ minute: Int, at place: GeoCoordinate, favorite: Bool = false, screenshot: Bool = false,
                  text: String? = nil, categories: Set<String> = []) -> AssetFacts {
            AssetFacts(asset: AssetSnapshot(id: AssetID(id), kind: .image, subtypes: screenshot ? .screenshot : [],
                                            creationDate: Date(timeIntervalSince1970: 1_700_000_000 + Double(minute) * 60),
                                            location: place, isFavorite: favorite),
                       tripID: AlbumistID("playback-test"), textCategories: categories, recognizedText: text, contentKnown: true)
        }
        let facts = [
            fact("ticket", 1, at: florenz, screenshot: true, text: "Zug nach Siena", categories: ["travel"]),
            fact("karte", 2, at: florenz, text: ""),
            fact("dom", 3, at: florenz),
            fact("brücke", 4, at: florenz),
            fact("sonnenuntergang", 5, at: florenz, favorite: true),
            fact("piazza", 6, at: siena),
        ]
        #expect(PreviewRank(facts[0]) == .document)
        #expect(PreviewRank(facts[1]) == .sensitive)
        let photos = TripPhotos.collect(geometry: geometry, ownFacts: facts)
        #expect(photos.preview.map(\.rawValue) == ["sonnenuntergang", "dom", "brücke", "piazza", "ticket"])
        #expect(photos.best(ofPlaces: [0], limit: 3).map(\.rawValue) == ["sonnenuntergang", "dom", "brücke"])
        #expect(photos.best(ofPlaces: [1], limit: 3).map(\.rawValue) == ["piazza"])
        #expect(photos.shown(ofPlaces: [0]).map(\.rawValue) == ["sonnenuntergang", "dom", "brücke", "ticket"])
        #expect(photos.shown(ofPlaces: nil) == photos.preview)
        // Opening a photo still pages through all of them, in time order.
        #expect(photos.all.count == 6)
    }

    /// A70 (Fuchs 4.12.2026, E30-42: "Erkannte Bildschirmfotos und Dokumente grundsätzlich nicht automatisch im Film
    /// zeigen. Noch nicht analysierte Fotos möglichst gezielt lokal auf Eignung prüfen."): the film and its photo story take
    /// ordinary photos, then photos the analysis has not looked at yet, never a screenshot or a document, also at a stop
    /// with nothing else (it shows no photo there). The trip's sheet still shows them after the photos (`preview`). Test
    /// gap: `theBestPhotosFirst` kept only sensitive documents out of the film, and the changelog's "nie Screenshots oder
    /// Dokumente" (30.11.2026) was never tested.
    @Test("The film never shows a screenshot or a document, also at a stop with nothing else")
    func theFilmShowsNoScreenshotOrDocument() {
        let geometry = Fixture.geometry([(TripFilmTests.florenz, 0), (TripFilmTests.siena, 1)])
        let florenz = Fixture.at(43.77, 11.25), siena = Fixture.at(43.32, 11.33)
        func fact(_ id: String, _ minute: Int, at place: GeoCoordinate, favorite: Bool = false, screenshot: Bool = false,
                  paper: Bool = false, text: String? = nil, categories: Set<String> = [], known: Bool = true) -> AssetFacts {
            AssetFacts(asset: AssetSnapshot(id: AssetID(id), kind: .image, subtypes: screenshot ? .screenshot : [],
                                            creationDate: Date(timeIntervalSince1970: 1_700_000_000 + Double(minute) * 60),
                                            location: place, isFavorite: favorite),
                       tripID: AlbumistID("playback-test"), textCategories: categories, recognizedText: text,
                       looksLikeDocument: paper, contentKnown: known)
        }
        let facts = [
            fact("ticket", 1, at: florenz, favorite: true, screenshot: true, text: "Zug nach Siena", categories: ["travel"]),
            fact("brief", 2, at: florenz, paper: true, text: "Buchungsbestätigung", categories: ["travel"]),
            fact("neu", 3, at: florenz, known: false),
            fact("dom", 4, at: florenz),
            fact("fahrplan", 5, at: siena, screenshot: true, text: "Abfahrt 9:12", categories: ["travel"]),
            fact("karte", 6, at: siena, text: ""),
        ]
        #expect(facts.map { PreviewRank($0) } == [.document, .document, .unknown, .photo, .document, .sensitive])
        let photos = TripPhotos.collect(geometry: geometry, ownFacts: facts)
        // Ordinary photos first, then those not looked at yet; a favourite screenshot does not change that.
        #expect(photos.film.map(\.rawValue) == ["dom", "neu"])
        #expect(photos.best(ofPlaces: [0], limit: 3).map(\.rawValue) == ["dom", "neu"])
        // Siena has only a screenshot and a card: the film shows no photo there rather than one of them.
        #expect(photos.best(ofPlaces: [1], limit: 3).isEmpty)
        #expect(photos.best(ofPlaces: [0, 1], limit: 5).map(\.rawValue) == ["dom", "neu"])
        // The trip's sheet shows the screenshots and documents after the photos, as every preview of the app; never the card.
        #expect(photos.preview.map(\.rawValue) == ["dom", "neu", "ticket", "brief", "fahrplan"])
        #expect(photos.shown(ofPlaces: [1]).map(\.rawValue) == ["fahrplan"])
        #expect(photos.all.count == 6)
        // Made by hand without facts (the Mac proof, tests): the film takes what it is given.
        let given = TripPhotos(all: [AssetID("a"), AssetID("b")], byPlace: [[AssetID("a"), AssetID("b")]])
        #expect(given.film == given.all && given.best(ofPlaces: [0], limit: 3) == given.all)
    }

    @Test("Among equals the most beautiful photo comes first")
    func theMostBeautifulFirst() {
        let geometry = Fixture.geometry([(TripFilmTests.florenz, 0)])
        func fact(_ id: String, _ minute: Int, score: Double?, favorite: Bool = false) -> AssetFacts {
            var made = Self.fact(id, minute, at: Fixture.at(43.77, 11.25))
            made.asset.isFavorite = favorite
            made.aestheticsScore = score
            return made
        }
        let facts = [fact("unscharf", 1, score: -0.6), fact("favorit", 2, score: -0.2, favorite: true), fact("unbekannt", 3, score: nil),
                     fact("schön", 4, score: 0.8), fact("gut", 5, score: 0.3)]
        let photos = TripPhotos.collect(geometry: geometry, ownFacts: facts)
        // A favourite stays first whatever its score: the user chose it.
        #expect(photos.preview.map(\.rawValue) == ["favorit", "schön", "gut", "unbekannt", "unscharf"])
    }
}
