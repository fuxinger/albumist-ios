import Foundation

// A159 T1, Fälle zu P4-R5 „Reiner Umstieg“ (neu), Teil 1: C4, C5 und C8 neu gerechnet (Sollwerte unverändert) und die neuen
// Fälle C4c, C27–C36 aus P4-R5-NEU.md Abschnitt 5. Gemeinsam (dort): Zuhause München (Ort MUC), iPhone-Zone
// Europe/Berlin, eine Reise R1 in „Deine Reisen“, MIN = 3, Antworten nach Empfehlung (F8 a, F9 a, F11 a, F5 a, F10 a).
// `jeAntwort` prüft jeden Fall auch unter F8 b, F9 b und F11 b („alle Antworten gleich“, wo die Tabelle nichts anderes nennt);
// die Herleitung (Fotos, U1–U3, Nachbarn, d, Δt, S1–S4) nur unter der Empfehlung. Teil 2: `+CasesUmstiegGrenzen.swift`.

extension TravelReference {
    static let dohaBereist = werte("QA,TH", "", "QA/Doha,TH/Bangkok", "2/195", "2")
    static let dohaUmstieg = werte("TH", "QA", "TH/Bangkok", "1/195", "1")
    /// Seite zum Zuhause München vom Flughafen Doha aus (S3)
    static let dohaZuhause = "Zuhause, 4307,4 km: Flug S3"

    /// C4, C4c, C51: drei Fotos am Flughafen Doha, 10.2. 21:00–22:30 Ortszeit.
    static func dohaC4() -> [Foto] {
        [fotoAm("HIA", "D1", "2026-02-10T18:00Z"), fotoAm("HIA", "D2", "2026-02-10T18:40Z"), fotoAm("HIA", "D3", "2026-02-10T19:30Z")]
    }

    /// P4-R5 (U1–U5, S2–S4), R7, R13 (C4b: nach Tipp auf QA). München → Doha → Bangkok.
    static func c4() -> Fall {
        let teile = [reise("R1", dohaC4() + bangkok())]
        let weg = herleitung("QA#1", "D1–D3 (3): Flughafen ja, 0,0 km, 1 h 30 min, 1 Ortsdatum", davor: dohaZuhause,
                             danach: "B01, 5252,3 km, 10 h 30 min: Flug S2 S4")
        return Fall(name: "C4", regeln: "P4-R5 (U1–U5, S2–S4), R7, R13", eingabe: eingabe(teile), pruefungen:
            jeAntwort(und(dohaUmstieg, reisetage("2026-02-10", "2026-02-20", 11)), herleitung: weg)
            + [Pruefung(name: "C4b Tipp QA", eingabe: eingabe(teile, umstiege: ["QA"]), soll: dohaBereist)])
    }

    /// P4-R5 (A10), F11: wie C4 ohne Zuhause; die Seite davor hat keinen Nachbarn und kein Foto aus dem Flugzeug: Landseite.
    static func c4c() -> Fall {
        let weg = herleitung("QA#1", "D1–D3 (3): Flughafen ja, 0,0 km, 1 h 30 min, 1 Ortsdatum", davor: "kein Nachbar: Land",
                             danach: "B01, 5252,3 km, 10 h 30 min: Flug S2 S4")
        return Fall(name: "C4c", regeln: "P4-R5 (A10), F11", eingabe: eingabe([reise("R1", dohaC4() + bangkok())], zuhause: []),
                    pruefungen: jeAntwort(und(dohaBereist, reisetage("2026-02-10", "2026-02-20", 11)), herleitung: weg,
                                          abweichend: ["F11 b": dohaUmstieg]))
    }

