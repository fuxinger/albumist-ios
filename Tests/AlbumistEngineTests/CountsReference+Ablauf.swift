import Foundation

// A159 T2, Sollwert-Referenz `CountsReference`: spielt die Schritte eines Falls durch (Tipps, Anlegen, Unterbrechung, Zurücknehmen, neuer Lauf).
// Nur wegen der Dateilänge aufgeteilt. Regeln: P11-R3 bis R6 (Tipps, F4, F5), P12-R2 und R5 bis R7 (Auftrag, F6), B11 R20 („Nicht jetzt“).

extension CountsReference {
    /// Ein Album eines Auftrags (P12-R4).
    struct PlanAlbum: Sendable {
        var vorschlag: String
        var albumId: String
        /// das Album hat dieser Auftrag angelegt (NEU); sonst lag es schon in Fotos
        var neuesAlbum: Bool
        /// was der Auftrag in dieses Album legt
        var fotos: [String]
    }

    enum PlanEnde: String, Sendable {
        case fertig = "FERTIG", unterbrochen = "UNTERBROCHEN", beendetGewaehlt = "BEENDET_GEWÄHLT", zurueckgenommen = "ZURÜCKGENOMMEN"
    }

    struct Plan: Sendable {
        var alben: [PlanAlbum]
        var ende: PlanEnde
    }

    /// F5 a: was „Rückgängig“ nach einem Tipp wiederherstellt.
    struct LetzterTipp: Sendable {
        var vorschlag: String
        var genommen: Set<String>
        var album: Album
    }

    enum Tipp: Sendable {
        case tag(String), bild(String)
    }

    /// Der Stand nach den Schritten: Vorschläge, Alben in Fotos, Analyse und der letzte Auftrag.
    struct Lage: Sendable {
        let eingabe: Eingabe
        let antworten: Antworten
        var vorschlaege: [Vorschlag]
        var alben: [Album]
        var analyse: Analyse
        var plan: Plan?
        var letzterTipp: LetzterTipp?
        var betrachter: [String: String] = [:]

        init(_ eingabe: Eingabe, _ antworten: Antworten) {
            self.eingabe = eingabe
            self.antworten = antworten
            vorschlaege = eingabe.vorschlaege
            alben = eingabe.alben
            analyse = eingabe.analyse
            for schritt in eingabe.schritte { spiele(schritt) }
        }

        func vorschlagIndex(_ id: String) -> Int? {
            vorschlaege.firstIndex { $0.id == id }
        }

        /// A1: das Album, das für den Vorschlag zählt; eines von Albumist zuerst.
        func albumIndex(fuer id: String) -> Int? {
            alben.firstIndex { $0.vonAlbumist && CountsReference.zaehltFuer($0, id) }
                ?? alben.firstIndex { CountsReference.zaehltFuer($0, id) }
        }

        mutating func spiele(_ schritt: Schritt) {
            switch schritt {
            case let .tippeTag(vorschlag, tag): tippe(vorschlag, .tag(tag))
            case let .tippeBild(vorschlag, foto): tippe(vorschlag, .bild(foto))
            case .rueckgaengigTipp: rueckgaengigTipp()
            case let .auswaehlen(vorschlag): setze(vorschlag, .ausgewaehlt)
            case let .nichtJetzt(vorschlag): setze(vorschlag, .nichtJetzt)
            case .neuerLauf: neuerLauf()
            default: spieleAuftrag(schritt)
            }
        }

        mutating func spieleAuftrag(_ schritt: Schritt) {
            switch schritt {
            case let .anlegen(ids, unterbrechung): anlegen(ids, unterbrechung)
            case .startpaketAnlegen: anlegen(Index(self, alteRegel: false).startpaketIds(), nil)
            case .restAnlegen: restAnlegen()
            case let .allesZuruecknehmen(bestaetigt): if bestaetigt { allesZuruecknehmen() }
            case let .nurErledigtesBehalten(entfernenBestaetigt): nurErledigtesBehalten(entfernenBestaetigt)
            case let .rueckgaengig(vorschlag, bestaetigt): if bestaetigt { nimmZurueck(vorschlag) }
            default: break
            }
        }

        mutating func setze(_ id: String, _ stand: VorschlagStand) {
            if let index = vorschlagIndex(id) { vorschlaege[index].stand = stand }
        }

        /// P11-R6: Ein neuer Lauf ändert keine Wahl und legt nichts dazu; „Nicht jetzt“ kommt wieder (B11 R20).
        mutating func neuerLauf() {
            for index in vorschlaege.indices where vorschlaege[index].stand == .nichtJetzt { vorschlaege[index].stand = .offen }
            analyse.lauf += 1
        }

        // MARK: - Tipps (P11-R3, F4, F5)

