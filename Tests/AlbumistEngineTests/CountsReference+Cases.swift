import Foundation

// A159 T2, Fälle C1–C11 der Sollwert-Referenz (sortiert, „Offen“, Startseite, leere Mediathek) mit Sollwerten je Antwort, dazu die Bausteine.
// Gemeinsam (REGEL.md Abschnitt 5): Zuhause München; an R, LO (Länder als Ordner, Städte-Alben an), HO; zählend R und LO; Gratis 10
// minus die Alben von Albumist; nicht gekauft; jeder Vorschlag geeignet; alle Fotos lesbar, Analyse fertig, Zählung ruhig; Antworten
// nach Empfehlung. `heute` = Kontrolle nach der alten Regel B11 (`kontrolleHeute`), kein Sollwert. Schlüssel: `CountsReference.flach`.
// C12–C18 stehen in `CountsReference+CasesVielleicht.swift`, C19–C29 in `CountsReference+CasesPlan.swift` (nur wegen der Dateilänge aufgeteilt).

extension CountsReference {
    struct Pruefung: Sendable {
        var name: String
        /// eigene Eingabe (z. B. vor einem Schritt oder eine Variante); sonst die des Falls
        var eingabe: Eingabe?
        var antworten = Antworten.empfehlung
        var soll: [String: String]
        var heute: [String: String] = [:]
    }

    struct Fall: Sendable {
        var name: String
        /// Regeln aus REGEL.md, die der Fall prüft
        var regeln: String
        var eingabe: Eingabe
        var pruefungen: [Pruefung]
    }

    static let faelle: [Fall] = [
        c1(), c2(), c3(), c4(), c5(), c6(), c7(), c8(), c9(), c10(), c11(), c12(), c13(), c14(), c15(), c16(), c17(), c18(),
        c19(), c20(), c21(), c22(), c23(), c24(), c24a(), c24b(), c24c(), c25(), c26(), c27(), c28(), c29(),
    ]

    // MARK: - Bausteine

    static func ids(_ praefix: String, _ von: Int, _ bis: Int) -> [String] {
        (von...bis).map { "\(praefix)\($0)" }
    }

    static func fotos(_ ids: [String], ort: Bool = true, zuHause: Bool = false) -> [Foto] {
        ids.map { Foto(id: $0, hatOrt: ort, zuHause: zuHause) }
    }

    static func reise(_ id: String, _ name: String, _ sicher: [String], vielleicht: [VielleichtFoto] = []) -> Vorschlag {
        Vorschlag(id: id, name: name, bereich: .reisen, sicher: sicher, vielleicht: vielleicht)
    }

    static func vorschlag(_ id: String, _ name: String, _ bereich: Bereich, _ sicher: [String]) -> Vorschlag {
        Vorschlag(id: id, name: name, bereich: bereich, sicher: sicher)
    }

    /// Album von Albumist für einen Vorschlag.
    static func album(_ id: String, _ name: String, _ vorschlag: String, _ fotos: [String]) -> Album {
        Album(id: id, name: name, vonAlbumist: true, vorschlag: vorschlag, fotos: fotos)
    }

    /// Album des Nutzers, wahlweise mit Abgleich zu einem Vorschlag.
    static func nutzerAlbum(_ id: String, _ name: String, _ fotos: [String], fuer vorschlag: String? = nil,
                            _ abgleich: Abgleich? = nil) -> Album {
        Album(id: id, name: name, vonAlbumist: false, vorschlag: vorschlag, abgleich: abgleich, fotos: fotos)
    }

    static func mit<Wert>(_ pfad: WritableKeyPath<Antworten, Wert>, _ wert: Wert) -> Antworten {
        Antworten.empfehlung.mit(pfad, wert)
    }

    /// Derselbe Wert für ein Feld mehrerer Fotos, z. B. „Foto p1.Stand“ = „so“.
    static func jeFoto(_ ids: [String], _ wert: String, _ feld: String = "Stand") -> [String: String] {
        Dictionary(uniqueKeysWithValues: ids.map { ("Foto \($0).\(feld)", wert) })
    }