    /// P4-R5 (U3; in REGEL.md „U2“): 25 Stunden in Doha (F8 b: zwei Ortsdaten, gleiches Ergebnis); beide Seiten Flug-Seiten.
    static func c5() -> Fall {
        let doha = [fotoAm("HIA", "D1", "2026-02-09T17:00Z"), fotoAm("HIA", "D2", "2026-02-10T08:00Z"),
                    fotoAm("HIA", "D3", "2026-02-10T18:00Z")]
        let weg = herleitung("QA#1", "D1–D3 (3): Flughafen ja, 0,0 km, 25 h, 2 Ortsdaten", davor: dohaZuhause,
                             danach: "B01, 5252,3 km, 12 h: Flug S2 S4")
        return Fall(name: "C5", regeln: "P4-R5 (U3)", eingabe: eingabe([reise("R1", doha + bangkok())]),
                    pruefungen: jeAntwort(und(dohaBereist, reisetage("2026-02-09", "2026-02-20", 12)), herleitung: weg))
    }

    /// P4-R5, R14, F9: Raststätte bei Innsbruck auf dem Weg nach Riva. Unter keiner Antwort ein Umstieg (U1 nein); unter F9 b
    /// eine Durchreise und darum schraffiert.
    static func c8() -> Fall {
        let fotos = reiheAm("INN", "A", 4, "2026-08-01T08:00Z", "2026-08-01T08:20Z")
            + reiheAm("RIVA", "G", 60, "2026-08-01T13:00Z", "2026-08-08T17:00Z")
        let weg = herleitung("AT#1", "A01–A04 (4): Flughafen nein, 0,0 km, 20 min, 1 Ortsdatum", davor: "Zuhause, 97,4 km: Land",
                             danach: "G01, 159,7 km, 4 h 40 min: Land", weiter: "ja: 256,5 km > 97,4 km")
        let soll = und(werte("AT,IT", "", "AT/Innsbruck,IT/Riva del Garda", "2/195", "2"), reisetage("2026-08-01", "2026-08-08", 8))
        return Fall(name: "C8", regeln: "P4-R5, R14, F9", eingabe: eingabe([reise("R1", fotos)]), pruefungen: jeAntwort(
            soll, herleitung: weg, abweichend: ["F9 b": werte("IT", "AT", "IT/Riva del Garda", "1/195", "1")]))
    }

    // MARK: - Gibraltar (C27–C29)

    static let gibraltarBereist = werte("ES,GI", "", "ES/Marbella,GI/Gibraltar", "1/195", "2")
    static let gibraltarAmFlugfeld = "G1–G4 (4): Flughafen ja, 0,5 km, 40 min, 1 Ortsdatum"

    /// G1, G2 am Grenzweg, G3, G4 am Terminal (5.5. 11:15–11:55 Ortszeit); C27b alle vier in der Stadt.
    static func gibraltar(_ erster: String = "GIB-R", _ zweiter: String = "GIB-T") -> [Foto] {
        [fotoAm(erster, "G1", "2026-05-05T09:15Z"), fotoAm(erster, "G2", "2026-05-05T09:25Z"),
         fotoAm(zweiter, "G3", "2026-05-05T09:40Z"), fotoAm(zweiter, "G4", "2026-05-05T09:55Z")]
    }

    /// C27, C27b, C28: 11 Fotos Marbella bis zum Morgen des Ausflugs, mit `zurueck` dazu 9 Fotos danach.
    static func marbella(_ ausflug: [Foto], zurueck: Bool = true) -> [Foto] {
        reiheAm("MRB", "M", 11, "2026-05-02T08:00Z", "2026-05-05T07:30Z") + ausflug
            + (zurueck ? reiheAm("MRB", "N", 9, "2026-05-05T15:30Z", "2026-05-08T16:00Z") : [])
    }

    /// F5 b und c (C27–C29): „F5 b: Länder {ES, GB}, Anteil 2/195; F5 c: Anteil 2/249“.
    static func gibraltarF5() -> [Pruefung] {
        [Pruefung(name: "F5 b", antworten: mit(\.f5, .b), soll: ["laender": "ES,GB", "anteil": "2/195"]),
         Pruefung(name: "F5 c", antworten: mit(\.f5, .c), soll: ["anteil": "2/249"])]
    }