        mutating func tippe(_ id: String, _ tipp: Tipp) {
            guard let index = vorschlagIndex(id) else { return }
            let vorher = vorschlaege[index].genommen
            betrachter[id] = nil
            switch tipp {
            case let .tag(tag): tippeTag(index, tag)
            case let .bild(foto): tippeBild(index, foto)
            }
            uebernimmInsAlbum(index, vorher)
        }

        /// Ein Tipp auf einen Tag nimmt alle Vielleicht-Fotos des Tages; F4 a: sind schon alle genommen, nimmt er sie heraus.
        mutating func tippeTag(_ index: Int, _ tag: String) {
            let ids = Set(vorschlaege[index].vielleicht.filter { $0.tag == tag }.map(\.id))
            if antworten.f4 == .a && ids.isSubset(of: vorschlaege[index].genommen) {
                vorschlaege[index].genommen.subtract(ids)
            } else {
                vorschlaege[index].genommen.formUnion(ids)
            }
        }

        /// Ein Tipp auf ein genommenes Bild nimmt es heraus; auf ein nicht genommenes: F4 a nimmt es, F4 b zeigt es nur.
        mutating func tippeBild(_ index: Int, _ foto: String) {
            if vorschlaege[index].genommen.contains(foto) {
                vorschlaege[index].genommen.remove(foto)
            } else if antworten.f4 == .a {
                vorschlaege[index].genommen.insert(foto)
            } else {
                betrachter[vorschlaege[index].id] = foto
            }
        }

        /// F5: Ist das Album des Vorschlags schon da, kommen die Fotos (a) sofort hinein, mit „Rückgängig“ bis zum nächsten Tipp;
        /// (b) erst mit dem nächsten Anlegen („Ergänzen“).
        mutating func uebernimmInsAlbum(_ index: Int, _ vorher: Set<String>) {
            letzterTipp = nil
            let id = vorschlaege[index].id
            guard antworten.f5 == .a, let albumIndex = albumIndex(fuer: id) else { return }
            letzterTipp = LetzterTipp(vorschlag: id, genommen: vorher, album: alben[albumIndex])
            let jetzt = vorschlaege[index].genommen
            let drin = Set(alben[albumIndex].fotos)
            let neu = vorschlaege[index].vielleicht.map(\.id).filter { jetzt.contains($0) && !vorher.contains($0) && !drin.contains($0) }
            lege(neu, in: albumIndex)
            if alben[albumIndex].vonAlbumist {
                let weg = vorher.subtracting(jetzt)
                alben[albumIndex].fotos.removeAll { weg.contains($0) }
            }
        }

        mutating func rueckgaengigTipp() {
            guard let tipp = letzterTipp, let index = vorschlagIndex(tipp.vorschlag) else { return }
            vorschlaege[index].genommen = tipp.genommen
            if let albumIndex = alben.firstIndex(where: { $0.id == tipp.album.id }) { alben[albumIndex] = tipp.album }
            letzterTipp = nil
        }

        // MARK: - Auftrag (P12)

        /// Legt Fotos in ein Album; in ein Album des Nutzers heißt das „ergänzt“ (P12-R1).
        mutating func lege(_ fotos: [String], in albumIndex: Int) {
            guard !fotos.isEmpty else { return }
            alben[albumIndex].fotos += fotos
            if !alben[albumIndex].vonAlbumist { alben[albumIndex].ergaenztVonAlbumist = true }
        }

        /// Ein Auftrag: je Vorschlag ein neues Album mit sicheren und genommenen Fotos (P11-R4) oder die fehlenden Fotos in sein
        /// Album; ein Vorschlag ohne Änderung kommt nicht hinein (P12-R3, R4).
        mutating func anlegen(_ ids: [String], _ unterbrechung: Unterbrechung?) {
            var auftrag = Plan(alben: [], ende: unterbrechung == nil ? .fertig : .unterbrochen)
            for id in ids {
                guard let index = vorschlagIndex(id) else { continue }
                let soll = CountsReference.fotosVon(vorschlaege[index])
                let nummer = auftrag.alben.count
                let ausfuehren = unterbrechung.map { nummer < $0.fertig } ?? true
                let leerAnlegen = unterbrechung.map { nummer == $0.fertig && $0.leerAngelegt } ?? false
                if let albumIndex = albumIndex(fuer: id) {
                    let drin = Set(alben[albumIndex].fotos)
                    let fehlend = soll.filter { !drin.contains($0) }
                    guard !fehlend.isEmpty else { continue }
                    auftrag.alben.append(PlanAlbum(vorschlag: id, albumId: alben[albumIndex].id, neuesAlbum: false, fotos: fehlend))
                    if ausfuehren { lege(fehlend, in: albumIndex) }
                } else {
                    let albumId = "A(\(id))"
                    auftrag.alben.append(PlanAlbum(vorschlag: id, albumId: albumId, neuesAlbum: true, fotos: soll))
                    if ausfuehren || leerAnlegen {
                        alben.append(Album(id: albumId, name: vorschlaege[index].name, vonAlbumist: true, vorschlag: id,
                                           fotos: ausfuehren ? soll : []))
                    }
                }
            }
            plan = auftrag
        }

