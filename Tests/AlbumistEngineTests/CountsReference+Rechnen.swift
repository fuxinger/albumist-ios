import Foundation

// A159 T2, Sollwert-Referenz `CountsReference`: rechnen, alle Antworten, Kontrolle „heute“, Startseite, Fortschritt, Auftrag und flache Ausgabe.
// Nur wegen der Dateilänge aufgeteilt. Regeln: P1-R1 bis R6, P5-R3 und R5, P12-R4, P14-R1 bis R6 mit F7, F8; Annahmen A6, A9 bis A11.

extension CountsReference {
    // MARK: - Rechnen

    static func rechne(_ eingabe: Eingabe, _ antworten: Antworten = .empfehlung) -> Ergebnis {
        auswerten(eingabe, antworten, alteRegel: false)
    }

    /// Rechnet alle 384 Antworten auf F1–F8 durch. Hängt ein Wert von der Antwort ab, ist er „ungemessen“.
    static func rechneAlle(_ eingabe: Eingabe) -> [String: String] {
        var werte: [String: Set<String>] = [:]
        var zahl: [String: Int] = [:]
        for antworten in Antworten.alle {
            for (schluessel, wert) in flach(rechne(eingabe, antworten)) {
                werte[schluessel, default: []].insert(wert)
                zahl[schluessel, default: 0] += 1
            }
        }
        for (schluessel, anzahl) in zahl where anzahl < Antworten.alle.count { werte[schluessel, default: []].insert("fehlt") }
        return werte.mapValues { $0.count == 1 ? ($0.first ?? ungemessen) : ungemessen }
    }

    /// Kontrolle („heute“ in REGEL.md Abschnitt 5): die alte Regel B11 ohne Punkt 5, also ohne P5-R1 und mit jedem passenden
    /// Album (B11 R1, R15). Zeigt, dass ein Fall die Regeln trennt; kein Sollwert.
    static func kontrolleHeute(_ eingabe: Eingabe, _ antworten: Antworten = .empfehlung) -> [String: String] {
        flach(auswerten(eingabe, antworten, alteRegel: true))
    }

    static func auswerten(_ eingabe: Eingabe, _ antworten: Antworten, alteRegel: Bool) -> Ergebnis {
        let index = Index(Lage(eingabe, antworten), alteRegel: alteRegel)
        var zaehlung = Zaehlung()
        var fotos: [(id: String, ergebnis: FotoErgebnis)] = []
        for foto in eingabe.fotos {
            let ergebnis = index.fotoErgebnis(foto, details: eingabe.fotoSchluessel)
            zaehle(foto.id, ergebnis, &zaehlung)
            if eingabe.fotoSchluessel { fotos.append((id: foto.id, ergebnis: ergebnis)) }
        }
        let fortschritt = fortschritt(index)
        let vorschlaege = index.vorschlaege.indices.map { (id: index.vorschlaege[$0].id, ergebnis: index.vorschlagErgebnis($0)) }
        return Ergebnis(
            fotos: fotos, zaehlung: zaehlung, startseite: startseite(index, zaehlung, gelesen: fortschritt.gesamt - fortschritt.nichtLesbar),
            vorschlaege: vorschlaege, vielleichtReihen: index.vorschlaege.filter { !$0.vielleicht.isEmpty }.count,
            plan: plan(index), fortschritt: fortschritt, fotoSchluessel: eingabe.fotoSchluessel)
    }

    /// Y = so + ts + ns; X = so; „Offen“ = ts und ns (P5-R3).
    static func zaehle(_ id: String, _ ergebnis: FotoErgebnis, _ zaehlung: inout Zaehlung) {
        switch ergebnis.stand {
        case "ign": zaehlung.ignoriert += 1
        case "nm": zaehlung.nichtMitgezaehlt[ergebnis.gruppe ?? keinWert, default: 0] += 1
        default:
            zaehlung.gezaehlt += 1
            if ergebnis.stand == "so" { zaehlung.sortiert += 1 }
            if ergebnis.stand == "ts" { zaehlung.teilweise += 1 }
            if let hinweis = ergebnis.hinweis {
                zaehlung.offenListe.append(id)
                zaehlung.hinweise[hinweis, default: 0] += 1
            }
        }
    }

    // MARK: - Startseite (P1, P5-R5)

