# TestFlight: „Was testen“

Jeder TestFlight-Build bekommt den Text zwischen den beiden Markierungen unten als „Was testen“
für die Tester (App Store Connect, deutsche Beta-Beschreibung des Builds). Das erledigt
`.github/workflows/testflight.yml` nach dem Hochladen, sobald Apple den Build kennt; die
Buildnummer und der Commit werden automatisch angehängt.

- Kurz halten, in Du-Form, Deutsch. Höchstens etwa 3900 Zeichen (Apple erlaubt 4000).
- Markdown wird zu einfachem Text: Überschriften werden zu Zeilen, `-` zu `•`.
- Text vor dem nächsten Build anpassen, der etwas Neues zum Testen hat. Der alte Text wandert
  darunter nach „Frühere Builds“.
- Ein Push startet keinen Build. TestFlight-Läufe startet man von Hand auf `main`, dazu kommen
  morgens der tägliche Build mit kleinem Tor und der Merge eines Pull Requests mit dem Label `build`
  (`docs/TESTFLIGHT.md`). Hochgeladen wird seit
  19.11. ohne Klick, nur von `main` und nur mit allen Toren grün. Der alte Zweig
  `claude/sortly-app` lädt seit 18.11. nichts mehr hoch.
- Jeder Build hat seine Tests bestanden, außer einem Rot, das die Liste „nur melden, gezählt“
  (`.github/ui-report-only.json`) abdeckt: höchstens 7 Tage, ein Build für Tester braucht Fuchs'
  Freigabe je Eintrag. Ein solches Rot nennt der Tag `build-<Nummer>`; wer Fuchs den Build
  meldet, nennt es auch in dessen 5-Minuten-Prüfliste (`docs/TESTFLIGHT.md`, „Prüfliste vor einem Build“). Einen Notfall-Build ohne Tests gibt es nicht mehr (Beschluss 17.11.).

<!-- testflight:start -->
Danke fürs Testen! Dieser Build bringt die Vollversion: Die ersten 3 Reisen als Film und die ersten 10 Alben sind kostenlos, danach schaltet ein einmaliger Kauf alles frei, ohne Abo. Bitte achte auf:

