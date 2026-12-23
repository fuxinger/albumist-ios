import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistTestSupport

/// An area of the settings ("Reisen", "Orte" …) switched off and on again (finding Z426): the
/// suggestions follow the switch at once, as they do for "Städte als eigene Alben" (U-15).
/// Before, the area's suggestions came back only with the next analysis.
@Suite("Area switch remakes the suggestions")
struct AreaSwitchTests {
    static func settings(_ areas: Set<OrganizationArea>) -> OrganizationSettings {
        var settings = OrganizationSettings()
        settings.enabledAreas = areas
        return settings
    }

    static func trips(_ snapshot: ProposalSnapshot?) -> [String] {
        (snapshot?.proposals ?? []).filter { $0.kind == .trip }.map(\.title).sorted()
    }

    /// Every area, off and on: the suggestions are made again. Whether a run is needed as well
    /// (labels, texts) is `settingsChangeNeedsRun`'s to say; then the run makes them.
    @Test(arguments: OrganizationArea.available)
    func everyAreaSwitchRemakesTheSuggestions(_ area: OrganizationArea) {
        let on = Self.settings(OrganizationSettings().enabledAreas.union([area]))
        let off = Self.settings(on.enabledAreas.subtracting([area]))
        #expect(AnalysisPipeline.settingsChangeRemakesSuggestions(from: on, to: off))
        #expect(AnalysisPipeline.settingsChangeRemakesSuggestions(from: off, to: on))
        #expect(!AnalysisPipeline.settingsChangeRemakesSuggestions(from: on, to: on))
        #expect(!AnalysisPipeline.settingsChangeNeedsRun(from: on, to: off), "switched off, an area needs no run")
    }

    /// The reported case: "Reisen" off, then on. No run is needed, the app makes the suggestions
    /// again as `AppModel.saveSettings` decides it, and the trips go and come back, the same ones.
    @Test func switchingTripsOffAndOnBringsThemBackWithoutARun() async throws {
        let s = try HomePipelineTests().setup(HomePipelineTests.munichAndRome)
        #expect(try await s.pipeline.run().isComplete)
        let before = Self.trips(try await s.pipeline.latestProposals())
        #expect(!before.isEmpty)
        let readsBefore = (await s.reader.wholeReads, await s.reader.photosRead)

        var off = s.settings
        off.enabledAreas.remove(.trips)
        try await Self.save(off, on: s.pipeline)
        #expect(Self.trips(try await s.pipeline.latestProposals()).isEmpty)

        try await Self.save(s.settings, on: s.pipeline)
        #expect(Self.trips(try await s.pipeline.latestProposals()) == before)
        let readsAfter = (await s.reader.wholeReads, await s.reader.photosRead)
        #expect(readsAfter == readsBefore, "no photo is read again")
    }

    /// What `AppModel.saveSettings` does with a change that needs no run.
    private static func save(_ settings: OrganizationSettings, on pipeline: AnalysisPipeline) async throws {
        let previous = await pipeline.update(settings: settings)
        #expect(!AnalysisPipeline.settingsChangeNeedsRun(from: previous, to: settings))
        if AnalysisPipeline.settingsChangeRemakesSuggestions(from: previous, to: settings) {
            _ = try await pipeline.resuggest(always: true)
        }
    }
}
