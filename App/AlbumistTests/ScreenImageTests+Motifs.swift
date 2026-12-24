import CoreImage
import Foundation
import Photos
import SwiftUI
import Testing
import UIKit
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
        #expect(lines.count == 3 && lines.first?.contains("photos 60, motifs over the minimum 3, suggested 3") == true)
        #expect(lines.last?.contains("papers now/before 0/0") == true)

        let view = ScreenTabs(selected: 0) { ProposalListView(area: nil) }
        let shown = try await ScreenRendering.render(view, variant, model: model, expecting: ["suggestion.row"])
        defer { shown.close() }
        ScreenRendering.emit("screen-motifs-\(variant.name)", shown)
        let elements = shown.elements()
        #expect(motifs.contains { motif in elements.contains { $0.label.contains(motif.title) } }, "motifs \(variant.name): no motif in the list")
        print("SCREEN_OK motifs \(variant.name): \(motifs.map(\.title).sorted())")
    }

    // MARK: Photos in Photos (the Mac proof only: its mode film gives the app photo access)

    private enum Drawn: String, CaseIterable, Sendable {
        case landscape, page, code
    }

    /// Drawn pictures of 2,016 × 1,512 pixels: a landscape without any writing, a page of writing and a landscape with a code on it.
    private static func drawn(_ kind: Drawn) -> Data? {
        let size = CGSize(width: 2_016, height: 1_512), format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.9) { context in
            if kind == .page {
                UIColor.white.setFill()
                context.fill(CGRect(origin: .zero, size: size))
                let font = UIFont.systemFont(ofSize: 72)
                for line in 0..<14 {
                    ("Beispiel Zeile \(line + 1): Muster und Worte" as NSString)
                        .draw(at: CGPoint(x: 140, y: 90 + line * 96), withAttributes: [.font: font, .foregroundColor: UIColor.black])
                }
                return
            }
            let colours = [UIColor.systemBlue.cgColor, UIColor.systemTeal.cgColor, UIColor.systemGreen.cgColor] as CFArray
            if let sky = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colours, locations: [0, 0.55, 1]) {
                context.cgContext.drawLinearGradient(sky, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            }
            UIColor.systemYellow.setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 1_380, y: 180, width: 260, height: 260))
            guard kind == .code, let filter = CIFilter(name: "CIQRCodeGenerator") else { return }
            filter.setValue(Data("ALBUMIST BEISPIEL 1234567890".utf8), forKey: "inputMessage")
            guard let code = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 24, y: 24)),
                  let image = CIContext().createCGImage(code, from: code.extent) else { return }
            UIImage(cgImage: image).draw(in: CGRect(x: 260, y: 360, width: 800, height: 800))
        }
    }

    /// Into Photos as an app imports a picture. Off the main actor: Photos calls the change on its own queue.
    private nonisolated static func put(_ picture: Data) async throws -> AssetID? {
        let made = LockedBox<String?>(nil)
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .photo, data: picture, options: nil)
            made.value = request.placeholderForCreatedAsset?.localIdentifier
        }
        return made.value.map { AssetID($0) }
    }

    /// What the look at the small preview says; Photos makes the preview of a new photo some time after the photo.
    private static func look(_ asset: AssetSnapshot, within limit: Duration) async -> Bool? {
        let clock = ContinuousClock(), start = clock.now
        while true {
            if let answer = try? await VisionAnalyzer().previewShowsNoText(asset) { return answer }
            guard clock.now - start < limit else { return nil }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    @Test(.enabled(if: FilmProofGate.isOn), .timeLimit(.minutes(10)))
    func theSecondLookAndTheCoverWithPhotos() async throws {
        try #require(PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized, "Mode film of mac-proof.yml gives the photo access")
        let before = try await PhotoKitLibrary().fetchAssets(includeHidden: false, knownDetails: [:])
        var own: [Drawn: AssetID] = [:]
        for kind in Drawn.allCases { own[kind] = try await Self.put(try #require(Self.drawn(kind))) }
        let assets = Dictionary(try await PhotoKitLibrary().fetchAssets(includeHidden: false, knownDetails: [:]).map { ($0.id, $0) }) { first, _ in first }

        // The look: nothing stands on a landscape; a page and a code are never taken for one, whatever Photos hands over.
        var answers: [Drawn: Bool] = [:]
        for kind in Drawn.allCases {
            let asset = try #require(own[kind].flatMap { assets[$0] })
            let answer = await Self.look(asset, within: .seconds(60))
            answers[kind] = answer
            print("A183_LOOK \(kind.rawValue) shows_no_text=\(answer.map { "\($0)" } ?? "no preview")")
        }
        for (number, asset) in before.enumerated() {
            let answer = await Self.look(asset, within: .zero)
            print("A183_LOOK simulator photo \(number) shows_no_text=\(answer.map { "\($0)" } ?? "no preview")")
        }
        print("A183_LOADS \(ImageLoadStats.summary)")
        #expect(answers[.page] != true && answers[.code] != true)
        #expect(answers[.landscape] != false)

        // One analysis with Vision over the simulator's photos, and the list with a cover from Photos.
        let store = try AlbumistStore(url: nil)
        let pipeline = AnalysisPipeline(store: store, reader: PhotoKitLibrary(), analyzer: VisionAnalyzer(), geocoder: nil, map: nil,
                                        conditions: FakeConditions(), settings: OrganizationSettings())
        let run = try await pipeline.run(scope: .all)
        let facts = try await pipeline.currentFacts()
        let ranks = Dictionary(facts.map { ($0.id, PreviewRank($0)) }) { first, _ in first }
        print("A183_RUN looked=\(run.contentAnalyzed) text=\(run.textRecognized) paused=\(run.pausedBecause.map { "\($0)" } ?? "-")")
        for kind in Drawn.allCases {
            let fact = facts.first { $0.id == own[kind] }
            print("A183_RANK \(kind.rawValue) \(own[kind].flatMap { ranks[$0] }.map { "\($0)" } ?? "none") "
                  + "paper=\(fact?.looksLikeDocument == true) nothing_to_read=\(fact?.nothingToRead == true)")
        }
        if let rule = try await pipeline.albumRuleReport(of: facts) { for line in rule.lines { print("A183_REPORT \(line)") } }

        let model = AppModel()
        model.attachForTesting(store: store, pipeline: pipeline)
        model.setFactsForTesting(facts)
        let motif = AlbumProposal(id: .stable("category", "nature.sea"), kind: .imageCategory("nature.sea"), title: "Meer",
                                  assetIDs: Set(own.values), reasons: [.recognizedContent(count: own.count, label: "Meer")])
        model.snapshot = ProposalSnapshot(generatedAt: .now, scope: .all, proposals: [motif], matches: [:])
        let variant = try #require(ScreenVariant.forThisRun.first)
        let view = ScreenTabs(selected: 0) { ProposalListView(area: nil) }
        let shown = try await ScreenRendering.render(view, variant, model: model, expecting: ["suggestion.row"])
        defer { shown.close() }
        try await Task.sleep(for: .seconds(3)) // the cover comes from Photos after the list stands
        ScreenRendering.emit("screen-motif-cover-\(variant.name)", shown)
    }
}
