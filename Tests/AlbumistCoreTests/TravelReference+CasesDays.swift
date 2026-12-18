import Foundation

// A159 T1, Fälle der Sollwert-Referenz zu Punkt 17 (Tage einer Reise nach Ortszeit); die Fälle zu Punkt 4, die Tabellen
// und die Bausteine stehen in `TravelReference+Cases.swift` (nur wegen der Dateilänge aufgeteilt).

extension TravelReference {
    // MARK: - Punkt 17

    /// P17-R1, R2, R5; P4-R10
    static func c16() -> Fall {
        let fotos = [foto("S1", "2014-01-01T01:00Z", ny, "US", "New York"), foto("S2", "2014-01-01T15:00Z", ny, "US", "New York"),
                     foto("S3", "2014-01-03T20:00Z", ny, "US", "New York")]
        return Fall(name: "C16", regeln: "P17-R1, R2, R5; P4-R10", eingabe: eingabe([reise("R1", fotos)]), pruefungen: [
            Pruefung(name: "Empfehlung",
                     soll: ["seit": "2013", "R1.tage": "2013-12-31:S1 | 2014-01-01:S2 | 2014-01-03:S3", "R1.dauer": "4"],
                     falsch: ["seit": "2014", "R1.tage": "2014-01-01:S1,S2 | 2014-01-03:S3", "R1.dauer": "3"]),
        ])
    }

    /// P17-R1, R4, R5, R7
    static func c17() -> Fall {
        Fall(name: "C17", regeln: "P17-R1, R4, R5, R7",
             eingabe: eingabe([reise("R1", newYorkAugust())], schnitte: [("R1", "2026-08-02")]), pruefungen: [
            Pruefung(name: "Empfehlung", soll: sollC17, falsch: [
                "R1.tage": "2026-08-01:P1 | 2026-08-02:P2,P3 | 2026-08-08:P4", "R1.dauer": "8",
                "R1 ab 2026-08-02.teil1": "P1", "R1 ab 2026-08-02.teil2": "P2,P3,P4"]),
        ])
    }

    /// P17-R2: genau wie C17 in allen drei Läufen
    static func c18() -> Fall {
        let teile = [reise("R1", newYorkAugust())]
        let laeufe = ["America/Los_Angeles", "Asia/Tokyo", "UTC"].map { zone in
            Pruefung(name: "iPhone \(zone)", eingabe: eingabe(teile, iPhone: zone, schnitte: [("R1", "2026-08-02")]), soll: sollC17)
        }
        return Fall(name: "C18", regeln: "P17-R2", eingabe: eingabe(teile, schnitte: [("R1", "2026-08-02")]), pruefungen: laeufe)
    }

    /// P17-R1, R4, R7
    static func c19() -> Fall {
        let fotos = [("T1", "2026-10-10T01:00Z"), ("T2", "2026-10-11T21:30Z"), ("T3", "2026-10-12T03:00Z"), ("T4", "2026-10-14T09:00Z")]
            .map { foto($0.0, $0.1, "Asia/Tokyo", "JP", "Tokio") }
        return Fall(name: "C19", regeln: "P17-R1, R4, R7",
                    eingabe: eingabe([reise("R1", fotos)], schnitte: [("R1", "2026-10-12")]), pruefungen: [
            Pruefung(name: "Empfehlung", soll: [
                "R1.tage": "2026-10-10:T1 | 2026-10-12:T2,T3 | 2026-10-14:T4", "R1.dauer": "5",
                "R1 ab 2026-10-12.zeitpunkt": "2026-10-11T15:00:00Z", "R1 ab 2026-10-12.teil1": "T1",
                "R1 ab 2026-10-12.teil2": "T2,T3,T4"], falsch: [
                "R1.tage": "2026-10-10:T1 | 2026-10-11:T2 | 2026-10-12:T3 | 2026-10-14:T4",
                "R1 ab 2026-10-12.teil1": "T1,T2", "R1 ab 2026-10-12.teil2": "T3,T4"]),
        ])
    }