    static func startseite(_ index: Index, _ zaehlung: Zaehlung, gelesen: Int) -> Startseite {
        let vorschlaege = index.vorschlaege
        let offene = vorschlaege.indices.filter { index.offen[$0] }
        let reisenOhneAlbum = offene.filter { vorschlaege[$0].bereich == .reisen }.count
        let offenGesamt = offene.count
        let einstellungen = index.lage.eingabe.einstellungen
        let zustand = startZustand(index, zaehlung, offenGesamt: offenGesamt, gelesen: gelesen)
        var leer: String?
        if zaehlung.offenListe.isEmpty {
            let alles = zustand.hasPrefix("RING(") && zaehlung.gezaehlt >= 1 && index.lage.analyse.zaehlungRuhig
            leer = alles ? "ALLES_SORTIERT" : zustand
        }
        let verbraucht = index.gratisVerbraucht()
        return Startseite(
            zustand: zustand, leer: leer, reisen: vorschlaege.filter { $0.bereich == .reisen }.count, reisenOhneAlbum: reisenOhneAlbum,
            anderes: offenGesamt - reisenOhneAlbum, offenGesamt: offenGesamt, startpaket: index.startpaketGroesse(),
            inDeinenAlben: vorschlaege.indices.filter { index.zustand($0) == "SCHON_VORHANDEN" }.count, gratisVerbraucht: verbraucht,
            frei: einstellungen.gekauft ? nil : max(0, einstellungen.gratis - verbraucht))
    }

    /// P5-R5: die Zustände in dieser Reihenfolge; „Analyse durch“ = ein Lauf ist beendet und hat ein Foto gelesen (A11).
    static func startZustand(_ index: Index, _ zaehlung: Zaehlung, offenGesamt: Int, gelesen: Int) -> String {
        let lage = index.lage
        if lage.eingabe.fotos.isEmpty { return "MEDIATHEK_LEER" }
        let durch = !lage.analyse.laeuft && gelesen >= 1
        if index.vorschlaege.isEmpty && !durch { return lage.analyse.laeuft ? "WIRD_GEZÄHLT" : "NOCH_NICHT_GEZÄHLT" }
        let einstellungen = lage.eingabe.einstellungen
        if einstellungen.zaehlend.isDisjoint(with: einstellungen.an) { return "KEIN_BEREICH" }
        if zaehlung.sortiert + zaehlung.teilweise == 0 && offenGesamt >= 1 { return "VORSCHLÄGE_BEREIT(\(offenGesamt))" }
        if zaehlung.gezaehlt == 0 && offenGesamt == 0 { return "NICHTS_ZU_SORTIEREN" }
        return "RING(\(zaehlung.sortiert)/\(zaehlung.gezaehlt))"
    }

    // MARK: - Fortschritt (P14)

    /// N = alle Fotos; während eines Laufs A nach F7; danach A = N − U, nach F8 b ohne die Fotos ohne Labels.
    static func fortschritt(_ index: Index) -> Fortschritt {
        let lage = index.lage
        let gesamt = lage.eingabe.fotos.count
        let analyse = lage.analyse
        if analyse.laeuft {
            let schritte = analyse.schrittFertig
            let ganz = schritte.min() ?? 0
            let anteil = schritte.isEmpty ? 0 : schritte.reduce(0, +) / schritte.count
            return Fortschritt(zahl: lage.antworten.f7 == .a ? ganz : anteil, gesamt: gesamt, nichtLesbar: 0, alle: false,
                               labelsFehlen: nil, laeuft: true)
        }
        let bisLauf = min(analyse.lauf, letzterLeseLauf)
        let nichtLesbar = lage.eingabe.fotos.filter { foto in foto.lesbarAbLauf.map { $0 > bisLauf } ?? true }.count
        let ohneLabels = lage.antworten.f8 == .b ? analyse.labelsFehlen : 0
        let zahl = max(0, gesamt - nichtLesbar - ohneLabels)
        let zeile = lage.antworten.f8 == .a && analyse.labelsFehlen > 0 ? analyse.labelsFehlen : nil
        return Fortschritt(zahl: zahl, gesamt: gesamt, nichtLesbar: nichtLesbar, alle: gesamt > 0 && zahl == gesamt && nichtLesbar == 0,
                           labelsFehlen: zeile, laeuft: false)
    }

    // MARK: - Auftrag (P12-R4)