- Filme: Unter der großen Reise steht, wie viele Reisen du noch kostenlos als Film abspielen kannst. Ein Film zählt erst nach etwa 10 Sekunden, das Album davor nicht; schließt du ihn vorher, zählt er nicht. Eine Reise, die du einmal abgespielt hast, spielt immer wieder, Beispielreisen zählen nie. Stimmt die Zahl danach?
- Nach drei Reisen zeigt „Film abspielen“ ein Schloss, ein Tipp öffnet das Kauf-Blatt. Kaufen kostet in TestFlight nichts, geht aber erst, wenn Apple den Kauf freigibt; bis dahin sagt der Knopf „Gerade nicht verfügbar“.
- Einstellungen › Vollversion: Stimmen die Zahlen der freien Filme und Alben? Was sagt „Kauf wiederherstellen“?
- Neu, Startseite „Reisen“: Das Foto deiner großen Reise füllt oben den Bildschirm. Bewegt es sich beim ersten Öffnen am Tag ruhig, beim Kippen leicht?
- Neu, „Film abspielen“ dort: Geht das Foto weich ins Album über und am Ende zurück? Zuerst steht einmal die Reise mit den meisten Lieblingsfotos oben, nach dem ersten Film oder beim dritten Öffnen der App die neueste. Stimmt das?
- Neu im Film: Ein Fotoalbum öffnet und schließt ihn, ein Tipp überspringt es. Dazu Geräusche und Musik. Liegt die gelbe Linie ruhig, ohne graue Flächen?
- Neu: Zeigt jede Reise ihr schönstes Bild?
- Fotos leuchten wie aufgenommen: Stört es?
- Neu, erste Analyse: ein Flug durch deine Jahre, auch unter Einstellungen › „Zeitreise ansehen“. Flüssig?
- Vorschläge: „Anlegen“ steht nur, wo ein Tipp sofort anlegt. Bleibt „Rückgängig“ danach stehen?
- Karte: Zieh das Blatt „Deine Welt“ ganz herunter. Holt ein Tipp auf eine Nadel es zurück?
- Neu, deine Weltkugel: Wächst sie weich aus ihrer Kachel und zurück? Drehe sie, hole einen Ort vom Rand heran, tippe unten eine Reise an. Flüssig?
- Neu: Lege ein Album an, lösche Albumist, installiere es neu und erlaube alle Fotos. Sind Alben, Verlauf und „Rückgängig“ ohne Frage wieder da?
- Neu, dein Reisepass: Er liegt mit deinen Fotos auf dem Tisch und klappt beim Tippen auf. Blättere, tippe Stempel an, auch blasse. Stimmen Länder und Monate? Würdest du ihn jemandem zeigen?
- Neu: Sind Name und Zahlen jeder Reise überall gleich?
- Neu: Stimmt „Dein Zuhause“? Fehlt ein Urlaub, oder steht ein Tag zu Hause als Reise da?
- Neues Widget „Sonne“: Geht sie beim Tippen weich unter?
- Einstellungen: Oben steht neu, wie viel sortiert ist. Hat der „Selbsttest“ recht?
- Größte Schrift, dunkles Aussehen, VoiceOver: Alles lesbar?
- Neu: Einstellungen › Mitteilungen: Erinnert dich Albumist an frühere Reisen?
- Ausflüge an denselben Ort: Drei kurze binnen eines Jahres kommen ins Album des Ortes, nicht als eigene Reisen. Stimmt das?
- Flugreise: Sind auch die Fotos vom Flughafen zu Hause im Album, hin und zurück?
- Urlaube am selben Ort, viermal kurz hintereinander: Ist jeder eine Reise mit „Bist du hier öfter?“? Bleiben sie nach „Nein, das sind Reisen“ Reisen? Reisen ab 5 Fotos haben ein Album.
- Neu: „Rückgängig“ geht mit einem Tipp, nur iOS fragt noch, bevor ein Album verschwindet. Klar, was passiert? Liegen eigene Fotos von dir darin, bleibt es: Sagt der Beleg, warum?
- Neu: Liegen alle Fotos einer Stadt schon in deinen Reisen, bekommt sie kein Album mehr. Dein Album gleichen Namens wird nur ergänzt, wenn schon ein Foto davon darin ist. Fehlt dir eins?
- Neu: Alben wie „Meer“ finden mehr Fotos, „Architektur“ und „Sehenswürdigkeiten“ viele. Passen sie?
- Neu: Nimm ein Foto aus einer Reise: Fehlt es auch im Film? War es das letzte aus einem Land, geht das Land mit.
- Neu: Stimmt das Land nahe Grenzen und vom Schiff?

Stimmt etwas nicht? Schick den Bericht aus Einstellungen > „Diagnose teilen“ mit ein paar Worten. Er enthält keine Fotos, Namen oder Orte.
<!-- testflight:end -->

## Frühere Builds

### Builds bis 60 (bis 3.12.2026, neues Aussehen)

Danke fürs Testen! Dieser Build bringt das neue Aussehen von Albumist: große Fotos statt Listen, nah an Apple Fotos. Bitte achte besonders auf:

