# Update-Fixtures (Build 41 und Build 48)

Dateien, wie die TestFlight-Builds 41 (`build-41`, Schema 6) und 48 (`build-48`, Schema 7) sie auf
einem iPhone hinterlassen. `UpdateFromEarlierBuildsTests` öffnet sie mit dem aktuellen Code.

| Datei | Was auf dem iPhone | Woher |
|---|---|---|
| `albumist.sqlite` | Datenbank in `Application Support/Albumist/` | Store-Code des Builds |
| `decisions.json` | Sicherungskopie in `Application Support/Albumist Backup/` | `AlbumistStore.safetyBackup().write(to:)` des Builds |
| `purchases.ledger.json` | UserDefaults-Wert `purchases.ledger` (Gratis-Alben, auch im Schlüsselbund) | `JSONEncoder().encode(FreeAlbumLedger)` wie `Purchases.saveLedger` |
| `manifest.json` | – | was der Generator dabei notiert hat (IDs, Zählungen); die Tests prüfen dagegen |

## So erzeugt (29.11.2026)

Echt erzeugt, nicht nachgebaut: `FixtureWriter/main.swift.txt` lief als ausführbares Ziel in einem
`git worktree` des jeweiligen Tags auf Linux (Swift 6.2.3) und benutzte nur den Code dieses Builds:
`AnalysisPipeline.run` über eine erfundene Mediathek (`LibraryBuilder`, 49 Fotos: Zuhause „Testort A“,
drei Reisen nach „Testort B/C/D“, Ortsnamen vom `FakeGeocoder`, keine Weltkarte), dann wie die App:

- Plan A: Reise-Album „Testreise A“ angelegt und behalten (Beleg mit `finalize`).
- Plan B: Album „Testreise B“ angelegt, dann rückgängig gemacht (Undo-Plan, Gratis-Album zurück).
- Plan C: „Testreise C“, App nach dem vierten Journal-Schreiben beendet: unterbrochener Plan
  (`running`, erster Schritt fertig, steht in `execution.pendingFinalization`).
- Entscheidungen: abgelehnter Vorschlag, zwei ignorierte Fotos, ein ausgeschlossenes Foto, ein aus
  Album A herausgenommenes Foto (`neverAdd`), eine Regel, eigene Titel, Zuhause bestätigt mit früherem
  Zuhause, eigener Ort „Testort E“, Reise geteilt und zusammengelegt, ein Foto aus der Reise genommen,
  Probejahr 2025, Einstellungen abweichend vom Standard, Name eines häufigen Orts, ein erkannter Text.

Befehle (Ordner frei wählbar, außerhalb des Repos):

```sh
git worktree add --detach /tmp/wt-41 build-41^{commit}
mkdir -p /tmp/wt-41/Sources/FixtureWriter
cp Tests/AlbumistEngineTests/Fixtures/FixtureWriter/main.swift.txt /tmp/wt-41/Sources/FixtureWriter/main.swift
# in /tmp/wt-41/Package.swift unter `targets:` eintragen:
#   .executableTarget(name: "FixtureWriter", dependencies: ["AlbumistCore", "AlbumistStore",
#                     "AlbumistEngine", "AlbumistWorldMap", "AlbumistTestSupport"]),
(cd /tmp/wt-41 && swift build --product FixtureWriter && ./.build/debug/FixtureWriter /tmp/out-41 build-41)
```

Danach, nur um die Datei klein zu halten: das Schreib-Log in die Datenbank übernommen und verdichtet
(`PRAGMA journal_mode=DELETE; PRAGMA page_size=1024; VACUUM;` mit Pythons `sqlite3`). Inhalt,
`user_version` und Zeilen bleiben gleich; ohne diesen Schritt wären es 150 KB Datenbank und 0,9 MB
Log. Einmal geprüft: auch die unverdichteten Dateien mit Log bestehen alle Tests (29.11.2026).

Grenzen: Auf dem iPhone ist `decisions.json` mit LZFSE gepackt (`SafetyBackup.write`, nur Darwin);
unter Linux schreibt derselbe Code unkomprimiertes JSON. Das Entpacken prüft nur ein Mac-Lauf.
StoreKit-Käufe und der Schlüsselbund stehen in keiner Datei hier.

Die Daten sind erfunden (Ortsnamen „Testort …“, Titel „Testreise …“); die Koordinaten sind
Stadtmitten aus `Fixture.Places`.

# Testreisen (`TripPlaces`)

`trips-v1.json` (60 Testreisen mit erwartetem Namen und Ordner) für `LibraryKindTests` (E30-101), an den Orten aus
`CityAlbum/orte-v1.json` (40 Städte weltweit mit je drei Nachbarorten, elf an einer Grenze, sechs Paare gleichen Namens).
Unveränderte Kopie aus dem Research-Repo (`kampagnen/linux/orte`: `reisen-v1.json`, dort auch die Prüfskripte): nur aus
den Regeln und den Ortsdaten geschrieben, ohne ein Ergebnis der App.

Daten: GeoNames (https://www.geonames.org), Lizenz CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/); deutsche
Namen und Zeitzonen von dort, die Auswahl und die Reisen sind eigene Zutat. Nur in den Tests, nicht in der App.

# Fotos auf dem Meer (`SeaPlaces`)

`sea-v1.json` (30 Punkte: offenes Meer, Flug, Plattform, Hafen, Mole, Insel, See, Antarktis, umstrittene Gebiete) für
`SeaAndOverseasTests` (E30-106 Punkt 4). Unveränderte Kopie aus dem Research-Repo (`kampagnen/linux/meer-v1.json`,
Fassung 2; Herleitung und Prüfskript dort in `MEER.md` und `pruefe_meer.py`). Koordinaten von Hand gewählt, keine
Aufnahmen; Kartenlinks: © OpenStreetMap-Mitwirkende. Nur in den Tests, nicht in der App.

# Namen für Reisen im eigenen Land (`TripNames`)

`reisenamen-v1.json` (40 erfundene Reisen in vier Ländern mit Orten, Fotozahlen und Sollnamen, deutsch und englisch) für `TripNameReferenceTests`
(E30-171). Gleicher Inhalt wie im Research-Repo (`kampagnen/linux/reisenamen-v1.json`, eine Reise je Zeile; Prüfskript dort: `pruefe_reisenamen.py`).
