import Foundation

// A159 T2, Fälle C19–C29 der Sollwert-Referenz: Startseite und Startpaket (Punkt 1), Anlegen und Unterbrechung (Punkt 12), Fortschritt (Punkt 14).
// Gemeinsam wie in `CountsReference+Cases.swift`. Ausgedachte Namen „Reise 1“, „Reise A“ … stehen für Reisen ohne Namen in REGEL.md.

extension CountsReference {
    // MARK: - Punkt 1

    /// C19: V1–V12 Reisen je 10 Fotos, offen; V13 „Häufiger Ort“ mit 10 Fotos, offen (HO zählt nicht); keine Alben.
    static func demo() -> Eingabe {
        var alleFotos: [Foto] = []
        var vorschlaege: [Vorschlag] = []
        for nummer in 1...12 {
            let teil = ids("r\(nummer)-", 1, 10)
            alleFotos += fotos(teil)
            vorschlaege.append(reise("V\(nummer)", "Reise \(nummer)", teil))
        }
        alleFotos += fotos(ids("g", 1, 10))
        vorschlaege.append(vorschlag("V13", "Häufiger Ort", .haeufigeOrte, ids("g", 1, 10)))
        return Eingabe(fotos: alleFotos, vorschlaege: vorschlaege)
    }

    /// P1-R1 bis R4 (Startseite der Demo, F-1)
    static func c19() -> Fall {
        Fall(name: "C19", regeln: "P1-R1–R4", eingabe: demo(), pruefungen: [
            Pruefung(name: "Empfehlung", soll: vereint(startseite(reisen: 12, ohneAlbum: 12, anderes: 1, offen: 13, startpaket: 10), [
                "Startseite.Zustand": "VORSCHLÄGE_BEREIT(13)"])),
        ])
    }

    /// P1-R4 bis R6, F3 (nach Anlegen, mit Auswahl und „Nicht jetzt“, F-2, F-31; C20b: neuer Lauf)
    static func c20() -> Fall {
        let schritte: [Schritt] = [.anlegen(["V1"], nil), .anlegen(["V2"], nil), .anlegen(["V3"], nil), .auswaehlen("V4"), .nichtJetzt("V5")]
        let eingabe = mitSchritten(demo(), schritte)
        let seite = vereint(startseite(reisen: 12, ohneAlbum: 8, anderes: 1, offen: 9, startpaket: 7), ["InDeinenAlben": "0", "Gratis.frei": "7"])
        let danach = mitSchritten(eingabe, [.neuerLauf])
        let seiteDanach = ["Startseite.ReisenOhneAlbum": "9", "Offen.gesamt": "10", "Startseite.Startpaket": "7", "Ring": "30/120"]
        return Fall(name: "C20", regeln: "P1-R4–R6, F3", eingabe: eingabe, pruefungen: [
            Pruefung(name: "F3 a", soll: vereint(seite, ["Ring": "30/120"])),
            Pruefung(name: "F3 b", antworten: mit(\.f3, .b), soll: vereint(seite, ["Ring": "30/110"])),
            Pruefung(name: "nach A1", eingabe: mitSchritten(demo(), Array(schritte.prefix(1))), soll: ["Offen.gesamt": "12"]),
            Pruefung(name: "nach A2", eingabe: mitSchritten(demo(), Array(schritte.prefix(2))), soll: ["Offen.gesamt": "11"]),
            Pruefung(name: "nach A3", eingabe: mitSchritten(demo(), Array(schritte.prefix(3))), soll: ["Offen.gesamt": "10"]),
            Pruefung(name: "C20b F3 a", eingabe: danach, soll: seiteDanach),
            Pruefung(name: "C20b F3 b", eingabe: danach, antworten: mit(\.f3, .b), soll: seiteDanach),
        ])
    }

