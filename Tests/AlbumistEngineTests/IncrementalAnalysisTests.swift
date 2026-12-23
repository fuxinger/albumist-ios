import Foundation
import Synchronization
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistWorldMap
import AlbumistTestSupport

/// Regression tests for the analysis findings of the cross-review of 14.11.2026
/// (docs/review/AUDIT_2026-11-14.md, group 2, 4.2, 5.1, 5.4, 5.6).
@Suite("Incremental analysis")
struct IncrementalAnalysisTests {
    static let map: OfflineWorldMap = PipelineTests.map

    /// Analyzer whose answers the test changes between runs.
    final class ScriptedAnalyzer: ContentAnalyzing, @unchecked Sendable {
        struct State {
            /// Content reads that fail before one succeeds, per asset.
            var contentFailures: [AssetID: Int] = [:]
            /// Text from the original (needs the network for `cloudOnly`) and from the preview.
            var original: [AssetID: String] = [:]
            var preview: [AssetID: String] = [:]
            var cloudOnly: Set<AssetID> = []
            var textCalls: [(AssetID, Bool)] = []
            var contentCalls = 0
        }
        let state = Locked(State())
        let onText = Locked<(@Sendable () async -> Void)?>(nil)

        func analyzeContent(_ asset: AssetSnapshot, request: ContentAnalysisRequest) async throws -> ContentAnalysis {
            let fail = state.withLock { s -> Bool in
                s.contentCalls += 1
                guard let left = s.contentFailures[asset.id], left > 0 else { return false }
                s.contentFailures[asset.id] = left - 1
                return true
            }
            if fail { throw AnalysisError.unreadable }
            return ContentAnalysis(labels: [LabelScore("document", 0.9)], source: .localPreview)
        }

        func recognizeText(_ asset: AssetSnapshot, allowNetwork: Bool) async throws -> TextAnalysis {
            if let hook = onText.withLock({ $0 }) { await hook() }
            return state.withLock { s in
                s.textCalls.append((asset.id, allowNetwork))
                if s.cloudOnly.contains(asset.id) && !allowNetwork {
                    return TextAnalysis(text: s.preview[asset.id] ?? "", source: .localPreview)
                }
                return TextAnalysis(text: s.original[asset.id] ?? "", source: .original)
            }
        }
    }

    final class Clock: @unchecked Sendable {
        let value = Locked(Fixture.date("2026-07-01 12:00"))
        func advance(_ seconds: TimeInterval) { value.withLock { $0 += seconds } }
    }

    func pipeline(
        store: AlbumistStore, reader: InMemoryLibraryReader, analyzer: ScriptedAnalyzer, conditions: FakeConditions = FakeConditions(),
        clock: Clock = Clock(), batchSize: Int = 10, network: Bool = false, cellular: Bool = false, readsText: Bool = true
    ) -> AnalysisPipeline {
        var settings = OrganizationSettings()
        settings.titleLanguage = .german
        if !readsText { settings.enabledAreas.subtract([.screenshots, .documents, .messenger]) }
        settings.privacy.allowNetworkForAnalysis = network
        settings.privacy.allowCellularDownloads = cellular
        return AnalysisPipeline(
            store: store, reader: reader, analyzer: analyzer, geocoder: FakeGeocoder(), map: Self.map,
            conditions: conditions, settings: settings, calendar: Fixture.calendar, time: ManualTime().source,
            batchSize: batchSize, now: { clock.value.withLock { $0 } }
        )
    }

    func screenshots(_ count: Int) -> (assets: [AssetSnapshot], ids: [AssetID]) {
        var lib = LibraryBuilder()
        var ids: [AssetID] = []
        for day in 1...count {
            ids.append(lib.photo(at: Fixture.date(String(format: "2026-06-%02d 20:00", day)), nil, subtypes: .screenshot))
        }
        return (lib.assets, ids)
    }

    // MARK: 2.1 trip identity

    @Test func deletedTripStaysSuppressedAfterEarlierPhotoImport() async throws {
        let s = try PipelineTests().setup()
        _ = try await s.pipeline.run()
        let first = try #require(try await s.pipeline.latestProposals())
        let trip = try #require(first.proposals.first { $0.kind == .trip && $0.title.hasPrefix("Rom,") })
        try await s.store.addOverride(UserOverride(scope: .source(trip.id), decision: .rejectProposal))

        // An older photo of the trip arrives (shared by a friend), and the first one is deleted.
        var assets = try await s.reader.fetchAssets(includeHidden: false, knownDetails: [:])
        let romeFirst = try #require(assets.first { $0.id == s.ids.rome[0] })
        var earlier = romeFirst
        earlier.id = "imported-earlier"
        earlier.creationDate = romeFirst.creationDate!.addingTimeInterval(-3 * 3600)
        assets.append(earlier)
        assets.removeAll { $0.id == s.ids.rome[1] }
        await s.reader.set(assets: assets)
        _ = try await s.pipeline.run(mode: .refinement)

        let trips = try #require(try await s.store.value([Trip].self, forKey: "analysis.trips"))
        let rome = try #require(trips.first { $0.geotaggedAssetIDs.contains("imported-earlier") })
        #expect(rome.id == trip.id)
        let next = try #require(try await s.pipeline.latestProposals())
        #expect(!next.proposals.contains { $0.kind == .trip && $0.title.hasPrefix("Rom,") })
    }

