// Film review of 4.12.2026 (P01): the counter of real playback (`FilmTimeline.activePlayed`) with the scene the review measured.
import Foundation
import Testing
@testable import AlbumistMap

/// Prüfung 4.12.2026 (P01, Ä01): the scene of `FilmReviewCoreTests.playedCountsTheWaits` with Ä01's clock.
@Suite("Film review: Ä01's clock of real playback")
struct FilmReviewActivePlayedTests {
    @Test("Ä01: 6.9 s of film and a 4 s wait for the map count 6.9 s, not 10.9 s")
    func activePlayedLeavesOutTheWait() {
        var timeline = FilmTimeline(start: 0, end: 60, reveals: [5])
        var now = 100.0
        while now < 111 {
            _ = timeline.advance(to: now, mapDrawn: timeline.time < 4.9 || now >= 110.5)
            now += 1.0 / 60
        }
        print("REVIEW_A01_ACTIVE filmTime=\(String(format: "%.2f", timeline.time)) activePlayed=\(String(format: "%.2f", timeline.activePlayed)) "
              + "claims=\(timeline.shouldClaimFreeFilm)")
        #expect(abs(timeline.activePlayed - (timeline.time - timeline.start)) < 0.2)
        #expect(!timeline.shouldClaimFreeFilm)
    }

    @Test("Ä01: under a slow window (map not drawn, half pace) each screen second counts once")
    func slowWindowCountsScreenTime() {
        var timeline = FilmTimeline(start: 0, end: 60, reveals: [], slowWindow: 2...20)
        var now = 0.0
        for _ in 0..<(12 * 60) {
            now += 1.0 / 60
            _ = timeline.advance(to: now, mapDrawn: false)
        }
        print("REVIEW_A01_SLOW filmTime=\(String(format: "%.2f", timeline.time)) activePlayed=\(String(format: "%.2f", timeline.activePlayed))")
        #expect(timeline.activePlayed > 11 && timeline.shouldClaimFreeFilm)
    }
}
