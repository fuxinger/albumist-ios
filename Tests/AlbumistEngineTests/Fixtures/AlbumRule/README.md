# Prüfwerte der gelernten Album-Regel (A183, E30-149)

Unverändert aus dem Research-Repo, `research/a183/einbau/` (erzeugt von `bauen.py`, ohne Code der App gerechnet). Nie von Hand ändern: Ist ein
Test rot, ist erst die Ursache zu klären.

| Datei | Inhalt |
|---|---|
| `referenz.json` | 289 echte Lernfotos als Label-Werte, wie Albumist sie speichert (ohne Bild, Quelle oder Konto), und 13 erfundene Grenzfälle; dazu Punkte und Kategorien der Regel bis A183 (`today`) und der neuen (`new`) |
| `bibliothek.json` | 900 davon mit Datum: welche Motiv-Alben daraus vorgeschlagen werden und was in vorhandene Alben dazukommt |
| `vision-labels.txt` | alle Label-Namen, die Vision kennt (macOS 27, revision 2) |

`AlbumRuleReference` liest sie; geprüft wird in `AlbumRuleTests`, `AlbumRuleLibraryTests` und `KnownLabelTests`.
