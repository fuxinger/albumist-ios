import Foundation

// A159 T2, Sollwert-Referenz `CountsReference`: Stand je Foto (so, ts, ns, nm, ign), Hinweis, „liegt in“, „passt auch in“, Zustand je Vorschlag.
// Nur wegen der Dateilänge aufgeteilt. Regeln: P5-R1 bis R4 mit F1, F2; P11-R5 und R7; P1-R4; P12-R1 bis R3; A1, A2, A3; F3 („Nicht jetzt“).

extension CountsReference {
    /// Ein Album, das ein gezähltes Foto für „sortiert“ braucht (B11 R1, R14, R15; P5-R2), mit seinem Bereich.
    /// `landOrdner`: das Land als Ordner; ein Foto im Reise-Album im Ordner seines Landes gilt für das Land (RF Z33).
    struct Bezug: Sendable {
        var vorschlag: Int
        var bereich: Bereich
        var erfuellt: Bool
        var landOrdner = false
    }

    /// Antwort-abhängige Sicht auf eine `Lage`: gültige Vorschläge, Alben je Foto und je Vorschlag, offen und Zustand je Vorschlag.
    struct Index {
        let lage: Lage
        let alteRegel: Bool
        /// gültige Vorschläge eingeschalteter Bereiche (Reisen ab 5 Fotos mit Ort, P11-R7)
        let vorschlaege: [Vorschlag]
        let fotosJeVorschlag: [[String]]
        let vorschlaegeJeFoto: [String: [Int]]
        let albenMenge: [Set<String>]
        /// A2: nur normale Alben
        let albenJeFoto: [String: [Int]]
        /// A1: je Vorschlag die Alben, die für ihn zählen, die von Albumist zuerst
        let zaehlendeAlben: [[Int]]
        let erledigt: [Bool]
        let offen: [Bool]
        /// Stelle jedes Fotos in der Eingabe, für Listen in fester Reihenfolge
        let fotoNummer: [String: Int]

        init(_ lage: Lage, alteRegel: Bool) {
            self.lage = lage
            self.alteRegel = alteRegel
            var mitOrt: Set<String> = []
            var nummer: [String: Int] = [:]
            let mitNummer = lage.eingabe.fotoSchluessel
            for (stelle, foto) in lage.eingabe.fotos.enumerated() {
                if mitNummer { nummer[foto.id] = stelle }
                if foto.hatOrt { mitOrt.insert(foto.id) }
            }
            fotoNummer = nummer
            let an = lage.eingabe.einstellungen.an
            let gueltig = lage.vorschlaege.filter { vorschlag in
                an.contains(vorschlag.bereich)
                    && (vorschlag.bereich != .reisen || vorschlag.sicher.lazy.filter { mitOrt.contains($0) }.count >= mindestAufnahmenReise)
            }
            vorschlaege = gueltig
            let fotosJe = gueltig.map(CountsReference.fotosVon)
            fotosJeVorschlag = fotosJe
            var jeFoto: [String: [Int]] = [:]
            for (index, fotos) in fotosJe.enumerated() { for foto in fotos { jeFoto[foto, default: []].append(index) } }
            vorschlaegeJeFoto = jeFoto
            albenMenge = lage.alben.map { Set($0.fotos) }
            var albenJeFoto: [String: [Int]] = [:]
            for (index, album) in lage.alben.enumerated() where album.art == .normal {
                for foto in album.fotos { albenJeFoto[foto, default: []].append(index) }
            }
            self.albenJeFoto = albenJeFoto
            let alben = lage.alben
            var albenJeVorschlag: [String: [Int]] = [:]
            for (index, album) in alben.enumerated() {
                if let vorschlag = album.vorschlag, CountsReference.zaehltFuer(album, vorschlag) { albenJeVorschlag[vorschlag, default: []].append(index) }
            }
            let zaehlende = gueltig.map { vorschlag in
                (albenJeVorschlag[vorschlag.id] ?? []).sorted { (alben[$0].vonAlbumist ? 0 : 1, $0) < (alben[$1].vonAlbumist ? 0 : 1, $1) }
            }
            zaehlendeAlben = zaehlende
            let mengen = albenMenge
            let fertig = zaehlende.indices.map { index in
                zaehlende[index].contains { album in fotosJe[index].allSatisfy { mengen[album].contains($0) } }
            }
            erledigt = fertig
            let f30 = lage.eingabe.f30
            offen = gueltig.indices.map { index in Self.istOffen(gueltig[index], erledigt: fertig[index], f30: f30) }
        }

        /// P1-R4 (A4): Bereich an (schon gefiltert), kein zählendes Album enthält ihn ganz, nicht „Nicht jetzt“ oder abgelehnt;
        /// ausgewählt ist offen. A14: ein Stadt-Vorschlag aus zwei Reisen ist nach der F-30-Empfehlung nicht offen.
        static func istOffen(_ vorschlag: Vorschlag, erledigt: Bool, f30: StadtAusZweiReisen) -> Bool {
            guard vorschlag.stand == .offen || vorschlag.stand == .ausgewaehlt, !erledigt else { return false }
            return !(f30 == .empfehlung && vorschlag.stadtAusZweiReisen)
        }

