import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// "Analyse neu aufbauen" as the App wires it (U-01, second check by Fable, round 2). The rule
/// is `RecountState.forRebuild` (`OverviewNumbersTests`); the App does not build on Linux, so
/// this reads its code (`AppSource`, helpers of `FirstAnalysisMomentSourceTests`).
@Suite("Rebuilding the analysis in the App (U-01)")
struct RebuildSourceTests {
    typealias Source = FirstAnalysisMomentSourceTests

    /// With no count of 0 held, the last run's report said "went through" until the new run
    /// began (`analysedOnce`), and the overview could show "0 von 176" or "Nichts zu sortieren":
    /// the rebuild clears it beside the marker, and holds by `RecountState.forRebuild`.
    @Test func aRebuildForgetsTheLastRunsReport() throws {
        let model = try Source.code(Source.model)
        let reset = try Source.body(["func resetAnalysis("], in: model)
        let marker = try #require(reset.range(of: "AnalysisMarker.reset()"), "\(reset)")
        let hold = try #require(reset.range(of: "RecountState.forRebuild(held: recount, shown: progress)"), "\(reset)")
        let report = try #require(reset.range(of: "analysis.lastReport = nil"), "the last run's report stays: \(reset)")
        #expect(marker.upperBound < hold.lowerBound && hold.upperBound < report.lowerBound, "\(reset)")
    }
}
