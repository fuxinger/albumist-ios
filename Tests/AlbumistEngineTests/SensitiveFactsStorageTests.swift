import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistWorldMap
import AlbumistTestSupport

/// What the database keeps of a sensitive document (audit 9.12.2026, PRIV-01; docs/PRIVACY.md
/// "kein Text …, nur die Einordnung"): a doctor's invoice or a text naming a secret keeps only its
/// classification, when it is read now and, once after the update (mask version 7), when an older
/// version stored its date, sender, numbers and amount. Ordinary and financial documents keep
/// their facts. All texts are made up.
@Suite("Sensitive document facts in the database")
struct SensitiveFactsStorageTests {
    typealias Scripted = IncrementalAnalysisTests.ScriptedAnalyzer

    static let doctorsInvoice = """
        Praxis Beispiel
        Rechnung
        Rechnungsnummer: R-2026-0815
        Datum: 14.03.2026
        Diagnose: Beispielbefund
        Gesamtbetrag 123,45 EUR
        Zahlbar bis 14.04.2026
        """
    static let invoiceNamingAnAccount = """
        Rechnung
        Rechnungsnummer: 4711-2026
        Kontonummer 1234567890 BLZ 10000000
        Gesamtbetrag 99,00 EUR
        Zahlbar bis 01.05.2026
        """
    static let ordinaryInvoice = """
        Amazon EU S.à r.l.
        Rechnung
        Rechnungsnummer: DE4ABC12345
        Gesamtbetrag 49,98 €
        """

    /// The reproduction of the audit turned around: read now, the doctor's invoice and the invoice
    /// naming an account keep no text and no facts, only type and sensitivity; the ordinary one
    /// keeps both. The facts the app works with (search, suggestions) say the same.
    @Test func documentsReadNowKeepOnlyTheirClassification() async throws {
        let (assets, ids) = IncrementalAnalysisTests().screenshots(3)
        let analyzer = Scripted()
        analyzer.state.withLock {
            $0.original = [ids[0]: Self.doctorsInvoice, ids[1]: Self.invoiceNamingAnAccount, ids[2]: Self.ordinaryInvoice]
        }
        let store = try AlbumistStore(url: nil)
        let pipeline = IncrementalAnalysisTests().pipeline(store: store, reader: InMemoryLibraryReader(assets: assets), analyzer: analyzer)
        _ = try await pipeline.run()

        let doctor = try #require(try await store.result(TextResult.self, kind: "text", asset: ids[0]))
        #expect(doctor.text?.text == "")
        #expect(doctor.document?.type == .invoice)
        #expect(doctor.document?.sensitivity == .medical)
        #expect(doctor.document == doctor.document?.classificationOnly)
        #expect(doctor.document?.invoiceNumber == nil && doctor.document?.totalAmount == nil && doctor.document?.documentDate == nil)
        let account = try #require(try await store.result(TextResult.self, kind: "text", asset: ids[1]))
        #expect(account.text?.text == "")
        #expect(account.document?.type == .invoice)
        #expect(account.document == account.document?.classificationOnly)
        let amazon = try #require(try await store.result(TextResult.self, kind: "text", asset: ids[2]))
        #expect(amazon.document?.invoiceNumber == "DE4ABC12345")
        #expect(amazon.document?.merchant == "Amazon")
        #expect(amazon.document?.totalAmount?.minorUnits == 4998)

        let facts = try await pipeline.currentFacts()
        let byID = Dictionary(uniqueKeysWithValues: facts.map { ($0.id, $0) })
        #expect(byID[ids[0]]?.document?.invoiceNumber == nil)
        #expect(byID[ids[1]]?.document?.totalAmount == nil)
        #expect(byID[ids[2]]?.document?.merchant == "Amazon")
        for word in ["R-2026-0815", "Beispielbefund", "4711-2026", "1234567890"] {
            #expect(try await store.searchText(word).isEmpty, "\(word)")
        }
    }

