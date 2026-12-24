# Featuring-Bewerbung (App Store Connect → Nominierungen)

Stand 26.11.2026: Lektorat (natives Englisch, eine Erzählperspektive, Apples Schreibweisen),
jede Aussage am Code gegengeprüft, danach unabhängige Zweitprüfung (US-Lektorat) eingearbeitet.
Ersetzt die Fassung vom 21.11., den Entwurf vom 14.11. und den
Entwurf in `/mnt/project-files/sortly-launch/Featuring-Bewerbung-Entwurf.md`.

## Was Apple sagt (gelesen 21.11., nachgeprüft 26.11.2026)

- Wo: App Store Connect → Albumist → **Featuring** → **Nominations** → „+“. Rollen: Kontoinhaber,
  Admin, App Manager, Marketing. Eine Nominierung lässt sich als Entwurf speichern.
- Typen: **App Launch**, App Enhancements, New Content. Typ ist nach dem Absenden nicht änderbar.
- Wann: Die Seite „Getting featured“ nennt **mindestens zwei Wochen** Vorlauf, die Hilfeseite zur
  Nominierung empfiehlt mindestens drei; für mehr Chancen **bis zu drei Monate**. Für eine
  „Story“ (Artikel im Heute-Tab) braucht die Redaktion etwa 8 Wochen. Das Datum lässt sich später
  anpassen, also **früh einreichen und Datum nachziehen**.
- Die Redaktion liest jede Woche. Wichtigster Satz aus Apples Gespräch mit Entwicklern: **„We don't
  feature games that we haven't played.“** Darum gehört der öffentliche TestFlight-Link hinein;
  Apple erlaubt ihn ausdrücklich unter „Supplemental Materials“ (bis 5 Links).
- Worauf Apple achtet (Seite „Getting featured“, ausdrücklich „no checklist“): Bedienung,
  Gestaltung, Innovation („solve a unique problem“), Einzigartigkeit („fresh approach to a familiar
  category“), Barrierefreiheit, Sprachen und die Produktseite (Bilder, Video, Texte, Bewertungen).
- „Helpful Details“ ist laut Apple der Platz für Barrierefreiheit, Inklusion, Priorität und
  „unique aspects of your app or team“: hier gehört der persönliche Satz hin.
- Grenzen der Felder: Name **60**, Beschreibung **1.000**, „Helpful Details“ **500** Zeichen
  (Apples Vorlage für Nominierungen, gelesen in der Featuring-Prüfung 30.11.2026, F-02; die
  Fassung vom 26.11. sagte hier, es gebe keine Grenzen). Ein Linux-Test prüft die drei Felder
  unten (`LaunchTextsTests.featuringFieldsFitApplesLimits`), mit Platz für den persönlichen Satz.

## Haltung

Albumist ist eine **Ergänzung zur Fotos-App**: Es füllt Apples Fotos-App mit echten Alben. Keine
Liste von Apple-Techniken (bewegt keine Redaktion), sondern was Menschen davon haben. Das ist genau
die Art App, die Apples Redaktion gern zeigt (macht ein Apple-Erlebnis besser, nutzt Apple-Technik,
schützt die Privatsphäre). Kein Wort von Konkurrenz zu Apple Fotos.

Sprache: US-Englisch, durchgehend in der dritten Person über die Nutzer („people“), wie ein
Redaktionstext; keine unbelegten Mengenangaben („most people“ → „many iPhone libraries“).

## Felder

**Nomination Name** (≤ 60)
```
Albumist: every trip becomes a real album in Photos
```
(51)

**Type:** App Launch

**Publish Date:** Starttag (sobald fest; bis dahin realistisches Datum, später anpassen)