    static func startseite(reisen: Int, ohneAlbum: Int, anderes: Int, offen: Int, startpaket: Int) -> [String: String] {
        ["Startseite.Reisen": "\(reisen)", "Startseite.ReisenOhneAlbum": "\(ohneAlbum)", "Startseite.Anderes": "\(anderes)",
         "Offen.gesamt": "\(offen)", "Startseite.Startpaket": "\(startpaket)"]
    }

    static func liste(_ ids: [String]) -> String {
        ids.joined(separator: ",")
    }

    // MARK: - Punkt 5 und Punkt 1

    static func c1Eingabe(_ f30: StadtAusZweiReisen = .offen) -> Eingabe {
        var stadt = vorschlag("V3", "Rom", .laenderUndOrte, ids("p", 1, 10))
        stadt.stadtAusZweiReisen = true
        return Eingabe(fotos: fotos(ids("p", 1, 10)),
                       vorschlaege: [reise("V1", "Rom, Mai 2024", ids("p", 1, 5)), reise("V2", "Rom, Oktober 2019", ids("p", 6, 10)), stadt],
                       alben: [album("A1", "Rom, Mai 2024", "V1", ids("p", 1, 5))], f30: f30)
    }

    /// P5-R1, R3, R4; P1-R1 bis R4 (zweimal Rom, Stadt offen, F-9)
    static func c1() -> Fall {
        let soll = jeFoto(ids("p", 1, 5), "so").merging(jeFoto(ids("p", 6, 10), "ns")) { erster, _ in erster }.merging([
            "Ring": "5/10", "Unsortiert.Offen": liste(ids("p", 6, 10)), "Foto p6.Hinweis": "KEIN_ALBUM", "Foto p1.LiegtIn": "Rom, Mai 2024",
            "Foto p1.PasstAuch": "Rom", "Startseite.Zustand": "RING(5/10)",
        ]) { erster, _ in erster }.merging(startseite(reisen: 2, ohneAlbum: 1, anderes: 1, offen: 2, startpaket: 2)) { erster, _ in erster }
        return Fall(name: "C1", regeln: "P5-R1, R3, R4; P1-R1–R4", eingabe: c1Eingabe(), pruefungen: [
            Pruefung(name: "Empfehlung", soll: soll, heute: jeFoto(ids("p", 1, 5), "ts")),
            Pruefung(name: "F-30-Empfehlung", eingabe: c1Eingabe(.empfehlung), soll: [
                "Startseite.Anderes": "0", "Offen.gesamt": "1", "Startseite.Startpaket": "1"]),
        ])
    }

    /// P5-R1, R2, R4 (Foto in zwei Alben, Foto nur im Stadt-Album)
    static func c2() -> Fall {
        var eingabe = c1Eingabe()
        eingabe.alben.append(album("A3", "Rom", "V3", ids("p", 1, 10)))
        let soll = jeFoto(ids("p", 1, 5), "so").merging(jeFoto(ids("p", 6, 10), "ts")) { erster, _ in erster }.merging([
            "Foto p1.LiegtIn": "Rom, Mai 2024; Rom", "Foto p6.Hinweis": "LIEGT_IN[Rom] + FEHLT[Rom, Oktober 2019]", "Ring": "5/10",
        ]) { erster, _ in erster }.merging(startseite(reisen: 2, ohneAlbum: 1, anderes: 0, offen: 1, startpaket: 1)) { erster, _ in erster }
        return Fall(name: "C2", regeln: "P5-R1, R2, R4", eingabe: eingabe, pruefungen: [Pruefung(name: "Empfehlung", soll: soll)])
    }

