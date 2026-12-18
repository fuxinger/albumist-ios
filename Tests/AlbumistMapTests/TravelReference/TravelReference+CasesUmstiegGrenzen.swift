import Foundation

// A159 T1, Fälle zu P4-R5 „Reiner Umstieg“ (neu), Teil 2: C37–C51 aus P4-R5-NEU.md Abschnitt 5, vor allem die Grenzfälle je
// gewählter Grenze: U2 5 km (C38/C39), S3 173,08 km (C41/C42), S2 Landweg (C43/C44), S4 300 km (C45/C46), S1 (C48/C48b);
// dazu Abflug und Ankunft im Ausland (C49, C50) und zwei Aufenthalte in einem Land (C51). Gemeinsames wie in Teil 1
// (`TravelReference+CasesUmstieg.swift`).

extension TravelReference {
    /// P4-R5 (U1, U2, A15): Stadtbesuch im langen Umstieg; beide Seiten Flug-Seiten, aber Altstadt und 7,7 km.
    static func c37() -> Fall {
        let fotos = [fotoAm("HIA", "D1", "2026-02-10T03:30Z"), fotoAm("HIA", "D2", "2026-02-10T03:45Z"),
                     fotoAm("SOUQ", "Q1", "2026-02-10T06:00Z"), fotoAm("SOUQ", "Q2", "2026-02-10T06:30Z"),
                     fotoAm("SOUQ", "Q3", "2026-02-10T07:00Z"), fotoAm("HIA", "D3", "2026-02-10T12:30Z")]
            + reiheAm("BKK", "B", 30, "2026-02-11T03:00Z", "2026-02-20T12:00Z")
        let weg = herleitung("QA#1", "D1–D3 (6): Flughafen nein, 7,7 km, 9 h, 1 Ortsdatum", davor: dohaZuhause,
                             danach: "B01, 5252,3 km, 14 h 30 min: Flug S2 S4")
        return Fall(name: "C37", regeln: "P4-R5 (U1, U2, A15)", eingabe: eingabe([reise("R1", fotos)]),
                    pruefungen: jeAntwort(und(dohaBereist, reisetage("2026-02-10", "2026-02-20", 11)), herleitung: weg))
    }

    /// C38, C39: das erste Foto am Prüfpunkt `dritter`, dann zwei Fotos am Flughafen Doha. X1 steht vor D1, damit der Fall
    /// nur U2 prüft: Ein Foto 30 Minuten nach dem Gate vor dem Langstreckenflug nimmt die App als mögliches Fensterfoto
    /// (eigene Erkennung von Fotos aus dem Flugzeug, P4-R6), die Referenz bekommt „Flugzeug nein“ als Eingabe (Bau 17.12.).
    static func zweiPunkte(_ dritter: String) -> [Foto] {
        [fotoAm(dritter, "X1", "2026-02-10T17:30Z"), fotoAm("HIA", "D1", "2026-02-10T18:00Z"), fotoAm("HIA", "D2", "2026-02-10T18:30Z")]
            + bangkok()
    }

    /// P4-R5 (U2, A15): 4,9 km sind ein Ort.
    static func c38() -> Fall {
        let weg = herleitung("QA#1", "X1–D2 (3): Flughafen ja, 4,9 km, 1 h, 1 Ortsdatum", davor: "Zuhause, 4304,0 km: Flug S3")
        return Fall(name: "C38", regeln: "P4-R5 (U2, A15)", eingabe: eingabe([reise("R1", zweiPunkte("X49"))]),
                    pruefungen: jeAntwort(und(dohaUmstieg, reisetage("2026-02-10", "2026-02-20", 11)), herleitung: weg))
    }

    /// P4-R5 (U2, A15): 5,1 km sind zwei Orte.
    static func c39() -> Fall {
        let weg = herleitung("QA#1", "X1–D2 (3): Flughafen ja, 5,1 km, 1 h, 1 Ortsdatum", davor: "Zuhause, 4303,9 km: Flug S3")
        return Fall(name: "C39", regeln: "P4-R5 (U2, A15)", eingabe: eingabe([reise("R1", zweiPunkte("X51"))]),
                    pruefungen: jeAntwort(und(dohaBereist, reisetage("2026-02-10", "2026-02-20", 11)), herleitung: weg))
    }

