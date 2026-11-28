import Testing
@testable import AlbumistCore

/// Finding Z7: SwiftUI logs "Geometry action is cycling between duplicate values" without the
/// site. `GeometryCycleWatch` in the app counts, per geometry action, a value that comes back
/// after one other value (A, B, A) and logs only at a few counts, so a run's log names the site.
@Suite("Geometry cycle counter")
struct GeometryCycleCounterTests {
    /// Which of `values`, noted in turn, closed a cycle.
    private static func cycled(_ values: [String], on counter: inout GeometryCycleCounter) -> [Bool] {
        values.map { counter.note($0) }
    }

    @Test func aValueBackAfterOneOtherIsACycle() {
        var counter = GeometryCycleCounter()
        #expect(Self.cycled(["A", "B", "A"], on: &counter) == [false, false, true])
        #expect(counter.cycles == 1)
        #expect(Self.cycled(["B"], on: &counter) == [true], "A, B, A, B closes a second cycle")
        #expect(counter.cycles == 2)
        #expect(counter.last == "B" && counter.beforeLast == "A")
    }

    @Test func steadyOrGrowingValuesAreNoCycle() {
        var counter = GeometryCycleCounter()
        let values = ["A", "A", "A", "B", "C", "D", "D", "C"]
        #expect(Self.cycled(values, on: &counter) == Array(repeating: false, count: values.count))
        #expect(counter.cycles == 0)
    }

    @Test func aRepeatedValueIsNoCycleEvenAfterAnother() {
        // A, B, B: the last value repeated is a duplicate report, not a swing back.
        var counter = GeometryCycleCounter()
        #expect(Self.cycled(["A", "B", "B"], on: &counter) == [false, false, false])
        #expect(counter.cycles == 0)
    }

    @Test func theSameValueAgainIsCountedAsARepeat() {
        // An action is called only when its value changed; one that comes again with the same
        // description is one whose value is never equal to itself (NaN) or differs below what is
        // printed. SwiftUI's "cycling between duplicate values" with no A, B, A at any site
        // (device group, UI run 46166921644) may be that.
        var counter = GeometryCycleCounter()
        _ = Self.cycled(["A", "A", "B", "B", "B"], on: &counter)
        #expect(counter.repeats == 3)
        #expect(counter.cycles == 0)
    }

    @Test func onlyFewCountsAreReported() {
        var counter = GeometryCycleCounter()
        var reported: [Int] = []
        for index in 0..<2_500 where counter.note(index.isMultiple(of: 2) ? "A" : "B") && GeometryCycleCounter.isReported(counter.cycles) {
            reported.append(counter.cycles)
        }
        #expect(counter.cycles == 2_498)
        #expect(reported == [1, 10, 100, 1_000])
    }

    @Test func noCycleIsNotReported() {
        #expect(!GeometryCycleCounter.isReported(0))
        #expect(!GeometryCycleCounter.isReported(2) && !GeometryCycleCounter.isReported(1_001))
    }
}
