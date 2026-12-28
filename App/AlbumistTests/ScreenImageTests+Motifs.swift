import Foundation
import Photos
import SwiftUI
import Testing
import AlbumistCore
import AlbumistEngine
import AlbumistStore
import AlbumistTestSupport
@testable import Albumist

/// The learned album rule (E30-149) in the app, in the suite "Screen images" (one window drawn at a time): the list with its motifs, its
/// lines in the diagnostic report, and with photos in Photos the look at the small preview and the cover. Which photo belongs to
/// which motif, and what is a paper, is tested on Linux (`AlbumRuleTests`, `PaperCoverTests`, `SecondLookTests`).
extension ScreenImageTests {
    /// What Vision says of real photos of three motifs (`Fixtures/AlbumRule/referenz.json` of the engine tests: 280, 80 and 153), two decimals.
    private static let labelsOfMotifs: [[(String, Double)]] = [
        [("blue_sky", 0.45), ("cloudy", 0.78), ("liquid", 0.88), ("ocean", 0.88), ("outdoor", 0.8), ("sky", 0.8), ("water", 0.88), ("water_body", 0.88)],
        [("blue_sky", 0.96), ("cliff", 0.11), ("cloudy", 0.92), ("grass", 0.91), ("hill", 0.88), ("land", 0.97), ("outdoor", 1), ("plant", 0.21),
         ("rocks", 0.79), ("shrub", 0.21), ("sky", 0.99), ("structure", 0.79)],
        [("cloudy", 0.89), ("hill", 0.12), ("land", 0.12), ("outdoor", 0.96), ("sky", 0.96), ("sunset_sunrise", 0.88)],
    ]

    /// 60 photos of three motifs after an analysis: the app's model with the suggestions and facts the pipeline made of them.
    private static func analysedMotifs() async throws -> AppModel {
        var library = LibraryBuilder()
        for photo in 0..<60 { _ = library.photo(at: Date(timeIntervalSince1970: 1_700_000_000 + Double(photo) * 9 * 86_400), nil) }
        let motifs = labelsOfMotifs.map { $0.map { LabelScore($0.0, $0.1) } }
        let analyzer = FakeContentAnalyzer(labels: { asset in motifs[(Int(asset.id.rawValue.suffix(6)) ?? 0) % motifs.count] })
        let store = try AlbumistStore(url: nil)
        let pipeline = AnalysisPipeline(store: store, reader: InMemoryLibraryReader(assets: library.assets), analyzer: analyzer, geocoder: nil,
                                        map: nil, conditions: FakeConditions(), settings: OrganizationSettings(), calendar: Fixture.calendar)
        _ = try await pipeline.run(scope: .all)
        let model = AppModel()
        model.attachForTesting(store: store, pipeline: pipeline)
        model.setFactsForTesting(try await pipeline.currentFacts())
        model.snapshot = try await pipeline.latestProposals()
        return model
    }

    @Test(arguments: ScreenVariant.forThisRun)
    func theMotifsOfTheLearnedRule(_ variant: ScreenVariant) async throws {
        let model = try await Self.analysedMotifs()
        let motifs = model.proposals.filter { if case .imageCategory = $0.kind { true } else { false } }
        #expect(motifs.count == 3 && motifs.allSatisfy { $0.assetIDs.count == 20 }, "\(motifs.map { "\($0.title) \($0.assetIDs.count)" })")
        let report = await model.diagnosticReport(device: "test", system: "test")
        let lines = report.split(separator: "\n").filter { $0.hasPrefix("album rule") }
        for line in lines { print("SCREEN_FACT motifs \(line)") }
        #expect(lines.count == 4 && lines.first?.contains("photos 60, motifs over the minimum 3, suggested 3") == true)
        #expect(lines.contains { $0.contains("papers now/before 0/0") } && lines.last?.contains("hidden beside papers: by its text 0") == true)

        let view = ScreenTabs(selected: 0) { ProposalListView(area: nil) }
        let shown = try await ScreenRendering.render(view, variant, model: model, expecting: ["suggestion.row"])
        defer { shown.close() }
        ScreenRendering.emit("screen-motifs-\(variant.name)", shown)
        let elements = shown.elements()
        #expect(motifs.contains { motif in elements.contains { $0.label.contains(motif.title) } }, "motifs \(variant.name): no motif in the list")
        print("SCREEN_OK motifs \(variant.name): \(motifs.map(\.title).sorted())")
    }

    #if DEBUG && targetEnvironment(simulator)
    // MARK: Photos in Photos (the Mac proof only: its mode film gives the app photo access)

