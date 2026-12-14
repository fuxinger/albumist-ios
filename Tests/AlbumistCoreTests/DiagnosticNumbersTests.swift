import Foundation
import Testing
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
}