        /// P12-R5: „Rest anlegen“ füllt jedes nicht fertige Album des Auftrags, auch ein eigenes leeres (DEC Z37).
        mutating func restAnlegen() {
            guard var auftrag = plan else { return }
            for nummer in auftrag.alben.indices {
                let eintrag = auftrag.alben[nummer]
                guard let index = vorschlagIndex(eintrag.vorschlag) else { continue }
                let soll = CountsReference.fotosVon(vorschlaege[index])
                if let albumIndex = alben.firstIndex(where: { $0.id == eintrag.albumId }) {
                    let drin = Set(alben[albumIndex].fotos)
                    let fehlend = soll.filter { !drin.contains($0) }
                    lege(fehlend, in: albumIndex)
                    let bekannt = Set(eintrag.fotos)
                    auftrag.alben[nummer].fotos += fehlend.filter { !bekannt.contains($0) }
                } else {
                    alben.append(Album(id: eintrag.albumId, name: vorschlaege[index].name, vonAlbumist: true,
                                       vorschlag: eintrag.vorschlag, fotos: soll))
                    auftrag.alben[nummer].fotos = soll
                }
            }
            auftrag.ende = .fertig
            plan = auftrag
        }

        /// P12-R7: entfernt die Alben, die der Auftrag angelegt hat, und nimmt hinzugefügte Fotos aus den übrigen.
        mutating func allesZuruecknehmen() {
            guard var auftrag = plan else { return }
            for eintrag in auftrag.alben { nimmZurueck(eintrag) }
            auftrag.ende = .zurueckgenommen
            plan = auftrag
        }

        mutating func nimmZurueck(_ eintrag: PlanAlbum) {
            guard let albumIndex = alben.firstIndex(where: { $0.id == eintrag.albumId }) else { return }
            if eintrag.neuesAlbum {
                alben.remove(at: albumIndex)
                return
            }
            let weg = Set(eintrag.fotos)
            alben[albumIndex].fotos.removeAll { weg.contains($0) }
            alben[albumIndex].ergaenztVonAlbumist = false
        }

        /// Rückgängig für einen Vorschlag: sein Eintrag im letzten Auftrag, sonst sein Album von Albumist.
        mutating func nimmZurueck(_ vorschlag: String) {
            if let eintrag = plan?.alben.first(where: { $0.vorschlag == vorschlag }) {
                nimmZurueck(eintrag)
            } else if let albumIndex = alben.firstIndex(where: { $0.vonAlbumist && $0.vorschlag == vorschlag }) {
                alben.remove(at: albumIndex)
            }
        }

        /// P12-R6 und F6: eine Wahl, kein Fehler; F6 c entfernt ein leeres Album dieses Auftrags, wenn der Nutzer bestätigt.
        mutating func nurErledigtesBehalten(_ entfernenBestaetigt: Bool) {
            guard var auftrag = plan else { return }
            auftrag.ende = .beendetGewaehlt
            if antworten.f6 == .c && entfernenBestaetigt {
                let neue = Set(auftrag.alben.filter(\.neuesAlbum).map(\.albumId))
                alben.removeAll { neue.contains($0.id) && $0.vonAlbumist && $0.fotos.isEmpty }
            }
            plan = auftrag
        }
    }

    /// A1: Ein Album zählt für einen Vorschlag, wenn Albumist es für ihn angelegt hat oder der Abgleich es ihm zuordnet
    /// („schon vollständig“, „wird ergänzt“, „mehrere passende“ ab 80 %); nie „Ähnliches Album“, nie ein nicht bearbeitbares.
    static func zaehltFuer(_ album: Album, _ vorschlag: String) -> Bool {
        guard album.vorschlag == vorschlag, album.art == .normal else { return false }
        if album.vonAlbumist { return true }
        guard album.bearbeitbar, let abgleich = album.abgleich else { return false }
        switch abgleich {
        case .schonVollstaendig, .wirdErgaenzt: return true
        case .mehrerePassende: return album.anteilProzent >= mehrerePassendeAb
        case .aehnlich: return false
        }
    }

    /// P11-R4: sichere und genommene Fotos eines Vorschlags.
    static func fotosVon(_ vorschlag: Vorschlag) -> [String] {
        vorschlag.sicher + vorschlag.vielleicht.map(\.id).filter { vorschlag.genommen.contains($0) }
    }
}