- Startseite „Vorschläge“: Deine Vorschläge sind jetzt Fotokarten. „Anlegen“ legt das Album sofort an, der Hinweis unten bietet „Widerrufen“. Fliegt das Titelbild dabei zum Tab „Alben“?
- Ein offener Vorschlag zeigt ein großes Titelbild und darunter seine Fotos nach Tagen.
- Langes Drücken auf eine Karte oder ein Foto zeigt eine Vorschau mit Menü, wie in Fotos. Passt das Menü ganz auf den Bildschirm?
- Foto-Ansicht: Tag und Ort stehen oben. Videos spielen von selbst ohne Ton, Live Photos bewegen sich kurz. „Teilen“ gibt ein Foto über iOS weiter.
- „Unsortiert“ ist nach Tagen geordnet wie in Fotos. Mit zwei Fingern zoomst du das Raster, durch Ziehen wählst du mehrere Fotos aus. Fühlt sich das an wie in Fotos?
- Alben: Titelbilder, Ordner und „Verlauf und Rückgängig“, auch dort mit Titelbildern.
- Reisen als Alben: Jede Reise ist ein eigenes Album im Ordner ihres Landes unter „Reisen“, Länder-Alben gibt es nur noch mit dem Schalter unter Einstellungen › „Länder und Orte“. Bleiben deine alten Alben, wo sie waren?
- Suche: Der runde Knopf am Ende der Tab-Leiste öffnet sie. Ohne Eingabe zeigt sie Vorschläge mit Fotos. Wechselst du den Tab und kommst zurück, steht deine Suche noch da. Die Tastatur kommt erst, wenn du ins Feld tippst.
- Reise-Werkstatt: eine Zeitleiste mit Bildern für jeden Tag.
- Sortier-Show nach „Jetzt anlegen“: größere Fotos, und jedes Album kommt mit seinem Titelbild.
- Neues App-Symbol im Stil von iOS 26. Wie sieht es auf deinem Home-Bildschirm aus, hell, dunkel und getönt?
- Foto-Ansicht: Wischen geht durch alle Fotos der Liste, auch in großen Mediatheken, nicht nur durch die ersten 3.000. Reagiert es beim ersten Wischen?
- Zuhause: Deine Wohnung wird nicht mehr als „Häufiger Ort in …“ vorgeschlagen. Unter Einstellungen › Dein Zuhause gibt es „Album fürs Zuhause vorschlagen“, falls du es doch willst.
- Karte „Deine Welt“: Sie steht jetzt auf der Startseite unter den Reisen, ein Tipp öffnet sie. Heißen deine Reisen dort wie ihre Alben? „Alle Länder als Liste“ führt zum Reise-Atlas.
- „Reise abspielen“ ist jetzt der Film „Durch deine Augen“: Vorspann mit den Zahlen deiner Reise, Start über deinem Zuhause, Flug über die 3D-Karte, an jedem Ort dein Foto, am Ende ein Abspann. Läuft er flüssig? Ist die Karte fertig geladen? Liegt jeder Ort beim Ankommen in der Mitte, dreht die Kamera kurz davor leicht in Reiserichtung? Hat ein Foto beim Aufgehen schwarze Ränder? Danach bitte „Diagnose teilen“.
- Karte: Schließt das X oben links mit einem Tipp, auch wenn du nicht genau das Kreuz triffst? Lässt sich das Blatt „Deine Welt“ überall hoch- und herunterziehen, nicht nur am Griff?
- Abspielen direkt aus der Liste: Neben jeder Reise, die sich abspielen lässt, steht „Abspielen“. Im Reise-Atlas öffnen „Reisen“, „längste Reise“ und „unterwegs seit“ die Karte. Führt jede Kachel dorthin, wo du sie erwartest?
- Kürzere Hinweise (Datenschutz, „Sortiert“, „Dein Zuhause wurde geändert“), der Rest steht hinter „Mehr erfahren“. Verstehst du sie auf Anhieb?
- „Anpassen“ bei einem Vorschlag: Deine Wahl hat ein Häkchen, „Fertig“ übernimmt sie, „Abbrechen“ lässt alles. Stimmt die Zahl unter deinem Album mit dem Knopf danach überein?
- Suche „Himmel“ zeigt Fotos mit dem Himmel als Motiv, „Videos“ zählt Videos, und kein Vorschlag heißt zweimal gleich. Neben „Reisen“ auf der Startseite steht jetzt „Alle anzeigen“ ohne Zahl.
- Größte Schrift und VoiceOver: Ist alles lesbar und jeder Knopf erreichbar?

Wenn etwas nicht stimmt: Einstellungen > „Diagnose teilen“ und den Bericht mit einer kurzen Beschreibung schicken. Der Bericht enthält keine Fotos, Namen oder Orte.

### Build vom 27.11.2026 (Karte „Deine Welt“)

Danke fürs Testen! Dieser Build bringt die neue, einfache Karte „Deine Welt“. Sie gibt es vorerst nur in TestFlight: Reise-Atlas, oben rechts die Weltkugel. Bitte achte besonders auf:

