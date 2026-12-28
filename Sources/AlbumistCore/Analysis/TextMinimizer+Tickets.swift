import Foundation

/// Boarding passes and tickets that say whose they are (E30-177, Fuchs 28.12.2026): never big on a tile or a cover once a name or a code can be
/// read. A gate, a time or a price alone is no reason: they stand on the boards of every airport and beside every till.
extension TextMinimizer {
    /// What a ticket is called, in the languages of travel. Alone it hides nothing.
    private static let ticketWords = SensitiveWords([
        "ticket", "tickets", "boarding pass", "boardingpass", "boarding card", "bordkarte", "passenger", "passagier", "fahrgast", "eintrittskarte", "fahrkarte",
        "fahrschein", "tarjeta de embarque", "pasajero", "billete", "entradas", "carte d'embarquement", "carte d’embarquement", "passager", "billet",
        "carta d'imbarco", "carta d’imbarco", "passeggero", "biglietto", "biniş kartı", "yolcu", "bilet", "cartão de embarque", "bilhete",
        "instapkaart", "搭乗券", "航空券", "乗車券", "入場券", "登机牌", "탑승권",
    ])

    /// What else makes a picture a ticket for Albumist (`DocumentAnalyzer.typeKeywords`): it stands on a boarding pass without that word, and
    /// on every board at the gate and the platform.
    private static let boardWords = SensitiveWords(DocumentAnalyzer.typeKeywords.filter { $0.0 == .ticket }.flatMap(\.1) + ["boarding"])

    /// What stands on a ticket in a line of its own and is nobody's name, also with a capital: „Tageskarte Erwachsene“, „Final Call“.
    private static let printed: Set<String> = [
        "abfahrt", "abflug", "abteil", "ankunft", "ausgang", "balkon", "bereich", "block", "deutsche", "bahn", "bahnhof", "einfache", "eingang",
        "einlass", "einmalige", "eintritt", "eintrittskarte", "einzelfahrt", "einzelkarte", "ermäßigt", "ermäßigung", "erwachsene", "erwachsener",
        "fahrkarte", "fahrkarten", "fahrschein", "fahrt", "familie", "familienkarte", "flughafen", "freie", "galerie", "gate", "gleis", "gruppe",
        "gültig", "halle", "haupteingang", "hin", "hinfahrt", "jahreskarte", "kasse", "kategorie", "kind", "kinder", "klasse", "links", "loge",
        "mitte", "monatskarte", "museum", "normal", "normalpreis", "parkett", "platz", "preis", "rang", "rechts", "reihe", "rück", "rückfahrt",
        "saal", "sitz", "sitzplatz", "stehplatz", "tag", "tageskarte", "theater", "ticket", "tickets", "tor", "tribüne", "tür", "wagen", "zone",
        "zug", "admission", "adult", "adults", "airport", "arrival", "arrivals", "bag", "balcony", "boarding", "bus", "call", "card", "child",
        "children", "cinema", "class", "closed", "concert", "day", "departure", "departures", "door", "drop", "economy", "entrance", "entry",
        "exit", "family", "ferry", "final", "first", "free", "general", "group", "hall", "holder", "level", "line", "main", "now", "office",
        "one", "only", "open", "park", "pass", "platform", "price", "priority", "return", "row", "seat", "season", "second", "section",
        "senior", "single", "stand", "standard", "station", "student", "terminal", "train", "valid", "way", "zone", "adulte", "aller", "billet",
        "billets", "embarquement", "enfant", "entrée", "gare", "place", "porte", "quai", "rang", "retour", "salle", "simple", "tarif", "voie",
        "voiture", "adulti", "adulto", "biglietti", "biglietto", "bambini", "binario", "classe", "fila", "ingresso", "intero", "posto", "ridotto",
        "sala", "stazione", "andén", "asiento", "billete", "entrada", "entradas", "estación", "general", "puerta", "salida", "vuelo",
    ]

