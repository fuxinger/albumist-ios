import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// What the first recording of the app's film showed (2.12.2026; Fuchs: "am Anfang ist noch nicht alles fertig
/// geladen", "ruckelt definitiv noch"): the picture turned by 176° where Apple's globe begins, and the map was grey for
/// 4 s on the way down, never visited before it showed.
extension TripFlightTests {
    @Test("Beyond Apple's globe border the film looks north, and the picture never turns at once while the map shows",
          arguments: [30.0, 300, 3_000])
    func noTurnAtTheGlobe(km: Double) {
        // Home 2,500 km away: the first flight rises beyond the border too.
        let farHome = AzimuthalEquidistantProjection(center: Self.dolomites).unproject(x: -1_800_000, y: 1_700_000)
        for flight in [Self.film(km), TripFlight(stops: Self.stops(km), home: farHome)] {
            var previous: FilmCamera?
            for (t, frame) in Self.frames(flight) {
                let camera = frame.camera
                if camera.distance > FilmLens.headingLimit {
                    #expect(camera.heading == 0, "\(km) km: looks at \(camera.heading)° \(Int(camera.distance / 1_000)) km up at \(t) s")
                }
                if Self.mapShows(frame), let before = previous {
                    #expect(abs(FilmCamera.turn(from: before.heading, to: camera.heading)) < 0.2, "\(km) km: turns at once at \(t) s")
                }
                previous = Self.mapShows(frame) ? camera : nil
            }
        }
    }

    @Test("Before each reveal the hidden map visits the next flight's views, the last one the picture at the reveal",
          arguments: lengths)
    func hiddenMapVisitsTheNextFlight(km: Double) throws {
        let flight = Self.film(km)
        let flights = Self.flights(flight)
        #expect(flight.preloads.count == flight.reveals.count)
        #expect(flights.count == flight.reveals.count)
        for (window, next) in zip(flight.preloads, flights) {
            #expect(flight.reveals.contains(window.reveal))
            #expect(window.views.count >= 2 && window.views.count <= TripFlight.preloadMostViews)
            #expect(window.views.last == flight.camera(at: window.reveal), "\(km) km: the map shows another view at the reveal")
            #expect(window.views.last == next.camera(at: next.start))
            // Hidden all the time: under the cover or the dark map under a photo.
            for t in stride(from: window.start, through: window.reveal, by: 0.05) {
                let frame = flight.frame(at: t)
                #expect(frame.cover >= 0.999 || frame.mapDim >= 0.999, "\(km) km: the map shows while it loads at \(t) s")
            }
            // Every picture of the flight lies near a visited view: at most 3.3 times nearer or farther, and less than a
            // view's width along (each window may thin its views to `preloadMostViews`).
            var near = 0, all = 0
            for t in stride(from: next.start, through: next.end, by: 1.0 / 30) {
                let camera = next.camera(at: t)
                all += 1
                if window.views.contains(where: { view in
                    abs(log(camera.distance / view.distance)) <= log(3.3)
                        && GeoMath.distance(camera.center, view.center) <= view.distance * FilmLens.extentPerDistance
                }) { near += 1 }
            }
            #expect(Double(near) >= 0.97 * Double(all), "\(km) km: \(all - near) of \(all) pictures far from every visited view")
        }
        // The first window is under the title card, from the film's start until the map shows.
        #expect(flight.preloads[0].start == flight.start && flight.preloads[0].reveal == 0)
    }

    @Test("The parts of the film: title card, flights, photos and the closing titles")
    func parts() {
        let flight = Self.film(30)
        #expect(flight.part(at: flight.start) == .intro && flight.part(at: -0.01) == .intro)
        #expect(flight.part(at: 1) == .flight)
        let visit = flight.visits[1]
        #expect(flight.part(at: visit.open) == .photo && flight.part(at: visit.closed - 0.01) == .photo)
        #expect(flight.part(at: visit.closed) == .flight)
        #expect(flight.part(at: flight.endCardTime) == .ending && flight.part(at: flight.duration) == .ending)
    }
}

