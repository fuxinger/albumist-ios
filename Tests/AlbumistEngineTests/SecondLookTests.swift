import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// The second look at photos whose text an older build read (E30-149): it stored an empty text for a photo without any text and for an ID
/// alike, so covers and the film left out both. Each such photo is looked at once, only on its small preview on the iPhone.
@Suite("The second look at old results")
struct SecondLookTests {
    typealias World = SecondLook.World
    typealias State = SecondLook.State

    static let every = ["good": 4, "id": 3, "early": 3, "pin": 2, "letter": 2, "code": 2, "bill": 2, "sign": 2, "lake": 5, "shot": 2]

    // MARK: What is looked at

    @Test("New photos need no second look: the read itself says whether nothing stood on them")
    func newPhotos() async throws {
        let w = try await World(Self.every, old: false)
        let expected: [String: State] = [
            "good": .shows, "id": .hidden, "early": .hidden, "pin": .hidden, "code": .hidden, "letter": State(answers: [false], ranks: [.photo]),
            "bill": State(answers: [true], ranks: [.sensitive]), "shot": State(answers: [true], ranks: [.document]),
            "sign": .waits, "lake": State(answers: [nil], ranks: [.photo]),
        ]
        for (kind, state) in expected { #expect(try await w.state(kind) == state, "\(kind)") }
        #expect(try await w.pipeline.run().isComplete)
        #expect(w.looked().isEmpty)
    }

    @Test("Only photos hidden for an empty text alone are looked at, once each, and only on their preview")
    func oldPhotos() async throws {
        let w = try await World(Self.every), before = try await w.texts(), read = w.eyes.read.withLock { $0 }
        #expect(try await w.state("good") == .waits)
        let report = try await w.pipeline.run()
        #expect(report.isComplete && report.textRecognized == 0)
        #expect(Set(w.looked()) == Set(["good", "early", "pin", "code"].flatMap(w.ids)) && w.looked().count == 11)
        #expect(w.eyes.read.withLock { $0 } == read, "an original was read")
        let expected: [String: State] = [
            "good": .shows, "early": .hidden, "pin": .hidden, "code": .hidden, "id": .waits, "bill": .waits, "sign": .waits, "shot": .waits,
            "letter": State(answers: [nil], ranks: [.photo]),
        ]
        for (kind, state) in expected { #expect(try await w.state(kind) == state, "\(kind)") }
        // Nothing but the answer changes, and the results keep their version.
        var after = try await w.texts()
        for id in after.keys { after[id]?.nothingOnIt = nil }
        #expect(after == before)
        #expect(try await w.store.resultAssets(kind: "text", minimumVersion: AnalysisPipeline.textVersion).count == before.count)
        w.eyes.forget()
        #expect(try await w.pipeline.run().isComplete)
        #expect(w.looked().isEmpty, "looked at twice")
    }

    /// The covers of the same run show them already: the suggestions are made after the text step.
    @Test func theSuggestionsOfTheSameRunKnow() async throws {
        let w = try await World(["good": 3, "lake": 3])
        #expect(try await w.pipeline.run().completedStages.contains(.proposals))
        #expect(try await w.state("good") == .shows)
    }

    @Test("A photo whose text could only be read from the preview is read again as before, and not looked at besides")
    func photosReadAgain() async throws {
        var settings = AlbumRuleLibrary.german
        settings.privacy.allowNetworkForAnalysis = true
        let w = try await World(["good": 3], settings: settings)
        for (id, var result) in try await w.texts() {
            result.text?.source = .localPreview
            result.retries = 1
            try await w.store.saveResult(result, kind: "text", asset: id, version: AnalysisPipeline.textVersion)
        }
        #expect(try await w.pipeline.run().textRecognized == 3)
        #expect(w.looked().isEmpty)
        #expect(try await w.state("good") == .shows)
    }

    @Test("With no text step there is no second look; it comes once the step is on again")
    func textStepOff() async throws {
        let w = try await World(["good": 3, "early": 1])
        var settings = AlbumRuleLibrary.german
        settings.enabledAreas.subtract([.screenshots, .documents, .messenger])
        await w.pipeline.update(settings: settings)
        #expect(try await w.pipeline.run().isComplete)
        #expect(w.looked().isEmpty)
        #expect(try await w.state("good") == .waits)
        await w.pipeline.update(settings: AlbumRuleLibrary.german)
        #expect(try await w.pipeline.run().isComplete)
        #expect(w.looked().count == 4)
        #expect(try await w.state("good") == .shows)
    }

    /// Newer masks withhold a text stored before: something stood there, whatever a small preview shows of it.
    @Test func aTextWithheldLaterIsNotLookedAt() async throws {
        let w = try await World(["good": 1])
        let id = w.all[0]
        try await w.store.saveResult(TextResult(text: TextAnalysis(text: "Ihre PIN: 4711", source: .original)), kind: "text", asset: id,
                                     version: AnalysisPipeline.textVersion)
        try await w.store.setValue(1, forKey: AnalysisPipeline.Key.textMaskVersion)
        #expect(try await w.pipeline.run().isComplete)
        let result = try #require(try await w.texts()[id])
        #expect(result.text?.text == "" && result.nothingOnIt == false && w.looked().isEmpty)
        #expect(try await w.state("good") == .hidden)
    }

    // MARK: The diagnostic report

    @Test("The report counts the papers now and before, those that show again, and those that still wait")
    func diagnosticReport() async throws {
        let w = try await World(Self.every)
        func lines() async throws -> [String] {
            let facts = try await w.pipeline.currentFacts()
            return Array(try #require(try await w.pipeline.albumRuleReport(of: facts)).lines.suffix(2))
        }
        // Papers before: all that were read but the screenshots. Now only the bills, and the signs. The letters show without a second look.
        // Beside them every photo with an empty text is hidden, and after the look only those on which something stood (Z595, Z596).
        #expect(try await lines() == ["album rule papers now/before 4/18, show again 2, wait for a second look 11",
                                      "album rule hidden beside papers: by its text 0, by an empty text 14"])
        #expect(try await w.pipeline.run().isComplete)
        #expect(try await lines() == ["album rule papers now/before 4/18, show again 6, wait for a second look 0",
                                      "album rule hidden beside papers: by its text 0, by an empty text 10"])
    }
}