    static func plan(_ index: Index) -> PlanErgebnis? {
        guard let plan = index.lage.plan else { return nil }
        var neu = 0
        var ergaenzt = 0
        var dazu: Set<String> = []
        for eintrag in plan.alben {
            if let vorschlag = index.vorschlaege.firstIndex(where: { $0.id == eintrag.vorschlag }) {
                let zustand = index.zustand(vorschlag)
                if zustand == "ANGELEGT (NEU)" { neu += 1 }
                if zustand == "ANGELEGT (ERGÄNZT)" { ergaenzt += 1 }
            }
            if let album = index.lage.alben.firstIndex(where: { $0.id == eintrag.albumId }) {
                dazu.formUnion(eintrag.fotos.filter { index.albenMenge[album].contains($0) })
            }
        }
        return PlanErgebnis(alben: plan.alben.count, ende: plan.ende.rawValue, fehler: 0, fertig: neu + ergaenzt, neueAlben: neu,
                            ergaenzt: ergaenzt, fotos: dazu.count)
    }

    // MARK: - Flache Ausgabe (Schlüssel → Text), für Sollwerte und `rechneAlle`

    static func flach(_ ergebnis: Ergebnis) -> [String: String] {
        var werte = flachZaehlung(ergebnis)
        werte.merge(flachFortschritt(ergebnis.fortschritt, reisen: ergebnis.startseite.reisen)) { erster, _ in erster }
        werte.merge(flachPlan(ergebnis.plan)) { erster, _ in erster }
        for (id, vorschlag) in ergebnis.vorschlaege {
            werte.merge(flachVorschlag(id, vorschlag, mitFotos: ergebnis.fotoSchluessel)) { erster, _ in erster }
        }
        for (id, foto) in ergebnis.fotos {
            werte["Foto \(id).Stand"] = foto.stand
            werte["Foto \(id).Gruppe"] = foto.gruppe ?? keinWert
            werte["Foto \(id).Hinweis"] = foto.hinweis ?? keinWert
            werte["Foto \(id).LiegtIn"] = foto.liegtIn.joined(separator: "; ")
            werte["Foto \(id).PasstAuch"] = foto.passtAuch?.joined(separator: "; ") ?? keinWert
        }
        return werte
    }

    static func flachZaehlung(_ ergebnis: Ergebnis) -> [String: String] {
        let zaehlung = ergebnis.zaehlung
        let seite = ergebnis.startseite
        var werte: [String: String] = [
            "X": "\(zaehlung.sortiert)", "Y": "\(zaehlung.gezaehlt)", "Ring": "\(zaehlung.sortiert)/\(zaehlung.gezaehlt)",
            "Ring.sichtbar": seite.zustand.hasPrefix("RING(") ? "ja" : "nein",
            "Ring.Prozent": prozent(zaehlung.sortiert, zaehlung.gezaehlt), "Sortiert.Zahl": "\(zaehlung.sortiert)",
            "Unsortiert.Offen": zaehlung.offenListe.joined(separator: ","), "Unsortiert.OffenZahl": "\(zaehlung.offenListe.count)",
            "Unsortiert.Hinweise": zaehlung.hinweise.keys.sorted().map { "\($0): \(zaehlung.hinweise[$0] ?? 0)" }.joined(separator: " | "),
            "Unsortiert.Leer": seite.leer ?? keinWert, "nm": "\(zaehlung.nichtMitgezaehlt.values.reduce(0, +))",
            "ign": "\(zaehlung.ignoriert)", "Startseite.Zustand": seite.zustand, "Startseite.Reisen": "\(seite.reisen)",
            "Startseite.ReisenOhneAlbum": "\(seite.reisenOhneAlbum)", "Startseite.Anderes": "\(seite.anderes)",
            "Startseite.Startpaket": "\(seite.startpaket)", "Offen.gesamt": "\(seite.offenGesamt)", "InDeinenAlben": "\(seite.inDeinenAlben)",
            "Gratis.verbraucht": "\(seite.gratisVerbraucht)", "Gratis.frei": seite.frei.map { "\($0)" } ?? "unbegrenzt",
            "Vorschlaege": "\(ergebnis.vorschlaege.count)", "VielleichtReihen": "\(ergebnis.vielleichtReihen)",
        ]
        for (gruppe, anzahl) in zaehlung.nichtMitgezaehlt { werte["nm.\(gruppe)"] = "\(anzahl)" }
        return werte
    }

