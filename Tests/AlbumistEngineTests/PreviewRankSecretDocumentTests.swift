import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore

/// Owner's decision of 9.12.2026 (E30-41, finding Z136, second review of the privacy fixes of
/// 9.12.): a document whose text names a secret (an invoice with "Kontonummer" and "BLZ", a
/// letter with a password) keeps only its classification and no text, so nothing says what else
/// it shows. It is never a preview, cover or tile, like an ID or a medical paper. Each case runs
/// through what the pipeline stores (`FactsAssembler`), as on the device.
@Suite("Preview ranks: documents whose text names a secret (E30-41)")
struct PreviewRankSecretDocumentTests {
    static let date = Date(timeIntervalSince1970: 1_750_000_000)
    static let invoice = "Rechnung Nr. 2024-117\nMusterfirma GmbH\nRechnungsdatum 12.03.2024\nGesamtbetrag 49,90 EUR"
    static let bankDetails = "\nBitte überweisen Sie den Betrag auf\nKontonummer 1234567890\nBLZ 100 100 10"

    /// One picture the image analysis took for a document (`screenshot`: a screenshot instead),
    /// read and stored as the pipeline does; `document: .some(x)` as an older version stored it.
    func facts(_ raw: String, screenshot: Bool = false, document: DocumentInfo?? = nil) -> AssetFacts {
        let asset = AssetSnapshot(id: "x", subtypes: screenshot ? .screenshot : [], creationDate: Self.date)
        var read = TextAnalysis(text: raw, source: .original)
        read.text = TextMinimizer.storable(raw)
        let result = TextResult(text: read, document: document ?? DocumentAnalyzer().analyze(text: raw))
        return FactsAssembler.assemble(assets: [asset], places: [:], contents: ["x": ContentAnalysis(isUtility: !screenshot)],
                                       texts: ["x": result], trips: [], frequentPlaces: [], groups: [],
                                       inventory: CollectionInventory([]))[0]
    }

    @Test func anInvoiceNamingBankDetailsIsNeverAPreview() {
        let secret = facts(Self.invoice + Self.bankDetails)
        // What the second review found: an ordinary invoice by its classification, its text withheld.
        #expect(secret.document?.type == .invoice && secret.document?.sensitivity == .normal)
        #expect(secret.recognizedText == "")
        #expect(PreviewRank(secret) == .sensitive)
        // The same invoice without the bank details shows as a document, as before.
        let plain = facts(Self.invoice)
        #expect(plain.recognizedText?.isEmpty == false)
        #expect(PreviewRank(plain) == .document)
    }

    @Test func otherSecretsHideTheirDocumentToo() {
        let letters = [
            "Sehr geehrter Herr Muster,\nIhr neues Passwort lautet: Sommer2024!\nMit freundlichen Grüßen",
            "Sehr geehrte Frau Muster,\nIhre PIN: 4711\nfür Ihre neue Karte folgt getrennt.\nMit freundlichen Grüßen",
            "Lohnsteuerbescheinigung 2024\nSteuer-ID 12 345 678 901\nArbeitgeber Musterfirma GmbH\nBrutto 41.000 EUR",
        ]
        for raw in letters {
            let read = facts(raw)
            #expect(TextMinimizer.namesSecret(raw), "\(raw)")
            #expect(read.recognizedText == "", "\(raw)")
            #expect(PreviewRank(read) == .sensitive, "\(raw)")
        }
        // A screenshot naming a secret has no document type and was hidden already; it stays so.
        let screenshot = facts("Einstellungen\nWLAN-Kennwort: geheim123\nNetzwerk Muster", screenshot: true)
        #expect(screenshot.recognizedText == "" && PreviewRank(screenshot) == .sensitive)
    }

    /// A row stored before mask version 7 still has the date, sender and amount read from the
    /// text; the one-time pass cuts them, and the rank does not wait for it: nothing is read again.
    @Test func aRowAnOlderVersionStoredIsHiddenAtOnce() throws {
        let raw = Self.invoice + Self.bankDetails
        var full = try #require(DocumentAnalyzer().analyze(text: raw))
        full.merchant = "Musterfirma GmbH"
        full.totalAmount = MoneyAmount(minorUnits: 4990, currency: "EUR")
        #expect(PreviewRank(facts(raw, document: .some(full))) == .sensitive)
    }

    /// Fewer tiles instead of the invoice; an album of such documents only shows "Vorschau
    /// ausgeblendet". Nothing leaves the suggestion: `+N` still counts every photo.
    @Test func aSuggestionShowsFewerTilesAndNeverTheInvoiceAsCover() {
        func snap(_ id: AssetID, _ hours: Int) -> AssetSnapshot {
            AssetSnapshot(id: id, creationDate: Self.date.addingTimeInterval(Double(hours) * 3600))
        }
        let assets = [snap("p1", 0), snap("p2", 5), snap("inv", 7)]
        let raw = Self.invoice + Self.bankDetails
        var read = TextAnalysis(text: raw, source: .original)
        read.text = TextMinimizer.storable(raw)
        let all = FactsAssembler.assemble(
            assets: assets, places: [:],
            contents: Dictionary(uniqueKeysWithValues: assets.map { ($0.id, ContentAnalysis(isUtility: $0.id == "inv")) }),
            texts: ["inv": TextResult(text: read, document: DocumentAnalyzer().analyze(text: raw))],
            trips: [], frequentPlaces: [], groups: [], inventory: CollectionInventory([]))
        let ranks = PreviewRank.ranks(of: all)
        let dates = Dictionary(uniqueKeysWithValues: assets.map { ($0.id, $0.creationDate!) })
        #expect(PreviewPicker.pick(Set(assets.map(\.id)), dates: dates, cover: nil, count: 8, ranks: ranks) == ["p1", "p2"])
        #expect(PreviewPicker.cover(["inv"], preferred: "inv", proposal: AlbumistID("s"), ranks: ranks) == nil)
    }
}
