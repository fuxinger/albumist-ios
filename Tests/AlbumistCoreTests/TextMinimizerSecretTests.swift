import Testing
@testable import AlbumistCore

/// Security review S-10 (29.11.2026): texts with passwords, recovery keys, seed phrases, PIN, TAN
/// or PUK, tax and social security numbers, ID and account numbers were stored as read (only the
/// database is encrypted). Nothing of such a text is stored now; ordinary words stay searchable.
@Suite("Secrets in recognized text are not stored")
struct TextMinimizerSecretTests {
    /// One case for every word, in German and in English.
    static let secrets: [String] = [
        // Passwords.
        "WLAN-Passwort: Sonnenblume42", "Ihr Kennwort lautet Hunde123", "Einmalpasswort 8F3K2", "Wi-Fi password: sunflower42",
        "Passcode 9921", "Passphrase: correct horse battery staple",
        // Recovery keys, backup codes, seed phrases, private keys.
        "Wiederherstellungsschlüssel ABCD-EFGH-1234", "BitLocker-Wiederherstellungsschlüssel 123456-654321",
        "Wiederherstellungs-Code: X7Y8Z9", "Recovery Key: 7KQ2-PL9X-3MZD", "Recovery code 4821-9932",
        "Backup-Codes für Ihr Konto", "Backup codes: 1234 5678", "Seed Phrase: abandon ability able", "Write down your seed words",
        "Secret Recovery Phrase", "Geheime Phrase notieren", "Private Key: 5HueCGU8rMjxEXxiPuD5BDku",
        "Privater Schlüssel 0x4c0883a6", "Mnemonic phrase: legal winner thank year",
        // A PIN, TAN or PUK with its number.
        "PIN: 4711", "Ihre PIN lautet 1234", "Your PIN is 2580", "TAN 123456", "mTAN: 834512", "pushTAN 99812",
        "PUK 12345678", "PIN-Code 0000", "Geheimzahl für Ihre Karte",
        // Tax and social security numbers.
        "Steuer-ID 12 345 678 901", "SteuerID: 12345678901", "Steuer-IdNr. 12345678901", "Steueridentifikationsnummer 12345678901",
        "Tax ID 123-45-6789", "Tax identification number 12345678901",
        "Sozialversicherungsnummer 12 150780 M 123", "Rentenversicherungsnummer 12150780M123", "SV-Nummer 12150780M123",
        "Social Security Number 123-45-6789", "SSN: 123-45-6789", "National Insurance Number QQ 12 34 56 C",
        // ID numbers.
        "Ausweisnummer L01X00T47", "Ausweis-Nr. L01X00T47", "Passnummer C01X00T47", "Passport number 123456789",
        "ID card number L01X00T47",
        // Account numbers and bank codes.
        "Kontonummer 1234567890", "Konto-Nr. 1234567890", "Kto.-Nr. 1234567", "Bankleitzahl 370 400 44", "BLZ 37040044",
        "Account number 12345678", "Sort code 12-34-56", "Routing number 021000021",
        // Forms the second review (Fable, round 1) found missing.
        "Meine Passwörter\nAmazon: Sommer2025", "Kennwörter Liste", "Paßwort: abc", "TAN: 123 456", "Ihre TAN lautet 123 456",
        "PIN Code 1234", "PIN code: 1234", "Your PIN code is 1234", "Ihre PIN ist die 1234", "PIN\n\n4711", "sms-tan 123456",
        "Recovery-Key 7KQ2", "Recovery-Code: 1234", "Private-Key 5Hue", "Secret-Key A3-XXXX", "Reisepassnummer C01X00T47",
        "Bankkontonummer 1234567", "Konto Nr. 1234567", "Kto. Nr. 1234567", "SV Nummer 12150780M123",
        "IBAN DE89 3704 0044 0532 0130 00 PIN 1234", "Steuer-Identifikationsnummer 12345678901", "Steuerliche Identifikationsnummer 123",
    ]

