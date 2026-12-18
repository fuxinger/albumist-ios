import Foundation

// A159 T1, Sollwert-Referenz `TravelReference`: die Tage einer Reise, der Schnitt (Punkt 17) und die flache Ausgabe.
// Nur wegen der Dateilänge aufgeteilt; dazu Hilfen.

extension TravelReference {
    /// Punkt 17 unter einer Antwort (nur F7 und F10 wirken).
    static func tage(_ vorbereitung: Vorbereitung, _ antworten: Antworten) -> TageTeil {
        var reisen: [String: ReiseTage] = [:]
        for reise in vorbereitung.eingabe.reisen { reisen[reise.id] = tageDerReise(vorbereitung, reise, antworten.f10) }
        return TageTeil(reisen: reisen, schnitte: vorbereitung.eingabe.schnitte.map { schneide(vorbereitung, $0, antworten) })
    }

    /// P17-R4: die verschiedenen Ortsdaten, aufsteigend; je Tag die Fotos nach Aufnahmezeitpunkt (UTC). F10 b: ohne Flugzeug.
    static func tageDerReise(_ vorbereitung: Vorbereitung, _ reise: Reise, _ f10: FrageF10) -> ReiseTage {
        let fotos = reise.fotoIds.compactMap { vorbereitung.fotos[$0] }.filter { f10 == .a || !$0.imFlugzeug }.sorted(by: frueher)
        var jeTag: [Ortsdatum: [String]] = [:]
        var vollstaendig = true
        for foto in fotos {
            guard let ortsdatum = vorbereitung.datum[foto.id] else { vollstaendig = false; continue }
            jeTag[ortsdatum, default: []].append(foto.id)
        }
        let tage = jeTag.keys.sorted().map { TagEintrag(datum: $0, fotoIds: jeTag[$0] ?? []) }
        return ReiseTage(zone: vorbereitung.reiseZone[reise.id], tage: tage, vollstaendig: vollstaendig)
    }

    /// P17-R5: Kalendertage vom frühesten bis zum spätesten Ortsdatum, beide mitgezählt (A7).
    static func dauer(_ tage: [TagEintrag]) -> Int? {
        guard let erster = tage.first, let letzter = tage.last else { return nil }
        return letzter.datum.tageszahl - erster.datum.tageszahl + 1
    }

    static func dauer(_ fotos: [Foto], _ vorbereitung: Vorbereitung, _ f10: FrageF10) -> Int? {
        let ortsdaten = fotos.filter { f10 == .a || !$0.imFlugzeug }.compactMap { vorbereitung.datum[$0.id] }
        guard let erster = ortsdaten.min(), let letzter = ortsdaten.max() else { return nil }
        return letzter.tageszahl - erster.tageszahl + 1
    }

    /// P17-R7, P17-R8, F7.
    static func schneide(_ vorbereitung: Vorbereitung, _ schnitt: Schnitt, _ antworten: Antworten) -> SchnittErgebnis {
        var ergebnis = SchnittErgebnis(schnitt: schnitt)
        guard let reise = vorbereitung.eingabe.reisen.first(where: { $0.id == schnitt.reiseId }) else { return ergebnis }
        let tage = tageDerReise(vorbereitung, reise, antworten.f10).tage
        // P17-R8: nur an einem Tag der Liste (P17-R4).
        guard let index = tage.firstIndex(where: { $0.datum == schnitt.tag }), let erstesId = tage[index].fotoIds.first,
              let erstes = vorbereitung.fotos[erstesId], let zone = vorbereitung.zoneJeFoto[erstesId],
              let kalender = vorbereitung.kalender[zone] else { return ergebnis }
        // P17-R7: erster Augenblick des Ortsdatums in der Zone des zeitlich ersten Fotos mit diesem Ortsdatum.
        let zeitpunkt = ersterAugenblick(schnitt.tag, ab: erstes.zeitUTC, kalender)
        let alle = reise.fotoIds.compactMap { vorbereitung.fotos[$0] }.sorted(by: frueher)
        let inTeil2: (Foto) -> Bool = { foto in
            if antworten.f7 == .b, let ortsdatum = vorbereitung.datum[foto.id] { return ortsdatum >= schnitt.tag }
            return foto.zeitUTC >= zeitpunkt
        }
        let teil1 = alle.filter { !inTeil2($0) }, teil2 = alle.filter(inTeil2)
        ergebnis.zeitpunktUTC = zeitpunkt
        ergebnis.teil1 = teil1.map(\.id)
        ergebnis.teil2 = teil2.map(\.id)
        // P17-R8 (A8): nicht am ersten Tag und nur, wenn beide Teile mindestens ein Foto haben.
        ergebnis.angeboten = index > 0 && !teil1.isEmpty && !teil2.isEmpty
        ergebnis.dauerTage1 = dauer(teil1, vorbereitung, antworten.f10)
        ergebnis.dauerTage2 = dauer(teil2, vorbereitung, antworten.f10)
        return ergebnis
    }