        var antworten: Antworten { lage.antworten }

        func imAlbum(_ vorschlag: Int, _ foto: String) -> Bool {
            zaehlendeAlben[vorschlag].contains { albenMenge[$0].contains(foto) }
        }

        /// Vorschläge, deren Fotos mitzählen: offen, ausgewählt, angelegt; „Nicht jetzt“ nur nach F3 a; abgelehnt nie.
        func relevant(_ vorschlag: Vorschlag) -> Bool {
            switch vorschlag.stand {
            case .offen, .ausgewaehlt: return true
            case .nichtJetzt: return antworten.f3 == .a
            case .abgelehnt: return false
            }
        }

        // MARK: - Foto

        /// Die Alben, die ein Foto für „sortiert“ braucht; leer = nicht mitgezählt (B11 R4–R9; P11-R5: Vielleicht erst genommen).
        func bezuege(_ foto: String) -> [Bezug] {
            let einstellungen = lage.eingabe.einstellungen
            let landAlsOrdner = einstellungen.laenderAlsOrdner && einstellungen.zaehlend.contains(.laenderUndOrte)
                && einstellungen.an.contains(.laenderUndOrte)
            var liste: [Bezug] = []
            for index in vorschlaegeJeFoto[foto] ?? [] where relevant(vorschlaege[index]) {
                let bereich = vorschlaege[index].bereich
                let erfuellt = imAlbum(index, foto)
                if einstellungen.zaehlend.contains(bereich) { liste.append(Bezug(vorschlag: index, bereich: bereich, erfuellt: erfuellt)) }
                if bereich == .reisen && landAlsOrdner {
                    liste.append(Bezug(vorschlag: index, bereich: .laenderUndOrte, erfuellt: erfuellt, landOrdner: true))
                }
            }
            return liste
        }

        /// P5-R1 (A1, A3): Das Foto liegt jetzt im Album, das für seinen Reise-Vorschlag zählt.
        func imReiseAlbum(_ foto: String) -> Bool {
            (vorschlaegeJeFoto[foto] ?? []).contains { vorschlaege[$0].bereich == .reisen && imAlbum($0, foto) }
        }

        /// Nach F1 a genügt ein Album je Bereich; nach F1 b (und nach der alten Regel) braucht es jedes.
        func erfuelltAlle(_ bezuege: [Bezug]) -> Bool {
            if antworten.f1 == .b || alteRegel { return bezuege.allSatisfy(\.erfuellt) }
            let bereiche = Set(bezuege.map(\.bereich))
            return bereiche.allSatisfy { bereich in bezuege.contains { $0.bereich == bereich && $0.erfuellt } }
        }

        /// Die Bezüge, die nach dem Reise-Album noch zählen: F2 a keine; F2 b die anderer Bereiche als Reise, Stadt, Land, Region.
        func nachReiseAlbum(_ bezuege: [Bezug]) -> [Bezug] {
            antworten.f2 == .a ? [] : bezuege.filter { $0.bereich != .reisen && $0.bereich != .laenderUndOrte }
        }

        func stand(_ bezuege: [Bezug], reiseAlbum: Bool) -> String {
            if reiseAlbum { return erfuelltAlle(nachReiseAlbum(bezuege)) ? "so" : "ts" }
            if erfuelltAlle(bezuege) { return "so" }
            return bezuege.contains(where: \.erfuellt) ? "ts" : "ns"
        }

        /// P5-R4: offene Vorschläge, deren Album dem Foto für „sortiert“ fehlt (nach F1 a nur aus Bereichen ohne Album).
        func fehlt(_ bezuege: [Bezug], reiseAlbum: Bool) -> [String] {
            let betrachtet = reiseAlbum ? nachReiseAlbum(bezuege) : bezuege
            let bereicheMitAlbum = Set(betrachtet.filter(\.erfuellt).map(\.bereich))
            let fehlend = betrachtet.filter { bezug in
                !bezug.landOrdner && !bezug.erfuellt
                    && (antworten.f1 == .b || alteRegel || !bereicheMitAlbum.contains(bezug.bereich))
            }
            return namen(fehlend)
        }

        /// P5-R1: „passt auch in“ = offene Vorschläge des Fotos, in deren Album es nicht liegt.
        func passtAuch(_ bezuege: [Bezug]) -> [String] {
            namen(bezuege.filter { !$0.landOrdner && !$0.erfuellt })
        }

        func namen(_ bezuege: [Bezug]) -> [String] {
            var gesehen: Set<Int> = []
            return bezuege.map(\.vorschlag).filter { offen[$0] && gesehen.insert($0).inserted }.map { vorschlaege[$0].name }
        }