- Antippen: Tippe Länder, Reisen und Orte an. Fliegt die Karte hin, und siehst du unten die passenden Fotos? Tut irgendein Punkt beim Antippen nichts?
- Reise abspielen: Gibt es nur bei Reisen mit mindestens 3 Stationen. Orte, die näher als 25 km beieinander liegen, sind ein Punkt. Wirkt der Film ruhig, und zeigt er die Gegend statt nur einer Stadt?
- Kurze Reisen: Reisen mit 1 oder 2 Stationen zeigen „Fotos ansehen“ als Fotogeschichte. Passt das?
- Die alte Messseite liegt jetzt in der Karte unter „…“ › „Messwerte“.
- Foto-Ansicht: Öffne in „Nicht sortiert“ ein Foto. Oben steht jetzt „1 von …“ mit derselben Zahl wie in der Liste, nicht mehr 3.000. Wisch ein paar Fotos weiter: Reagiert es beim ersten Wischen?
- Zuhause: Deine Wohnung sollte nicht mehr als „Häufiger Ort in …“ vorgeschlagen werden. Unter Einstellungen › Dein Zuhause gibt es „Album fürs Zuhause vorschlagen“, falls du es doch willst.
- Alles andere sollte genau wie im letzten Build funktionieren.

Wenn etwas nicht stimmt: Einstellungen > „Diagnose teilen“ und den Bericht mit einer kurzen Beschreibung schicken. Der Bericht enthält keine Fotos, Namen oder Orte.

### Build vom 26.11.2026 (Karten-Testseite, Foto-Ansicht ohne 3.000-Grenze)

Danke fürs Testen! Dieser Build bringt eine Testseite für die kommende Karte „Deine Welt“. Sie gibt es nur in TestFlight, nicht in der App-Store-Version. Bitte achte besonders auf:

- Kamera-Probe: Öffne die Testseite der Karte, dann „Reise abspielen“ und „Kamera-Probe“. Sieh dir zuerst den Flug an, dann tippe „Nochmal fliegen“, einmal im WLAN und einmal im Mobilfunk. Geh danach mit „Weiter“ durch die 16 Kamera-Blicke und mach Bildschirmfotos von den tiefen Blicken und von Rom.
- Werte: Tippe am Ende auf „Werte kopieren“ und schick den Text mit. Er enthält das Gerät und Messwerte, keine Fotos und keine Koordinaten.
- Ruckelt der Flug, bleiben Kartenteile leer oder wird das iPhone warm? Schreib kurz, was du gesehen hast.
- Foto-Ansicht: Öffne in „Nicht sortiert“ ein Foto. Oben steht jetzt „1 von …“ mit derselben Zahl wie in der Liste, nicht mehr 3.000. Wisch ein paar Fotos weiter: Reagiert es beim ersten Wischen?
- Zuhause: Deine Wohnung sollte nicht mehr als „Häufiger Ort in …“ vorgeschlagen werden. Unter Einstellungen › Dein Zuhause gibt es „Album fürs Zuhause vorschlagen“, falls du es doch willst.
- Alles andere sollte genau wie im letzten Build funktionieren.

Wenn etwas nicht stimmt: Einstellungen > „Diagnose teilen“ und den Bericht mit einer kurzen Beschreibung schicken. Der Bericht enthält keine Fotos, Namen oder Orte.

### Build 41 (21.11.2026)

Danke fürs Testen! Dieser Build macht die App bei großen Mediatheken ruhiger. Bitte achte besonders auf:

- Update ohne Verlust: Die Daten der App ziehen beim ersten Start in eine Datei mit dem neuen Namen um. Danach sollten deine Analyse, deine Vorschläge, deine Alben von Albumist und „Rückgängig“ genau wie vorher da sein. Fängt die App von vorn an zu analysieren oder fehlt etwas, melde das bitte sofort.
- Große Mediatheken: Übersicht, Atlas und „Dein Zuhause“ rechnen jetzt im Hintergrund. Scrollen und Tippen sollten auch während einer Analyse flüssig bleiben. Atlas und „Dein Zuhause“ zeigen dafür manchmal kurz, dass sie laden.
- Atlas teilen: „Teilen“ schickt die Karte so, wie sie beim Tippen aussah, auch wenn die Übersicht gerade neu lädt.
- „Seit wann wohnst du dort?“: Der gewählte Ort zeigt einen Kreisel, solange das Datum vorgeschlagen wird.

