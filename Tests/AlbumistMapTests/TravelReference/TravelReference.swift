import Foundation

// Sollwert-Referenz zu A159 Punkt 4 (welche Reisen, Länder und Städte zählen) und Punkt 17 (Tage einer Reise nach
// Ortszeit), allein aus REGEL.md (Teil 1, Stand 17.12.2026) und P4-R5-NEU.md (P4-R5 „Reiner Umstieg“ neu gefasst, mit
// F8, F9, F11) umgesetzt, ohne App-Code. Kein Tor (E30-51): Jede Abweichung der App wird ein Befund mit Test. Nur
// Foundation; alle Typen liegen im Namensraum `TravelReference`.
// Offene Fragen F1–F11: `rechne(_:_:)` nimmt die Antworten als Parameter; `rechneAlle(_:)` rechnet alle Antworten durch,
// ein Wert, der von einer Antwort abhängt, heißt dort „ungemessen“. Gewählte Lesarten: NOTIZEN.md („bitte prüfen“), zu
// P4-R5 (neu) der Kopf von `TravelReference+Umstieg.swift`.
// Die Reisen sind gegeben; erkannt werden sie hier nicht (REGEL.md Abschnitt 5).

enum TravelReference {
    static let ungemessen = "ungemessen"
    static let keinWert = "kein Wert"
    static let rundreisen = "Rundreisen"

    // MARK: - Ortsdatum (P17-R1)

    /// Kalenderdatum auf der Uhr einer Zone, als (Jahr, Monat, Tag).
    struct Ortsdatum: Hashable, Comparable, Sendable, CustomStringConvertible {
        var jahr: Int
        var monat: Int
        var tag: Int

        init(_ jahr: Int, _ monat: Int, _ tag: Int) {
            self.jahr = jahr
            self.monat = monat
            self.tag = tag
        }

        /// „JJJJ-MM-TT“ (REGEL.md Abschnitt 5).
        init(_ text: String) {
            let teile = text.split(separator: "-").compactMap { Int($0) }
            precondition(teile.count == 3, "Datum „\(text)“ ist nicht JJJJ-MM-TT")
            self.init(teile[0], teile[1], teile[2])
        }

        var description: String { "\(jahr)-\(TravelReference.zweistellig(monat))-\(TravelReference.zweistellig(tag))" }

        /// Fortlaufende Tageszahl im gregorianischen Kalender, nur für Abstände in Kalendertagen (P17-R5, P17-R6).
        var tageszahl: Int {
            let jahrAbMaerz = monat <= 2 ? jahr - 1 : jahr
            let era = (jahrAbMaerz >= 0 ? jahrAbMaerz : jahrAbMaerz - 399) / 400
            let jahrDerEra = jahrAbMaerz - era * 400
            let tagImJahr = (153 * (monat + (monat > 2 ? -3 : 9)) + 2) / 5 + tag - 1
            let tagDerEra = jahrDerEra * 365 + jahrDerEra / 4 - jahrDerEra / 100 + tagImJahr
            return era * 146_097 + tagDerEra - 719_468
        }

        static func < (lhs: Ortsdatum, rhs: Ortsdatum) -> Bool {
            (lhs.jahr, lhs.monat, lhs.tag) < (rhs.jahr, rhs.monat, rhs.tag)
        }
    }

    // MARK: - Eingabe (REGEL.md Abschnitt 5)

    struct Zuhause: Sendable {
        /// ISO-3166-1 alpha-2
        var land: String
        var ort: String
        /// IANA-Name
        var zone: String
        var von: Ortsdatum
        /// leer = bis heute
        var bis: Ortsdatum?
        /// Breite und Länge in Grad (P4-R5-NEU.md Abschnitt 6, A16)
        var breite: Double
        var laenge: Double

        var punkt: Punkt { Punkt(breite: breite, laenge: laenge) }
    }

    struct Foto: Sendable {
        var id: String
        var zeitUTC: Date
        /// IANA-Name oder leer
        var zone: String?
        /// Ländercode oder leer
        var land: String?
        /// Name eines umstrittenen Gebiets oder leer (P4-R11)
        var gebiet: String?
        /// Stadt oder leer
        var ort: String?
        /// Breite und Länge in Grad oder leer (P4-R5-NEU.md Abschnitt 6, A16)
        var breite: Double?
        var laenge: Double?
        var flughafen = false
        /// Am Flughafen (U1), aber nicht am Gebäude: weiter als 1,5 km von seiner Mitte (Regel 5 aus E30-106)
        var nurUmkreis = false
        var imFlugzeug = false
        var zuHause = false

        /// „Foto ohne Ort“ (P17-R3): weder Land noch Gebiet noch Stadt noch Koordinaten.
        var hatOrt: Bool { land != nil || gebiet != nil || ort != nil || punkt != nil }

        /// Koordinaten, wenn Breite und Länge bekannt sind.
        var punkt: Punkt? {
            guard let breite, let laenge else { return nil }
            return Punkt(breite: breite, laenge: laenge)
        }
    }

    enum WarstDuDabei: String, Sendable { case ja, nein, nichtGefragt }

