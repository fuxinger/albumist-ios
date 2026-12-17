import Foundation

// A159 T2, Fälle C12–C18 der Sollwert-Referenz zu „Vielleicht passend“ (Punkt 11): nie von selbst, Tipps (F4), Album schon da (F5).
// Gemeinsam wie in `CountsReference+Cases.swift`; hier zählt nur „Reisen“. Die Vielleicht-Fotos k1–k6 haben keinen Ort.

extension CountsReference {
    /// Mehrere Sollwert-Tabellen zu einer; bei gleichem Schlüssel gilt die erste.
    static func vereint(_ teile: [String: String]...) -> [String: String] {
        teile.reduce(into: [:]) { summe, teil in summe.merge(teil) { erster, _ in erster } }
    }

    static func mitSchritten(_ eingabe: Eingabe, _ schritte: [Schritt]) -> Eingabe {
        var kopie = eingabe
        kopie.schritte += schritte
        return kopie
    }

    /// C12: V1 R „Kreta, Juli 2025“, sicher p1–p8, vielleicht k1, k2 (10.7.), k3, k4, k5 (11.7.), k6 (12.7.).
    static func kreta() -> Eingabe {
        let tage = ["k1": "2025-07-10", "k2": "2025-07-10", "k3": "2025-07-11", "k4": "2025-07-11", "k5": "2025-07-11", "k6": "2025-07-12"]
        let vielleicht = ids("k", 1, 6).map { VielleichtFoto(id: $0, tag: tage[$0] ?? "") }
        var eingabe = Eingabe(fotos: fotos(ids("p", 1, 8)) + fotos(ids("k", 1, 6), ort: false),
                              vorschlaege: [reise("V1", "Kreta, Juli 2025", ids("p", 1, 8), vielleicht: vielleicht)])
        eingabe.einstellungen.zaehlend = [.reisen]
        return eingabe
    }

    static func albumListe(_ vielleicht: [String]) -> String {
        liste(ids("p", 1, 8) + vielleicht)
    }

    /// P11-R1, R2, R5 (nie von selbst; „1 Album anlegen“ ist hier derselbe Schritt wie „Anlegen“ an der Reise)
    static func c12() -> Fall {
        let vorher = kreta()
        let nachher = vereint(jeFoto(ids("k", 1, 6), "nm"), [
            "V1.Album": albumListe([]), "Ring": "8/8", "Unsortiert.Leer": "ALLES_SORTIERT", "Plan.Fotos": "8", "Offen.gesamt": "0"])
        return Fall(name: "C12", regeln: "P11-R1, R2, R5", eingabe: mitSchritten(vorher, [.anlegen(["V1"], nil)]), pruefungen: [
            Pruefung(name: "vorher", eingabe: vorher, soll: vereint(jeFoto(ids("k", 1, 6), "nm"), [
                "V1.Fotos": "8", "V1.Vielleicht": "6", "V1.genommenZahl": "0", "Startseite.Zustand": "VORSCHLÄGE_BEREIT(1)",
                "Startseite.Startpaket": "1"])),
            Pruefung(name: "Anlegen an der Reise", soll: nachher),
            Pruefung(name: "Startpaket", eingabe: mitSchritten(vorher, [.startpaketAnlegen]), soll: nachher),
            Pruefung(name: "Rest anlegen", eingabe: mitSchritten(vorher, [
                .anlegen(["V1"], Unterbrechung(fertig: 0, leerAngelegt: false)), .restAnlegen]), soll: nachher),
        ])
    }

    /// P11-R3, R4, R5 (Tipp auf einen Tag)
    static func c13() -> Fall {
        let tipp = mitSchritten(kreta(), [.tippeTag("V1", "2025-07-11")])
        return Fall(name: "C13", regeln: "P11-R3, R4, R5", eingabe: mitSchritten(tipp, [.anlegen(["V1"], nil)]), pruefungen: [
            Pruefung(name: "nach dem Tipp", eingabe: tipp, soll: vereint(
                jeFoto(["k3", "k4", "k5"], "ns"), jeFoto(["k1", "k2", "k6"], "nm"), jeFoto(ids("p", 1, 8), "ns"), [
                    "V1.genommen": "k3,k4,k5", "V1.Fotos": "11", "V1.Vielleicht": "6", "Y": "11", "X": "0",
                    "Startseite.Zustand": "VORSCHLÄGE_BEREIT(1)"])),
            Pruefung(name: "nach Anlegen", soll: ["V1.Album": albumListe(["k3", "k4", "k5"]), "Ring": "11/11", "Plan.Fotos": "11"]),
        ])
    }

    /// P11-R3, R5 (Tipp auf ein Bild nimmt heraus)
    static func c14() -> Fall {
        let eingabe = mitSchritten(kreta(), [.tippeTag("V1", "2025-07-11"), .tippeBild("V1", "k4"), .anlegen(["V1"], nil)])
        return Fall(name: "C14", regeln: "P11-R3, R5", eingabe: eingabe, pruefungen: [
            Pruefung(name: "Empfehlung", soll: [
                "V1.genommen": "k3,k5", "V1.Fotos": "10", "Foto k4.Stand": "nm", "V1.Album": albumListe(["k3", "k5"]), "Ring": "10/10"]),
        ])
    }