    // MARK: 2.2 / 2.3 / 2.5 store invalidation

    @Test func changedOrRemovedGPSInvalidatesStoredPlace() async throws {
        let store = try AlbumistStore(url: nil)
        let rome = GeoCoordinate(latitude: 41.9, longitude: 12.5)
        var a = AssetSnapshot(id: "a", creationDate: Fixture.date("2026-05-01 10:00"), location: rome, pixelWidth: 10, pixelHeight: 10)
        var b = AssetSnapshot(id: "b", creationDate: Fixture.date("2026-05-01 11:00"), location: rome, pixelWidth: 10, pixelHeight: 10)
        var c = AssetSnapshot(id: "c", creationDate: Fixture.date("2026-05-01 12:00"), location: rome, pixelWidth: 10, pixelHeight: 10)
        _ = try await store.upsertAssets([a, b, c])
        let place = ResolvedPlace(components: PlaceComponents(country: "Italien"), source: .gpsReverseGeocoded, resolvedAt: Date(), precisionMeters: 1000)
        try await store.setPlaces(["a": place, "b": place, "c": place])

        a.location = GeoCoordinate(latitude: 48.1, longitude: 11.6) // moved
        b.location = nil                                            // removed
        c.isFavorite = true; c.modificationDate = Date()            // unrelated change
        #expect(try await store.upsertAssets([a, b, c]) == ["a", "b", "c"])
        let places = try await store.places()
        #expect(places["a"] == nil)
        #expect(places["b"] == nil)
        #expect(places["c"] != nil)
    }

    @Test func incrementalScanKeepsRawMetadata() async throws {
        let raw = AssetSnapshot(id: "raw", subtypes: [.raw], creationDate: Fixture.date("2026-05-01 10:00"),
                                pixelWidth: 10, pixelHeight: 10, originalFilename: "IMG_1.DNG", uniformTypeIdentifier: "com.adobe.raw-image")
        let reader = InMemoryLibraryReader(assets: [raw])
        let store = try AlbumistStore(url: nil)
        for _ in 0..<2 {
            let scanned = try await reader.fetchAssets(includeHidden: false, knownDetails: try await store.assetsWithFileDetails())
            _ = try await store.upsertAssets(scanned)
        }
        let second = try await reader.fetchAssets(includeHidden: false, knownDetails: try await store.assetsWithFileDetails())
        #expect(second[0].uniformTypeIdentifier == nil) // details were not read again …
        #expect(try await store.upsertAssets(second).isEmpty) // … and nothing counts as changed
        let stored = try #require(try await store.asset("raw"))
        #expect(stored.subtypes.contains(.raw))
        #expect(stored.uniformTypeIdentifier == "com.adobe.raw-image")
        #expect(stored.originalFilename == "IMG_1.DNG")
    }

