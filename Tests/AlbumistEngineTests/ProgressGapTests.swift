import Testing
@testable import AlbumistEngine

/// The time estimate of a second analysis and of a report exactly at the limit (Research PR 251, 31.12.2026).
@Suite("Gaps in the time estimate (part 30)")
struct ProgressGapTests {
    @Test func aSecondAnalysisDoesNotInheritTheFirstAnalysisEstimate() {
        var estimator = ProgressEstimator()
        estimator.setWorkload(AnalysisDisplayTests.owner)
        AnalysisDisplayTests.feed(&estimator, .content, total: 5_683, perSecond: 5, from: 0, to: 60)
        #expect(estimator.finish(at: AnalysisDisplayTests.at(60), wall: AnalysisDisplayTests.wall(60)) != nil)

        estimator.reset()
        estimator.record(step: .content, completed: 0, total: 100, at: AnalysisDisplayTests.at(61))
        #expect(estimator.workload == nil)
        #expect(estimator.deviceFactor == 1)
        #expect(estimator.rate == nil)
        #expect(estimator.finish(at: AnalysisDisplayTests.at(61), wall: AnalysisDisplayTests.wall(61)) == nil)
    }

    @Test func progressAtTheMaximumSampleGapStillCounts() {
        var rules = ProgressEstimator.Rules()
        rules.minActive = .seconds(5)
        rules.minItems = 20
        var estimator = ProgressEstimator(rules: rules)
        estimator.record(step: .content, completed: 0, total: 100, at: AnalysisDisplayTests.at(0))
        estimator.record(step: .content, completed: 20, total: 100, at: AnalysisDisplayTests.at(5))
        #expect(estimator.rate == 4)

        var delayed = ProgressEstimator(rules: rules)
        delayed.record(step: .content, completed: 0, total: 100, at: AnalysisDisplayTests.at(0))
        delayed.record(step: .content, completed: 20, total: 100, at: AnalysisDisplayTests.at(6))
        #expect(delayed.rate == nil)
    }
}