    static func flachFortschritt(_ fortschritt: Fortschritt, reisen: Int) -> [String: String] {
        [
            "Fortschritt": "\(fortschritt.zahl) von \(fortschritt.gesamt)", "Fortschritt.Zahl": "\(fortschritt.zahl)",
            "Fortschritt.Gesamt": "\(fortschritt.gesamt)", "Fortschritt.nichtLesbar": "\(fortschritt.nichtLesbar)",
            "Fortschritt.Balken": "\(fortschritt.zahl)/\(fortschritt.gesamt)", "Fortschritt.Prozent": prozent(fortschritt.zahl, fortschritt.gesamt),
            "Analyse.alle": fortschritt.alle ? "ja" : "nein", "LabelsFehlen": fortschritt.labelsFehlen.map { "\($0)" } ?? keinWert,
            "Fortschritt.Reisen": fortschritt.laeuft ? keinWert : "\(reisen)",
        ]
    }

    static func flachPlan(_ plan: PlanErgebnis?) -> [String: String] {
        guard let plan else { return ["Plan.Ende": keinWert] }
        return [
            "Plan.Alben": "\(plan.alben)", "Plan.Ende": plan.ende, "Plan.Fehler": "\(plan.fehler)",
            "Plan.fertig": "\(plan.fertig) von \(plan.alben)", "Plan.NeueAlben": "\(plan.neueAlben)", "Plan.Ergänzt": "\(plan.ergaenzt)",
            "Plan.Fotos": "\(plan.fotos)",
        ]
    }

    static func flachVorschlag(_ id: String, _ vorschlag: VorschlagErgebnis, mitFotos: Bool) -> [String: String] {
        var werte: [String: String] = [
            "\(id).Zustand": vorschlag.zustand, "\(id).offen": vorschlag.offen ? "ja" : "nein", "\(id).Fotos": "\(vorschlag.fotos)",
            "\(id).Vielleicht": "\(vorschlag.vielleicht)", "\(id).genommenZahl": "\(vorschlag.genommenZahl)",
            "\(id).AlbumZahl": vorschlag.albumZahl.map { "\($0)" } ?? keinAlbum,
            "\(id).Fehlen": vorschlag.fehlen.map { "\($0)" } ?? keinWert,
            "\(id).RueckgaengigSichtbar": vorschlag.rueckgaengigSichtbar ? "ja" : "nein", "\(id).Betrachter": vorschlag.betrachter ?? keinWert,
        ]
        if mitFotos {
            werte["\(id).genommen"] = vorschlag.genommen.joined(separator: ",")
            werte["\(id).Album"] = vorschlag.album.map { $0.isEmpty ? leeresAlbum : $0.joined(separator: ",") } ?? keinAlbum
        }
        return werte
    }

    /// A9: Anteile unter 1 zeigen höchstens 99 % (gerundet, dann gekappt).
    static func prozent(_ zaehler: Int, _ nenner: Int) -> String {
        guard nenner > 0 else { return keinWert }
        if zaehler >= nenner { return "100" }
        return "\(min(99, (zaehler * 200 + nenner) / (nenner * 2)))"
    }

    /// „Für jeden Fall gilt zusätzlich“ (REGEL.md Abschnitt 5): Offen hat Y − X Fotos; Y + nm + ign = N; Offen.gesamt = Reisen ohne
    /// Album + Anderes. Liefert je verletzter Regel eine Zeile.
    static func invarianten(_ ergebnis: Ergebnis) -> [String] {
        let zaehlung = ergebnis.zaehlung
        let seite = ergebnis.startseite
        var zeilen: [String] = []
        if zaehlung.offenListe.count != zaehlung.gezaehlt - zaehlung.sortiert {
            zeilen.append("Offen hat \(zaehlung.offenListe.count) Fotos, Y − X = \(zaehlung.gezaehlt - zaehlung.sortiert)")
        }
        let nichtMitgezaehlt = zaehlung.nichtMitgezaehlt.values.reduce(0, +)
        if zaehlung.gezaehlt + nichtMitgezaehlt + zaehlung.ignoriert != ergebnis.fortschritt.gesamt {
            zeilen.append("Y + nm + ign = \(zaehlung.gezaehlt + nichtMitgezaehlt + zaehlung.ignoriert), N = \(ergebnis.fortschritt.gesamt)")
        }
        if seite.offenGesamt != seite.reisenOhneAlbum + seite.anderes { zeilen.append("Offen.gesamt ≠ ReisenOhneAlbum + Anderes") }
        return zeilen
    }
}