    /// Photos had no file details at the first read (A180-34): they are stored when they come, the photo does not count as changed, keeps
    /// its analysis, and the next read asks for them no more.
    @Test func fileDetailsThatComeLaterAreStored() async throws {
        let bare = AssetSnapshot(id: "a", creationDate: Fixture.date("2026-05-01 10:00"), pixelWidth: 10, pixelHeight: 10)
        let store = try AlbumistStore(url: nil)
        #expect(try await store.upsertAssets([bare]) == ["a"])
        try await store.saveResult(TextResult(text: nil), kind: "text", asset: "a", version: 1)
        #expect(try await store.assetsWithFileDetails().isEmpty)
        var named = bare
        (named.originalFilename, named.uniformTypeIdentifier) = ("IMG-20260712-WA0007.jpg", "public.jpeg")
        #expect(try await store.upsertAssets([named]).isEmpty)
        #expect(try await store.asset("a")?.originalFilename == "IMG-20260712-WA0007.jpg")
        #expect(try await store.assetsWithFileDetails().keys.sorted() == ["a"])
        #expect(try await store.result(TextResult.self, kind: "text", asset: "a") != nil)
        let writes = await store.libraryRowWrites
        for later in [bare, named] { #expect(try await store.upsertAssets([later]).isEmpty) }
        #expect(await store.libraryRowWrites == writes)
        #expect(try await store.asset("a")?.originalFilename == "IMG-20260712-WA0007.jpg")
    }

    /// The type is known, only the name is missing: it is asked for again too, or the photo would be offered for good (second check, K-1).
    @Test func aNameThatComesLaterIsStored() async throws {
        let nameless = AssetSnapshot(id: "a", creationDate: Fixture.date("2026-05-01 10:00"), pixelWidth: 10, pixelHeight: 10,
                                     originalFilename: "", uniformTypeIdentifier: "public.jpeg")
        let store = try AlbumistStore(url: nil)
        #expect(try await store.upsertAssets([nameless]) == ["a"])
        #expect(try await store.assetsWithFileDetails().isEmpty)
        #expect(try await store.fileDetails(for: ["a"]).isEmpty)
        let writes = await store.libraryRowWrites
        #expect(try await store.upsertAssets([nameless]).isEmpty)
        #expect(await store.libraryRowWrites == writes, "still without a name: nothing to store")
        var named = nameless
        named.originalFilename = "IMG-20260712-WA0007.jpg"
        #expect(try await store.upsertAssets([named]).isEmpty)
        #expect(try await store.asset("a") == named)
        #expect(try await store.assetsWithFileDetails().keys.sorted() == ["a"])
        #expect(try await store.fileDetails(for: ["a"]).keys.sorted() == ["a"])
    }

    @Test func resourceScanCursorSurvivesStoreRebuild() async throws {
        let raw = AssetSnapshot(id: "raw", subtypes: [.raw], creationDate: Fixture.date("2026-05-01 10:00"),
                                pixelWidth: 10, pixelHeight: 10, uniformTypeIdentifier: "com.adobe.raw-image")
        let reader = InMemoryLibraryReader(assets: [raw])
        let old = try AlbumistStore(url: nil)
        _ = try await old.upsertAssets(try await reader.fetchAssets(includeHidden: false, knownDetails: try await old.assetsWithFileDetails()))
        // A rebuilt (empty) database asks for all details again.
        let rebuilt = try AlbumistStore(url: nil)
        _ = try await rebuilt.upsertAssets(try await reader.fetchAssets(includeHidden: false, knownDetails: try await rebuilt.assetsWithFileDetails()))
        #expect(try await rebuilt.asset("raw")?.subtypes.contains(.raw) == true)
    }

    @Test func modifiedScreenshotInvalidatesOCRAndSearchIndex() async throws {
        let (assets, ids) = screenshots(2)
        let analyzer = ScriptedAnalyzer()
        analyzer.state.withLock { $0.original = [ids[0]: "Rechnung Nummer 4711", ids[1]: "Bestellung Nummer 0815"] }
        let reader = InMemoryLibraryReader(assets: assets)
        let store = try AlbumistStore(url: nil)
        let p = pipeline(store: store, reader: reader, analyzer: analyzer)
        _ = try await p.run()
        #expect(try await store.searchText("Rechnung") == [ids[0]])

        // The first screenshot is cropped: the old text must not stay findable.
        var edited = assets
        edited[0].modificationDate = Fixture.date("2026-06-10 09:00")
        edited[0].pixelWidth = 800
        await reader.set(assets: edited)
        analyzer.state.withLock { $0.original[ids[0]] = "" }
        _ = try await p.run()
        #expect(try await store.searchText("Rechnung").isEmpty)
        #expect(try await store.recognizedText(for: ids[0]) == nil)
        #expect(try await store.searchText("Bestellung") == [ids[1]])
        #expect(analyzer.state.withLock { $0.textCalls.filter { $0.0 == ids[0] }.count } == 2)
    }

    // MARK: 2.4 preview text is read again

    @Test func ocrPreviewIsRefinedWhenOriginalBecomesAvailable() async throws {
        let (assets, ids) = screenshots(1)
        let analyzer = ScriptedAnalyzer()
        analyzer.state.withLock {
            $0.cloudOnly = [ids[0]]
            $0.preview = [ids[0]: "Rechnvng"]
            $0.original = [ids[0]: "Rechnung Betrag 42 Euro"]
        }
        let reader = InMemoryLibraryReader(assets: assets)
        let store = try AlbumistStore(url: nil)
        let clock = Clock()
        _ = try await pipeline(store: store, reader: reader, analyzer: analyzer, clock: clock, network: false).run()
        #expect(try await store.searchText("Rechnvng") == [ids[0]])

        // Without the network nothing changes; with it, but too soon, neither.
        _ = try await pipeline(store: store, reader: reader, analyzer: analyzer, clock: clock, network: false).run(mode: .refinement)
        clock.advance(600)
        _ = try await pipeline(store: store, reader: reader, analyzer: analyzer, clock: clock, network: true).run(mode: .refinement)
        #expect(analyzer.state.withLock { $0.textCalls.count } == 1)

        clock.advance(3600)
        _ = try await pipeline(store: store, reader: reader, analyzer: analyzer, clock: clock, network: true).run(mode: .refinement)
        #expect(analyzer.state.withLock { $0.textCalls.count } == 2)
        #expect(try await store.searchText("Rechnvng").isEmpty)
        #expect(try await store.searchText("Betrag") == [ids[0]])
        let result = try #require(try await store.result(TextResult.self, kind: "text", asset: ids[0]))
        #expect(result.text?.source == .original)
        #expect(result.retries == nil)

        // Final now: no further reads.
        clock.advance(7200)
        _ = try await pipeline(store: store, reader: reader, analyzer: analyzer, clock: clock, network: true).run(mode: .refinement)
        #expect(analyzer.state.withLock { $0.textCalls.count } == 2)
    }

    // MARK: 5.1 temporary read failures

    @Test func temporaryPreviewFailureIsRetriedWithoutMetadataChange() async throws {
        let (assets, ids) = screenshots(3)
        let analyzer = ScriptedAnalyzer()
        analyzer.state.withLock { $0.contentFailures = [ids[1]: 1] }
        let reader = InMemoryLibraryReader(assets: assets)
        let store = try AlbumistStore(url: nil)
        let clock = Clock()
        let p = pipeline(store: store, reader: reader, analyzer: analyzer, clock: clock)
        let first = try await p.run()
        #expect(first.contentAnalyzed == 2)
        #expect(try await store.countNeedingAnalysis(version: AnalysisPipeline.contentVersion) == 1)
        #expect(try await store.result(ContentAnalysis.self, kind: "content", asset: ids[1])?.failedAttempts == 1)

        // Retried in a later run, spaced out (first device test 15.11.: catch-up runs follow
        // each other within seconds).
        clock.advance(ContentAnalysis.retrySpacing)
        let second = try await p.run()
        #expect(second.contentAnalyzed == 1)
        let result = try #require(try await store.result(ContentAnalysis.self, kind: "content", asset: ids[1]))
        #expect(result.failedAttempts == nil)
        #expect(result.labels.contains { $0.identifier == "document" })
    }

    @Test func unreadablePhotoIsGivenUpAfterThreeRuns() async throws {
        let (assets, ids) = screenshots(2)
        let analyzer = ScriptedAnalyzer()
        analyzer.state.withLock { $0.contentFailures = [ids[0]: 10] }
        let reader = InMemoryLibraryReader(assets: assets)
        let store = try AlbumistStore(url: nil)
        let clock = Clock()
        let p = pipeline(store: store, reader: reader, analyzer: analyzer, clock: clock)
        for _ in 0..<3 {
            _ = try await p.run()
            clock.advance(ContentAnalysis.retrySpacing)
        }
        #expect(try await store.countNeedingAnalysis(version: AnalysisPipeline.contentVersion) == 0)
        #expect(try await store.result(ContentAnalysis.self, kind: "content", asset: ids[0])?.failedAttempts == 3)
        let reads = analyzer.state.withLock { $0.contentCalls }
        _ = try await p.run()
        #expect(analyzer.state.withLock { $0.contentCalls } == reads)
    }

    // MARK: 5.4 network rule per photo

    @Test func ocrRechecksWiFiBeforeEveryOriginalRequest() async throws {
        let (assets, ids) = screenshots(2)
        let analyzer = ScriptedAnalyzer()
        analyzer.state.withLock {
            $0.cloudOnly = Set(ids)
            $0.original = [ids[0]: "Rechnung", ids[1]: "Bestellung"]
        }
        let conditions = FakeConditions(wifi: true)
        // The phone leaves Wi-Fi while the first screenshot is read.
        analyzer.onText.withLock { $0 = { conditions.state.withLock { $0.wifi = false } } }
        let reader = InMemoryLibraryReader(assets: assets)
        let store = try AlbumistStore(url: nil)
        _ = try await pipeline(store: store, reader: reader, analyzer: analyzer, conditions: conditions, network: true).run()
        let calls = analyzer.state.withLock { $0.textCalls }
        #expect(calls.count == 2)
        #expect(calls.filter { $0.1 }.count == 1)
        #expect(calls.last?.1 == false)
    }

    // MARK: Audit 2, 5.1 / 5.2 consent switched off during a run

    /// Switching off "use the network for analysis" while screenshots are read: the next photo
    /// is read without the network, not only the next run.
    @Test func ocrStopsNetworkRequestsAfterConsentIsRevoked() async throws {
        let (assets, ids) = screenshots(3)
        let analyzer = ScriptedAnalyzer()
        analyzer.state.withLock {
            $0.cloudOnly = Set(ids)
            $0.original = Dictionary(uniqueKeysWithValues: ids.map { ($0, "Rechnung") })
        }
        let store = try AlbumistStore(url: nil)
        let p = pipeline(store: store, reader: InMemoryLibraryReader(assets: assets), analyzer: analyzer,
                         conditions: FakeConditions(wifi: true), network: true)
        var revoked = OrganizationSettings()
        revoked.titleLanguage = .german
        revoked.privacy.allowNetworkForAnalysis = false
        let off = revoked
        analyzer.onText.withLock { $0 = { await p.update(settings: off) } }
        _ = try await p.run()
        let calls = analyzer.state.withLock { $0.textCalls }
        #expect(calls.count == 3)
        #expect(calls.filter { $0.1 }.count == 1)
    }

    /// Audit 2, 6.1: texts stored before the stricter masks are masked again once, without
    /// reading the photos again.
    @Test func textsStoredByOlderMasksAreMaskedAgain() async throws {
        let (assets, ids) = screenshots(1)
        let store = try AlbumistStore(url: nil)
        _ = try await store.upsertAssets(assets)
        let old = "Karte 4111 1111\n1111 1111 Danke"
        try await store.saveResult(TextResult(text: TextAnalysis(text: old, source: .original)), kind: "text",
                                   asset: ids[0], version: AnalysisPipeline.textVersion)
        try await store.indexText(old, for: ids[0])
        let analyzer = ScriptedAnalyzer()
        _ = try await pipeline(store: store, reader: InMemoryLibraryReader(assets: assets), analyzer: analyzer).run()
        let stored = try await store.result(TextResult.self, kind: "text", asset: ids[0])?.text?.text
        #expect(stored?.contains("1111") == false)
        #expect(stored?.contains("Danke") == true)
        #expect(try await store.searchText("4111").isEmpty)
        #expect(try await store.searchText("Danke") == [ids[0]])
        #expect(analyzer.state.withLock { $0.textCalls }.isEmpty)
    }

    /// Review finding P2-04: texts stored with the masks of version 2 (IBAN with dots, the back
    /// of an ID card) are masked again once, without reading the photos again.
    @Test func textsStoredByMaskVersionTwoAreMaskedAgain() async throws {
        let (assets, ids) = screenshots(2)
        let store = try AlbumistStore(url: nil)
        _ = try await store.upsertAssets(assets)
        try await store.setValue(2, forKey: AnalysisPipeline.Key.textMaskVersion)
        let iban = "Bitte überweisen auf DE89.3704.0044.0532.0130.00 danke"
        let idBack = "Augenfarbe BRAUN Größe 178 IDD<<L01X00T471<<<<<<<<<<<<<<< MUSTERMANN<<ERIKA<<<<<<<<<<<<<"
        for (id, text) in zip(ids, [iban, idBack]) {
            var result = TextResult(text: TextAnalysis(text: text, source: .original))
            // Document facts as version 2 stored them, with the subject line unmasked.
            result.document = try JSONDecoder().decode(DocumentInfo.self, from: Data(#"""
                {"type":"letter","typeReliability":1,"subject":"Ihr Konto DE89-3704-0044-0532-0130-00","keywords":[],"sensitivity":"financial"}
                """#.utf8))
            try await store.saveResult(result, kind: "text", asset: id, version: AnalysisPipeline.textVersion)
            try await store.indexText(text, for: id)
        }
        let analyzer = ScriptedAnalyzer()
        _ = try await pipeline(store: store, reader: InMemoryLibraryReader(assets: assets), analyzer: analyzer).run()
        let first = try await store.result(TextResult.self, kind: "text", asset: ids[0])?.text?.text
        #expect(first?.contains("0532") == false)
        #expect(first?.contains("danke") == true)
        #expect(try await store.searchText("0532").isEmpty)
        #expect(try await store.result(TextResult.self, kind: "text", asset: ids[0])?.document?.subject == "Ihr Konto IBAN ••••")
        #expect(try await store.result(TextResult.self, kind: "text", asset: ids[1])?.text?.text == "")
        #expect(try await store.result(TextResult.self, kind: "text", asset: ids[1])?.document?.subject == nil)
        #expect(try await store.searchText("Augenfarbe").isEmpty)
        #expect(try await store.searchText("danke") == [ids[0]])
        #expect(analyzer.state.withLock { $0.textCalls }.isEmpty)
    }

    /// Second review of P2-04: version 2 stored no text for a medical or ID document, but its
    /// subject line in full, and masking again skipped every result without text, so an IBAN
    /// in such a subject stayed on disk.
    @Test func subjectsOfDocumentsWithoutStoredTextAreClearedToo() async throws {
        let (assets, ids) = screenshots(2)
        let store = try AlbumistStore(url: nil)
        _ = try await store.upsertAssets(assets)
        try await store.setValue(2, forKey: AnalysisPipeline.Key.textMaskVersion)
        for (id, sensitivity) in zip(ids, ["medical", "identity"]) {
            var result = TextResult(text: TextAnalysis(text: "", source: .original))
            result.document = try JSONDecoder().decode(DocumentInfo.self, from: Data(#"""
                {"type":"letter","typeReliability":1,"subject":"Befund, Erstattung auf DE89 3704 0044 0532 0130 00","keywords":[],"sensitivity":"\#(sensitivity)"}
                """#.utf8))
            try await store.saveResult(result, kind: "text", asset: id, version: AnalysisPipeline.textVersion)
        }
        let analyzer = ScriptedAnalyzer()
        _ = try await pipeline(store: store, reader: InMemoryLibraryReader(assets: assets), analyzer: analyzer).run()
        #expect(try await store.result(TextResult.self, kind: "text", asset: ids[0])?.document?.subject == nil)
        #expect(try await store.result(TextResult.self, kind: "text", asset: ids[1])?.document?.subject == nil)
        for id in ids {
            #expect(try await store.result(TextResult.self, kind: "text", asset: id)?.document?.type == .letter, "the facts stay")
        }
        #expect(analyzer.state.withLock { $0.textCalls }.isEmpty)
    }

    /// Review G2-03: an English medical letter counted as an ordinary letter, so its text and
    /// subject were stored. Mask version 5 removes them once, without reading the photo again,
    /// and marks the document as medical (the document proposals leave it out then). Second
    /// review: also when no text is read any more (screenshots, documents and messenger off).
    @Test(arguments: [true, false])
    func englishMedicalLettersStoredByMaskVersionFourAreRemoved(readsText: Bool) async throws {
        let (assets, ids) = screenshots(2)
        let store = try AlbumistStore(url: nil)
        _ = try await store.upsertAssets(assets)
        try await store.setValue(4, forKey: AnalysisPipeline.Key.textMaskVersion)
        let medical = "Dear Mr Smith,\nSubject: Diagnosis of type 2 diabetes\nDiagnosis: type 2 diabetes mellitus. Medication: Metformin 500 mg.\nSincerely, Dr. Jones"
        let ordinary = "Dear Anna,\nSubject: Garden party\nSee you on Friday!\nSincerely, Tom"
        for (id, (text, subject)) in zip(ids, [(medical, "Diagnosis of type 2 diabetes"), (ordinary, "Garden party")]) {
            var result = TextResult(text: TextAnalysis(text: text, source: .original))
            result.document = try JSONDecoder().decode(DocumentInfo.self, from: Data(#"""
                {"type":"letter","typeReliability":1,"subject":"\#(subject)","keywords":[],"sensitivity":"normal"}
                """#.utf8))
            try await store.saveResult(result, kind: "text", asset: id, version: AnalysisPipeline.textVersion)
            try await store.indexText(text, for: id)
        }
        let analyzer = ScriptedAnalyzer()
        let pipeline = pipeline(store: store, reader: InMemoryLibraryReader(assets: assets), analyzer: analyzer, readsText: readsText)
        #expect(AnalysisPipeline.readsText(await pipeline.settings) == readsText)
        _ = try await pipeline.run()
        let letter = try await store.result(TextResult.self, kind: "text", asset: ids[0])
        #expect(letter?.text?.text == "")
        #expect(letter?.document?.subject == nil)
        #expect(letter?.document?.sensitivity == .medical)
        #expect(letter?.document?.type == .letter, "the facts stay")
        #expect(try await store.searchText("diabetes").isEmpty)
        let party = try await store.result(TextResult.self, kind: "text", asset: ids[1])
        #expect(party?.text?.text == ordinary)
        #expect(party?.document?.subject == "Garden party")
        #expect(party?.document?.sensitivity == .normal)
        #expect(try await store.searchText("Friday") == [ids[1]])
        #expect(try await store.value(Int.self, forKey: AnalysisPipeline.Key.textMaskVersion) == TextMinimizer.maskVersion)
        #expect(analyzer.state.withLock { $0.textCalls }.isEmpty)
    }

    /// Security review S-10: texts with a password, a recovery key, a PIN with its number or an
    /// account number were stored as read. Mask version 6 removes them and their subject once,
    /// without reading the photos again (also when no text is read any more); the next run
    /// right after changes nothing.
    @Test(arguments: [true, false])
    func secretsStoredByMaskVersionFiveAreRemoved(readsText: Bool) async throws {
        let (assets, ids) = screenshots(3)
        let store = try AlbumistStore(url: nil)
        _ = try await store.upsertAssets(assets)
        try await store.setValue(5, forKey: AnalysisPipeline.Key.textMaskVersion)
        let wifi = "Gäste-WLAN\nPasswort: Sonnenblume42\nBitte nicht weitergeben"
        let letter = "Sehr geehrte Frau Muster,\nBetreff: Ihre neue Karte\nIhre PIN lautet 4711.\nMit freundlichen Grüßen"
        let ordinary = "Sehr geehrte Frau Muster,\nBetreff: Gartenfest\nPinsel und Farbe bringen wir mit.\nMit freundlichen Grüßen"
        for (id, (text, subject)) in zip(ids, [(wifi, nil), (letter, "Ihre neue Karte"), (ordinary, "Gartenfest")]) {
            var result = TextResult(text: TextAnalysis(text: text, source: .original))
            if let subject {
                result.document = try JSONDecoder().decode(DocumentInfo.self, from: Data(#"""
                    {"type":"letter","typeReliability":1,"subject":"\#(subject)","keywords":[],"sensitivity":"normal"}
                    """#.utf8))
            }
            try await store.saveResult(result, kind: "text", asset: id, version: AnalysisPipeline.textVersion)
            try await store.indexText(text, for: id)
        }
        let analyzer = ScriptedAnalyzer()
        let pipeline = pipeline(store: store, reader: InMemoryLibraryReader(assets: assets), analyzer: analyzer, readsText: readsText)
        _ = try await pipeline.run()
        func check() async throws {
            #expect(try await store.result(TextResult.self, kind: "text", asset: ids[0])?.text?.text == "")
            let card = try await store.result(TextResult.self, kind: "text", asset: ids[1])
            #expect(card?.text?.text == "")
            #expect(card?.document?.subject == nil)
            #expect(card?.document?.type == .letter, "the facts stay")
            for word in ["Sonnenblume42", "4711", "Passwort", "Karte"] { #expect(try await store.searchText(word).isEmpty, "\(word)") }
            let party = try await store.result(TextResult.self, kind: "text", asset: ids[2])
            #expect(party?.text?.text == ordinary)
            #expect(party?.document?.subject == "Gartenfest")
            #expect(try await store.searchText("Pinsel") == [ids[2]])
            #expect(try await store.value(Int.self, forKey: AnalysisPipeline.Key.textMaskVersion) == TextMinimizer.maskVersion)
            #expect(analyzer.state.withLock { $0.textCalls }.isEmpty)
        }
        try await check()
        // The second run right after: nothing is masked again, nothing comes back, nothing is read.
        _ = try await pipeline.run()
        try await check()
    }

    /// A photo read after the update: a text naming a secret is never stored, the analysis
    /// still saw it in full (document facts), and an ordinary text is stored as read.
    @Test func secretsReadAfterTheUpdateAreNotStored() async throws {
        let (assets, ids) = screenshots(2)
        let store = try AlbumistStore(url: nil)
        let analyzer = ScriptedAnalyzer()
        analyzer.state.withLock {
            $0.original[ids[0]] = "Sehr geehrte Frau Muster,\nBetreff: Ihr Zugang\nRecovery Key: 7KQ2-PL9X-3MZD\nMit freundlichen Grüßen"
            $0.original[ids[1]] = "Tango-Kurs am Freitag, Tankstelle an der Ecke"
        }
        _ = try await pipeline(store: store, reader: InMemoryLibraryReader(assets: assets), analyzer: analyzer).run()
        let key = try await store.result(TextResult.self, kind: "text", asset: ids[0])
        #expect(key?.text?.text == "")
        #expect(key?.document?.type == .letter)
        #expect(key?.document?.subject == nil)
        #expect(try await store.searchText("7KQ2").isEmpty)
        #expect(try await store.result(TextResult.self, kind: "text", asset: ids[1])?.text?.text == "Tango-Kurs am Freitag, Tankstelle an der Ecke")
        #expect(try await store.searchText("Tango") == [ids[1]])
    }

    /// Second review of S-10 (Fable, round 1): a run ended between the two writes of a row left the
    /// result empty and the search index with the secret; the next run skipped the row as done.
    /// The index is checked on its own, also for a row without a stored text.
    @Test func aRunEndedBetweenTheTwoWritesStillRemovesTheIndexedText() async throws {
        let (assets, ids) = screenshots(2)
        let store = try AlbumistStore(url: nil)
        _ = try await store.upsertAssets(assets)
        try await store.setValue(5, forKey: AnalysisPipeline.Key.textMaskVersion)
        let wifi = "Gäste-WLAN\nPasswort: Sonnenblume42\nBitte nicht weitergeben"
        // The state after the cut: the result already emptied, the index row still there.
        try await store.saveResult(TextResult(text: TextAnalysis(text: "", source: .original)), kind: "text", asset: ids[0],
                                   version: AnalysisPipeline.textVersion)
        try await store.indexText(wifi, for: ids[0])
        // An index row whose result has no text at all.
        try await store.saveResult(TextResult(), kind: "text", asset: ids[1], version: AnalysisPipeline.textVersion)
        try await store.indexText("Ihre PIN lautet 4711, Grüße", for: ids[1])
        let analyzer = ScriptedAnalyzer()
        _ = try await pipeline(store: store, reader: InMemoryLibraryReader(assets: assets), analyzer: analyzer, readsText: false).run()
        #expect(try await store.searchText("Sonnenblume42").isEmpty)
        #expect(try await store.searchText("Grüße").isEmpty)
        #expect(try await store.recognizedText(for: ids[0]) == nil)
        #expect(try await store.recognizedText(for: ids[1]) == nil)
        #expect(try await store.value(Int.self, forKey: AnalysisPipeline.Key.textMaskVersion) == TextMinimizer.maskVersion)
    }

    /// Second review of S-10: a WhatsApp screenshot whose text goes for a secret stays a WhatsApp
    /// screenshot (the messenger suggestion keeps it), after the update and when read anew; only
    /// the app's words are kept, nothing of the chat.
    @Test(arguments: [true, false])
    func aMessengerScreenshotWithASecretStaysTheMessengers(readAnew: Bool) async throws {
        let (assets, ids) = screenshots(1)
        let store = try AlbumistStore(url: nil)
        _ = try await store.upsertAssets(assets)
        let chat = "Anna\nzuletzt online heute um 10:12\nNachrichten sind Ende-zu-Ende-verschlüsselt\nDas WLAN-Passwort ist Sonne42"
        let analyzer = ScriptedAnalyzer()
        if readAnew {
            analyzer.state.withLock { $0.original[ids[0]] = chat }
        } else {
            try await store.setValue(5, forKey: AnalysisPipeline.Key.textMaskVersion)
            try await store.saveResult(TextResult(text: TextAnalysis(text: chat, source: .original)), kind: "text", asset: ids[0],
                                       version: AnalysisPipeline.textVersion)
            try await store.indexText(chat, for: ids[0])
        }
        let pipeline = pipeline(store: store, reader: InMemoryLibraryReader(assets: assets), analyzer: analyzer)
        _ = try await pipeline.run()
        let result = try await store.result(TextResult.self, kind: "text", asset: ids[0])
        #expect(result?.text?.text == "")
        #expect(result?.messengerTerms?.contains("zuletzt online") == true)
        #expect(result?.messengerTerms?.contains { $0.contains("sonne") || $0.contains("anna") } == false)
        let facts = try await pipeline.currentFacts().first { $0.id == ids[0] }
        #expect(facts?.messenger?.app == .whatsApp)
        #expect(facts?.messenger?.evidence == .recognizedScreenshot)
        #expect(try await store.searchText("Sonne42").isEmpty)
    }

    /// Geocoder that runs a hook before it answers (the user changes a setting meanwhile).
    final class HookedGeocoder: ReverseGeocoding, @unchecked Sendable {
        let inner = FakeGeocoder()
        let onCall = Locked<(@Sendable () async -> Void)?>(nil)
        func reverseGeocode(_ coordinate: GeoCoordinate, in language: TitleLanguage) async throws -> PlaceComponents? {
            if let hook = onCall.withLock({ $0 }) { await hook() }
            return try await inner.reverseGeocode(coordinate, in: language)
        }
    }

    /// Switching off "look up places online" during the place stage: no further request
    /// leaves the device; the rest waits as offline-only places.
    @Test func geocodingStopsAfterConsentIsRevoked() async throws {
        var lib = LibraryBuilder()
        for (i, place) in [Fixture.Places.munichHome, Fixture.Places.rome, Fixture.Places.florence,
                           Fixture.Places.naples, Fixture.Places.gardaLake].enumerated() {
            _ = lib.daily(from: String(format: "2026-0%d-01", i + 1), to: String(format: "2026-0%d-05", i + 1), at: place, perDay: 2)
        }
        var settings = OrganizationSettings()
        settings.titleLanguage = .german
        settings.places.levels = [.country, .locality]
        let geocoder = HookedGeocoder()
        let p = AnalysisPipeline(
            store: try AlbumistStore(url: nil), reader: InMemoryLibraryReader(assets: lib.assets), analyzer: ScriptedAnalyzer(),
            geocoder: geocoder, map: Self.map, conditions: FakeConditions(), settings: settings,
            calendar: Fixture.calendar, time: ManualTime().source
        )
        var revoked = settings
        revoked.privacy.allowOnlineGeocoding = false
        let off = revoked
        geocoder.onCall.withLock { $0 = { await p.update(settings: off) } }
        _ = try await p.run()
        #expect(geocoder.inner.calls.count == 1)
    }

    // MARK: 5.6 stop within one photo

    @Test func contentStopsWithinOneAssetWhenThermalStateChanges() async throws {
        let (assets, _) = screenshots(30)
        var firstAnalyzed: Int?
        for limit in 1...20 where firstAnalyzed == nil {
            let analyzer = ScriptedAnalyzer()
            let reader = InMemoryLibraryReader(assets: assets)
            let store = try AlbumistStore(url: nil)
            let report = try await pipeline(store: store, reader: reader, analyzer: analyzer,
                                            conditions: FakeConditions(pauseAfterChecks: limit), batchSize: 25).run()
            #expect(report.pausedBecause == .thermal)
            #expect(analyzer.state.withLock { $0.contentCalls } == report.contentAnalyzed)
            if report.contentAnalyzed > 0 { firstAnalyzed = report.contentAnalyzed }
        }
        // One more allowed check lets exactly one more photo through, not a batch of 25.
        #expect(firstAnalyzed == 1)
    }

    // MARK: 4.2 albums changed during the run

    /// PhotoKit as seen by the run: the read that makes the final suggestions returns the
    /// albums from just before a plan was committed; the app then saves the new albums and
    /// calls `rematch()` while the run is still busy. Later reads see the new albums.
    actor PlanCommittedDuringRead: PhotoLibraryReading {
        let assets: [AssetSnapshot]
        let after: CollectionInventory
        let isFinalRead: @Sendable () -> Bool
        var plan: (@Sendable () async -> Void)?
        var applied = false
        init(assets: [AssetSnapshot], after: CollectionInventory, isFinalRead: @escaping @Sendable () -> Bool) {
            self.assets = assets
            self.after = after
            self.isFinalRead = isFinalRead
        }
        func set(plan: @escaping @Sendable () async -> Void) { self.plan = plan }
        func access() async -> LibraryAccess { .full }
        func fetchAssets(includeHidden: Bool, knownDetails: [AssetID: Date]) async throws -> [AssetSnapshot] { assets }
        func currentInventory() async throws -> CollectionInventory {
            if applied { return after }
            if let plan, isFinalRead() {
                applied = true
                self.plan = nil
                await plan()
            }
            return CollectionInventory() // read before the commit
        }
    }

    @Test func analysisFinishesWithFreshInventoryAfterEarlyPlanApplied() async throws {
        let s = try PipelineTests().setup()
        let assets = try await s.reader.fetchAssets(includeHidden: false, knownDetails: [:])
        let album = CollectionSnapshot(id: "rom", title: "Rom", assetIDs: Set(s.ids.rome))
        let analyzer = s.analyzer
        // The read for the final suggestions comes after the text stage.
        let reader = PlanCommittedDuringRead(assets: assets, after: CollectionInventory([album]),
                                             isFinalRead: { analyzer.counts.withLock { $0.text } > 0 })
        var settings = OrganizationSettings()
        settings.titleLanguage = .german
        let pipeline = AnalysisPipeline(
            store: s.store, reader: reader, analyzer: s.analyzer, geocoder: s.geocoder, map: Self.map,
            conditions: s.conditions, settings: settings, calendar: Fixture.calendar, time: ManualTime().source
        )
        let store = s.store
        await reader.set(plan: {
            try? await store.saveInventory(CollectionInventory([album]))
            _ = try? await pipeline.rematch()
        })
        _ = try await pipeline.run()
        #expect(await reader.applied)
        let snapshot = try #require(try await pipeline.latestProposals())
        let trip = try #require(snapshot.proposals.first { $0.title.hasPrefix("Rom,") })
        #expect(snapshot.matches[trip.id]?.best?.albumID == "rom")
        #expect(try await store.loadInventory()["rom"] != nil)
    }
}