    /// P5-R1, R5; P1-R2 (Länder als eigene Alben)
    static func c3() -> Fall {
        var eingabe = Eingabe(fotos: fotos(ids("p", 1, 6)), vorschlaege: [
            reise("V1", "Island, August 2023", ids("p", 1, 6)), vorschlag("V2", "Island", .laenderUndOrte, ids("p", 1, 6)),
        ], alben: [album("A1", "Island, August 2023", "V1", ids("p", 1, 6))])
        eingabe.einstellungen.laenderAlsOrdner = false
        let soll = jeFoto(ids("p", 1, 6), "so").merging([
            "Ring": "6/6", "Unsortiert.Offen": "", "Unsortiert.Leer": "ALLES_SORTIERT", "Startseite.Zustand": "RING(6/6)",
        ]) { erster, _ in erster }.merging(startseite(reisen: 1, ohneAlbum: 0, anderes: 1, offen: 1, startpaket: 1)) { erster, _ in erster }
        return Fall(name: "C3", regeln: "P5-R1, R5; P1-R2", eingabe: eingabe, pruefungen: [
            Pruefung(name: "Empfehlung", soll: soll, heute: jeFoto(ids("p", 1, 6), "ts")),
        ])
    }

    /// P5-R1 (A3), R4, R5 (Reisen zählt nicht, Land als Ordner, R14)
    static func c4() -> Fall {
        var ohneAlbum = Eingabe(fotos: fotos(ids("p", 1, 5)), vorschlaege: [reise("V1", "Lissabon, Mai 2024", ids("p", 1, 5))])
        ohneAlbum.einstellungen.zaehlend = [.laenderUndOrte]
        var angelegt = ohneAlbum
        // A1 liegt im Ordner „Portugal“ (Länder als Ordner).
        angelegt.alben = [album("A1", "Lissabon, Mai 2024", "V1", ids("p", 1, 5))]
        return Fall(name: "C4", regeln: "P5-R1 (A3), R4, R5", eingabe: angelegt, pruefungen: [
            Pruefung(name: "C4a angelegt", soll: jeFoto(ids("p", 1, 5), "so").merging([
                "Ring": "5/5", "Unsortiert.Leer": "ALLES_SORTIERT"]) { erster, _ in erster }),
            Pruefung(name: "C4b offen", eingabe: ohneAlbum, soll: jeFoto(ids("p", 1, 5), "ns").merging([
                "Ring": "0/5", "Foto p1.Hinweis": "KEIN_ALBUM", "Startseite.Zustand": "VORSCHLÄGE_BEREIT(1)", "Startseite.Reisen": "1",
                "Startseite.ReisenOhneAlbum": "1", "Startseite.Startpaket": "1"]) { erster, _ in erster }),
        ])
    }

    /// P5-R1 (A1), P12-R3, P1-R6 (nur im Album des Nutzers)
    static func c5() -> Fall {
        let eingabe = Eingabe(fotos: fotos(ids("p", 1, 6)), vorschlaege: [reise("V1", "Wien, März 2025", ids("p", 1, 6))],
                              alben: [nutzerAlbum("N1", "Wien mit Anna", ids("p", 1, 6), fuer: "V1", .schonVollstaendig)])
        let soll = jeFoto(ids("p", 1, 6), "so").merging([
            "Ring": "6/6", "Unsortiert.Leer": "ALLES_SORTIERT", "V1.Zustand": "SCHON_VORHANDEN", "InDeinenAlben": "1",
        ]) { erster, _ in erster }.merging(startseite(reisen: 1, ohneAlbum: 0, anderes: 0, offen: 0, startpaket: 0)) { erster, _ in erster }
        return Fall(name: "C5", regeln: "P5-R1 (A1), P12-R3, P1-R6", eingabe: eingabe, pruefungen: [Pruefung(name: "Empfehlung", soll: soll)])
    }

    /// P5-R4 (A2) (Foto in einem fremden Album)
    static func c6() -> Fall {
        let eingabe = Eingabe(fotos: fotos(ids("p", 1, 5)) + fotos(["h1"], zuHause: true),
                              vorschlaege: [reise("V1", "Paris, Juni 2024", ids("p", 1, 5))],
                              alben: [nutzerAlbum("N1", "Lieblingsfotos", ["p2", "h1"])])
        let soll = jeFoto(ids("p", 1, 5), "ns").merging([
            "Foto h1.Stand": "nm", "Foto h1.Gruppe": "zu Hause", "Ring": "0/5", "Foto p1.Hinweis": "KEIN_ALBUM",
            "Foto p2.Hinweis": "LIEGT_IN[Lieblingsfotos] + FEHLT[Paris, Juni 2024]", "Startseite.Zustand": "VORSCHLÄGE_BEREIT(1)",
        ]) { erster, _ in erster }
        return Fall(name: "C6", regeln: "P5-R4 (A2)", eingabe: eingabe, pruefungen: [Pruefung(name: "Empfehlung", soll: soll)])
    }

