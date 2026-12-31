import Foundation
import Testing
@testable import AlbumistCore

/// Texts on papers that ended the app while it read them, each time anew at the next run (Z811). Before the fix these tests end their program.
@Suite("No text on a picture ends the app")
struct DocumentAnalyzerRandomTextTests {
    let analyzer = DocumentAnalyzer()

    /// A lowercased „İ“ is longer than it was: the place of the label lay behind the end of the line.
    @Test(arguments: [("İİİİ Invoice number", nil), ("İSTANBUL İİ Invoice number: RE-4711", "RE-4711"), ("İ Rechnungsnummer\nAB-2025-01", "AB-2025-01"),
                      ("RECHNUNGSNUMMER 12345", "12345"), ("Invoice No. 99-1234", "99-1234")] as [(String, String?)])
    func aLetterThatGrowsInLowerCaseEndsNothing(text: String, number: String?) {
        #expect(DocumentAnalyzer.labeledNumber(in: text, labels: ["rechnungsnummer", "invoice number", "invoice no"]) == number)
    }

    /// Eighteen digits before the comma are no amount; the largest that fits is read.
    @Test func aRowOfDigitsIsNoAmount() {
        #expect(DocumentAnalyzer.parseMinorUnits("999999999999999999,99") == nil)
        #expect(DocumentAnalyzer.parseMinorUnits("99999999999999999999999,99") == nil)
        #expect(DocumentAnalyzer.parseMinorUnits("92233720368547758,07") == Int.max)
        #expect(DocumentAnalyzer.parseMinorUnits("92233720368547758,08") == nil)
        #expect(DocumentAnalyzer.totalAmount(in: "Summe 999999999999999999,99 EUR\nBetrag 12,50 EUR")?.minorUnits == 1_250)
    }

    /// Any row of what papers hold, with letters that change their length in lower case, digits in rows and words that lead somewhere.
    @Test(arguments: 1...40 as ClosedRange<UInt64>) func anyTextIsRead(seed: UInt64) {
        var random = ClusteringEquivalenceTests.LCG(state: seed)
        let pieces = ["İ", "ẞ", "ﬁ", "İİİ", "e\u{301}", "👨‍👩‍👧", "\u{00AD}", "\u{200D}", "\n", " ", ":", ".", ",", "-", "€", "EUR ", "$", "9", "0",
                      "99999999999999999", "123456789012345678901", ",99", ".99", "Rechnungsnummer", "Invoice number",
                      "BESTELLNUMMER", "Order #", "Summe", "Total", "Betreff:",
                      "Datum 31.02.2025", "2025-13-40", "3. März 2024", "99.99.9999", "IBAN DE89 3704 0044 0532 0130 00", "4111 1111 1111 1111",
                      "Buchungscode", "Boarding pass", "LH 1234", "MUC → FCO", "PIN 4711", "Lieferschein", "Vertrag", "Kontoauszug"]
        for _ in 1...150 {
            let text = (0..<Int.random(in: 1...30, using: &random)).map { _ in pieces.randomElement(using: &random)! }.joined()
            _ = analyzer.analyze(text: text)
            _ = ScreenshotClassifier().classify(text: text)
            _ = TextMinimizer.namesSecret(text)
            _ = TextMinimizer.masked(text)
            _ = TextMinimizer.looksSensitive(text)
        }
    }
}