**Description** (≤ 1.000)
```
Many iPhone libraries hold thousands of photos and hardly any albums. Albumist sorts that out without uploading a single photo: it recognizes trips, even ones from a decade ago, and turns each one into a real album in the Photos app, where iCloud Photos syncs it to Mac and iPad. Countries, frequent places, screenshots, and documents can get albums too.

Trust comes first. Before anything changes, people see each album with its photos and can remove photos or rename trips. Changes can be undone, existing albums are added to rather than duplicated, and people’s photos are never edited or deleted.

“Your World” puts every country, trip, and place from a library on a map and replays trips as calm movies.

Albumist feels like part of iOS: Siri plays trip movies, Spotlight finds trips and countries, on-device Apple Intelligence understands searches like “barbecue at Grandma’s last summer,” and progress appears on the Lock Screen. No account, no tracking, no ads, no subscription.
```
(988 Zeichen; Siri und Spotlight seit 24.12.2026 mit Reisen und Filmen, A217; die Karte ist seit 30.11. in jeder Fassung, #51. 1.12., F-03/F-09: Der Satz zur Karte
sagt jetzt „replays trips as calm movies“, weil eine Reise an einem Ort eine Fotogeschichte wird und die
App „movie“ sagt; der Satz zum Rückgängigmachen sagt „Changes can be undone“, V-09.)

Warum so formuliert (Zweitprüfung 26.11.): „without uploading a single photo“ statt „without a
single photo leaving the device“, weil Koordinaten für Ortsnamen an Apple gehen können und
iCloud-Fotos Fotos ohnehin in iCloud hält; „Upload“ stimmt immer. „can follow“ las sich wie
„kommt in einem späteren Update“, darum „can get albums too“. „favorite places“ → „frequent
places“ (so heißt die Funktion). „the Photos app“ statt „Apple Photos“: So schreibt Apples
Redaktion selbst. Kein „someone … their“ mehr, das zwischen Einzahl und Mehrzahl sprang.

Belege im Code: Reisen und Ausflüge (`TripSettings`), echte Alben in Fotos, Vorschau vor jeder
Änderung, Rückgängig, Abgleich mit vorhandenen Alben (`AlbumMatcher`), Siri mit „Play my movie from Italy in
Albumist“ und „Sort new photos with Albumist“ (`TripIntents.swift`, `AppShortcuts.xcstrings`), Spotlight für Reisen,
Länder und Vorschläge (`TripEntity.swift`, `AppEntities.swift`, `IndexedEntity`), Suche in natürlicher Sprache über Apple Intelligence auf
dem Gerät (`SmartAssistant.searchKeywords`), Fortschritt auf dem Sperrbildschirm
(`BGContinuedProcessingTask`, `ContinuedAnalysis.swift`).

**Relevant Countries or Regions:** alle (vorausgefüllt lassen)
**Localizations:** German, English
**Platforms:** iOS (iPhone)
**In-App Events:** zum Start keins; für Januar siehe unten.

**Supplemental Materials** (≤ 5 Links), in dieser Reihenfolge:
1. Öffentlicher TestFlight-Link (Kauf ist dort kostenlos; die Redaktion kann alles ausprobieren).
   Ist TestFlight noch nicht öffentlich, das Video an erste Stelle.
2. Vorschauvideo, 30 Sekunden (siehe `SCREENSHOTS_VIDEO_PLAN.md`), als nicht gelisteter Link
3. Webseite mit Datenschutz und Hilfe
4. Pressemappe (`PRESS_KIT.md`, Stand nach Design und Karte)
5. frei lassen oder: Ordner mit Bildschirmfotos und dem Teilen-Bild „Deine Welt“

**Helpful Details** (≤ 500)
```
[PERSONAL SENTENCE] Every build for testers and the App Store must pass two automated checks: a stress test with a simulated 10,000-photo library, and Apple’s accessibility audit at the largest text size, in Dark Mode, and with Reduce Motion.
```
(Ohne den persönlichen Satz 222 Zeichen; Platz für gut 270 Zeichen Geschichte. 1.12., F-02/F-03: Der Satz
„Photos are never uploaded …“ ist gestrichen, er steht schon in der Beschreibung; der alte Satz über jeden
TestFlight-Build stimmte nicht, denn das schnelle Tor (`gate: fast`, nur intern) hat weder Härtetest noch Audit.)

Belege: Das große Tor (`.github/workflows/testflight.yml`, jeder Build für Tester und den App Store)
verlangt den Härtetest mit 10.000 Fotos für genau diesen Stand (`ui-stress.yml`) und alle UI-Gruppen
grün, darunter die Gruppe „contrast“ mit Apples Audit
(`AccessibilityUITests.test6_MainScreensAuditedOnce`: deutsch hell, englisch dunkel bei größter
Schrift, „Bewegung reduzieren“ an). Das schnelle Tor (nur intern) hat beides nicht, darum sagt der
Satz „for testers and the App Store“ (F-03, 1.12.2026).