    @Test(arguments: secrets)
    func textNamingASecretIsNotStored(_ text: String) {
        #expect(TextMinimizer.namesSecret(text), "\(text)")
        #expect(TextMinimizer.withholdsText(text))
        #expect(TextMinimizer.storable(text) == "")
        // Also inside a longer text, over lines and in upper case.
        let longer = "Notizen\nEinkaufen: Milch, Brot\n" + text.uppercased() + "\nBis morgen"
        #expect(TextMinimizer.storable(longer) == "", "\(longer)")
    }

    /// Labels and values often stand on different lines (OCR reads tables column by column),
    /// and OCR breaks long words at the end of a line.
    @Test func secretsOverLinesAndBrokenWordsCount() {
        for text in ["Kontonummer   BLZ\n1234567890   37040044", "Recovery\nKey\n7KQ2-PL9X", "PIN\n4711",
                     "Wiederherstellungs-\nschlüssel ABCD", "Sozialversicherungs-\nnummer 12150780M123", "Pass-\nwort: geheim"] {
            #expect(TextMinimizer.storable(text) == "", "\(text)")
        }
    }

    /// A seed phrase shown without its name: the words numbered 1 to 12.
    @Test func numberedSeedPhraseIsNotStored() {
        let words = ["abandon", "ability", "able", "about", "above", "absent", "absorb", "abstract", "absurd", "abuse", "access", "accident"]
        let numbered = words.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
        #expect(TextMinimizer.storable(numbered) == "")
        let grid = words.enumerated().map { "\($0.offset + 1) \($0.element)" }.joined(separator: "   ")
        #expect(TextMinimizer.storable(grid) == "")
        // Eleven words are no seed phrase; days with their weekday repeat after seven.
        let eleven = words.prefix(11).enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
        #expect(TextMinimizer.storable(eleven) == eleven)
        let days = ["mon", "tue", "wed", "thu", "fri", "sat", "sun", "mon", "tue", "wed", "thu", "fri"]
        let calendar = days.enumerated().map { "\($0.offset + 1) \($0.element)" }.joined(separator: " ")
        #expect(TextMinimizer.storable(calendar) == calendar)
    }

    /// Ordinary words that hold or look like one of the words stay stored as they are.
    static let ordinary: [String] = [
        "Pinsel und Farbe für die Küche", "Tango-Kurs am Freitag", "Tanken 49,90 EUR", "Spinat 1,29", "Tankstelle Aral 2024",
        "Pinterest Ideen Garten", "Bitte PIN eingeben", "Zahlung mit girocard PIN-Eingabe", "PIN-Pad defekt",
        "Rechnung Nr. 2024-0815 Umsatzsteuer-Identifikationsnummer DE123456789", "USt-IdNr. DE123456789",
        "Steuernummer 123/456/78901", "Kundenkontonummer 4711 0815", "Passbild-Automat", "Pass the salt",
        "Boarding Pass Gate B12", "Passau Hauptbahnhof", "Passage 3", "Kontoauszug anfordern", "Konto eröffnen",
        "Bastian Schweinsteiger", "The account was created", "Seed bank opening hours", "Tax free shopping",
        "Recovery run 10 km", "Private beach", "Ausweis vorzeigen", "Code: SUMMER2024", "Tanzschule 1234",
        "Einkaufsliste\n1. Milch\n2. Brot\n3. Eier",
        // False alarms the second review (Fable, round 1) found.
        "Gläubiger-Identifikationsnummer der Stadtwerke", "USt-Identifikationsnummer DE123456789",
        "Umsatzsteuer–Identifikationsnummer DE123", "Fahrzeug-Identifikationsnummer WVWZZZ1JZXW000001",
        "Wirtschafts-Identifikationsnummer DE123", "ID card not needed",
        "Customer account number 4711", "Kunden-Kontonummer 12", "Vertragskontonummer 2000123", "Pin 80331 München", "PIN 2024 Sale",
        "A mnemonic for the planets", "Kartenzahlung PIN verifiziert 1234", "Girocard TA-Nr 123456 PIN OK", "TAN-Verfahren ändern",
        "1. Milch 2. Brot 3. Eier 4. Butter 5. Mehl 6. Zucker 7. Salz 8. Reis 9. Nudeln 10. Tee 11. Kaffee 12. Wurst",
        "1 Jan 2 Feb 3 Mar 4 Apr 5 May 6 Jun 7 Jul 8 Aug 9 Sep 10 Oct 11 Nov 12 Dec",
        "Top 12\n1. Bayern\n2. Leipzig\n3. Bremen\n4. Mainz\n5. Köln\n6. Bochum\n7. Union\n8. Hertha\n9. Schalke\n10. Hamburg\n11. Kiel\n12. Rostock",
    ]

