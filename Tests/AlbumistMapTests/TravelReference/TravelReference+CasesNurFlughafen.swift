import Foundation

// Fälle zu Regel 5 aus E30-106 (Fuchs 22.12.2026: „Ein paar Stunden beruflich an einem Flughafen und zurück“ zählen nicht)
// und zu dem, was „woanders gewesen“ (U5) heißt (Z388; Sollwerte vor dem Bau in `sortly-review/bau-z388/AUFTRAG.md`): Fotos
// im Heimatland und Stunden an einem Flughafen im Ausland machen aus einem Tag neben dem Flughafen keinen Umstieg.
// Zuhause München oder Berlin; gemeinsames wie in `TravelReference+Orte.swift`.

extension TravelReference {
    static let osloNicht = werte("", "NO", "", "0/195", "keine Zahl")
    static let osloBereist = werte("NO", "", "NO/Gardermoen", "1/195", "1")
    static let salzburgBereist = werte("AT", "", "AT/Salzburg", "1/195", "1")
    static let osloVonZuhause = "Zuhause, 1341,0 km: Flug S3"

    /// Sechs Fotos am Flughafen Oslo ab 5.5. 12:00 Ortszeit bis `letztes`, davor `davor`.
    static func oslo(bis letztes: String, davor: [Foto] = []) -> Eingabe {
        eingabe([reise("R1", davor + reiheAm("OSL", "O", 6, "2026-05-05T10:00Z", letztes))])
    }

    /// Zwölf Fotos in der Altstadt von Salzburg, 3,2 km von ihrem Flughafen, am 5.5. von 12:00 bis 17:30 Ortszeit, davor
    /// `davor`; Zuhause Berlin.
    static func salzburg(_ davor: [Foto]) -> Eingabe {
        eingabe([reise("R1", davor + reiheAm("SZG-A", "S", 12, "2026-05-05T10:00Z", "2026-05-05T15:30Z"))], zuhause: [zuhauseAm("BER")])
    }

    static let salzburgAmFlughafen = "S01–S12 (12): Flughafen ja, 0,0 km, 5 h 30 min, 1 Ortsdatum"
    static let salzburgNachHause = "Zuhause, 525,7 km: Flug S3"

    /// Regel 5: nur zwei Stunden am Flughafen.
    static func c52() -> Fall {
        let weg = herleitung("NO#1", "O01–O06 (6): Flughafen ja, 0,0 km, 2 h, 1 Ortsdatum", davor: osloVonZuhause, danach: osloVonZuhause)
        return Fall(name: "C52", regeln: "P4-R5 (U5), E30-106 Regel 5", eingabe: oslo(bis: "2026-05-05T12:00Z"),
                    pruefungen: jeAntwort(und(osloNicht, reisetage("2026-05-05", "2026-05-05", 1)), herleitung: weg))
    }

    /// Regel 5: sieben Stunden sind mehr als „ein paar“.
    static func c53() -> Fall {
        let weg = herleitung("NO#1", "O01–O06 (6): Flughafen ja, 0,0 km, 7 h, 1 Ortsdatum", davor: osloVonZuhause, danach: osloVonZuhause)
        return Fall(name: "C53", regeln: "P4-R5 (U5), E30-106 Regel 5", eingabe: oslo(bis: "2026-05-05T17:00Z"),
                    pruefungen: jeAntwort(und(osloBereist, reisetage("2026-05-05", "2026-05-05", 1)), herleitung: weg))
    }

    /// Regel 5, U5: wie C52 mit einem Foto am Abflughafen im Heimatland.
    static func c54() -> Fall {
        let weg = herleitung("NO#1", "O01–O06 (6): Flughafen ja, 0,0 km, 2 h, 1 Ortsdatum", davor: "A1, 1317,3 km, 4 h: Flug S2 S4",
                             danach: osloVonZuhause)
        return Fall(name: "C54", regeln: "P4-R5 (U5), E30-106 Regel 5",
                    eingabe: oslo(bis: "2026-05-05T12:00Z", davor: [fotoAm("MUC-F", "A1", "2026-05-05T06:00Z")]),
                    pruefungen: jeAntwort(und(osloNicht, reisetage("2026-05-05", "2026-05-05", 1)), herleitung: weg))
    }