    static func c21Eingabe(gratis: Int, gekauft: Bool) -> Eingabe {
        var alleFotos: [Foto] = []
        var vorschlaege: [Vorschlag] = []
        for nummer in 1...14 {
            let teil = ids("r\(nummer)-", 1, 5)
            alleFotos += fotos(teil)
            vorschlaege.append(reise("V\(nummer)", "Reise \(nummer)", teil))
        }
        for nummer in 1...2 {
            let teil = ids("g\(nummer)-", 1, 5)
            alleFotos += fotos(teil)
            vorschlaege.append(vorschlag("H\(nummer)", "Häufiger Ort \(nummer)", .haeufigeOrte, teil))
        }
        var eingabe = Eingabe(fotos: alleFotos, vorschlaege: vorschlaege)
        eingabe.einstellungen.gratis = gratis
        eingabe.einstellungen.gekauft = gekauft
        return eingabe
    }

    /// P1-R3 (A6) (Startpaket und freie Alben)
    static func c21() -> Fall {
        let alle = ["Startseite.Reisen": "14", "Startseite.ReisenOhneAlbum": "14", "Startseite.Anderes": "2", "Offen.gesamt": "16"]
        return Fall(name: "C21", regeln: "P1-R3 (A6)", eingabe: c21Eingabe(gratis: 0, gekauft: false), pruefungen: [
            Pruefung(name: "C21a frei 0", soll: vereint(alle, ["Startseite.Startpaket": "0"])),
            Pruefung(name: "C21b gekauft", eingabe: c21Eingabe(gratis: 0, gekauft: true), soll: vereint(alle, ["Startseite.Startpaket": "10"])),
            Pruefung(name: "C21c frei 3", eingabe: c21Eingabe(gratis: 3, gekauft: false), soll: vereint(alle, ["Startseite.Startpaket": "3"])),
        ])
    }

    // MARK: - Punkt 12

    /// C22: ein Auftrag mit V1–V4; V3 ergänzt „Sommer Kreta“ (wird ergänzt); V5 ist mit „Paris“ schon vollständig vorhanden.
    static func c22Eingabe(_ schritte: [Schritt]) -> Eingabe {
        let alle = ids("r", 1, 5) + ids("w", 1, 6) + ids("k", 1, 7) + ids("g", 1, 10) + ids("q", 1, 5)
        var eingabe = Eingabe(fotos: fotos(alle), vorschlaege: [
            reise("V1", "Rom, Mai 2024", ids("r", 1, 5)), reise("V2", "Wien, März 2025", ids("w", 1, 6)),
            reise("V3", "Kreta, Juli 2025", ids("k", 1, 7)), vorschlag("V4", "Englischer Garten", .haeufigeOrte, ids("g", 1, 10)),
            reise("V5", "Paris, Juni 2024", ids("q", 1, 5)),
        ], alben: [
            nutzerAlbum("N3", "Sommer Kreta", ids("k", 1, 4), fuer: "V3", .wirdErgaenzt),
            nutzerAlbum("N5", "Paris", ids("q", 1, 5), fuer: "V5", .schonVollstaendig),
        ], schritte: schritte)
        eingabe.einstellungen.zaehlend = [.reisen]
        return eingabe
    }

    static let c22Auftrag = Schritt.anlegen(["V1", "V2", "V3", "V4"], nil)

    /// P12-R1 bis R4, P1-R5 (Anlegen ohne Unterbrechung, F-33)
    static func c22() -> Fall {
        Fall(name: "C22", regeln: "P12-R1–R4, P1-R5", eingabe: c22Eingabe([c22Auftrag]), pruefungen: [
            Pruefung(name: "vorher", eingabe: c22Eingabe([]), soll: ["Ring": "9/23", "Offen.gesamt": "4"]),
            Pruefung(name: "nachher", soll: [
                "Plan.Alben": "4", "Plan.Ende": "FERTIG", "Plan.Fehler": "0", "V1.Zustand": "ANGELEGT (NEU)", "V2.Zustand": "ANGELEGT (NEU)",
                "V4.Zustand": "ANGELEGT (NEU)", "V3.Zustand": "ANGELEGT (ERGÄNZT)", "V5.Zustand": "SCHON_VORHANDEN", "Plan.fertig": "4 von 4",
                "Plan.NeueAlben": "3", "Plan.Ergänzt": "1", "Plan.Fotos": "24", "Ring": "23/23", "Offen.gesamt": "0", "Startseite.Reisen": "4",
                "Unsortiert.Leer": "ALLES_SORTIERT"]),
        ])
    }

