# Notiz für App Review / Notes for App Review

Stand 29.11.2026 (Ablauf und Knopfnamen mit der App in `main` abgeglichen; Englisch lektoriert
und unabhängig zweitgeprüft am 26.11.; gekürzt am 1.12., R-06). In App Store Connect unter „App
Review Information → Notes“ **nur den englischen Block** einfügen. Grenze 4.000; ob Apple Zeichen
oder Bytes zählt, ist nicht belegt, darum hält ein Linux-Test den Block bei höchstens 4.000 Bytes
(typografische Anführungszeichen zählen drei; `LaunchTextsTests.reviewNotesFitTheField`). Vor dem Einfügen
den Zähler in App Store Connect ansehen. Das Video kommt als Anhang, nicht als Link. Das Feld ist reiner
Text: Darum steht der Block ohne Fettdruck, ohne Code-Schrift und ohne Zeilenumbrüche mitten im
Satz; mit der Kopieren-Taste des Blocks kopieren. Der deutsche Teil ist die Übersetzung zum
Mitlesen. Kein Konto, kein Login, kein Server, darum bleiben „Sign-in required“ und die
Demo-Zugangsdaten leer. Knopfnamen stehen in „…“, Satzzeichen außerhalb, damit niemand denkt, der
Punkt gehöre zum Knopf.

Plugin-Prüfung 15.11.2026, K6: Prüfgeräte haben oft nur wenige Fotos ohne Ort, dann gibt es nichts
vorzuschlagen. Seit 16.11. erklärt die Startseite „Vorschläge“ das und bietet Beispielfotos an.
Stand Design-Welle 1 (20.11.): Einführung ohne Bereiche und ohne Jahreswahl, Startseite mit Fotokarten,
„Anlegen“ auf einer Karte legt ein neues Album sofort an (mit „Rückgängig“), der Knopf der Vorschau heißt
„Jetzt anlegen“. Inzwischen steht „Verlauf und Rückgängig“ unter „Alben“, nicht mehr in den
Einstellungen; die Einstellungen öffnet das Zahnrad oben rechts auf der Startseite.

## Vor dem Einreichen (sonst droht Ablehnung)

