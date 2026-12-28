# Architektur

## Überblick
```
App (SwiftUI, @Observable AppModel)
 ├─ Platform: PhotoKitLibrary · VisionAnalyzer · SystemGeocoder · DeviceConditions · BackgroundWork · Purchases
 └─ AlbumistEngine: AnalysisPipeline (actor) · FactsAssembler · LibraryStatus
       ├─ AlbumistCore  (reine Logik, keine Apple-Frameworks außer Foundation)
       ├─ AlbumistStore (SQLite)
       └─ AlbumistWorldMap (Ressource world.albumistmap)
```
Die gesamte Fachlogik liegt in `AlbumistCore` und ist auf Linux testbar. Plattformzugriffe
stehen hinter Protokollen (`PhotoLibraryReading`, `PhotoLibraryWriting`, `ContentAnalyzing`,
`ReverseGeocoding`, `AnalysisConditions`), die in Tests durch Fakes ersetzt werden.

## Module
| Modul | Aufgabe |
|---|---|
| Domain | `AssetSnapshot`, `CollectionSnapshot`/`CollectionInventory`, Identitäten |
| Trips | Reiseerkennung relativ zu einem zeitlich gleitenden Heimatbereich |
| Places | Offline-Karte, `PlaceResolutionService` (Drosselung, Cache, Verfeinerung), häufige Orte |
| Analysis | Klassifikations-Taxonomie, Screenshot-/Dokument-/Messenger-Auswertung, Medientypen |
| Proposals | `ProposalEngine` erzeugt `AlbumProposal`s je Bereich |
| Matching | `AlbumMatcher` (Mengenvergleich), `AlbumOverlapAnalyzer` (ähnliche Alben) |
| Planning | `OrganizationPlanner` → `ChangePlan` (reine Funktion) |
| Execution | `ChangeExecutor` (idempotente Schritte, Wiederanlauf), `UndoPlanner` |
| Status | Organisationsstatus je Foto, Inbox-Buckets, verwaltete Alben |
| Rules / Search / Naming / Time | Regeln, Suche, Titel und Datumsbereiche, Chronologie |

## Datenfluss
1. **Inventar:** PhotoKit → `AssetSnapshot` (nur Metadaten) und Album-Inventar → Store.
2. **Muster:** Reisen und häufige Orte aus Zeit und GPS.
3. **Orte:** Offline-Karte für Land/Region; Städte über den Apple-Geocoder pro Rasterzelle,
   priorisiert (Reisen zuerst), gedrosselt (40 Anfragen/min) und gecacht.
4. **Inhalte:** Vision-Klassifikation auf lokalen Vorschaubildern.
5. **Text:** OCR und Barcodes nur für Screenshots und Dokumente.
6. **Vorschläge:** `FactsAssembler` bündelt alles zu `AssetFacts` → `ProposalEngine` →
   `AlbumMatcher` → `ProposalSnapshot` (gespeichert).
7. **Plan:** Nutzerentscheidungen → `OrganizationPlanner` → `ChangePlan` (Vorschau).
8. **Ausführung:** `ChangeExecutor` prüft Fingerabdrücke der betroffenen Alben, führt
   Schritte einzeln aus, speichert den Zustand nach jedem Schritt.

Jede Etappe speichert ihren Fortschritt (`analysis_progress`), pausiert an Stapelgrenzen und
setzt beim nächsten Lauf fort. Ergebnisse tragen eine Versionsnummer, damit verbesserte
Analysen gezielt neu laufen.

## Framework-Entscheidungen
SwiftUI (iOS 27, Mindestversion 26; Liquid Glass über Systemleisten), PhotoKit, Vision (neue Swift-API:
`ClassifyImageRequest`, `RecognizeTextRequest`, `DetectBarcodesRequest`), CoreLocation
(`CLGeocoder`), BackgroundTasks (`BGProcessingTask` nachts beim Laden), StoreKit 2,
App Intents. Keine Drittanbieter-Abhängigkeiten.

## Persistenz
Eine SQLite-Datei in *Application Support/Albumist* (vom Backup ausgeschlossen, da aus der
Mediathek rekonstruierbar). Schema und Migrationen: `DATA_MODEL.md`. Es werden keine Bilder
gespeichert; Vorschaubilder kommen jedes Mal frisch aus PhotoKit.