    /// P4-R5 (U2, A15), P4-R7: zwei Flughäfen in London (39,9 km); London und Crawley je 2 Fotos < MIN, keine Stadt.
    static func c40() -> Fall {
        let fotos = [fotoAm("LHR", "L1", "2026-06-10T08:00Z"), fotoAm("LHR", "L2", "2026-06-10T08:20Z"),
                     fotoAm("LGW", "W1", "2026-06-10T11:00Z"), fotoAm("LGW", "W2", "2026-06-10T11:30Z")]
            + reiheAm("LIS", "P", 20, "2026-06-10T16:00Z", "2026-06-15T18:00Z")
        let weg = herleitung("GB#1", "L1–W2 (4): Flughafen ja, 39,9 km, 3 h 30 min, 1 Ortsdatum")
        let soll = und(werte("GB,PT", "", "PT/Lissabon", "2/195", "2"), reisetage("2026-06-10", "2026-06-15", 6))
        return Fall(name: "C40", regeln: "P4-R5 (U2, A15), P4-R7", eingabe: eingabe([reise("R1", fotos)]),
                    pruefungen: jeAntwort(soll, herleitung: weg))
    }

    // MARK: - Zuhause nah und weit (C41, C42)

    static let bozenBereist = werte("ES,IT", "", "ES/Palma,IT/Bozen", "2/195", "2")
    static let bozenUmstieg = werte("ES", "IT", "ES/Palma", "1/195", "1")
    static let bozenAmFlughafen = "Z1–Z3 (3): Flughafen ja, 0,0 km, 45 min, 1 Ortsdatum"
    static let bozenNachPalma = "P01, 1040,2 km, 3 h 15 min: Flug S2 S4"

    /// Abflug in Bozen (4.7. 08:00–08:45 Ortszeit), danach Palma.
    static func bozenPalma() -> [Foto] {
        [fotoAm("BZO", "Z1", "2026-07-04T06:00Z"), fotoAm("BZO", "Z2", "2026-07-04T06:20Z"), fotoAm("BZO", "Z3", "2026-07-04T06:45Z")]
            + reiheAm("PMI", "P", 15, "2026-07-04T10:00Z", "2026-07-10T17:00Z")
    }

    /// P4-R5 (S3, A12), F11: Zuhause 172,0 km vom Abflughafen: Landseite.
    static func c41() -> Fall {
        let weg = herleitung("IT#1", bozenAmFlughafen, davor: "Zuhause, 172,0 km: Land", danach: bozenNachPalma)
        return Fall(name: "C41", regeln: "P4-R5 (S3, A12), F11", eingabe: eingabe([reise("R1", bozenPalma())], zuhause: [zuhauseAm("H172")]),
                    pruefungen: jeAntwort(und(bozenBereist, reisetage("2026-07-04", "2026-07-10", 7)), herleitung: weg,
                                          abweichend: ["F11 b": bozenUmstieg]))
    }

    /// P4-R5 (S3, A12): Zuhause 174,0 km vom Abflughafen: Flug-Seite (C42b: Tipp auf IT).
    static func c42() -> Fall {
        let teile = [reise("R1", bozenPalma())], zuhause = [zuhauseAm("H174")]
        let weg = herleitung("IT#1", bozenAmFlughafen, davor: "Zuhause, 174,0 km: Flug S3", danach: bozenNachPalma)
        return Fall(name: "C42", regeln: "P4-R5 (S3, A12)", eingabe: eingabe(teile, zuhause: zuhause), pruefungen:
            jeAntwort(und(bozenUmstieg, reisetage("2026-07-04", "2026-07-10", 7)), herleitung: weg)
            + [Pruefung(name: "C42b Tipp IT", eingabe: eingabe(teile, zuhause: zuhause, umstiege: ["IT"]), soll: bozenBereist)])
    }

    // MARK: - Zürich (C43–C46, C48)

    static let zuerichAmFlughafen = "Z1–Z3 (3): Flughafen ja, 0,0 km, 30 min, 1 Ortsdatum"
    static let zuerichUmstieg = werte("IT", "CH", "IT/Mailand", "1/195", "1")

