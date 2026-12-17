import Foundation

// Fälle C1–C26 aus REGEL.md Abschnitt 4 als Daten mit ihren Sollwerten; wo eine offene Frage hineinspielt, je Antwort.
// Gemeinsam (REGEL.md Abschnitt 4): Zuhause München, DE, Europe/Berlin, seit 2010-01-01, ohne Ende; iPhone-Zone
// Europe/Berlin; alle Fotos am Boden, nicht am Flughafen, mit Zone und Land; jede Reise in „Deine Reisen“, „Warst du
// dabei?“ nicht gefragt; MIN = 3; Antworten nach Empfehlung. „n Fotos von … bis …“ liegen in gleichen Abständen; dann
// werden nur erster und letzter Tag („vonBis“) und die Dauer geprüft. Schlüssel: `TravelReference.flachKern`, `flachTage`.
// `falsch` = Kontrolle nach der iPhone-Zeit („Falsch (iPhone)“ in REGEL.md); „falsch heute“ (heutige Zählung der App)
// ist nicht nachgebildet.

extension TravelReference {
    struct Pruefung: Sendable {
        var name: String
        /// eigene Eingabe (z. B. nach einem Tipp); sonst die des Falls
        var eingabe: Eingabe?
        var antworten = Antworten.empfehlung
        var soll: [String: String]
        var falsch: [String: String] = [:]
    }

    struct Fall: Sendable {
        var name: String
        /// Regeln aus REGEL.md, die der Fall prüft
        var regeln: String
        var eingabe: Eingabe
        var pruefungen: [Pruefung]
    }

    static let faelle: [Fall] = [
        c1(), c2(), c3(), c4(), c5(), c6(), c7(), c8(), c9(), c10(), c11(), c12(), c13(),
        c14(), c15(), c16(), c17(), c18(), c19(), c20(), c21(), c22(), c23(), c24(), c25(), c26(),
    ]

    // MARK: - Tabellen (REGEL.md Abschnitt 5)