/// The app takes the hidden map through each window's views (`FilmPreloader`).
@Suite("Film preloader")
struct FilmPreloaderTests {
    static func camera(_ distance: Double) -> FilmCamera {
        FilmCamera(center: GeoCoordinate(latitude: 46.6, longitude: 11.7), distance: distance, pitch: 30, heading: 0)
    }

    static let window = FilmPreload(start: 10, reveal: 15, views: [camera(1), camera(2), camera(3)])

    @Test("It shows the first view, moves on once the map has drawn it, and stays on the last one")
    func movesOnWhenDrawn() {
        var preloader = FilmPreloader([Self.window])
        #expect(preloader.camera(at: 9, now: 100, drawn: true) == nil)
        #expect(preloader.camera(at: 10, now: 100, drawn: true) == Self.camera(1))
        // Drawn right after the camera moved: the map may still report the picture before.
        #expect(preloader.camera(at: 10.05, now: 100.05, drawn: true) == Self.camera(1))
        #expect(preloader.camera(at: 10.2, now: 100.2, drawn: false) == Self.camera(1))
        #expect(preloader.isBusy && preloader.progress == 0)
        #expect(preloader.camera(at: 10.3, now: 100.3, drawn: true) == Self.camera(2))
        #expect(abs(preloader.progress - 1.0 / 3) < 1e-12)
        #expect(preloader.camera(at: 10.5, now: 100.5, drawn: true) == Self.camera(3))
        // The last view counts once the film goes on (`FilmPlayback.loaded`).
        #expect(!preloader.isBusy && abs(preloader.progress - 2.0 / 3) < 1e-12)
        #expect(preloader.position?.window == 0 && preloader.position?.view == 2)
        #expect(preloader.camera(at: 14, now: 104, drawn: true) == Self.camera(3))
        #expect(preloader.drawn == 2 && preloader.skipped == 0)
        #expect(preloader.camera(at: 15.1, now: 105.1, drawn: true) == nil)
    }

    @Test("A view the map does not draw in time is left after 2.5 s; waiting at a photo's reveal it visits on for 1.5 s")
    func movesOnWithoutTheMap() {
        var preloader = FilmPreloader([Self.window])
        _ = preloader.camera(at: 10, now: 100, drawn: false)
        #expect(preloader.camera(at: 12, now: 102, drawn: false) == Self.camera(1))
        #expect(preloader.camera(at: 12.6, now: 102.6, drawn: false) == Self.camera(2))
        // The film reaches the reveal and waits there (`FilmTimeline`): the hidden map visits on ...
        #expect(preloader.camera(at: 15, now: 103, drawn: false) == Self.camera(2))
        #expect(preloader.isBusy)
        // ... until the last view has 2.5 s left of the film's 4 s, then it goes there at once.
        #expect(FilmPreloader.hold(Self.window) == FilmTimeline.longestWait - FilmPreloader.lastViewTime)
        #expect(preloader.camera(at: 15, now: 104.25, drawn: false) == Self.camera(2))
        #expect(preloader.camera(at: 15, now: 104.5, drawn: false) == Self.camera(3))
        #expect(preloader.skipped == 1 && preloader.drawn == 0 && !preloader.isBusy)
    }

    @Test("Under the title card the film waits up to 10 s: the hidden map visits on for 7.5 s of it")
    func titleCardHoldsLonger() {
        let intro = FilmPreload(start: -2.5, reveal: 0, views: (1...6).map { Self.camera(Double($0)) })
        #expect(FilmPreloader.hold(intro) == 7.5)
        var preloader = FilmPreloader([intro])
        #expect(preloader.camera(at: -2.5, now: 0, drawn: false) == Self.camera(1))
        // A slow network: each view is left after 2.5 s, also while the film waits at the reveal.
        #expect(preloader.camera(at: 0, now: 2.5, drawn: false) == Self.camera(2))
        #expect(preloader.camera(at: 0, now: 5, drawn: false) == Self.camera(3))
        #expect(preloader.camera(at: 0, now: 7.5, drawn: false) == Self.camera(4))
        #expect(preloader.camera(at: 0, now: 9.75, drawn: false) == Self.camera(4))
        #expect(preloader.camera(at: 0, now: 10, drawn: false) == Self.camera(6))
        #expect(preloader.skipped == 2 && !preloader.isBusy)
    }

