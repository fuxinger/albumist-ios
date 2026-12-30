import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

// MARK: - A home photographed in blocks (Z228)

extension RecurringHolidayReferenceTests {
    /// Z228 through the whole analysis (ChatGPT's reference world z207-2 and H5 „three-short“): Munich photographed in
    /// three blocks of three days, two photos a day, and three short visits to Rome in between, eight photos a day.
    /// Three short trips to one place within a year are routine (Fuchs 14.12.2026, E30-50): no album of their own, the
    /// album of Rome holds all their photos, and nothing in Munich is a trip. Before, Rome was where the user was
    /// around the visits, and nothing came of them (`[3, 2, 2]` is the pattern of seed 967). Three blocks make no sure home (Fuchs
    /// 28.12.2026, E30-172): until „Dein Zuhause?“ is answered they are visits like those to Rome, with an album of their town.
    @Test(arguments: [[2, 2, 2], [3, 2, 2]], [false, true])
    func threeShortVisitsWithAHomePhotographedInBlocksFillTheAlbumOfThePlace(romeDays: [Int], answered: Bool) async throws {
        var lib = LibraryBuilder()
        let last = Fixture.date("2024-12-08")
        for block in [("2023-12-08", "2023-12-10"), ("2024-07-12", "2024-07-14"), ("2024-12-06", "2024-12-08")] {
            lib.daily(from: block.0, to: block.1, at: Self.home, perDay: 2, hour: 18)
        }
        var inRome = Set<AssetID>()
        for (first, days) in zip(["2024-01-19", "2024-03-15", "2024-06-07"], romeDays) {
            inRome.formUnion(lib.daily(from: first, to: Self.day(first, plus: days - 1), at: Fixture.Places.rome, perDay: 8, hour: 9))
        }
        var settings = OrganizationSettings()
        settings.titleLanguage = .german
        let pipeline = AnalysisPipeline(
            store: try AlbumistStore(url: nil), reader: InMemoryLibraryReader(assets: lib.assets),
            analyzer: FakeContentAnalyzer(labels: { _ in [] }, text: { _ in "" }), geocoder: FakeGeocoder(), map: PipelineTests.map,
            conditions: FakeConditions(), settings: settings, calendar: Fixture.calendar, time: ManualTime().source
        )
        if answered { try await pipeline.setHomeSettings(HomeSettings().choosing(HomePlace(center: Self.home, components: nil), from: nil, date: last)) }
        _ = try await pipeline.run()
        let snapshot = try #require(try await pipeline.latestProposals())
        #expect(snapshot.proposals.filter { $0.kind == .trip }.isEmpty)
        let placeAlbums = snapshot.proposals.filter { if case .placeCollection = $0.kind { true } else { false } }
        #expect(placeAlbums.count == (answered ? 1 : 2))
        #expect(placeAlbums.contains { $0.assetIDs == inRome })
        #expect(snapshot.standIns.count { $0.reason == .routineVisit } == (answered ? 3 : 6))
    }
}
