# Notiz für App Review / Notes for App Review

Stand 29.11.2026 (Ablauf und Knopfnamen mit der App in `main` abgeglichen; Englisch lektoriert
und unabhängig zweitgeprüft am 26.11.). In App Store Connect unter „App Review Information →
Notes“ **nur den englischen Block** einfügen: mit Karte 3.803 Zeichen, ohne 3.452, Grenze 4.000
(der Video-Link ersetzt noch `[LINK-VIDEO]`; vor dem Einfügen nachzählen). Das Feld ist reiner
Text: Darum steht der Block ohne Fettdruck, ohne Code-Schrift und ohne Zeilenumbrüche mitten im
Satz; mit der Kopieren-Taste des Blocks kopieren. Der deutsche Teil ist die Übersetzung zum
Mitlesen. Kein Konto, kein Login, kein Server, darum bleiben „Sign-in required“ und die
Demo-Zugangsdaten leer. Knopfnamen stehen in „…“, Satzzeichen außerhalb, damit niemand denkt, der
Punkt gehöre zum Knopf.

Plugin-Prüfung 15.11.2026, K6: Prüfgeräte haben oft nur wenige Fotos ohne Ort, dann gibt es nichts
vorzuschlagen. Seit 16.11. erklärt die Startseite „Vorschläge“ das und bietet Beispielfotos an.
Stand Design-Welle 1 (20.11.): Einführung ohne Bereiche und ohne Jahreswahl, Startseite mit Fotokarten,
„Anlegen“ auf einer Karte legt ein neues Album sofort an (mit „Widerrufen“), der Knopf der Vorschau heißt
„Jetzt anlegen“. Inzwischen steht „Verlauf und Rückgängig“ unter „Alben“, nicht mehr in den
Einstellungen; die Einstellungen öffnet das Zahnrad oben rechts auf der Startseite.

## Vor dem Einreichen (sonst droht Ablehnung)

- [ ] **Karten-Prototyp entfernen.** Die Prototyp-Seite der Karte erscheint, wenn
      `AppTransaction.environment == .sandbox` ist (TestFlight). Apples Prüfung läuft ebenfalls in
      der Sandbox, der Prüfer würde also eine unfertige Seite sehen (Ablehnung nach 2.1/2.2).
      `MapPrototypeGate`/`MapPrototypeView` in `App/Albumist/Map/Prototype` müssen vor der ersten
      Einreichung raus (steht auch im Kartenstrang).
- [ ] In-App-Kauf `app.albumist.ios.unlock` angelegt, mit Prüf-Screenshot, **an Version 1.0
      angehängt** (`LAUNCH_CHECKLIST.md`).
- [ ] Bildschirmaufnahme nach dem Drehbuch unten gemacht, `[LINK-VIDEO]` im Block ersetzt.
- [ ] Absatz „[MAP] Map“: nur mit Karte im Build (A43); dann „[MAP] “ löschen. Ohne Karte den
      ganzen Absatz streichen. Der Schalter ist „Refine places online“ (wie für Ortsnamen, 29.11.).
- [ ] Texte unten mit dem eingereichten Build abgleichen (Knopfnamen, Karte, Einstellungen).
      „Full Version“ (großes V) ist der Abschnittsname ab dem Design-Paket; im Build davor
      heißt er „Full version“.
- [ ] Kontaktdaten für Rückfragen (Name, Telefon, E-Mail) im Feld „Contact Information“.

## English (paste this block)

