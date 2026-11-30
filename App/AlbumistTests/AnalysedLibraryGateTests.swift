import Foundation
import Testing
import AlbumistCore
@testable import Albumist

/// The analysed demo library of the UI tests (`-AlbumistUITestAnalysedLibrary`, rebuild stage S4)
/// stays out of every build but a debug build on the simulator in a UI run, as the map prototype
/// stays out of the App Store build (`MapPrototypeGateTests`). The fixed results' table is the
/// library `DemoLibrary.seed` writes.
@Suite("Analysed demo library gate")
@MainActor
struct AnalysedLibraryGateTests {
    @Test func theUnitTestHostRunsWithVision() {
        // Not a UI run, no argument: the app's analyzer is Vision's.
        #expect(UITestSupport.analysedLibrary == false)
        #if DEBUG && targetEnvironment(simulator)
        #expect(!(UITestSupport.analyzer(VisionAnalyzer()) is AnalysedLibraryAnalyzer))
        #endif
    }

    @Test func aReleaseBuildNeverGivesFixedResults() {
        let arguments = ["-AlbumistUITestUnlocked", AnalysedLibraryGate.argument]
        #expect(AnalysedLibraryGate.isOn(debugBuild: false, simulator: true, uiTestRun: true, arguments: arguments) == false)
        #expect(AnalysedLibraryGate.isOn(debugBuild: true, simulator: false, uiTestRun: true, arguments: arguments) == false)
        #expect(AnalysedLibraryGate.isOn(debugBuild: true, simulator: true, uiTestRun: true, arguments: arguments))
    }

    #if DEBUG && targetEnvironment(simulator)
    @Test func theTableIsTheDemoLibrary() {
        let table = DemoLibrary.analysisTable()
        // Every photo the seeding writes but the video.
        #expect(table.entries.count == DemoLibrary.shared.expectedCount - 1)
        #expect(table.entries.first?.name == "IMG_1001.JPG")
        #expect(table.entries.last?.name == "IMG_\(1000 + table.entries.count).JPG")
        let screenshots = table.entries.filter { if case .screenshot = $0.kind { true } else { false } }
        let papers = table.entries.filter { if case .document = $0.kind { true } else { false } }
        #expect(screenshots.count == DemoLibrary.screenshots.count)
        #expect(papers.count == DemoLibrary.documents.count)
        #expect(screenshots.allSatisfy { $0.name.hasSuffix(".PNG") })
        // The same seed every time: the table of a later launch finds the photos of an earlier one.
        #expect(DemoLibrary.analysisTable().entries == table.entries)
    }
    #endif
}
