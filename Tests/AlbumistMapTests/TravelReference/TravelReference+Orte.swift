import Foundation

// A159 T1, Bausteine der Fälle zu P4-R5 (neu): die Tabelle „Orte“ aus P4-R5-NEU.md Abschnitt 5 und Hilfen für die Fälle C4,
// C4c, C5, C8 und C27–C51 (`TravelReference+CasesUmstieg.swift`, `TravelReference+CasesUmstiegGrenzen.swift`). Jedes Foto
// dieser Fälle liegt an einem Ort der Tabelle; Land, Zone, `ort`, Koordinaten und „Flughafen“ kommen von dort. Die letzten
// zehn Orte gehören zu C52–C62 (`TravelReference+CasesNurFlughafen.swift`) und K1–K4 (`TravelReference+CasesSchiff.swift`).

extension TravelReference {
    /// Ein Ort der Tabelle „Orte“.
    struct Ort: Sendable {
        /// leer bei ALPS
        var ort: String?
        var land: String
        var zone: String
        var punkt: Punkt
        var flughafen: Bool
        var nurUmkreis: Bool
    }

    /// Tabelle „Orte“ (P4-R5-NEU.md Abschnitt 5) ohne die Spalte „Hinweis“: Ort | `ort` | Land | Zone | Breite, Länge |
    /// Flughafen („–“ wie nein; „Umkreis“: ja, aber weiter als 1,5 km von seiner Mitte).
    static let orte: [String: Ort] = lies("""
        MUC   | München        | DE | Europe/Berlin    | 48.1372, 11.5755     | –
        H172  | Starnberg      | DE | Europe/Berlin    | 48.007133, 11.326400 | –
        H174  | Starnberg      | DE | Europe/Berlin    | 48.025120, 11.326400 | –
        HIA   | Doha           | QA | Asia/Qatar       | 25.2731, 51.6081     | ja
        X49   | Doha           | QA | Asia/Qatar       | 25.273100, 51.559369 | ja
        X51   | Doha           | QA | Asia/Qatar       | 25.273100, 51.557380 | ja
        SOUQ  | Doha           | QA | Asia/Qatar       | 25.2867, 51.5333     | nein
        BKK   | Bangkok        | TH | Asia/Bangkok     | 13.7563, 100.5018    | nein
        NBO   | Nairobi        | KE | Africa/Nairobi   | -1.2864, 36.8172     | nein
        MRB   | Marbella       | ES | Europe/Madrid    | 36.5101, -4.8825     | nein
        GRX   | Granada        | ES | Europe/Madrid    | 37.1773, -3.5986     | nein
        GIB-R | Gibraltar      | GI | Europe/Gibraltar | 36.1497, -5.3474     | ja
        GIB-T | Gibraltar      | GI | Europe/Gibraltar | 36.1534, -5.3496     | ja
        GIB-S | Gibraltar      | GI | Europe/Gibraltar | 36.1408, -5.3536     | nein
        ZRH   | Kloten         | CH | Europe/Zurich    | 47.4582, 8.5555      | ja
        ALPS  |                | CH | Europe/Zurich    | 46.2000, 9.0200      | nein
        LIN   | Mailand        | IT | Europe/Rome      | 45.4451, 9.2767      | ja
        MIL   | Mailand        | IT | Europe/Rome      | 45.4642, 9.1900      | nein
        P298  | Novi Ligure    | IT | Europe/Rome      | 44.782973, 8.785715  | nein
        P302  | Novi Ligure    | IT | Europe/Rome      | 44.747061, 8.788658  | nein
        BZO   | Bozen          | IT | Europe/Rome      | 46.4603, 11.3264     | ja
        PMI   | Palma          | ES | Europe/Madrid    | 39.5696, 2.6502      | nein
        SZG   | Salzburg       | AT | Europe/Vienna    | 47.7933, 13.0043     | ja
        VIE   | Schwechat      | AT | Europe/Vienna    | 48.1103, 16.5697     | ja
        INN   | Innsbruck      | AT | Europe/Vienna    | 47.2692, 11.4041     | nein
        RIVA  | Riva del Garda | IT | Europe/Rome      | 45.8858, 10.8414     | nein
        BSL-F | Saint-Louis    | FR | Europe/Paris     | 47.5896, 7.5299      | ja
        BAS   | Basel          | CH | Europe/Zurich    | 47.5596, 7.5886      | nein
        LHR   | London         | GB | Europe/London    | 51.4700, -0.4543     | ja
        LGW   | Crawley        | GB | Europe/London    | 51.1537, -0.1821     | ja
        LIS   | Lissabon       | PT | Europe/Lisbon    | 38.7223, -9.1393     | nein
        NYC   | New York       | US | America/New_York | 40.7128, -74.0060    | nein
        ATH   | Athen          | GR | Europe/Athens    | 37.9838, 23.7275     | nein
        BER   | Berlin         | DE | Europe/Berlin    | 52.5200, 13.4050     | nein
        FRA   | Frankfurt      | DE | Europe/Berlin    | 50.0379, 8.5622      | ja
        MUC-F | Oberding       | DE | Europe/Berlin    | 48.3537, 11.7751     | ja
        OSL   | Gardermoen     | NO | Europe/Oslo      | 60.1939, 11.1004     | ja
        SZG-A | Salzburg       | AT | Europe/Vienna    | 47.7981, 13.0467     | Umkreis
        MIA   | Miami          | US | America/New_York | 25.7743, -80.1937    | nein
        GCM   | George Town    | KY | America/Cayman   | 19.2928, -81.3577    | ja
        GCM-A | George Town    | KY | America/Cayman   | 19.2869, -81.3812    | Umkreis
        CZM   | Cozumel        | MX | America/Cancun   | 20.5224, -86.9256    | ja
        CZM-A | Cozumel        | MX | America/Cancun   | 20.5100, -86.9490    | Umkreis
        """)