    /// P5-R2, F1 (Rom und Italien)
    static func c7() -> Fall {
        var eingabe = Eingabe(fotos: fotos(ids("p", 1, 10)), vorschlaege: [
            vorschlag("V1", "Rom", .laenderUndOrte, ids("p", 1, 10)), vorschlag("V2", "Italien", .laenderUndOrte, ids("p", 1, 10)),
        ], alben: [album("A1", "Rom", "V1", ids("p", 1, 10))])
        eingabe.einstellungen.an = [.laenderUndOrte, .haeufigeOrte]
        eingabe.einstellungen.zaehlend = [.laenderUndOrte]
        eingabe.einstellungen.laenderAlsOrdner = false
        let beide = ["Startseite.Anderes": "1", "Offen.gesamt": "1", "Startseite.Startpaket": "1"]
        return Fall(name: "C7", regeln: "P5-R2, F1", eingabe: eingabe, pruefungen: [
            Pruefung(name: "F1 a", soll: jeFoto(ids("p", 1, 10), "so").merging([
                "Ring": "10/10", "Unsortiert.Leer": "ALLES_SORTIERT", "Foto p1.PasstAuch": "Italien"]) { erster, _ in erster }
                .merging(beide) { erster, _ in erster }),
            Pruefung(name: "F1 b", antworten: mit(\.f1, .b), soll: jeFoto(ids("p", 1, 10), "ts").merging([
                "Ring": "0/10", "Startseite.Zustand": "RING(0/10)", "Foto p1.Hinweis": "LIEGT_IN[Rom] + FEHLT[Italien]"]) { erster, _ in erster }
                .merging(beide) { erster, _ in erster }),
        ])
    }

    /// P5-R1, F2 (Reise und Thema)
    static func c8() -> Fall {
        var eingabe = Eingabe(fotos: fotos(ids("p", 1, 5)) + fotos(["h1", "h2"], zuHause: true), vorschlaege: [
            reise("V1", "Kreta, Juli 2025", ids("p", 1, 5)), vorschlag("V2", "Strand", .themen, ["p1", "p2", "h1", "h2"]),
        ], alben: [album("A1", "Kreta, Juli 2025", "V1", ids("p", 1, 5))])
        eingabe.einstellungen.an = [.reisen, .laenderUndOrte, .haeufigeOrte, .themen]
        eingabe.einstellungen.zaehlend = [.reisen, .themen]
        let beide = ["Startseite.Reisen": "1", "Startseite.ReisenOhneAlbum": "0", "Startseite.Anderes": "1", "Offen.gesamt": "1"]
        let altB = jeFoto(["p1", "p2"], "ts").merging(jeFoto(ids("p", 3, 5), "so")) { erster, _ in erster }.merging(["Ring": "3/7"]) { a, _ in a }
        return Fall(name: "C8", regeln: "P5-R1, F2", eingabe: eingabe, pruefungen: [
            Pruefung(name: "F2 a", soll: jeFoto(ids("p", 1, 5), "so").merging(jeFoto(["h1", "h2"], "ns")) { erster, _ in erster }.merging([
                "Ring": "5/7", "Foto h1.Hinweis": "KEIN_ALBUM", "Foto p1.PasstAuch": "Strand"]) { erster, _ in erster }
                .merging(beide) { erster, _ in erster }, heute: altB),
            Pruefung(name: "F2 b", antworten: mit(\.f2, .b), soll: altB.merging([
                "Foto p1.Hinweis": "LIEGT_IN[Kreta, Juli 2025] + FEHLT[Strand]"]) { erster, _ in erster }.merging(beide) { erster, _ in erster }),
        ])
    }

