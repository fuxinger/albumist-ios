# Plan: Bildschirmfotos, Vorschauvideo, Kopfbild

Stand 21.11.2026, Bildzeilen lektoriert am 26.11. (nach unabhängiger Zweitprüfung), Größen und Fotos 1.12. **Umsetzung
erst, wenn neues Design und Karte im Build sind.** Bis dahin ist das hier das Drehbuch. Bildtexte
DE und EN stehen unten.

## Was Apple vorgibt (gelesen 21.11.2026)

- Bis **10 Bildschirmfotos**; in der Suche sieht man die **ersten drei** (wenn kein Video da ist).
  Sie müssen die App zeigen, wie sie wirklich ist.
- Bis **3 Vorschauvideos**, je **höchstens 30 Sekunden**, nur Aufnahmen vom Gerät, laufen
  **stumm** von selbst und in Schleife. Ein starkes Standbild („poster frame“) wählen.
- **Neu mit iOS 27 (WWDC26, „Enhance your presence on the App Store“, laut Mitschrift; in App
  Store Connect bestätigen, bevor wir darauf bauen):** Produktseiten bekommen
  ein **Kopfbild oder Kopfvideo** („Product Page Header“), das nicht aus der App stammen muss, und
  in der Suche kann statt der Bildschirmfotos ein **eigenes Bild oder Video** stehen. Neue
  „Asset Library“ in App Store Connect; austauschbar ohne neue Prüfung, mit Vorschau-Werkzeug und
  A/B-Test. **Das ist unsere größte Chance**: Die Karte „Deine Welt“ als Kopfvideo.
- Verboten in Bildern und Video: Preise und Rabatte, Webadressen, ©, Auszeichnungen von Apple,
  Logos anderer Plattformen, nicht belegbare Aussagen. Alles 4+.
- **Größen (gelesen 30.11. und 1.12.2026 in Apples Hilfe zu App Store Connect, „Screenshot
  specifications“, „App preview specifications“ und „Upload creative assets“):**
  - Pflicht ist mindestens ein Bild für „iPhone with Dynamic Island (medium display)“:
    **1206 × 2622** oder 1179 × 2556 hoch (iPhone 18 Pro, 17 Pro, 17). Dazu liefern wir das große
    Display (18/17/16 Pro Max) in **1320 × 2868**. JPEG oder PNG, **ohne Alpha-Kanal**.
  - Ab April 2027 (Bau mit dem iOS-27.1-SDK) verlangt Apple zusätzlich Bilder für das iPhone Duo
    (1398 × 2034 außen, 2007 × 2853 innen); Merkposten F-16.
  - Vorschauvideo: **886 × 1920** hoch gilt für alle iPhone-Klassen, 15 bis 30 s, H.264 mit 10 bis
    12 Mbit/s, höchstens 30 Bilder/s, bis 500 MB. Ohne eigene Wahl ist das Standbild bei 5 s.
  - Kopfbild (Asset Library): 21:9, **3840 × 1646** PNG, sicherer Bereich 1646 × 661 ab (1097, 493).
    Suchbild: 3:2, mindestens 1920 × 1280, höchstens 3840 × 2560, sicherer Bereich 2168 × 1030 ab
    (836, 765). Universelles Bild 16:9, 5244 × 2950 PNG. Kopf- und Suchvideo 5 bis 30 s, 30 oder 60
    Bilder/s.

## Leitidee

**Die Fotos sind der Star, nicht die Knöpfe.** Wie bei Flighty und Halide: wenig Text, ein klarer
Satz pro Bild, das echte Bild der App groß. Hintergrund ruhig (Weiß hell, fast Schwarz dunkel), die
Fotos bringen die Farbe. Gleiche Schrift wie die App (SF Pro, fett), Satz oben, iPhone-Rahmen von
Apple (Design Resources), leicht angeschnitten.

Die ersten drei Bilder müssen allein den Kauf erklären: **(1) was passiert, (2) dass es sicher
ist, (3) der Wow-Moment.**

## Die sieben Bildschirmfotos

