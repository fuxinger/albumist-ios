import Foundation

// A159 T2, Sollwert-Referenz zu sortiert, Vielleicht, Startseite, Anlegen und Fortschritt: Eingabe, Antworten F1–F8 und Ergebnis-Typen.
// Punkt 5 (was „sortiert“ ist, Liste „Offen“), Punkt 11 („Vielleicht passend“) und die Zähl-Teile der Punkte 1 (Startseite), 12 (Zustände
// nach dem Anlegen und nach einer Unterbrechung) und 14 (Fortschritt der Analyse), allein aus REGEL.md (A159 T2, Stand 17.12.2026)
// umgesetzt, ohne App-Code. Kein Tor (E30-51): Jede Abweichung der App wird ein Befund mit Test. Nur Foundation; alle Typen liegen im
// Namensraum `CountsReference`. Offene Fragen F1–F8: `rechne(_:_:)` nimmt die Antworten als Parameter; `rechneAlle(_:)` rechnet alle
// Antworten durch, ein Wert, der von einer Antwort abhängt, heißt dort „ungemessen“. Gewählte Lesarten: NOTIZEN.md („bitte prüfen“).
// Die Vorschläge sind gegeben; erkannt werden sie hier nicht, nur die Mindestzahl einer Reise wird geprüft (P11-R7).

enum CountsReference {
    static let ungemessen = "ungemessen"
    static let keinWert = "kein Wert"
    static let keinAlbum = "kein Album"
    /// ein Album, das in Fotos da ist, aber kein Foto enthält
    static let leeresAlbum = "leer"
    /// P11-R7 (DEC Z175 R2): Mindestzahl der Fotos mit Ort einer Reise
    static let mindestAufnahmenReise = 5
    /// P1-R3 (A6): höchstens 10 Alben im Startpaket
    static let startpaketHoechstens = 10
    /// P14-R4 (DEC Z29): erster Lauf und bis zu 3 neue Versuche in späteren Läufen
    static let letzterLeseLauf = 4
    /// A1: „mehrere passende“ zählen ab 80 %
    static let mehrerePassendeAb = 80

    // MARK: - Eingabe (REGEL.md Abschnitt 5, „Gemeinsam“)

    /// Bereiche: Reisen, Länder und Orte, Häufige Orte, Themen, Jahre und Monate.
    enum Bereich: String, CaseIterable, Sendable {
        case reisen = "R", laenderUndOrte = "LO", haeufigeOrte = "HO", themen = "TH", jahreUndMonate = "JM"
    }

    struct Einstellungen: Sendable {
        var an: Set<Bereich> = [.reisen, .laenderUndOrte, .haeufigeOrte]
        /// „Zählt als sortiert“
        var zaehlend: Set<Bereich> = [.reisen, .laenderUndOrte]
        /// „Länder als Ordner“ (Standard); false = „Länder als eigene Alben“
        var laenderAlsOrdner = true
        var gratis = 10
        var gekauft = false
    }

    struct Foto: Sendable {
        var id: String
        var hatOrt = true
        var zuHause = false
        var ignoriert = false
        /// erster Lauf, an dessen Ende das Foto gelesen ist; nil = nie (P14-R4)
        var lesbarAbLauf: Int? = 1
    }

    enum VorschlagStand: String, Sendable {
        case offen, ausgewaehlt, nichtJetzt, abgelehnt
    }

    /// Foto ohne Ort aus der Reisezeit, mit seinem Tag (Ortsdatum, A12; „JJJJ-MM-TT“).
    struct VielleichtFoto: Sendable {
        var id: String
        var tag: String
    }

    struct Vorschlag: Sendable {
        var id: String
        var name: String
        var bereich: Bereich
        var sicher: [String]
        var vielleicht: [VielleichtFoto] = []
        var stand = VorschlagStand.offen
        var genommen: Set<String> = []
        /// fürs Startpaket geeignet (AM Z56–58); „Unsicher“ nie (A4)
        var geeignet = true
        /// Stadt-Vorschlag aus zwei Reisen in dieselbe Stadt (A14, F-30)
        var stadtAusZweiReisen = false
    }

    /// Abgleich eines Albums des Nutzers mit einem Vorschlag (AM Z38, B11 R14).
    enum Abgleich: String, Sendable {
        case schonVollstaendig, wirdErgaenzt, mehrerePassende, aehnlich
    }

    /// A2: nur normale Alben zählen als „Album“; Smart-, System- und geteilte Alben nicht.
    enum AlbumArt: String, Sendable {
        case normal, smart, system, geteilt
    }

    struct Album: Sendable {
        var id: String
        var name: String
        var vonAlbumist: Bool
        /// der Vorschlag, für den das Album angelegt ist (Albumist) oder mit dem es abgeglichen ist (Nutzer)
        var vorschlag: String?
        var abgleich: Abgleich?
        var anteilProzent = 100
        var fotos: [String]
        var art = AlbumArt.normal
        var bearbeitbar = true
        /// Albumist hat Fotos in dieses Album des Nutzers gelegt (ERGÄNZT, P12-R1)
        var ergaenztVonAlbumist = false
    }

