import Foundation

// A159 T1, Sollwert-Referenz `TravelReference`: rechnen, alle Antworten, Kontrolle nach der iPhone-Zeit und Punkt 4.
// Nur wegen der Dateilänge aufgeteilt; dazu die Vorbereitung der Eingabe.

extension TravelReference {
    // MARK: - Rechnen

    static func rechne(_ eingabe: Eingabe, _ antworten: Antworten = .empfehlung) -> Ergebnis {
        let vorbereitung = Vorbereitung(eingabe)
        return Ergebnis(kern: kern(vorbereitung, antworten), tage: tage(vorbereitung, antworten))
    }

    /// Rechnet alle Antworten auf F1–F11 durch (mit festem `min`). Hängt ein Wert von der Antwort ab, ist er „ungemessen“.
    static func rechneAlle(_ eingabe: Eingabe, min: Int = 3) -> [String: String] {
        let vorbereitung = Vorbereitung(eingabe)
        var werte: [String: Set<String>] = [:]
        func sammle(_ laeufe: [Antworten], _ rechnen: (Antworten) -> [String: String]) {
            var zahl: [String: Int] = [:]
            for antworten in laeufe {
                for (schluessel, wert) in rechnen(antworten) {
                    werte[schluessel, default: []].insert(wert)
                    zahl[schluessel, default: 0] += 1
                }
            }
            for (schluessel, anzahl) in zahl where anzahl < laeufe.count { werte[schluessel, default: []].insert("fehlt") }
        }
        sammle(Antworten.alleFuerKern(min: min)) { flachKern(kern(vorbereitung, $0)) }
        sammle(Antworten.alleFuerTage(min: min)) { flachTage(tage(vorbereitung, $0)) }
        return werte.mapValues { $0.count == 1 ? ($0.first ?? ungemessen) : ungemessen }
    }

    /// Kontrolle („Falsch“ in REGEL.md Abschnitt 4): alle Ortsdaten nach der iPhone-Zone, dazu „N.dauer24h“
    /// (angefangene 24-Stunden-Blöcke vom ersten Foto an). Zeigt, dass ein Fall die Rechnungen trennt; kein Sollwert.
    static func kontrolleNachIPhoneZeit(_ eingabe: Eingabe, _ antworten: Antworten = .empfehlung) -> [String: String] {
        let vorbereitung = Vorbereitung(eingabe, nachIPhoneZeit: true)
        var werte = flach(Ergebnis(kern: kern(vorbereitung, antworten), tage: tage(vorbereitung, antworten)))
        for reise in eingabe.reisen {
            let zeiten = reise.uebrig.compactMap { vorbereitung.fotos[$0] }.filter { antworten.f10 == .a || !$0.imFlugzeug }
                .map(\.zeitUTC)
            guard let erste = zeiten.min(), let letzte = zeiten.max() else { continue }
            werte["\(reise.id).dauer24h"] = "\(Int(letzte.timeIntervalSince(erste) / 86_400) + 1)"
        }
        return werte
    }

    /// Antwort-unabhängig: Zone des Reiseziels (P17-R3), Zone und Ortsdatum je Foto einer Reise (P17-R1), die Aufenthalte je
    /// Reise (P4-R5 neu).
    struct Vorbereitung {
        let eingabe: Eingabe
        let fotos: [String: Foto]
        let reiseZone: [String: String]
        let zoneJeFoto: [String: String]
        let datum: [String: Ortsdatum]
        let kalender: [String: Calendar]
        /// je Reise (P4-R5 neu); `lageGebiet` mit dem Staat jedes Gebiets (F5 b)
        let lage: [String: UmstiegsLage]
        let lageGebiet: [String: UmstiegsLage]

        init(_ eingabe: Eingabe, nachIPhoneZeit: Bool = false) {
            self.eingabe = eingabe
            var fotos: [String: Foto] = [:]
            for foto in eingabe.fotos { fotos[foto.id] = foto }
            var reiseZone: [String: String] = [:]
            var zoneJeFoto: [String: String] = [:]
            for reise in eingabe.reisen {
                reiseZone[reise.id] = Self.zielZone(reise, fotos)
                for id in reise.fotoIds {
                    guard let foto = fotos[id] else { continue }
                    if let zone = nachIPhoneZeit ? eingabe.iPhoneZone : Self.zone(foto, reiseZone: reiseZone[reise.id]) {
                        zoneJeFoto[id] = zone
                    }
                }
            }
            var kalender: [String: Calendar] = [:]
            var datum: [String: Ortsdatum] = [:]
            for (id, zone) in zoneJeFoto {
                if kalender[zone] == nil { kalender[zone] = TravelReference.kalender(zone) }
                if let foto = fotos[id], let kal = kalender[zone] { datum[id] = ortsdatum(foto.zeitUTC, kal) }
            }
            var lage: [String: UmstiegsLage] = [:], lageGebiet: [String: UmstiegsLage] = [:]
            for reise in eingabe.reisen {
                lage[reise.id] = UmstiegsLage(reise, fotos: fotos, datum: datum, zuhause: eingabe.zuhause, karte: [:])
                lageGebiet[reise.id] = UmstiegsLage(reise, fotos: fotos, datum: datum, zuhause: eingabe.zuhause,
                                                    karte: eingabe.tabellen.gebietZuStaat)
            }
            self.fotos = fotos
            self.reiseZone = reiseZone
            self.zoneJeFoto = zoneJeFoto
            self.datum = datum
            self.kalender = kalender
            self.lage = lage
            self.lageGebiet = lageGebiet
        }