- [x] **Karten-Prototyp entfernt** (#51, 30.11.). Die Prototyp-Seite erschien in der Sandbox, also
      auch bei Apples Prüfung. Jetzt öffnet „Deine Welt“ in jeder Fassung die Karte; vor dem
      Einreichen einmal antippen (`LAUNCH_CHECKLIST.md`, „Karte ohne Testseite“).
- [ ] In-App-Kauf `app.albumist.ios.unlock` angelegt, mit Prüf-Screenshot, **an Version 1.0
      angehängt** (`LAUNCH_CHECKLIST.md`).
- [ ] Bildschirmaufnahme nach dem Drehbuch unten gemacht und als Anhang hochgeladen (siehe Drehbuch).
- [ ] Texte unten mit dem eingereichten Build abgleichen (Knopfnamen, Karte, Einstellungen).
      „Full Version“ (großes V) ist der Abschnittsname ab dem Design-Paket; im Build davor
      heißt er „Full version“.
- [ ] Kontaktdaten für Rückfragen (Name, Telefon, E-Mail) im Feld „Contact Information“.

## English (paste this block)

```text
Albumist finds the trips, places, and other themes in the user’s own photo library and, after showing a preview, creates real albums for them in the Photos app. There is no account and no developer server.

In about one minute:
1. Launch the app, tap “Let’s Go”, then tap “Continue”. When iOS asks for photo access, choose “Allow Full Access” (albums can only be created with full access). The analysis starts right away.
2. If the analysis finds nothing to suggest (for example, too few photos or none with location data), the start page (“Trips”) says so (for example “Not Enough Photos Yet” or “Photos Without a Place”) and offers “Try It with Sample Photos”. First, the app explains that the sample photos are added to the Photos library (it can only create albums from photos that are there). The app generates them itself: 78 pictures of everyday life at home and of four trips (Rome, the Dolomites, Lisbon, and Copenhagen), each with a date and a location.
3. After a few seconds, the start page shows the trips, newest first. Under “Your First Albums”, tap “View Albums”, review the preview (nothing changes until you confirm), and tap “Create Now”. The albums appear in Photos under Collections › Albums. “Create” on a card in a list (“See All”) creates that one new album right away, with “Undo”; changes to the user’s own albums always show the preview first.
4. “Undo” on the result card takes back what was created and added; Albums › “History and Undo” lists every change.
5. Settings (the gear on the start page) › “Remove Sample Photos” deletes only the app’s own sample photos (found by their stored identifiers, including edited ones and ones added to other albums) and the albums made only from them. iOS asks for confirmation; the photos then stay in Recently Deleted for 30 days. This needs full photo access and isn’t possible while albums are being created.

Purchase: The first 3 trips played as movies and the first 10 albums are free; sample trip movies never count. A one-time, non-consumable in-app purchase (“Unlock Albumist”) removes both limits; it is submitted with this version. “Restore Purchase” and “Redeem Code” are in Settings › “Full Version”.

Privacy: Photos are never uploaded, and all analysis happens on the device. If “Look up places online” is on (on from the start; the app says so before the first analysis), photo coordinates and the language for place names are sent to Apple’s map service for place names and trip movies; nothing is sent to the developer. Original photos are never modified. After the user confirms, the app creates albums and adds photos to matching existing albums; “Undo” removes the albums it created and takes added photos back out. The only photos it ever deletes are its own sample photos (step 5).

Background work and notifications: A long first analysis runs as a continued processing task (BGContinuedProcessingTask), so it can continue after the user leaves the app; iOS shows its progress on the Lock Screen and can stop it at any time. Local notifications come only if allowed: “Analysis complete” and, only if turned on (“Remind me of my trips”), one on a trip’s anniversary.

Map (“Your World”): Map images come from Apple, only for the areas the globe, map, and trip movies show. Before a trip movie, the app asks Apple’s map service for the roads between the trip’s places and for Look Around at one or two of them: it sends photo coordinates, never photos or names. With “Look up places online” off, there is no map and no movie, only the Passport with its built-in world map. With the sample photos, play the February 2025 trip (three stops in the Dolomites).

Siri and Shortcuts: “Sort new photos with Albumist” or “Play my latest movie in Albumist”; Spotlight lists trips and countries.

Video: A screen recording (about 70 seconds) with a real photo library is attached.
```

## Deutsch (zum Mitlesen, nicht einfügen)

Albumist findet Reisen, Orte und andere Themen in der eigenen Fotomediathek und legt dafür nach
einer Vorschau echte Alben in der Fotos-App an. Es gibt kein Konto und keinen Server des
Entwicklers.

**Alles in etwa einer Minute sehen**
1. App starten, auf „Los geht’s“ tippen, dann auf „Weiter“. Wenn iOS nach dem Fotozugriff fragt,
   „Vollen Zugriff erlauben“ wählen (Alben lassen sich nur mit vollem Zugriff anlegen). Die Analyse
   beginnt gleich.
2. Findet die Analyse nichts vorzuschlagen (etwa weil das Gerät nur wenige Fotos hat oder keine mit
   Ortsangabe), sagt die Startseite „Reisen“ das (etwa „Noch zu wenige Fotos“ oder „Fotos ohne Ort“)
   und bietet **„Mit Beispielfotos ausprobieren“** an. Vorher erklärt die App, dass die
   Beispielfotos wirklich in der Fotomediathek angelegt werden (nur dort kann sie Alben daraus
   anlegen). Die Bilder erzeugt
   die App selbst: 78 Bilder aus dem Alltag zu Hause und von vier Reisen (Rom, Dolomiten,
   Lissabon, Kopenhagen), jedes mit Datum und Ort.
3. Nach wenigen Sekunden zeigt die Startseite die Reisen, die neueste groß. Unter „Alben in Fotos“ bei
   „Deine ersten Alben“ auf „Alben ansehen“ tippen, die Vorschau ansehen (vor dem Bestätigen ändert sich nichts)
   und auf „Jetzt anlegen“ tippen. Die Alben stehen in Fotos unter Sammlungen › Alben. „Anlegen“
   auf einer einzelnen Karte einer Liste („Alle anzeigen“, „Weitere Alben“) legt dieses eine neue Album sofort an, mit „Rückgängig“; Änderungen an
   eigenen Alben des Nutzers zeigen immer zuerst die Vorschau.
4. „Rückgängig machen“ auf der Ergebniskarte nimmt zurück, was angelegt und ergänzt wurde; Alben ›
   „Verlauf und Rückgängig“ zeigt jede Änderung.
5. Einstellungen (Zahnrad auf der Startseite) › „Beispielfotos wieder entfernen“ löscht nur die
   eigenen Beispielfotos der App (erkannt an den gespeicherten Kennungen, auch bearbeitete und in
   andere Alben gelegte) und die Alben, die nur aus ihnen bestehen. iOS fragt vor dem Löschen nach,
   danach liegen sie 30 Tage unter „Zuletzt gelöscht“. Das braucht vollen Fotozugriff und geht
   nicht, während Alben angelegt werden.

**Kauf:** Die ersten 3 Reisen als Film und die ersten 10 Alben sind kostenlos, Filme von Beispielreisen zählen
nie. Ein einmaliger Kauf („Albumist freischalten“, Nicht-Verbrauchsartikel) hebt beide Grenzen auf;
er wird mit dieser Version eingereicht. „Kauf
wiederherstellen“ und „Code einlösen“ unter Einstellungen › Vollversion.

**Datenschutz:** Fotos werden nie hochgeladen, die Analyse läuft auf dem Gerät. Ist „Orte online
genauer bestimmen“ an (von Anfang an; die App sagt es vor der ersten Analyse), gehen Koordinaten und die Sprache der Ortsnamen an Apples
Kartendienst, für Ortsnamen und Reise-Filme; an mich geht nichts. Originalfotos werden nie
verändert. Nach der Bestätigung legt die App Alben an und ergänzt vorhandene passende Alben;
„Rückgängig machen“ entfernt die angelegten Alben und nimmt hinzugefügte Fotos wieder aus den Alben heraus. Fotos löscht
sie nur, wenn es ihre eigenen Beispielfotos sind (Schritt 5).

**Hintergrund und Mitteilungen:** Eine lange erste Analyse läuft als fortgesetzte Aufgabe
(BGContinuedProcessingTask) und kann deshalb nach dem Verlassen der App weiterlaufen; iOS zeigt
dabei den Fortschritt auf dem Sperrbildschirm und kann die Aufgabe jederzeit beenden. Die
Mitteilung „Analyse fertig“ kommt nur, wenn Mitteilungen erlaubt sind. Wer „An deine Reisen erinnern“ einschaltet
(einmal auf der Startseite gefragt, Schalter in den Einstellungen unter „Mitteilungen“, bis dahin aus), bekommt am Jahrestag einer
Reise eine stille Mitteilung, höchstens eine pro Woche; sie nennt nie einen Ort oder eine Reise.

**Karte („Deine Welt“):** Kartenbilder kommen von Apple, nur für die Gegenden, die Weltkugel, Karte und Film zeigen (den nächsten Ort
lädt der Film schon, während ein Foto den Bildschirm füllt, und die Weltkugel die Gegend, die sie aus der Nähe zeigt). Vor einem
Reise-Film fragt die App Apples Kartendienst nach den Straßen zwischen den Orten der Reise und bei einem oder zwei davon nach
Umsehen (Look Around): Sie schickt Koordinaten von Fotos dieser Orte und der Strecke dazwischen, nie Fotos oder Namen. Ist „Orte online genauer
bestimmen“ aus, gibt es keine Karte und keinen Film, nur den Reisepass mit seiner eingebauten Weltkarte. Mit den Beispielfotos auf den
Abspielen-Knopf der Reise vom Februar 2025 (drei Stationen in den Dolomiten) tippen.

**Siri und Kurzbefehle:** „Neue Fotos sortieren mit Albumist“ oder „Spiel meinen letzten Film in Albumist“;
Spotlight findet Reisen und Länder.

**Video:** Eine Bildschirmaufnahme von etwa 70 Sekunden mit echter Mediathek ist angehängt.

Was die Zweitprüfung (26.11.) hier korrigiert hat: Die Notiz sagte, die App lege „nur eigene
Alben“ an; tatsächlich ergänzt sie auch vorhandene passende Alben, und „Rückgängig machen“ nimmt
die hinzugefügten Fotos wieder heraus (wie Produktseite und Presse sagen). „Allow access to all
photos“ → der echte Knopf von iOS „Allow Full Access“. „Review devices usually have …“ unterstellte
den Prüfern, was auf ihren Geräten ist. „the change receipt“ gibt es in der App nicht; gemeint
ist „History and Undo“. Schritt 5 entwirrt.

Nach dem Abgleich mit der Wortlaut-Prüfung im Code (26.11.): Kartenbilder kommen jetzt von
„Apple’s map service“ / „Apples Kartendienst“, ohne den Namen von Apples Karten-Framework
(`PromiseWordingTests` lässt in diesen Texten keinen Namen einer Apple-Schnittstelle zu, R-05: die Technik dahinter wechselt, A79).
„Full version“ → „Full Version“ wie in der App ab dem Design-Paket.

Abgleich mit der App in `main` (29.11.): Der Ablauf folgt der Design-Welle (ohne Bereiche und
Probelauf, Startseite „Vorschläge“ mit Fotokarten, „Jetzt anlegen“ / “Create Now”, „Anlegen“ mit
„Rückgängig“ / “Create” with “Undo”). „History and Undo“ steht unter „Alben“, nicht mehr in den
Einstellungen (Schritt 4); die Einstellungen öffnet das Zahnrad oben rechts auf der Startseite
(Schritt 5). Alle Knopfnamen gegen `Localizable.xcstrings` in `main` geprüft. Schritt 5 und der
Datenschutz-Absatz sind kürzer (der Absatz verweist auf Schritt 5), damit mit Karte und Video-Link
Luft bis zur Grenze von 4.000 Zeichen bleibt.

Karte für alle (30.11., #51): „Deine Welt“ öffnet in jeder Fassung die Karte, die Prototyp-Seite
ist weg. Darum keine Marke „[MAP]“ und keine Zählung ohne Karte mehr; das Video zeigt die Karte am
Ende (70 s).

Weltkugel, Wege und Look Around (23.12., A191): Die Notiz sagte, weder Fotos noch Albumnamen oder Reisen gingen hinaus. Seit
der Film nach den Wegen und nach Look Around fragt, bekommt Apple die Koordinaten der Orte einer Reise; das steht jetzt so
da. Dazu heißt die Startseite „Trips“, „Your World“ öffnet die Weltkugel, und der Schalter heißt „Look up places online“.

## Drehbuch für die Bildschirmaufnahme (ca. 70 Sekunden, echte Mediathek)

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
| 40–50 s | „Deine ersten Alben“, Vorschau, „Jetzt anlegen“ | Vorschau vor dem Anlegen, Fotos fliegen in Alben |
| 50–55 s | „Fotos-App öffnen“, Sammlungen › Alben | Die neuen Alben in Fotos |
| 55–60 s | Zurück, „Rückgängig machen“ | Die neuen Alben verschwinden wieder |
| 60–70 s | Startseite, unter „Deine Welt“ auf „Weltkugel“ tippen, eine Stecknadel antippen, „Reise abspielen“ | Die Karte mit den eigenen Reisen; der Film startet erst auf Tippen |

Für das Video bei der Prüfnotiz gibt es keine Längengrenze.

Danach: Video in App Store Connect unter App Review Information › Attachment hochladen (R-06,
1.12.2026: ein Anhang statt eines Links spart Zeichen in der Notiz und braucht keinen fremden
Dienst). Geht das nicht, das Video als nicht gelisteten Link eintragen und den letzten Satz des
englischen Blocks entsprechend ändern; die Länge prüft dann wieder der Test (siehe oben).
