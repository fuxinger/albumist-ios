import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistTestSupport

/// The Lock Screen's ring and its line tell the same (Fuchs' iPhone 16.12.2026, Z244: "Wieso ist der Ladekreis schon
/// voll"; design panel A144, D-25).
///
/// iOS draws the ring around the stop button from the task's progress, which Albumist sets to the whole analysis
/// (`ContinuedAnalysis.publish` hands it `shownOverall`, `ContinuedTaskHeartbeat` turns it into units). The line under
/// the title said the running step: "1.208 von 1.341 Screenshots · gleich fertig", 90 % of the text step, beside a
/// ring at the end of the whole analysis that looked full. Now the line says the share of the whole analysis first,
/// from the same value: "97 % · gleich fertig".
@Suite("The Lock Screen's ring and line agree")
struct LockScreenRingAndLineTests {
    /// For every share of the analysis, the ring a fresh task draws and the number in the line differ by at most one
    /// point, and neither says done while the analysis runs.
    @Test func theRingAndTheLineShowTheSameShare() {
        let start = Date(timeIntervalSince1970: 1_790_000_000)
        var problems: [String] = []
        for step in 0...1_000 {
            let fraction = Double(step) / 1_000
            var heartbeat = ContinuedTaskHeartbeat(start: start)
            guard case .report(let units) = heartbeat.step(now: start, running: true, fraction: fraction) else {
                problems.append("\(fraction): the task ended while the analysis runs")
                continue
            }
            let ring = Double(units) / Double(ContinuedTaskHeartbeat.units) * 100
            let line = AnalysisPercent.percent(fraction, isComplete: false)
            if abs(ring - Double(line)) > 1 { problems.append("\(fraction): ring \(ring) %, line \(line) %") }
            if line >= 100 || units >= ContinuedTaskHeartbeat.units { problems.append("\(fraction): done while it runs") }
        }
        #expect(problems.isEmpty, "\(problems.count): \(problems.prefix(3))")
        // The finding's moment: 90 % of the text step is near the end of the whole analysis (standard widths).
        let widths = StepWidths.standard
        let shown = widths.overall(step: .text, completed: 1_208, total: 1_341)
        #expect(AnalysisPercent.percent(shown, isComplete: false) > 90, "\(shown)")
    }

    /// The App does not build on Linux, so its code is read: the task's ring and the line come from the same value,
    /// and the line says the share, never the running step's count.
    @Test func theAppGivesBothTheSameValue() throws {
        let source = try AppSource.read("App/Albumist/Platform/ContinuedAnalysis.swift")
        let publish = AppSource.code(try #require(AppSource.body(of: "static func publish(", in: source)))
        #expect(publish.contains("fraction = analysis.shownOverall"), "the ring is not the whole analysis: \(publish)")
        let subtitle = AppSource.code(try #require(AppSource.body(of: "static func subtitle(", in: source)))
        #expect(subtitle.contains("let percent = AnalysisPercent.percent(analysis.shownOverall, isComplete: false)"), "\(subtitle)")
        #expect(subtitle.contains("return AnalysisText.lockScreen(percent: percent, finish: finish)"), "\(subtitle)")
        #expect(!subtitle.contains("AnalysisText.count("), "the line says the running step's count: \(subtitle)")
        let words = try AppSource.read("App/Albumist/DesignSystem/Presentation.swift")
        let line = AppSource.code(try #require(AppSource.body(of: "static func lockScreen(percent: Int", in: words)), keepStrings: true)
        for text in ["Analyse zu \\(percent) % fertig", "\\(share) · gleich fertig", "\\(share) · fertig gegen \\(time)",
                     "\\(share) · fertig morgen gegen \\(time)"] {
            #expect(line.contains(text), "\(text) missing: \(line)")
        }
        #expect(line.contains("let share = (Double(percent) / 100).formatted(.percent.precision(.fractionLength(0)))"), "\(line)")
    }
}
