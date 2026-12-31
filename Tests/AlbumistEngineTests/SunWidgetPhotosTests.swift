import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistEngine
@testable import AlbumistMap
@testable import AlbumistStore
import AlbumistTestSupport

/// The sun widget's photos come from what the analysis read before, and only from trips it was given (A254, E30-203).
@Suite("Sun widget: its photos in the library")
struct SunWidgetPhotosTests {
    static let sydney = PlaceComponents(isoCountryCode: "AU", timeZoneIdentifier: "Australia/Sydney")

    static func fact(_ id: String, _ date: String = "2026-05-04 12:00", place: PlaceComponents? = nil, kind: MediaKind = .image) -> AssetFacts {
        AssetFacts(asset: AssetSnapshot(id: AssetID(id), kind: kind, creationDate: Fixture.date(date), pixelWidth: 4032, pixelHeight: 3024), place: place)
    }

    @Test("Each photo counts for its trip and for the day on its own clock")
    func days() {
        let trip = SunWidgetPhotos.Trip(id: AlbumistID("t"), photos: ["a", "b", "c", "video"])
        let facts = [Self.fact("a", "2026-05-04 20:00"), Self.fact("b", "2026-05-04 20:00", place: Self.sydney), Self.fact("other"),
                     Self.fact("video", kind: .video)]
        let taken = SunWidgetPhotos(of: [trip], in: facts, zone: Fixture.calendar.timeZone).taken
        #expect(taken.map(\.asset.id) == ["a", "b"] && taken.allSatisfy { $0.trip == AlbumistID("t") })
        #expect(taken[1].day == taken[0].day + 1, "In Sydney it was the next morning.")
        var airport = Self.fact("a")
        airport.atHome = true
        #expect(SunWidgetPhotos(of: [trip], in: [airport], zone: Fixture.calendar.timeZone).taken.isEmpty, "taken at home, under no trip's name")
    }

    @Test("Read from the store in parts; what nobody looked at yet, people and photos without sky are not among them")
    func store() async throws {
        let store = try AlbumistStore(url: nil)
        let facts = (0..<1_203).map { Self.fact("p\($0)") }
        _ = try await store.upsertAssets(facts.map(\.asset))
        func labels(_ number: Int) -> [LabelScore] {
            [LabelScore("castle", 0.8)] + (number % 3 == 0 ? [] : [LabelScore("sky", 0.9)]) + (number % 3 == 2 ? [LabelScore("people", 0.4)] : [])
        }
        let read = (0..<1_200).map { (AssetID("p\($0)"), ContentAnalysis(labels: labels($0), aestheticsScore: 0.4, isUtility: false)) }
        try await store.saveResults(read, kind: "content", version: AnalysisPipeline.contentVersion, markingAnalyzed: read.map(\.0))
        let pipeline = AnalysisPipeline(store: store, reader: InMemoryLibraryReader(assets: facts.map(\.asset)), analyzer: FakeContentAnalyzer(),
                                        geocoder: FakeGeocoder(), map: PipelineTests.map, conditions: FakeConditions(), settings: OrganizationSettings(),
                                        calendar: Fixture.calendar, time: ManualTime().source, now: { Fixture.date("2026-12-29 12:00") })
        let photos = SunWidgetPhotos(of: [.init(id: AlbumistID("t"), photos: Set(facts.map(\.asset.id)))], in: facts, zone: Fixture.calendar.timeZone)
        let found = try await pipeline.sunWidgetCandidates(photos)
        #expect(found.count == 400 && found.allSatisfy { (Int($0.photo.rawValue.dropFirst()) ?? 0) % 3 == 1 })
    }
}
