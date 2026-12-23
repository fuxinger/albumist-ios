import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistTestSupport

/// "Themen" turned on after the photos were analysed, on the wall clock. Part of the load test
/// (ALBUMIST_LOAD_TEST=1, its own step of the Linux job, one test after the other): beside the
/// other 1,120 tests of the module the clock measured the runner, not the app (Z148 at night,
/// run 51433037777 on a slow Linux runner: 11.1 s for 0.2 s of work). What the run does and that
/// it waits for nothing is tested in every run (`pausedWhileAddingLabelsGoesOnWhereItStopped`).
extension LoadTests {
    /// 200 photos analysed before, their labels at 5 ms each: the run that adds them ends within
    /// the 10 s that held for 28 of 40 photos before.
    @Test func labelsLaterGoOnQuickly() async throws {
        let s = try LabelsLaterTests.setup(photos: 200, screenshots: 0, labels: false, delay: .milliseconds(5))
        _ = try await s.pipeline.run()
        await s.pipeline.update(settings: LabelsLaterTests.settings(labels: true))

        let clock = ContinuousClock()
        let start = clock.now
        let report = try await s.pipeline.run()
        let took = clock.now - start
        print("LOAD_LABELS_LATER 200 photos: \(took)")
        #expect(report.isComplete)
        #expect(report.labelsAdded == 200)
        #expect(TimingLimit.holds(took, under: .seconds(10), "labels later"), "labels later took \(took)")
    }
}