Sieben starke statt zehn mittelmäßige (Zweitprüfung: Zugriffsseite und Einstellungen sind keine
Bilder, die verkaufen). Die Karte ist seit 30.11. in jeder Fassung (#51); die Spalte „ohne Karte“
ist gestrichen.

| # | Satz DE | Satz EN | Bildschirm |
|---|---|---|---|
| 1 | Jede Reise wird ein Album. | Every trip becomes an album. | Vorschläge-Liste im neuen Foto-Look: 4–5 Reisen mit großen Titelfotos, Ort und Monat |
| 2 | Echte Alben in deiner Fotos-App. | Real albums in your Photos app. | Ergebnis nach dem Anlegen als Raster der neuen Alben mit Titelfoto und Namen, Knopf „Fotos-App öffnen“ |
| 3 | Deine Welt auf einer Karte. | Your world on a map. | Karte mit Stecknadeln, unten das Blatt einer Reise (dunkel) |
| 4 | Erst ansehen. Dann anlegen. | Preview first. Then create. | Vorschau mit Albenliste und „Jetzt anlegen“ |
| 5 | Anders überlegt? Rückgängig machen. | Changed your mind? Undo. | Liste der angelegten Alben mit „Rückgängig machen“ |
| 6 | Erlebe deine Reisen noch einmal. | Relive your trips. | Bild aus „Reise abspielen“: die Route mit ihren Stationen, unten die Fotos einer Station (dunkel) |
| 7 | Auf deinem iPhone analysiert. Nie hochgeladen. | Analyzed on your iPhone. Never uploaded. | Echter Bildschirm: Startseite „Vorschläge“ während der Analyse mit Mosaik, darunter klein „Kein Konto · Keine Werbung · Kein Tracking“ / “No account · No ads · No tracking”. Kein Bild nur aus Symbol und Text (Apple 2.3.3: Bildschirmfotos zeigen die App im Einsatz) |

Bild 1–3 sind, was die Suche zeigt: **was passiert, dass es echt ist, das Wow.**

Warum Bild 7 so heißt (Zweitprüfung 26.11.): „Alles bleibt auf deinem iPhone“ stimmt nicht ganz,
denn für Ortsnamen können Koordinaten an Apple gehen (beim ersten Start gewählt), und die Beschreibung auf
derselben Seite sagt das. „Analysiert“ und „nie hochgeladen“ stimmen immer. „Kein Abo“ ist eine
Preisangabe und gehört nicht ins Bild (Apple, Richtlinie 2.3.7); es steht in Werbetext und
Beschreibung.
Bilder 3 und 6 dunkel (Stecknadeln und Fotos leuchten), sonst hell. **Kein Preis, keine Webadresse,
keine Auszeichnungen im Bild** (Apple verbietet es). Weder die Fotos-App noch der Sperrbildschirm
werden gezeigt: Apple will die eigene App sehen, und so bleibt es einheitlich.

### Mediathek für die Aufnahmen

- **Entscheidung E30-14 (Fuchs, 1.12.2026):** gemeinfreie Reisefotos mit klarer Lizenz, Fuchs liefert
  nichts. Umgesetzt: **147 Fotos von Wikimedia Commons**, nur CC0 oder gemeinfrei, ohne
  erkennbare Menschen, Kennzeichen oder Wasserzeichen, in `design/store-photos/photos/` (Git LFS).
  Je Foto stehen Quelle, Urheber, Lizenz und Prüfsumme in `LICENSES.json`;
  `tools/store_photos.py check` prüft das vor jeder Aufnahme. Unsplash und Pexels nur mit Fuchs' Ja.
  Die Test-Mediathek (`-AlbumistUITestStoreLibrary`, nur im Simulator) gibt jedem Foto Datum und
  Ort seiner Reise (`DemoLibraryPlan.storePlan`).
- Reisen mit Wiedererkennung: Island, Toskana, Lissabon, New York, Japan, Dolomiten.
  Ländersumme realistisch (z. B. 18), nicht übertrieben.
- Uhrzeit 9:41, volle Balken, voller Akku (Statusleiste wie bei Apple), Deutsch und Englisch je
  eine eigene Aufnahme (Ortsnamen und Monate in der Sprache).

### Wie die Bilder entstehen

1. Der UI-Test `StoreShotsUITests` (nur von Hand: `.github/workflows/store-shots.yml`, per Start
   von Hand oder `design/store-shots/request.json`) lädt die freien Fotos in den Simulator, stellt
   9:41 ein (`xcrun simctl status_bar … override`), geht die sieben Bildschirme ab und legt PNGs in
   Simulatorgröße unter `design/store-shots/raw/` ab, je DE und EN. Motiv 3 und 6 dunkel.
2. `tools/store_frames.py` setzt Satz (`design/store-shots/sentences.json`), Apples iPhone-Rahmen
   und SF Pro (beide lädt `.github/workflows/store-frames.yml` bei jedem Lauf von Apple, sie liegen
   nicht im Repo) und rendert im Browser. Fuchs sieht alle 14 Bilder (DE und EN) als Kontaktbogen
   und gibt frei.

## Vorschauvideo (30 Sekunden, stumm verständlich)

Aufnahme am iPhone mit der Demo-Mediathek (Bildschirmaufnahme), geschnitten auf 30 s, ruhige
Übergänge (Apple: keine schnellen Schnitte). Kurze Einblendungen statt Ton.

| Zeit | Bild | Einblendung DE / EN |
|---|---|---|
| 0–4 s | **Standbild = Vorschläge mit Titelfotos**, Reisen erscheinen eine nach der anderen | Jede Reise wird ein Album. / Every trip becomes an album. |
| 4–10 s | Einen Vorschlag öffnen, Fotos wischen, ein Foto herausnehmen | Du entscheidest. / You decide. |
| 10–15 s | Vorschau, „Jetzt anlegen“, Fotos fliegen in Alben | Echte Alben. / Real albums. |
| 15–19 s | Raster der neuen Alben, Knopf „Fotos-App öffnen“ (Albumists eigener Bildschirm; Vorschauvideos sollen nur die App zeigen) | In deiner Fotos-App. / In your Photos app. |
| 19–27 s | Karte „Deine Welt“ mit Stecknadeln, dann „Reise abspielen“: Route über Island, Fotos der Reise | Erlebe deine Reisen noch einmal. / Relive your trips. |
| 27–30 s | Zurück zu den Vorschlägen (Schleife wirkt nahtlos) | Albumist |

Die ersten Sekunden zeigen die eigentliche Veränderung, nicht die Karte: In der Suche spielt
Apple nur den Anfang stumm ab.

Zweites Video (optional, später): 15 s nur „Reise abspielen“, für Werbung und Kopfvideo.

## Kopfbild/Kopfvideo und Suchbild (iOS 27)

- **Kopfvideo:** Karte „Deine Welt“ in Dunkel mit Stecknadeln, dann das Blatt einer Reise und
  „Reise abspielen“, das die Route zeichnet; am Ende Schriftzug „Albumist“. 10–15 s, nahtlose Schleife. Darf aus der App gerendert sein
  (Apple verlangt hier keine Bildschirmaufnahme).
- **Suchbild:** dasselbe Motiv als Standbild mit dem Satz „Jede Reise wird ein Album.“ Apple rät,
  Kopf, Icon und Suchbild als eine Gestalt zu bauen.
- Varianten für einen A/B-Test (Produktseiten-Optimierung) nach dem Start: Karte gegen
  Fotos-Mosaik.

## Eigene Produktseiten (nach dem Start)

| Seite | Für wen | Erstes Bild |
|---|---|---|
| Reisealben | Suchanzeigen „Reisealben“, „Urlaubsfotos sortieren“ | Bild 1 |
| Deine Welt | Videos auf Instagram/TikTok mit der Karte und „Reise abspielen“ | Bild 3 |
| Aufräumen | „Fotos ordnen“, Neujahr | Vorher/Nachher Übersicht |

## Reihenfolge der Arbeit (nach Design und Karte)

1. Demo-Mediathek zusammenstellen: erledigt mit freien Fotos (E30-14).
2. UI-Test „StoreShots“ bauen, Bilder erzeugen, Kontaktbogen an Fuchs.
3. Rahmen und Sätze setzen, Fuchs gibt frei.
4. Video am iPhone aufnehmen (Fuchs, nach einer Schritt-Liste) und schneiden; Kopfvideo aus der
   App rendern.
5. Alles hochladen erst mit der Einreichung.

Realistisch: 2–3 Arbeitstage nach dem Build mit Design und Karte, plus Fuchs' Freigaben und eine
Aufnahme am iPhone.