    /// 193 UN-Mitglieder, Vatikanstadt, Palästina. Kontinente nur für die Codes der Fälle.
    static let standardTabellen = Tabellen(
        staaten: Set("""
            AF AL DZ AD AO AG AR AM AU AT AZ BS BH BD BB BY BE BZ BJ BT BO BA BW BR BN BG BF BI CV KH CM CA CF TD CL CN CO KM CG CD
            CR CI HR CU CY CZ DK DJ DM DO EC EG SV GQ ER EE SZ ET FJ FI FR GA GM GE DE GH GR GD GT GN GW GY HT HN HU IS IN ID IR IQ
            IE IL IT JM JP JO KZ KE KI KP KR KW KG LA LV LB LS LR LY LI LT LU MG MW MY MV ML MT MH MR MU MX FM MD MC MN ME MA MZ MM
            NA NR NP NL NZ NI NE NG MK NO OM PK PW PA PG PY PE PH PL PT QA RO RU RW KN LC VC WS SM ST SA SN RS SC SL SG SK SI SB SO
            ZA SS ES LK SD SR SE CH SY TJ TZ TH TL TG TO TT TN TR TM TV UG UA AE GB US UY UZ VU VE VN YE ZM ZW VA PS
            """.split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init)),
        gebietZuStaat: ["HK": "CN", "MO": "CN", "PR": "US", "GL": "DK"],
        kontinent: [
            "DE": "Europa", "IT": "Europa", "AT": "Europa", "PT": "Europa", "ES": "Europa", "FR": "Europa", "GR": "Europa",
            "HR": "Europa", "CH": "Europa", "NL": "Europa", "BE": "Europa", "DK": "Europa", "TH": "Asien", "QA": "Asien",
            "JP": "Asien", "CN": "Asien", "HK": "Asien", "MO": "Asien", "IR": "Asien", "US": "Nordamerika",
            "PR": "Nordamerika", "GL": "Nordamerika",
        ])

    // MARK: - Bausteine

    struct Teil {
        var reise: Reise
        var fotos: [Foto]
    }

    /// Zone, Land und Ort einer Reihe von Fotos (`reihe`).
    struct Stelle {
        var zone: String?
        var land: String?
        var ort: String?

        init(_ zone: String?, _ land: String?, _ ort: String?) {
            self.zone = zone
            self.land = land
            self.ort = ort
        }
    }

    /// Ein Ziel in C13.
    struct Ziel {
        var land: String
        var ort: String
        var zone: String
        var datum: String

        init(_ land: String, _ ort: String, _ zone: String, _ datum: String) {
            self.land = land
            self.ort = ort
            self.zone = zone
            self.datum = datum
        }
    }

    static let muenchen = Zuhause(land: "DE", ort: "München", zone: "Europe/Berlin", von: Ortsdatum("2010-01-01"))
    static let ny = "America/New_York"

    static func foto(_ id: String, _ zeit: String, _ zone: String?, _ land: String?, _ ort: String?,
                     gebiet: String? = nil, flughafen: Bool = false, flugzeug: Bool = false) -> Foto {
        Foto(id: id, zeitUTC: TravelReference.zeit(zeit), zone: zone, land: land, gebiet: gebiet, ort: ort, flughafen: flughafen,
             imFlugzeug: flugzeug)
    }

    /// `anzahl` Fotos in gleichen Abständen von `von` bis `bis` (beide eingeschlossen), Kennungen „präfix01“ …
    static func reihe(_ praefix: String, _ anzahl: Int, _ von: String, _ bis: String, _ stelle: Stelle, gebiet: String? = nil,
                      flughafen: Bool = false, flugzeug: Bool = false, zuHause: Bool = false) -> [Foto] {
        let start = TravelReference.zeit(von), ende = TravelReference.zeit(bis)
        let schritt = anzahl > 1 ? ende.timeIntervalSince(start) / Double(anzahl - 1) : 0
        return (0..<anzahl).map { index in
            Foto(id: "\(praefix)\(zweistellig(index + 1))", zeitUTC: start.addingTimeInterval(schritt * Double(index)),
                 zone: stelle.zone, land: stelle.land, gebiet: gebiet, ort: stelle.ort, flughafen: flughafen, imFlugzeug: flugzeug,
                 zuHause: zuHause)
        }
    }

    static func reise(_ id: String, _ fotos: [Foto], deineReisen: Bool = true, dabei: WarstDuDabei = .nichtGefragt,
                      keineReise: Bool = false) -> Teil {
        Teil(reise: Reise(id: id, fotoIds: fotos.map(\.id), inDeineReisen: deineReisen, warstDuDabei: dabei, keineReise: keineReise),
             fotos: fotos)
    }

    static func eingabe(_ teile: [Teil], sonst: [Foto] = [], zuhause: [Zuhause] = [muenchen], umstiege: Set<String> = [],
                        iPhone: String = "Europe/Berlin", schnitte: [(String, String)] = []) -> Eingabe {
        Eingabe(zuhause: zuhause, fotos: sonst + teile.flatMap(\.fotos), reisen: teile.map(\.reise), angetippteUmstiege: umstiege,
                iPhoneZone: iPhone, schnitte: schnitte.map { Schnitt(reiseId: $0.0, tag: Ortsdatum($0.1)) },
                tabellen: standardTabellen)
    }

    static func mit<Wert>(_ pfad: WritableKeyPath<Antworten, Wert>, _ wert: Wert) -> Antworten {
        Antworten.empfehlung.mit(pfad, wert)
    }

    /// R1 Rom wie C1 ohne Tivoli (C10–C12).
    static func rom() -> Teil {
        reise("R1", reihe("R", 20, "2014-06-10T08:00Z", "2014-06-14T16:00Z", Stelle("Europe/Rome", "IT", "Rom")))
    }

    /// C4: 30 Fotos Bangkok.
    static func bangkok() -> [Foto] {
        reihe("B", 30, "2026-02-11T06:00Z", "2026-02-20T12:00Z", Stelle("Asia/Bangkok", "TH", "Bangkok"))
    }

    /// C17: New York (EDT, −4).
    static func newYorkAugust() -> [Foto] {
        [foto("P1", "2026-08-01T14:00Z", ny, "US", "New York"), foto("P2", "2026-08-01T23:30Z", ny, "US", "New York"),
         foto("P3", "2026-08-02T15:00Z", ny, "US", "New York"), foto("P4", "2026-08-07T22:30Z", ny, "US", "New York")]
    }

    /// C17 Sollwerte (auch C18).
    static let sollC17: [String: String] = [
        "R1.tage": "2026-08-01:P1,P2 | 2026-08-02:P3 | 2026-08-07:P4", "R1.dauer": "7",
        "R1 ab 2026-08-02.angeboten": "ja", "R1 ab 2026-08-02.zeitpunkt": "2026-08-02T04:00:00Z",
        "R1 ab 2026-08-02.teil1": "P1,P2", "R1 ab 2026-08-02.dauer1": "1",
        "R1 ab 2026-08-02.teil2": "P3,P4", "R1 ab 2026-08-02.dauer2": "6",
    ]

    // MARK: - Punkt 4

    /// P4-R1, R3, R4, R7, R10, R11, R12
    static func c1() -> Fall {
        let daheim = reihe("H", 10, "2011-05-01T10:00Z", "2020-05-01T10:00Z", Stelle("Europe/Berlin", "DE", "München"), zuHause: true)
        let rom = reihe("R", 20, "2014-06-10T08:00Z", "2014-06-14T16:00Z", Stelle("Europe/Rome", "IT", "Rom"))
            + [foto("T1", "2014-06-12T09:00Z", "Europe/Rome", "IT", "Tivoli")]
        return Fall(name: "C1", regeln: "P4-R1, R3, R4, R7, R10, R11, R12", eingabe: eingabe([reise("R1", rom)], sonst: daheim),
                    pruefungen: [
            Pruefung(name: "Empfehlung", soll: [
                "laender": "IT", "datenseite": "DE", "reisen": "1", "staedte": "IT/Rom", "seit": "2014", "anteil": "1/195",
                "kontinente": "1", "R1.vonBis": "2014-06-10…2014-06-14", "R1.dauer": "5"]),
            Pruefung(name: "F3 a", antworten: mit(\.f3, .a), soll: ["staedte": "IT/Rom,IT/Tivoli"]),
        ])
    }

    /// P4-R2 c, R3, R4, R10
    static func c2() -> Fall {
        let daheim = reihe("H", 100, "2015-01-10T10:00Z", "2026-06-10T10:00Z", Stelle("Europe/Berlin", "DE", "München"), zuHause: true)
        return Fall(name: "C2", regeln: "P4-R2c, R3, R4, R10", eingabe: eingabe([], sonst: daheim), pruefungen: [
            Pruefung(name: "Empfehlung", soll: [
                "laender": "", "reisen": "0", "staedte": "", "seit": keinWert, "anteil": "0/195", "kontinente": "0"]),
        ])
    }

    /// P4-R4, R7, R8, R13; F6
    static func c3() -> Fall {
        let hamburg = reihe("R", 12, "2026-07-03T08:00Z", "2026-07-05T17:00Z", Stelle("Europe/Berlin", "DE", "Hamburg"))
        return Fall(name: "C3", regeln: "P4-R4, R7, R8, R13", eingabe: eingabe([reise("R1", hamburg)]), pruefungen: [
            Pruefung(name: "F6 a", soll: [
                "laender": "", "reisen": "1", "staedte": "DE/Hamburg", "seit": "2026", "anteil": "0/195",
                "R1.vonBis": "2026-07-03…2026-07-05", "R1.dauer": "3", "R1.filmLaender": "", "R1.filmEnde": "keine Zahl"]),
            Pruefung(name: "F6 b", antworten: mit(\.f6, .b), soll: ["R1.filmLaender": "", "R1.filmEnde": "0"]),
        ])
    }

    /// P4-R5, R7, R13 (C4b: nach Tipp auf QA)
    static func c4() -> Fall {
        let doha = ["2026-02-10T18:00Z", "2026-02-10T18:40Z", "2026-02-10T19:30Z"].enumerated().map {
            foto("D\($0.offset + 1)", $0.element, "Asia/Qatar", "QA", "Doha", flughafen: true)
        }
        let teile = [reise("R1", doha + bangkok())]
        return Fall(name: "C4", regeln: "P4-R5, R7, R13", eingabe: eingabe(teile), pruefungen: [
            Pruefung(name: "Empfehlung", soll: [
                "laender": "TH", "umstieg": "QA", "staedte": "TH/Bangkok", "anteil": "1/195", "R1.filmEnde": "1",
                "R1.vonBis": "2026-02-10…2026-02-20", "R1.dauer": "11"]),
            Pruefung(name: "C4b Tipp QA", eingabe: eingabe(teile, umstiege: ["QA"]), soll: [
                "laender": "QA,TH", "umstieg": "", "staedte": "QA/Doha,TH/Bangkok", "anteil": "2/195", "R1.filmEnde": "2"]),
        ])
    }

    /// P4-R5 (U2); F8 „keine Nacht“ gleich
    static func c5() -> Fall {
        let doha = ["2026-02-09T17:00Z", "2026-02-10T08:00Z", "2026-02-10T18:00Z"].enumerated().map {
            foto("D\($0.offset + 1)", $0.element, "Asia/Qatar", "QA", "Doha", flughafen: true)
        }
        let soll = ["laender": "QA,TH", "umstieg": "", "staedte": "QA/Doha,TH/Bangkok", "anteil": "2/195",
                    "R1.vonBis": "2026-02-09…2026-02-20", "R1.dauer": "12"]
        return Fall(name: "C5", regeln: "P4-R5 (U2)", eingabe: eingabe([reise("R1", doha + bangkok())]), pruefungen: [
            Pruefung(name: "F8 a", soll: soll),
            Pruefung(name: "F8 c keine Nacht", antworten: mit(\.f8, .c), soll: soll),
        ])
    }

    /// P4-R6, R13; F10 a und b gleich
    static func c6() -> Fall {
        let flug = reihe("F", 4, "2026-02-10T22:00Z", "2026-02-10T22:30Z", Stelle("Asia/Tehran", "IR", "Isfahan"), flugzeug: true)
        let soll = ["laender": "TH", "staedte": "TH/Bangkok", "anteil": "1/195", "R1.filmEnde": "1",
                    "R1.vonBis": "2026-02-11…2026-02-20", "R1.dauer": "10"]
        return Fall(name: "C6", regeln: "P4-R6, R13", eingabe: eingabe([reise("R1", flug + bangkok())]), pruefungen: [
            Pruefung(name: "F10 a", soll: soll),
            Pruefung(name: "F10 b", antworten: mit(\.f10, .b), soll: ["R1.vonBis": "2026-02-11…2026-02-20", "R1.dauer": "10"]),
        ])
    }

    /// P4-R8, R9, R13; F4. Lissabon und Porto teilen sich den Zeitraum (Aufteilung gewählt, ohne Einfluss auf die Sollwerte).
    static func c7() -> Fall {
        let fotos = reihe("L", 40, "2026-05-01T09:00Z", "2026-05-05T18:00Z", Stelle("Europe/Lisbon", "PT", "Lissabon"))
            + reihe("O", 40, "2026-05-06T09:00Z", "2026-05-10T18:00Z", Stelle("Europe/Lisbon", "PT", "Porto"))
            + reihe("S", 120, "2026-05-11T09:00Z", "2026-05-13T20:00Z", Stelle("Europe/Madrid", "ES", "Sevilla"))
        return Fall(name: "C7", regeln: "P4-R8, R9, R13", eingabe: eingabe([reise("R1", fotos)]), pruefungen: [
            Pruefung(name: "F4 a", soll: [
                "laender": "ES,PT", "reisen": "1", "reisenJeLand": "ES:1,PT:1", "staedte": "ES/Sevilla,PT/Lissabon,PT/Porto",
                "R1.filmEnde": "2", "anteil": "2/195", "R1.ordner": "ES", "R1.vonBis": "2026-05-01…2026-05-13", "R1.dauer": "13"]),
            Pruefung(name: "F4 b", antworten: mit(\.f4, .b), soll: ["R1.ordner": rundreisen]),
        ])
    }

    /// P4-R5, R14; F9
    static func c8() -> Fall {
        let fotos = reihe("A", 4, "2026-08-01T08:00Z", "2026-08-01T08:20Z", Stelle("Europe/Vienna", "AT", "Innsbruck"))
            + reihe("G", 60, "2026-08-01T13:00Z", "2026-08-08T17:00Z", Stelle("Europe/Rome", "IT", "Riva del Garda"))
        return Fall(name: "C8", regeln: "P4-R5, R14", eingabe: eingabe([reise("R1", fotos)]), pruefungen: [
            Pruefung(name: "F9 a", soll: [
                "laender": "AT,IT", "staedte": "AT/Innsbruck,IT/Riva del Garda", "R1.filmEnde": "2", "anteil": "2/195",
                "R1.vonBis": "2026-08-01…2026-08-08", "R1.dauer": "8"]),
            Pruefung(name: "F9 b", antworten: mit(\.f9, .b), soll: [
                "laender": "IT", "staedte": "IT/Riva del Garda", "R1.filmEnde": "1", "anteil": "1/195",
                "R1.vonBis": "2026-08-01…2026-08-08", "R1.dauer": "8"]),
        ])
    }

    /// P4-R4, R7, R10; F2
    static func c9() -> Fall {
        let zuhause = [
            Zuhause(land: "AT", ort: "Wien", zone: "Europe/Vienna", von: Ortsdatum("2012-01-01"), bis: Ortsdatum("2019-12-31")),
            Zuhause(land: "DE", ort: "München", zone: "Europe/Berlin", von: Ortsdatum("2020-01-01")),
        ]
        let teile = [
            reise("R1", reihe("B", 10, "2016-04-01T08:00Z", "2016-04-03T15:00Z", Stelle("Europe/Berlin", "DE", "Berlin"))),
            reise("R2", reihe("W", 10, "2023-09-01T08:00Z", "2023-09-03T15:00Z", Stelle("Europe/Vienna", "AT", "Wien"))),
            reise("R3", reihe("P", 10, "2024-05-01T08:00Z", "2024-05-04T15:00Z", Stelle("Europe/Paris", "FR", "Paris"))),
        ]
        let gemeinsam = ["reisen": "3", "seit": "2016", "staedte": "AT/Wien,DE/Berlin,FR/Paris", "datenseite": "DE"]
        func soll(_ laender: String, _ anteil: String) -> [String: String] {
            gemeinsam.merging(["laender": laender, "anteil": anteil]) { erster, _ in erster }
        }
        return Fall(name: "C9", regeln: "P4-R4, R7, R10", eingabe: eingabe(teile, zuhause: zuhause), pruefungen: [
            Pruefung(name: "F2 b", soll: soll("AT,FR", "2/195")),
            Pruefung(name: "F2 a", antworten: mit(\.f2, .a), soll: soll("AT,DE,FR", "3/195")),
            Pruefung(name: "F2 c", antworten: mit(\.f2, .c), soll: soll("FR", "1/195")),
        ])
    }

    /// P4-R2 a, R10
    static func c10() -> Fall {
        let tokio = reise("R2", reihe("J", 10, "2012-04-01T01:00Z", "2012-04-05T10:00Z", Stelle("Asia/Tokyo", "JP", "Tokio")), dabei: .nein)
        return Fall(name: "C10", regeln: "P4-R2a, R10", eingabe: eingabe([rom(), tokio]), pruefungen: [
            Pruefung(name: "Empfehlung", soll: ["reisen": "1", "laender": "IT", "staedte": "IT/Rom", "anteil": "1/195", "seit": "2014"]),
        ])
    }

    /// P4-R2, R7, R8; F1. „4 davon eine Serie“ hat kein Eingabefeld und ändert die Sollwerte nicht.
    static func c11() -> Fall {
        let herrsching = reise("R2", reihe("H", 6, "2026-06-06T10:00Z", "2026-06-06T12:00Z", Stelle("Europe/Berlin", "DE", "Herrsching")),
                               deineReisen: false)
        return Fall(name: "C11", regeln: "P4-R2, R7, R8", eingabe: eingabe([rom(), herrsching]), pruefungen: [
            Pruefung(name: "F1 b", soll: ["reisen": "1", "staedte": "IT/Rom", "laender": "IT", "seit": "2014"]),
            Pruefung(name: "F1 a", antworten: mit(\.f1, .a), soll: [
                "reisen": "2", "staedte": "DE/Herrsching,IT/Rom", "laender": "IT", "seit": "2014"]),
        ])
    }

    /// P4-R2 b: 25 Wochenenden in Salzburg (alle 5 Wochen ab 6.1.2024, je 3 Fotos Samstag und Sonntag), „Keine Reise“.
    static func c12() -> Fall {
        let samstag = TravelReference.zeit("2024-01-06T10:00Z")
        let wochenenden = (0..<25).map { nummer -> Teil in
            let beginn = samstag.addingTimeInterval(Double(nummer) * 35 * 86_400)
            let fotos = [0, 2, 4, 24, 26, 28].enumerated().map { index, stunde in
                Foto(id: "S\(nummer + 1)-\(index + 1)", zeitUTC: beginn.addingTimeInterval(Double(stunde) * 3600),
                     zone: "Europe/Vienna", land: "AT", ort: "Salzburg")
            }
            return reise("K\(nummer + 1)", fotos, deineReisen: false, keineReise: true)
        }
        return Fall(name: "C12", regeln: "P4-R2b", eingabe: eingabe([rom()] + wochenenden), pruefungen: [
            Pruefung(name: "Empfehlung", soll: ["reisen": "1", "laender": "IT", "staedte": "IT/Rom", "anteil": "1/195"]),
        ])
    }

    /// P4-R11; F5. Je 5 Fotos von 10:00Z bis 14:00Z; Daten nach Paris 2015 gewählt (2016–2026).
    static func c13() -> Fall {
        let ziele: [Ziel] = [
            Ziel("FR", "Paris", "Europe/Paris", "2015-03-10"), Ziel("IT", "Rom", "Europe/Rome", "2016-03-10"),
            Ziel("ES", "Madrid", "Europe/Madrid", "2017-03-10"), Ziel("PT", "Lissabon", "Europe/Lisbon", "2018-03-10"),
            Ziel("GR", "Athen", "Europe/Athens", "2019-03-10"), Ziel("HR", "Zagreb", "Europe/Zagreb", "2020-03-10"),
            Ziel("AT", "Wien", "Europe/Vienna", "2021-03-10"), Ziel("CH", "Bern", "Europe/Zurich", "2022-03-10"),
            Ziel("NL", "Amsterdam", "Europe/Amsterdam", "2023-03-10"), Ziel("BE", "Brüssel", "Europe/Brussels", "2024-03-10"),
            Ziel("US", "New York", ny, "2025-03-10"), Ziel("HK", "Hongkong", "Asia/Hong_Kong", "2026-03-10"),
            Ziel("PR", "San Juan", "America/Puerto_Rico", "2026-09-10"),
        ]
        let teile = ziele.enumerated().map { index, ziel in
            reise("R\(index + 1)", reihe("\(ziel.land)-", 5, "\(ziel.datum)T10:00Z", "\(ziel.datum)T14:00Z", Stelle(ziel.zone, ziel.land, ziel.ort)))
        }
        return Fall(name: "C13", regeln: "P4-R11", eingabe: eingabe(teile), pruefungen: [
            Pruefung(name: "F5 a", soll: [
                "reisen": "13", "seit": "2015", "laenderZahl": "13", "anteil": "11/195", "anteilProzent": "5,6"]),
            Pruefung(name: "F5 b", antworten: mit(\.f5, .b), soll: [
                "reisen": "13", "seit": "2015", "laenderZahl": "12", "laender": "AT,BE,CH,CN,ES,FR,GR,HR,IT,NL,PT,US",
                "anteil": "12/195", "anteilProzent": "6,2"]),
            Pruefung(name: "F5 c", antworten: mit(\.f5, .c), soll: [
                "reisen": "13", "seit": "2015", "laenderZahl": "13", "anteil": "13/249", "anteilProzent": "5,2"]),
        ])
    }

    /// P4-R7, R11; Film-Ende wie F6
    static func c14() -> Fall {
        let pristina = reihe("K", 10, "2025-09-10T08:00Z", "2025-09-12T16:00Z", Stelle("Europe/Belgrade", nil, "Pristina"), gebiet: "Kosovo")
        return Fall(name: "C14", regeln: "P4-R7, R11", eingabe: eingabe([reise("R1", pristina)]), pruefungen: [
            Pruefung(name: "F6 a", soll: [
                "laender": "", "staedte": "Kosovo/Pristina", "reisen": "1", "anteil": "0/195", "R1.filmEnde": "keine Zahl"]),
            Pruefung(name: "F6 b", antworten: mit(\.f6, .b), soll: ["R1.filmEnde": "0"]),
        ])
    }

    /// P4-R4, R13 (Fuchs' Fund F1: zwei Länder im Film)
    static func c15() -> Fall {
        let fotos = reihe("D", 8, "2026-09-05T06:00Z", "2026-09-05T07:00Z", Stelle("Europe/Berlin", "DE", "Rosenheim"))
            + reihe("V", 40, "2026-09-05T12:00Z", "2026-09-08T15:00Z", Stelle("Europe/Rome", "IT", "Venedig"))
        return Fall(name: "C15", regeln: "P4-R4, R13", eingabe: eingabe([reise("R1", fotos)]), pruefungen: [
            Pruefung(name: "F4 a", soll: [
                "R1.filmEnde": "1", "R1.filmLaender": "IT", "laender": "IT", "staedte": "DE/Rosenheim,IT/Venedig", "R1.ordner": "IT",
                "R1.vonBis": "2026-09-05…2026-09-08", "R1.dauer": "4"]),
        ])
    }
}
