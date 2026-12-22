import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// The film's clock and the hidden map together (`FilmPlayback`), played at 60 frames a second against a map that
/// takes its time to draw each new picture, as Apple's 3D map does on the iPhone (first recording from the app,
/// 2.12.2026: grey for 4 s on the way down, never visited before it showed).
@Suite("Film playback with a slow map")
struct FilmPlaybackTests {
    /// A map that needs `seconds` to draw each new camera; standing still, it stays drawn.
    struct SlowMap {
        let seconds: Double
        var camera: FilmCamera?
        var movedAt = -Double.infinity

        mutating func show(_ next: FilmCamera, at now: Double) {
            guard next != camera else { return }
            camera = next
            movedAt = now
        }

        func drawn(at now: Double) -> Bool { now - movedAt >= seconds }
    }

    struct Run {
        var playback: FilmPlayback
        /// The screen's time each reveal was passed, and whether the map had drawn its picture then.
        var passed: [(reveal: Double, drawn: Bool)] = []
        /// Frames where the map showed a view that was not the film's own camera.
        var shownHidden: [Double] = []
        var seconds = 0.0
    }

    /// Plays `flight` to its end (at most 10 minutes of screen time).
    static func play(_ flight: TripFlight, drawSeconds: Double) -> Run {
        var run = Run(playback: FilmPlayback(flight))
        var map = SlowMap(seconds: drawSeconds)
        map.show(flight.camera(at: flight.start), at: 0)
        var now = 0.0
        var nextReveal = 0
        let reveals = flight.reveals.filter { $0 > flight.start }.sorted()
        while !run.playback.isFinished && now < 600 {
            let drawn = map.drawn(at: now)
            let before = run.playback.time
            let frame = run.playback.frame(at: now, drawn: drawn)
            if nextReveal < reveals.count, before <= reveals[nextReveal], run.playback.time > reveals[nextReveal] {
                run.passed.append((reveals[nextReveal], drawn && map.camera == flight.camera(at: reveals[nextReveal])))
                nextReveal += 1
            }
            if TripFlightTests.mapShows(frame), run.playback.isVisiting || frame.camera != flight.camera(at: run.playback.time) {
                run.shownHidden.append(run.playback.time)
            }
            map.show(frame.camera, at: now)
            now += 1.0 / 60
        }
        run.seconds = now
        return run
    }

    @Test("A map that draws each picture in 0.4 s: every view visited and drawn, the film waits only for it",
          arguments: TripFlightTests.lengths)
    func quickMap(km: Double) {
        let flight = TripFlightTests.film(km)
        let run = Self.play(flight, drawSeconds: 0.4)
        #expect(run.playback.isFinished)
        #expect(run.shownHidden.isEmpty, "\(km) km: the map showed a hidden view at \(run.shownHidden.prefix(3))")
        #expect(run.passed.count == flight.reveals.count)
        for pass in run.passed {
            #expect(pass.drawn, "\(km) km: the map showed at \(pass.reveal) s before it had drawn its picture")
        }
        let preloader = run.playback.preloader
        #expect(preloader.skipped == 0, "\(km) km: \(preloader.skipped) views left undrawn")
        #expect(preloader.drawn == flight.preloads.reduce(0) { $0 + $1.views.count - 1 })
        #expect(run.playback.timeline.waits.allSatisfy { $0.mapDrawn })
        // Under the title card it waits as long as the first flight's views take, never 10 s.
        let intro = flight.preloads[0].views.count
        #expect(run.playback.timeline.waits.first.map { $0.seconds < Double(intro) * 0.45 } ?? true)
    }