```text
Albumist finds the trips, places, and other themes in the user’s own photo library and, after showing a preview, creates real albums for them in the Photos app. Everything can be undone. All analysis happens on the device; there is no account and no developer server.

See everything in about one minute:
1. Launch the app, tap “Let’s Go”, then “Continue”. When iOS asks for photo access, choose “Allow Full Access” (albums can only be created with full access). The analysis starts right away.
2. If the device has only a few photos, or none with location data, there is nothing to suggest yet. The start page (“Suggestions”) then says so (“Not Enough Photos Yet” or “No Photos Yet”) and offers “Try It with Sample Photos”. Before adding anything, the app explains that the sample photos are actually added to the Photos library (it can only create albums from photos that are there). The app generates them itself: 78 pictures of everyday life at home and of four trips (Rome, the Dolomites, Lisbon, and Copenhagen), each with a date and a location.
3. After a few seconds of analysis, the start page shows suggestions as photo cards. Tap the starter set “Create N Albums for Free”, look at the preview (nothing changes until you confirm), and tap “Create Now”. The albums appear in Photos under Collections › Albums. “Create” on a single card creates that one new album right away and then shows “Undo”; anything that changes one of the user’s own albums always shows the preview first.
4. “Undo” on the result card reverts everything. Albums › “History and Undo” lists exactly what was done.
5. Settings (the gear on the start page) › “Remove Sample Photos” deletes all of the app’s sample photos, including edited ones and ones added to other albums, plus the albums made only from them. The app finds these photos by their stored identifiers; iOS asks for confirmation, and the photos then stay in Recently Deleted for 30 days. No other photos or albums are touched. Removing needs full photo access and isn’t possible while albums are being created; the app says so if needed.

Purchase: The first 10 albums are free. A one-time, non-consumable in-app purchase (“Unlock Albumist”) removes the limit; it is submitted together with this version. “Restore Purchase” and “Redeem Code” are in Settings › “Full Version”.

Privacy: Photos are never uploaded, and all analysis happens on the device. If “Refine places online” is on (the default), coordinates and the language for place names are sent to Apple’s geocoder (CLGeocoder) to name places; nothing is sent to the developer. Original photos are never modified. After the user confirms, the app creates albums and adds photos to matching existing albums; “Undo” removes the albums it created and the photos it added. The only photos it ever deletes are its own sample photos (step 5).

Background work and notifications: A long first analysis runs as a continued processing task (BGContinuedProcessingTask), so it can keep going after the user leaves the app; the system shows its progress on the Lock Screen and can stop it at any time. A local “Analysis complete” notification is sent only if the user has allowed notifications for the app. Nothing runs on a server.

[MAP] Map (“Your World”): The map and trip replay use the photos’ own locations. The map loads its map images from Apple, only for the area it’s showing. As the map shows the user’s trips, that area is usually around the trip destinations, so Apple learns roughly the region, as with the geocoder; no photos, album or place names, or pins are sent. It follows the same setting as place names: with Settings › “Refine places online” off, “Your World” opens the Travel Atlas with its offline map of countries.

Siri and Shortcuts: “Sort new photos with Albumist” starts an analysis of new photos; Spotlight lists countries and pending suggestions.

Video: A 60-second screen recording of the flow with a real photo library: [LINK-VIDEO]
```

## Deutsch (zum Mitlesen, nicht einfügen)

Albumist findet Reisen, Orte und andere Themen in der eigenen Fotomediathek und legt dafür nach
einer Vorschau echte Alben in der Fotos-App an. Alles lässt sich rückgängig machen. Die Analyse
läuft auf dem Gerät; es gibt kein Konto und keinen Server des Entwicklers.

**Alles in etwa einer Minute sehen**
1. App starten, auf „Los geht’s“ und dann auf „Weiter“ tippen. Wenn iOS nach dem Fotozugriff fragt,
   „Vollen Zugriff erlauben“ wählen (Alben lassen sich nur mit vollem Zugriff anlegen). Die Analyse
   beginnt gleich.
2. Hat das Gerät nur wenige Fotos oder keine mit Ortsangabe, gibt es noch nichts vorzuschlagen.
   Die Startseite „Vorschläge“ sagt das („Noch zu wenige Fotos“ / „Noch keine Fotos“) und bietet **„Mit
   Beispielfotos ausprobieren“** an. Vorher erklärt die App, dass die Beispielfotos wirklich in
   der Fotomediathek angelegt werden (nur dort kann sie Alben daraus anlegen). Die Bilder erzeugt
   die App selbst: 78 Bilder aus dem Alltag zu Hause und von vier Reisen (Rom, Dolomiten,
   Lissabon, Kopenhagen), jedes mit Datum und Ort.