    struct Reise: Sendable {
        var id: String
        var fotoIds: [String]
        var inDeineReisen = true
        var warstDuDabei = WarstDuDabei.nichtGefragt
        /// Ort vom Nutzer mit „Keine Reise, hier bin ich öfter“ markiert (P4-R2 b).
        var keineReise = false
        /// Vom Nutzer aus der Reise genommene Fotos („Aus Vorschlag entfernen“; E30-168, `sortly-review/z599/SOLLWERTE.md`, L1 bis L7):
        /// Sie sagen weiter, wo die Reise war und ob man dort nur umgestiegen ist, und sonst nichts von ihr.
        var herausgenommen: Set<String> = []

        /// Die Fotos, die noch zur Reise gehören.
        var uebrig: [String] { fotoIds.filter { !herausgenommen.contains($0) } }
    }

    struct Schnitt: Sendable {
        var reiseId: String
        /// „Neue Reise ab diesem Tag“ (Ortsdatum)
        var tag: Ortsdatum
    }

    struct Tabellen: Sendable {
        /// die 195 Staaten (P4-R11)
        var staaten: Set<String>
        /// für F5 b, z. B. HK→CN
        var gebietZuStaat: [String: String]
        /// je Code ein Kontinent (A5)
        var kontinent: [String: String]
        /// F5 c: Nenner „alle Ländercodes (249)“
        var alleLaendercodes = 249
    }

    struct Eingabe: Sendable {
        var zuhause: [Zuhause]
        var fotos: [Foto]
        var reisen: [Reise]
        var angetippteUmstiege: Set<String> = []
        /// darf nichts ändern (P17-R2); nur für die Kontrolle `kontrolleNachIPhoneZeit`
        var iPhoneZone = "Europe/Berlin"
        /// Liste statt eines Schnitts, damit ein Fall mehrere Tage prüfen kann (C23, C25).
        var schnitte: [Schnitt] = []
        var tabellen: Tabellen
    }

    // MARK: - Antworten auf F1–F11 (REGEL.md Abschnitt 3; F8, F9 und F11 nach P4-R5-NEU.md Abschnitt 4)

    /// F1: (a) jede erkannte Reise; (b) genau die Reisen in „Deine Reisen“ (Empfehlung).
    enum FrageF1: String, CaseIterable, Sendable { case a, b }
    /// F2: Heimatland nach Umzug: (a) je Zeitraum; (b) das jetzige nie, ein früheres außerhalb seiner Wohnzeit (Empfehlung);
    /// (c) kein je bewohntes Land.
    enum FrageF2: String, CaseIterable, Sendable { case a, b, c }
    /// F3: (a) 1 Foto für Land und Stadt; (b) `min` für beide (Empfehlung); (c) Land `min`, Stadt 1.
    enum FrageF3: String, CaseIterable, Sendable { case a, b, c }
    /// F4: Ordner einer Reise durch zwei Länder: (a) Land mit den meisten Fotos am Boden (Empfehlung); (b) „Rundreisen“.
    enum FrageF4: String, CaseIterable, Sendable { case a, b }
    /// F5: Gebiete mit eigenem Ländercode: (a) in „N Länder“, im Anteil nicht (Empfehlung); (b) für ihren Staat;
    /// (c) Nenner alle Ländercodes.
    enum FrageF5: String, CaseIterable, Sendable { case a, b, c }
    /// F6: Film-Ende ohne Land: (a) keine Zahl (Empfehlung); (b) „0 Länder“; (c) das Heimatland nennen, ohne es zu zählen.
    enum FrageF6: String, CaseIterable, Sendable { case a, b, c }
    /// F7: Schnitt bei rückwärts laufenden Ortsdaten: (a) ein Zeitpunkt (Empfehlung); (b) je Foto nach Ortsdatum.
    enum FrageF7: String, CaseIterable, Sendable { case a, b }
    /// F8 (neu), „ohne Übernachtung“ (U3): (a) vom ersten bis zum letzten Foto des Aufenthalts weniger als 24 Stunden
    /// (Empfehlung); (b) alle Fotos des Aufenthalts an einem Ortsdatum.
    enum FrageF8: String, CaseIterable, Sendable { case a, b }
    /// F9 (neu), Durchreise auf dem Landweg (P4-R14): (a) zählt als besucht (Empfehlung); (b) erscheint wie ein Umstieg
    /// schraffiert, ein Tipp zählt sie.
    enum FrageF9: String, CaseIterable, Sendable { case a, b }
    /// F10: Fotos aus dem Flugzeug: (a) zählen für die Tage nach der Ortszeit unter dem Flugzeug (Empfehlung); (b) nicht.
    enum FrageF10: String, CaseIterable, Sendable { case a, b }
    /// F11 (neu), „zwischen zwei Flügen“ (U4): (a) beide Seiten des Aufenthalts sind Flug-Seiten (Empfehlung); (b) eine
    /// Flug-Seite genügt.
    enum FrageF11: String, CaseIterable, Sendable { case a, b }