    /// U5 (Z388): wie C53 mit einem Foto am Abflughafen im Heimatland: Es liegt auf dem Weg und nimmt der Reise das Ziel nicht.
    static func c55() -> Fall {
        let weg = herleitung("NO#1", "O01–O06 (6): Flughafen ja, 0,0 km, 7 h, 1 Ortsdatum", davor: "A1, 1317,3 km, 4 h: Flug S2 S4",
                             danach: osloVonZuhause)
        return Fall(name: "C55", regeln: "P4-R5 (U5)",
                    eingabe: oslo(bis: "2026-05-05T17:00Z", davor: [fotoAm("MUC-F", "A1", "2026-05-05T06:00Z")]),
                    pruefungen: jeAntwort(und(osloBereist, reisetage("2026-05-05", "2026-05-05", 1)), herleitung: weg))
    }

    /// Regel 5: ein Tag in einer Stadt neben ihrem Flughafen, sonst nichts.
    static func c56() -> Fall {
        let weg = herleitung("AT#1", salzburgAmFlughafen, davor: salzburgNachHause, danach: salzburgNachHause)
        return Fall(name: "C56", regeln: "P4-R5 (U5), E30-106 Regel 5", eingabe: salzburg([]),
                    pruefungen: jeAntwort(und(salzburgBereist, reisetage("2026-05-05", "2026-05-05", 1)), herleitung: weg))
    }

    /// U5 (Z388): derselbe Tag mit einem Umstieg im Heimatland davor.
    static func c57() -> Fall {
        let weg = herleitung("AT#1", salzburgAmFlughafen, davor: "A1, 411,5 km, 3 h: Flug S4", danach: salzburgNachHause)
        return Fall(name: "C57", regeln: "P4-R5 (U5)", eingabe: salzburg([fotoAm("FRA", "A1", "2026-05-05T07:00Z")]),
                    pruefungen: jeAntwort(und(salzburgBereist, reisetage("2026-05-05", "2026-05-05", 1)), herleitung: weg))
    }

    /// U5 (Z388): derselbe Tag mit einem Umstieg in Zürich davor: Österreich ist das Ziel, die Schweiz ein reiner Umstieg.
    static func c58() -> Fall {
        let weg = und(herleitung("CH#1", "A1–A3 (3): Flughafen ja, 0,0 km, 30 min, 1 Ortsdatum", davor: "Zuhause, 660,7 km: Flug S3",
                                 danach: "S01, 338,6 km, 2 h 30 min: Flug S4"),
                      herleitung("AT#1", salzburgAmFlughafen, davor: "A3, 338,6 km, 2 h 30 min: Flug S4", danach: salzburgNachHause))
        let zuerich = [fotoAm("ZRH", "A1", "2026-05-05T07:00Z"), fotoAm("ZRH", "A2", "2026-05-05T07:15Z"), fotoAm("ZRH", "A3", "2026-05-05T07:30Z")]
        return Fall(name: "C58", regeln: "P4-R5 (U5)", eingabe: salzburg(zuerich), pruefungen:
            jeAntwort(und(werte("AT", "CH", "AT/Salzburg", "1/195", "1"), reisetage("2026-05-05", "2026-05-05", 1)), herleitung: weg))
    }
    /// Sechs Fotos am Flughafen Frankfurt ab 5.5. 12:00 Ortszeit bis `letztes`, Zuhause München: eine Reise im Heimatland.
    static func frankfurt(bis letztes: String) -> Eingabe { eingabe([reise("R1", reiheAm("FRA", "F", 6, "2026-05-05T10:00Z", letztes))]) }

    static let frankfurtVonZuhause = "Zuhause, 304,6 km: Flug S3"

