import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistStore
import AlbumistTestSupport

/// Z122 on 50,000 photos, in the load test (ALBUMIST_LOAD_TEST=1, its own step of the Linux job):
/// 50,000 photos twice through the first steps take about 20 s here, too long for every test run,
/// and the time it measures counts as the load test's times do (reported on pull requests, hard at
/// night and before an upload, E30-27; `TimingLimit`). The rules of the card it checks are tested
/// fast in `CatchUpLineTests`.
extension LoadTests {
    /// What the longest still may be of the one before Z122 at most, between what is usual and what Z695 made of it.
    static let stillShareOfBefore = 0.45

    /// Paused in the image step, then "Fortsetzen". Every report of the run that goes on, until it
    /// is back in the image step, as the card shows it and the UI stress test reads it (the app's
    /// record of title and VoiceOver value, `ProgressLineLog`): the held count, the step it checks
    /// again, the map pass. At the device's pace (`CatchUpLineTests.deviceFactor`), that line
    /// changes at least every 10 s, as everywhere else (limit of 15.11.); the number is left out,
    /// its move is too slow to count on here. Before Z122 the same line stood 16 s.
    @Test func stressLibraryTheLineMovesWhileItCatchesUp() async throws {
        typealias Run = CatchUpLineTests
        let store = try AlbumistStore(url: nil)
        let reader = InMemoryLibraryReader(assets: Self.stressLibrary(50_000), progressEvery: 250)
        let pipeline = try Run.pipeline(store: store, reader: reader)
        let stop = try await Run.stopInTheImageStep(pipeline)
        let timeline = try await Run.reportsUntilBack(pipeline)
        let backAt = try #require(timeline.firstIndex { $0.progress.stage.number >= AnalysisPipeline.Stage.content.number },
                                  "the run never got back to the image step")
        let catchUp = timeline[backAt].at.seconds
        let now = Run.longestStill(timeline, backAt: backAt, stop: stop, recheck: true)
        let before = Run.longestStill(timeline, backAt: backAt, stop: stop, recheck: false)
        print("LOAD_CATCHUP 50,000 photos: back in the image step after \(String(format: "%.2f", catchUp)) s on Linux "
              + "(device about \(String(format: "%.1f", catchUp * Run.deviceFactor)) s), \(backAt) reports; longest still "
              + "\(String(format: "%.1f", now.seconds)) s at '\(now.line)' (before Z122: \(String(format: "%.1f", before.seconds)) s)")
        for report in timeline[...backAt] {
            print("CATCHUP +\(String(format: "%.2f", report.at.seconds)) s: \(Run.line(report, stop: stop, recheck: true))")
        }
        // 10 s on the device, at Linux speed: on a slower runner the same room (`machinePace`, BEFUNDE Z287).
        #expect(TimingLimit.holds(.seconds(now.seconds), under: .seconds(10 * Self.machinePace), orEqual: true,
                                  "longest still while catching up (device)"),
                "the card stood still \(String(format: "%.1f", now.seconds)) s at '\(now.line)'")
        // The same against the line as it was before Z122, from the same reports: a slow or a fast runner changes both alike, so this
        // finds a step that got slow where the 10 s do not (BEFUNDE Z696). Measured 11.12. to 28.12.2026 on Linux and the Mac: 0.28 to
        // 0.38 in 179 runs, 0.49 to 0.55 with Z695, which three times stayed within the 10 s. It also goes up when everything
        // but this step gets much faster: then the share is wrong, not the app.
        #expect(TimingLimit.holds(.seconds(now.seconds), under: .seconds(before.seconds * Self.stillShareOfBefore), orEqual: true,
                                  "longest still while catching up against the line before Z122"),
                "stood still \(String(format: "%.2f", now.seconds / before.seconds)) of the time of the line before Z122, usual 0.28 to 0.38")
        // The step it re-reads was named, unless the whole catch-up was shorter than the wait for it.
        let named = timeline[..<backAt].contains { Run.line($0, stop: stop, recheck: true).contains("Vorher noch") }
        #expect(named || catchUp * Run.deviceFactor < AnalysisCardState.recheckShownAfter.seconds,
                "a catch-up of \(String(format: "%.1f", catchUp * Run.deviceFactor)) s never named the step it checks again")
    }
}
