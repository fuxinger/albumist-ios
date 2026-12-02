import Foundation
import Testing
@testable import AlbumistMap

/// The film's clock in the app (`FilmTimeline`) and what the report says about it (`FilmMeasurement`).
///
/// Test gaps closed (Fuchs 2.12.2026 on the second film: "es ruckelt noch etwas und 3D baut sich nicht schnell genug
/// auf"): nothing waited for Apple's map before it showed, a late frame made the camera jump, and the report had no
/// line about how the film played on the iPhone.
@Suite("Film clock")
struct FilmTimelineTests {
    /// Frames at 60 a second from `from` for `seconds`, the map drawn as `drawn` says at each screen time.
    static func run(_ timeline: inout FilmTimeline, from: Double, seconds: Double, drawn: (Double) -> Bool = { _ in true })
        -> [(now: Double, time: Double)] {
        var shown: [(now: Double, time: Double)] = []
        var now = from
        while now <= from + seconds {
            shown.append((now, timeline.advance(to: now, mapDrawn: drawn(now))))
            now += 1.0 / 60
        }
        return shown
    }

    @Test("It runs with the screen's clock from the start under the cover to the end, and stops there")
    func runsToTheEnd() {
        var timeline = FilmTimeline(start: -2, end: 10, reveals: [0, 5])
        let shown = Self.run(&timeline, from: 100, seconds: 13)
        #expect(shown.first?.time == -2)
        #expect(abs((shown.first { $0.now >= 107 - 1e-9 }?.time ?? 0) - 5) < 0.02)
        #expect(timeline.isFinished && timeline.time == 10)
        #expect(timeline.waits.isEmpty)
        for (a, b) in zip(shown, shown.dropFirst()) { #expect(b.time >= a.time) }
    }

    @Test("At a reveal it waits for the map, at most four seconds, and goes on from there without a jump")
    func waitsForTheMap() throws {
        var timeline = FilmTimeline(start: -1, end: 20, reveals: [0, 8])
        // The map is drawn 1.5 s after the film reaches 0 (screen time 51), and never at the second reveal.
        let shown = Self.run(&timeline, from: 50, seconds: 16) { now in now >= 52.5 && now < 55 }
        let atZero = shown.filter { abs($0.time) < 1e-9 }
        #expect(atZero.count > 80 && atZero.count < 95)
        let atEight = shown.filter { abs($0.time - 8) < 1e-9 }
        #expect(atEight.count > 235 && atEight.count < 245)
        #expect(timeline.waits.count == 2)
        let first = try #require(timeline.waits.first), second = try #require(timeline.waits.last)
        #expect(first.mapDrawn && abs(first.seconds - 1.5) < 0.05)
        #expect(!second.mapDrawn && abs(second.seconds - FilmTimeline.longestWait) < 0.05)
        for (a, b) in zip(shown, shown.dropFirst()) { #expect(b.time - a.time < 1.0 / 60 + 1e-9) }
    }

    @Test("A late frame never makes the film jump: it moves on by at most a fifteenth of a second")
    func lateFrameDoesNotJump() {
        var timeline = FilmTimeline(start: 0, end: 30, reveals: [])
        _ = timeline.advance(to: 10, mapDrawn: true)
        _ = timeline.advance(to: 10.5, mapDrawn: true)
        #expect(abs(timeline.time - FilmTimeline.longestStep) < 1e-9)
        _ = timeline.advance(to: 10.5 + 1.0 / 60, mapDrawn: true)
        #expect(abs(timeline.time - FilmTimeline.longestStep - 1.0 / 60) < 1e-9)
    }

    @Test("Paused it stands still, also for a long while; going on carries on from the same moment")
    func pauseAndResume() {
        var timeline = FilmTimeline(start: 0, end: 30, reveals: [12])
        _ = Self.run(&timeline, from: 0, seconds: 5)
        let paused = timeline.time
        timeline.pause()
        _ = Self.run(&timeline, from: 5, seconds: 60)
        #expect(timeline.time == paused)
        timeline.resume()
        _ = timeline.advance(to: 200, mapDrawn: true)
        #expect(timeline.time == paused)
        _ = timeline.advance(to: 200 + 1.0 / 60, mapDrawn: true)
        #expect(abs(timeline.time - paused - 1.0 / 60) < 1e-9)
    }

    @Test("Paused while it waits for the map, the wait starts again when it goes on")
    func pauseWhileWaiting() {
        var timeline = FilmTimeline(start: 0, end: 30, reveals: [1])
        _ = Self.run(&timeline, from: 0, seconds: 2) { _ in false }
        #expect(timeline.isWaiting && timeline.time == 1)
        timeline.pause()
        timeline.resume()
        #expect(!timeline.isWaiting)
        _ = Self.run(&timeline, from: 10, seconds: 1) { _ in false }
        #expect(timeline.isWaiting && timeline.time == 1)
        _ = Self.run(&timeline, from: 11.1, seconds: 0.1) { _ in true }
        #expect(!timeline.isWaiting && timeline.time > 1)
        #expect(timeline.waits.count == 1)
    }

    @Test("Under the title card it waits for the map up to ten seconds (Fuchs: am Anfang noch nicht alles geladen)")
    func waitsLongerUnderTheTitleCard() throws {
        var timeline = FilmTimeline(start: -2.6, end: 30, reveals: [0, 8])
        _ = Self.run(&timeline, from: 0, seconds: 20) { _ in false }
        let first = try #require(timeline.waits.first)
        #expect(!first.mapDrawn && abs(first.seconds - FilmTimeline.longestIntroWait) < 0.05)
        #expect(FilmTimeline.longestIntroWait == 10 && FilmTimeline.longestWait == 4)
    }

    @Test("The real film waits once under the cover and once after each photo")
    func realFilm() {
        let flight = TripFlight(stops: TripFlightTests.stops(30), home: TripFlightTests.home)
        let timeline = FilmTimeline(flight)
        #expect(timeline.reveals.count == flight.visits.count + 1)
        #expect(timeline.reveals.first == 0 && timeline.start < 0 && timeline.end == flight.duration)
    }

    @Test("The report counts frames, slow frames and hitches, waits and photos, and names no place")
    func measurement() {
        var measured = FilmMeasurement(stops: 3, calm: false, length: 48.46)
        var now = 0.0
        for index in 0..<600 {
            measured.frame(at: now)
            now += index == 100 ? 0.04 : index == 200 ? 0.12 : 1.0 / 60
        }
        measured.paused()
        measured.frame(at: now + 30)
        measured.take([FilmTimeline.Wait(seconds: 1.2, mapDrawn: true), FilmTimeline.Wait(seconds: 3, mapDrawn: false)])
        measured.photosAsked = 3
        measured.photosSharp = 2
        measured.photosMissing = 1
        measured.finished = true
        #expect(measured.frames == 601 && measured.slowFrames == 2 && measured.hitches == 1 && measured.longestFrame == 120)
        #expect(measured.lines == [
            "map film last: stops 3, calm no, length 48.5 s, played 10.1 s, to the end",
            "map film frames 601, 59 a second, slow 2, hitches 1, longest 120 ms",
            "map film waits for the map 2 (4.2 s), shown undrawn 1; photos 2 sharp of 3, missing 1; hidden map views drawn 0, skipped 0",
            "map film parts: intro -; flight -; photo -; ending -",
        ])
        let decoded = try? JSONDecoder().decode(FilmMeasurement.self, from: JSONEncoder().encode(measured))
        #expect(decoded?.lines == measured.lines)
    }

    @Test("The report says how smoothly each part played: title card, flights, photos, closing titles")
    func measurementByPart() {
        var measured = FilmMeasurement(stops: 3, calm: false, length: 50)
        var now = 0.0
        for index in 0..<240 {
            let part: FilmPart = index < 60 ? .intro : index < 120 ? .flight : index < 180 ? .photo : .ending
            measured.frame(at: now, part: part)
            now += index == 150 ? 0.09 : 1.0 / 60
        }
        measured.preloadDrawn = 14
        measured.preloadSkipped = 1
        #expect(measured.lines[2].hasSuffix("hidden map views drawn 14, skipped 1"))
        #expect(measured.lines[3] == "map film parts: intro 60 a second, hitches 0, longest 17 ms; flight 60 a second, hitches 0, longest 17 ms; "
            + "photo 56 a second, hitches 1, longest 90 ms; ending 60 a second, hitches 0, longest 17 ms")
        let decoded = try? JSONDecoder().decode(FilmMeasurement.self, from: JSONEncoder().encode(measured))
        #expect(decoded?.lines == measured.lines)
    }
}
