import Foundation
import Testing

/// A159 T1 (Fuchs 17.12.2026, E30-90, Punkte 4 und 17): die Sollwerte zu Reisen, Ländern, Städten und Reisetagen halten
/// ihre eigene Referenz. Regel und Referenz schrieben zwei frische Agenten, die die App nicht bauen und keinen zählenden Code
/// gelesen haben (E30-51; Regel mit Belegen, Fragen F1–F11 und Fällen: `sortly-review/a159-sollwerte/t1/REGEL.md`, der
/// Umstieg „zwischen zwei Flügen“ in `P4-R5-NEU.md`, Lesarten: `NOTIZEN.md`). Fuchs nahm die Empfehlungen an (E30-92).
/// Kein Tor für die App: Die Tests des Baus vergleichen die App mit `TravelReference`; jede Abweichung wird ein Befund
/// mit Test.
@Suite("A159 T1: Sollwerte zu Reisen, Ländern und Reisetagen")
struct TravelReferenceTests {
    static let names = TravelReference.faelle.map(\.name)

    /// Je Fall: jede Prüfung unter ihren Antworten und die Kontrolle nach der Uhr des iPhones (der Fehler, den Punkt 17
    /// behebt).
    @Test(arguments: names)
    func theCaseHoldsItsValues(_ name: String) throws {
        let fall = try #require(TravelReference.faelle.first { $0.name == name })
        let lines = Self.deviations(fall)
        #expect(lines.isEmpty, "\(lines.joined(separator: "\n"))")
    }

    /// Je Fall: Wo die Tabelle für dieselbe Eingabe je Antwort andere Werte nennt, ist der Wert über alle Antworten
    /// „ungemessen“. Rechnet alle 5.188 Antworten je Fall (rund 20 s im Container), darum nur auf Wunsch:
    /// `ALBUMIST_REFERENCE_ALL_ANSWERS=1 swift test --filter TravelReferenceTests`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ALBUMIST_REFERENCE_ALL_ANSWERS"] != nil), arguments: names)
    func aValueThatDependsOnAnAnswerIsUnmeasured(_ name: String) throws {
        let fall = try #require(TravelReference.faelle.first { $0.name == name })
        let lines = Self.unmeasured(fall)
        #expect(lines.isEmpty, "\(lines.joined(separator: "\n"))")
    }

    /// P4-R11: der Anteil der Welt teilt durch die 195 Staaten.
    @Test func theWorldHasOneHundredNinetyFiveStates() {
        #expect(TravelReference.standardTabellen.staaten.count == 195)
    }

    static func deviations(_ fall: TravelReference.Fall) -> [String] {
        var lines: [String] = []
        for check in fall.pruefungen {
            let input = check.eingabe ?? fall.eingabe
            let actual = TravelReference.flach(TravelReference.rechne(input, check.antworten))
            for (key, wanted) in check.soll.sorted(by: { $0.key < $1.key }) where actual[key] != wanted {
                lines.append("\(fall.name) \(check.name): \(key) soll „\(wanted)“, ist „\(actual[key] ?? "fehlt")“")
            }
            if !check.falsch.isEmpty {
                let control = TravelReference.kontrolleNachIPhoneZeit(input, check.antworten)
                for (key, wanted) in check.falsch.sorted(by: { $0.key < $1.key }) where control[key] != wanted {
                    lines.append("\(fall.name) \(check.name) nach iPhone-Zeit: \(key) soll „\(wanted)“, ist „\(control[key] ?? "fehlt")“")
                }
            }
        }
        return lines
    }

    static func unmeasured(_ fall: TravelReference.Fall) -> [String] {
        var perAnswer: [String: Set<String>] = [:]
        for check in fall.pruefungen where check.eingabe == nil {
            for (key, wanted) in check.soll { perAnswer[key, default: []].insert(wanted) }
        }
        let differing = perAnswer.filter { $0.value.count > 1 }
        guard !differing.isEmpty else { return [] }
        var lines: [String] = []
        let all = TravelReference.rechneAlle(fall.eingabe)
        for key in differing.keys.sorted() where all[key] != TravelReference.ungemessen {
            lines.append("\(fall.name) alle Antworten: \(key) soll ungemessen, ist „\(all[key] ?? "fehlt")“")
        }
        return lines
    }
}
