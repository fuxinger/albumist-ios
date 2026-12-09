import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// docs/PRIVACY.md: for an ID, a medical document or a text naming a secret "kein Text wird
/// gespeichert, nur die Einordnung". Until mask version 7 the document facts of such a text kept
/// its date, sender, order and invoice number, amount and words (audit 9.12.2026, PRIV-01: a
/// doctor's invoice kept "RE-2026-0117", 89,40 EUR and its date). Now only the classification
/// stays: the type, how sure it is and how sensitive, which the document suggestions and the
/// previews use as before. All texts are made up.
@Suite("Sensitive documents keep only their classification")
struct SensitiveDocumentFactsTests {
    let analyzer = DocumentAnalyzer()

    static let doctorsInvoice = """
        Praxis Dr. Muster
        Rechnung
        Rechnungsnummer: RE-2026-0117
        Datum: 03.11.2026
        Diagnose: J06.9
        Rechnungsbetrag 89,40 EUR
        Zahlbar bis 17.11.2026
        """
    static let labInvoice = """
        Labor Beispiel
        Rechnung
        Rechnungsnummer: L-4471
        Blutbild, Leukozyten
        Gesamtbetrag 23,10 EUR
        """
    static let englishMedicalBill = """
        City Clinic
        Invoice
        Invoice number: INV-2026-77
        Medical report enclosed
        Amount due 120.00 USD
        """
    static let medicineOrder = """
        Amazon
        Ihre Bestellung
        Bestellnummer: 302-1234567-7654321
        Medikament: Beispielsaft 100 ml
        Gesamtbetrag 9,99 EUR
        """
    static let idCopyOrder = """
        Bestellbestätigung
        Bestellnummer: 88123456
        Kopie Personalausweis
        Geburtsdatum 01.01.1980
        """
    static let invoiceNamingAnAccount = """
        Rechnung
        Rechnungsnummer: 4711-2026
        Kontonummer 1234567890 BLZ 10000000
        Gesamtbetrag 99,00 EUR
        Zahlbar bis 01.05.2026
        """
    static let sensitive = [doctorsInvoice, labInvoice, englishMedicalBill, medicineOrder, idCopyOrder, invoiceNamingAnAccount]

    static let ordinaryInvoice = """
        Amazon EU S.à r.l.
        Rechnung
        Rechnungsnummer: DE4ABC12345
        Bestellnummer: 302-1234567-7654321
        Rechnungsdatum 14.03.2024
        Gesamtbetrag 49,98 €
        """
    static let invoiceWithIBAN = """
        Malerbetrieb Beispiel
        Rechnung
        Rechnungsnummer: 2026-118
        Bitte überweisen auf IBAN DE89 3704 0044 0532 0130 00
        Gesamtbetrag 450,00 EUR
        """

    /// Every sensitive text keeps its type and sensitivity, but nothing read from it.
    @Test(arguments: sensitive)
    func nothingReadFromItIsKept(_ text: String) throws {
        #expect(TextMinimizer.withholdsText(text), "the text itself is not stored")
        let info = try #require(analyzer.analyze(text: text))
        #expect(info.type != .other)
        #expect(info == info.classificationOnly)
        #expect(info.documentDate == nil)
        #expect(info.merchant == nil)
        #expect(info.orderNumber == nil)
        #expect(info.invoiceNumber == nil)
        #expect(info.totalAmount == nil)
        #expect(info.subject == nil)
        #expect(info.keywords.isEmpty)
    }

    /// The classification the document suggestions use is the same as before the fix: the type,
    /// how sure it is and how sensitive (what goes into which album does not change).
    @Test func theClassificationStaysAsItWas() throws {
        let doctor = try #require(analyzer.analyze(text: Self.doctorsInvoice))
        #expect(doctor.type == .invoice)
        #expect(doctor.typeReliability == .likely)
        #expect(doctor.sensitivity == .medical)
        let order = try #require(analyzer.analyze(text: Self.medicineOrder))
        #expect(order.type == .order)
        #expect(order.sensitivity == .medical)
        let id = try #require(analyzer.analyze(text: Self.idCopyOrder))
        #expect(id.sensitivity == .identity)
        let account = try #require(analyzer.analyze(text: Self.invoiceNamingAnAccount))
        #expect(account.type == .invoice)
        #expect(account.sensitivity == .normal)
    }

    /// Ordinary and financial documents keep their facts: their text is stored as well (IBANs masked).
    @Test func otherDocumentsKeepTheirFacts() throws {
        let amazon = try #require(analyzer.analyze(text: Self.ordinaryInvoice))
        #expect(amazon.merchant == "Amazon")
        #expect(amazon.invoiceNumber == "DE4ABC12345")
        #expect(amazon.orderNumber == "302-1234567-7654321")
        #expect(amazon.totalAmount == MoneyAmount(minorUnits: 4998, currency: "EUR"))
        #expect(amazon.documentDate != nil)
        #expect(!amazon.keywords.isEmpty)
        let painter = try #require(analyzer.analyze(text: Self.invoiceWithIBAN))
        #expect(painter.sensitivity == .financial)
        #expect(!TextMinimizer.withholdsText(Self.invoiceWithIBAN))
        #expect(painter.invoiceNumber == "2026-118")
        #expect(painter.totalAmount == MoneyAmount(minorUnits: 45_000, currency: "EUR"))
    }

    @Test func classificationOnlyKeepsTypeReliabilityAndSensitivity() throws {
        let full = try #require(analyzer.analyze(text: Self.ordinaryInvoice))
        let cut = full.classificationOnly
        #expect(cut.type == full.type)
        #expect(cut.typeReliability == full.typeReliability)
        #expect(cut.sensitivity == full.sensitivity)
        #expect(cut.documentDate == nil && cut.merchant == nil && cut.orderNumber == nil && cut.invoiceNumber == nil)
        #expect(cut.totalAmount == nil && cut.subject == nil && cut.keywords.isEmpty)
    }

    /// The search finds a sensitive document as a document of its type, no longer by its sender or
    /// by "mit Rechnungsnummer"/"mit Bestellnummer"; an ordinary one as before.
    @Test func theSearchKnowsOnlyTheClassification() {
        var lib = LibraryBuilder()
        let medicine = lib.photo(at: Fixture.date("2026-06-01 09:00"), nil, subtypes: .screenshot)
        let doctor = lib.photo(at: Fixture.date("2026-06-02 09:00"), nil, subtypes: .screenshot)
        let amazon = lib.photo(at: Fixture.date("2026-06-03 09:00"), nil, subtypes: .screenshot)
        var facts = FixtureGeocoder.facts(for: lib.assets)
        for (index, text) in [(0, Self.medicineOrder), (1, Self.doctorsInvoice), (2, Self.ordinaryInvoice)] {
            facts[index].document = analyzer.analyze(text: text)
            facts[index].recognizedText = TextMinimizer.storable(text)
        }
        #expect([medicine, doctor, amazon] == facts.map(\.id))
        let index = SearchIndex(facts: facts, calendar: Fixture.calendar)
        let now = Fixture.date("2026-11-15 12:00")
        #expect(Set(index.search("Rechnungen", now: now).ids) == [doctor, amazon])
        #expect(index.search("Rechnungen mit Rechnungsnummer", now: now).ids == [amazon])
        #expect(index.search("Amazon", now: now).ids == [amazon])
        #expect(index.search("mit Bestellnummer", now: now).ids == [amazon])
    }
}