    /// P11-R3, F4 (weitere Tipps; wie C14 vor dem Anlegen, genommen {k3, k5})
    static func c15() -> Fall {
        let erstens = mitSchritten(kreta(), [.tippeTag("V1", "2025-07-11"), .tippeBild("V1", "k4"), .tippeTag("V1", "2025-07-11")])
        let zweitens = mitSchritten(erstens, [.tippeTag("V1", "2025-07-11")])
        let drittens = mitSchritten(zweitens, [.tippeBild("V1", "k1")])
        let wortlich = mit(\.f4, .b)
        return Fall(name: "C15", regeln: "P11-R3, F4", eingabe: drittens, pruefungen: [
            Pruefung(name: "F4 a (iii)", soll: ["V1.genommen": "k1", "V1.Fotos": "9"]),
            Pruefung(name: "F4 b (iii)", antworten: wortlich, soll: [
                "V1.genommen": "k3,k4,k5", "V1.Betrachter": "k1", "Foto k1.Stand": "nm", "V1.Fotos": "11"]),
            Pruefung(name: "F4 a (i)", eingabe: erstens, soll: ["V1.genommen": "k3,k4,k5"]),
            Pruefung(name: "F4 b (i)", eingabe: erstens, antworten: wortlich, soll: ["V1.genommen": "k3,k4,k5"]),
            Pruefung(name: "F4 a (ii)", eingabe: zweitens, soll: ["V1.genommen": ""]),
            Pruefung(name: "F4 b (ii)", eingabe: zweitens, antworten: wortlich, soll: ["V1.genommen": "k3,k4,k5"]),
        ])
    }

    /// P11-R4, F5 (Album schon da, dann Tipp auf Tag 10.7.)
    static func c16() -> Fall {
        let eingabe = mitSchritten(kreta(), [.anlegen(["V1"], nil), .tippeTag("V1", "2025-07-10")])
        return Fall(name: "C16", regeln: "P11-R4, F5", eingabe: eingabe, pruefungen: [
            Pruefung(name: "F5 a", soll: [
                "V1.Album": albumListe(["k1", "k2"]), "V1.RueckgaengigSichtbar": "ja", "Ring": "10/10", "Offen.gesamt": "0"]),
            Pruefung(name: "F5 a nach Rückgängig", eingabe: mitSchritten(eingabe, [.rueckgaengigTipp]), soll: vereint(
                jeFoto(["k1", "k2"], "nm"), ["V1.Album": albumListe([]), "V1.genommen": "", "Ring": "8/8"])),
            Pruefung(name: "F5 b", antworten: mit(\.f5, .b), soll: vereint(jeFoto(["k1", "k2"], "ns"), [
                "V1.genommen": "k1,k2", "V1.Album": albumListe([]), "Ring": "8/10", "V1.offen": "ja", "V1.Fehlen": "2",
                "Offen.gesamt": "1"])),
        ])
    }

    /// P11-R6, P1-R2, R4 (zweiter Lauf direkt danach; V2 „Nicht jetzt“ kommt wieder, B11 R20)
    static func c17() -> Fall {
        var vorher = mitSchritten(kreta(), [.tippeTag("V1", "2025-07-11"), .anlegen(["V1"], nil)])
        vorher.fotos += fotos(ids("g", 1, 10))
        var garten = vorschlag("V2", "Häufiger Ort: Englischer Garten", .haeufigeOrte, ids("g", 1, 10))
        garten.stand = .nichtJetzt
        vorher.vorschlaege.append(garten)
        return Fall(name: "C17", regeln: "P11-R6, P1-R2, R4", eingabe: mitSchritten(vorher, [.neuerLauf]), pruefungen: [
            Pruefung(name: "vorher", eingabe: vorher, soll: vereint(startseite(reisen: 1, ohneAlbum: 0, anderes: 0, offen: 0, startpaket: 0), [
                "Ring": "11/11", "Unsortiert.Leer": "ALLES_SORTIERT", "Fortschritt": "24 von 24"])),
            Pruefung(name: "nach dem neuen Lauf", soll: [
                "V1.genommen": "k3,k4,k5", "V1.Album": albumListe(["k3", "k4", "k5"]), "Ring": "11/11", "Startseite.Reisen": "1",
                "Startseite.Anderes": "1", "Offen.gesamt": "1", "Startseite.Startpaket": "1", "Fortschritt": "24 von 24",
                "Analyse.alle": "ja"]),
        ])
    }

    /// P11-R3 bis R5 (10.000 Vielleicht-Fotos; je Tag 1.000, 1.–10.4.)
    static func c18() -> Fall {
        let vielleicht = (1...10_000).map { nummer in
            let tag = (nummer - 1) / 1000 + 1
            return VielleichtFoto(id: "m\(nummer)", tag: "2025-04-\(tag < 10 ? "0" : "")\(tag)")
        }
        var eingabe = Eingabe(fotos: fotos(ids("s", 1, 4000)) + fotos(ids("m", 1, 10_000), ort: false),
                              vorschlaege: [reise("V1", "Japan, April 2025", ids("s", 1, 4000), vielleicht: vielleicht)],
                              schritte: [.tippeTag("V1", "2025-04-03"), .tippeTag("V1", "2025-04-07"), .tippeBild("V1", "m6001"),
                                         .anlegen(["V1"], nil)])
        eingabe.einstellungen.zaehlend = [.reisen]
        eingabe.fotoSchluessel = false
        return Fall(name: "C18", regeln: "P11-R3–R5", eingabe: eingabe, pruefungen: [
            Pruefung(name: "Empfehlung", soll: [
                "V1.Vielleicht": "10000", "V1.genommenZahl": "1999", "V1.Fotos": "5999", "V1.AlbumZahl": "5999", "Ring": "5999/5999",
                "nm": "8001", "nm.ohne Ort": "8001", "Fortschritt": "14000 von 14000", "Unsortiert.Leer": "ALLES_SORTIERT"]),
        ])
    }
}