    /// The labels of a name and of the code that opens a booking.
    private static let nameLabels = [
        "name of passenger", "passenger name", "name des (?:passagiers|fluggasts?)", "fluggast", "nombre del pasajero", "nom du passager",
        "nome (?:del )?passeggero", "yolcu ad[ıi]", "氏名", "お名前", "name", "nom", "nombre", "nome", "ad[ıi]",
    ].joined(separator: "|")
    private static let codeLabels = [
        "pnr", "booking(?: ?(?:ref(?:erence)?|code|no|number))?", "record locator", "confirmation", "(?:buchungs|reservierungs)(?:code|nummer|nr)",
        "auftrags(?:nummer|nr)", "ticket[- ]?(?:nummer|nr|no|number)", "(?:e-?ticket|etkt|tkt)(?: ?(?:nr|no))?", "localizador", "código", "codigo",
        "réservation", "référence", "prenotazione", "codice", "rezervasyon", "予約番号", "確認番号", "frequent flyer", "vielflieger", "ffn",
        "bar ?code", "code",
    ].joined(separator: "|")

    /// A name, or the code that opens the booking. The letters' case is kept, spaces are single.
    private static let personalPattern = compiledTicket([
        // "Name: MUSTER", "Passenger MUSTER ERIKA".
        #"(?i:(?<!\p{L})(?:"# + nameLabels + #") ?[:：]? ?)\p{L}{2,}"#,
        #"(?i:(?<!\p{L})(?:passenger|passagier|pasajero|passager|passeggero|yolcu) ?[:：]? )\p{Lu}{2,}"#,
        // "MUSTER/ERIKA MRS", "MUSTER / ERIKA"; not "MUC/FRA".
        #"(?<!\p{L})\p{Lu}{2,} ?/ ?\p{Lu}{4,}(?!\p{L})"#, #"(?<!\p{L})\p{Lu}{4,} ?/ ?\p{Lu}{2,}(?!\p{L})"#,
        #"(?<!\p{L})(?i:mr|mrs|ms|herr|frau|sr|sra|mme)\.? \p{Lu}\p{L}+"#,
        // "PNR XKCDWE", "Booking ref: X7K2LP", "Ticket no. 4711", "Code: AB12".
        #"(?i:(?<!\p{L})(?:"# + codeLabels + #")\.? ?[:：#]? ?)(?=[A-Z0-9-]*\d|[A-Z]{6}(?!\p{L}))[A-Z0-9-]{4,}"#,
        // A code without its name: six or more capitals and digits together, but no flight ("LH2034") and no train ("ICE599"); eight digits
        // and more in one piece.
        #"(?<![\p{L}\p{N}])(?!(?:[A-Z0-9]{2}|ICE|TGV|RJX|AVE|REX|IRE)\d{1,5}[A-Z]?(?![\p{L}\p{N}]))"#
            + #"(?=[A-Z0-9]*[A-Z])(?=[A-Z0-9]*\d)[A-Z0-9]{6,}(?![\p{L}\p{N}])"#,
        #"(?<!\d)\d{8,}(?!\d)"#, #"(?<!\d)\d{3}[- ]\d{10}(?!\d)"#,
    ])

    private static func compiledTicket(_ patterns: [String]) -> NSRegularExpression {
        do { return try NSRegularExpression(pattern: "(?:" + patterns.joined(separator: "|") + ")") } catch {
            preconditionFailure("TextMinimizer pattern: \(error)")
        }
    }

    /// Whether a stored text is that of a boarding pass or a ticket with a readable name or code. In doubt it is: „München / Frankfurt“ in one
    /// line beside „Ticket“ reads like „Muster / Erika“, and a board that is no cover harms nobody.
    public static func isPersonalTicket(_ storedText: String) -> Bool {
        guard !storedText.isEmpty else { return false }
        let isTicket = ticketWords.occurs(in: storedText)
        guard isTicket || boardWords.occurs(in: storedText) else { return false }
        let text = storedText.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if personalPattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil { return true }
        return isTicket && storedText.split(whereSeparator: \.isNewline).contains(where: isAName)
    }

    /// A line of two or three words that begin with a capital and are none a ticket prints itself: „Erika Muster“, „Muster / Erika“,
    /// „MUSTER ERIKA“; not „MUC JFK“.
    private static func isAName(_ line: Substring) -> Bool {
        let words = line.split { $0.isWhitespace || $0 == "/" }
        guard (2...3).contains(words.count), words.contains(where: { $0.count >= 4 }) else { return false }
        return words.allSatisfy { word in
            word.count >= 2 && word.first?.isUppercase == true && word.allSatisfy { $0.isLetter || $0 == "-" || $0 == "'" || $0 == "’" }
                && !printed.contains(word.lowercased())
        }
    }
}
