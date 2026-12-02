<!-- Als Entwurf öffnen: dann läuft je Push nur der Rauchtest. Erst wenn der letzte Commit drin ist,
"Ready for review": das startet den vollen UI-Lauf, dessen "UI verdict (full)" das Merge-Tor ist
(Umbau Stufe 1, 26.11.2026, docs/TESTFLIGHT.md). -->

## Was und warum

<!-- Was ändert sich für die Nutzer, und warum? Kurz, auf Deutsch oder Englisch. -->

## Tests

- [ ] Neue oder geänderte Fälle haben einen automatischen Test (Regel in `docs/TEST_PLAN.md`)
- [ ] `docs/TEST_PLAN.md` und `docs/TEST_COVERAGE_MAP.txt` sind nachgeführt, wenn sich die Abdeckung ändert
- [ ] Neue Texte haben eine englische Übersetzung (CI prüft das)

## Zweitprüfung

<!-- Pflicht bei Analyse, Zählung, Alben anlegen oder rückgängig machen, Käufen, Hintergrundarbeit,
Bau-Strecke und jeder großen Änderung (Projektregel). Fable prüft nur geänderte Logik von Analyse, Zählung,
Alben und Käufen, nur den geänderten Teil (E30-19); alles andere ein frischer, unabhängiger Opus-Agent ohne die
Schlussfolgerung des Autors. -->

- [ ] Nicht nötig (keiner der Bereiche oben), oder:
- Geprüft von: <!-- Fable / Opus-Agent -->, am: <!-- Datum --> auf Commit: <!-- sha -->
- Befunde und was daraus wurde: <!-- je Befund: behoben in <sha> / bewusst offen, warum -->

## TestFlight

- [ ] `docs/TESTFLIGHT_NOTES.md` sagt den Testern, was sie in diesem Build prüfen sollen
- [ ] `docs/CHANGELOG.md` ist ergänzt

<!-- Keine privaten Fotos, Namen oder Orte in Screenshots und Logs: das Repository ist öffentlich. -->