    /// C43, C44: Flughafen Zürich (15.9. 10:00–10:30 Ortszeit), ein Foto in Linate zu `linate`, dann Mailand.
    static func zuerichLinate(_ linate: String) -> [Foto] {
        [fotoAm("ZRH", "Z1", "2026-09-15T08:00Z"), fotoAm("ZRH", "Z2", "2026-09-15T08:15Z"), fotoAm("ZRH", "Z3", "2026-09-15T08:30Z"),
         fotoAm("LIN", "L1", linate)] + reiheAm("MIL", "M", 10, "2026-09-15T12:00Z", "2026-09-17T17:00Z")
    }

    /// P4-R5 (S2, A11): 53 Minuten bis Linate, schneller als der Landweg (55,3 min).
    static func c43() -> Fall {
        let weg = herleitung("CH#1", zuerichAmFlughafen, davor: "Zuhause, 237,9 km: Flug S3", danach: "L1, 230,6 km, 53 min: Flug S2")
        return Fall(name: "C43", regeln: "P4-R5 (S2, A11)", eingabe: eingabe([reise("R1", zuerichLinate("2026-09-15T09:23Z"))]),
                    pruefungen: jeAntwort(und(zuerichUmstieg, reisetage("2026-09-15", "2026-09-17", 3)), herleitung: weg))
    }

    /// P4-R5 (S2, A11), F11: 58 Minuten bis Linate, über Land gerade noch möglich: Landseite.
    static func c44() -> Fall {
        let weg = herleitung("CH#1", zuerichAmFlughafen, davor: "Zuhause, 237,9 km: Flug S3", danach: "L1, 230,6 km, 58 min: Land")
        let soll = und(werte("CH,IT", "", "CH/Kloten,IT/Mailand", "2/195", "2"), reisetage("2026-09-15", "2026-09-17", 3))
        return Fall(name: "C44", regeln: "P4-R5 (S2, A11), F11", eingabe: eingabe([reise("R1", zuerichLinate("2026-09-15T09:28Z"))]),
                    pruefungen: jeAntwort(soll, herleitung: weg, abweichend: ["F11 b": zuerichUmstieg]))
    }

    static let zuerichNachNewYork = "Y01, 6320,7 km, 11 h 20 min: Flug S2 S4"
    static let ueberZuerichUmstieg = werte("IT,US", "CH", "IT/Novi Ligure,US/New York", "2/195", "2")

    /// C45, C46: 5 Fotos am Prüfpunkt `davor` (20.9.), Flughafen Zürich (21.9. 08:00–08:40 Ortszeit), New York.
    static func ueberZuerich(_ davor: String) -> [Foto] {
        reiheAm(davor, "N", 5, "2026-09-20T08:00Z", "2026-09-20T17:00Z")
            + [fotoAm("ZRH", "Z1", "2026-09-21T06:00Z"), fotoAm("ZRH", "Z2", "2026-09-21T06:20Z"), fotoAm("ZRH", "Z3", "2026-09-21T06:40Z")]
            + reiheAm("NYC", "Y", 20, "2026-09-21T18:00Z", "2026-09-26T22:00Z")
    }

    /// P4-R5 (S4, A13), F11: Ort davor 298,0 km nach 13 Stunden: weder S2 noch S4.
    static func c45() -> Fall {
        let weg = herleitung("CH#1", "Z1–Z3 (3): Flughafen ja, 0,0 km, 40 min, 1 Ortsdatum", davor: "N05, 298,0 km, 13 h: Land",
                             danach: zuerichNachNewYork)
        let soll = und(werte("CH,IT,US", "", "CH/Kloten,IT/Novi Ligure,US/New York", "3/195", "3"), reisetage("2026-09-20", "2026-09-26", 7))
        return Fall(name: "C45", regeln: "P4-R5 (S4, A13), F11", eingabe: eingabe([reise("R1", ueberZuerich("P298"))]),
                    pruefungen: jeAntwort(soll, herleitung: weg, abweichend: ["F11 b": ueberZuerichUmstieg]))
    }

