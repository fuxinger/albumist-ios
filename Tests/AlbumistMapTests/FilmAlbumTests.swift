import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// The film between the album's clouds and the album's page (A185): it begins under them on the way down that beginning A takes, waits for them,
/// is the same film from there on, and ends as the album closes.
@Suite("Trip film: the album opens and ends it")
struct FilmAlbumTests {
    /// The recorded trip as the app plans it.
    static func film(_ opening: FilmOpening, _ ending: FilmEnding, calm: Bool = false, stops: [TripFlight.Stop] = FilmFingerprint.tuscany,
                     lens: FilmLens = AppleMap.pro) -> TripFlight {
        TripFlight(stops: stops, home: nil, lens: lens, calm: calm, bloom: .tightBeats, opening: opening, ending: ending, titles: lens.height * 0.62,
                   legLines: true, highlight: stops.count > 3 ? 3 : nil, lineupPhotos: true, ride: true, passing: stops.count > 4 ? [2] : [],
                   combined: true, edition: .journey)
    }

    @Test("Under the clouds the camera is 6.5 km over the first stop, already on its way down")
    func beginsLow() {
        let flight = Self.film(.album, .album), first = flight.albumCamera
        #expect(flight.opening == .album && flight.combined && flight.paperRoute == nil && !flight.opensOnPhoto && flight.start < 0)
        #expect(abs(first.distance - TripFlight.albumDistance) < 200, "\(first)")
        #expect(GeoMath.distance(first.center, flight.landing(at: 0)) < 700, "\(GeoMath.distance(first.center, flight.landing(at: 0))) m beside the stop")
        #expect(first.pitch > 15 && first.pitch < 40 && abs(FilmCamera.turn(from: 0, to: first.heading)) < 12, "\(first)")
        #expect(flight.camera(at: 0.2).distance < first.distance * 0.97)
        #expect(!flight.frame(at: 0).mapShows && !flight.frame(at: flight.start).mapShows && flight.frame(at: 0.02).mapShows)
    }

