import Foundation

// Fälle zu Z600 (nachgeholte Prüfung vom 27.12.2026, B4): Ein Tag an Land von einem Schiff aus ist kein Umstieg, auch wenn die Hafenstadt
// höchstens 4 km neben ihrem Flughafen liegt. Regel vor dem Bau: „Weiter als 300 km vom Nachbarfoto“ (S4) heißt nur dann geflogen, wenn der Weg
// schneller ging als mit dem Schiff (50 km/h) oder der Aufenthalt nur „ein paar Stunden am Flughafen“ war (E30-106 Regel 5: höchstens
// 1,5 km von seiner Mitte, höchstens sechs Stunden). S1, S2 und S3 bleiben, wie sie sind. Gemeinsames wie in `TravelReference+Orte.swift`.

extension TravelReference {
    static let schiff: [Fall] = [k1(), k2(), k3(), k4()]

    /// Karibik: Miami, George Town (731,6 km, 41 h), Cozumel (597,8 km, 18 h), Miami (905,1 km, 41 h), an Land je sieben Stunden.
    static func k1() -> Fall {
        let fotos = reiheAm("MIA", "A", 3, "2026-03-01T14:00Z", "2026-03-01T20:00Z") + reiheAm("GCM-A", "G", 20, "2026-03-03T13:00Z", "2026-03-03T20:00Z")
            + reiheAm("CZM-A", "C", 20, "2026-03-04T14:00Z", "2026-03-04T21:00Z") + reiheAm("MIA", "B", 5, "2026-03-06T14:00Z", "2026-03-06T18:00Z")
        let weg = und(herleitung("KY#1", "G01–G20 (20): Flughafen ja, 0,0 km, 7 h, 1 Ortsdatum", davor: "A03, 731,6 km, 41 h: Land",
                                 danach: "C01, 597,8 km, 18 h: Land"),
                      herleitung("MX#1", "C01–C20 (20): Flughafen ja, 0,0 km, 7 h, 1 Ortsdatum", davor: "G20, 597,8 km, 18 h: Land",
                                 danach: "B01, 905,1 km, 41 h: Land"))
        let soll = werte("KY,MX,US", "", "KY/George Town,MX/Cozumel,US/Miami", "2/195", "3")
        return Fall(name: "K1", regeln: "P4-R5 (S4), Z600", eingabe: eingabe([reise("R1", fotos)]),
                    pruefungen: empfehlung(und(soll, reisetage("2026-03-01", "2026-03-06", 6)), weg))
    }

    /// Nur der Flughafen Zürich, 40 Minuten: Umstieg, auch wenn das nächste Foto erst sechs Tage später kommt (44 km/h).
    static func k2() -> Fall {
        let fotos = reiheAm("P302", "N", 5, "2026-09-20T08:00Z", "2026-09-20T17:00Z")
            + [fotoAm("ZRH", "Z1", "2026-09-21T06:00Z"), fotoAm("ZRH", "Z2", "2026-09-21T06:20Z"), fotoAm("ZRH", "Z3", "2026-09-21T06:40Z")]
            + reiheAm("NYC", "Y", 20, "2026-09-27T06:40Z", "2026-09-29T22:00Z")
        let weg = herleitung("CH#1", "Z1–Z3 (3): Flughafen ja, 0,0 km, 40 min, 1 Ortsdatum", davor: "N05, 302,0 km, 13 h: Flug S4",
                             danach: "Y01, 6320,7 km, 144 h: Flug S4")
        return Fall(name: "K2", regeln: "P4-R5 (S4), Z600", eingabe: eingabe([reise("R1", fotos)]),
                    pruefungen: empfehlung(und(ueberZuerichUmstieg, reisetage("2026-09-20", "2026-09-29", 10)), weg))
    }

    /// Ein Tag in Salzburgs Altstadt nach Athen (1393,0 km), dann nach Hause: nach 27 Stunden geflogen (51,6 km/h), also Umstieg bis zum Tipp.
    static func k3() -> Fall {
        ausAthen("K3", bis: "2026-05-04T07:00Z", davor: "A05, 1393,0 km, 27 h: Flug S4", werte("GR", "AT", "GR/Athen", "1/195", "1"))
    }

    /// Dasselbe nach 29 Stunden (48,0 km/h): kein Flug belegt, ein Besuch.
    static func k4() -> Fall {
        ausAthen("K4", bis: "2026-05-04T05:00Z", davor: "A05, 1393,0 km, 29 h: Land", werte("AT,GR", "", "AT/Salzburg,GR/Athen", "2/195", "2"))
    }

    static func ausAthen(_ name: String, bis letztes: String, davor seite: String, _ soll: [String: String]) -> Fall {
        let weg = herleitung("AT#1", salzburgAmFlughafen, davor: seite, danach: salzburgNachHause)
        return Fall(name: name, regeln: "P4-R5 (S4), Z600", eingabe: salzburg(reiheAm("ATH", "A", 5, "2026-05-02T07:00Z", letztes)),
                    pruefungen: empfehlung(und(soll, reisetage("2026-05-02", "2026-05-05", 4)), weg))
    }

    static func empfehlung(_ soll: [String: String], _ weg: [String: String]) -> [Pruefung] { [Pruefung(name: "Empfehlung", soll: und(soll, weg))] }
}