## Der persönliche Satz: drei Vorschläge (Fuchs wählt)

Nur aus dem, was wir wissen; **Fuchs prüft, ob jede Zahl stimmt** (die 14.000 stammt aus dem
Gerätetest vom 15.11.: 14.356 Fotos). Nichts davon wird ohne die Wahl von Fuchs eingesetzt.

- **A – die Mediathek:** „I built Albumist for my own library: 14,000 photos, years of trips, and not a single album.“ (91)
  *DE: Ich habe Albumist für meine eigene Mediathek entwickelt: 14.000 Fotos, Jahre voller Reisen und kein einziges Album.*
- **B – die Herkunft:** „I’m an independent developer from [HOMETOWN]. Albumist started with my own 14,000 unsorted photos.“ (gut 100 Zeichen plus Ort)
  *DE: Ich komme aus [HEIMATORT] und entwickle unabhängig. Albumist begann mit meinen eigenen 14.000 unsortierten Fotos.*
  Der Ort steht hier bewusst nicht ausgeschrieben: Das Repository ist öffentlich. Fuchs setzt ihn
  erst beim Einreichen ein (mit Region, z. B. „[Ort] in the Bavarian Forest“, wirkt er auf
  englische Leser greifbarer).
- **C – der Grund:** „I didn’t want yet another app for looking at my photos. I wanted my trips as real albums in Photos, so I built Albumist.“ (120)
  *DE: Ich wollte keine weitere App, nur um Fotos anzusehen. Ich wollte meine Reisen als echte Alben in Fotos, also habe ich Albumist entwickelt.*

Empfehlung: **B + C zusammen** (je nach Ort etwa 240 Zeichen). Ergebnis etwa 470 Zeichen, unter
Apples Grenze von 500. Nach dem Einsetzen nachzählen: Der Test rechnet mit höchstens 260 Zeichen für
den persönlichen Satz.

Bei A oder B steht „14,000 photos“ neben dem Härtetest mit 10.000. Das ist kein Widerspruch
(der Härtetest ist eine künstliche Mediathek, die 14.000 sind echte Fotos), kann aber eine
Rückfrage auslösen. Dann im Härtetest-Satz „a simulated 10,000-photo library“ durch „a large
simulated photo library“ ersetzen (gleiche Länge).

## Weitere Nominierungen (Plan)

| Wann | Typ | Thema |
|---|---|---|
| Sofort, wenn TestFlight öffentlich und Startdatum grob fest | App Launch | dieser Text |
| Ab dem ersten Jahreswechsel nach dem Start (Events brauchen eine App, die schon live ist) | In-App Event „Ordnung fürs neue Jahr“ (Badge: Special Event) + Nominierung New Content | Das alte Jahr in Alben, Rückblick mit „Deine Welt“ |
| Vor den Sommerferien (Mai) | App Enhancements | erstes großes Update (z. B. Widget, Neue-Reise-Mitteilung) |

## Vor dem Absenden prüfen

- [ ] Jede Aussage stimmt im eingereichten Build (Karte, „Reise abspielen“, Sperrbildschirm,
      Spotlight, Suche in eigenen Worten, Voice Control nach dem Test aus
      `BARRIEREFREIHEIT_ANGABEN.md`).
- [ ] Öffentlicher TestFlight-Link funktioniert ohne Einladung: externe Gruppe mit bestandener
      Beta-App-Prüfung, Build jünger als 90 Tage und noch gültig bis zum Featuring-Datum
      (`LAUNCH_CHECKLIST.md`, F-04).
- [ ] Quellordner für Werbegrafik gefüllt, Rollen-E-Mails von App Store Connect kommen an
      (`PRESS_KIT.md` Abschnitt 10, F-14).
- [ ] Produktseite fertig (Bilder, Video), denn die Redaktion schaut sie an.
- [ ] Barrierefreiheits-Angaben als Entwurf gespeichert.
- [ ] Typ und Datum noch einmal ansehen; Typ ist danach fest.

Quellen: developer.apple.com/app-store/getting-featured, App Store Connect Hilfe „Nominate your app
for featuring“, „Meet with Apple“ Sitzung 249 (gelesen 21.11.2026, Grenzen und Vorlauf nachgeprüft
26.11.2026).
