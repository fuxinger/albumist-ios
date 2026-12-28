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
        // A time jump's reveal has none: under its veil the map draws the film's own camera (`TripFlightTests+Jump`).
        #expect(flight.preloads.count == flight.reveals.count - flight.jumps.count)
        #expect(flights.count == flight.reveals.count)
        let afterWindows = flights.indices.filter { flights[$0].role != .approach }
        #expect(afterWindows.count == flight.preloads.count)
        for (window, index) in zip(flight.preloads, afterWindows) {
            let next = flights[index]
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
            // view's width along (each window may thin its views to `preloadMostViews`). Before a time jump: the
            // departure until the veil covers all, and the approach from where the map shows again.
            var shown = [(flight: next, from: next.start, to: next.end)]
            if next.role == .departure, let jump = flight.jumps.first(where: { abs($0.start - next.start - TripFlight.jumpDeparture) < 1e-9 }) {
                shown = [(next, next.start, jump.cut), (flights[index + 1], jump.reveal, flights[index + 1].end)]
            }
            var near = 0, all = 0
            for part in shown {
                for t in stride(from: part.from, through: part.to, by: 1.0 / 30) {
                    let camera = part.flight.camera(at: t)
                    all += 1
                    if window.views.contains(where: { view in
                        abs(log(camera.distance / view.distance)) <= log(3.3)
                            && GeoMath.distance(camera.center, view.center) <= view.distance * FilmLens.extentPerDistance
                    }) { near += 1 }
                }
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

    /// The hidden map at 60 frames a second from `from` to `to` (the screen's time), at the film's time `time(now)`,
    /// the map drawn as `drawn` says and the film's time left to wait as `left` says; the last camera.
    @discardableResult
    static func play(_ preloader: inout FilmPreloader, from: Double, to: Double, time: (Double) -> Double,
                     drawn: (Double) -> Bool = { _ in false }, left: (Double) -> Double? = { _ in nil }) -> FilmCamera? {
        var camera: FilmCamera?
        var frame = 0
        var now = from
        while now <= to + 1e-9 {
            camera = preloader.camera(at: time(now), now: now, drawn: drawn(now), left: left(now))
            frame += 1
            now = from + Double(frame) / 60
        }
        return camera
    }

    @Test("A view the map does not draw in time is left after 2.5 s and comes once more before the last view")
    func undrawnViewComesAgain() {
        var preloader = FilmPreloader([Self.window])
        let time = { (now: Double) in now - 90 }
        #expect(Self.play(&preloader, from: 100, to: 102.48, time: time) == Self.camera(1))
        #expect(Self.play(&preloader, from: 102.5, to: 102.5, time: time) == Self.camera(2))
        #expect(preloader.timedOut == 1 && preloader.position?.visits == 4)
        // The map draws the second view, then the first one on its second visit: no third visit.
        let drawn = { (now: Double) in now >= 102.8 }
        #expect(Self.play(&preloader, from: 102.5 + 1.0 / 60, to: 102.8, time: time, drawn: drawn) == Self.camera(1))
        #expect(Self.play(&preloader, from: 102.8 + 1.0 / 60, to: 103.1, time: time, drawn: drawn) == Self.camera(3))
        #expect(preloader.drawn == 2 && preloader.timedOut == 1 && preloader.skipped == 0 && !preloader.isBusy)
        #expect(preloader.position?.view == 2 && preloader.position?.visits == 4)
    }

    @Test("A view the map never draws comes twice at most; the line under the title card never goes back")
    func atMostTwice() {
        var preloader = FilmPreloader([FilmPreload(start: 0, reveal: 60, views: [Self.camera(1), Self.camera(2), Self.camera(3)])])
        var progress = 0.0, cameras: [FilmCamera] = []
        for frame in 0...(60 * 20) {
            let now = Double(frame) / 60
            let camera = preloader.camera(at: now, now: now, drawn: false)
            if let camera, camera != cameras.last { cameras.append(camera) }
            #expect(preloader.progress >= progress)
            progress = preloader.progress
        }
        #expect(cameras == [1, 2, 1, 2, 3].map { Self.camera(Double($0)) })
        #expect(preloader.timedOut == 4 && preloader.drawn == 0 && preloader.skipped == 0)
    }

    @Test("When the film has 2.5 s left to wait at a photo's reveal, the hidden map goes to the last view at once")
    func lastViewGetsTheLastSeconds() {
        var preloader = FilmPreloader([Self.window])
        // The film reaches the reveal at 15 (screen time 100.5) and waits there, at most 4 s.
        let time = { (now: Double) in min(14.5 + now - 100, 15) }
        let left = { (now: Double) in now < 100.5 ? nil : FilmTimeline.longestWait - (now - 100.5) }
        #expect(Self.play(&preloader, from: 100, to: 101.98, time: time, left: left) == Self.camera(1))
        #expect(preloader.isBusy)
        #expect(Self.play(&preloader, from: 102, to: 102, time: time, left: left) == Self.camera(3))
        #expect(preloader.skipped == 2 && preloader.drawn == 0 && preloader.timedOut == 0 && !preloader.isBusy)
    }

    @Test("Under the title card the hidden map visits until the title card has 2.5 s left of its 10 s")
    func titleCardLastSeconds() {
        let intro = FilmPreload(start: -2.6, reveal: 0, views: (1...6).map { Self.camera(Double($0)) })
        var preloader = FilmPreloader([intro])
        // The title card appeared 1 s before the film's first frame; a slow network: each view is left after 2.5 s.
        let time = { (now: Double) in min(now - 2.6, 0) }
        let left = { (now: Double) in FilmTimeline.longestTitle - (now + 1) }
        #expect(Self.play(&preloader, from: 0, to: 6.48, time: time, left: left) == Self.camera(3))
        #expect(Self.play(&preloader, from: 6.5, to: 6.5, time: time, left: left) == Self.camera(6))
        // Views 3 to 5 and the second visits of 1 and 2.
        #expect(preloader.timedOut == 2 && preloader.skipped == 5 && !preloader.isBusy)
    }

    @Test("A standstill of the screen does not count as a view's time (the Mac proof: building the map held it 2.2 s)")
    func standstillDoesNotCount() {
        var preloader = FilmPreloader([Self.window])
        let time = { (now: Double) in min(now - 90, 15) }
        #expect(preloader.camera(at: 10, now: 100, drawn: false) == Self.camera(1))
        #expect(Self.play(&preloader, from: 102.2, to: 104.68, time: time) == Self.camera(1))
        #expect(Self.play(&preloader, from: 104.7, to: 104.7, time: time) == Self.camera(2))
        #expect(preloader.timedOut == 1)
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
          arguments: [("Musterort, September 2026", "September 2026", "Musterort", "September 2026"),
                      ("Mustersee & Musterbad, Juni 2026", "Juni 2026", "Mustersee & Musterbad", "Juni 2026"),
                      ("Kyoto, Oktober – November 2024", "Oktober – November 2024", "Kyoto", "Oktober – November 2024"),
                      ("Japan, Juli–August 2025", "Juli – August 2025", "Japan", "Juli – August 2025"),
                      ("Kyoto, 3.–5. Mai 2025", "Mai 2025", "Kyoto", "3.–5. Mai 2025"),
                      ("Rom, Mai 2024", "Mai 2025", "Rom, Mai 2024", "Mai 2025"),
                      ("Toskana September 2026", "September 2026", "Toskana", "September 2026"),
                      ("Thailand 2018", "Oktober 2018", "Thailand 2018", "Oktober 2018"),
                      ("Sommer mit Oma", "Juli 2025", "Sommer mit Oma", "Juli 2025"),
                      ("Rom im September 2026 mit Freunden", "September 2026", "Rom im September 2026 mit Freunden", ""),
                      ("September 2026", "September 2026", "September 2026", ""),
                      ("Musterort, september 2026", "September 2026", "Musterort", "September 2026")])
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
        let facts = FilmFacts(trip: trip, places: film.stations.count)
        #expect(facts.days == geometry.days && facts.photos == geometry.photoCount && facts.places == film.stations.count)
        #expect(facts.highest == nil, "322 m is no mountain trip")
        geometry.places[1].altitude = 1_204.4
        #expect(FilmFacts(trip: MapTrip(geometry: geometry, title: "Toskana", stats: trip.stats, home: nil), places: 3).highest == 1_204)
    }
}