    struct Antworten: Equatable, Sendable {
        var f1 = FrageF1.b
        var f2 = FrageF2.b
        var f3 = FrageF3.b
        var f4 = FrageF4.a
        var f5 = FrageF5.a
        var f6 = FrageF6.a
        var f7 = FrageF7.a
        var f8 = FrageF8.a
        var f9 = FrageF9.a
        var f10 = FrageF10.a
        var f11 = FrageF11.a
        /// MIN (Standard 3); F3 legt fest, wo er gilt.
        var min = 3

        static let empfehlung = Antworten()

        var minLand: Int { f3 == .a ? 1 : min }
        var minStadt: Int { f3 == .b ? min : 1 }

        func mit<Wert>(_ pfad: WritableKeyPath<Antworten, Wert>, _ wert: Wert) -> Antworten {
            var kopie = self
            kopie[keyPath: pfad] = wert
            return kopie
        }

        /// Alle Antworten, die Länder, Städte, Reisen, Film-Ende, Ordner und „Tage längste Reise“ ändern (alles außer F7):
        /// 2 · 3 · 3 · 2 · 3 · 3 · 2 · 2 · 2 · 2 = 5184.
        static func alleFuerKern(min: Int) -> [Antworten] {
            var liste = [Antworten(min: min)]
            liste = jede(liste, \.f1)
            liste = jede(liste, \.f2)
            liste = jede(liste, \.f3)
            liste = jede(liste, \.f4)
            liste = jede(liste, \.f5)
            liste = jede(liste, \.f6)
            liste = jede(liste, \.f8)
            liste = jede(liste, \.f9)
            liste = jede(liste, \.f10)
            return jede(liste, \.f11)
        }

        /// Jede Antwort der Liste mit jedem Buchstaben einer Frage.
        static func jede<Frage: CaseIterable>(_ liste: [Antworten], _ pfad: WritableKeyPath<Antworten, Frage>) -> [Antworten] {
            liste.flatMap { antworten in Frage.allCases.map { antworten.mit(pfad, $0) } }
        }

        /// Alle Antworten, die Tage und Schnitte ändern (F7, F10).
        static func alleFuerTage(min: Int) -> [Antworten] {
            FrageF7.allCases.flatMap { f7 in FrageF10.allCases.map { f10 in Antworten(f7: f7, f10: f10, min: min) } }
        }
    }

    // MARK: - Ausgabe (REGEL.md Abschnitt 5)

    struct Anteil: Equatable, Sendable {
        var zaehler: Int
        var nenner: Int
    }

    struct TagEintrag: Equatable, Sendable {
        var datum: Ortsdatum
        /// in Aufnahme-Reihenfolge (UTC)
        var fotoIds: [String]
    }

    /// Länder, Städte und Ordner einer Reise (P4-R3 bis R9, R13; F4).
    struct ReiseLaender: Sendable {
        var besucht: Set<String>
        /// reiner Umstieg, der ohne die Regel besucht wäre (Kandidat für „schraffiert“)
        var waereBesucht: Set<String>
        var staedte: Set<String>
        /// Heimatland-Codes unter den Fotos am Boden (für F6 c)
        var heimat: Set<String>
        var ordner: String?
        /// Kontrolle zu P4-R5 (neu): Aufenthalte dieser Reise als Text
        var aufenthalte: [String: String]
    }

    struct KernTeil: Sendable {
        var bereisteLaender: [String]
        var umstiegsLaender: [String]
        var heimatlandDatenseite: String?
        var reisenZahl: Int
        var reisenJeLand: [String: Int]
        var staedte: [String]
        var unterwegsSeit: Int?
        var anteil: Anteil
        /// nil: ein bereistes Land fehlt in der Kontinent-Tabelle (ungemessen)
        var kontinente: Int?
        var tageLaengsteReise: Int?
        /// zur Kontrolle (P4-R5-NEU.md Abschnitt 6, „aufenthalte“): je Reise und Aufenthalt Fotos, U1–U5, Nachbarn, d, Δt
        /// und S1–S4 als Text (`UmstiegsLage.texte`, `Laenderregel.art`)
        var aufenthalte: [String: String]
        /// je Reise: Länder am Film-Ende (P4-R13), Anzeige am Film-Ende (F6), Ordner (F4)
        var filmLaender: [String: [String]]
        var filmEnde: [String: String]
        var ordnerLand: [String: String]
        /// Schlüssel der flachen Ausgabe, die mangels Daten ungemessen sind
        var ungemessen: Set<String>
    }

    struct ReiseTage: Sendable {
        var zone: String?
        var tage: [TagEintrag]
        /// false: ein Foto hat kein Ortsdatum (weder eigene Zone noch Zone der Reise)
        var vollstaendig: Bool
    }

    struct SchnittErgebnis: Sendable {
        var schnitt: Schnitt
        var angeboten = false
        var zeitpunktUTC: Date?
        var teil1: [String] = []
        var teil2: [String] = []
        var dauerTage1: Int?
        var dauerTage2: Int?
    }

    struct TageTeil: Sendable {
        var reisen: [String: ReiseTage]
        var schnitte: [SchnittErgebnis]
    }

    struct Ergebnis: Sendable {
        var kern: KernTeil
        var tage: TageTeil
    }
}
