import Foundation
import Testing
@testable import AlbumistUITestLogic

/// How the UI tests look for a state (`UITestPolling`, A100 1c), on a made-up clock: a look at
/// once, then one after each pause until the time is up; an element's quick looks come every
/// quarter second, and never sooner after a look than that look took.
@Suite("UI test polling")
struct UITestPollingTests {
    /// A made-up clock: each look takes `lookTakes` seconds, each pause as long as asked.
    final class Clock {
        var time: TimeInterval = 0
        /// When each look began, and each pause.
        var looks: [TimeInterval] = []
        var pauses: [TimeInterval] = []
        let lookTakes: TimeInterval

        init(lookTakes: TimeInterval) { self.lookTakes = lookTakes }

        /// `UITestPolling.poll` on this clock; `seen` says what a look that begins at a moment sees.
        func poll(timeout: TimeInterval, pause: (TimeInterval) -> TimeInterval, _ seen: (TimeInterval) -> Bool) -> Bool {
            UITestPolling.poll(timeout: timeout, pause: pause, now: { Date(timeIntervalSinceReferenceDate: self.time) },
                               idle: { self.pauses.append($0); self.time += $0 }, {
                let began = self.time
                self.looks.append(began)
                self.time += self.lookTakes
                return seen(began)
            })
        }
    }

    static func rounded(_ times: [TimeInterval]) -> [Double] { times.map { ($0 * 100).rounded() / 100 } }

    @Test func aStateThatIsThereIsSeenAtTheFirstLook() {
        let clock = Clock(lookTakes: 0.1)
        #expect(clock.poll(timeout: 5, pause: UITestPolling.quickPause(afterLook:), { _ in true }))
        #expect(clock.looks == [0] && clock.pauses.isEmpty)
        let none = Clock(lookTakes: 0.1)
        #expect(!none.poll(timeout: 0, pause: { _ in 0.5 }, { _ in false }))
        #expect(none.looks == [0] && none.pauses.isEmpty, "a wait of no time looks once")
    }

    /// The condition waits (`UITestWait.holds`) as before: a fixed interval, and the pause
    /// before the last look is not cut short, so that look comes after the time.
    @Test func aConditionWaitLooksAtItsIntervalUntilTheTimeIsUp() {
        let clock = Clock(lookTakes: 0.1)
        #expect(!clock.poll(timeout: 2, pause: { _ in 0.5 }, { _ in false }))
        #expect(Self.rounded(clock.looks) == [0, 0.6, 1.2, 1.8, 2.4], "\(clock.looks)")
        #expect(clock.pauses == [0.5, 0.5, 0.5, 0.5])
        let found = Clock(lookTakes: 0.1)
        #expect(found.poll(timeout: 2, pause: { _ in 0.5 }, { $0 >= 1 }))
        #expect(Self.rounded(found.looks) == [0, 0.6, 1.2], "\(found.looks)")
    }

    /// An element that comes 0.3 s into the wait is seen at the quick look 0.35 s in; XCTest's
    /// own wait looks first about a second in, also for an element that is there at once.
    @Test func theQuickLooksComeEveryQuarterSecond() {
        let clock = Clock(lookTakes: 0.1)
        #expect(clock.poll(timeout: UITestPolling.quickFor, pause: UITestPolling.quickPause(afterLook:), { $0 >= 0.3 }))
        #expect(Self.rounded(clock.looks) == [0, 0.35], "\(clock.looks)")
        #expect(clock.pauses == [0.25])
        let never = Clock(lookTakes: 0.1)
        #expect(!never.poll(timeout: UITestPolling.quickFor, pause: UITestPolling.quickPause(afterLook:), { _ in false }))
        #expect(never.looks.count == 10 && Self.rounded(never.looks).last == 3.15, "\(never.looks)")
        #expect(UITestPolling.quickFor == 3 && UITestPolling.shortestPause == 0.25)
    }

    /// A slow look (a busy simulator) gets a pause as long as it took: the quick looks hold the
    /// app's main thread at most half the time.
    @Test func aSlowLookGetsAPauseAsLongAsItTook() {
        #expect(UITestPolling.quickPause(afterLook: 0) == 0.25)
        #expect(UITestPolling.quickPause(afterLook: 0.25) == 0.25)
        #expect(UITestPolling.quickPause(afterLook: 0.6) == 0.6)
        let clock = Clock(lookTakes: 0.7)
        #expect(!clock.poll(timeout: UITestPolling.quickFor, pause: UITestPolling.quickPause(afterLook:), { _ in false }))
        #expect(Self.rounded(clock.looks) == [0, 1.4, 2.8], "\(clock.looks)")
        #expect(Self.rounded(clock.pauses) == [0.7, 0.7], "\(clock.pauses)")
    }
}
