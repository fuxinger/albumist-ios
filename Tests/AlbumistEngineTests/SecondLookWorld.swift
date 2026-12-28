import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// An analysis that has read photos with an older build, for the tests of the second look (E30-149).
enum SecondLook {
    struct VisionFailed: Error {}

    /// Vision's answers hang on the first word of a photo's id: "good" (no paper by the rule, nothing on it), "id" (the same picture with
    /// a passport's text), "early" (the same, stored without document facts as the first builds did), "pin" (a secret), "letter" (a
    /// harmless text), "code" (only a code), "bill" (a receipt), "sign" and "lake" (never read).
    final class Eyes: ContentAnalyzing, @unchecked Sendable {
        let good: ContentAnalysis, sign: ContentAnalysis, lake: ContentAnalysis
        let read = Locked<[AssetID]>([]), looked = Locked<[AssetID]>([])
        /// What a look at the preview ends with, before the usual answer.
        let onLook = Hook<@Sendable (AssetID) async throws -> Void>({ _ in })
        /// The original was only readable as a preview (retried later).
        let onlyPreviews = Locked(false)
        /// Every original is only in iCloud, and the preview too small to read anything on it (Z595).
        let onlyInCloud = Locked(false)
        /// What the look for codes leaves open on every photo.
        let openCode = Locked<TextAnalysis.OpenCode?>(nil)

        init() throws {
            good = try #require(try PaperCoverTests.photos(today: true, new: false).first).content
            sign = try #require(try PaperCoverTests.photos(today: false, new: true).first).content
            lake = ContentAnalysis(labels: [LabelScore("lake", 0.9)], aestheticsScore: 0.5, isUtility: false)
        }

        static func kind(_ id: AssetID) -> String { String(id.rawValue.prefix { $0 != "-" }) }

        func analyzeContent(_ asset: AssetSnapshot, request: ContentAnalysisRequest) async throws -> ContentAnalysis {
            switch Self.kind(asset.id) {
            case "bill": ContentAnalysis(labels: [LabelScore("receipt", 0.9)], aestheticsScore: 0, isUtility: true)
            case "sign": sign
            case "lake": lake
            default: good
            }
        }

        func recognizeText(_ asset: AssetSnapshot, allowNetwork: Bool) async throws -> TextAnalysis {
            read.withLock { $0.append(asset.id) }
            if onlyInCloud.withLock({ $0 }), !allowNetwork { return TextAnalysis(text: "", source: .localPreview) }
            let text = switch Self.kind(asset.id) {
            case "id", "early": PaperCoverTests.passport
            case "pin": "Ihre PIN: 4711"
            case "letter": "HOTEL SONNE"
            default: ""
            }
            return TextAnalysis(text: text, barcodePayloads: Self.kind(asset.id) == "code" ? ["https://example.org"] : [],
                                openCode: openCode.withLock { $0 }, source: onlyPreviews.withLock { $0 } ? .localPreview : .original)
        }

        func previewShowsNoText(_ asset: AssetSnapshot) async throws -> Bool {
            looked.withLock { $0.append(asset.id) }
            try await onLook.now(asset.id)
            return !["id", "early", "pin", "letter", "code"].contains(Self.kind(asset.id))
        }

        func looks(at id: AssetID) -> Int { looked.withLock { $0.count { $0 == id } } }
        func forget() { looked.withLock { $0 = [] } }
    }

    struct World {
        let store: AlbumistStore, reader: InMemoryLibraryReader, eyes: Eyes, pipeline: AnalysisPipeline, all: [AssetID]
        let clock = HeldClock(Fixture.date("2026-07-01 12:00"))

        /// `count`: how many photos of each kind. `old`: analysed by the build before E30-149. `inCloud`: their originals only there.
        init(_ count: [String: Int], old: Bool = true, inCloud: Bool = false, settings: OrganizationSettings = AlbumRuleLibrary.german) async throws {
            let start = Fixture.date("2026-06-01 12:00")
            let names = count.sorted { $0.key < $1.key }.flatMap { kind, count in (0..<count).map { "\(kind)-\($0)" } }
            let assets = names.enumerated().map { index, name in
                AssetSnapshot(id: AssetID(name), subtypes: name.hasPrefix("shot") ? .screenshot : [], creationDate: start + Double(index) * 60)
            }
            (store, reader, eyes, all) = (try AlbumistStore(url: nil), InMemoryLibraryReader(assets: assets), try Eyes(), assets.map(\.id))
            eyes.onlyInCloud.withLock { $0 = inCloud }
            pipeline = AnalysisPipeline(
                store: store, reader: reader, analyzer: eyes, geocoder: FakeGeocoder(), map: AnalysisReliabilityTests.map,
                conditions: FakeConditions(), settings: settings, calendar: Fixture.calendar, time: ManualTime().source,
                now: { [clock] in clock.now.withLock { $0 } })
            #expect(try await pipeline.run().isComplete)
            #expect(eyes.looked.withLock { $0.isEmpty })
            if old { try await makeOld() }
        }

        /// The stored texts as a build before E30-149 left them.
        func makeOld() async throws {
            for (id, var result) in try await texts() {
                result.nothingOnIt = nil
                if Eyes.kind(id) == "early" { result.document = nil }
                try await store.saveResult(result, kind: "text", asset: id, version: AnalysisPipeline.textVersion)
            }
        }

        func texts() async throws -> [AssetID: TextResult] { try await store.results(TextResult.self, kind: "text") }
        func ids(_ kind: String) -> [AssetID] { all.filter { Eyes.kind($0) == kind } }
        func looked() -> [AssetID] { eyes.looked.withLock { $0 } }
        /// What is stored of all photos of a kind, and what covers make of them.
        func state(_ kind: String) async throws -> State {
            let texts = try await texts(), facts = try await pipeline.currentFacts().filter { Eyes.kind($0.id) == kind }
            return State(answers: Set(ids(kind).map { texts[$0]?.nothingOnIt }), ranks: Set(facts.map(PreviewRank.init)))
        }
    }

    struct State: Equatable {
        var answers: Set<Bool?>, ranks: Set<PreviewRank>

        /// Looked at, and nothing stood on it; something did, or nobody can say; not looked at yet.
        static let shows = State(answers: [true], ranks: [.photo])
        static let hidden = State(answers: [false], ranks: [.sensitive])
        static let waits = State(answers: [nil], ranks: [.sensitive])
    }
}