    /// P4-R5 (S4, A13): Ort davor 302,0 km: S4.
    static func c46() -> Fall {
        let weg = herleitung("CH#1", "Z1–Z3 (3): Flughafen ja, 0,0 km, 40 min, 1 Ortsdatum", davor: "N05, 302,0 km, 13 h: Flug S4",
                             danach: zuerichNachNewYork)
        return Fall(name: "C46", regeln: "P4-R5 (S4, A13)", eingabe: eingabe([reise("R1", ueberZuerich("P302"))]),
                    pruefungen: jeAntwort(und(ueberZuerichUmstieg, reisetage("2026-09-20", "2026-09-26", 7)), herleitung: weg))
    }

    /// P4-R5 (S4, A13): Heimweg mit Nacht davor; abends Athen, morgens Flughafen Wien, danach nach Hause.
    static func c47() -> Fall {
        let fotos = reiheAm("ATH", "A", 15, "2026-06-20T07:00Z", "2026-06-24T17:00Z")
            + [fotoAm("VIE", "V1", "2026-06-25T06:00Z"), fotoAm("VIE", "V2", "2026-06-25T06:20Z"), fotoAm("VIE", "V3", "2026-06-25T06:50Z")]
        let weg = herleitung("AT#1", "V1–V3 (3): Flughafen ja, 0,0 km, 50 min, 1 Ortsdatum", davor: "A15, 1266,0 km, 13 h: Flug S4",
                             danach: "Zuhause, 370,6 km: Flug S3")
        return Fall(name: "C47", regeln: "P4-R5 (S4, A13)", eingabe: eingabe([reise("R1", fotos)]), pruefungen:
            jeAntwort(und(werte("GR", "AT", "GR/Athen", "1/195", "1"), reisetage("2026-06-20", "2026-06-25", 6)), herleitung: weg))
    }

    /// C48, C48b: Mailand, mit `flugzeug` das Foto F1 aus dem Flugzeug über den Alpen, Flughafen Zürich, New York.
    static func mailandZuerich(flugzeug: Bool) -> [Foto] {
        reiheAm("MIL", "M", 10, "2026-10-03T08:00Z", "2026-10-04T17:00Z")
            + (flugzeug ? [fotoAm("ALPS", "F1", "2026-10-05T05:10Z", flugzeug: true)] : [])
            + [fotoAm("ZRH", "Z1", "2026-10-05T05:40Z"), fotoAm("ZRH", "Z2", "2026-10-05T06:00Z"), fotoAm("ZRH", "Z3", "2026-10-05T06:30Z")]
            + reiheAm("NYC", "Y", 20, "2026-10-05T18:00Z", "2026-10-10T22:00Z")
    }

    static let mailandZuerichUmstieg = werte("IT,US", "CH", "IT/Mailand,US/New York", "2/195", "2")

    /// P4-R5 (S1, A14), P4-R6: Das Foto aus dem Flugzeug belegt die Seite davor; es macht kein Land (F10 a und b gleich).
    static func c48() -> Fall {
        let soll = und(mailandZuerichUmstieg, reisetage("2026-10-03", "2026-10-10", 8))
        let weg = herleitung("CH#1", "Z1–Z3 (3): Flughafen ja, 0,0 km, 50 min, 1 Ortsdatum", davor: "M10, 227,0 km, 12 h 40 min: Flug S1",
                             danach: "Y01, 6320,7 km, 11 h 30 min: Flug S2 S4")
        return Fall(name: "C48", regeln: "P4-R5 (S1, A14), P4-R6", eingabe: eingabe([reise("R1", mailandZuerich(flugzeug: true))]),
                    pruefungen: jeAntwort(soll, herleitung: weg) + [Pruefung(name: "F10 b", antworten: mit(\.f10, .b), soll: soll)])
    }

    /// P4-R5 (A14), F11: wie C48 ohne das Foto aus dem Flugzeug: Mailand 227,0 km nach 12 h 40 min ist eine Landseite.
    static func c48b() -> Fall {
        let soll = und(werte("CH,IT,US", "", "CH/Kloten,IT/Mailand,US/New York", "3/195", "3"), reisetage("2026-10-03", "2026-10-10", 8))
        let weg = herleitung("CH#1", "Z1–Z3 (3): Flughafen ja, 0,0 km, 50 min, 1 Ortsdatum", davor: "M10, 227,0 km, 12 h 40 min: Land",
                             danach: "Y01, 6320,7 km, 11 h 30 min: Flug S2 S4")
        return Fall(name: "C48b", regeln: "P4-R5 (A14), F11", eingabe: eingabe([reise("R1", mailandZuerich(flugzeug: false))]),
                    pruefungen: jeAntwort(soll, herleitung: weg, abweichend: ["F11 b": mailandZuerichUmstieg]))
    }

