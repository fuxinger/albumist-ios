import Testing
import Foundation
import AlbumistCore
@testable import AlbumistMap

/// The new film loads its whole way at the start, at most 15 s (Fuchs 22.12.2026). In Mac run 50935063795 the hidden map
/// left out all seven views of the first window: working the film out had taken 7 of the title card's 10 s; no test had
/// played the film with that much time gone before its first frame.
@Suite("Film: the whole way loaded at the start")
struct FilmLoadAheadTests {
    static let flight = FilmOpenMapTests.flight

    struct Played {
        var visited = Set<FilmCamera>()
        /// The screen's time from the first frame until the map showed, and how long the film stood still for it.
        var revealed = 0.0
        var stood = 0.0
        var playback: FilmPlayback
    }

    /// Plays the beginning until the map shows; the title card appeared `before` seconds before the first frame.
    static func begin(drawSeconds: Double, before: Double = 7) -> Played {
        var played = Played(playback: FilmPlayback(flight, titleSince: -before))
        var map = FilmPlaybackTests.SlowMap(seconds: drawSeconds)
        map.show(flight.camera(at: flight.start), at: 0)
        var now = 0.0
        while played.playback.time <= 0.01, now < 60 {
            let drawn = map.drawn(at: now), last = played.playback.time
            let frame = played.playback.frame(at: now, drawn: drawn)
            if drawn, let camera = map.camera { played.visited.insert(camera) }
            if played.playback.isWarm, played.playback.time == last { played.stood += 1.0 / 60 }
            map.show(frame.camera, at: now)
            now += 1.0 / 60
        }
        played.revealed = now
        return played
    }

    @Test("Every later view where Apple's map shows itself is near one the hidden map visits at the start, the picture at the reveal last")
    func wholeWay() throws {
        let window = try #require(Self.flight.preloads.first)
        #expect(window.ahead >= 6 && window.views.last == Self.flight.camera(at: 0))
        for (index, later) in Self.flight.preloads.enumerated().dropFirst() {
            // Higher up the flights' own pictures of the ground lie over the map (`groundShots`).
            for view in later.views where view.distance <= TripFlight.aheadFarthest {
                #expect(window.views.contains { TripFlight.isNear($0, view) }, "window \(index): a view is not loaded at the start")
            }
        }
        let rise = try #require(Self.flight.preloads.last?.views.first)
        #expect(window.views.contains(rise), "the whole trip at the end")
        #expect(window.views.dropLast().filter { $0.distance > TripFlight.aheadFarthest }.count <= Self.flight.preloads[0].views.count - window.ahead + 1)
    }

    /// Recording 50961707574 came to 16 of 33 views, never to Siena's: without its reading the picture of the ground lay 13
    /// points beside Apple's map („Doppelbild“, Z365).
    @Test("The landings come first, so the app reads at each how high Apple aims, also on a slow map")
    func landingsFirst() throws {
        let window = try #require(Self.flight.preloads.first), aim = FilmAim(stops: Self.flight.stops)
        let landings = Self.flight.stops.indices.filter { !Self.flight.passing.contains($0) }
        let ahead = window.views.dropLast().suffix(window.ahead)
        let read = Set(window.views.prefix(window.views.count - 1 - window.ahead + landings.count).compactMap { aim.stop(lookedAtBy: $0) })
        #expect(read.isSuperset(of: landings), "read \(read.sorted()) of \(landings), \(ahead.count) ahead")
        let slow = Self.begin(drawSeconds: 0.8), seen = Set(slow.visited.compactMap { aim.stop(lookedAtBy: $0) })
        #expect(seen.isSuperset(of: landings), "seen \(seen.sorted()) of \(landings)")
    }

    @Test("The film sets off once the pictures of the ground are taken, at the latest after 15 s, and never waits for them later")
    func waitsForTheGround() {
        for taken in [9.0, 14, 100] {
            var playback = FilmPlayback(Self.flight, titleSince: 0), now = 0.0, stood = 0.0
            while playback.time <= 0.01, now < 60 {
                _ = playback.frame(at: now, drawn: true, grounds: now >= taken)
                now += 1.0 / 60
            }
            #expect(now >= min(taken, FilmTimeline.longestLoad) - 0.1 && now < max(min(taken, FilmTimeline.longestLoad) + 0.6, 11), "\(taken): \(now) s")
            while playback.time < 20, now < 90 {
                let last = playback.time
                _ = playback.frame(at: now, drawn: true, grounds: false)
                if playback.time == last { stood += 1.0 / 60 }
                now += 1.0 / 60
            }
            #expect(stood < 0.1, "stood \(stood) s")
        }
    }

    @Test("A map drawing each view in 0.2 s has the whole way in 15 s, though the film took 7 s to work out")
    func quickMap() throws {
        let window = try #require(Self.flight.preloads.first), played = Self.begin(drawSeconds: 0.2)
        #expect(played.playback.preloader.skipped == 0 && played.playback.preloader.timedOut == 0)
        #expect(played.visited.isSuperset(of: window.views))
        #expect(played.revealed < FilmTimeline.longestLoad + 0.1, "\(played.revealed) s")
    }

    @Test("A slower map loads the first flight and as much of the way as fits; never longer than 15 s")
    func slowerMap() throws {
        let window = try #require(Self.flight.preloads.first), played = Self.begin(drawSeconds: 0.8)
        #expect(played.visited.isSuperset(of: window.views.dropLast(window.ahead + 1)))
        #expect(played.playback.preloader.skipped > 0 && played.playback.preloader.drawn >= 14)
        #expect(played.revealed <= FilmTimeline.longestLoad + 0.1, "\(played.revealed) s")
        #expect(played.playback.timeline.waits.allSatisfy { $0.mapDrawn })
    }

    @Test("A map that draws at once: the film begins as fast as its opening")
    func fastMap() {
        let played = Self.begin(drawSeconds: 0.05)
        #expect(played.stood < 1.5 && played.revealed < 11, "\(played.revealed) s, stood \(played.stood) s")
    }

    @Test("Without a network the way ahead is left out after two views, and the film goes on after 15 s at most")
    func offline() {
        var preloader = FilmPreloader([FilmPreload(start: 0, reveal: 9, views: (1...9).map { FilmPreloaderTests.camera(Double($0)) }, ahead: 7)])
        var now = 0.0, seen: [Double] = []
        while now < 12 {
            if let view = preloader.camera(at: 1, now: now, drawn: false), seen.last != view.distance { seen.append(view.distance) }
            now += 1.0 / 60
        }
        // The first flight's view, that one once more, two of later flights, then the picture at the reveal.
        #expect(seen == [1, 1, 2, 3, 9] || seen == [1, 2, 3, 9])
        #expect(!preloader.isBusy && preloader.skipped == 5)
        let played = Self.begin(drawSeconds: 100)
        #expect(played.revealed <= FilmTimeline.longestLoad + 0.1, "\(played.revealed) s")
    }
}