Was nicht rekonstruierbar ist (Ausnahmen, Regeln, Einstellungen außer `analysis.*` und
`execution.*`, verwaltete Alben, Pläne), kopiert `SafetyBackup` als rohe Zeilen in
*Application Support/Albumist Backup/decisions.json*, die im Geräte-Backup liegt (Nutzdaten als
JSON-Text, auf Apple-Geräten mit LZFSE komprimiert, damit die Kopie auch bei großen Mediatheken klein bleibt). Geschrieben
wird zwei Sekunden nach einer Entscheidung, nach jeder Analyse und beim Wechsel in den
Hintergrund. Beim Start einer leeren Datenbank kommen die Entscheidungen sofort zurück, Alben und
Verlauf erst, wenn die Mediathek passt (mindestens die Hälfte der verwalteten Alben existiert; bis dahin liegen sie
daneben in `decisions-albums-<Zeit>.json`, `AlbumsAside`).

Das Merkbuch der Alben (A173) überlebt das Löschen der App: `AlbumMemory` leitet aus Plänen und Album-Einträgen ab, was
der Schlüsselbund halten muss (je Änderung und Album ein Eintrag, `AlbumMemoryEntry`), `AlbumMemoryKeeper` schreibt es
nach jeder Änderung und vor jedem Schritt an Fotos und holt es in eine neue Datenbank zurück (`AlbumMemoryRecall`), immer
über Kennungen, nie über Namen. Reihenfolge beim Start: Sicherung, dann Merkbuch, dann die Album-Prüfung.

## Nebenläufigkeit
Swift 6 mit strikter Prüfung. `AnalysisPipeline`, `PlaceResolutionService` und `AlbumistStore`
sind Actors; die UI-Schicht ist `@MainActor`.

## Gespeicherte Namen mit dem früheren Arbeitsnamen „Sortly“
Paket, Module, Typen, Skripte und Dokumente heißen seit dem 21.11.2026 Albumist. Nur gespeicherte
Namen dürfen sich nicht still ändern, sonst verliert ein Update Daten:
- Datenbankdatei: `DatabaseFile` (Store-Modul) zieht `sortly.sqlite` mit `-wal` und `-shm` einmal
  auf den neuen Namen um, in `AppModel.databaseURL()` bevor die Datenbank öffnet. Gibt es die neue
  Datei schon, bleibt alles, wie es ist; ältere Dateien daneben (etwa nach einem älteren Build, der
  noch einmal lief) bleiben und stehen im Diagnosebericht. Scheitert ein Schritt, wandert alles
  zurück, auch ein Log, das ein früherer Start schon verschoben hatte, und die alte Datei öffnet
  mit ihrem Log unter ihrem Namen (nie eine leere neue Datenbank daneben, nie eine ohne ihr Log);
  scheitert auch der Rückweg, scheitert der Start (Startfehler-Seite), gelöscht wird nichts. Ein
  Log unter beiden Namen: das unter dem neuen Namen ist veraltet und kommt nach
  `Quarantine/<Zeit>-stray/` (verschoben, nicht gelöscht; SQLite spielte es sonst über neuere
  Zeilen; „Neu aufbauen“ behält davon die zwei neuesten, getrennt von den zwei neuesten
  beiseitegelegten Datenbanken), dann
  zieht die Datenbank um; „Neu aufbauen“ nimmt solche Logs beider Namen mit in die Quarantäne.
- JSON-Schlüssel `addedBySortly` und `createdBySortly` der verwalteten Alben (Datenbank,
  Sicherungskopie): feste Rohwerte in `ManagedAlbumState.CodingKeys`.
- Alle anderen gespeicherten Namen tragen den alten Namen nicht: UserDefaults-Schlüssel,
  Schlüsselbund-Dienst, Hintergrund-Aufgaben, Mitteilungen, Kauf-ID, Ordner `Albumist` in
  *Application Support*.

Auch der alte Zweig `claude/sortly-app`, die Appetize-Notiz `sortly-ci` (eine neue Notiz hieße eine
neue Appetize-App mit neuem Testlink) und die Ordner früherer Prüfungen `sortly-review/` behalten ihn.
