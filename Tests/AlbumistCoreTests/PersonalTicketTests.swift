import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// E30-177: a boarding pass or a ticket is never big on a tile or a cover once a name or a code can be read; a gate, a time, a price or a
/// licence plate alone is no reason.
@Suite("Tickets with a name or a code are no covers (E30-177)")
struct PersonalTicketTests {
    static let personal = [
        "BOARDING PASS\nMUSTER/ERIKA MRS\nGate A07", "Bordkarte\nName: Muster\nGate B2", "Boarding pass\nPassenger MUSTER ERIKA\nSeat 8B",
        "Eintrittskarte\nCode: AB12CD\n12,00 €", "Tarjeta de embarque\nLocalizador XKCDWE", "Carte d'embarquement\nM. ESSAI / PAUL\nPorte 4",
        "Biglietto\nPrenotazione X7K2LP", "Online-Ticket\nAuftragsnummer X9Y8Z7\nMünchen – Verona", "Ticket\n220 2345678901", "Eintrittskarte 4006381333931",
        "Biniş kartı\nYolcu adı ÖRNEK", "搭乗券\n氏名 見本", "Boarding pass\nX7K2LP\nLH2034",
        // Without the word for a ticket, only what else stands on one.
        "LUFTHANSA\nMUSTER/ERIKA MRS\nMUC JFK\nLH410 GATE H35\nBOARDING 15:10 SEAT 14A", "PNR: XKCDWE\nGATE B12\nSEAT 14A\nMUSTER ERIKA",
        "Zug ICE 599\nGleis 7\nSitzplatz 45\nName: Erika Muster\nAuftragsnummer ABC123", "Einlass 19:00\nReihe 5 Sitzplatz 12\nCode: AB12CD34",
        "GATE B12 SEAT 14A\nE-TICKET 220 1234567890",
        // A name without a label, in small letters or beside a slash.
        "BOARDING CARD\nMR MUSTER MAX\nGATE 4\nSEAT 2C", "Ticket\nErika Muster\nReihe 5", "Bordkarte\nMuster / Erika\nGate B12",
        "Online-Ticket\nErika Muster\nICE 599 Gleis 7\nQR", "BOARDING PASS\nMUSTER ERIKA\nGATE B12", "Billet\nAnne-Marie Exemple\nVoiture 4",
        "BOARDING PASS\nNAME\nMUSTER/ERIKA\nGATE B12", "BOARDING PASS\nMUS/ERI MR\nGATE B12", "Boarding Pass\nBooking reference\nXKCDWE",
        "TICKET NR 4711",
    ]
    static let anybody = [
        "BOARDING PASS\nGate A07\nBoarding 13:15\nSeat 8B", "Gate 12\nLH2034 MUC/FRA\n14:35 boarding\nseat 8B",
        "Eintrittskarte\nTageskarte Erwachsene\nSaal 3\n12,00 €",
        "Tickets here", "Ticketautomat\nGleis 4\nZug 08:17", "Biglietto di ingresso\nMostra\nRidotto 9 €", "搭乗券\n搭乗口 18\n出発 12:45",
        "Billet musée\nEntrée libre",
        "HOTEL SONNE", "M-AB 1234",
        // The board at the gate and the platform, with trains, flights and towns.
        "Gleis 7\nICE599 München Hbf\n08:17", "GATE B12\nLH410 MUC/JFK\nFINAL CALL", "Tickets\nMain Entrance\nAdult 12 €", "Golden Gate\nSan Francisco",
        "Fahrkarten\nGleis 4 Links\nZug 08:17", "Einlass 19:00\nParkett Rechts\nReihe 5",
    ]

    /// What the image analysis takes for a photo: only its text says what it shows.
    private static func rank(_ text: String, paper: Bool = false) -> PreviewRank {
        PreviewRank(AssetFacts(asset: AssetSnapshot(id: "x"), document: DocumentAnalyzer().analyze(text: text), recognizedText: TextMinimizer.storable(text),
                               looksLikeDocument: paper, contentKnown: true))
    }

    @Test(arguments: personal) func aNameOrACodeIsNoCover(_ text: String) {
        #expect(TextMinimizer.isPersonalTicket(text), "\(text)")
        #expect(Self.rank(text) >= .document, "\(text)")
        // They are not hidden, only never big; „Code: …“ hides every picture (`TextMinimizer.mayShowSecret`).
        #expect(Self.rank(text) == .document || text.contains("Code:"), "\(text)")
    }

    @Test(arguments: anybody) func aGateOrAPriceStays(_ text: String) {
        #expect(!TextMinimizer.isPersonalTicket(text), "\(text)")
        #expect(Self.rank(text) == .photo, "\(text)")
        // What the image analysis takes for a paper stays one.
        #expect(Self.rank(text, paper: true) >= .document, "\(text)")
    }

    /// The facts follow the text when it changes.
    @Test func theFactsFollowTheText() {
        var facts = AssetFacts(asset: AssetSnapshot(id: "x"), recognizedText: "HOTEL SONNE", contentKnown: true)
        #expect(!facts.isPersonalTicket)
        facts.recognizedText = Self.personal[0]
        #expect(facts.isPersonalTicket && PreviewRank(facts) == .document)
        facts.recognizedText = nil
        #expect(!facts.isPersonalTicket)
    }
}