    @Test("A map that never manages a picture in time: the film still plays to its end, never showing a hidden view",
          arguments: TripFlightTests.lengths)
    func slowMap(km: Double) {
        let flight = TripFlightTests.film(km)
        let run = Self.play(flight, drawSeconds: 30)
        #expect(run.playback.isFinished)
        #expect(run.shownHidden.isEmpty, "\(km) km: the map showed a hidden view at \(run.shownHidden.prefix(3))")
        let waits = run.playback.timeline.waits
        #expect(waits.count == flight.reveals.count)
        #expect(waits.allSatisfy { !$0.mapDrawn })
        // 10 s of title card in all, 4 s at each photo, and not a frame more.
        #expect(abs(run.playback.timeline.titleSeconds - FilmTimeline.longestTitle) < 0.05)
        for wait in waits.dropFirst() { #expect(abs(wait.seconds - FilmTimeline.longestWait) < 0.05) }
        #expect(run.seconds < flight.duration - flight.start + waits.reduce(0) { $0 + $1.seconds } + 1)
    }

    @Test("Each window the map has its last view, the picture at the reveal, at least 2.5 s before the film goes on")
    func lastViewHasTime() {
        let flight = TripFlightTests.film(3_000)
        // Slower than `longestView`: every view is left undrawn after 2.5 s.
        var playback = FilmPlayback(flight)
        var now = 0.0, lastViewSince: [Int: Double] = [:], left: [Int: Double] = [:]
        while !playback.isFinished && now < 600 {
            _ = playback.frame(at: now, drawn: false)
            if let position = playback.preloader.position {
                let last = flight.preloads[position.window].views.count - 1
                if position.view == last, lastViewSince[position.window] == nil { lastViewSince[position.window] = now }
                left[position.window] = now
            }
            now += 1.0 / 60
        }
        #expect(lastViewSince.count == flight.preloads.count)
        for (window, since) in lastViewSince {
            #expect((left[window] ?? 0) - since >= FilmPreloader.lastViewTime - 0.05, "window \(window): last view too short")
        }
    }

    @Test("Building the map holds the screen 2.2 s at the start (the Mac proof): the film and the hidden map wait for the screen")
    func stallAtTheStart() {
        let flight = TripFlightTests.film(300)
        var playback = FilmPlayback(flight, titleSince: -1.5)
        // A map that draws a new picture in 0.4 s of its own time, and draws nothing while the screen stands still.
        var map = SlowMap(seconds: 0.4)
        var now = 0.0, frames = 0
        while !playback.isFinished && now < 600 {
            let mapTime = now < 2.2 ? now : now - 2.2
            let frame = playback.frame(at: now, drawn: map.drawn(at: mapTime))
            map.show(frame.camera, at: mapTime)
            frames += 1
            now = frames == 1 ? 2.2 : now + 1.0 / 60
        }
        #expect(playback.isFinished)
        #expect(abs(playback.timeline.warmUp - (2.2 + Double(FilmTimeline.warmFrames) / 60)) < 1e-6)
        #expect(playback.preloader.timedOut == 0 && playback.preloader.skipped == 0)
        var measured = FilmMeasurement(stops: flight.stops.count)
        measured.take(playback)
        #expect(measured.warmUp == 2_250 && measured.preloadUndrawn == 0 && measured.waitsTimedOut == 0)
        // 1.5 s before the first frame, the 2.25 s until the screen ran, the cover's 2.6 s, the wait: at most 10 s.
        #expect(measured.titleCard >= 1.5 + 2.25 + 2.6 - 0.02 && measured.titleCard <= FilmTimeline.longestTitle + 0.02)
    }

    /// The fourth recording (Mac, 2.12.2026): under the title card the map was still being built and the first view the
    /// hidden map visited stayed undrawn for 2.5 s; the title card's ten seconds ran short, and the hidden map left out
    /// the views it had not reached yet: the climb from home, whose edges then showed blurred for 0.2 s right after the
    /// map appeared (acceptance list point 6).
    @Test("Short of time under the title card, the hidden map leaves out views of the way down, never the climb shown first")
    func climbFirstWhenShortOfTime() throws {
        let flight = TripFlightTests.film(300)
        let first = try #require(TripFlightTests.flights(flight).first)
        // As in the fourth recording: the film starts 2.7 s after the title card appeared; the map draws nothing in its
        // first 2.6 s, then each new picture in 0.45 s.
        var playback = FilmPlayback(flight, titleSince: -2.65)
        var map = SlowMap(seconds: 0.45)
        map.show(flight.camera(at: flight.start), at: 0)
        var drawnViews: [FilmCamera] = []
        var now = 0.0
        while playback.time <= 0 && now < 30 {
            let drawn = now >= 2.6 && map.drawn(at: now)
            if drawn, let shown = map.camera, !drawnViews.contains(shown) { drawnViews.append(shown) }
            let frame = playback.frame(at: now, drawn: drawn)
            map.show(frame.camera, at: now)
            now += 1.0 / 60
        }
        #expect(playback.preloader.skipped > 0, "the title card had time enough: the test shows nothing")
        // When the film passes each view: the views are the flight's own cameras, sampled as `preloadViews` does.
        let samples = max(Int((first.duration * 30).rounded(.up)), 2)
        let times = (0...samples).map { first.start + first.duration * Double($0) / Double(samples) }
        let top = TripFlightTests.topTime(first)
        for view in flight.preloads[0].views {
            let t = try #require(times.first { first.camera(at: $0) == view })
            if t > first.start, t <= top {
                #expect(drawnViews.contains(view), "the climb's view at \(Int(view.distance / 1_000)) km (\(t) s) left undrawn")
            }
        }
    }

    @Test("The calm version waits under the title card for its one picture")
    func calm() {
        let flight = TripFlight(stops: TripFlightTests.stops(30), home: TripFlightTests.home, calm: true)
        let run = Self.play(flight, drawSeconds: 0.4)
        #expect(run.playback.isFinished && run.shownHidden.isEmpty)
        #expect(run.passed.allSatisfy { $0.drawn })
    }

    @Test("Under the title card the line grows with the views and is full once the film goes on")
    func titleLine() {
        let flight = TripFlightTests.film(300)
        var playback = FilmPlayback(flight)
        var map = SlowMap(seconds: 0.4)
        var now = 0.0, last = 0.0
        while playback.time <= 0 && now < 30 {
            let frame = playback.frame(at: now, drawn: map.drawn(at: now))
            map.show(frame.camera, at: now)
            #expect(playback.loaded() >= last && playback.loaded() < 1 || playback.time > 0)
            #expect(playback.time > 0 || playback.loaded(grounds: 0.1) == min(playback.loaded(), 0.1))
            last = playback.loaded()
            now += 1.0 / 60
        }
        #expect(playback.loaded() == 1 && playback.loaded(grounds: 0.4) == 1)
    }

    /// Beginning A played until the paper has gone (`playPaper`).
    struct PaperRun {
        var playback: FilmPlayback
        /// The screen's time the paper's line got its place (nil: never), and the film's time then.
        var placed: Double?
        var placedAt: Double?
        /// The screen's time the film started.
        var started: Double?
        /// The views the map showed before the line had its place, and how many it visited under the paper.
        var before = Set<FilmCamera>()
        var visited = 0
    }

    /// Plays beginning A until the paper has gone, the app's way (`FilmPlayer.tick`): the paper's line has its place
    /// once the map has drawn the paper's camera and its markers stood `FilmLight.settle` (0.6 s) on that picture, two
    /// frames in a row (`FilmMap.placePaper`); the film may start then (`FilmTimeline.longestReady`).
    static func playPaper(drawSeconds: Double) throws -> PaperRun {
        let flight = TripFlight(stops: TripFlightTests.stops(30), home: TripFlightTests.home, opening: .signature, edition: .journey)
        let paperView = try #require(flight.preloads.first?.views.first)
        var run = PaperRun(playback: FilmPlayback(flight))
        var map = SlowMap(seconds: drawSeconds)
        map.show(flight.camera(at: flight.start), at: 0)
        var now = 0.0, settledFrames = 0
        var cameras: [FilmCamera] = []
        while run.playback.time < TripFlight.paperFade && now < 60 {
            if run.placed == nil {
                let settled = map.camera == paperView && map.drawn(at: now - 0.6)
                settledFrames = settled ? settledFrames + 1 : 0
                if settledFrames >= 2 { (run.placed, run.placedAt) = (now, run.playback.time) }
            }
            let frame = run.playback.frame(at: now, drawn: map.drawn(at: now), ready: run.placed != nil)
            if run.started == nil, run.playback.isWarm { run.started = now }
            if run.placed == nil { run.before.insert(frame.camera) }
            if run.playback.isVisiting, cameras.last != frame.camera { cameras.append(frame.camera) }
            map.show(frame.camera, at: now)
            now += 1.0 / 60
        }
        run.visited = cameras.count
        return run
    }

    @Test("Beginning A starts once the paper's line has its place on the drawn map, at most two seconds after its first frame")
    func paperWaitsForItsPlace() throws {
        let flight = TripFlight(stops: TripFlightTests.stops(30), home: TripFlightTests.home, opening: .signature, edition: .journey)
        let paperView = try #require(flight.preloads.first?.views.first)
        #expect(flight.preloads.first?.start == flight.start && flight.preloads.first?.views.last == paperView)
        // The map draws the paper's camera in 0.2 s, its markers stand 0.6 s: the line has its place before the light
        // draws, the film starts with it, and no other view showed before (Mac run 47211920293: placed from the map's
        // first picture, the line moved 6.7 points while the light drew it).
        let quick = try Self.playPaper(drawSeconds: 0.2)
        let placed = try #require(quick.placed), started = try #require(quick.started)
        #expect(quick.placedAt == flight.start)
        #expect(placed >= 0.8 && placed < 0.9 && started >= placed && started - placed < 0.05)
        #expect(quick.before == [paperView])
        // Then the hidden map visits the descent's views as before and is back on the paper's camera as the paper goes.
        #expect(quick.visited >= 3 && quick.playback.preloader.drawn >= 2)
        // A map that never draws: the film starts after `FilmTimeline.longestReady` all the same, the paper with its
        // time alone meanwhile, and the hidden map visits the rest.
        let never = try Self.playPaper(drawSeconds: 100)
        let late = try #require(never.started)
        #expect(never.placed == nil && never.visited >= 2)
        #expect(late >= FilmTimeline.longestReady && late < FilmTimeline.longestReady + 0.05)
    }
}