3. Nach wenigen Sekunden Analyse zeigt die Startseite Vorschläge als Fotokarten. Auf das
   Startpaket „… Alben kostenlos anlegen“ tippen, die Vorschau ansehen (vor dem Bestätigen ändert
   sich nichts) und auf „Jetzt anlegen“ tippen. Die Alben stehen in Fotos unter Sammlungen › Alben.
   „Anlegen“ auf einer einzelnen Karte legt dieses eine neue Album sofort an und zeigt danach
   „Widerrufen“; was ein eigenes Album des Nutzers ändert, zeigt immer zuerst die Vorschau.
4. „Rückgängig machen“ auf der Ergebniskarte nimmt alles zurück; Alben › „Verlauf und
   Rückgängig“ zeigt genau, was passiert ist.
5. Einstellungen (Zahnrad auf der Startseite) › „Beispielfotos wieder entfernen“ löscht alle
   Beispielfotos der App, auch bearbeitete und in andere Alben gelegte, sowie die Alben, die nur
   aus ihnen bestehen. Die App erkennt die Fotos an den gespeicherten Kennungen; iOS fragt vor dem
   Löschen nach, danach liegen sie 30 Tage unter „Zuletzt gelöscht“. Andere Fotos und Alben
   bleiben unberührt. Das Entfernen braucht vollen Fotozugriff und geht nicht, während Alben
   angelegt werden; die App sagt das dann.

**Kauf:** Die ersten 10 Alben sind kostenlos. Ein einmaliger Kauf („Albumist freischalten“,
Nicht-Verbrauchsartikel) hebt die Grenze auf; er wird mit dieser Version eingereicht. „Kauf
wiederherstellen“ und „Code einlösen“ unter Einstellungen › Vollversion.

**Datenschutz:** Fotos werden nie hochgeladen, die Analyse läuft auf dem Gerät. Ist „Orte online
genauer bestimmen“ an (ab Werk), gehen Koordinaten und die Sprache der Ortsnamen an Apples
Kartendienst (CLGeocoder), um Orte zu benennen; an mich geht nichts. Originalfotos werden nie
verändert. Nach der Bestätigung legt die App Alben an und ergänzt vorhandene passende Alben;
„Rückgängig machen“ entfernt die angelegten Alben und die hinzugefügten Fotos wieder. Fotos löscht
sie nur, wenn es ihre eigenen Beispielfotos sind (Schritt 5).

**Hintergrund und Mitteilungen:** Eine lange erste Analyse läuft als fortgesetzte Aufgabe
(BGContinuedProcessingTask) und kann deshalb nach dem Verlassen der App weiterlaufen; iOS zeigt
dabei den Fortschritt auf dem Sperrbildschirm und kann die Aufgabe jederzeit beenden. Die
Mitteilung „Analyse fertig“ kommt nur, wenn Mitteilungen für die App erlaubt sind.

**[KARTE] Karte („Deine Welt“):** Karte und „Reise abspielen“ nutzen die Aufnahmeorte der Fotos.
Die Karte lädt ihre Kartenbilder von Apple, jeweils für den Ausschnitt, den sie gerade zeigt. Weil
sie die Reisen zeigt, liegt dieser Ausschnitt meist um die Reiseziele, Apple erfährt also ungefähr die
Gegend wie beim Geocoder; Fotos, Album- und Ortsnamen und die Stecknadeln gehen nicht dorthin. Sie folgt demselben Schalter wie die Ortsnamen: Ist
Einstellungen › „Orte online genauer bestimmen“ aus, öffnet „Deine Welt“ den Reise-Atlas mit der
Offline-Karte der Länder.

**Siri und Kurzbefehle:** „Neue Fotos sortieren mit Albumist“ startet die Analyse neuer Fotos;
Spotlight findet Länder und offene Vorschläge.

