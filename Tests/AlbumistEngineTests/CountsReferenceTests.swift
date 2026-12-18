import Foundation
import Testing

/// A159 T2 (Fuchs 17.12.2026, E30-90, Punkte 5 und 11 und die Zähl-Teile von 1, 12 und 14): die Sollwerte zu „sortiert“, „Offen“,
/// „Vielleicht passend“, Startseite, Anlegen, Unterbrechung und Fortschritt halten ihre eigene Referenz. Regel und Referenz schrieben
/// zwei frische Agenten, die die App nicht bauen und keinen App-Code gelesen haben (E30-51; Regel mit Belegen, offenen Fragen F1–F8
/// und Fällen: `sortly-review/a159-sollwerte/t2/REGEL.md`, Lesarten: `NOTIZEN.md`). Kein Tor für die App: Die Tests des Baus
/// vergleichen die App mit `CountsReference`; jede Abweichung wird ein Befund mit Test.
@Suite("A159 T2: Sollwerte zu sortiert, Vielleicht, Startseite, Anlegen und Fortschritt")
struct CountsReferenceTests {
    static let names = CountsReference.faelle.map(\.name)

    /// Je Fall: jede Prüfung unter ihren Antworten, die Regeln „für jeden Fall“ und die Kontrolle nach der alten Regel („heute“).
    @Test(arguments: names)
    func theCaseHoldsItsValues(_ name: String) throws {
        let fall = try #require(CountsReference.faelle.first { $0.name == name })
        let lines = Self.deviations(fall)
        #expect(lines.isEmpty, "\(lines.joined(separator: "\n"))")
    }

    /// Je Fall: Wo die Tabelle für dieselbe Eingabe je Antwort andere Werte nennt, ist der Wert über alle Antworten
    /// „ungemessen“. Rechnet alle 384 Antworten je Fall (rund 12 s im Container), darum nur auf Wunsch:
    /// `ALBUMIST_REFERENCE_ALL_ANSWERS=1 swift test --filter CountsReferenceTests`.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ALBUMIST_REFERENCE_ALL_ANSWERS"] != nil), arguments: names)
    func aValueThatDependsOnAnAnswerIsUnmeasured(_ name: String) throws {
        let fall = try #require(CountsReference.faelle.first { $0.name == name })
        let lines = Self.unmeasured(fall)
        #expect(lines.isEmpty, "\(lines.joined(separator: "\n"))")
    }

    /// P14-R2: Während eines Laufs wächst die Fortschritts-Zahl nie zurück, unter beiden Antworten auf F7.
    @Test(arguments: CountsReference.FrageF7.allCases)
    func theProgressNeverGoesBack(_ answer: CountsReference.FrageF7) {
        var previous = -1
        for done in 0...247 {
            var input = CountsReference.Eingabe(fotos: CountsReference.fotos(CountsReference.ids("f", 1, 247)))
            input.analyse = CountsReference.Analyse(laeuft: true, schrittFertig: [247, done])
            let number = CountsReference.rechne(input, CountsReference.mit(\.f7, answer)).fortschritt.zahl
            #expect(number >= previous && number <= 247, "Schritt 2 bei \(done): \(number) nach \(previous)")
            previous = number
        }
    }

    static func deviations(_ fall: CountsReference.Fall) -> [String] {
        var lines: [String] = []
        for check in fall.pruefungen {
            let input = check.eingabe ?? fall.eingabe
            let result = CountsReference.rechne(input, check.antworten)
            let actual = CountsReference.flach(result)
            for (key, wanted) in check.soll.sorted(by: { $0.key < $1.key }) where actual[key] != wanted {
                lines.append("\(fall.name) \(check.name): \(key) soll „\(wanted)“, ist „\(actual[key] ?? "fehlt")“")
            }
            lines += CountsReference.invarianten(result).map { "\(fall.name) \(check.name): \($0)" }
            if !check.heute.isEmpty {
                let control = CountsReference.kontrolleHeute(input, check.antworten)
                for (key, wanted) in check.heute.sorted(by: { $0.key < $1.key }) where control[key] != wanted {
                    lines.append("\(fall.name) \(check.name) heute: \(key) soll „\(wanted)“, ist „\(control[key] ?? "fehlt")“")
                }
                if check.heute.allSatisfy({ actual[$0.key] == $0.value }) { lines.append("\(fall.name) \(check.name): trennt nicht von heute") }
            }
        }
        return lines
    }

    static func unmeasured(_ fall: CountsReference.Fall) -> [String] {
        var perAnswer: [String: Set<String>] = [:]
        for check in fall.pruefungen where check.eingabe == nil {
            for (key, wanted) in check.soll { perAnswer[key, default: []].insert(wanted) }
        }
        let differing = perAnswer.filter { $0.value.count > 1 }
        guard !differing.isEmpty else { return [] }
        var lines: [String] = []
        let all = CountsReference.rechneAlle(fall.eingabe)
        for key in differing.keys.sorted() where all[key] != CountsReference.ungemessen {
            lines.append("\(fall.name) alle Antworten: \(key) soll ungemessen, ist „\(all[key] ?? "fehlt")“")
        }
        return lines
    }
}