    /// P4-R5 (U4), F5, W7: Ausflug über Land von Marbella nach Gibraltar, Fotos am Flugfeld; zwei Landseiten, kein Umstieg.
    static func c27() -> Fall {
        let weg = herleitung("GI#1", gibraltarAmFlugfeld, davor: "M11, 57,8 km, 1 h 45 min: Land", danach: "N01, 57,7 km, 5 h 35 min: Land",
                             weiter: "nein: 0,0 km ≤ 57,8 km")
        return Fall(name: "C27", regeln: "P4-R5 (U4), F5, W7", eingabe: eingabe([reise("R1", marbella(gibraltar()))]), pruefungen:
            jeAntwort(und(gibraltarBereist, reisetage("2026-05-02", "2026-05-08", 7)), herleitung: weg) + gibraltarF5())
    }

    /// F9, W7: wie C27, die vier Fotos in der Stadt (GIB-S, nicht am Flughafen).
    static func c27b() -> Fall {
        let weg = herleitung("GI#1", "G1–G4 (4): Flughafen nein, 0,0 km, 40 min, 1 Ortsdatum", davor: "M11, 58,9 km, 1 h 45 min: Land",
                             danach: "N01, 58,9 km, 5 h 35 min: Land", weiter: "nein: 0,0 km ≤ 58,9 km")
        return Fall(name: "C27b", regeln: "F9, W7", eingabe: eingabe([reise("R1", marbella(gibraltar("GIB-S", "GIB-S")))]),
                    pruefungen: jeAntwort(und(gibraltarBereist, reisetage("2026-05-02", "2026-05-08", 7)), herleitung: weg))
    }

    /// P4-R5 (U4), F11: Gibraltar am letzten Reisetag; danach das Zuhause (S3), davor bleibt eine Landseite.
    static func c28() -> Fall {
        let weg = herleitung("GI#1", gibraltarAmFlugfeld, davor: "M11, 57,8 km, 1 h 45 min: Land", danach: "Zuhause, 1921,4 km: Flug S3")
        return Fall(name: "C28", regeln: "P4-R5 (U4), F11", eingabe: eingabe([reise("R1", marbella(gibraltar(), zurueck: false))]),
                    pruefungen: jeAntwort(und(gibraltarBereist, reisetage("2026-05-02", "2026-05-05", 4)), herleitung: weg,
                                          abweichend: ["F11 b": werte("ES", "GI", "ES/Marbella", "1/195", "1")]) + gibraltarF5())
    }

    /// P4-R5 (S2, S4), W7: Ausflug von Granada (193 km); beide Seiten unter 300 km und langsamer als der Landweg.
    static func c29() -> Fall {
        let fotos = reiheAm("GRX", "K", 11, "2026-05-02T08:00Z", "2026-05-05T06:30Z") + gibraltar()
            + reiheAm("GRX", "L", 9, "2026-05-05T13:30Z", "2026-05-08T16:00Z")
        let weg = herleitung("GI#1", gibraltarAmFlugfeld, davor: "K11, 193,4 km, 2 h 45 min: Land",
                             danach: "L01, 193,3 km, 3 h 35 min: Land", weiter: "nein: 0,0 km ≤ 193,4 km")
        let soll = und(werte("ES,GI", "", "ES/Granada,GI/Gibraltar", "1/195", "2"), reisetage("2026-05-02", "2026-05-08", 7))
        return Fall(name: "C29", regeln: "P4-R5 (S2, S4), W7", eingabe: eingabe([reise("R1", fotos)]),
                    pruefungen: jeAntwort(soll, herleitung: weg) + gibraltarF5())
    }

    // MARK: - Doha (C30–C36)

