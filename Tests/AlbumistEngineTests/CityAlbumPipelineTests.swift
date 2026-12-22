import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// Weekends in Mailand with photos from Sesto San Giovanni, the small case of BEFUNDE Z330, through the analysis: no
/// photo of them is without a suggestion, and the ring counts them all as waiting for the town's album.
@Suite("The town's album holds the whole visits, through the analysis")
struct CityAlbumPipelineTests {
    static let centre = GeoCoordinate(latitude: 45.464, longitude: 9.190)
    static let edge = GeoCoordinate(latitude: 45.545, longitude: 9.235)
    static func italy(_ town: String?) -> PlaceComponents {
        PlaceComponents(isoCountryCode: "IT", country: "Italien", administrativeArea: "Lombardei", locality: town)
    }

    /// `atTheEdge` of the ten photos a day; the town there, nil where the lookup knows none.
    @Test(arguments: [(2, "Sesto San Giovanni"), (4, "Sesto San Giovanni"), (4, nil)] as [(Int, String?)])
    func threeWeekends(atTheEdge: Int, town: String?) async throws {
        var lib = LibraryBuilder()
        let weekends = [("2025-03-08", "2025-03-09"), ("2025-05-10", "2025-05-11"), ("2025-07-12", "2025-07-13")]
        lib.daily(from: "2025-01-01", to: "2025-10-31", at: Fixture.Places.munichHome, perDay: 2, hour: 9, skipping: weekends)
        var visits = Set<AssetID>()
        for (saturday, sunday) in weekends {
            visits.formUnion(lib.daily(from: saturday, to: sunday, at: Self.edge, perDay: atTheEdge, hour: 9))
            visits.formUnion(lib.daily(from: saturday, to: sunday, at: Self.centre, perDay: 10 - atTheEdge, hour: 12))
        }
        #expect(visits.count == 60)
        var settings = OrganizationSettings()
        settings.titleLanguage = .german
        settings.privacy.allowOnlineGeocoding = true
        let store = try AlbumistStore(url: nil)
        let answers = HomePipelineTests.answers + [(Self.centre, Self.italy("Mailand")), (Self.edge, Self.italy(town))]
        let pipeline = AnalysisPipeline(store: store, reader: InMemoryLibraryReader(assets: lib.assets, inventory: CollectionInventory()),
                                        analyzer: FakeContentAnalyzer(), geocoder: FakeGeocoder(answers: answers), map: PipelineTests.map,
                                        conditions: FakeConditions(), settings: settings, calendar: Fixture.calendar,
                                        time: ManualTime().source, now: { Fixture.date("2025-11-16") })
        _ = try await pipeline.run()
        let snapshot = try #require(try await pipeline.latestProposals())
        let there = snapshot.proposals.filter { !$0.assetIDs.isDisjoint(with: visits) }
        let shown = "\(there.map { "\($0.title) \($0.assetIDs.count)" })"
        #expect(!there.contains { $0.kind == .trip }, "\(shown)")
        #expect(there.filter { $0.title.hasPrefix("Mailand") }.map(\.assetIDs) == [visits], "\(shown)")
        let ring = LibraryStatus.computeWithReasons(
            facts: try await pipeline.currentFacts(), snapshot: snapshot, settings: settings, overrides: OverrideSet(),
            contentAnalyzed: Set(lib.assets.map(\.id)), organizedByAlbumist: [:], calendar: Fixture.calendar)
        #expect(visits.allSatisfy { ring.states[$0]?.areas[.trips] == .proposed && ring.states[$0]?.areas[.places] == .proposed })
        #expect(visits.allSatisfy { ring.reasons.notCounted[$0] == nil })

        _ = try await pipeline.run()
        let second = try #require(try await pipeline.latestProposals())
        #expect(second.proposals.map(\.id) == snapshot.proposals.map(\.id) && Set(second.standIns) == Set(snapshot.standIns))
    }
}
