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

    /// The film starts after `FilmTimeline.warmFrames` frames at the screen's pace: at 60 a second, this much later.
    static let warm = Double(FilmTimeline.warmFrames) / 60

    @Test("It runs with the screen's clock from the start under the cover to the end, and stops there")
    func runsToTheEnd() {
        var timeline = FilmTimeline(start: -2, end: 10, reveals: [0, 5])
        let shown = Self.run(&timeline, from: 100, seconds: 13)
        #expect(shown.first?.time == -2)
        #expect(timeline.isWarm && abs(timeline.warmUp - Self.warm) < 1e-9)
        #expect(abs((shown.first { $0.now >= 107 - 1e-9 }?.time ?? 0) - (5 - Self.warm)) < 0.02)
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
        #expect(first.mapDrawn && abs(first.seconds - (1.5 - Self.warm)) < 0.02)
        #expect(!second.mapDrawn && abs(second.seconds - FilmTimeline.longestWait) < 0.05)
        for (a, b) in zip(shown, shown.dropFirst()) { #expect(b.time - a.time < 1.0 / 60 + 1e-9) }
    }

    @Test("A late frame never makes the film jump: it moves on by at most a fifteenth of a second")
    func lateFrameDoesNotJump() {
        var timeline = FilmTimeline(start: 0, end: 30, reveals: [])
        for frame in 0...FilmTimeline.warmFrames { _ = timeline.advance(to: 10 + Double(frame) / 60, mapDrawn: true) }
        #expect(timeline.isWarm && timeline.time == 0)
        let now = 10 + Self.warm
        _ = timeline.advance(to: now + 0.5, mapDrawn: true)
        #expect(abs(timeline.time - FilmTimeline.longestStep) < 1e-9)
        _ = timeline.advance(to: now + 0.5 + 1.0 / 60, mapDrawn: true)
        #expect(abs(timeline.time - FilmTimeline.longestStep - 1.0 / 60) < 1e-9)
    }

    @Test("It starts once the screen runs smoothly: building the map held the screen 2.2 s on the Mac (numbers stood at 0)")
    func startsWhenTheScreenRuns() {
        var timeline = FilmTimeline(start: -2.6, end: 30, reveals: [0])
        _ = timeline.advance(to: 50, mapDrawn: true)
        // No frame for 2.2 s, then the screen's pace again.
        _ = timeline.advance(to: 52.2, mapDrawn: true)
        for frame in 1...FilmTimeline.warmFrames {
            #expect(!timeline.isWarm && timeline.time == -2.6)
            _ = timeline.advance(to: 52.2 + Double(frame) / 60, mapDrawn: true)
        }
        #expect(timeline.isWarm && timeline.time == -2.6)
        #expect(abs(timeline.warmUp - (2.2 + Self.warm)) < 1e-9)
        _ = timeline.advance(to: 52.2 + Self.warm + 1.0 / 60, mapDrawn: true)
        #expect(abs(timeline.time - (-2.6 + 1.0 / 60)) < 1e-9)

        // A screen that never runs smoothly (a frame each 0.125 s): it starts after 4 s all the same.
        var slow = FilmTimeline(start: -2.6, end: 30, reveals: [0])
        var frame = 0
        while !slow.isWarm && frame < 100 {
            _ = slow.advance(to: Double(frame) * 0.125, mapDrawn: true)
            frame += 1
        }
        #expect(slow.warmUp == FilmTimeline.longestWarmUp && frame == 33)
        // A pause while it warms up does not count.
        var paused = FilmTimeline(start: -2.6, end: 30, reveals: [0])
        _ = paused.advance(to: 0, mapDrawn: true)
        paused.pause()
        paused.resume()
        _ = paused.advance(to: 60, mapDrawn: true)
        #expect(!paused.isWarm && paused.warmUp == 0)
    }

    @Test("Beginning A starts once the paper's line has its place, at most two seconds after the first frame")
    func waitsForThePapersLine() {
        // The line has its place 0.9 s after the first frame: the film starts with that frame, the paper still whole.
        var timeline = FilmTimeline(start: -4.3, end: 30, reveals: [0])
        var frame = 0
        while !timeline.isWarm && frame < 600 {
            _ = timeline.advance(to: Double(frame) / 60, mapDrawn: true, ready: frame >= 54)
            frame += 1
        }
        #expect(timeline.time == -4.3 && frame == 55 && abs(timeline.warmUp - 0.9) < 1e-9)
        // A line that never gets its place: the film starts after `longestReady` all the same.
        var never = FilmTimeline(start: -4.3, end: 30, reveals: [0])
        frame = 0
        while !never.isWarm && frame < 600 {
            _ = never.advance(to: Double(frame) / 60, mapDrawn: true, ready: false)
            frame += 1
        }
        #expect(never.warmUp >= FilmTimeline.longestReady && never.warmUp < FilmTimeline.longestReady + 1.0 / 60 + 1e-9)
        // Its place before the screen runs smoothly: the film waits for the screen as before (`warmFrames`).
        var early = FilmTimeline(start: -4.3, end: 30, reveals: [0])
        for frame in 0...FilmTimeline.warmFrames { _ = early.advance(to: Double(frame) / 60, mapDrawn: true, ready: true) }
        #expect(early.isWarm && abs(early.warmUp - Self.warm) < 1e-9)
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

    /// Second check, 2.12.2026 (M1): a pause while waiting threw the time waited away; it was in no report, and after
    /// "Fortsetzen" a full 4 s began again.
    @Test("Paused while it waits for the map, the wait goes on where it stood, the pause not counted")
    func pauseWhileWaiting() throws {
        var timeline = FilmTimeline(start: 0, end: 30, reveals: [1])
        let shown = Self.run(&timeline, from: 0, seconds: 2.5) { _ in false }
        #expect(timeline.isWaiting && timeline.time == 1)
        let since = try #require(shown.first { $0.time == 1 }?.now)
        let paused = try #require(shown.last?.now)
        timeline.pause(at: paused)
        timeline.resume(at: 60)
        #expect(timeline.isWaiting && abs(timeline.waited(at: 60) - (paused - since)) < 1e-9)
        // The map never draws: the wait ends 4 s after it began, the minute's pause not counted.
        _ = Self.run(&timeline, from: 60, seconds: FilmTimeline.longestWait) { _ in false }
        let wait = try #require(timeline.waits.first)
        #expect(timeline.waits.count == 1 && !wait.mapDrawn && abs(wait.seconds - FilmTimeline.longestWait) < 0.02)
        #expect(!timeline.isWaiting && timeline.time > 1)
        // Drawn during the pause: the wait ends at the first frame after it, with the time waited before.
        var drawn = FilmTimeline(start: 0, end: 30, reveals: [1])
        _ = Self.run(&drawn, from: 0, seconds: 2.5) { _ in false }
        drawn.pause(at: 2.5)
        drawn.resume(at: 60)
        _ = drawn.advance(to: 60, mapDrawn: true)
        let first = try #require(drawn.waits.first)
        #expect(first.mapDrawn && first.seconds < 2 && !drawn.isWaiting)
    }

    @Test("The title card stays until the map is drawn, at most ten seconds in all from when it appeared, pauses not counted")
    func titleCardAtMostTenSeconds() throws {
        #expect(FilmTimeline.longestTitle == 10 && FilmTimeline.longestWait == 4)
        // The title card appeared 1.5 s before the film's first frame (the film was worked out and its map built).
        var timeline = FilmTimeline(start: -2.6, end: 30, reveals: [0, 8], titleSince: -1.5)
        #expect(timeline.isUnderTitle && timeline.waitLeft(at: -1.5) == FilmTimeline.longestTitle)
        _ = Self.run(&timeline, from: 0, seconds: 5) { _ in false }
        // Under the title card the film waits ...
        #expect(timeline.isWaiting && timeline.time == 0)
        let left = try #require(timeline.waitLeft(at: 5))
        #expect(abs(left - (FilmTimeline.longestTitle - 6.5)) < 0.02)
        // ... a pause of a minute does not count ...
        timeline.pause()
        timeline.resume()
        _ = Self.run(&timeline, from: 70, seconds: 10) { _ in false }
        let first = try #require(timeline.waits.first)
        #expect(!first.mapDrawn && !timeline.isUnderTitle)
        // ... and it shows the map 10 s after the title card appeared, the minute not counted.
        #expect(abs(timeline.titleSeconds - FilmTimeline.longestTitle) < 0.02)
        #expect(timeline.waitLeft(at: 80) == nil)

        // A map drawn in time: the title card goes after its 2.6 s and the screen's first frames.
        var quick = FilmTimeline(start: -2.6, end: 30, reveals: [0, 8])
        _ = Self.run(&quick, from: 0, seconds: 4) { _ in true }
        #expect(quick.waits.isEmpty && !quick.isUnderTitle)
        #expect(abs(quick.titleSeconds - (2.6 + Self.warm)) < 0.02)
    }

    /// Acceptance list point 14 ("Anhalten und Schließen sind jederzeit da"): in the fourth recording the pause button
    /// came only once the film was worked out, a second after the tap. Now it is there from the tap on; a pause before
    /// the film's first frame must not use up the title card's ten seconds.
    @Test("Paused before its first frame, the pause does not count toward the title card's ten seconds")
    func pausedBeforeTheFirstFrame() throws {
        // The title card appeared at -3; paused at -2, before the film was worked out; going on a minute later.
        var timeline = FilmTimeline(start: -2.6, end: 30, reveals: [0, 8], titleSince: -3)
        timeline.pause(at: -2)
        #expect(!timeline.isRunning && timeline.titleSeconds == 1)
        _ = Self.run(&timeline, from: 0, seconds: 30) { _ in false }
        #expect(timeline.time == -2.6 && !timeline.isWarm && timeline.titleSeconds == 1)
        timeline.resume(at: 60)
        _ = Self.run(&timeline, from: 60.5, seconds: 5) { _ in false }
        // 1 s before the pause, 0.5 s until the first frame after it, then 5 s of frames.
        let left = try #require(timeline.waitLeft(at: 65.5))
        #expect(abs(left - (FilmTimeline.longestTitle - 6.5)) < 0.02)
        // The map never draws: the film shows it 10 s of title card in all after the card appeared, the minute not counted.
        let shown = Self.run(&timeline, from: 65.5 + 1.0 / 60, seconds: 5) { _ in false }
        let revealed = try #require(shown.first { $0.time > 0 })
        #expect(abs(revealed.now - 69) < 0.05)
        #expect(timeline.waits.count == 1 && !timeline.isUnderTitle)

        // Paused and going on again before the first frame: only the time it stood still is left out.
        var twice = FilmTimeline(start: -2.6, end: 30, reveals: [0, 8], titleSince: 0)
        twice.pause(at: 1)
        twice.resume(at: 10)
        twice.pause(at: 12)
        twice.resume(at: 20)
        _ = twice.advance(to: 21, mapDrawn: false)
        #expect(abs(twice.titleSeconds - 4) < 1e-9)
    }

    @Test("At a photo's reveal the film says how long it still waits at most: 4 s, less each frame")
    func waitLeftAtAPhoto() {
        var timeline = FilmTimeline(start: 0, end: 30, reveals: [2])
        _ = Self.run(&timeline, from: 0, seconds: 1) { _ in false }
        #expect(!timeline.isUnderTitle && timeline.waitLeft(at: 1) == nil)
        let shown = Self.run(&timeline, from: 1 + 1.0 / 60, seconds: 2) { _ in false }
        let since = shown.first { $0.time == 2 }?.now ?? 0
        #expect(timeline.isWaiting)
        #expect(abs((timeline.waitLeft(at: since + 1.5) ?? 0) - 2.5) < 1e-9)
    }

    @Test("The real film waits once under the cover and once after each photo")
    func realFilm() {
        let flight = TripFlight(stops: TripFlightTests.stops(30), home: TripFlightTests.home)
        let timeline = FilmTimeline(flight)
        #expect(timeline.reveals.count == flight.visits.count + 1)
        #expect(timeline.reveals.first == 0 && timeline.start < 0 && timeline.end == flight.duration)
    }
}

/// What the report says about how the film played (`FilmMeasurement`).
extension FilmTimelineTests {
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
            "map film app frames 601 (the screen's ticks the app got, not the map's own drawing), 59 a second of 60 allowed, "
                + "late 2, hitches 1, longest 120 ms",
            "map film iPhone at the start: low power -, warmth -; at the end: low power -, warmth -",
            "map film title card 0.0 s (warm-up 0 ms); waits for the map 2 (4.2 s), shown undrawn 1; photos 2 sharp of 3, missing 1, "
                + "no answer at first -; hidden map views drawn 0, undrawn 0, skipped 0",
            "map film parts: intro -; flight -; photo -; ending -",
            "map film map while seen: loading 0.0 s (longest 0.0 s, failed 0), not all drawn 0.0 s (longest 0.0 s); landings 0, "
                + "off the middle 0 (farthest 0 pt), map not all drawn 0; photo moved at most 0 pt a frame",
            "map film two photos at 0 of 3 stops, shown 0; memory at most - MB",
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
        measured.preloadUndrawn = 2
        measured.preloadSkipped = 1
        measured.warmUp = 2_216
        measured.titleCard = 6.44
        #expect(measured.lines[3].hasPrefix("map film title card 6.4 s (warm-up 2216 ms); "))
        #expect(measured.lines[3].hasSuffix("hidden map views drawn 14, undrawn 2, skipped 1"))
        #expect(measured.lines[4] == "map film parts: intro 60 a second, hitches 0, longest 17 ms; flight 60 a second, hitches 0, longest 17 ms; "
            + "photo 56 a second, hitches 1, longest 90 ms; ending 60 a second, hitches 0, longest 17 ms")
        let decoded = try? JSONDecoder().decode(FilmMeasurement.self, from: JSONEncoder().encode(measured))
        #expect(decoded?.lines == measured.lines)
    }

    /// Second check, 2.12.2026 (M1): "slow" meant later than 25 ms, so at the 30 frames a second of Low Power Mode or a
    /// hot iPhone every frame was slow ("frames 2097, 30 a second, slow 2096"), and nothing in the report told that
    /// iPhone from a stuttering film; a film closed before its first frame wrote nothing, and the report quietly named
    /// the film before it; a photo Photos did not give in time counted nowhere.
    @Test("At the 30 frames a second of Low Power Mode no frame is late, and the report names the iPhone's state")
    func measurementInLowPowerMode() throws {
        var measured = FilmMeasurement(stops: 2, calm: false, length: 30)
        measured.lowPowerAtStart = true
        measured.warmthAtStart = "fair"
        var now = 0.0
        for index in 0..<300 {
            measured.frame(at: now, part: .flight, period: 1.0 / 30)
            now += index == 100 ? 0.08 : index == 200 ? 0.15 : 1.0 / 30
        }
        measured.lowPowerAtEnd = false
        measured.warmthAtEnd = "serious"
        measured.photosNoAnswer = 1
        #expect(measured.slowFrames == 2 && measured.hitches == 1 && measured.allowedRate == 30)
        #expect(measured.lines[1].hasSuffix("30 a second of 30 allowed, late 2, hitches 1, longest 150 ms"))
        #expect(measured.lines[2] == "map film iPhone at the start: low power yes, warmth fair; at the end: low power no, warmth serious")
        #expect(measured.lines[3].contains("missing 0, no answer at first 1; "))
        #expect(measured.lines[0].hasSuffix("closed before the end"))
        // Closed before the first frame: said so.
        #expect(FilmMeasurement(stops: 2).lines[0].hasSuffix("played 0.0 s, closed before it started"))
        // A report kept from before 2.12.2026 still reads.
        let new = try JSONEncoder().encode(measured)
        var old = try #require(try JSONSerialization.jsonObject(with: new) as? [String: Any])
        for key in ["allowedRate", "lowPowerAtStart", "lowPowerAtEnd", "warmthAtStart", "warmthAtEnd", "photosNoAnswer"] { old[key] = nil }
        let decoded = try JSONDecoder().decode(FilmMeasurement.self, from: JSONSerialization.data(withJSONObject: old))
        #expect(decoded.lines[2] == "map film iPhone at the start: low power -, warmth -; at the end: low power -, warmth -")
        #expect(decoded.lines[1].contains("30 a second, late 2"))
    }

    /// Fuchs' acceptance list, points 6 and 9 (2.12.2026): the Mac proof showed the map grey in places and each photo
    /// growing out of a marker far above the middle (run 46894411639), but only the iPhone tells how the film plays there
    /// (E30-18). So the report says how long the map showed while Apple's map was still loading or drawing, where each
    /// photo began, and the largest step a photo made.
    @Test("The report says how long the map showed unloaded or not all drawn, where each photo began and how far it stepped")
    func measurementOfTheMapAndTheLandings() throws {
        var measured = FilmMeasurement(stops: 3, calm: false, length: 40)
        var now = 0.0
        func run(_ seconds: Double, seen: Bool, loading: Bool, drawing: Bool) {
            for _ in 0..<Int((seconds * 60).rounded()) {
                now += 1.0 / 60
                measured.map(at: now, seen: seen, loading: loading, drawing: drawing)
            }
        }
        measured.map(at: now, seen: true, loading: true, drawing: false)
        run(1, seen: true, loading: true, drawing: false)
        run(0.5, seen: true, loading: false, drawing: true)
        // Under the cover or a photo filling the screen nothing counts, and the stretch ends.
        run(1, seen: false, loading: true, drawing: true)
        run(2, seen: true, loading: false, drawing: true)
        // A pause ends a stretch too, and its time does not count.
        measured.paused()
        now += 30
        measured.map(at: now, seen: true, loading: true, drawing: false)
        run(0.5, seen: true, loading: true, drawing: false)
        measured.loadFailures = 1
        #expect(abs((measured.loadingSeen ?? 0) - 1.5) < 0.01 && abs((measured.longestLoadingSeen ?? 0) - 1) < 0.01)
        #expect(abs((measured.drawingSeen ?? 0) - 2.5) < 0.01 && abs((measured.longestDrawingSeen ?? 0) - 2) < 0.01)
        // In the middle, far above it while the map drew, at the line of 5 % of the map's height (not off), and a marker
        // the map did not show (off).
        measured.landed(offset: 3, height: 844, drawing: false)
        measured.landed(offset: 387.2, height: 844, drawing: true)
        measured.landed(offset: 42, height: 844, drawing: false)
        measured.landed(offset: nil, height: 844, drawing: false)
        measured.photoMoved(by: 2.4)
        measured.photoMoved(by: 41.6)
        measured.photoMoved(by: .nan)
        #expect(measured.lines.count == 7)
        #expect(measured.lines[5] == "map film map while seen: loading 1.5 s (longest 1.0 s, failed 1), not all drawn 2.5 s (longest 2.0 s); "
            + "landings 4, off the middle 2 (farthest 387 pt), map not all drawn 1; photo moved at most 42 pt a frame")
        let decoded = try JSONDecoder().decode(FilmMeasurement.self, from: JSONEncoder().encode(measured))
        #expect(decoded.lines == measured.lines)
        // A report kept from before these numbers still reads, with "-" for each.
        var old = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(measured)) as? [String: Any])
        for key in ["loadingSeen", "longestLoadingSeen", "drawingSeen", "longestDrawingSeen", "loadFailures", "landings", "landingsOff",
                    "farthestLanding", "landingsDrawing", "largestPhotoStep"] { old[key] = nil }
        let older = try JSONDecoder().decode(FilmMeasurement.self, from: JSONSerialization.data(withJSONObject: old))
        #expect(older.lines[5] == "map film map while seen: loading - s (longest - s, failed -), not all drawn - s (longest - s); "
            + "landings -, off the middle - (farthest - pt), map not all drawn -; photo moved at most - pt a frame")
    }
}
