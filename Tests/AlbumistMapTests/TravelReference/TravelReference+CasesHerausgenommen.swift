import Foundation

// Fälle zu E30-168 (Fuchs 28.12.2026 auf die Frage, ob ein Land im Pass bleibt, wenn alle Fotos davon herausgenommen sind: „Nein, es
// verschwindet“), Regeln L1 bis L7 und Werte vor dem Bau in `sortly-review/z599/SOLLWERTE.md`. Gemeinsames wie in
// `TravelReference+Orte.swift`. Reisen: „Süden“ (Lissabon 16 Fotos am 10. und 11., Rom 8 am 13.6.2023), „Portugal“ (Porto statt Rom).

extension TravelReference {
    static let herausgenommen: [Fall] = [
        fallHeraus("H-A", "ganz Rom", [ohne(sueden, "R")], werte("PT", "", "PT/Lissabon", "1/195", "1"), reisetage("2023-06-10", "2023-06-11", 2)),
        fallHeraus("H-B", "ganz Lissabon", [ohne(sueden, "L", "M")], werte("IT", "", "IT/Rom", "1/195", "1"), reisetage("2023-06-13", "2023-06-13", 1)),
        fallHeraus("H-C", "sechs von acht aus Rom", [ohne(sueden, "R01", "R02", "R03", "R04", "R05", "R06")],
                   werte("IT,PT", "", "IT/Rom,PT/Lissabon", "2/195", "2"), reisetage("2023-06-10", "2023-06-13", 4)),
        fallHeraus("H-D", "sieben von acht aus Rom", [ohne(sueden, "R01", "R02", "R03", "R04", "R05", "R06", "R07")],
                   werte("IT,PT", "", "IT/Rom,PT/Lissabon", "2/195", "2"), reisetage("2023-06-10", "2023-06-13", 4)),
        fallHeraus("H-F", "ganz Lissabon, eine andere Reise nach Porto", [ohne(sueden, "L", "M"), porto2],
                   werte("IT,PT", "", "IT/Rom,PT/Porto", "2/195", "1"), ["reisenJeLand": "IT:1,PT:1", "seit": "2023"]),
        fallHeraus("H-G", "ganz Porto", [ohne(portugal, "O")], werte("PT", "", "PT/Lissabon", "1/195", "1"), reisetage("2023-06-10", "2023-06-11", 2)),
        fallHeraus("H-H", "der ganze erste Tag", [ohne(portugal, "L")], werte("PT", "", "PT/Lissabon,PT/Porto", "1/195", "1"),
                   reisetage("2023-06-11", "2023-06-13", 3)),
        fallHeraus("H-I", "zwei von drei", [ohne(tagInRom(3), "R01", "R02")], werte("IT", "", "IT/Rom", "1/195", "1"),
                   reisetage("2023-06-13", "2023-06-13", 1)),
        fallHeraus("H-J", "von Anfang an nur zwei", [tagInRom(2)], werte("", "", "", "0/195", "keine Zahl"), ["reisen": "1"]),
        fallHeraus("H-K1", "Umstieg, nichts heraus", [ueberDoha], werte("TH", "QA", "TH/Bangkok", "1/195", "1"), [:]),
        fallHeraus("H-K2", "Umstieg, zwei von drei heraus", [ohne(ueberDoha, "D1", "D2")], werte("TH", "QA", "TH/Bangkok", "1/195", "1"), [:]),
        fallHeraus("H-K3", "Umstieg, alle drei heraus", [ohne(ueberDoha, "D")], werte("TH", "", "TH/Bangkok", "1/195", "1"), [:]),
        fallHeraus("H-L", "alle Fotos", [ohne(sueden, "L", "M", "R")], ["laender": "", "staedte": "", "umstieg": "", "anteil": "0/195"],
                   ["reisen": "0", "seit": keinWert, "laengsteReise": keinWert]),
        fallHeraus("H-M", "die Fotos aus der Stadt; übrig sind die vom Flughafen", [ohne(inDoha, "S")],
                   werte("QA", "", "QA/Doha", "1/195", "1"), ["reisen": "1"]),
    ]

    static func fallHeraus(_ name: String, _ was: String, _ teile: [Teil], _ soll: [String: String], _ dazu: [String: String]) -> Fall {
        Fall(name: name, regeln: "E30-168: \(was)", eingabe: eingabe(teile), pruefungen: [Pruefung(name: "Empfehlung", soll: und(soll, dazu))])
    }

    /// Dieselbe Reise ohne die Fotos, deren Kennung mit einem der `praefixe` beginnt.
    static func ohne(_ teil: Teil, _ praefixe: String...) -> Teil {
        var teil = teil
        teil.reise.herausgenommen = Set(teil.reise.fotoIds.filter { id in praefixe.contains { id.hasPrefix($0) } })
        return teil
    }

    /// Acht Fotos eines Tages, 10:00 bis 17:00 Uhr UTC.
    static func tag(_ praefix: String, _ datum: String, _ stelle: Stelle, _ anzahl: Int = 8) -> [Foto] {
        reihe(praefix, anzahl, "\(datum)T10:00Z", "\(datum)T17:00Z", stelle)
    }

    static let lissabon = Stelle("Europe/Lisbon", "PT", "Lissabon"), portoStadt = Stelle("Europe/Lisbon", "PT", "Porto")
    static let romStadt = Stelle("Europe/Rome", "IT", "Rom")
    static let sueden = reise("R1", tag("L", "2023-06-10", lissabon) + tag("M", "2023-06-11", lissabon) + tag("R", "2023-06-13", romStadt))
    static let portugal = reise("R1", tag("L", "2023-06-10", lissabon) + tag("M", "2023-06-11", lissabon) + tag("O", "2023-06-13", portoStadt))
    static let porto2 = reise("R2", tag("P", "2024-05-05", portoStadt) + tag("Q", "2024-05-06", portoStadt))
    static func tagInRom(_ anzahl: Int) -> Teil { reise("R1", tag("R", "2023-06-13", romStadt, anzahl)) }

    /// Wie C4: drei Fotos beim Umsteigen in Doha, dann Bangkok.
    static let ueberDoha = reise("R1", reiheAm("HIA", "D", 3, "2026-02-10T18:00Z", "2026-02-10T18:30Z").enumerated().map { index, foto in
        var foto = foto
        foto.id = "D\(index + 1)"
        return foto
    } + bangkok())
    /// Drei Fotos in der Stadt Doha und am nächsten Abend drei am Flughafen: kein Umstieg, auch wenn die drei aus der Stadt fehlen.
    static let dohaStadt: Stelle = {
        var stelle = Stelle("Asia/Qatar", "QA", "Doha")
        stelle.punkt = Punkt(breite: 25.2866, laenge: 51.5330)
        return stelle
    }()
    static let inDoha = reise("R1", reihe("S", 3, "2026-02-10T08:00Z", "2026-02-10T12:00Z", dohaStadt)
        + reiheAm("HIA", "D", 3, "2026-02-11T18:00Z", "2026-02-11T19:00Z"))
}