    /// Facts as version 6 stored them, decoded like the database does.
    static func facts(_ json: String) throws -> DocumentInfo {
        try JSONDecoder().decode(DocumentInfo.self, from: Data(json.utf8))
    }

    static let painter = "Malerbetrieb Beispiel\nRechnung\nRechnungsnummer: 2026-118\nIBAN ••••\nGesamtbetrag 450,00 EUR"
    /// A doctor's invoice and an invoice naming an account without text but with their facts, an
    /// ordinary invoice and one with a (masked) IBAN with text and facts, as version 6 stored them.
    static let versionSixRows: [(text: String, json: String)] = [
        ("", #"""
            {"type":"invoice","typeReliability":2,"documentDate":795139200,"merchant":"Praxis Beispiel","invoiceNumber":"R-2026-0815",
             "totalAmount":{"minorUnits":12345,"currency":"EUR"},"keywords":["rechnung","rechnungsnummer"],"sensitivity":"medical"}
            """#),
        ("", #"""
            {"type":"invoice","typeReliability":2,"invoiceNumber":"4711-2026","totalAmount":{"minorUnits":9900,"currency":"EUR"},
             "keywords":["rechnung","zahlbar bis"],"sensitivity":"normal"}
            """#),
        (Self.ordinaryInvoice, #"""
            {"type":"invoice","typeReliability":2,"merchant":"Amazon","invoiceNumber":"DE4ABC12345",
             "totalAmount":{"minorUnits":4998,"currency":"EUR"},"keywords":["rechnung"],"sensitivity":"normal"}
            """#),
        (Self.painter, #"""
            {"type":"invoice","typeReliability":2,"invoiceNumber":"2026-118","totalAmount":{"minorUnits":45000,"currency":"EUR"},
             "keywords":["rechnung"],"sensitivity":"financial"}
            """#),
    ]

    /// Mask version 7 cuts the facts that version 6 stored for a doctor's invoice and for an
    /// invoice naming an account down to the classification, once, without reading the photos
    /// again; also when no text is read any more. Ordinary and financial documents keep theirs.
    /// The next run right after changes nothing.
    @Test(arguments: [true, false])
    func factsStoredByMaskVersionSixAreCutToTheClassification(readsText: Bool) async throws {
        let (assets, ids) = IncrementalAnalysisTests().screenshots(4)
        let store = try AlbumistStore(url: nil)
        _ = try await store.upsertAssets(assets)
        try await store.setValue(6, forKey: AnalysisPipeline.Key.textMaskVersion)
        let rows = Self.versionSixRows
        var stored: [DocumentInfo] = []
        for (id, row) in zip(ids, rows) {
            let document = try Self.facts(row.json)
            stored.append(document)
            try await store.saveResult(TextResult(text: TextAnalysis(text: row.text, source: .original), document: document),
                                       kind: "text", asset: id, version: AnalysisPipeline.textVersion)
            if !row.text.isEmpty { try await store.indexText(row.text, for: id) }
        }
        let analyzer = Scripted()
        let pipeline = IncrementalAnalysisTests().pipeline(store: store, reader: InMemoryLibraryReader(assets: assets),
                                                           analyzer: analyzer, readsText: readsText)
        func check() async throws {
            for (index, id) in ids.enumerated() {
                let result = try #require(try await store.result(TextResult.self, kind: "text", asset: id))
                let expected = index < 2 ? stored[index].classificationOnly : stored[index]
                #expect(result.document == expected, "row \(index)")
                #expect(result.text?.text == rows[index].text, "row \(index)")
            }
            #expect(stored[0].classificationOnly.sensitivity == .medical)
            #expect(stored[1].classificationOnly.type == .invoice)
            #expect(try await store.searchText("Amazon") == [ids[2]])
            #expect(try await store.value(Int.self, forKey: AnalysisPipeline.Key.textMaskVersion) == TextMinimizer.maskVersion)
            #expect(analyzer.state.withLock { $0.textCalls }.isEmpty)
        }
        _ = try await pipeline.run()
        try await check()
        // The second run right after: nothing is cut again, nothing comes back, nothing is read.
        _ = try await pipeline.run()
        try await check()
    }

    /// Texts stored since `TextMinimizer.textMasksVersion` are masked as now: the one-time pass of
    /// a newer version reads only the rows with document facts and leaves the other texts and the
    /// search index alone, which keeps it short on a big library (second review: 17.5 s for 20,000
    /// stored texts in a debug build while every text was read). An older database has every text
    /// masked; since version 8 changed the texts too (Z596), that is each one before it. The probe
    /// is a text with an IBAN in print that version 6 would have masked: whether it changes shows
    /// which rows the pass read.
    @Test(arguments: [5, 6, 7])
    func onlyRowsWithFactsAreReadAgainSinceTheTextsWereMasked(storedVersion: Int) async throws {
        let (assets, ids) = IncrementalAnalysisTests().screenshots(2)
        let store = try AlbumistStore(url: nil)
        _ = try await store.upsertAssets(assets)
        try await store.setValue(storedVersion, forKey: AnalysisPipeline.Key.textMaskVersion)
        let doctor = try Self.facts(Self.versionSixRows[0].json)
        let probe = "Überweisung an DE89 3704 0044 0532 0130 00"
        try await store.saveResult(TextResult(text: TextAnalysis(text: "", source: .original), document: doctor),
                                   kind: "text", asset: ids[0], version: AnalysisPipeline.textVersion)
        try await store.saveResult(TextResult(text: TextAnalysis(text: probe, source: .original)),
                                   kind: "text", asset: ids[1], version: AnalysisPipeline.textVersion)
        try await store.indexText(probe, for: ids[1])
        let pipeline = IncrementalAnalysisTests().pipeline(store: store, reader: InMemoryLibraryReader(assets: assets),
                                                           analyzer: Scripted(), readsText: false)
        _ = try await pipeline.run()
        let cut = try #require(try await store.result(TextResult.self, kind: "text", asset: ids[0]))
        #expect(cut.document == doctor.classificationOnly)
        let masked = TextMinimizer.masked(probe)
        #expect(masked != probe)
        let readAgain = storedVersion < TextMinimizer.textMasksVersion
        let other = try #require(try await store.result(TextResult.self, kind: "text", asset: ids[1]))
        #expect(other.text?.text == (readAgain ? masked : probe))
        #expect(try await store.searchText("DE89").isEmpty == readAgain)
        #expect(try await store.value(Int.self, forKey: AnalysisPipeline.Key.textMaskVersion) == TextMinimizer.maskVersion)
    }

    /// The rule of mask version 7 on its own (`AnalysisPipeline.remasked`).
    @Test func remaskedKeepsOnlyTheClassificationOfAWithheldText() throws {
        let full = try Self.facts(#"""
            {"type":"letter","typeReliability":1,"merchant":"Beispiel","subject":"Ihr Konto DE89 3704 0044 0532 0130 00",
             "keywords":["sehr geehrte"],"sensitivity":"normal"}
            """#)
        // The text was withheld (a secret): only the classification.
        #expect(AnalysisPipeline.remasked(full, level: .normal, textWithheld: true) == full.classificationOnly)
        // Newer words make it medical: only the classification, now as medical.
        let medical = AnalysisPipeline.remasked(full, level: .medical, textWithheld: false)
        #expect(medical.sensitivity == .medical)
        #expect(medical == medical.classificationOnly)
        // An ordinary letter keeps its facts, the subject masked.
        let kept = AnalysisPipeline.remasked(full, level: .normal, textWithheld: false)
        #expect(kept.merchant == "Beispiel")
        #expect(kept.subject == "Ihr Konto IBAN ••••")
        #expect(kept.keywords == ["sehr geehrte"])
    }
}
