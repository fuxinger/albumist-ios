import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// Routine visits to a place without a name, through the analysis with the real offline map and the ring (Fuchs
/// 16.12.2026, E30-69; BEFUNDE Z251; second check of Z251, K2).
@Suite("Routine visits to a place without a name, through the analysis")
struct NamelessRoutinePipelineTests {
    /// Open North Sea, far from every coast: the offline map has no entry for it.
    static let sea = GeoCoordinate(latitude: 55.5, longitude: 4.5)
    static let bank = PlaceComponents(isoCountryCode: "GB", country: "Vereinigtes Königreich", administrativeArea: "England",
                                      locality: "Doggerbank")

    func setup() throws -> HomePipelineTests.Setup {
        var lib = LibraryBuilder()
        lib.daily(from: "2025-01-01", to: "2026-10-31", at: Fixture.Places.munichHome, perDay: 2, hour: 18)
        for day in ["2025-03-08", "2025-05-10", "2025-07-12"] { lib.daily(from: day, to: day, at: Self.sea, perDay: 15, hour: 10) }
        var settings = OrganizationSettings()
        settings.titleLanguage = .german
        settings.privacy.allowOnlineGeocoding = false
        let store = try AlbumistStore(url: nil)
        let reader = InMemoryLibraryReader(assets: lib.assets, inventory: CollectionInventory())
        let analyzer = FakeContentAnalyzer()
        let geocoder = FakeGeocoder(answers: HomePipelineTests.answers + [(Self.sea, Self.bank)])
        let pipeline = AnalysisPipeline(store: store, reader: reader, analyzer: analyzer, geocoder: geocoder, map: PipelineTests.map,
                                        conditions: FakeConditions(), settings: settings, calendar: Fixture.calendar,
                                        time: ManualTime().source, now: { Fixture.date("2026-11-16") })
        return HomePipelineTests.Setup(pipeline: pipeline, store: store, reader: reader, analyzer: analyzer, geocoder: geocoder,
                                       settings: settings, lib: lib)
    }

    /// The ring as the app counts it (`AppModel.refreshDerived`).
    func ring(_ s: HomePipelineTests.Setup, settings: OrganizationSettings) async throws
        -> (states: [AssetID: AssetOrganizationState], reasons: LibraryStatus.Reasons) {
        let snapshot = try await s.pipeline.latestProposals()
        let contents = try await s.store.results(ContentAnalysis.self, kind: "content")
        let byAlbumist = LibraryStatus.organizedByAlbumist(try await s.store.managedAlbums(), inventory: try await s.store.loadInventory(),
                                                         snapshot: snapshot)
        return LibraryStatus.computeWithReasons(
            facts: try await s.pipeline.currentFacts(), snapshot: snapshot, settings: settings,
            overrides: OverrideSet(try await s.store.overrides()), contentAnalyzed: Set(contents.filter { $0.value.failedAttempts == nil }.keys),
            organizedByAlbumist: byAlbumist, calendar: Fixture.calendar)
    }

    /// Three day trips within a year to open water: offline three trips, the same in a second run, and every photo of them
    /// waits in the ring for its trip's album (before: no suggestion, all 45 left out as "no album"). Once the online
    /// lookup names the spot, one album of the place stands for the same three visits.
    @Test func dayTripsToOpenWaterAreTripsUntilThePlaceHasAName() async throws {
        let s = try setup()
        let sea = Set(s.lib.assets.filter { $0.usableLocation.map { GeoMath.distance($0, Self.sea) < 10_000 } ?? false }.map(\.id))
        #expect(sea.count == 45)
        _ = try await s.pipeline.run()
        let first = try #require(try await s.pipeline.latestProposals())
        let trips = first.proposals.filter { $0.kind == .trip && !sea.isDisjoint(with: $0.assetIDs) }
        #expect(trips.map(\.assetIDs.count) == [15, 15, 15], "\(trips.map(\.title))")
        #expect(trips.allSatisfy { $0.title.hasPrefix("Unbekannter Aufnahmeort") }, "\(trips.map(\.title))")
        let offline = try await ring(s, settings: s.settings)
        #expect(sea.allSatisfy { offline.states[$0]?.areas[.trips] == .proposed })
        #expect(sea.allSatisfy { offline.reasons.notCounted[$0] == nil })

        _ = try await s.pipeline.run()
        let second = try #require(try await s.pipeline.latestProposals())
        #expect(second.proposals.map(\.id) == first.proposals.map(\.id))
        #expect(Set(second.standIns) == Set(first.standIns))

        var online = s.settings
        online.privacy.allowOnlineGeocoding = true
        await s.pipeline.update(settings: online)
        _ = try await s.pipeline.run()
        let named = try #require(try await s.pipeline.latestProposals())
        #expect(!named.proposals.contains { $0.kind == .trip && !sea.isDisjoint(with: $0.assetIDs) })
        let album = named.proposals.first { $0.assetIDs.isSuperset(of: sea) }
        #expect(album?.title == "Doggerbank")
        let visits = named.standIns.filter { $0.reason == .routineVisit && $0.suggestion == album?.id }
        #expect(Set(visits.compactMap(\.dropped)) == Set(trips.map(\.id)))
    }
}