        /// Gruppe eines nicht mitgezählten Fotos (B11 R3, R5; P11-R5; A13).
        func gruppe(_ foto: Foto) -> String {
            if foto.zuHause { return "zu Hause" }
            return foto.hatOrt ? "ohne zählenden Vorschlag" : "ohne Ort"
        }

        /// `details`: „liegt in“ und „passt auch in“ ausrechnen (nur für die Schlüssel je Foto); der Hinweis kommt immer.
        func fotoErgebnis(_ foto: Foto, details: Bool) -> FotoErgebnis {
            let namen = { (albenJeFoto[foto.id] ?? []).map { lage.alben[$0].name } }
            if foto.ignoriert { return FotoErgebnis(stand: "ign", liegtIn: details ? namen() : []) }
            let liste = bezuege(foto.id)
            guard !liste.isEmpty else { return FotoErgebnis(stand: "nm", gruppe: gruppe(foto), liegtIn: details ? namen() : []) }
            let reiseAlbum = !alteRegel && imReiseAlbum(foto.id)
            let stand = stand(liste, reiseAlbum: reiseAlbum)
            if stand == "so" {
                return FotoErgebnis(stand: stand, liegtIn: details ? namen() : [], passtAuch: details ? passtAuch(liste) : nil)
            }
            let liegtIn = namen()
            let fehlend = fehlt(liste, reiseAlbum: reiseAlbum)
            let hinweis = liegtIn.isEmpty
                ? "KEIN_ALBUM" : "LIEGT_IN[\(liegtIn.joined(separator: "; "))] + FEHLT[\(fehlend.joined(separator: "; "))]"
            return FotoErgebnis(stand: stand, hinweis: hinweis, liegtIn: liegtIn)
        }

        // MARK: - Vorschlag

        /// P12-R1 bis R3: ANGELEGT nur mit allen Fotos im Album (NEU von Albumist, ERGÄNZT im Album des Nutzers); SCHON_VORHANDEN
        /// nur für ein Album des Nutzers, das Albumist nicht ergänzt hat; sonst OFFEN.
        func zustand(_ vorschlag: Int) -> String {
            for album in zaehlendeAlben[vorschlag] where fotosJeVorschlag[vorschlag].allSatisfy({ albenMenge[album].contains($0) }) {
                if lage.alben[album].vonAlbumist { return "ANGELEGT (NEU)" }
                return lage.alben[album].ergaenztVonAlbumist ? "ANGELEGT (ERGÄNZT)" : "SCHON_VORHANDEN"
            }
            return "OFFEN"
        }

        func vorschlagErgebnis(_ index: Int) -> VorschlagErgebnis {
            let vorschlag = vorschlaege[index]
            let albumIndex = zaehlendeAlben[index].first
            let fotos = fotosJeVorschlag[index]
            let details = lage.eingabe.fotoSchluessel
            return VorschlagErgebnis(
                zustand: zustand(index), offen: offen[index], fotos: fotos.count, vielleicht: vorschlag.vielleicht.count,
                genommen: details ? geordnet(vorschlag.genommen) : [], genommenZahl: vorschlag.genommen.count,
                album: albumIndex.map { details ? geordnet(albenMenge[$0]) : [] }, albumZahl: albumIndex.map { albenMenge[$0].count },
                fehlen: albumIndex.map { album in fotos.lazy.filter { !albenMenge[album].contains($0) }.count },
                rueckgaengigSichtbar: lage.letzterTipp?.vorschlag == vorschlag.id, betrachter: lage.betrachter[vorschlag.id])
        }

        func geordnet(_ menge: Set<String>) -> [String] {
            menge.sorted { (fotoNummer[$0] ?? Int.max, $0) < (fotoNummer[$1] ?? Int.max, $1) }
        }

        /// P1-R3: die offenen geeigneten Vorschläge, die das Startpaket anlegt (welche, vergleicht A6 nicht: hier die ersten).
        func startpaketIds() -> [String] {
            let geeignet = vorschlaege.indices.filter { offen[$0] && vorschlaege[$0].geeignet }.map { vorschlaege[$0].id }
            return Array(geeignet.prefix(startpaketGroesse()))
        }

        func startpaketGroesse() -> Int {
            let einstellungen = lage.eingabe.einstellungen
            let geeignet = vorschlaege.indices.filter { offen[$0] && vorschlaege[$0].geeignet }.count
            let frei = einstellungen.gekauft ? Int.max : max(0, einstellungen.gratis - gratisVerbraucht())
            return min(startpaketHoechstens, frei, geeignet)
        }

        /// Gratis-Alben: jedes Album von Albumist in Fotos; ein leeres nur nach F6 a (F6 b, c: erst mit Fotos).
        func gratisVerbraucht() -> Int {
            lage.alben.filter { $0.vonAlbumist && (!$0.fotos.isEmpty || antworten.f6 == .a) }.count
        }
    }
}