    // MARK: - Flache Ausgabe (Schlüssel → Text), für Sollwerte und `rechneAlle`

    static func flach(_ ergebnis: Ergebnis) -> [String: String] {
        flachKern(ergebnis.kern).merging(flachTage(ergebnis.tage)) { erster, _ in erster }
    }

    static func flachKern(_ kern: KernTeil) -> [String: String] {
        var werte: [String: String] = [
            "laender": kern.bereisteLaender.joined(separator: ","),
            "laenderZahl": "\(kern.bereisteLaender.count)",
            "umstieg": kern.umstiegsLaender.joined(separator: ","),
            "datenseite": kern.heimatlandDatenseite ?? keinWert,
            "reisen": "\(kern.reisenZahl)",
            "reisenJeLand": kern.reisenJeLand.keys.sorted().map { "\($0):\(kern.reisenJeLand[$0] ?? 0)" }.joined(separator: ","),
            "staedte": kern.staedte.joined(separator: ","),
            "seit": kern.unterwegsSeit.map { "\($0)" } ?? keinWert,
            "anteil": "\(kern.anteil.zaehler)/\(kern.anteil.nenner)",
            "anteilProzent": prozent(kern.anteil),
            "kontinente": kern.kontinente.map { "\($0)" } ?? ungemessen,
            "laengsteReise": kern.tageLaengsteReise.map { "\($0)" } ?? keinWert,
        ]
        for (id, laender) in kern.filmLaender { werte["\(id).filmLaender"] = laender.joined(separator: ",") }
        for (id, text) in kern.filmEnde { werte["\(id).filmEnde"] = text }
        for (id, land) in kern.ordnerLand { werte["\(id).ordner"] = land }
        for (schluessel, text) in kern.aufenthalte { werte[schluessel] = text }
        for schluessel in kern.ungemessen { werte[schluessel] = ungemessen }
        return werte
    }

    static func flachTage(_ teil: TageTeil) -> [String: String] {
        var werte: [String: String] = [:]
        for (id, reise) in teil.reisen {
            let tage = reise.tage
            werte["\(id).zone"] = reise.zone ?? keinWert
            werte["\(id).tage"] = tage.map { "\($0.datum):\($0.fotoIds.joined(separator: ","))" }.joined(separator: " | ")
            werte["\(id).tageZahl"] = "\(tage.count)"
            werte["\(id).vonBis"] = tage.isEmpty ? keinWert : "\(tage[0].datum)…\(tage[tage.count - 1].datum)"
            werte["\(id).dauer"] = dauer(tage).map { "\($0)" } ?? keinWert
            for eintrag in tage { for fotoId in eintrag.fotoIds { werte["tag.\(fotoId)"] = "\(eintrag.datum)" } }
            if !reise.vollstaendig { for feld in ["tage", "tageZahl", "vonBis", "dauer"] { werte["\(id).\(feld)"] = ungemessen } }
        }
        for schnitt in teil.schnitte {
            let name = "\(schnitt.schnitt.reiseId) ab \(schnitt.schnitt.tag)"
            let ja = schnitt.angeboten
            werte["\(name).angeboten"] = ja ? "ja" : "nein"
            werte["\(name).zeitpunkt"] = ja ? (schnitt.zeitpunktUTC.map { zeitText($0) } ?? keinWert) : keinWert
            werte["\(name).teil1"] = ja ? schnitt.teil1.joined(separator: ",") : keinWert
            werte["\(name).teil2"] = ja ? schnitt.teil2.joined(separator: ",") : keinWert
            werte["\(name).dauer1"] = ja ? (schnitt.dauerTage1.map { "\($0)" } ?? keinWert) : keinWert
            werte["\(name).dauer2"] = ja ? (schnitt.dauerTage2.map { "\($0)" } ?? keinWert) : keinWert
        }
        return werte
    }

