import Foundation

// A159 T1, Sollwert-Referenz `TravelReference` (nur wegen der Dateilänge aufgeteilt): die Länder-, Heimatland- und Städte-Regeln
// (Punkt 4); P4-R5 „Reiner Umstieg“ nach P4-R5-NEU.md, die Aufenthalte dazu in `TravelReference+Umstieg.swift`.

extension TravelReference {
    /// Länder-, Heimatland- und Städte-Regeln unter einer Antwort (P4-R3 bis R9, R11, R13, R14).
    struct Laenderregel {
        let vorbereitung: Vorbereitung
        let antworten: Antworten
        let jetzigesLand: String?
        let angetippt: Set<String>

        init(_ vorbereitung: Vorbereitung, _ antworten: Antworten) {
            self.vorbereitung = vorbereitung
            self.antworten = antworten
            let eingabe = vorbereitung.eingabe
            let karte = antworten.f5 == .b ? eingabe.tabellen.gebietZuStaat : [:]
            jetzigesLand = jetzigesZuhause(eingabe.zuhause).map { karte[$0.land] ?? $0.land }
            angetippt = Set(eingabe.angetippteUmstiege.map { karte[$0] ?? $0 })
        }

        /// Ländercode, unter F5 b der Staat eines Gebiets mit eigenem Code.
        func code(_ land: String?) -> String? {
            guard let land else { return nil }
            return antworten.f5 == .b ? (vorbereitung.eingabe.tabellen.gebietZuStaat[land] ?? land) : land
        }

        /// Das Zuhause, dessen Zeitraum das Ortsdatum enthält.
        func zuhause(am datum: Ortsdatum?) -> Zuhause? {
            geltendesZuhause(vorbereitung.eingabe.zuhause, am: datum)
        }

        /// P4-R4 mit F2; ohne bekanntes Zuhause kein Heimatland (A2).
        func imHeimatland(_ foto: Foto, _ land: String) -> Bool {
            let damals = zuhause(am: vorbereitung.datum[foto.id]).flatMap { code($0.land) }
            switch antworten.f2 {
            case .a: return damals == land
            case .b: return land == jetzigesLand || damals == land
            case .c: return vorbereitung.eingabe.zuhause.contains { code($0.land) == land }
            }
        }

        func auswerten(_ reise: Reise) -> ReiseLaender {
            // P4-R2 c: Fotos von zu Hause sind nie Reisefotos; P4-R6: aus dem Flugzeug nie ein Land, nie eine Stadt.
            let boden = reise.fotoIds.compactMap { vorbereitung.fotos[$0] }.filter { !$0.zuHause && !$0.imFlugzeug }
            var kandidaten: [String: [Foto]] = [:]
            var heimat: Set<String> = []
            for foto in boden {
                guard let land = code(foto.land) else { continue }
                if imHeimatland(foto, land) { heimat.insert(land) } else { kandidaten[land, default: []].append(foto) }
            }
            // P4-R5 (neu): Die Fotos der Aufenthalte eines reinen Umstiegs zählen nicht; schraffiert erscheint das Land, wenn es
            // ohne die Regel besucht wäre (alle Fotos in C zusammen, C31). Ein Tipp zählt es doch, seine Fotos dann wie
            // gewöhnliche (A4). Fotos in C ohne Koordinaten gehören zu keinem Aufenthalt und zählen immer.
            let umstieg = umstiege(reise, Set(kandidaten.keys), heimat: heimat)
            // E30-168 (L1, L2): Ob man dort war, sagen alle Fotos; gezeigt wird das Land nur, solange noch eins davon in der Reise ist.
            func zaehlt(_ fotos: [Foto], _ mindestens: Int) -> Bool {
                fotos.count >= mindestens && fotos.contains { !reise.herausgenommen.contains($0.id) }
            }
            let genug = Set(kandidaten.filter { zaehlt($0.value, antworten.minLand) }.keys)
            let besucht = Set(kandidaten.filter { _, fotos in
                zaehlt(fotos.filter { !umstieg.fotoIds.contains($0.id) }, antworten.minLand)
            }.keys)
            // P4-R7: Städte aus denselben Fotos (ohne reinen Umstieg), Heimatland eingeschlossen, der Ort des Zuhauses nie.
            var jeStadt: [String: [Foto]] = [:]
            for foto in boden where !umstieg.fotoIds.contains(foto.id) {
                guard let ort = foto.ort, !ort.isEmpty else { continue }
                if let damals = zuhause(am: vorbereitung.datum[foto.id]), damals.land == foto.land, damals.ort == ort { continue }
                jeStadt["\(foto.land ?? foto.gebiet ?? "?")/\(ort)", default: []].append(foto)
            }
            let staedte = Set(jeStadt.filter { zaehlt($0.value, antworten.minStadt) }.keys)
            let uebrig = boden.filter { !reise.herausgenommen.contains($0.id) }
            return ReiseLaender(besucht: besucht, waereBesucht: genug.intersection(umstieg.laender).subtracting(besucht),
                                staedte: staedte, heimat: heimat, ordner: ordner(uebrig, besucht), aufenthalte: umstieg.texte)
        }

