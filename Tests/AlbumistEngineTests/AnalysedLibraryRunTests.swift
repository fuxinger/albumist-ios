import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistWorldMap
import AlbumistTestSupport
@testable import AlbumistDemoPlan

/// BEFUNDE Z20 (30.11.2026): with the analysed library (rebuild stage S4) the start page showed no
/// suggestions and the atlas no country after `prepare` (UI runs 46326316635, 46331427693). The
/// demo library as the seed writes it, through the pipeline once with the fixed results and once
/// with the stand-in for Vision (`FakeContentAnalyzer`, no labels, no text): both give suggestions
/// and the same countries. It rules the table out as the cause; the seed's order is checked by
/// `AnalysedLibrarySourceTests`.
@Suite("Analysed demo library through the pipeline")
struct AnalysedLibraryRunTests {
    static let plan = DemoLibraryPlan.plan().photos
    static let table = DemoLibraryPlan.analysisTable(plan)

    /// The fixed results as `AnalysedLibraryAnalyzer` gives them.
    final class FixedAnalyzer: ContentAnalyzing, Sendable {
        func analyzeContent(_ asset: AssetSnapshot, request: ContentAnalysisRequest) async throws -> ContentAnalysis {
            let entry = try #require(AnalysedLibraryRunTests.table.entry(for: asset), "\(asset.id) has no entry")
            return DemoAnalysis.content(for: entry, request: request)
        }

        func recognizeText(_ asset: AssetSnapshot, allowNetwork: Bool) async throws -> TextAnalysis {
            let entry = try #require(AnalysedLibraryRunTests.table.entry(for: asset), "\(asset.id) has no entry")
            return DemoAnalysis.text(for: entry)
        }
    }

    static func assets() -> [AssetSnapshot] {
        plan.map { planned in
            var location: GeoCoordinate?
            var subtypes: MediaSubtypes = []
            switch planned.spec {
            case let .photo(spot, _, _): location = GeoCoordinate(latitude: spot.lat, longitude: spot.lon)
            case .screenshot: subtypes = .screenshot
            case .document: break
            }
            return AssetSnapshot(id: AssetID(planned.name), subtypes: subtypes, creationDate: planned.spec.date, location: location,
                                 originalFilename: planned.name)
        }
    }

    struct Outcome {
        var report: AnalysisPipeline.Report
        var proposals: Int
        var countries: Set<String>
    }

    static func run(_ analyzer: any ContentAnalyzing) async throws -> Outcome {
        let store = try AlbumistStore(url: nil)
        let reader = InMemoryLibraryReader(assets: assets())
        var settings = OrganizationSettings()
        settings.titleLanguage = .german
        let pipeline = AnalysisPipeline(store: store, reader: reader, analyzer: analyzer, geocoder: FakeGeocoder(),
                                        map: DeviceConditionRunTests.map, conditions: FakeConditions(), settings: settings,
                                        calendar: Fixture.calendar, time: ManualTime().source, batchSize: 10,
                                        foregroundOnlineBudget: 60, now: { Date(timeIntervalSince1970: 1_796_000_000) })
        let report = try await pipeline.run()
        let snapshot = try await pipeline.latestProposals()
        let derived = try await pipeline.derivedLibrary(snapshot: snapshot, settings: settings, managed: [], scope: .all, ownAlbums: [])
        return Outcome(report: report, proposals: snapshot?.proposals.count ?? 0, countries: Set(derived.travelCount.countryCodes))
    }

    @Test func theFixedResultsGiveSuggestionsAndTheCountriesOfTheStandIn() async throws {
        let fixed = try await Self.run(FixedAnalyzer())
        let vision = try await Self.run(FakeContentAnalyzer())
        #expect(fixed.report.isComplete && vision.report.isComplete)
        #expect(vision.proposals > 0, "the stand-in for Vision gives no suggestion either")
        #expect(fixed.proposals > 0, "the fixed results give no suggestion (Vision: \(vision.proposals))")
        #expect(!fixed.countries.isEmpty, "the fixed results give no country (Vision: \(vision.countries.sorted()))")
        #expect(fixed.countries == vision.countries)
    }
}