    /// P12-R7, P5-R4 (Rückgängig eines Albums; C23b: der Nutzer lehnt die Frage von iOS ab)
    static func c23() -> Fall {
        Fall(name: "C23", regeln: "P12-R7, P5-R4", eingabe: c22Eingabe([c22Auftrag, .rueckgaengig("V1", bestaetigt: true)]), pruefungen: [
            Pruefung(name: "bestätigt", soll: vereint(jeFoto(ids("r", 1, 5), "ns"), [
                "V1.Album": keinAlbum, "V1.Zustand": "OFFEN", "Foto r1.Hinweis": "KEIN_ALBUM", "Ring": "18/23", "Startseite.Reisen": "4",
                "Startseite.ReisenOhneAlbum": "1", "Offen.gesamt": "1", "Startseite.Startpaket": "1"])),
            Pruefung(name: "C23b abgelehnt", eingabe: c22Eingabe([c22Auftrag, .rueckgaengig("V1", bestaetigt: false)]), soll: [
                "V1.Zustand": "ANGELEGT (NEU)", "Ring": "23/23", "Offen.gesamt": "0"]),
        ])
    }

    /// C24: 5 neue Reise-Alben, je 6 Fotos; nach A1 und A2 unterbrochen, A3 leer angelegt, A4 und A5 nicht begonnen.
    static func c24Eingabe(_ danach: [Schritt]) -> Eingabe {
        let buchstaben = ["a", "b", "c", "d", "e"]
        var eingabe = Eingabe(fotos: buchstaben.flatMap { fotos(ids($0, 1, 6)) }, vorschlaege: buchstaben.enumerated().map {
            reise("V\($0.offset + 1)", "Reise \($0.element.uppercased())", ids($0.element, 1, 6))
        })
        eingabe.einstellungen.zaehlend = [.reisen]
        eingabe.schritte = [.anlegen(["V1", "V2", "V3", "V4", "V5"], Unterbrechung(fertig: 2, leerAngelegt: true))] + danach
        return eingabe
    }

    /// P12-R2, R4, R5 (Unterbrechung mitten im Anlegen)
    static func c24() -> Fall {
        Fall(name: "C24", regeln: "P12-R2, R4, R5", eingabe: c24Eingabe([]), pruefungen: [
            Pruefung(name: "nach dem Neustart", soll: [
                "Plan.Ende": "UNTERBROCHEN", "V1.Zustand": "ANGELEGT (NEU)", "V2.Zustand": "ANGELEGT (NEU)", "V3.Zustand": "OFFEN",
                "V3.Album": leeresAlbum, "V3.Fehlen": "6", "V4.Zustand": "OFFEN", "V5.Zustand": "OFFEN", "Plan.fertig": "2 von 5",
                "Ring": "12/30", "Foto c1.Hinweis": "KEIN_ALBUM", "Offen.gesamt": "3"]),
        ])
    }

    /// P12-R5 (DEC Z37) („Rest anlegen“)
    static func c24a() -> Fall {
        Fall(name: "C24a", regeln: "P12-R5", eingabe: c24Eingabe([.restAnlegen]), pruefungen: [
            Pruefung(name: "Rest anlegen", soll: [
                "V3.Album": liste(ids("c", 1, 6)), "V4.AlbumZahl": "6", "V5.AlbumZahl": "6", "Plan.Ende": "FERTIG", "Plan.fertig": "5 von 5",
                "Plan.NeueAlben": "5", "Plan.Fotos": "30", "Ring": "30/30", "Offen.gesamt": "0"]),
        ])
    }