    @Test("From the first landing on it is the film that beginning A opens, picture for picture, until the light has run")
    func sameFilm() throws {
        let album = Self.film(.album, .album), paper = Self.film(.signature, .lightRun)
        let later = paper.visits[0].arrival - album.visits[0].arrival, run = try #require(album.runTime)
        #expect(later > 0 && album.visits.count == paper.visits.count)
        for time in stride(from: album.visits[0].arrival + 0.01, to: run.upperBound, by: 0.25) {
            let one = album.frame(at: time), other = paper.frame(at: time + later)
            #expect(GeoMath.distance(one.camera.center, other.camera.center) < 1 && abs(one.camera.distance - other.camera.distance) < 1
                && abs(one.camera.pitch - other.camera.pitch) < 0.01, "at \(time) s")
            #expect(one.photo?.stop == other.photo?.stop && one.markers.map(\.kind) == other.markers.map(\.kind))
        }
    }

    @Test("After the light the map stands still, becomes the album's page, and titles, numbers and buttons come over the evening")
    func endsWithAlbum() throws {
        let flight = Self.film(.album, .album), farewell = try #require(flight.farewell), run = try #require(flight.runTime)
        #expect(farewell > run.upperBound && flight.duration == farewell + TravelBookFarewell.seconds)
        #expect(flight.camera(at: farewell) == flight.camera(at: flight.duration), "the map moves under its own picture")
        #expect(flight.frame(at: farewell).mapShows && !flight.frame(at: farewell + 0.2).mapShows && !flight.frame(at: flight.duration).mapShows)
        #expect(flight.lineupStart == nil && flight.frame(at: farewell + 13).endCard == 0 && flight.frame(at: farewell + 13).endButtons == 0)
        let last = flight.frame(at: flight.duration)
        #expect(last.endCard == 1 && last.endRows == [1, 1, 1] && last.endButtons == 1)
        let middle = flight.frame(at: farewell + 13.6)
        #expect(middle.endRows[0] > middle.endRows[1] && middle.endRows[1] > middle.endRows[2])
    }

    /// The album's first picture is drawn ahead from there on (`TravelBookFarewellPlayer.lay`, `rest`): all of it that is not a place's mark must
    /// rest by then. The marks must not be drawn ahead: the last place's photo rises on its stem until a moment before the end.
    @Test("0.55 s before the album all but the places' photos rests: the camera, the line, the house, the sky", arguments: [1, 2, 3, 6])
    func restsBeforeAlbum(count: Int) throws {
        let taken = Date(timeIntervalSince1970: 1_757_260_800)
        for lens in [AppleMap.pro, FilmGroundPicturesTests.small] {
            let flight = Self.film(.album, .album, stops: Array(FilmFingerprint.tuscany.prefix(count)), lens: lens)
            let ends = try #require(flight.farewell), last = flight.frame(at: ends)
            let sky = FilmSolarTimeline(anchors: flight.stops.indices.map {
                .init(coordinate: flight.stops[$0].coordinate, taken: taken.addingTimeInterval(Double($0) * 4 * 3_600))
            })
            var rises = false
            for time in stride(from: ends - 0.55, to: ends, by: 1.0 / 60) {
                let frame = flight.frame(at: time)
                #expect(frame.camera == last.camera && frame.lineTips == last.lineTips && frame.lineOpacities == last.lineOpacities
                    && frame.house == last.house && frame.photo == nil && frame.postcard == nil && frame.mapShows, "\(ends - time) s before")
                #expect(sky.frame(at: time, visits: flight.visits, camera: frame.camera) == sky.frame(at: ends, visits: flight.visits, camera: last.camera))
                #expect(flight.editorialFinale.constellationDim(at: time, lineupStart: flight.lineupStart) == 0)
                rises = rises || zip(frame.markers, last.markers).contains { abs($0.lift - $1.lift) > 0.05 }
            }
            #expect(rises == (count > 1))
        }
    }

    @Test("Reduce Motion, a trip without a place and the film of Build 73 know no album")
    func withoutAlbum() {
        #expect(Self.film(.album, .album, calm: true).opening == .titleCard && Self.film(.album, .album, calm: true).farewell == nil)
        #expect(Self.film(.album, .album, stops: []).opening == .titleCard)
        let today = TripFlight(stops: FilmFingerprint.tuscany, home: nil, opening: .album, ending: .album)
        #expect(today.opening == .titleCard && today.ending == .closingTitles && today.farewell == nil)
    }

    @Test("One place, two places, a small iPhone: the album's film works for each", arguments: [1, 2, 6])
    func shortTrips(count: Int) throws {
        for lens in [AppleMap.pro, FilmGroundPicturesTests.small] {
            let flight = Self.film(.album, .album, stops: Array(FilmFingerprint.tuscany.prefix(count)), lens: lens)
            #expect(flight.opening == .album && flight.visits.count == count && flight.visits[0].arrival > 0.4)
            #expect(flight.farewell != nil && flight.albumCamera.distance <= TripFlight.albumDistance * 1.05)
        }
    }

    // MARK: The clocks

    private struct Run {
        var playback: FilmPlayback, loaded: Double?, began: Double?
    }

    /// Plays the film's first seconds against a map that needs `drawSeconds` for each view, the album's clouds thickest at `cut`.
    private static func play(_ flight: TripFlight, drawSeconds: Double, cut: Double,
                             until limit: Double) -> Run {
        var playback = FilmPlayback(flight), map = FilmPlaybackTests.SlowMap(seconds: drawSeconds), loaded: Double?, began: Double?
        map.show(flight.camera(at: flight.start), at: 0)
        for step in 0..<Int(limit * 60) {
            let now = Double(step) / 60, held = now < cut || !playback.isLoaded
            let frame = playback.frame(at: now, drawn: map.drawn(at: now), isHeld: held)
            if playback.isLoaded, loaded == nil { loaded = now }
            if playback.time > 0, began == nil { began = now }
            if held { #expect(playback.time <= 0 && !frame.mapShows, "the film runs under the album at \(now) s") }
            if frame.mapShows { #expect(!playback.isVisiting && frame.camera == flight.camera(at: playback.time)) }
            map.show(frame.camera, at: now)
        }
        return Run(playback: playback, loaded: loaded, began: began)
    }

    @Test("The film loads under the album, stands until the clouds are thickest, and then goes at once")
    func waitsForAlbum() throws {
        let run = Self.play(Self.film(.album, .album), drawSeconds: 0.05, cut: 24, until: 25)
        let loaded = try #require(run.loaded), began = try #require(run.began)
        #expect(loaded < 15 && began >= 24 && began < 24.1, "loaded \(loaded), began \(began)")
        let waits = run.playback.timeline.waits
        #expect(waits.count <= 1 && waits.allSatisfy { $0.seconds < 15 }, "waiting for the album is no wait for the map")
    }

    @Test("A map that never comes keeps the clouds closed no longer than it may load, then the film shows what is there")
    func neverForEver() throws {
        let run = Self.play(Self.film(.album, .album), drawSeconds: 99, cut: 6, until: 24)
        let loaded = try #require(run.loaded), began = try #require(run.began)
        #expect(loaded > 14 && loaded < 20 && began - loaded < 0.1, "loaded \(loaded), began \(began)")
    }

    @Test("Paused in the clouds nothing moves; a photo later on still waits for its map as ever")
    func pausesAndWaits() throws {
        let flight = Self.film(.album, .album)
        var playback = FilmPlayback(flight), now = 0.0
        func run(_ seconds: Double, drawn: Bool, held: Bool) {
            for _ in 0..<Int(seconds * 60) { now += 1.0 / 60; _ = playback.frame(at: now, drawn: drawn, isHeld: held) }
        }
        run(20, drawn: true, held: true)
        #expect(playback.isLoaded && playback.time == 0)
        playback.pause(at: now)
        run(5, drawn: true, held: false)
        #expect(playback.time == 0)
        playback.resume(at: now)
        run(0.5, drawn: true, held: false)
        #expect(playback.time > 0.3 && playback.time < 0.6)
        let photo = try #require(flight.reveals.first { $0 > 0 })
        while playback.time < photo, now < 60 { run(0.1, drawn: false, held: false) }
        let since = now
        run(FilmTimeline.longestWait - 0.5, drawn: false, held: false)
        #expect(playback.time == photo, "at \(playback.time) s, \(now - since) s later")
    }

    @Test("A tap while the album closes runs on to the buttons in under two seconds; before that it changes nothing")
    func hurries() throws {
        let flight = Self.film(.album, .album), farewell = try #require(flight.farewell)
        var playback = FilmPlayback(flight), now = 0.0
        playback.hurry()
        while playback.time < farewell + 1, now < 300 { now += 1.0 / 60; _ = playback.frame(at: now, drawn: true) }
        #expect(!playback.timeline.isHurried && now < 300)
        playback.hurry()
        let since = now
        while !playback.isFinished, now < 400 { now += 1.0 / 60; _ = playback.frame(at: now, drawn: true) }
        #expect(playback.isFinished && now - since < 2, "\(now - since) s")
    }

    @Test("The album's page shows the whole trip's line, from the first stop to the last", arguments: [1, 2, 6])
    func line(count: Int) throws {
        let stops = Array(FilmFingerprint.tuscany.prefix(count)), line = Self.film(.album, .album, stops: stops).albumLine
        guard count > 1 else { return #expect(line.isEmpty) }
        let first = try #require(line.first), last = try #require(line.last)
        #expect(GeoMath.distance(first, stops[0].coordinate) < 1 && GeoMath.distance(last, stops[count - 1].coordinate) < 1)
        #expect(stops.allSatisfy { stop in line.contains { GeoMath.distance($0, stop.coordinate) < 1 } })
    }

    @Test("The diagnostics report tells how the album played, and why there was none, in counts and times only")
    func report() {
        var film = FilmMeasurement(stops: 3, calm: false, length: 60)
        #expect(!film.lines.contains { $0.contains("album") })
        var book = TravelBookMeasurement()
        (book.version, book.firstPicture, book.country, book.seconds, book.skipped) = ("long", 0.42, 3.16, 25.8, false)
        (book.pictures, book.slow, book.longest, book.hitches, book.photos, book.moving) = (1_540, 3, 21, 1, 14, 3)
        (book.isPaper, book.finer) = (false, 5)
        film.book = book
        #expect(film.lines.last == "map film album: long, first picture 0.4 s, country 3.2 s, finer 5, seen 25.8 s, skipped no, pictures 1540, slow 3, "
            + "longest 21 ms, hitches 1, photos 14, moving 3; at the end -")
        // Apple's picture of the country came too late or not at all.
        (book.isPaper, book.finer) = (true, 0)
        #expect(book.line.contains("country 3.2 s in paper, finer 0, seen"))
        (book.ending, book.endPictures, book.endLongest) = ("shown", 900, 14)
        #expect(book.line.hasSuffix("at the end shown, pictures 900, slow 0, longest 14 ms"))
        // Whether its first picture was drawn ahead, and how long it held the film (Z517, K1).
        book.endLaid = 231
        #expect(book.line.hasSuffix("longest 14 ms, last picture not drawn ahead, laid in 231 ms"))
        (book.endAhead, book.endLaid) = (180, 6)
        #expect(book.line.hasSuffix("longest 14 ms, last picture drawn ahead in 180 ms, laid in 6 ms"))
        book.ending = "late"
        #expect(book.line.hasSuffix("at the end none (late)"))
        book = TravelBookMeasurement()
        book.problem = "warm"
        #expect(book.line == "map film album: none (warm); at the end -")
    }
}