    // MARK: - Hilfen

    /// Das jetzige Zuhause: das ohne Ende, sonst das mit dem spätesten Beginn (Datenseite, P4-R4).
    static func jetzigesZuhause(_ liste: [Zuhause]) -> Zuhause? {
        liste.filter { $0.bis == nil }.max { $0.von < $1.von } ?? liste.max { $0.von < $1.von }
    }

    /// Das Zuhause, dessen Zeitraum das Ortsdatum enthält (das erste der Liste); ohne Ortsdatum keins.
    static func geltendesZuhause(_ liste: [Zuhause], am datum: Ortsdatum?) -> Zuhause? {
        guard let datum else { return nil }
        return liste.first { $0.von <= datum && ($0.bis.map { datum <= $0 } ?? true) }
    }

    static func frueher(_ links: Foto, _ rechts: Foto) -> Bool {
        links.zeitUTC != rechts.zeitUTC ? links.zeitUTC < rechts.zeitUTC : links.id < rechts.id
    }

    static func zweistellig(_ zahl: Int) -> String { zahl < 10 ? "0\(zahl)" : "\(zahl)" }

    /// Anteil in Prozent mit einer Nachkommastelle („5,6“).
    static func prozent(_ anteil: Anteil) -> String {
        guard anteil.nenner > 0 else { return keinWert }
        let zehntel = Int((Double(anteil.zaehler) * 1000 / Double(anteil.nenner)).rounded())
        return "\(zehntel / 10),\(zehntel % 10)"
    }

    /// Gregorianischer Kalender mit gesetzter Zone (REGEL.md Abschnitt 5).
    static func kalender(_ zone: String) -> Calendar {
        guard let zeitzone = TimeZone(identifier: zone) else { preconditionFailure("Unbekannte Zone „\(zone)“") }
        var kalender = Calendar(identifier: .gregorian)
        kalender.timeZone = zeitzone
        return kalender
    }

    static let utc = kalender("UTC")

    static func ortsdatum(_ zeit: Date, _ kalender: Calendar) -> Ortsdatum {
        let teile = kalender.dateComponents([.year, .month, .day], from: zeit)
        return Ortsdatum(teile.year ?? 0, teile.month ?? 0, teile.day ?? 0)
    }

    /// Erster Augenblick des Ortsdatums `tag` (P17-R7): `startOfDay`, geprüft; falls Foundation an einer Zeitumstellung
    /// anders rechnet, minutenweise Suche ab 50 Stunden vor dem Foto.
    static func ersterAugenblick(_ tag: Ortsdatum, ab zeit: Date, _ kalender: Calendar) -> Date {
        let kandidat = kalender.startOfDay(for: zeit)
        if ortsdatum(kandidat, kalender) == tag, ortsdatum(kandidat.addingTimeInterval(-1), kalender) < tag { return kandidat }
        var suche = zeit.addingTimeInterval(-50 * 3600)
        while ortsdatum(suche, kalender) < tag { suche = suche.addingTimeInterval(60) }
        return suche
    }

    /// Zeitpunkt aus „JJJJ-MM-TTTHH:MM[:SS]Z“ (REGEL.md Abschnitt 5).
    static func zeit(_ text: String) -> Date {
        precondition(text.hasSuffix("Z"), "Zeit „\(text)“ ohne „Z“")
        let teile = text.dropLast().split(whereSeparator: { "-T:".contains($0) }).compactMap { Int($0) }
        precondition(teile.count == 5 || teile.count == 6, "Zeit „\(text)“ ist nicht ISO 8601")
        let komponenten = DateComponents(year: teile[0], month: teile[1], day: teile[2], hour: teile[3], minute: teile[4],
                                         second: teile.count == 6 ? teile[5] : 0)
        guard let datum = utc.date(from: komponenten) else { preconditionFailure("Zeit „\(text)“ ungültig") }
        return datum
    }

    /// „JJJJ-MM-TTTHH:MM:SSZ“
    static func zeitText(_ datum: Date) -> String {
        let t = utc.dateComponents([.year, .month, .day, .hour, .minute, .second], from: datum)
        let tag = Ortsdatum(t.year ?? 0, t.month ?? 0, t.day ?? 0)
        return "\(tag)T\(zweistellig(t.hour ?? 0)):\(zweistellig(t.minute ?? 0)):\(zweistellig(t.second ?? 0))Z"
    }
}