    /// Ein Auftrag bricht ab: die ersten `fertig` Alben sind nachgeprüft fertig; das nächste ist bei `leerAngelegt` angelegt,
    /// seine Fotos kamen nicht an; der Rest ist nicht begonnen (C24).
    struct Unterbrechung: Sendable {
        var fertig: Int
        var leerAngelegt: Bool
    }

    /// Was der Nutzer tut, in dieser Reihenfolge; die Referenz spielt es nach den Regeln durch.
    enum Schritt: Sendable {
        /// P11-R3 und F4, F5: Vorschlag, Tag („JJJJ-MM-TT“)
        case tippeTag(String, String)
        /// P11-R3 und F4, F5: Vorschlag, Foto
        case tippeBild(String, String)
        /// F5 a: „Rückgängig“ nach einem Tipp
        case rueckgaengigTipp
        /// ein Auftrag „Alben anlegen“ (an der Reise oder „N Alben anlegen“), wahlweise mit Unterbrechung
        case anlegen([String], Unterbrechung?)
        /// das Startpaket anlegen (P1-R3)
        case startpaketAnlegen
        case restAnlegen
        case allesZuruecknehmen(bestaetigt: Bool)
        case nurErledigtesBehalten(entfernenBestaetigt: Bool)
        /// Rückgängig für das Album eines Vorschlags (P12-R7)
        case rueckgaengig(String, bestaetigt: Bool)
        case auswaehlen(String)
        case nichtJetzt(String)
        /// ein neuer Lauf ohne Änderung in Fotos (P11-R6, B11 R20)
        case neuerLauf
    }

    struct Analyse: Sendable {
        /// Zahl der beendeten Läufe
        var lauf = 1
        /// Momentaufnahme während eines Laufs (F7)
        var laeuft = false
        /// je Schritt der Analyse die fertigen Fotos (nur während eines Laufs; gleich gewichtet)
        var schrittFertig: [Int] = []
        /// F8: Fotos ohne Labels eines neu eingeschalteten Bereichs
        var labelsFehlen = 0
        /// false: „Wird neu gezählt“
        var zaehlungRuhig = true
    }

    /// A14: Stadt-Vorschlag aus zwei Reisen bis zu F-30 offen; `empfehlung` = nach RF Z29 kein offener Vorschlag.
    enum StadtAusZweiReisen: String, Sendable {
        case offen, empfehlung
    }

    struct Eingabe: Sendable {
        var einstellungen = Einstellungen()
        var fotos: [Foto]
        var vorschlaege: [Vorschlag] = []
        var alben: [Album] = []
        var analyse = Analyse()
        var schritte: [Schritt] = []
        var f30 = StadtAusZweiReisen.offen
        /// Schlüssel je Foto und Foto-Listen je Vorschlag; aus bei großen Fällen (nur Zahlen)
        var fotoSchluessel = true
    }

    // MARK: - Antworten auf F1–F8 (REGEL.md Abschnitt 4)

    /// F1: zwei Alben derselben Art: (a) ein passendes Album je Bereich genügt (Empfehlung); (b) jedes Album.
    enum FrageF1: String, CaseIterable, Sendable { case a, b }
    /// F2: Reise-Album: (a) genügt für alle Bereiche (Empfehlung); (b) nur für Reise, Stadt, Land und Region.
    enum FrageF2: String, CaseIterable, Sendable { case a, b }
    /// F3: „Nicht jetzt“: (a) Fotos bleiben nicht sortiert (Empfehlung); (b) sie zählen nicht mit, solange er beiseiteliegt.
    enum FrageF3: String, CaseIterable, Sendable { case a, b }
    /// F4: weitere Tipps: (a) umschalten (Empfehlung); (b) Tag nimmt immer alle, Bild öffnet nur den Betrachter.
    enum FrageF4: String, CaseIterable, Sendable { case a, b }
    /// F5: Album schon da: (a) sofort hinein, mit „Rückgängig“ (Empfehlung); (b) vorgemerkt bis „Ergänzen“.
    enum FrageF5: String, CaseIterable, Sendable { case a, b }
    /// F6: leeres Album nach „Nur Erledigtes behalten“: (a) bleibt, verbraucht ein Gratis-Album; (b) bleibt, verbraucht keins;
    /// (c) Albumist entfernt es (Empfehlung).
    enum FrageF6: String, CaseIterable, Sendable { case a, b, c }
    /// F7: Fortschritts-Zahl: (a) ganz fertige Fotos (Empfehlung); (b) Anteil aller Schritte in Fotos, abgerundet.
    enum FrageF7: String, CaseIterable, Sendable { case a, b }
    /// F8: Labels fehlen: (a) „Alle N“ bleibt, eigene Zeile (Empfehlung); (b) „N − K von N“.
    enum FrageF8: String, CaseIterable, Sendable { case a, b }