    @Test("Each window starts from its first view")
    func windowsOneAfterAnother() {
        let second = FilmPreload(start: 20, reveal: 25, views: [Self.camera(5), Self.camera(6)])
        var preloader = FilmPreloader([Self.window, second])
        _ = preloader.camera(at: 10, now: 0, drawn: false)
        #expect(preloader.camera(at: 17, now: 7, drawn: true) == nil)
        #expect(preloader.camera(at: 20, now: 10, drawn: true) == Self.camera(5))
    }
}

@Suite("Film facts")
struct FilmFactsTests {
    @Test("Days, places and photos; the highest point from 1,000 m up, else the countries from two up")
    func shownNumbers() {
        let mountains = FilmFacts(days: 6, places: 3, photos: 184, highest: 2_518, countries: 2)
        #expect(mountains.shown == [.days, .places, .photos, .highest])
        #expect(mountains.value(.highest) == 2_518)
        let borders = FilmFacts(days: 9, places: 5, photos: 412, highest: nil, countries: 3)
        #expect(borders.shown == [.days, .places, .photos, .countries])
        #expect(FilmFacts(days: 2, places: 1, photos: 20).shown == [.days, .places, .photos])
    }

    @Test("The trip's name and time: the time once, under the name",
          arguments: [("Tortoreto, September 2026", "September 2026", "Tortoreto", "September 2026"),
                      ("Tegernsee & Bad Wiessee, Juni 2026", "Juni 2026", "Tegernsee & Bad Wiessee", "Juni 2026"),
                      ("Kyoto, Oktober – November 2024", "Oktober – November 2024", "Kyoto", "Oktober – November 2024"),
                      ("Thailand 2018", "Oktober 2018", "Thailand 2018", "Oktober 2018"),
                      ("Sommer mit Oma", "Juli 2025", "Sommer mit Oma", "Juli 2025"),
                      ("Rom im September 2026 mit Freunden", "September 2026", "Rom im September 2026 mit Freunden", ""),
                      ("September 2026", "September 2026", "September 2026", ""),
                      ("Tortoreto, september 2026", "September 2026", "Tortoreto", "September 2026")])
    func titleAndTime(title: String, when: String, name: String, under: String) {
        let parts = FilmTitleText.parts(title: title, when: when)
        #expect(parts.name == name)
        #expect(parts.when == (under.isEmpty ? nil : under))
    }

    @Test("From the trip: the same numbers as everywhere in the app")
    func fromTheTrip() {
        var geometry = PlaybackFixture.geometry([(TripFilmTests.florenz, 0), (TripFilmTests.siena, 1), (TripFilmTests.pisa, 2)])
        geometry.places[1].altitude = 322
        let trip = MapTrip(geometry: geometry, title: "Toskana", stats: TripStats(metersOnSite: 0, metersTraveled: 0, metersFromHome: nil),
                           home: nil)
        let film = TripFilm(geometry: geometry)
        let facts = FilmFacts(trip: trip, film: film)
        #expect(facts.days == geometry.days && facts.photos == geometry.photoCount && facts.places == film.stations.count)
        #expect(facts.highest == nil, "322 m is no mountain trip")
        geometry.places[1].altitude = 1_204.4
        #expect(FilmFacts(trip: MapTrip(geometry: geometry, title: "Toskana", stats: trip.stats, home: nil), film: film).highest == 1_204)
    }
}
