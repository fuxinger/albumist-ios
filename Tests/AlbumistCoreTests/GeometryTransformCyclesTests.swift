import Testing
@testable import AlbumistCore

/// Finding Z7: SwiftUI logged "Geometry action is cycling between duplicate values" in processes
/// where no geometry action saw A, B, A. It may see the swing in the transform already and then
/// not call the action, so `GeometryCycleWatch.noteTransform` counts the transforms' values too:
/// off the main actor, with the same value many times in a row (a transform runs at each layout).
@Suite("Geometry transform cycles")
struct GeometryTransformCyclesTests {
    @Test func theSameValueAgainIsNeitherACycleNorReported() {
        let cycles = GeometryTransformCycles()
        for value in ["A", "A", "A", "B", "B", "B"] {
            #expect(cycles.note("Site.width", of: 0, value) == nil)
        }
        #expect(cycles.cycles(at: "Site.width") == 0)
    }

    @Test func aSwingBackIsACycleThoughEachValueCameSeveralTimes() {
        // A, A, B, B, A: the action's counter would take the repeated B for a repeat and miss the
        // swing; a transform's repeats are normal, so only changes count.
        let cycles = GeometryTransformCycles()
        let reports = ["A", "A", "B", "B", "A"].map { cycles.note("Site.width", of: 0, $0) }
        #expect(reports.dropLast().allSatisfy { $0 == nil })
        #expect(reports.last == GeometryTransformCycles.Report(site: "Site.width", cycles: 1, beforeLast: "B", last: "A"))
        #expect(cycles.cycles(at: "Site.width") == 1)
    }

    @Test func valuesOfTwoInstancesAreNoSwing() {
        // Two covers of different sizes, drawn in turn: no instance's value came back.
        let cycles = GeometryTransformCycles()
        for _ in 0..<5 {
            #expect(cycles.note("Cover.width", of: 1, "100") == nil)
            #expect(cycles.note("Cover.width", of: 2, "200") == nil)
        }
        #expect(cycles.cycles(at: "Cover.width") == 0)
    }

    @Test func theCountIsTheSitesOverItsInstances() {
        let cycles = GeometryTransformCycles()
        var reported: [Int] = []
        for instance in 0..<10 {
            for value in ["A", "B", "A"] {
                if let report = cycles.note("Cell.place", of: instance, value) { reported.append(report.cycles) }
            }
        }
        #expect(cycles.cycles(at: "Cell.place") == 10)
        #expect(reported == [1, 10])
        #expect(cycles.cycles(at: "Other.site") == 0, "sites count apart")
    }

    @Test func onlyFewCountsAreReported() {
        let cycles = GeometryTransformCycles()
        var reported: [Int] = []
        for index in 0..<2_500 {
            if let report = cycles.note("Site.width", of: 0, index.isMultiple(of: 2) ? "A" : "B") { reported.append(report.cycles) }
        }
        #expect(cycles.cycles(at: "Site.width") == 2_498)
        #expect(reported == [1, 10, 100, 1_000])
    }

    @Test func transformsOnManyThreadsCountEachSwing() async {
        // Transforms run off the main actor, several at once.
        let cycles = GeometryTransformCycles()
        await withTaskGroup(of: Void.self) { group in
            for instance in 0..<16 {
                group.addTask {
                    for index in 0..<102 { _ = cycles.note("Site.width", of: instance, index.isMultiple(of: 2) ? "A" : "B") }
                }
            }
        }
        #expect(cycles.cycles(at: "Site.width") == 16 * 100)
    }
}