    /// P12-R7 („Alles zurücknehmen“, Frage von iOS bestätigt)
    static func c24b() -> Fall {
        Fall(name: "C24b", regeln: "P12-R7", eingabe: c24Eingabe([.allesZuruecknehmen(bestaetigt: true)]), pruefungen: [
            Pruefung(name: "Alles zurücknehmen", soll: [
                "V1.Album": keinAlbum, "V2.Album": keinAlbum, "V3.Album": keinAlbum, "V1.Zustand": "OFFEN", "V2.Zustand": "OFFEN",
                "V3.Zustand": "OFFEN", "V4.Zustand": "OFFEN", "V5.Zustand": "OFFEN", "Plan.fertig": "0 von 5", "Ring.sichtbar": "nein",
                "Startseite.Zustand": "VORSCHLÄGE_BEREIT(5)", "Offen.gesamt": "5", "Gratis.verbraucht": "0"]),
        ])
    }

    /// P12-R6, F6 („Nur Erledigtes behalten“)
    static func c24c() -> Fall {
        let alle = [
            "Plan.Ende": "BEENDET_GEWÄHLT", "Plan.Fehler": "0", "V1.Zustand": "ANGELEGT (NEU)", "V2.Zustand": "ANGELEGT (NEU)",
            "V3.Zustand": "OFFEN", "V4.Zustand": "OFFEN", "V5.Zustand": "OFFEN", "Plan.NeueAlben": "2", "Ring": "12/30", "Offen.gesamt": "3",
        ]
        return Fall(name: "C24c", regeln: "P12-R6, F6", eingabe: c24Eingabe([.nurErledigtesBehalten(entfernenBestaetigt: true)]), pruefungen: [
            Pruefung(name: "F6 a", antworten: mit(\.f6, .a), soll: vereint(alle, ["V3.Album": leeresAlbum, "Gratis.verbraucht": "3"])),
            Pruefung(name: "F6 b", antworten: mit(\.f6, .b), soll: vereint(alle, ["V3.Album": leeresAlbum, "Gratis.verbraucht": "2"])),
            Pruefung(name: "F6 c", soll: vereint(alle, ["V3.Album": keinAlbum, "Gratis.verbraucht": "2"])),
            Pruefung(name: "F6 c abgelehnt", eingabe: c24Eingabe([.nurErledigtesBehalten(entfernenBestaetigt: false)]),
                     soll: vereint(alle, ["V3.Album": leeresAlbum, "Gratis.verbraucht": "2"])),
        ])
    }

    // MARK: - Punkt 14

    /// C25: 3.000 Fotos; u1, u2 nur in iCloud und offline, ab Lauf 2 lesbar (C25b: u1 nie); `laeufe` beendete Läufe.
    static func c25Eingabe(u1: Int?, laeufe: Int) -> Eingabe {
        var eingabe = Eingabe(fotos: fotos(ids("f", 1, 2998)) + [Foto(id: "u1", lesbarAbLauf: u1), Foto(id: "u2", lesbarAbLauf: 2)])
        eingabe.schritte = Array(repeating: .neuerLauf, count: laeufe - 1)
        eingabe.fotoSchluessel = false
        return eingabe
    }

    /// P14-R1 bis R4 (3.000 Fotos, 2 nicht lesbar)
    static func c25() -> Fall {
        Fall(name: "C25", regeln: "P14-R1–R4", eingabe: c25Eingabe(u1: 2, laeufe: 1), pruefungen: [
            Pruefung(name: "nach Lauf 1", soll: [
                "Fortschritt.Gesamt": "3000", "Fortschritt.Zahl": "2998", "Fortschritt": "2998 von 3000", "Fortschritt.nichtLesbar": "2",
                "Analyse.alle": "nein", "Fortschritt.Prozent": "99"]),
            Pruefung(name: "nach Lauf 2", eingabe: c25Eingabe(u1: 2, laeufe: 2), soll: [
                "Fortschritt": "3000 von 3000", "Fortschritt.nichtLesbar": "0", "Analyse.alle": "ja"]),
            Pruefung(name: "C25b nach 3 neuen Versuchen", eingabe: c25Eingabe(u1: nil, laeufe: 4), soll: [
                "Fortschritt": "2999 von 3000", "Fortschritt.nichtLesbar": "1", "Analyse.alle": "nein"]),
        ])
    }