Wenn etwas nicht stimmt: Einstellungen > „Diagnose teilen“ und den Bericht mit einer kurzen Beschreibung schicken. Der Bericht enthält keine Fotos, Namen oder Orte.

### Build 40 (20.11.2026)

Danke fürs Testen! Dieser Build bringt weitere Korrekturen aus der großen Prüfung. Bitte achte besonders auf:

- Monatsalben nach Ortszeit: Fotos zählen jetzt zu dem Tag und Monat, den die Uhr am Aufnahmeort zeigte, wie in Apple Fotos. Ein Silvesterfoto aus New York landet also im Dezember, nicht im Januar.
- Pause: Tippst du während der Analyse auf „Pause“, hält jetzt auch die Arbeit im Hintergrund an, nicht nur die Anzeige. Wird das iPhone dabei weniger warm?
- Übersicht: Nach einer Analyse und beim Start sollte die Übersicht schneller stehen und nicht mehr kurz hängen.
- Vorschau vor dem Anlegen: Der Titel sagt jetzt, was gerade passiert („Alben werden angelegt“, „Ergebnis“). Gibt es schon ein Album mit demselben Namen, sagt der Hinweis ehrlich, dass du danach zwei Alben mit diesem Namen hast.
- Suche: Während die Suche neu aufgebaut wird, findet sie gleich die neuen Treffer.
- Viele Apps offen: Wenn der Speicher knapp wird, gibt Albumist Platz frei und lädt das Nötige später neu. Bitte melde, wenn etwas leer bleibt.
- Analyse-Karte: Sie zeigt jetzt nur noch das Wichtigste. Schritt, Hintergrund und „Gerade angesehen“ findest du unter „Details“. Fehlt dir dort etwas?
- Vorschau: „Alben jetzt anlegen“ steht unten in einer Leiste und ist ohne Scrollen erreichbar.
- Vorschläge: Unten stehen zwei Knöpfe, alles Weitere oben rechts unter „…“.
- Übersicht: Die Zahlen zu „sortiert“ passen jetzt zur Analyse-Karte, und „0 von 0 sortiert“ kommt nicht mehr vor.
- Auswählen in Listen: Die Tab-Leiste blendet sich aus, die Aktionen stehen unten wie in Apple Fotos.
- Nur ausgewählte Fotos freigegeben: Die Analyse bleibt erhalten, wenn du die Auswahl änderst. Rückgängig und Anlegen fragen nach vollem Zugriff.
- Rückgängig und Entfernen sagen vorher, dass iOS gleich nach dem Löschen der Alben fragt.
- Weniger warten: Ein neuer Analyse-Lauf liest nur die Fotos neu, die sich geändert haben.

Wenn etwas nicht stimmt: Einstellungen > „Diagnose teilen“ und den Bericht mit einer kurzen Beschreibung schicken. Der Bericht enthält keine Fotos, Namen oder Orte.

- Build nach PR #11 (19.11.2026): Alben-Tab ohne doppelte Alben, Fotoansicht schneller, größte Schrift ganz lesbar, Suche ohne „nicht erkannt“ neben einem Vorschlag, Englisch korrigiert.
- Build 38 (19.11.2026, erster Upload ohne Klick): Orte nach der Stadt, Ortsnamen ohne Warten, Ring „Sortiert“ bis 100 %, keine Dokumente als Vorschau, Namensfeld wie in iOS, Pause und Reisen, umstrittene Gebiete, Gleicher Name, Fotos mit Zukunftsdatum, Umkreis-Suche, Akku im Diagnosebericht.
- Build nach PR #7 (19.11.2026): Ausblenden sofort sichtbar, Mediathek-Tab schneller, Fotos hängt nie fest, Rückgängig nach Abbruch, Suche mit Zeiträumen, Themen später einschalten, Sprache der Albumnamen, Tag zu Hause trennt eine Reise.
- Bis 18.11.2026: Rückgängig fragt nach dem Löschen; Analyse läuft bei Wärme weiter; Probejahr bleibt; Fotos groß ansehen.
- Build 27 (15.11.2026): erster Text, Inhalt wie oben.
