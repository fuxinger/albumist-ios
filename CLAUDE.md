# Albumist: Regeln für jeden Agenten

Diese Datei liest jeder Agent zuerst, auch jeder Unter-Agent. Ein Auftrag an einen Unter-Agenten
beginnt mit „Lies CLAUDE.md“. Sie fasst nur zusammen; die Einzelheiten stehen in den genannten
Dateien. Gilt etwas noch nicht technisch, steht davor „Ziel:“.

## Schutz der Fotos (gilt immer, Wort für Wort aus den Projektvorgaben)

- Fotos und Auswertungen verlassen nie das iPhone.
- Albumist löscht oder verändert nie Originalfotos. Es legt nur Alben und Ordner an und entfernt nur diese.
- Ist unklar, ob ein Schritt geklappt hat, gilt er als nicht erledigt.
- Keine stillen Änderungen an der Mediathek: Jede Änderung sieht der Nutzer vorher und kann sie rückgängig machen.

## Nie

- Gegen den Schutz der Fotos verstoßen.
- In `main` zusammenführen, bevor alle Tore grün sind („UI verdict (full)“, wo nötig die Zweitprüfung). Sind sie grün,
  mergt der Strang selbst und meldet es danach kurz (Fuchs 29.11.2026: „Mergen kannst du immer selber“).
- Einen Lauf wiederholen, bis er grün ist. Ein wackelnder Test wird gezählt (`UI_FLAKY_RETRY`) und repariert.
  Ausnahme Kontrastprüfung (Koordinator 27.11.2026): Hängt die Barrierefreiheitsprüfung zweimal, und die
  drei anderen Prüfarten werden fertig, gibt es genau eine Wiederholung nur der Kontrastprüfung, nachdem die
  App im Hintergrund war und zurückkam (derselbe Bildschirm), gezählt als `UI_FLAKY_RETRY` und in der
  Tageskennzahl ausgewiesen (`AccessibilityUITests.contrastHangRetry`). Hängt sie wieder: echter Befund.
  Eine Kontrastprüfung, die fertig wird und etwas findet, wird nie wiederholt.
- Einen Test still abschalten. Hängt oder scheitert ein Test zum zweiten Mal an derselben Stelle ohne belegte App-Schuld,
  stellt ihn der Strang binnen einer Stunde auf „nur melden, gezählt“ (Fuchs 29.11.2026): Eintrag in
  `.github/ui-report-only.json` (Test, genauer Fehlertext, Befund, beide Läufe) und in den Befunden, weiter untersuchen,
  nach dem Fix den Eintrag löschen. Echte App-Fehler, Abstürze und jeder andere Fehlertext bleiben rot.
- Fremde Mac-Läufe abbrechen. Läufe auf einem überholten Stand bricht die Bau-Strecke selbst ab.
- Als Unter-Agent `mcp__hearthbot__*` aufrufen; mit Fuchs spricht nur der Strang.
- Termine als Ziel setzen: Fuchs sagt, wann etwas fertig ist und wann es in den App Store geht (Fuchs 29.11.2026).
  Zeitangaben nur als Schätzung (frühestens, wahrscheinlich, spätestens).
- Geld ausgeben, etwa für bezahlte Macs oder Xcode Cloud (Fuchs 30.11.2026: „Ich brauch keine bezahlten macs“).
- Neue Funktionen in Version 1.0 aufnehmen: Der Umfang ist eingefroren (Entscheidung 12,
  `docs/DECISIONS.md`); neue Ideen kommen auf die Liste „Später / 1.1“.

## Immer

1. Zuerst `docs/CODEMAP.md` lesen, dann gezielt die betroffenen Dateien.
2. Ursache mit Beleg (Log, Diagnosebericht, nachgestellter Test), nie raten. Prüfen, wo derselbe Fehler noch steckt.
3. Jeder Fehler und jeder neue Fall bekommt einen Test auf der schnellsten Ebene, die ihn sicher fängt:
   Linux-Kerntest vor App-Test auf dem Mac, Bedienungstest nur für das, was nur die Oberfläche zeigt.
   Fand Fuchs oder ein Tester den Fehler, wird auch die Testlücke benannt und geschlossen.
4. Swift-Code vor jedem Push im Container bauen und seine Tests dort ausführen
   (Werkzeug und Befehl: `STATUS.md`, Abschnitt „Rahmenbedingungen“). Zeilen höchstens 160 Zeichen.
5. Pull Requests als Entwurf öffnen (nur Rauchtest). Mit dem letzten Commit auf „Ready for review“:
   das startet den vollen Bedienungsdurchgang, „UI verdict (full)“ ist das Merge-Tor
   (`.github/pull_request_template.md`, `docs/TESTFLIGHT.md`). Nicht auf das Go eines anderen Strangs warten.
   „Ready“ erst, wenn nichts mehr nachkommt (Zweitprüfung durch, Linux grün). Solange der volle Lauf läuft, kein
   Commit auf diesen PR, außer der Lauf ist schon rot (30.11.2026: seit 27.11. gingen 24 % der Mac-Zeit an Läufe,
   die ein neuer Commit überholte; Fuchs: „Die Läufe brauchen wir auch alle und immer wieder?“).