    /// P4-R5: Umstieg auf dem Heimweg; danach das Zuhause (S3).
    static func c30() -> Fall {
        let doha = [fotoAm("HIA", "D1", "2026-02-21T01:30Z"), fotoAm("HIA", "D2", "2026-02-21T02:00Z"),
                    fotoAm("HIA", "D3", "2026-02-21T02:45Z")]
        let weg = herleitung("QA#1", "D1–D3 (3): Flughafen ja, 0,0 km, 1 h 15 min, 1 Ortsdatum",
                             davor: "B30, 5252,3 km, 13 h 30 min: Flug S2 S4", danach: dohaZuhause)
        return Fall(name: "C30", regeln: "P4-R5", eingabe: eingabe([reise("R1", bangkok() + doha)]),
                    pruefungen: jeAntwort(und(dohaUmstieg, reisetage("2026-02-11", "2026-02-21", 11)), herleitung: weg))
    }

    /// P4-R5 (A9), W7: Hin und zurück über Doha, zwei Aufenthalte, jeder ein Umstieg; zusammen 4 Fotos (C31b: Tipp auf QA).
    static func c31() -> Fall {
        let hin = [fotoAm("HIA", "D1", "2026-02-10T18:00Z"), fotoAm("HIA", "D2", "2026-02-10T19:00Z")]
        let zurueck = [fotoAm("HIA", "E1", "2026-02-21T01:30Z"), fotoAm("HIA", "E2", "2026-02-21T02:30Z")]
        let teile = [reise("R1", hin + bangkok() + zurueck)]
        let weg = und(herleitung("QA#1", "D1–D2 (2): Flughafen ja, 0,0 km, 1 h, 1 Ortsdatum", davor: dohaZuhause,
                                 danach: "B01, 5252,3 km, 11 h: Flug S2 S4"),
                      herleitung("QA#2", "E1–E2 (2): Flughafen ja, 0,0 km, 1 h, 1 Ortsdatum",
                                 davor: "B30, 5252,3 km, 13 h 30 min: Flug S2 S4", danach: dohaZuhause))
        return Fall(name: "C31", regeln: "P4-R5 (A9), W7", eingabe: eingabe(teile), pruefungen:
            jeAntwort(und(dohaUmstieg, reisetage("2026-02-10", "2026-02-21", 12)), herleitung: weg)
            + [Pruefung(name: "C31b Tipp QA", eingabe: eingabe(teile, umstiege: ["QA"]), soll: dohaBereist)])
    }

    /// P4-R5 (S2, S4): zwei Langstreckenflüge, Nairobi → Doha → Bangkok.
    static func c32() -> Fall {
        let fotos = reiheAm("NBO", "K", 20, "2026-03-01T06:00Z", "2026-03-07T15:00Z")
            + [fotoAm("HIA", "D1", "2026-03-08T01:00Z"), fotoAm("HIA", "D2", "2026-03-08T01:30Z"), fotoAm("HIA", "D3", "2026-03-08T02:15Z")]
            + reiheAm("BKK", "B", 20, "2026-03-08T10:00Z", "2026-03-14T12:00Z")
        let weg = herleitung("QA#1", "D1–D3 (3): Flughafen ja, 0,0 km, 1 h 15 min, 1 Ortsdatum",
                             davor: "K20, 3355,1 km, 10 h: Flug S2 S4", danach: "B01, 5252,3 km, 7 h 45 min: Flug S2 S4")
        let soll = und(werte("KE,TH", "QA", "KE/Nairobi,TH/Bangkok", "2/195", "2"), reisetage("2026-03-01", "2026-03-14", 14))
        return Fall(name: "C32", regeln: "P4-R5 (S2, S4)", eingabe: eingabe([reise("R1", fotos)]),
                    pruefungen: jeAntwort(soll, herleitung: weg))
    }

