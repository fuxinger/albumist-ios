import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// The sample photos through the real analysis (second review A82, round 1: `SampleFilmTests`
/// builds its trips itself). Each sample trip must stay one trip with all its photos; for the
/// Dolomites round trip (review R-02) "Reise abspielen" would otherwise play a part of it.
@Suite("Sample photos through the analysis")
struct SamplePhotosAnalysisTests {
    static func samples() -> [AssetSnapshot] {
        SampleLibrary.specs().map {
            AssetSnapshot(id: AssetID("sample-\($0.index)"), kind: .image, subtypes: [], creationDate: $0.date, location: $0.location,
                          pixelWidth: 1600, pixelHeight: 1200, originalFilename: $0.filename)
        }
    }

    @Test func eachSampleTripIsOneTripWithAllItsPhotos() async throws {
        var settings = OrganizationSettings()
        settings.titleLanguage = .german
        let store = try AlbumistStore(url: nil)
        let pipeline = AnalysisPipeline(
            store: store, reader: InMemoryLibraryReader(assets: Self.samples()), analyzer: FakeContentAnalyzer(),
            geocoder: FakeGeocoder(), map: EmptyLibraryPipelineTests.map, conditions: FakeConditions(), settings: settings,
            calendar: Fixture.calendar, time: ManualTime().source
        )
        let report = try await pipeline.run()
        #expect(report.isComplete)
        let trips = try await AnalysisPipeline.storedTrips(in: store)
        for scene in SampleLibrary.Scene.allCases where scene != .home {
            let photos = Set(SampleLibrary.specs().filter { $0.scene == scene }.map { AssetID("sample-\($0.index)") })
            let holding = trips.filter { !Set($0.geotaggedAssetIDs).isDisjoint(with: photos) }
            #expect(holding.count == 1, "\(scene): \(holding.map(\.geotaggedAssetIDs.count))")
            #expect(holding.first.map { Set($0.geotaggedAssetIDs) == photos } == true, "\(scene)")
        }
    }
}