    @Test(arguments: ordinary)
    func ordinaryTextIsStored(_ text: String) {
        #expect(!TextMinimizer.namesSecret(text), "\(text)")
        #expect(TextMinimizer.storable(text) == text)
    }

    /// "Passport" alone makes a text an ID paper (not stored, as before), but "passport not" names
    /// no passport number.
    @Test func passportNotIsNoPassportNumber() {
        #expect(!TextMinimizer.namesSecret("Passport not required for EU citizens"))
        #expect(TextMinimizer.namesSecret("Passport no. C01X00T47"))
    }

    /// The document facts are still worked out from the full text: a statement with its account
    /// number is still financial, a letter with a password still a letter, but neither text nor
    /// subject is kept.
    @Test func documentFactsStayWithoutTheText() throws {
        let statement = "Kontoauszug Nr. 3/2025\nKontonummer 1234567890 BLZ 37040044\nBetreff: Gehalt März\nSaldo 1.234,00 EUR"
        let info = try #require(DocumentAnalyzer().analyze(text: statement))
        #expect(info.sensitivity == .financial)
        #expect(info.subject == nil)
        #expect(TextMinimizer.storable(statement) == "")
        let letter = "Sehr geehrte Frau Muster,\nBetreff: Ihr neuer Zugang\nIhr Passwort lautet Sommer2025\nMit freundlichen Grüßen"
        let facts = try #require(DocumentAnalyzer().analyze(text: letter))
        #expect(facts.type == .letter)
        #expect(facts.subject == nil)
        // A letter without a secret keeps its subject.
        let ordinary = "Sehr geehrte Frau Muster,\nBetreff: Gartenfest\nWir freuen uns.\nMit freundlichen Grüßen"
        #expect(DocumentAnalyzer().analyze(text: ordinary)?.subject == "Gartenfest")
    }

    /// Lab values: the words of a lab sheet and blood values that stand on nothing else make
    /// the text medical. Nutrition labels and shop signs stay.
    @Test func labValuesAreMedical() {
        for text in ["Laborwerte vom 03.05.", "Blutbild: Leukozyten 6,2 /nl", "Laborergebnis: hematocrit 42 %", "HbA1c 6,1 %",
                     "Kreatinin 0,9 mg/dl", "Creatinine 0.9 mg/dl", "Erythrozyten 4,8 /pl", "Blood count normal", "Blutwerte besprechen"] {
            #expect(TextMinimizer.sensitivity(of: text) == .medical, "\(text)")
            #expect(TextMinimizer.storable(text) == "", "\(text)")
        }
        for text in ["Nährwerte je 100 g: Cholesterin 0 mg, Eisen 2 mg", "Labor für Fotografie", "Blutorangen 2,99", "Werte-Workshop",
                     "Blutbildung im Knochenmark", "Lab results of the hackathon", "TSH 2,1 mU/l", "Kreatin 500 g"] {
            #expect(TextMinimizer.sensitivity(of: text) == .normal, "\(text)")
            #expect(TextMinimizer.storable(text) == text, "\(text)")
        }
    }
}