    /// P17-R1, R6, R7 (C20b: dazu N4, N5 in der doppelten Stunde der US-Umstellung)
    static func c20() -> Fall {
        let fotos = [("N1", "2026-10-27T14:00Z"), ("N2", "2026-10-27T23:30Z"), ("N3", "2026-10-31T22:00Z")]
            .map { foto($0.0, $0.1, ny, "US", "New York") }
        let mehr = [foto("N4", "2026-11-01T05:30Z", ny, "US", "New York"), foto("N5", "2026-11-01T06:30Z", ny, "US", "New York")]
        return Fall(name: "C20", regeln: "P17-R1, R6, R7",
                    eingabe: eingabe([reise("R1", fotos)], schnitte: [("R1", "2026-10-31")]), pruefungen: [
            Pruefung(name: "Empfehlung", soll: [
                "R1.tage": "2026-10-27:N1,N2 | 2026-10-31:N3", "R1.dauer": "5",
                "R1 ab 2026-10-31.zeitpunkt": "2026-10-31T04:00:00Z", "R1 ab 2026-10-31.teil1": "N1,N2",
                "R1 ab 2026-10-31.teil2": "N3"], falsch: ["tag.N2": "2026-10-28"]),
            Pruefung(name: "C20b", eingabe: eingabe([reise("R1", fotos + mehr)]), soll: [
                "R1.tage": "2026-10-27:N1,N2 | 2026-10-31:N3 | 2026-11-01:N4,N5", "R1.dauer": "6"]),
        ])
    }

    /// P17-R5, R6
    static func c21() -> Fall {
        let fotos = [("L1", "2026-10-24T23:10Z"), ("L2", "2026-10-25T12:00Z"), ("L3", "2026-10-25T23:40Z")]
            .map { foto($0.0, $0.1, "Europe/Lisbon", "PT", "Lissabon") }
        return Fall(name: "C21", regeln: "P17-R5, R6", eingabe: eingabe([reise("R1", fotos)]), pruefungen: [
            Pruefung(name: "Empfehlung", soll: ["R1.tage": "2026-10-25:L1,L2,L3", "R1.dauer": "1"], falsch: [
                "R1.dauer24h": "2", "R1.tage": "2026-10-25:L1,L2 | 2026-10-26:L3", "R1.dauer": "2"]),
        ])
    }

    /// P17-R6, R7 (Tag beginnt um 01:00)
    static func c22() -> Fall {
        let fotos = [("A1", "2026-03-28T12:00Z"), ("A2", "2026-03-29T00:30Z"), ("A3", "2026-03-29T01:30Z"), ("A4", "2026-03-30T10:00Z")]
            .map { foto($0.0, $0.1, "Atlantic/Azores", "PT", "Ponta Delgada") }
        return Fall(name: "C22", regeln: "P17-R6, R7",
                    eingabe: eingabe([reise("R1", fotos)], schnitte: [("R1", "2026-03-29")]), pruefungen: [
            Pruefung(name: "Empfehlung", soll: [
                "R1.tage": "2026-03-28:A1,A2 | 2026-03-29:A3 | 2026-03-30:A4", "R1.dauer": "3",
                "R1 ab 2026-03-29.zeitpunkt": "2026-03-29T01:00:00Z", "R1 ab 2026-03-29.teil1": "A1,A2",
                "R1 ab 2026-03-29.teil2": "A3,A4"]),
        ])
    }