    /// P14-R1, R2, F7 (Momentaufnahme: Schritt 1 für alle 247 fertig, Schritt 2 für 60)
    static func c26() -> Fall {
        var eingabe = Eingabe(fotos: fotos(ids("f", 1, 247)))
        eingabe.analyse = Analyse(laeuft: true, schrittFertig: [247, 60])
        return Fall(name: "C26", regeln: "P14-R1, R2, F7", eingabe: eingabe, pruefungen: [
            Pruefung(name: "F7 a", soll: ["Fortschritt": "60 von 247", "Fortschritt.Balken": "60/247", "Analyse.alle": "nein"]),
            Pruefung(name: "F7 b", antworten: mit(\.f7, .b), soll: [
                "Fortschritt": "153 von 247", "Fortschritt.Balken": "153/247", "Analyse.alle": "nein"]),
        ])
    }

    /// P14-R3, R4, P5-R5 (alle Fotos nur in iCloud und offline)
    static func c27() -> Fall {
        let eingabe = Eingabe(fotos: ids("f", 1, 500).map { Foto(id: $0, lesbarAbLauf: nil) })
        return Fall(name: "C27", regeln: "P14-R3, R4, P5-R5", eingabe: eingabe, pruefungen: [
            Pruefung(name: "Empfehlung", soll: [
                "Fortschritt": "0 von 500", "Fortschritt.nichtLesbar": "500", "Analyse.alle": "nein",
                "Startseite.Zustand": "NOCH_NICHT_GEZÄHLT", "Unsortiert.Leer": "NOCH_NICHT_GEZÄHLT"]),
        ])
    }

    /// P5-R3, R4, R5, P14-R3 (10.000 Fotos, fast alles sortiert; gekauft)
    static func c28() -> Fall {
        var alleFotos: [Foto] = []
        var vorschlaege: [Vorschlag] = []
        var alben: [Album] = []
        for nummer in 1...200 {
            let teil = ids("t\(nummer)-", 1, 50)
            alleFotos += fotos(teil)
            vorschlaege.append(reise("V\(nummer)", "Reise \(nummer)", teil))
            if nummer < 200 { alben.append(album("A\(nummer)", "Reise \(nummer)", "V\(nummer)", teil)) }
        }
        var eingabe = Eingabe(fotos: alleFotos, vorschlaege: vorschlaege, alben: alben)
        eingabe.einstellungen.zaehlend = [.reisen]
        eingabe.einstellungen.gekauft = true
        eingabe.fotoSchluessel = false
        return Fall(name: "C28", regeln: "P5-R3, R4, R5, P14-R3", eingabe: eingabe, pruefungen: [
            Pruefung(name: "Empfehlung", soll: [
                "Ring": "9950/10000", "Ring.Prozent": "99", "Unsortiert.Offen": liste(ids("t200-", 1, 50)),
                "Unsortiert.Hinweise": "KEIN_ALBUM: 50", "Startseite.Zustand": "RING(9950/10000)", "Unsortiert.Leer": keinWert,
                "Startseite.Reisen": "200", "Startseite.ReisenOhneAlbum": "1", "Offen.gesamt": "1", "Startseite.Startpaket": "1",
                "Fortschritt": "10000 von 10000", "Analyse.alle": "ja"]),
        ])
    }

    /// P14-R3, F8 (Labels nachholen: „Themen“ neu an, 200 von 247 Fotos ohne Labels; der Ring wird neu gezählt)
    static func c29() -> Fall {
        var eingabe = Eingabe(fotos: fotos(ids("f", 1, 247)))
        eingabe.einstellungen.an.insert(.themen)
        eingabe.analyse.labelsFehlen = 200
        eingabe.analyse.zaehlungRuhig = false
        return Fall(name: "C29", regeln: "P14-R3, F8", eingabe: eingabe, pruefungen: [
            Pruefung(name: "F8 a", soll: ["Analyse.alle": "ja", "LabelsFehlen": "200"]),
            Pruefung(name: "F8 b", antworten: mit(\.f8, .b), soll: ["Analyse.alle": "nein", "Fortschritt": "47 von 247"]),
        ])
    }
}
