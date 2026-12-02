import Foundation

/// How the UI tests look for a state (A100 1c, 2.12.2026). XCTest's own wait for an element
/// (`waitForExistence`, and an `XCTNSPredicateExpectation`) looks first about a second after it
/// begins, then about once a second: in the 16 jobs of four full UI runs (1./2.12.) all 228 of
/// its waits that `UITestWait` timed took at least 1.0 s, 208 of them 1.0-1.6 s, also where the
/// element was there at once ("back on the start page", 24 times 1.2 s), while the waits that
/// look at once (`UITestWait.until`) ended within 0.4 s in 90 of 203. An element's wait
/// (`UITestWait.exists`, which `waitUntilExists` calls) therefore looks at once and then four
/// times a second for its first `quickFor` seconds, and leaves the rest to XCTest's own wait, as
/// before. A look reads the app's tree on the app's main thread, so the pause after a look is
/// never shorter than the look took: the quick looks hold the app's main thread at most half the
/// time. Plain Foundation, so SwiftPM also builds it on Linux (target `AlbumistUITestLogic`, tests
/// in `UITestPollingTests`).
enum UITestPolling {
    /// How long an element's wait looks quickly; XCTest's own wait does the rest.
    static let quickFor: TimeInterval = 3

    /// The shortest pause between two quick looks.
    static let shortestPause: TimeInterval = 0.25

    /// The pause after a quick look that took `look` seconds: a quarter second, or as long as
    /// the look took when that was longer.
    static func quickPause(afterLook look: TimeInterval) -> TimeInterval {
        max(shortestPause, look)
    }

    /// `look` at once, then again after each pause, until it says yes or `timeout` seconds have
    /// passed since the start; the pause before the last look is never cut short, so that look
    /// may come after them. `pause` gets how long the look before it took. `now` and `idle` are
    /// the clock and the pause itself: the real ones on the Mac (`UITestWait`), a made-up clock
    /// in the Linux tests.
    static func poll(timeout: TimeInterval, pause: (TimeInterval) -> TimeInterval, now: () -> Date = Date.init,
                     idle: (TimeInterval) -> Void, _ look: () -> Bool) -> Bool {
        let start = now()
        var began = start
        var met = look()
        while !met, now().timeIntervalSince(start) < timeout {
            idle(pause(now().timeIntervalSince(began)))
            began = now()
            met = look()
        }
        return met
    }
}