    /// Regel 5 im Heimatland: zweieinhalb Stunden am Flughafen sind auch dort kein Besuch der Stadt.
    static func c59() -> Fall {
        let weg = herleitung("DE#1", "F01–F06 (6): Flughafen ja, 0,0 km, 2 h 30 min, 1 Ortsdatum", davor: frankfurtVonZuhause,
                             danach: frankfurtVonZuhause)
        return Fall(name: "C59", regeln: "P4-R7, E30-106 Regel 5", eingabe: frankfurt(bis: "2026-05-05T12:30Z"),
                    pruefungen: jeAntwort(und(werte("", "", "", "0/195", "keine Zahl"), reisetage("2026-05-05", "2026-05-05", 1)), herleitung: weg))
    }

    /// Regel 5 im Heimatland: sieben Stunden sind ein Tag in der Stadt.
    static func c60() -> Fall {
        let weg = herleitung("DE#1", "F01–F06 (6): Flughafen ja, 0,0 km, 7 h, 1 Ortsdatum", davor: frankfurtVonZuhause,
                             danach: frankfurtVonZuhause)
        return Fall(name: "C60", regeln: "P4-R7, E30-106 Regel 5", eingabe: frankfurt(bis: "2026-05-05T17:00Z"),
                    pruefungen: jeAntwort(und(werte("", "", "DE/Frankfurt", "0/195", "keine Zahl"), reisetage("2026-05-05", "2026-05-05", 1)), herleitung: weg))
    }

    /// Drei Fotos am Flughafen Doha über sieben Stunden, danach drei Fotos in Pristina (Gebiet ohne Ländercode).
    static func dohaPristina(amFlughafen: Bool) -> Eingabe {
        var pristina = Stelle("Europe/Belgrade", nil, "Pristina")
        pristina.punkt = amFlughafen ? Punkt(breite: 42.5728, laenge: 21.0358) : Punkt(breite: 42.6629, laenge: 21.1655)
        return eingabe([reise("R1", reiheAm("HIA", "D", 3, "2026-05-05T04:00Z", "2026-05-05T11:00Z")
            + reihe("K", 3, "2026-05-05T16:00Z", "2026-05-05T16:20Z", pristina, gebiet: "Kosovo", flughafen: amFlughafen))])
    }

    /// U5: Stunden an einem Flughafen sind auch in einem Gebiet ohne Ländercode kein „woanders“ (Zweitprüfung zu Z388,
    /// Runde 2, N1): Der lange Umstieg davor zählt als Besuch, der Preis aus E30-110 („mal ein Land zu viel“).
    static func c61() -> Fall {
        let weg = herleitung("QA#1", "D01–D03 (3): Flughafen ja, 0,0 km, 7 h, 1 Ortsdatum", davor: dohaZuhause,
                             danach: "K01, 3384,4 km, 5 h: Flug S2 S4")
        let soll = werte("QA", "", "Kosovo/Pristina,QA/Doha", "1/195", "1")
        return Fall(name: "C61", regeln: "P4-R5 (U5)", eingabe: dohaPristina(amFlughafen: true),
                    pruefungen: jeAntwort(und(soll, reisetage("2026-05-05", "2026-05-05", 1)), herleitung: weg))
    }

    /// U5: wie C61, in der Stadt: Die Reise war woanders, Doha bleibt ein Umstieg.
    static func c62() -> Fall {
        let weg = herleitung("QA#1", "D01–D03 (3): Flughafen ja, 0,0 km, 7 h, 1 Ortsdatum", davor: dohaZuhause,
                             danach: "K01, 3379,0 km, 5 h: Flug S2 S4")
        let soll = werte("", "QA", "Kosovo/Pristina", "0/195", "keine Zahl")
        return Fall(name: "C62", regeln: "P4-R5 (U5)", eingabe: dohaPristina(amFlughafen: false),
                    pruefungen: jeAntwort(und(soll, reisetage("2026-05-05", "2026-05-05", 1)), herleitung: weg))
    }
}
