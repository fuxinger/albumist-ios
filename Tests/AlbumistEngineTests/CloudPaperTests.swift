import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// BEFUNDE Z595: a photo of a note with a PIN lay only in iCloud. Nothing was readable on its small preview, that counted as "nothing
/// stands on it", and the note could be a cover or fill the screen in the film. Only the original says that nothing is written on a
/// photo; until it is read, the photo is what it was before E30-149: hidden.
@Suite("Z595: a small preview never says that nothing is written on a photo")
struct CloudPaperTests {
    typealias World = SecondLook.World
    typealias State = SecondLook.State

    static let kinds = ["good": 3, "id": 2, "pin": 2, "letter": 2, "code": 2, "shot": 2]

    static func consenting() -> OrganizationSettings {
        var settings = AlbumRuleLibrary.german
        settings.privacy.allowNetworkForAnalysis = true
        return settings
    }

    @Test("Hidden day after day, and shown once the original is read and nothing stands on it")
    func onlyInTheCloud() async throws {
        let w = try await World(Self.kinds, old: false, inCloud: true)
        for day in 0..<4 {
            for kind in Self.kinds.keys { #expect(try await w.state(kind) == .waits, "\(kind), day \(day)") }
            #expect(w.looked().isEmpty, "the small preview was asked once more")
            w.clock.now.withLock { $0 += 86_400 }
            #expect(try await w.pipeline.run().isComplete)
        }
        await w.pipeline.update(settings: Self.consenting())
        #expect(try await w.pipeline.run().isComplete)
        let expected: [String: State] = ["good": .shows, "id": .hidden, "pin": .hidden, "code": .hidden,
                                         "letter": State(answers: [false], ranks: [.photo]), "shot": State(answers: [true], ranks: [.document])]
        for (kind, state) in expected { #expect(try await w.state(kind) == state, "\(kind), with the originals") }
    }

    /// Stored by a build that asked the preview, at the first read or as a second look: the answer no longer counts from the first
    /// start on, and no photo is read again for it.
    @Test func storedWrongly() async throws {
        let w = try await World(["good": 3, "shot": 2], old: false)
        #expect(try await w.state("good") == .shows)
        for (id, var result) in try await w.texts() {
            result.text?.source = .localPreview
            result.retries = 1
            #expect(result.nothingOnIt == true)
            try await w.store.saveResult(result, kind: "text", asset: id, version: AnalysisPipeline.textVersion)
        }
        for kind in ["good", "shot"] { #expect(try await w.state(kind).ranks == [.sensitive], "\(kind)") }
        let read = w.eyes.read.withLock { $0.count }
        #expect(try await w.pipeline.run().isComplete)
        #expect(w.eyes.read.withLock { $0.count } == read && w.looked().isEmpty)
        #expect(try await w.state("good").ranks == [.sensitive])
        // With the originals allowed, those are read, and only those of a preview.
        await w.pipeline.update(settings: Self.consenting())
        #expect(try await w.pipeline.run().textRecognized == 5)
        #expect(try await w.state("good") == .shows)
    }

    /// A harmless word large enough to read on the preview says nothing about the small print under it.
    @Test func aWordOnThePreview() async throws {
        let w = try await World(["letter": 2, "lake": 1], old: false)
        #expect(try await w.state("letter").ranks == [.photo])
        for id in w.ids("letter") {
            var result = try #require(try await w.texts()[id])
            result.text?.source = .localPreview
            try await w.store.saveResult(result, kind: "text", asset: id, version: AnalysisPipeline.textVersion)
        }
        #expect(try await w.state("letter").ranks == [.sensitive])
        #expect(try await w.state("lake").ranks == [.photo], "a photo nobody reads for text")
    }

    /// What Vision says of the codes, as the analyzer hands it on.
    @Test func whatTheLookForCodesSays() {
        func answer(_ codes: [String?]?) -> TextAnalysis { TextAnalysis(text: "", codes: codes, source: .original) }
        #expect(answer([]) == TextAnalysis(text: "", source: .original))
        #expect(answer(["a", "b"]) == TextAnalysis(text: "", barcodePayloads: ["a", "b"], source: .original))
        #expect(answer(["a", nil]) == TextAnalysis(text: "", barcodePayloads: ["a"], openCode: .unread, source: .original))
        #expect(answer(nil) == TextAnalysis(text: "", openCode: .checkFailed, source: .original))
        #expect([answer([]), answer(["a"]), answer([nil]), answer(nil)].map(AnalysisPipeline.nothingStands) == [true, false, false, nil])
    }

    /// A code that is there and cannot be read is no empty photo. Where the look for codes failed, the second look says it.
    @Test(arguments: [TextAnalysis.OpenCode.unread, .checkFailed])
    func aCodeNobodyCouldRead(_ code: TextAnalysis.OpenCode) async throws {
        let w = try await World(["lake": 1], old: false)
        w.eyes.openCode.withLock { $0 = code }
        let more = AssetSnapshot(id: "good-later", creationDate: Fixture.date("2026-06-02 12:00"))
        await w.reader.set(assets: try await w.store.allAssets() + [more])
        #expect(try await w.pipeline.run().isComplete)
        #expect(try await w.texts()[more.id]?.nothingOnIt == (code == .unread ? false : nil))
        #expect(try await w.texts()[more.id]?.text?.openCode == nil, "kept")
        #expect(try await w.state("good").ranks == [.sensitive])
        #expect(try await w.pipeline.run().isComplete)
        #expect(w.looked() == (code == .unread ? [] : [more.id]))
        #expect(try await w.state("good").ranks == [code == .unread ? .sensitive : .photo])
    }
}