        /// P4-R5 (neu) für die Länder `kandidaten` (nicht Heimatland) einer Reise: reine Umstiege (nicht angetippt), ihre
        /// Fotos und die Kontrolltexte der Aufenthalte (`UmstiegsLage.texte`, dazu je Kandidat und Aufenthalt „….art“).
        func umstiege(_ reise: Reise, _ kandidaten: Set<String>, heimat: Set<String>) -> Umstiege {
            let lage = (antworten.f5 == .b ? vorbereitung.lageGebiet : vorbereitung.lage)[reise.id] ?? UmstiegsLage()
            var ergebnis = Umstiege(texte: lage.texte)
            for land in kandidaten {
                guard let aufenthalte = lage.jeLand[land] else { continue }
                // U5: Die Reise war auch woanders (sonst war C das Ziel): in einem dritten Land und dort länger als Stunden an
                // einem Flughafen, ebenso in einem Gebiet, oder irgendwo ohne Land und Gebiet. Fotos im Heimatland und Stunden an einem Flughafen im Ausland
                // liegen auf dem Weg (Auftrag Z388 vom 22.12.2026, vor dem Bau; Regel 5 aus E30-106).
                let imGebiet = !lage.gebiete.allSatisfy { $0.nurAmFlughafen(antworten.f8) }
                let u5 = lage.ohneLand > 0 || imGebiet || lage.jeLand.contains { anderes, dort in
                    anderes != land && !heimat.contains(anderes) && !dort.allSatisfy { $0.nurAmFlughafen(antworten.f8) }
                }
                for (index, aufenthalt) in aufenthalte.enumerated() {
                    ergebnis.texte["\(reise.id).\(land)#\(index + 1).art"] = aufenthalt.art(antworten, u5: u5)
                }
                // Regel 5 aus E30-106 (Fuchs 22.12.2026) statt U5: ein paar Stunden an einem Flughafen und zurück.
                let nurStunden = aufenthalte.allSatisfy(\.einPaarStunden)
                guard !angetippt.contains(land), reinerUmstieg(aufenthalte, u5: u5 || nurStunden) else { continue }
                ergebnis.laender.insert(land)
                ergebnis.fotoIds.formUnion(aufenthalte.flatMap(\.fotoIds))
            }
            // Regel 5 aus E30-106 im Heimatland: Eine Reise nur aus ein paar Stunden an einem Flughafen besucht auch dort keine Stadt.
            if lage.ohneLand == 0, lage.gebiete.isEmpty, lage.jeLand.count == 1, let (land, aufenthalte) = lage.jeLand.first, heimat == [land],
               reinerUmstieg(aufenthalte, u5: aufenthalte.allSatisfy(\.einPaarStunden)) {
                ergebnis.fotoIds.formUnion(aufenthalte.flatMap(\.fotoIds))
            }
            return ergebnis
        }

        /// P4-R5 (neu): C ist in der Reise ein reiner Umstieg, wenn U5 gilt (oder Regel 5, siehe oben) und jeder Aufenthalt in C ein Umstieg ist
        /// (U1–U4; F9 b: oder eine Durchreise, P4-R14).
        func reinerUmstieg(_ aufenthalte: [Aufenthalt], u5: Bool) -> Bool {
            u5 && !aufenthalte.isEmpty && aufenthalte.allSatisfy { aufenthalt in
                aufenthalt.istUmstieg(antworten) || (antworten.f9 == .b && aufenthalt.istDurchreise(antworten.f8))
            }
        }

        /// F4: (a) Land mit den meisten Fotos am Boden, Heimatland eingeschlossen (Gleichstand: früheres erstes Foto, dann
        /// Code); (b) „Rundreisen“, wenn die Reise zwei oder mehr Länder besucht (P4-R9), sonst wie (a).
        func ordner(_ boden: [Foto], _ besucht: Set<String>) -> String? {
            if antworten.f4 == .b && besucht.count >= 2 { return TravelReference.rundreisen }
            var anzahl: [String: Int] = [:], erstes: [String: Date] = [:]
            for foto in boden {
                guard let land = code(foto.land) else { continue }
                anzahl[land, default: 0] += 1
                erstes[land] = Swift.min(erstes[land] ?? foto.zeitUTC, foto.zeitUTC)
            }
            return anzahl.keys.min { links, rechts in
                let (anzahlLinks, anzahlRechts) = (anzahl[links] ?? 0, anzahl[rechts] ?? 0)
                if anzahlLinks != anzahlRechts { return anzahlLinks > anzahlRechts }
                let (erstesLinks, erstesRechts) = (erstes[links] ?? .distantFuture, erstes[rechts] ?? .distantFuture)
                return erstesLinks != erstesRechts ? erstesLinks < erstesRechts : links < rechts
            }
        }

        /// P4-R13 mit F6 (eine Reise ohne bereistes Land).
        func filmEnde(_ laender: ReiseLaender) -> String {
            if !laender.besucht.isEmpty { return "\(laender.besucht.count)" }
            switch antworten.f6 {
            case .a: return "keine Zahl"
            case .b: return "0"
            case .c: return laender.heimat.isEmpty ? "keine Zahl" : "Heimatland " + laender.heimat.sorted().joined(separator: ",")
            }
        }
    }

    /// Reine Umstiege einer Reise unter einer Antwort (P4-R5 neu).
    struct Umstiege {
        var laender: Set<String> = []
        /// Fotos ihrer Aufenthalte: zählen nicht für Länder und Städte (P4-R3, P4-R7)
        var fotoIds: Set<String> = []
        var texte: [String: String]
    }
}