    /// Liest die Tabelle „Orte“; eine fehlerhafte Zeile hält das Programm an.
    static func lies(_ tabelle: String) -> [String: Ort] {
        var orte: [String: Ort] = [:]
        for zeile in tabelle.split(separator: "\n") {
            let spalten = zeile.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            let grad = spalten.count == 6 ? spalten[4].split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) } : []
            precondition(grad.count == 2 && orte[spalten[0]] == nil, "Zeile „\(zeile)“ der Tabelle „Orte“")
            orte[spalten[0]] = Ort(ort: spalten[1].isEmpty ? nil : spalten[1], land: spalten[2], zone: spalten[3],
                                   punkt: Punkt(breite: grad[0], laenge: grad[1]), flughafen: ["ja", "Umkreis"].contains(spalten[5]),
                                   nurUmkreis: spalten[5] == "Umkreis")
        }
        return orte
    }

    static func ortAus(_ kuerzel: String) -> Ort {
        guard let ort = orte[kuerzel] else { preconditionFailure("Ort „\(kuerzel)“ fehlt in der Tabelle „Orte“") }
        return ort
    }

    /// Ein Foto am Ort `kuerzel`.
    static func fotoAm(_ kuerzel: String, _ id: String, _ zeit: String, flugzeug: Bool = false) -> Foto {
        let ort = ortAus(kuerzel)
        return Foto(id: id, zeitUTC: TravelReference.zeit(zeit), zone: ort.zone, land: ort.land, ort: ort.ort,
                    breite: ort.punkt.breite, laenge: ort.punkt.laenge, flughafen: ort.flughafen, nurUmkreis: ort.nurUmkreis,
                    imFlugzeug: flugzeug)
    }

    /// „n Fotos X von … bis …“: `anzahl` Fotos am Ort `kuerzel` in gleichen Abständen (wie `reihe`).
    static func reiheAm(_ kuerzel: String, _ praefix: String, _ anzahl: Int, _ von: String, _ bis: String) -> [Foto] {
        let ort = ortAus(kuerzel)
        var stelle = Stelle(ort.zone, ort.land, ort.ort)
        stelle.punkt = ort.punkt
        stelle.flughafen = ort.flughafen
        stelle.nurUmkreis = ort.nurUmkreis
        return reihe(praefix, anzahl, von, bis, stelle)
    }

    /// Zuhause am Ort `kuerzel`, seit 2010-01-01, ohne Ende.
    static func zuhauseAm(_ kuerzel: String) -> Zuhause {
        let ort = ortAus(kuerzel)
        return Zuhause(land: ort.land, ort: ort.ort ?? "", zone: ort.zone, von: Ortsdatum("2010-01-01"), breite: ort.punkt.breite,
                       laenge: ort.punkt.laenge)
    }

    // MARK: - Sollwerte

    /// Länder, schraffierte Umstiege, Städte („Code/Ort“), Anteil und Film-Ende der Reise R1 (Schlüssel `flachKern`).
    static func werte(_ laender: String, _ umstieg: String, _ staedte: String, _ anteil: String, _ film: String) -> [String: String] {
        ["laender": laender, "umstieg": umstieg, "staedte": staedte, "anteil": anteil, "R1.filmEnde": film]
    }

    /// Erstes und letztes Ortsdatum und Dauer der Reise R1 (Schlüssel `flachTage`).
    static func reisetage(_ von: String, _ bis: String, _ dauer: Int) -> [String: String] {
        ["R1.vonBis": "\(von)…\(bis)", "R1.dauer": "\(dauer)"]
    }

    /// Sollwerte zusammen; bei gleichem Schlüssel gilt der spätere.
    static func und(_ teile: [String: String]...) -> [String: String] {
        teile.reduce(into: [:]) { summe, teil in summe.merge(teil) { _, neu in neu } }
    }

    /// Herleitung eines Aufenthalts der Reise R1 („Land#n“, Texte wie `UmstiegsLage.texte`): Zahlen aus der Spalte „Erwartet“
    /// oder der Tabelle „Orte“, Zeiten aus der Eingabe. Eine Seite ohne Zahl in der Tabelle bleibt leer und ungeprüft.
    static func herleitung(_ aufenthalt: String, _ text: String, davor: String = "", danach: String = "",
                           weiter: String = "") -> [String: String] {
        let teile = ["": text, ".davor": davor, ".danach": danach, ".weiter": weiter].filter { !$0.value.isEmpty }
        return Dictionary(uniqueKeysWithValues: teile.map { ("R1.\(aufenthalt)\($0.key)", $0.value) })
    }

    /// Die Prüfungen eines Falls aus P4-R5-NEU.md: `soll` unter der Empfehlung (F8 a, F9 a, F11 a; nur dort auch die
    /// Herleitung) und je eine Prüfung unter F8 b, F9 b und F11 b mit den Werten, die die Tabelle für diese Antwort nennt;
    /// nennt sie keine, gilt „alle Antworten gleich“.
    static func jeAntwort(_ soll: [String: String], herleitung: [String: String] = [:],
                          abweichend: [String: [String: String]] = [:]) -> [Pruefung] {
        let fragen = [("F8 b", mit(\.f8, .b)), ("F9 b", mit(\.f9, .b)), ("F11 b", mit(\.f11, .b))]
        precondition(Set(abweichend.keys).isSubset(of: fragen.map { $0.0 }), "unbekannte Antwort in \(abweichend.keys.sorted())")
        return [Pruefung(name: "Empfehlung", soll: und(soll, herleitung))] + fragen.map { name, antworten in
            Pruefung(name: name, antworten: antworten, soll: und(soll, abweichend[name] ?? [:]))
        }
    }
}