    /// P4-R5 (U3), F8, W6: Nacht im Flughafenhotel (22:00–07:00 Ortszeit): 9 Stunden, aber zwei Ortsdaten.
    static func c33() -> Fall {
        let fotos = [fotoAm("HIA", "D1", "2026-02-10T19:00Z"), fotoAm("HIA", "D2", "2026-02-10T20:30Z"),
                     fotoAm("HIA", "D3", "2026-02-11T04:00Z")] + reiheAm("BKK", "B", 30, "2026-02-11T13:00Z", "2026-02-20T12:00Z")
        let weg = herleitung("QA#1", "D1–D3 (3): Flughafen ja, 0,0 km, 9 h, 2 Ortsdaten", davor: dohaZuhause,
                             danach: "B01, 5252,3 km, 9 h: Flug S2 S4")
        return Fall(name: "C33", regeln: "P4-R5 (U3), F8, W6", eingabe: eingabe([reise("R1", fotos)]), pruefungen:
            jeAntwort(und(dohaUmstieg, reisetage("2026-02-10", "2026-02-20", 11)), herleitung: weg, abweichend: ["F8 b": dohaBereist]))
    }

    /// P4-R5 (U3), F8, W6: Umstieg über Mitternacht (23:40–01:00 Ortszeit).
    static func c34() -> Fall {
        let doha = [fotoAm("HIA", "D1", "2026-02-10T20:40Z"), fotoAm("HIA", "D2", "2026-02-10T21:20Z"),
                    fotoAm("HIA", "D3", "2026-02-10T22:00Z")]
        let weg = herleitung("QA#1", "D1–D3 (3): Flughafen ja, 0,0 km, 1 h 20 min, 2 Ortsdaten", davor: dohaZuhause,
                             danach: "B01, 5252,3 km, 8 h: Flug S2 S4")
        return Fall(name: "C34", regeln: "P4-R5 (U3), F8, W6", eingabe: eingabe([reise("R1", doha + bangkok())]), pruefungen:
            jeAntwort(und(dohaUmstieg, reisetage("2026-02-10", "2026-02-20", 11)), herleitung: weg, abweichend: ["F8 b": dohaBereist]))
    }

    /// C35, C36: drei Fotos in Doha ab 10.2. 00:05 Ortszeit, das letzte zu `letztes`.
    static func dohaLang(_ letztes: String) -> [Foto] {
        [fotoAm("HIA", "D1", "2026-02-09T21:05Z"), fotoAm("HIA", "D2", "2026-02-10T08:00Z"), fotoAm("HIA", "D3", letztes)] + bangkok()
    }

    /// P4-R5 (U3): 23 h 50 min an einem Ortsdatum, unter F8 a und b ein Umstieg.
    static func c35() -> Fall {
        let weg = herleitung("QA#1", "D1–D3 (3): Flughafen ja, 0,0 km, 23 h 50 min, 1 Ortsdatum", davor: dohaZuhause,
                             danach: "B01, 5252,3 km, 9 h 5 min: Flug S2 S4")
        return Fall(name: "C35", regeln: "P4-R5 (U3)", eingabe: eingabe([reise("R1", dohaLang("2026-02-10T20:55Z"))]),
                    pruefungen: jeAntwort(und(dohaUmstieg, reisetage("2026-02-10", "2026-02-20", 11)), herleitung: weg))
    }

    /// P4-R5 (U3): 24 h 10 min über zwei Ortsdaten, unter F8 a und b kein Umstieg.
    static func c36() -> Fall {
        let weg = herleitung("QA#1", "D1–D3 (3): Flughafen ja, 0,0 km, 24 h 10 min, 2 Ortsdaten", davor: dohaZuhause,
                             danach: "B01, 5252,3 km, 8 h 45 min: Flug S2 S4")
        return Fall(name: "C36", regeln: "P4-R5 (U3)", eingabe: eingabe([reise("R1", dohaLang("2026-02-10T21:15Z"))]),
                    pruefungen: jeAntwort(und(dohaBereist, reisetage("2026-02-10", "2026-02-20", 11)), herleitung: weg))
    }
}