    /// The simulator's demo library as the UI tests write it (`DemoLibrary.seed`): its photos of trips and its papers.
    private static func demoPhotos() async throws -> (scenes: [AssetSnapshot], papers: [AssetSnapshot]) {
        await DemoLibrary.shared.seed(then: AppModel())
        let assets = try await PhotoKitLibrary().fetchAssets(includeHidden: false, knownDetails: [:])
        let table = DemoLibrary.analysisTable()
        var scenes: [AssetSnapshot] = [], papers: [AssetSnapshot] = []
        for asset in assets {
            switch table.entry(for: asset)?.kind {
            case .document: papers.append(asset)
            case .photo: scenes.append(asset)
            case .screenshot, nil: continue
            }
        }
        return (scenes, papers)
    }

    private static func answer(_ look: () async throws -> Bool) async -> String {
        do { return try await look() ? "no text" : "text" } catch { return "no answer" }
    }

    @Test(.enabled(if: FilmProofGate.isOn), .timeLimit(.minutes(12)))
    func theSecondLookAndTheCoverWithPhotos() async throws {
        try #require(PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized, "Mode film of mac-proof.yml gives the photo access")
        let demo = try await Self.demoPhotos(), papers = demo.papers
        let scenes = stride(from: 0, to: demo.scenes.count, by: max(1, demo.scenes.count / 12)).map { demo.scenes[$0] }
        print("A183_DEMO scenes=\(demo.scenes.count) looked_at=\(scenes.count) papers=\(papers.count)")
        try #require(!scenes.isEmpty && !papers.isEmpty)

        // The simulator's Photos has no small preview of photos it has just been given (run 51597465905: none within two minutes;
        // an iPhone has them): the look says so and never "no text". The same size made from the original is read.
        var answers: [String: Int] = [:]
        for (kind, assets) in [("scene", scenes), ("paper", papers)] {
            for asset in assets {
                let stored = await Self.answer { try await VisionAnalyzer().previewShowsNoText(asset) }
                let made = await Self.answer {
                    guard let image = try await ImageLoader.image(for: asset.id, quality: .localPreview, allowNetwork: false) else {
                        throw AnalysisError.unreadable
                    }
                    return try await VisionAnalyzer.showsNoText(image)
                }
                answers["\(kind) stored: \(stored)", default: 0] += 1
                answers["\(kind) made: \(made)", default: 0] += 1
            }
        }
        print("A183_LOOK \(answers.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))")
        print("A183_LOADS \(ImageLoadStats.summary)")
        #expect(answers["paper stored: no text"] == nil && answers["paper made: text"] == papers.count)
        #expect(answers["scene made: no text"] == scenes.count)

        // One analysis with Vision over them, and the list with a cover from Photos.
        let store = try AlbumistStore(url: nil), photos = scenes + papers
        let pipeline = AnalysisPipeline(store: store, reader: InMemoryLibraryReader(assets: photos), analyzer: VisionAnalyzer(), geocoder: nil,
                                        map: nil, conditions: FakeConditions(), settings: OrganizationSettings())
        let run = try await pipeline.run(scope: .all)
        print("A183_RUN looked=\(run.contentAnalyzed) text=\(run.textRecognized) paused=\(run.pausedBecause.map { "\($0)" } ?? "-")")
        let facts = try await pipeline.currentFacts(), paperIDs = Set(papers.map(\.id))
        for isPaper in [false, true] {
            let ranks = facts.filter { paperIDs.contains($0.id) == isPaper }.map { "\(PreviewRank($0))" }
            print("A183_RANK \(isPaper ? "papers" : "scenes") \(Dictionary(grouping: ranks) { $0 }.mapValues(\.count).sorted { $0.key < $1.key })")
        }
        if let rule = try await pipeline.albumRuleReport(of: facts) { for line in rule.lines { print("A183_REPORT \(line)") } }

        let model = AppModel()
        model.attachForTesting(store: store, pipeline: pipeline)
        model.setFactsForTesting(facts)
        let motif = AlbumProposal(id: .stable("category", "nature.sea"), kind: .imageCategory("nature.sea"), title: "Meer",
                                  assetIDs: Set(photos.map(\.id)), reasons: [.recognizedContent(count: photos.count, label: "Meer")])
        model.snapshot = ProposalSnapshot(generatedAt: .now, scope: .all, proposals: [motif], matches: [:])
        let variant = try #require(ScreenVariant.forThisRun.first)
        let view = ScreenTabs(selected: 0) { ProposalListView(area: nil) }
        let shown = try await ScreenRendering.render(view, variant, model: model, expecting: ["suggestion.row"])
        defer { shown.close() }
        try await Task.sleep(for: .seconds(3)) // the cover comes from Photos after the list stands
        ScreenRendering.emit("screen-motif-cover-\(variant.name)", shown)
    }
    #endif
}
