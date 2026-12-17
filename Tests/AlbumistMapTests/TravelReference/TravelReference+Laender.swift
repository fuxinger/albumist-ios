import Foundation

// A159 T1, Sollwert-Referenz `TravelReference` (nur wegen der Dateilänge aufgeteilt): die Länder-, Heimatland- und Städte-Regeln (Punkt 4).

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
            guard let datum else { return nil }
            return vorbereitung.eingabe.zuhause.first { $0.von <= datum && ($0.bis.map { datum <= $0 } ?? true) }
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
            // P4-R5: Ein Tipp auf ein Umstiegsland zählt es doch; seine Fotos zählen dann wie gewöhnliche (A4).
            let umstieg = Set(kandidaten.filter { !angetippt.contains($0.key) && reinerUmstieg($0.key, $0.value, boden) }.keys)
            let genug = Set(kandidaten.filter { $0.value.count >= antworten.minLand }.keys)
            // P4-R7: Städte aus denselben Fotos (ohne Umstieg), Heimatland eingeschlossen, der Ort des Zuhauses nie.
            var jeStadt: [String: Int] = [:]
            for foto in boden {
                guard let ort = foto.ort, !ort.isEmpty else { continue }
                if let land = code(foto.land), umstieg.contains(land) { continue }
                if let damals = zuhause(am: vorbereitung.datum[foto.id]), damals.land == foto.land, damals.ort == ort { continue }
                jeStadt["\(foto.land ?? foto.gebiet ?? "?")/\(ort)", default: 0] += 1
            }
            let staedte = Set(jeStadt.filter { $0.value >= antworten.minStadt }.keys)
            let besucht = genug.subtracting(umstieg)
            return ReiseLaender(besucht: besucht, waereBesucht: genug.intersection(umstieg), staedte: staedte, heimat: heimat,
                                ordner: ordner(boden, besucht))
        }

        /// P4-R5 (A3, U1–U3, Zahlen nach F8) und F9 b: Ist `land` in dieser Reise ein reiner Umstieg?
        func reinerUmstieg(_ land: String, _ imLand: [Foto], _ boden: [Foto]) -> Bool {
            // U3: Die Reise hat außerdem Fotos am Boden außerhalb des Landes (sonst war es das Ziel).
            let draussen = boden.contains { foto in code(foto.land).map { $0 != land } ?? (foto.gebiet != nil) }
            // U1 (Teil): alle am selben Ort.
            guard draussen, let ort = imLand.first?.ort, imLand.allSatisfy({ $0.ort == ort }) else { return false }
            let ortsdaten = Set(imLand.map { vorbereitung.datum[$0.id] })
            let ohneNacht = ortsdaten.count == 1 && !ortsdaten.contains(nil)
            let zeiten = imLand.map(\.zeitUTC)
            let spanne = (zeiten.max() ?? .distantPast).timeIntervalSince(zeiten.min() ?? .distantPast)
            // U1: am Flughafen (F8 b, d: auch Bahnhof); U2: unter 24 Stunden (F8 a, b) oder keine Nacht (F8 c, d).
            let amFlughafen = imLand.allSatisfy { $0.flughafen || (antworten.f8.auchBahnhof && $0.bahnhof) }
            let kurz = antworten.f8.keineNacht ? ohneNacht : spanne < 24 * 3600
            if amFlughafen && kurz { return true }
            // F9 b: Durchreise auf dem Landweg zählt nicht, wenn ohne Nacht und nur an einem Ort.
            return antworten.f9 == .b && ohneNacht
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
}