6. Erst messen, dann optimieren, auch bei Tests und Bau-Strecke: Laufzeit vorher und nachher in den PR.
7. Der Diagnosebericht wächst mit neuen Funktionen mit.
8. Ein neuer Testansatz (neue Test-Maschinerie, neue Art von Test, neue Testdaten auf dem Mac) bekommt zuerst einen
   kurzen Mac-Beweis von wenigen Minuten mit gemessener Dauer, bevor er ganz gebaut und zweitgeprüft wird
   (Fuchs 30.11.2026, Befund Z21: S4 und S5 waren nur auf Linux geprüft und scheiterten erst auf dem Mac).
9. Lange rote Läufe vermeiden, lange Prüfungen nur, wenn nötig (Fuchs 30.11.2026, E30-9, A71): vor „Ready“ ist
   alles Prüfbare auf Linux oder im kurzen Mac-Lauf grün; Zwischenstände bleiben Entwurf, App-Änderungen werden
   vor main gebündelt, Doku- und Test-PRs brauchen keinen vollen Lauf. Jede neue Prüf- oder Schutzzeile der
   Bau-Strecke wird als Skript gegen gespeicherte echte Mac-Ausgaben getestet, grüner und roter Fall (Befund Z26).
   Der UI-Lauf eines Pull Requests startet keinen Mac, wenn App-Regeln oder SwiftLint seines Commits rot sind oder
   seine Linux-Kerntests schon rot fertig sind (`linux_gate.py`); der Mac-Job von CI wartet auf alle drei.
10. Am Ende berichten: geändert, getestet (mit Lauf), offen, selbst entschieden (umkehrbar).

## Prüfen nach Risiko

| Stufe | Bereiche | Was nötig ist |
|---|---|---|
| A | Analyse, Zählung, Alben anlegen oder rückgängig machen, Käufe, Hintergrundarbeit, Bau-Strecke, Upload-Tor | alle Fälle der Prüfliste in den Projektvorgaben als Tests, dazu eine Zweitprüfung |
| B | Bildschirme | Entwurf für Fuchs vor dem Bau, Bildschirmfotos hell, dunkel, größte Schrift, betroffene Fälle der Prüfliste |
| C | Texte, Tests, Doku | schnelle Tests, ein echter Lauf |

Zweitprüfung: Fable nur für Analyse, Zählung, Alben anlegen/rückgängig und Käufe; sonst ein frischer
Opus-Agent ohne die Schlussfolgerung des Autors, immer mit Denkstufe max (siehe unten). Sie beginnt erst, wenn der Code gebaut ist und die
schnellen Tests grün sind. Höchstens zwei Runden; Runde 2 prüft nur die Korrekturen aus Runde 1.
Kleinigkeiten danach kommen auf die Befunde-Liste. Findet Runde 2 noch einen schweren Fehler, wird der
Ansatz vereinfacht und Fuchs erfährt es. Der PR nennt Prüfer, Commit und die Zahl der Runden.

Denkstufe (Fuchs 30.11.2026, E30-10): fest je Strang, nur Fuchs ändert sie in eigenen Worten, ein
Strang nie von sich aus.

| Stufe | Stränge |
|---|---|
| max | Bau-Strecke, Käufe, Senior-Prüfungen, Fragen-Strang |
| hoch | Design, Karte, Texte, App-Store |

Mittel nie. Zweitprüfungen und die Ursachensuche bei einem roten Lauf ohne klare Ursache laufen als
eigener Agent mit Denkstufe max, auch in einem Strang auf hoch. Der Koordinator bleibt auf niedrig
(mehr erlaubt der Projekt-Chat nicht).

Mac-Kurzbeweis (Fuchs 30.11.2026, BEFUNDE Z21): Eine neue Testart oder neue Test-Maschinerie
(Bau-Strecke, Testhilfen, alles, was nur der Mac ausführt) zeigt zuerst an einem Bildschirm oder
einem Fall auf dem Mac, dass der Ansatz trägt, bevor sie ausgebaut wird. Das ist Voraussetzung für
die Zweitprüfung. Der Beweis ist schlank: der Ablauf „Mac proof“ (`.github/workflows/mac-proof.yml`,
ein Mac, nur eine Testklasse, keine Tore), seine Minuten stehen im PR.

## Wo was steht

| Frage | Datei |
|---|---|
| Entscheidungen von Fuchs | `docs/DECISIONS.md` |
| Testplan und Tore | `docs/TEST_PLAN.md`, `docs/TEST_COVERAGE_MAP.txt` |
| Bau-Strecke, TestFlight | `docs/TESTFLIGHT.md`, `.github/workflows/`, `.github/scripts/` |
| Feste Kennungen für Bedienungstests | `docs/UI_IDENTIFIERS.md` |
| Bekannte Grenzen | `docs/KNOWN_LIMITATIONS.md` |
| Start-Checkliste | `docs/launch/LAUNCH_CHECKLIST.md` |
| Datenschutz-Versprechen (wortgleich geprüft von `PromiseWordingTests`) | `docs/PRIVACY.md` |

Das Repository ist öffentlich: keine privaten Fotos, Namen oder Orte in Screenshots, Logs und Tests.