        /// P17-R3: häufigste Zone unter den Fotos der Reise mit Zone; Gleichstand: Zone des zeitlich ersten (A6).
        static func zielZone(_ reise: Reise, _ fotos: [String: Foto]) -> String? {
            let mitZone = reise.uebrig.compactMap { fotos[$0] }.filter { $0.zone != nil }.sorted(by: frueher)
            var anzahl: [String: Int] = [:]
            for foto in mitZone { anzahl[foto.zone ?? "", default: 0] += 1 }
            let meiste = anzahl.values.max() ?? 0
            return mitZone.first { anzahl[$0.zone ?? ""] == meiste }?.zone
        }

        /// P17-R1 und P17-R3: die Zone des Aufnahmeorts; ohne Ort die Zone des Reiseziels.
        static func zone(_ foto: Foto, reiseZone: String?) -> String? {
            if let zone = foto.zone, foto.hatOrt { return zone }
            return reiseZone
        }
    }

    /// Punkt 4 unter einer Antwort.
    static func kern(_ vorbereitung: Vorbereitung, _ antworten: Antworten) -> KernTeil {
        let eingabe = vorbereitung.eingabe
        let regel = Laenderregel(vorbereitung, antworten)
        // P4-R2: „Nein“ (a) und „Keine Reise“ (b) zählen nie; F1 b: nur Reisen in „Deine Reisen“. E30-168 (L7): Ohne ein übriges Foto,
        // das man zeichnen kann, ist es keine Reise mehr.
        let zaehlend = eingabe.reisen.filter { reise in
            !reise.keineReise && reise.warstDuDabei != .nein && (antworten.f1 == .a || reise.inDeineReisen)
                && (reise.herausgenommen.isEmpty || reise.uebrig.compactMap { vorbereitung.fotos[$0] }
                    .contains { $0.hatOrt && !$0.zuHause && !$0.imFlugzeug })
        }
        var jeReise: [String: ReiseLaender] = [:]
        for reise in eingabe.reisen { jeReise[reise.id] = regel.auswerten(reise) }
        var bereist: Set<String> = [], waere: Set<String> = [], staedte: Set<String> = [], jeLand: [String: Int] = [:]
        for reise in zaehlend {
            guard let laender = jeReise[reise.id] else { continue }
            bereist.formUnion(laender.besucht)
            waere.formUnion(laender.waereBesucht)
            staedte.formUnion(laender.staedte)
            for land in laender.besucht { jeLand[land, default: 0] += 1 }
        }
        var ungemessen: Set<String> = []
        let seit = unterwegsSeit(vorbereitung, zaehlend, &ungemessen)
        // P4-R11 mit F5: Zähler und Nenner dieselbe Menge.
        let staaten = eingabe.tabellen.staaten
        let anteil = antworten.f5 == .c
            ? Anteil(zaehler: bereist.count, nenner: eingabe.tabellen.alleLaendercodes)
            : Anteil(zaehler: bereist.intersection(staaten).count, nenner: staaten.count)
        // P4-R12 (A5): nur aus den bereisten Ländern.
        let kontinente = bereist.map { eingabe.tabellen.kontinent[$0] }
        let kontinentZahl: Int? = kontinente.contains(nil) ? nil : Set(kontinente.compactMap { $0 }).count
        let laengste = laengsteReise(vorbereitung, zaehlend, antworten.f10, &ungemessen)
        var filmLaender: [String: [String]] = [:], filmEnde: [String: String] = [:], ordner: [String: String] = [:]
        var aufenthalte: [String: String] = [:]
        for reise in eingabe.reisen {
            guard let laender = jeReise[reise.id] else { continue }
            filmLaender[reise.id] = laender.besucht.sorted()
            filmEnde[reise.id] = regel.filmEnde(laender)
            ordner[reise.id] = laender.ordner ?? keinWert
            aufenthalte.merge(laender.aufenthalte) { erster, _ in erster }
        }
        return KernTeil(
            bereisteLaender: bereist.sorted(), umstiegsLaender: waere.subtracting(bereist).sorted(),
            heimatlandDatenseite: jetzigesZuhause(eingabe.zuhause)?.land, reisenZahl: zaehlend.count, reisenJeLand: jeLand,
            staedte: staedte.sorted(), unterwegsSeit: seit, anteil: anteil, kontinente: kontinentZahl,
            tageLaengsteReise: laengste, aufenthalte: aufenthalte, filmLaender: filmLaender, filmEnde: filmEnde, ordnerLand: ordner,
            ungemessen: ungemessen)
    }

    /// P4-R10: Jahr (Ortsdatum) des frühesten Reisefotos einer zählenden Reise, nie ein Foto von zu Hause.
    static func unterwegsSeit(_ vorbereitung: Vorbereitung, _ zaehlend: [Reise], _ ungemessen: inout Set<String>) -> Int? {
        let reisefotos = zaehlend.flatMap(\.uebrig).compactMap { vorbereitung.fotos[$0] }.filter { !$0.zuHause }
        guard let erstes = reisefotos.min(by: frueher) else { return nil }
        if let ortsdatum = vorbereitung.datum[erstes.id] { return ortsdatum.jahr }
        ungemessen.insert("seit")
        return nil
    }

    /// P17-R5: „Tage längste Reise“ über die zählenden Reisen.
    static func laengsteReise(_ vorbereitung: Vorbereitung, _ zaehlend: [Reise], _ f10: FrageF10,
                              _ ungemessen: inout Set<String>) -> Int? {
        var laengste: Int?
        for reise in zaehlend {
            let reiseTage = tageDerReise(vorbereitung, reise, f10)
            if !reiseTage.vollstaendig { ungemessen.insert("laengsteReise") }
            if let dauer = dauer(reiseTage.tage) { laengste = Swift.max(laengste ?? dauer, dauer) }
        }
        return laengste
    }
}
