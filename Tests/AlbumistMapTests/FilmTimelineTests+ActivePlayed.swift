import Foundation
import Testing
@testable import AlbumistMap

/// E30-28: a free film counts only after ~10 s of real playback, excluding pauses, background time, warm-up and map waits.
@Suite("Film clock: active playback for free films (E30-28)")
struct FilmTimelineActivePlayedTests {
    @Test("Counts only active playback; warm-up, pauses and map waits never count toward the 10-second threshold")
    func excludesWarmUpPausesAndWaits() {
        var timeline = FilmTimeline(start: -2.6, end: 40, reveals: [0, 8])
        // 1.5 s warm-up stall before frames run smoothly: does not count.
        _ = timeline.advance(to: 0, mapDrawn: true)
        _ = timeline.advance(to: 1.5, mapDrawn: true)
        for frame in 1...FilmTimeline.warmFrames {
            _ = timeline.advance(to: 1.5 + Double(frame) / 60, mapDrawn: true)
        }
        #expect(timeline.isWarm && timeline.activePlayed == 0 && !timeline.shouldClaimFreeFilm)

        // 4 s active playback (reaches reveal at 0, waits 2 s while map is undrawn): only the 2.6 s before waiting count.
        var now = 1.5 + Double(FilmTimeline.warmFrames) / 60
        for _ in 0..<240 {
            now += 1.0 / 60
            _ = timeline.advance(to: now, mapDrawn: false)
        }
        #expect(timeline.isWaiting && abs(timeline.activePlayed - 2.6) < 0.05 && !timeline.shouldClaimFreeFilm)

        // 30 s pause / background: does not count.
        timeline.pause(at: now)
        now += 30
        timeline.resume(at: now)
        _ = timeline.advance(to: now, mapDrawn: true)
        #expect(abs(timeline.activePlayed - 2.6) < 0.05 && !timeline.shouldClaimFreeFilm)

        // Play another 7.2 s (total 9.8 s): still below 10 s.
        for _ in 0..<432 {
            now += 1.0 / 60
            _ = timeline.advance(to: now, mapDrawn: true)
        }
        #expect(timeline.activePlayed < FilmTimeline.claimAfter && !timeline.shouldClaimFreeFilm)

        // Play 0.4 s more: crosses 10 s and claims.
        for _ in 0..<24 {
            now += 1.0 / 60
            _ = timeline.advance(to: now, mapDrawn: true)
        }
        #expect(timeline.activePlayed >= FilmTimeline.claimAfter && timeline.shouldClaimFreeFilm)
    }

    @Test("A short film under 10 s claims only once finished, never if closed early")
    func shortFilmClaimsAtEnd() {
        var timeline = FilmTimeline(start: 0, end: 6, reveals: [])
        let _ = FilmTimelineTests.run(&timeline, from: 0, seconds: 4)
        #expect(!timeline.isFinished && !timeline.shouldClaimFreeFilm)
        let _ = FilmTimelineTests.run(&timeline, from: 4, seconds: 3)
        #expect(timeline.isFinished && timeline.shouldClaimFreeFilm)
    }
}