    struct Antworten: Sendable {
        var f1 = FrageF1.a
        var f2 = FrageF2.a
        var f3 = FrageF3.a
        var f4 = FrageF4.a
        var f5 = FrageF5.a
        var f6 = FrageF6.c
        var f7 = FrageF7.a
        var f8 = FrageF8.a

        static let empfehlung = Antworten()

        func mit<Wert>(_ pfad: WritableKeyPath<Antworten, Wert>, _ wert: Wert) -> Antworten {
            var kopie = self
            kopie[keyPath: pfad] = wert
            return kopie
        }

        /// Alle 384 Antwort-Kombinationen.
        static let alle: [Antworten] = {
            var liste = [Antworten()]
            liste = liste.flatMap { antwort in FrageF1.allCases.map { antwort.mit(\.f1, $0) } }
            liste = liste.flatMap { antwort in FrageF2.allCases.map { antwort.mit(\.f2, $0) } }
            liste = liste.flatMap { antwort in FrageF3.allCases.map { antwort.mit(\.f3, $0) } }
            liste = liste.flatMap { antwort in FrageF4.allCases.map { antwort.mit(\.f4, $0) } }
            liste = liste.flatMap { antwort in FrageF5.allCases.map { antwort.mit(\.f5, $0) } }
            liste = liste.flatMap { antwort in FrageF6.allCases.map { antwort.mit(\.f6, $0) } }
            liste = liste.flatMap { antwort in FrageF7.allCases.map { antwort.mit(\.f7, $0) } }
            return liste.flatMap { antwort in FrageF8.allCases.map { antwort.mit(\.f8, $0) } }
        }()
    }

    // MARK: - Ergebnis

    struct FotoErgebnis: Sendable {
        /// so, ts, ns, nm, ign
        var stand: String
        /// Gruppe eines nicht mitgezählten Fotos
        var gruppe: String?
        /// nur für Fotos in „Offen“ (P5-R4)
        var hinweis: String?
        var liegtIn: [String]
        /// nur für sortierte Fotos (P5-R1)
        var passtAuch: [String]?
    }

    struct VorschlagErgebnis: Sendable {
        /// ANGELEGT (NEU), ANGELEGT (ERGÄNZT), SCHON_VORHANDEN, OFFEN (P12-R1)
        var zustand: String
        /// P1-R4
        var offen: Bool
        /// V.Fotos = sichere + genommene (P11-R4)
        var fotos: Int
        var vielleicht: Int
        /// in der Reihenfolge der Eingabe; leer ohne Schlüssel je Foto
        var genommen: [String]
        var genommenZahl: Int
        /// Inhalt des Albums, das für den Vorschlag zählt (leer ohne Schlüssel je Foto); nil = kein Album
        var album: [String]?
        var albumZahl: Int?
        /// Fotos des Vorschlags, die seinem Album fehlen; nil = kein Album
        var fehlen: Int?
        var rueckgaengigSichtbar: Bool
        var betrachter: String?
    }

    struct PlanErgebnis: Sendable {
        /// M: Alben mit mindestens einer Änderung
        var alben: Int
        var ende: String
        var fehler: Int
        /// ANGELEGT = NEU + ERGÄNZT
        var fertig: Int
        var neueAlben: Int
        var ergaenzt: Int
        /// verschiedene Fotos, die nachgeprüft dazugekommen sind (A7)
        var fotos: Int
    }

    struct Startseite: Sendable {
        var zustand: String
        /// Leerzustand der Liste „Offen“; nil, solange sie nicht leer ist
        var leer: String?
        var reisen: Int
        var reisenOhneAlbum: Int
        var anderes: Int
        var offenGesamt: Int
        var startpaket: Int
        var inDeinenAlben: Int
        var gratisVerbraucht: Int
        /// nil = unbegrenzt (gekauft)
        var frei: Int?
    }

    struct Fortschritt: Sendable {
        var zahl: Int
        var gesamt: Int
        var nichtLesbar: Int
        var alle: Bool
        var labelsFehlen: Int?
        var laeuft: Bool
    }

    /// Zahlen der Fotos: X, Y, nicht mitgezählt je Gruppe, ignoriert und die Liste „Offen“.
    struct Zaehlung: Sendable {
        var sortiert = 0
        var gezaehlt = 0
        var teilweise = 0
        var nichtMitgezaehlt: [String: Int] = [:]
        var ignoriert = 0
        var offenListe: [String] = []
        var hinweise: [String: Int] = [:]
    }

    struct Ergebnis: Sendable {
        var fotos: [(id: String, ergebnis: FotoErgebnis)]
        var zaehlung: Zaehlung
        var startseite: Startseite
        var vorschlaege: [(id: String, ergebnis: VorschlagErgebnis)]
        var vielleichtReihen: Int
        var plan: PlanErgebnis?
        var fortschritt: Fortschritt
        var fotoSchluessel: Bool
    }
}