    /// P5-R5, P14-R6 (leere Mediathek)
    static func c9() -> Fall {
        Fall(name: "C9", regeln: "P5-R5, P14-R6", eingabe: Eingabe(fotos: []), pruefungen: [
            Pruefung(name: "Empfehlung", soll: [
                "Startseite.Zustand": "MEDIATHEK_LEER", "Unsortiert.Leer": "MEDIATHEK_LEER", "Ring.sichtbar": "nein",
                "Startseite.Reisen": "0", "Startseite.Anderes": "0", "Startseite.Startpaket": "0", "Offen.gesamt": "0",
                "Fortschritt.Gesamt": "0", "Analyse.alle": "nein"]),
        ])
    }

    /// P5-R5, P1-R2 (nur zu Hause und ohne Ort, F-3)
    static func c10() -> Fall {
        var eingabe = Eingabe(fotos: fotos(ids("h", 1, 600), zuHause: true) + fotos(ids("n", 1, 200), ort: false))
        eingabe.fotoSchluessel = false
        var monate = eingabe
        monate.einstellungen.an.insert(.jahreUndMonate)
        monate.vorschlaege = [vorschlag("M1", "Januar 2025", .jahreUndMonate, ids("h", 1, 40)),
                              vorschlag("M2", "Februar 2025", .jahreUndMonate, ids("h", 41, 80)),
                              vorschlag("M3", "März 2025", .jahreUndMonate, ids("n", 1, 40))]
        return Fall(name: "C10", regeln: "P5-R5, P1-R2", eingabe: eingabe, pruefungen: [
            Pruefung(name: "C10", soll: [
                "nm": "800", "nm.zu Hause": "600", "nm.ohne Ort": "200", "Y": "0", "Startseite.Zustand": "NICHTS_ZU_SORTIEREN",
                "Unsortiert.Leer": "NICHTS_ZU_SORTIEREN", "Startseite.Reisen": "0", "Startseite.Anderes": "0", "Startseite.Startpaket": "0",
                "Fortschritt": "800 von 800", "Analyse.alle": "ja"]),
            Pruefung(name: "C10b Monate", eingabe: monate, soll: [
                "Startseite.Zustand": "VORSCHLÄGE_BEREIT(3)", "Unsortiert.Leer": "VORSCHLÄGE_BEREIT(3)", "Startseite.Anderes": "3",
                "Offen.gesamt": "3", "Startseite.Startpaket": "3"]),
        ])
    }

    /// P11-R7, P5-R5 (nur Vielleicht-Fotos; C11b: 4 Fotos mit Ort sind keine Reise)
    static func c11() -> Fall {
        let ohneOrt = fotos(ids("o", 1, 120), ort: false)
        let vielleicht = ids("o", 1, 60).map { VielleichtFoto(id: $0, tag: "2025-05-02") }
        let mitOrt = Eingabe(fotos: ohneOrt + fotos(ids("l", 1, 4)),
                             vorschlaege: [reise("V1", "Lissabon, Mai 2025", ids("l", 1, 4), vielleicht: vielleicht)])
        return Fall(name: "C11", regeln: "P11-R7, P5-R5", eingabe: Eingabe(fotos: ohneOrt), pruefungen: [
            Pruefung(name: "C11", soll: [
                "Vorschlaege": "0", "VielleichtReihen": "0", "nm": "120", "nm.ohne Ort": "120", "Y": "0",
                "Startseite.Zustand": "NICHTS_ZU_SORTIEREN", "Unsortiert.Leer": "NICHTS_ZU_SORTIEREN", "Startseite.Reisen": "0"]),
            Pruefung(name: "C11b 4 Fotos mit Ort", eingabe: mitOrt, soll: [
                "Vorschlaege": "0", "VielleichtReihen": "0", "nm": "124", "Y": "0", "Startseite.Zustand": "NICHTS_ZU_SORTIEREN",
                "Startseite.Reisen": "0"]),
        ])
    }
}
