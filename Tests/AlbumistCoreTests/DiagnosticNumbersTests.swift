import Foundation
import Testing
import AlbumistTestSupport
@testable import AlbumistCore

/// Numbers the app keeps itself and adds up or rounds for the diagnostic report (`DiagnosticNumbers`, BEFUNDE Z84 and its
/// second review): a damaged one neither stops the report nor ends the app.
@Suite("Diagnostic report: stored numbers")
struct DiagnosticNumbersTests {
    @Test func aSumStopsAtTheLargestNumberAndANegativeCountAddsNothing() {
        #expect(DiagnosticNumbers.sum([]) == 0)
        #expect(DiagnosticNumbers.sum([2, 3]) == 5)
        #expect(DiagnosticNumbers.sum([-3, 4]) == 4)
        #expect(DiagnosticNumbers.sum([Int.min, 1]) == 1)
        #expect(DiagnosticNumbers.sum([1 << 40, 1 << 40]) == 1 << 41)
        #expect(DiagnosticNumbers.sum([Int.max - 1, 1]) == Int.max)
        #expect(DiagnosticNumbers.sum([Int.max, 1]) == Int.max)
        #expect(DiagnosticNumbers.sum([Int.max, Int.max, -1, 5]) == Int.max)
    }

    @Test func aWholeNumberOrAQuestionMark() {
        #expect(DiagnosticNumbers.whole(0) == "0")
        #expect(DiagnosticNumbers.whole(2.5) == "3")
        #expect(DiagnosticNumbers.whole(-2.4) == "-2")
        #expect(DiagnosticNumbers.whole(1e18) == "1000000000000000000")
        #expect(DiagnosticNumbers.whole(9.3e18) == "?")
        #expect(DiagnosticNumbers.whole(1e30) == "?")
        #expect(DiagnosticNumbers.whole(-1e30) == "?")
        #expect(DiagnosticNumbers.whole(.infinity) == "?")
        #expect(DiagnosticNumbers.whole(.nan) == "?")
    }

    /// The app's own lines of the report read stored numbers as well (`BackgroundRunLog.summary`, `BatteryLog`): they
    /// round with `whole`, never with `Int(_:)`, which ends the app for a number beyond `Int` (second review of Z84;
    /// App code, read here because it does not build on Linux).
    @Test func theAppsOwnReportLinesNeverRoundWithInt() throws {
        let runs = try AppSource.read("App/Albumist/Platform/BackgroundRunLog.swift")
        let summary = AppSource.code(try #require(AppSource.body(of: "static var summary", in: runs)))
        #expect(summary.contains("DiagnosticNumbers.whole("), "the progress is not rounded with whole")
        let battery = try AppSource.read("App/Albumist/Platform/BatteryLog.swift")
        let batteryLines = try ["static var summary", "static func line("].map { declaration in
            AppSource.code(try #require(AppSource.body(of: declaration, in: battery)))
        }
        for (name, code) in zip(["BackgroundRunLog.summary", "BatteryLog.summary", "BatteryLog.line"], [summary] + batteryLines) {
            #expect(!code.contains("Int("), "\(name) rounds a stored number with Int(_:)")
        }
    }
}