    /// P17-R1, R4, R5, R7; F3, F7
    static func c23() -> Fall {
        let hnl = "Pacific/Honolulu"
        let fotos = [foto("J1", "2026-08-11T03:00Z", "Asia/Tokyo", "JP", "Tokio"),
                     foto("J2", "2026-08-11T23:00Z", "Asia/Tokyo", "JP", "Tokio", flughafen: true),
                     foto("H1", "2026-08-12T06:00Z", hnl, "US", "Honolulu"), foto("H2", "2026-08-12T20:00Z", hnl, "US", "Honolulu"),
                     foto("H3", "2026-08-14T04:00Z", hnl, "US", "Honolulu")]
        let ab13 = ["R1 ab 2026-08-13.zeitpunkt": "2026-08-13T10:00:00Z", "R1 ab 2026-08-13.teil1": "J1,J2,H1,H2",
                    "R1 ab 2026-08-13.teil2": "H3"]
        return Fall(name: "C23", regeln: "P17-R1, R4, R5, R7",
                    eingabe: eingabe([reise("R1", fotos)], schnitte: [("R1", "2026-08-12"), ("R1", "2026-08-13")]), pruefungen: [
            Pruefung(name: "F7 a, F3 b", soll: [
                "R1.tage": "2026-08-11:J1,H1 | 2026-08-12:J2,H2 | 2026-08-13:H3", "R1.dauer": "3", "laender": "US",
                "R1 ab 2026-08-12.zeitpunkt": "2026-08-11T15:00:00Z", "R1 ab 2026-08-12.teil1": "J1",
                "R1 ab 2026-08-12.teil2": "J2,H1,H2,H3"].merging(ab13) { erster, _ in erster }, falsch: [
                "R1.tage": "2026-08-11:J1 | 2026-08-12:J2,H1,H2 | 2026-08-14:H3", "R1.dauer": "4"]),
            Pruefung(name: "F3 a", antworten: mit(\.f3, .a), soll: ["laender": "JP,US"]),
            Pruefung(name: "F7 b", antworten: mit(\.f7, .b), soll: [
                "R1 ab 2026-08-12.teil1": "J1,H1", "R1 ab 2026-08-12.teil2": "J2,H2,H3"].merging(ab13) { erster, _ in erster }),
        ])
    }

    /// P17-R3
    static func c24() -> Fall {
        let fotos = newYorkAugust() + [foto("P5", "2026-08-03T02:00Z", nil, nil, nil)]
        return Fall(name: "C24", regeln: "P17-R3", eingabe: eingabe([reise("R1", fotos)]), pruefungen: [
            Pruefung(name: "Empfehlung", soll: [
                "R1.zone": ny, "tag.P5": "2026-08-02", "R1.tage": "2026-08-01:P1,P2 | 2026-08-02:P3,P5 | 2026-08-07:P4",
                "R1.dauer": "7"], falsch: ["tag.P5": "2026-08-03"]),
        ])
    }

    /// P17-R4, R8: Schnitt an jedem Tag vom 1. bis 8. August versucht
    static func c25() -> Fall {
        let tage = (1...8).map { ("R1", "2026-08-0\($0)") }
        var soll = Dictionary(uniqueKeysWithValues: tage.map { ("R1 ab \($0.1).angeboten", "nein") })
        soll["R1 ab 2026-08-02.angeboten"] = "ja"
        soll["R1 ab 2026-08-07.angeboten"] = "ja"
        soll["R1 ab 2026-08-07.zeitpunkt"] = "2026-08-07T04:00:00Z"
        soll["R1 ab 2026-08-07.teil1"] = "P1,P2,P3"
        soll["R1 ab 2026-08-07.teil2"] = "P4"
        return Fall(name: "C25", regeln: "P17-R4, R8", eingabe: eingabe([reise("R1", newYorkAugust())], schnitte: tage), pruefungen: [
            Pruefung(name: "Empfehlung", soll: soll, falsch: ["R1 ab 2026-08-08.angeboten": "ja"]),
        ])
    }

    /// P17-R4, R5
    static func c26() -> Fall {
        let fotos = (Array(1...4) + Array(10...14)).map { tag in
            foto("D\(tag)", "2026-08-\(zweistellig(tag))T10:00Z", "Europe/Zagreb", "HR", "Split")
        }
        return Fall(name: "C26", regeln: "P17-R4, R5", eingabe: eingabe([reise("R1", fotos)]), pruefungen: [
            Pruefung(name: "Empfehlung", soll: ["R1.tageZahl": "9", "R1.dauer": "14", "laengsteReise": "14"]),
        ])
    }
}