**Video:** 60 Sekunden Ablauf mit echter Mediathek: [LINK-VIDEO]

Was die Zweitprüfung (26.11.) hier korrigiert hat: Die Notiz sagte, die App lege „nur eigene
Alben“ an; tatsächlich ergänzt sie auch vorhandene passende Alben, und „Rückgängig machen“ nimmt
die hinzugefügten Fotos wieder heraus (wie Produktseite und Presse sagen). „Allow access to all
photos“ → der echte Knopf von iOS „Allow Full Access“. „Review devices usually have …“ unterstellte
den Prüfern, was auf ihren Geräten ist. „the change receipt“ gibt es in der App nicht; gemeint
ist „History and Undo“. Schritt 5 entwirrt.

Nach dem Abgleich mit der Wortlaut-Prüfung im Code (26.11.): Kartenbilder kommen jetzt von
„Apple’s map service“ / „Apples Kartendienst“, ohne den Namen von Apples Karten-Framework
(`PromiseWordingTests` lässt ihn hier nicht zu, weil die Ortsnamen über `CLGeocoder` kommen).
„Full version“ → „Full Version“ wie in der App ab dem Design-Paket.

Abgleich mit der App in `main` (29.11.): Der Ablauf folgt der Design-Welle (ohne Bereiche und
Probelauf, Startseite „Vorschläge“ mit Fotokarten, „Jetzt anlegen“ / “Create Now”, „Anlegen“ mit
„Widerrufen“ / “Create” with “Undo”). „History and Undo“ steht unter „Alben“, nicht mehr in den
Einstellungen (Schritt 4); die Einstellungen öffnet das Zahnrad oben rechts auf der Startseite
(Schritt 5). Alle Knopfnamen gegen `Localizable.xcstrings` in `main` geprüft. Schritt 5 und der
Datenschutz-Absatz sind kürzer (der Absatz verweist auf Schritt 5), damit mit Karte und Video-Link
Luft bis zur Grenze von 4.000 Zeichen bleibt.

## Drehbuch für die Bildschirmaufnahme (ca. 60 Sekunden, echte Mediathek)

Aufnahme mit der iOS-Bildschirmaufnahme (Kontrollzentrum), Hochformat, ohne Ton oder mit kurzem
Sprechertext. Ein iPhone mit echter Mediathek (einige Hundert Fotos mit Reisen). Vorher: Albumist
löschen und neu installieren, Nicht-Stören an, keine privaten Fotos im Bild, die man nicht zeigen will
(am besten eine Mediathek mit Reise- und Landschaftsfotos).

| Zeit | Bild | Was zu sehen sein muss |
|---|---|---|
| 0–8 s | Start mit App-Symbol und Versprechen, „Los geht’s“ | Das Versprechen: Fotos werden nicht hochgeladen |
| 8–15 s | „Weiter“, Zugriff „Vollen Zugriff erlauben“, die Analyse beginnt | Der iOS-Dialog für vollen Zugriff |
| 15–30 s | Startseite während der Analyse | Fortschritt, die eigenen Fotos im Mosaik, die ersten Reisen |
| 30–40 s | Eine Reise-Karte öffnen, Fotos nach Tagen, Fotos wischen | Echte Reisen mit Ort und Datum |
| 40–50 s | Startpaket, Vorschau, „Jetzt anlegen“ | Vorschau vor dem Anlegen, Fotos fliegen in Alben |
| 50–55 s | „Fotos-App öffnen“, Sammlungen › Alben | Die neuen Alben in Fotos |
| 55–60 s | Zurück, „Rückgängig machen“ | Alles lässt sich rückgängig machen |

Mit Karte: nach 50 s zusätzlich 10 s „Deine Welt“ (Stecknadeln antippen, eine Reise abspielen); das
Video darf dann 70 s lang sein, die Prüfnotiz hat keine Grenze.

Danach: Video in App Store Connect bei der Prüfnotiz anhängen (oder als nicht gelisteten Link
eintragen) und `[LINK-VIDEO]` im englischen Block ersetzen.