    // MARK: - Abflug und Ankunft im Ausland (C49, C50), zwei Aufenthalte (C51)

    /// P4-R5 (U4), F11, W7: Abflug in Salzburg, 113,0 km von zu Hause: Landseite.
    static func c49() -> Fall {
        let fotos = [fotoAm("SZG", "A1", "2026-07-01T05:00Z"), fotoAm("SZG", "A2", "2026-07-01T05:20Z"),
                     fotoAm("SZG", "A3", "2026-07-01T05:40Z")] + reiheAm("PMI", "P", 15, "2026-07-01T09:00Z", "2026-07-07T17:00Z")
        let weg = herleitung("AT#1", "A1–A3 (3): Flughafen ja, 0,0 km, 40 min, 1 Ortsdatum", davor: "Zuhause, 113,0 km: Land")
        let soll = und(werte("AT,ES", "", "AT/Salzburg,ES/Palma", "2/195", "2"), reisetage("2026-07-01", "2026-07-07", 7))
        return Fall(name: "C49", regeln: "P4-R5 (U4), F11, W7", eingabe: eingabe([reise("R1", fotos)]), pruefungen:
            jeAntwort(soll, herleitung: weg, abweichend: ["F11 b": werte("ES", "AT", "ES/Palma", "1/195", "1")]))
    }

    /// P4-R5 (U4), F11, W7: Ankunft am Euroairport (französischer Teil), danach Basel 5,5 km nach 45 min: Landseite.
    static func c50() -> Fall {
        let fotos = [fotoAm("BSL-F", "E1", "2026-08-14T07:30Z"), fotoAm("BSL-F", "E2", "2026-08-14T07:45Z"),
                     fotoAm("BSL-F", "E3", "2026-08-14T08:00Z")] + reiheAm("BAS", "B", 10, "2026-08-14T08:45Z", "2026-08-16T16:00Z")
        let weg = herleitung("FR#1", "E1–E3 (3): Flughafen ja, 0,0 km, 30 min, 1 Ortsdatum", davor: "Zuhause, 307,8 km: Flug S3",
                             danach: "B01, 5,5 km, 45 min: Land")
        let soll = und(werte("CH,FR", "", "CH/Basel,FR/Saint-Louis", "2/195", "2"), reisetage("2026-08-14", "2026-08-16", 3))
        return Fall(name: "C50", regeln: "P4-R5 (U4), F11, W7", eingabe: eingabe([reise("R1", fotos)]), pruefungen:
            jeAntwort(soll, herleitung: weg, abweichend: ["F11 b": werte("CH", "FR", "CH/Basel", "1/195", "1")]))
    }

    /// P4-R5 (A9): Umstieg in Doha auf dem Hinweg, Halt in der Altstadt (33 h) zurück: QA zählt mit allen 11 Fotos.
    static func c51() -> Fall {
        let fotos = dohaC4() + reiheAm("BKK", "B", 25, "2026-02-11T06:00Z", "2026-02-18T12:00Z")
            + reiheAm("SOUQ", "Q", 8, "2026-02-19T06:00Z", "2026-02-20T15:00Z")
        let weg = und(herleitung("QA#1", "D1–D3 (3): Flughafen ja, 0,0 km, 1 h 30 min, 1 Ortsdatum", davor: dohaZuhause,
                                 danach: "B01, 5252,3 km, 10 h 30 min: Flug S2 S4"),
                      herleitung("QA#2", "Q01–Q08 (8): Flughafen nein, 0,0 km, 33 h, 2 Ortsdaten"))
        return Fall(name: "C51", regeln: "P4-R5 (A9)", eingabe: eingabe([reise("R1", fotos)]),
                    pruefungen: jeAntwort(und(dohaBereist, reisetage("2026-02-10", "2026-02-20", 11)), herleitung: weg))
    }
}
