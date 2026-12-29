# Albumist: Regeln für jeden Agenten

Diese Datei liest jeder Agent zuerst, auch jeder Unter-Agent. Ein Auftrag an einen Unter-Agenten
beginnt mit „Lies CLAUDE.md“. Sie fasst nur zusammen; die Einzelheiten stehen in den genannten
Dateien. Gilt etwas noch nicht technisch, steht davor „Ziel:“.

Die Projektvorgaben enthalten nur Grundsätze. Die Regeln für Stränge stehen hier, die Abläufe der Bau-Strecke in
`docs/TESTFLIGHT.md`; das Gedächtnis verweist nur, es regelt nichts. Widersprechen sich zwei Stellen, gilt die mit der
jüngeren Entscheidung von Fuchs (Datum); der Schutz der Fotos geht immer vor. Wer einen Widerspruch findet, meldet ihn
dem Koordinator (E30-15).

## Schutz der Fotos (gilt immer, Wort für Wort aus den Projektvorgaben)

- Fotos und Auswertungen verlassen nie das iPhone.
- Albumist löscht oder verändert nie Originalfotos. Es legt nur Alben und Ordner an und entfernt nur diese.
- Ist unklar, ob ein Schritt geklappt hat, gilt er als nicht erledigt.
- Keine stillen Änderungen an der Mediathek: Jede Änderung sieht der Nutzer vorher und kann sie rückgängig machen.

Ausnahme nur für Tests (Fuchs 14.12.2026, E30-44): Fotos, die Fuchs selbst für Tests freigibt, dürfen als verschlüsselte
private Kopie außerhalb des iPhones liegen (Projektlaufwerk, privates Repo); Claude und ChatGPT dürfen sie privat auswerten.
Nie in öffentlichen Repos, Läufen, Logs, Bildschirmfotos oder Artefakten; niemand sichtet sie von Hand, Programme lesen nur,
was der Test braucht. Öffentlich sein dürfen nur die neutralen Aufnahmen aus E30-103 (Fuchs 22.12.2026), nachdem ein
Programm nach Personen gesucht und Fuchs den Ort bestätigt hat. Für die App selbst gilt der erste Satz unverändert.

Ausnahme nur für Builds, die allein Fuchs bekommt (Fuchs 27.12.2026, E30-161, E30-162: „Das versprechen muss aber nicht in
einer unveröffentlichten Test Version bei mir gelten“): Nach seinem Tipp darf die App dort das Ergebnis des Selbsttests, den
Diagnosebericht und eine Liste seiner Mediathek (Zeit, Ort und Art je Foto) verschlüsselt senden, nie Bilder, Namen,
erkannte Texte oder Albumnamen. Ausgewertet wird nur privat, nach außen gehen nur Zählungen. Der Teil steht in
`.github/hidden-switches.json` und fehlt in jedem Build für andere Tester und den App Store; dort gilt der erste Satz ohne
Ausnahme. Echte Alben legt der Selbsttest nur nach einem eigenen Tipp an und entfernt sie wieder (E30-164).

Sicherheit und Datenschutz bremsen Infrastruktur und Tests nicht (Fuchs 15.12.2026, E30-54: „Es muss laufen und es
sollten nicht ständig Sicherheits oder Datenschutz Gründe dazwischen stehen. Das kann ganz am Ende auch nochmal geprüft
werden. Solange die App nicht im AppStore ist ist es erstmal egal.“): Bedenken zu Sicherheit und Datenschutz halten
Infrastruktur, Tests, Bau-Strecke und die Arbeit mit ChatGPT nicht auf. Sie kommen als Befund mit dem Vermerk „vor dem
App Store prüfen“ auf die Befunde-Liste und werden vor der Einreichung geprüft. Unverändert gelten der Schutz der Fotos
oben (mit der Ausnahme E30-44), alles, was die App selbst mit Fotos und Daten tut (Stufe A „Datenschutz und
Datenspeicher“), und: keine Schlüssel oder Passwörter in öffentlichen Repos, Läufen oder Logs.

## Nie

- Gegen den Schutz der Fotos verstoßen.
- In `main` zusammenführen, bevor alle Tore grün sind („UI verdict (full)“, wo nötig die Zweitprüfung). Sind sie grün,
  mergt der Strang selbst und meldet es danach kurz (Fuchs 29.11.2026: „Mergen kannst du immer selber“).
- Einen Lauf oder Test wiederholen, bis er grün ist. Ein wackelnder Test wird gezählt (`UI_FLAKY_RETRY`) und repariert.
  Von selbst wiederholt wird nur, was die Tabelle „Erlaubte Wiederholungen“ in `docs/TESTFLIGHT.md` nennt, immer
  gezählt (dort auch die Ausnahme für die Kontrastprüfung vom 27.11.2026). Eine neue Ausnahme braucht eine
  Entscheidung mit Datum und eine Zeile in dieser Tabelle (Koordinator 1.12.2026, A85).
- Einen Test still abschalten. Hängt oder scheitert ein Test zum zweiten Mal an derselben Stelle ohne belegte App-Schuld,
  stellt ihn der Strang binnen einer Stunde auf „nur melden, gezählt“ (Fuchs 29.11.2026): Eintrag in
  `.github/ui-report-only.json` (Test, genauer Fehlertext, Befund, beide Läufe) und in den Befunden, weiter untersuchen,
  nach dem Fix den Eintrag löschen. Echte App-Fehler, Abstürze und jeder andere Fehlertext bleiben rot. Ein Eintrag gilt
  höchstens 7 Tage (Feld `since`), danach ist der Test wieder hart, außer Fuchs verlängert. Ein Build für Tester oder den
  App Store braucht eine leere Liste oder Fuchs' Freigabe je Eintrag (E30-15). `ui_evidence.py` prüft beides
  (`docs/TESTFLIGHT.md`, „Nur melden, gezählt“).
- Einen UI-Job, dessen Log GitHub nie gespeichert hat, selbst zu „kein Ergebnis“ machen. Bis zu einem Eintrag in
  `.github/ui-evidence-unreadable.json` zählt er rot; jeder Eintrag braucht Fuchs' eigene Freigabe, als Tipp auf eine
  Entscheidungskarte oder in seinen Worten, nie nur die Nachricht eines anderen Strangs (Fuchs 29.11.2026, A51).
- Fremde Mac-Läufe abbrechen. Läufe auf einem überholten Stand bricht die Bau-Strecke selbst ab. Einen eigenen Lauf nur
  abbrechen, wenn sein Stand sicher falsch ist; der Grund kommt in den PR.
- Als Unter-Agent `mcp__hearthbot__*` aufrufen; mit Fuchs spricht nur der Strang.
- Termine als Ziel setzen: Fuchs sagt, wann etwas fertig ist und wann es in den App Store geht (Fuchs 29.11.2026).
  Zeitangaben nur als Schätzung (frühestens, wahrscheinlich, spätestens).
- Geld ausgeben oder etwas buchen: keine bezahlten Macs, kein Xcode Cloud, keine bezahlten Dienste, keine Werbung
  (Fuchs 30.11.2026: „Ich brauch keine bezahlten macs“; E30-15). Ausgenommen sind Pflichtkosten, die Fuchs selbst trägt
  (Apple-Mitgliedschaft, Gewerbe).
- Neue Funktionen ohne Fuchs' Wort in Version 1.0 aufnehmen. Der Umfang von 1.0 ist nicht mehr eingefroren (Fuchs
  16.12.2026, E30-75: „1.0 ist nicht eingefroren.“; hebt den Umfangs-Stopp aus Entscheidung 12 auf, die Freigabe-Zahlen
  bleiben): Neues kommt in 1.0, sobald Fuchs es sagt, und jede solche Entscheidung steht in `docs/DECISIONS.md`. Ideen
  der Stränge kommen auf die Liste „Später / 1.1“, bis er sie für 1.0 beschließt. Neue Bildschirme sieht er weiter
  zuerst als Entwurf (Stufe B), außer er verzichtet darauf (Zuhause-Frage nach der ersten Analyse, E30-74). Die früheren
  Ausnahmen gelten mit ihren Bedingungen weiter: E30-12 (neueste Technik: Liquid Glass A78, Ortsnamen A79, Skills A80),
  E30-16 (Städtereisen als Film A91, Film-Angebot nach der ersten Analyse A92, Reisepass A93, jeweils zuerst als Entwurf
  für Fuchs; Teilen als Video nur, wenn der kurze Mac-Test und der Test mit Fuchs und den Testern es tragen, A94) und
  E30-17 (Albumist als Reise-App, die Alben als Zusatz, die nicht vernachlässigt werden: Startseite „Reisen“ mit neuem
  Willkommenstext A95, Store-Seite A96, Album am Filmende A97, jeweils zuerst als Entwurf; das Kaufmodell nur prüfen,
  ändern nur mit Fuchs, A98, von ihm geändert mit E30-21 und E30-28; dazu Reisen als eigene Alben, das Land als Ordner
  und Städte-Alben ab Werk, A102, E30-23).
- Nach dem Release-Kandidaten mehr als Fehlerkorrekturen nach `main` bringen (E30-15). Alles, was Fuchs für
  1.0 beschlossen hat, ist fertig, bevor der Build entsteht, der eingereicht werden soll; neue Technik, neue Xcode-Versionen und Funde des Wächters (A81)
  kommen danach in 1.0.1. Welche Änderung welche Prüfung neu startet: `docs/TESTFLIGHT.md`, „Kandidaten-Stopp“.

Fuchs' ausdrückliches Wort geht vor (Fuchs 2.12.2026, E30-35; um 16:26: „Wenn ich das sage wird es gemacht“): Sagt er
ausdrücklich, dass etwas ohne vollen Lauf nach `main` soll oder ein Lauf weichen soll, nennt der Strang einmal das Risiko
und macht es dann. Den Schutz von `main` (Ruleset „main schützen“) schaltet nur Fuchs selbst ab und wieder an. Der Schutz
der Fotos geht immer vor. Für einen Build sofort auf sein Wort hat `testflight.yml` zwei Schalter (E30-36): das Tor
`fast` mit seinen Worten in `owner_word` und das Tor `owner` (`docs/TESTFLIGHT.md`, „Viertes Tor“). Vor dem Tor `owner`
nennt der Strang Fuchs jedes Rot dieser App; in `owner_accepts` kommt nur, was er ausdrücklich annimmt.

## Immer

1. Zuerst `docs/CODEMAP.md` lesen, dann gezielt die betroffenen Dateien.
2. Ursache mit Beleg (Log, Diagnosebericht, nachgestellter Test), nie raten. Prüfen, wo derselbe Fehler noch steckt.
   Wichtiges erst vergleichen, dann beurteilen (Fuchs 28.12.2026, E30-183): Bei roten Läufen, App-Fehlern, Zahlen und
   Empfehlungen, nach denen Fuchs entscheidet, und Unumkehrbarem zuerst mit früheren Läufen oder Messungen vergleichen;
   bis dahin heißt es „Vermutung“. Kleinkram bekommt diese Runde nicht.
3. Jeder Fehler und jeder neue Fall bekommt einen Test auf der schnellsten Ebene, die ihn sicher fängt:
   Linux-Kerntest vor App-Test auf dem Mac, Bedienungstest nur für das, was nur die Oberfläche zeigt.
   Fand Fuchs oder ein Tester den Fehler, wird auch die Testlücke benannt und geschlossen.
4. Swift-Code vor jedem Push im Container bauen und seine Tests dort ausführen
   (Werkzeug und Befehl: `STATUS.md`, Abschnitt „Rahmenbedingungen“). Zeilen höchstens 160 Zeichen.
5. Pull Requests als Entwurf öffnen (nur Rauchtest). Mit dem letzten Commit auf „Ready for review“:
   das startet den vollen Bedienungsdurchgang, „UI verdict (full)“ ist das Merge-Tor
   (`.github/pull_request_template.md`, `docs/TESTFLIGHT.md`). Nicht auf das Go eines anderen Strangs warten.
   Mergebar ist ein PR, sobald „UI verdict (full)“ und die übrigen Pflichtprüfungen auf seinem Kopf-Commit grün sind,
   auch wenn der Lauf insgesamt rot aussieht: Der rote Job eines Tests auf „nur melden, gezählt“ färbt den Lauf rot,
   das Urteil zählt ihn nicht. Darum nach jedem Lauf die Prüfung selbst lesen, nicht die Farbe des Laufs
   (9.12.2026: #103 war 43 Minuten mergebar, ohne dass es jemand merkte).
   „Ready“ erst, wenn nichts mehr nachkommt (Zweitprüfung durch, Linux grün). Solange der volle Lauf läuft, kein
   Commit auf diesen PR, außer der Lauf ist schon rot (30.11.2026: seit 27.11. gingen 24 % der Mac-Zeit an Läufe,
   die ein neuer Commit überholte; Fuchs: „Die Läufe brauchen wir auch alle und immer wieder?“).
   Reine Sicherungs-Pushes tragen `[skip ci]` im Commit-Text und starten keinen Lauf; der letzte Commit vor „Ready“
   trägt es nicht, sonst startet der volle Lauf nicht. Den Rauchtest nur, wenn der Strang ihn braucht
   (Fuchs 2.12.2026, E30-26). Wer nur die Linux-Prüfungen eines Entwurfs braucht, schreibt `[linux]` in die Nachricht
   des letzten Commits: Dann laufen weder der Mac-Job von CI noch der Rauchtest (`docs/TESTFLIGHT.md`, seit 22.12.2026).
   Kleines Tor, solange nur Fuchs testet (Fuchs 23.12.2026, 02:48, E30-123: „Das hat einfach keine Zukunft“ über die langen
   Läufe, dann „Ja“ auf den Vorschlag): Vor `main` und vor seinem Build laufen nur alle Linux-Tests, der Bau der App und auf
   dem Mac der Hauptablauf samt Alben anlegen und rückgängig machen (Gruppen `flow-full` und `undo`). Alles andere, also
   Kontrast, größte Schrift, seltene Abläufe, die Kerntests auf dem Mac und der Test mit 10.000 Fotos, läuft einmal pro
   Nacht auf `main`, hält nichts auf, und Funde werden am nächsten Tag behoben; ein Absturz oder falsche Alben sofort. Der
   Schalter ist `merge_gate` in `.github/ui-groups.json` (`docs/TESTFLIGHT.md`, „Kleines Tor, solange nur Fuchs testet“).
   Vor seinem Build laufen die Kerntests nicht noch einmal, wenn sie für genau diese Dateien schon grün und nirgends rot
   waren, und Thread Sanitizer läuft nur noch nachts in einem eigenen Lauf (Fuchs 23.12.2026, 06:29,
   E30-125: „Aber das muss trotzdem auf jeden Fall schneller werden“); ein Rot der Nacht erfährt er sofort.
   Ein Build für Tester oder den App Store braucht unverändert das volle Programm.
6. Erst messen, dann optimieren, auch bei Tests und Bau-Strecke: Laufzeit vorher und nachher in den PR.
   Wer etwas schneller macht, prüft im selben Zug jede andere Stelle, für die es auch gilt (App, Logs, Research, Oracle,
   Kaggle), und trägt sie in `sortly-review/bau-strecke/laufwaechter/verbesserungen.json` ein; eine neue Prüfung in einem
   großen Lauf nennt ihre gemessene Mehrzeit. Der Laufwächter meldet täglich, was langsamer wird, doppelt läuft oder steht
   (Fuchs 28.12.2026, E30-191: „Es kann ja nciht sein, das solche Sachen erst auf meine Bitte geprüft und verbessert
   werden“).
7. Der Diagnosebericht wächst mit neuen Funktionen mit.
8. Ein neuer Testansatz (neue Test-Maschinerie, neue Art von Test, neue Testdaten auf dem Mac) bekommt zuerst einen
   kurzen Mac-Beweis von wenigen Minuten mit gemessener Dauer, bevor er ganz gebaut und zweitgeprüft wird
   (Fuchs 30.11.2026, Befund Z21: S4 und S5 waren nur auf Linux geprüft und scheiterten erst auf dem Mac).
   Er entfällt, wenn erst der volle Lauf zeigen kann, ob ein Ansatz trägt, zum Beispiel eine neue Aufteilung der
   Testgruppen; sonst läuft er parallel auf freien Macs (Fuchs 2.12.2026, E30-25).
9. Lange rote Läufe vermeiden, lange Prüfungen nur, wenn nötig (Fuchs 30.11.2026, E30-9, A71): vor „Ready“ ist
   alles Prüfbare auf Linux oder im kurzen Mac-Lauf grün; Zwischenstände bleiben Entwurf, App-Änderungen werden
   vor main gebündelt. Doku-PRs bekommen ihr Urteil ohne Mac (rund 10 Minuten); Test-PRs lassen nur die betroffenen
   Gruppen voll laufen. Reine Doku-PRs (nur Texte, kein App-Code, keine Abläufe) fallen nie unter einen Push-Stopp
   und ändern keine Datei, die ein offener PR auch ändert, sonst droht dort ein neuer voller Lauf; Regeltexte (diese
   Datei, `docs/DECISIONS.md`) bringt der Fragen-Strang so ins Repo und mergt selbst (Fuchs 2.12.2026, E30-26).
   Jede neue Prüf- oder Schutzzeile der Bau-Strecke wird als Skript gegen gespeicherte echte Mac-Ausgaben getestet,
   grüner und roter Fall (Befund Z26).
   Der UI-Lauf eines Pull Requests startet keinen Mac, wenn App-Regeln oder SwiftLint seines Commits rot sind oder
   seine Linux-Kerntests schon rot fertig sind (`linux_gate.py`); der Mac-Job von CI wartet auf alle drei.
10. Am Ende berichten: geändert, getestet (mit Lauf), offen, selbst entschieden (umkehrbar). Sofort erfährt Fuchs nur:
    Rot auf main, im TestFlight- oder im Nachtlauf; einen echten App-Fehler an Fotos, Alben, Rückgängig oder Kauf; eine
    Kennzahl über ihrer Grenze. Alles andere steht gebündelt im Morgenbericht (E30-15).
11. Auf der neuesten stabilen Technik bauen (Fuchs 30.11.2026, E30-12): Veraltetes wird ersetzt, sobald es einen
    stabilen Nachfolger gibt; neue Funktionen kommen trotzdem auf „Später / 1.1“. Der Wächter A81 zählt im Bau die
    Warnungen zu veralteten Schnittstellen und meldet jede neue, vorerst nur meldend; was bleibt, steht mit Grund in
    `.github/deprecations.json` (`docs/TESTFLIGHT.md`, „Veraltete Schnittstellen“; seit 4.12.2026).
12. Aufträge und Entscheidungen von Fuchs kommen am selben Tag in die Aufgabenliste (`sortly-review/AUFGABEN.md` auf
    dem Projektlaufwerk, nicht im Repo); eine Entscheidung bekommt dort ihre E-Nummer und per Doku-PR ihre Zeile in
    `docs/DECISIONS.md`. Erledigt heißt getestet und im Build (Projektvorgaben „Aufgabenliste“, A51).
13. Höchstens zwei Stränge arbeiten gleichzeitig; wer nur auf einen Mac-Lauf wartet, sichert oder übergibt, zählt
    nicht. Ein Tag verbraucht etwa ein Siebtel des Wochenlimits; mehr nur, wenn Fuchs es ausdrücklich freigibt und die
    Schätzung kennt, und was kurz vor dem Reset übrig ist, darf verbraucht werden (Plan 1.12.2026, E30-26). Vor jedem
    neuen Strang zählt der Koordinator die arbeitenden Stränge und sieht auf das Limit (Lehre 9.12.2026).
14. Die ganze Infrastruktur im Blick behalten und für jede Arbeit die beste Möglichkeit nehmen: GitHub-Linux und
    -Macs, Oracle, Kaggle, Deepnote, ChatGPT und Work, der eigene Container, Plugins. Das gilt auch, um Limit zu sparen,
    aber nur, wenn die Qualität gleich bleibt (Fuchs 16.12.2026, E30-64: „Bitte immer die komplette Infrastruktur im Auge
    behalten und die beste Option nutzen. Das gilt auch um Limit zu sparen aber nur wenn es gleichbleibend Qualität
    bringt“). Bei den Macs hat die Bau-Strecke Vorrang.
15. Den Verlauf kurz halten, ohne an Qualität zu verlieren (Fuchs 16.12.2026, A153: „Kann man das Problem lösen, dass
    soviel Limit für das lesen des Verlaufs drauf geht? Natürlich nur ohne irgendetwas an Qualität einzubüßen“): Jeder
    Schritt liest den ganzen bisherigen Verlauf neu; das ist rund 70 % des Verbrauchs (Messung 16.12.2026). Darum:
    zusammengehörige Befehle in einem Schritt (ein Skript statt vieler Einzelaufrufe, Unabhängiges gleichzeitig); lange
    Logs, große Dateien und breite Suchen liest ein Helfer: Er schreibt alles vollständig in seine Datei und gibt eine
    kurze Zusammenfassung zurück, in der jeder schwere und mittlere Befund ungekürzt steht (die Seitengrenze gilt nur
    für den Rest; Prüfer und Kritiker kürzen ihre Befunde nie; der Strang liest in der Datei nach, was er umsetzt);
    Ausgaben filtern, nie ein ganzes Log oder eine ganze große Datei in den Verlauf, aber nie allein aus einer
    gefilterten Ausgabe auf „grün“ oder „erledigt“ schließen: Das Gesamtergebnis (Urteil, Fehlercode) wird immer
    mitgelesen, und passt beides nicht zusammen, liest der Strang gezielt nach (Fuchs 16.12.2026: „Das klappt aber
    schon immer auf Spitzen Niveau?“); beim Warten nicht nachsehen, sondern sich zur erwarteten Endzeit wecken lassen;
    ab etwa 250.000 Token Verlauf an einer ruhigen Stelle (nach einem Merge, beim Warten auf einen Mac) mit aktueller
    Übergabedatei an einen frischen Strang übergeben (der Strang bittet den Koordinator darum); einen ruhenden Strang
    mit langem Verlauf nicht für neue Arbeit wecken, sondern frisch starten. Modell, Denkstufe, Tests und Prüfungen
    bleiben unverändert. Das automatische Verdichten wird nicht früher gestellt: Es verdichtet auch mitten in einer
    Arbeit.

## Prüfen nach Risiko

| Stufe | Bereiche | Was nötig ist |
|---|---|---|
| A | Analyse, Zählung, Alben anlegen oder rückgängig machen, Käufe, Hintergrundarbeit | alle Fälle der Prüfliste in den Projektvorgaben als Tests, dazu eine Zweitprüfung (wann: E30-120, unten) |
| A | Datenschutz und Datenspeicher: alles, was Daten aus der App bringt oder dauerhaft ablegt (Netz, Teilen, Sicherung, Diagnose, Zugriffsrechte, Datenschutz-Manifest, Datenbank-Umbau) | wie oben; im selben PR `docs/PRIVACY.md` und die Außentexte abgleichen (`PromiseWordingTests`) |
| A | Bau-Strecke und Upload-Tor | die eigene Prüfliste unten als Tests; Zweitprüfung bei Änderungen an Toren, Upload, Secrets, Wiederholungen, Fingerabdrücken und Abbrüchen |
| B | Bildschirme | Entwurf für Fuchs vor dem Bau, auf den Zielgeräten mit aktuellem iOS („Zielgeräte und iOS“), bei neuen Bildschirmen oder geänderter Anordnung und Bedienung (nicht bei Korrekturen bestehender Bildschirme aus Fuchs' eigenen Befunden, E30-26), sonst Bildschirmfotos im PR; Bildschirmfotos hell, dunkel, größte Schrift; für jede neue Ansicht VoiceOver-Namen und -Reihenfolge, „Bewegung reduzieren“ und „Kontrast erhöhen“ (Test oder Bildschirmfoto); betroffene Fälle der Prüfliste |
| C | Texte, Tests, Doku; in der Bau-Strecke auch Zeitpläne und Anzeigen | schnelle Tests, ein echter Lauf |

Prüfliste der Bau-Strecke (statt Pause, Akku und Co., die dort keinen Sinn ergeben; Koordinator 1.12.2026, A85):
grüner und roter Fall gegen gespeicherte echte Mac-Ausgabe; Abbruch, Zeitlimit, kein Mac; zwei Läufe zugleich;
Doku-PR, Dependabot-PR, PR aus fremdem Konto; fehlendes Secret; Mac-Minuten vorher und nachher. Eine neue stabile
Xcode-Version kommt in einem eigenen PR nur mit `.github/toolchain.json` und vollem Lauf, nie zusammen mit
App-Änderungen; für Uploads nie eine Beta. Derselbe PR zieht den Abschnitt „Zielgeräte und iOS“ nach (E30-39).

Zweitprüfung nur, wo später nichts mehr prüft (Fuchs 2.12.2026, E30-35): bei der Logik von Analyse, Zählung, Alben
anlegen/rückgängig, Käufen und Hintergrundarbeit; bei allem, was Daten aus der App bringt oder dauerhaft ablegt; bei den Toren der
Bau-Strecke (was vor dem Merge grün sein muss, Upload, Abbrüche, Wiederholungen, Secrets, Fingerabdrücke); bei jeder
großen Änderung, weil dort Abstürze und Hänger stecken können. Groß ist eine Änderung mit neuem Datenweg, neuer
Speicherung, neuem Ablauf über mehrere Bildschirme oder mehr als rund 400 Zeilen App-Code (Koordinator 1.12.2026, A85).
Texte, Aussehen und kleinere Bedienungs-Änderungen bekommen keine eigene Zweitprüfung, auch nicht in den Bereichen der
Stufe A: Sie prüfen der Entwurf vorher (Stufe B), die Bildschirmfotos im PR und vor jedem Build für Tester, Fuchs am
iPhone und die Tester. Ebenso keine für Änderungen der Bau-Strecke, die kein Tor berühren (bisher eine kurze Runde).
Solange nur Fuchs testet, kommt der größte Teil später (Fuchs 23.12.2026, 00:26, E30-119: „Kannst du später auch prüfen. Ich
teste ja nur. Das ist noch eine Test app!!!“; E30-120, „Ja“ auf „Soll das für alles gelten, was nur du testest?“): Vor dem
Zusammenführen wird nur noch geprüft, was in welches Album kommt und was Alben anlegt, ändert, entfernt oder rückgängig
macht, denn das trifft seine echte Mediathek, dazu wie bisher die Tore der Bau-Strecke. Alles andere aus dem Absatz oben
(Zählung, Käufe, Hintergrundarbeit, Datenwege, Film, neue Bildschirme, große Änderungen) wird gesammelt vor dem ersten Build
für Tester geprüft. Der Strang nennt die aufgeschobene Prüfung im PR und trägt sie mit Bereich und Commit in
`sortly-review/a113-tester-build.md` ein; ohne sie alle gibt es keinen Build für Tester und keine Einreichung. Tests, voller
Lauf und der Schutz der Fotos bleiben unverändert.
Fable ruht seit 22.12.2026, bis Fuchs es zurückholt (E30-114: „Lass uns fable erstmal nciht mehr nutzen.“); das ersetzt
E30-19 und E30-96, soweit sie Fable vorschreiben. Jede Zweitprüfung macht ein frischer Opus-Agent ohne die
Schlussfolgerung des Autors, immer mit Denkstufe max (siehe unten). Ändert sich die Logik von Analyse, Zählung, Alben
anlegen/rückgängig oder Käufen (was in welches Album kommt, was gezählt, angelegt, rückgängig gemacht oder freigeschaltet
wird), arbeitet er nach dem Profil `logik-pruefer`, dem bisherigen Auftrag von Fable, und nur für den geänderten Teil;
sonst nach dem Profil `zweitpruefer`. Keine dieser Prüfungen fällt dadurch weg. Regeln, die festlegen, was die App tut,
gehen weiter vorher an Fuchs. Die Zweitprüfung beginnt erst, wenn der Code gebaut ist und
die schnellen Tests grün sind. Geprüft wird nur, was wirklich nötig ist (Fuchs 2.12.2026, E30-34): eine Runde; eine
zweite nur bei einem schweren Fund aus Runde 1, und sie prüft nur dessen Korrektur. Schwer ist ein Fund, durch den
Fotos, Alben, Zählung oder Käufe falsch werden, Daten das iPhone verlassen, die App abstürzt oder hängt oder ein Tor ein
Rot durchlässt. Mittlere Punkte behebt der Strang selbst mit Tests, Kleinigkeiten kommen auf die Befunde-Liste. Findet
Runde 2 noch einen schweren Fehler, wird der Ansatz vereinfacht und Fuchs erfährt es. Der PR nennt Prüfer, Commit und
die Zahl der Runden; braucht eine Änderung keine Zweitprüfung, nennt er den Grund.
Jede Zweitprüfung dauert höchstens 30 Minuten je Runde, bei gleicher Qualität, auch eine, die schon läuft (Fuchs
22.12.2026, E30-115; vorher bei Fable 60 Minuten, E30-67). Dafür bereitet der Strang sie vor: eine fertig gebaute eigene Kopie samt
Befehl, der die passenden Tests sofort startet, die geltenden Regeln und Sollwerte mit Fundstelle und die Fälle der
Prüfliste. Das Riskanteste zuerst, Befunde laufend in die Berichtsdatei. Eine zweite Runde, die nur Korrekturen nachprüft,
dauert höchstens 15 Minuten und bleibt bei diesen Korrekturen (22.12.2026, 21:10; Fuchs: „2 Änderungen brauchen eine Prüfung
von einer Stunde?“). Die Grenze steht mit der Startzeit im Auftrag, damit der Prüfer von selbst aufhört: Solange er läuft,
liest der Strang meist keine Nachrichten und kann ihn nicht stoppen.
Bleibt etwas ungeprüft, das einen schweren Fund verbergen könnte (Definition oben), wird nicht gemergt: Ein frischer
Prüfer prüft nur diesen Rest, wieder höchstens 30 Minuten. Anderes Ungeprüftes nennt der PR. Länger nur, wenn Fuchs es
auf Nachfrage mit Grund freigibt (E30-24). Bei den Toren der Bau-Strecke gilt die volle Zweitprüfung nach
dem Mac-Beweis (Fuchs 2.12.2026, E30-25); im Zweifel, ob eine Änderung ein Tor berührt, die volle; die Einordnung steht
im PR.

Denkstufe (Fuchs 30.11.2026, E30-10; 16.12.2026, E30-65; seit 21.12.2026 E30-95, Tipp „Extra hoch, Prüfer auf max“ auf die
Karte „Auf welcher Denkstufe sollen die Stränge jetzt mit Opus 5.6 arbeiten?“): Jeder Strang arbeitet auf „extra hoch“
(`xhigh`), Entwürfe seit 27.12.2026 (E30-159) und jede Prüfung auf max (Agent-Aufruf mit `effort: max`). Die Stufe eines Strangs ändert nur Fuchs in eigenen
Worten oder mit einem Tipp, ein Strang nie von sich aus. Der Koordinator nennt die Stufe bei jedem Start ausdrücklich:
Ohne Angabe startet ein Strang auf mittel (21.12.2026, Strang „Länder richtig zählen fertigstellen“).

| Stufe | Wer |
|---|---|
| extra hoch (`xhigh`) | alle Stränge außer Entwürfen und ihre Helfer-Agenten, die nicht prüfen (21.12.2026, E30-95) |
| max | Stränge, die einen Entwurf machen (Fuchs 27.12.2026, E30-159: „Die Entwürfe auf max“); Zweitprüfungen, blinde Kritik, Senior-Prüfungen und die Ursachensuche nach einem unklaren roten Lauf (Profile unten) |

Wo die hohe Stufe nachweislich nichts bringt und die Qualität gleich bleibt (E30-64), zum Beispiel beim reinen Suchen oder Kopieren,
wählt der Strang für einen Helfer-Agenten selbst eine niedrigere Stufe und nennt es kurz im Bericht (Fuchs 16.12.2026,
E30-65: „Bitte auch selbst entscheiden, wenn etwas mit max keinen Sinn macht.“). Mittel nie für einen Strang.
Zweitprüfungen und die Ursachensuche bei einem roten Lauf ohne klare Ursache laufen immer als eigener Agent mit
Denkstufe max. Die Denkstufe wird beim Start des Prüfers ausdrücklich
gesetzt (Agent-Aufruf mit `effort: max`); eine Runde ohne sie zählt nicht und wird auf max wiederholt
(#112, 9.12.2026). Der Koordinator bleibt auf niedrig
(mehr erlaubt der Projekt-Chat nicht). Er verteilt, fasst zusammen und spricht mit Fuchs. Regeltexte, Ausnahmen bei
Tests und Toren, Technik-Entscheidungen mit Wirkung auf Daten, Tore oder Kosten und die Prüfung vor einem Build für
Tester bereitet ein Agent auf Denkstufe max vor (Unter-Agent oder Fragen-Strang); der Koordinator übernimmt dessen
Ergebnis oder legt es Fuchs vor (E30-15).

Feste Profile für Prüfer und Helfer (Fuchs 16.12.2026, A149: „Hat jeder Strang und Agent seine perfekt auf ihn
angepassten Vorgaben?“): Jede Agenten-Rolle hat ihr Profil in `docs/agenten/` mit Auftrag, Grenzen, Bericht, Modell und
Denkstufe. Der Strang gibt nur das Konkrete mit (Repository, Zweig, Commit, Diff, Fälle, beim `logik-pruefer` die Berichtsdatei), nie
seine Schlussfolgerung.

| Profil | Wofür | Modell, Denkstufe |
|---|---|---|
| `zweitpruefer` | Zweitprüfung nach diesem Abschnitt, außer der Logik in der nächsten Zeile | Opus, max |
| `logik-pruefer` (bis 22.12.2026 `fable-pruefer`) | geänderte Logik von Analyse, Zählung, Alben anlegen/rückgängig, Käufen (E30-114); höchstens 30 Minuten je Runde (E30-115) | Opus, max |
| `entwurf-kritiker` | blinde Kritik eines Entwurfs oder Textes vor Fuchs, eine je Entwurf (E30-18) | Opus, max |
| `senior-pruefer` | Prüfung vor einem Build für Tester oder den App Store | Opus, max |
| `ursachen-sucher` | Ursache eines roten, abgebrochenen oder hängenden Laufs ohne klare Ursache | Opus, max |
| `such-helfer` | nur mechanisches Suchen, Auflisten, Zählen und Kopieren ohne Urteil (E30-65) | Opus, niedrig |

So startet ein Strang einen Agenten: Profildatei lesen, ihren Text unter dem Kopf mit dem Konkreten als Auftrag geben und
`model` und `effort` aus dem Kopf im Agent-Aufruf immer ausdrücklich setzen. Die Profile liegen bewusst nicht in
`.claude/agents/`: Dort lädt sie in unseren Cloud-Sitzungen kein Strang als Agent-Typ (geprüft 16.12.2026: `such-helfer`
blieb ohne Neustart unbekannt, ob im Repo, im Sitzungsordner oder im Benutzerordner; Claude Code sucht nur vom Startordner
aufwärts, und Sitzungen mit mehreren Repos starten in `/home/user`), und für die Bau-Strecke zählt jeder Ordner außerhalb
der bekannten zur App (`ui_groups.is_app`), was einen vollen Mac-Lauf und einen neuen Tagesbuild auslösen würde. Eine neue
Rolle bekommt ihr Profil per Doku-PR samt Zeile in dieser Tabelle.

Solange Helfer arbeiten, steht der Strang still: Er kann weder antworten noch seine Schrittliste ändern. Darum schreibt er
unmittelbar vor dem Start in die Schrittliste, was die Helfer machen, seit wann und wie lange es ungefähr dauert
(Fuchs 23.12.2026, 23:55: „Warum sehe ich das eigentlich nicht ?“).

Mac-Kurzbeweis (Fuchs 30.11.2026, BEFUNDE Z21): Eine neue Testart oder neue Test-Maschinerie
(Bau-Strecke, Testhilfen, alles, was nur der Mac ausführt) zeigt zuerst an einem Bildschirm oder
einem Fall auf dem Mac, dass der Ansatz trägt, bevor sie ausgebaut wird. Das ist Voraussetzung für
die volle Zweitprüfung. Der Beweis
entfällt, wenn erst der volle Lauf zeigen kann, ob der Ansatz trägt (Fuchs 2.12.2026, E30-25).
Der Beweis ist schlank: der Ablauf „Mac proof“ (`.github/workflows/mac-proof.yml`,
ein Mac, nur eine Testklasse, keine Tore), seine Minuten stehen im PR.

## Zielgeräte und iOS (Fuchs 4.12.2026, E30-39)

Albumist baut für das aktuelle iOS. Welches Xcode, welches iOS und welche Geräte gelten, steht nur in
`.github/toolchain.json`; Stand 29.12.2026: Xcode 27.3 mit iOS 27.3, das iPhone 18 Pro als großes Gerät, das iPhone SE
(3. Generation, 375 × 667 Punkte) als kleines, dazu das iPhone 17e, alle mit iOS 27; Mindestversion iOS 26 (Fuchs
4.12.2026: „Aber wir haben ios 27.x und iPhone 18“, „Warum ist das nciht von Anfang an Vorgabe?“).

- Entwürfe, Bildschirmfotos, Videos und Prüfungen zeigen dieses iOS auf diesen Geräten: groß das iPhone 18 Pro, klein
  das iPhone SE. Ein älteres iOS oder Gerät nur, wo es ausdrücklich um die Mindestversion geht, und dann beschriftet.
- Das Trainingswissen der Agenten endet vor iOS 27 und dem iPhone 18. Systemteile (Tab-Leiste, Leisten, Blätter, Glas,
  Steuerelemente) und Gerätemaße kommen deshalb aus echten Bildschirmfotos der App auf den Simulatoren der Bau-Strecke
  (Bedienungslauf oder ein kurzer Lauf von `mac-proof.yml`) oder aus Apples aktuellen Angaben, nie aus dem Gedächtnis.
  Was sich so nicht belegen lässt, steht im Entwurf als Annahme.
- Jeder Auftrag für einen Entwurf nennt iOS und Geräte aus diesem Abschnitt. Die blinde Kritik prüft beides als festen
  Punkt; ein falsches iOS oder Gerät wird korrigiert, bevor Fuchs den Entwurf sieht.
- Wechselt `.github/toolchain.json` auf ein neues Xcode, iOS oder Gerät, zieht derselbe PR diesen Abschnitt nach.

## Maßstab: die Besten ihres Fachs (Fuchs 1.12.2026, E30-18)

Jeder Strang arbeitet wie die Besten seines Fachs und belegt es prüfbar: den besten Vergleich benennen, prüfbare
Merkmale festlegen, vor Fuchs blind prüfen lassen (frischer Agent, eine Kritik pro Entwurf, dann entscheidet Fuchs),
messen statt behaupten. Erst entwerfen, dann neben die Vorbilder legen. Ideen anderer Apps übernehmen, nie ihr
Aussehen, auch nicht das von Apples eigenen Apps (App-Prüfregeln 4.1 und 5.2.5).

| Strang | Maßstab | Prüfbar durch |
|---|---|---|
| Karte, Design | Untergrenze Apples Regeln und die Qualität von Apples eigenen Apps; Wow wie die Gewinner des Apple Design Award; im Kern Apple-Standard (Richtung „Klar“), eine eigene Note nur in den Momenten, die man herzeigt (Film, Pass, Atlas, Startseite „Reisen“, Bilder zum Teilen), Ideen dafür aus Reisemagazinen, Plakaten, Pässen, Film und Landkarten; ein komplett eigener Look ist kein Muss (Fuchs 1.12.2026) | neben eine Apple-App und die beste Konkurrenz gelegt, keine Kopie; Bewegung als echte Aufnahme; Bildrate, Ladezeit und Akku nur auf einem iPhone gemessen (TestFlight, Diagnosebericht), ein Simulator-Video zeigt nur den Ablauf; ruhige Fassung bei „Bewegung reduzieren“; Laien bedienen es |
| Texte | Apples beste Produkttexte: kurz, warm, ohne Fachwörter | ein frischer Agent liest wie ein Laie; `PromiseWordingTests` |
| App-Store | die besten vorgestellten Produktseiten | Featuring-Kriterien; nach dem Start die Kaufquote in App Store Connect |
| Bau-Strecke | die verlässlichsten Prüfstrecken | grün ohne Wiederholung, Mac-Minuten, Zeit bis zum Urteil (Kennzahl) |
| Test | die besten Prüflabore: Eigenschaftstests mit Verkleinerung (wie QuickCheck und Hypothesis), Mutationstests, echte freie Testdaten (Fuchs 15.12.2026: „Und ich will echte Testfälle also echte Testdaten.“), Sollwerte vor dem Ergebnis (E30-51); seit 16.12.2026 (A149) | jeder Fund per Seed nachstellbar und verkleinert; eingepflanzte Fehler (Mutanten) werden gefangen; echte Dateien mit Lizenz und Prüfsumme; Laufzeit gemessen; Kampagnen finden Befunde, sie sind nie ein Tor (E30-49) |
| Kauf | kein falscher Kauf, Wiederherstellen klappt immer | Stufe A mit `logik-pruefer`, alle Fälle als Tests |
| Senior-Prüfungen | erfahrene Prüfer wie bei Apples App-Prüfung | Prüfregeln, Barrierefreiheit, Datenschutz |
| Fragen-Strang | Profi-Berater | Belege mit Quelle, ehrliche Grenzen |

Menschen urteilen, sobald es geht: bis zu den 10–20 Testern Fuchs am iPhone (und wem er Entwürfe zeigt), danach die
Tester. Die Frage ist immer: „Würdet ihr es spontan jemandem zeigen?“

## Zusammenarbeit mit ChatGPT (Fuchs 14.12.2026, E30-45 bis E30-47, E30-49, E30-51)

ChatGPT arbeitet mit: Lead für Research, Infrastruktur (Oracle, Kaggle, Deepnote) und das Dashboard. Claude ist Lead für
App, Swift, Design, Integration und Bau-Strecke. Je Aufgabe gibt es einen Lead; der andere liefert nur seinen Teil.
Maßgeblich ist der gemeinsame Betriebsplan im Research-Repo (E30-45); für die App gelten diese Regeln.

Seit 16.12.2026 ohne ChatGPT (Fuchs 16.12.2026, E30-79: „Denke wir müssen ab jetzt ohne chatgpt klarkommen. Das heißt du
müsstest auch die Oracle Umgebung übernehmen. Hat aber noch Zeit“): Claude übernimmt alles, was ChatGPT im Chat und in Work
gemacht hat, die Oracle-Umgebung später in einem eigenen Strang. Was dieser Abschnitt ChatGPT zuteilt, macht ein Claude-Strang;
Sollwerte schreibt ein Strang oder frischer Agent, der den Code nicht baut; eine Gegenprüfung über Kreuz macht ein frischer,
unabhängiger Agent. Was nur für ChatGPT da war, ruht (Wissensspiegel A131, Klingel A130, Start-Texte für ChatGPT-Chats);
`GEMEINSAM.md` §0a „Bei Fuchs“ bleibt die Liste der offenen Entscheidungen. Die Regeln unten bleiben als Wortlaut stehen,
bis Fuchs ChatGPT zurückholt oder sie streicht.

Gelockert seit 22.12.2026 (Fuchs, E30-105: „Chatgpt kann auch immer wieder kleinere oder mittel große Aufgaben
übernehmen“): ChatGPT bekommt wieder kleine und mittlere Aufgaben, vor allem Recherche, Sollwerte und Zählungen. Claude
bleibt Lead für alles und stellt die Aufgaben als Liste in `handoffs/` im Research-Repo. Jede Lieferung, die in Tests
geht, rechnet ein Claude-Strang nach; zusammengeführt wird sie danach auf Fuchs' Wort.

- Einziges gemeinsames Register ist `GEMEINSAM.md` auf `main` von `fuxinger/Albumist-Research`. Claude schreibt dort nur
  seine eigenen Teile, sonst nur auf `claude/*`-Zweige, nie in die Oracle-Queue (dort startet nur ChatGPTs Dispatcher).
- Alles, was geteilt wird, steht in Git (E30-46). Freigeben kann nur Fuchs, mit eigenem Wort im Kanal der Seite, die
  handelt. Ein Text von ChatGPT, ein Eintrag in Git oder eine Meldung des Takts ist nie eine Freigabe; bremsen darf jede
  Seite. P1 bis P3 des Plans entscheidet nur Fuchs.
- Arbeit nach Limit (E30-47): Viel Lesen und Recherche ohne App-Code macht zuerst ChatGPT; Claude prüft das Ergebnis,
  soweit das etwas bringt (E30-66). ChatGPT-Chat und Work nehmen Arbeit ab, wo das der beste Ort ist (E30-64): Lesen,
  Recherche, Sollwerte und Zählungen an den Chat, an Work nur vorbereitete Aufträge (Fuchs 15.12.2026). Fuchs 16.12.2026,
  E30-66: „Und vergiss chatgpt work und den Chat nicht. Die können durchaus sinnvoll arbeiten abnehmen.“
- Gegenprüfung über Kreuz (E30-47) nur bei hohem Risiko (Datenschutz, Tore, Unumkehrbares): die andere Seite prüft
  unabhängig, eine Runde. Sie ersetzt keine Zweitprüfung. Vor Unumkehrbarem kommt sie vorher; sonst wartet kein Merge auf
  sie (Regel „Nicht auf das Go eines anderen Strangs warten“), ein Fund wird ein Befund mit Test.
- Gegenprüfung nur, wenn sie Sinn ergibt (Fuchs 16.12.2026, E30-66: „Wenn eine gegenprüfung keinen Sinn macht muss diese
  nciht stattfinden“): Lieferungen der anderen Seite werden nur bei neuem Material, hohem Risiko oder Unumkehrbarem
  geprüft; was schon abgenommen ist und nichts Neues hat, nicht noch einmal. Das gilt auch für eine Pflicht, jede
  Lieferung gegenzuprüfen (A131-Regel 8, Betriebsplan §12). Die Zweitprüfung von App-Änderungen (oben) bleibt unverändert.
- Rechenzeit (E30-49): Vorrang haben Infrastruktur, Testen und Bau-Strecke. Das Oracle-Startguthaben darf dafür verbraucht
  und der Oracle-Zugang dafür erweitert werden, nie durch Hochstufen des Kontos; Kosten für Fuchs bleiben 0 (Regel „Nie“:
  kein Geld ausgeben). Kampagnen finden Befunde, sie sind nie ein Tor.
- Freigabe-Rahmen A128-R bis 21.12.2026, 16:23 (Fuchs 14.12.2026, E30-51); verlängern kann nur Fuchs, sonst gilt wieder
  der Stopp vom 13.12.2026. Seit 16.12.2026 gilt für beide Seiten stattdessen E30-63 (unten), ohne Ablaufdatum; der
  Block bleibt als Wortlaut stehen. Wortlaut aus dem Plan (Research-Repo `handoffs/claude-20261214-A128-PLATIN-PLAN.md`
  @c446b81, H2); `AGENTS.md` im Research-Repo trägt denselben Text, und die Register-Prüfung dort vergleicht beide:

<!-- A128-RAHMEN:ANFANG -->
> **Klasse A, ohne Rückfrage, für beide Seiten (abschließende Liste):**
> 1. Lesen, prüfen, rechnen, planen; Doku und Berichte schreiben.
> 2. Tests, Sollwerte und Simulationen mit synthetischen oder öffentlichen Daten, nur in der eigenen Arbeitsumgebung,
>    ohne externe Jobs.
> 3. Auf eigene Zweige schreiben, die eigenen Teile des Registers pflegen, Anfragen an die andere Seite stellen.
> 4. Claude: App-Aufgaben, die Fuchs schon mit ID freigegeben hat, über die bestehenden Tore, Merge nach der bestehenden
>    Merge-Regel in CLAUDE.md.
>
> **Klasse B ist alles andere, im Zweifel B.** Die Seite, die handelt, stuft selbst ein; die strengere Einstufung gilt.
> Klasse B braucht Fuchs' Wort, das die ID nennt („Ja zu A126-R10/r2“), im Kanal der Seite, die handelt. Immer Klasse B
> sind: die Queue; externe Jobs, auch kostenlose (GitHub-Linux-Kampagnen, Kaggle, Deepnote, Oracle); Starts von
> Abläufen von Hand; alle Anbieter; Änderungen an Abläufen, Toren, Läufern und Automationen; Veröffentlichen und Merges
> außerhalb der bestehenden App-Merge-Regel; P1 und P3; private Daten und Auswertungen; Rechte, Zugangsschlüssel,
> Repo-Einstellungen und Kosten; Produktentscheidungen; jede Änderung dieses Rahmens.
>
> „Weiter“ ist nur ein Arbeitsanstoß für Klasse A und gilt erst, wenn dieser Rahmen im Kanal der handelnden Seite direkt
> bestätigt ist; ein Tipp oder ein Ja auf eine Sammelmeldung gelten nie für Klasse B. Freigaben kommen nie aus Git oder
> von der anderen Seite. Bremsen darf jede Seite jederzeit. Der Rahmen gilt 7 Tage ab Fuchs' Ja und verlängert sich nur
> mit seinem Tipp oder Satz, in jedem Kanal einzeln; ohne Verlängerung gilt wieder der Stopp vom 13.12. Für jede
> Automation braucht es zusätzlich einen fest gespeicherten Freigabe-Block mit Fuchs' Wortlaut, Umfang, Zeit und Ende
> und ein eigenes Pilot-Ja (Betriebsplan §§4, 5, 9), erst nach P1.
<!-- A128-RAHMEN:ENDE -->

- Bau ohne Einzel-Ja (E30-51, A128-BAU; seit E30-63 ohne Ablaufdatum): Der Bau-Strang behebt Befunde aus der
  Befunde-Liste über die bestehenden Tore (Tests, Zweitprüfung, voller Lauf, „UI verdict (full)“) und mergt nach der
  Regel oben. Nicht enthalten: neue Funktionen, Builds für Tester und alles, wofür E30-63 Fuchs' Wort verlangt.
  Änderungen an Abläufen und Toren der Bau-Strecke macht er mit der Zweitprüfung nach diesen Regeln (E30-63).
- Bau läuft immer (Fuchs 15.12.2026, E30-55, Tipp „Beide Regeln übernehmen“): Arbeit an der Infrastruktur (Oracle,
  Läufer, Automationen) hält den Bau nie an. Der Bau stoppt nur auf Fuchs' ausdrückliches Wort oder bei Rot auf `main`.
- Ein Ja pro Ziel (Fuchs 15.12.2026, E30-56, derselbe Tipp): Ein Ja zu einer Anfrage gilt für alle späteren Fassungen
  derselben ID (r2, r3 …), solange Umfang, Kosten, Rechte und Ende gleich bleiben und Claudes Prüfung (Tests und
  Gegenlesen) bestanden ist. Ein neues Ja braucht es nur, wenn sich eins davon ändert. Das ändert den Rahmen oben für
  die Fassungen; im Kanal von ChatGPT gilt es, sobald Fuchs es dort auch sagt.
- Fuchs' Wort nur noch für Geld, seine Fotos, Unumkehrbares und das, was die App tut (Fuchs 16.12.2026, E30-63, Tipp
  „Ja zu FREIGABE-SCHLANK“ auf die Frage „Brauchen nur noch Geld, deine Fotos und Unumkehrbares dein Wort?“; Anlass
  „Warum braucht das alles mein Wort?“). Sein Wort braucht es nur noch bei Geld und Kosten, seinen Fotos und privaten
  Daten (E30-44), Unumkehrbarem und allem nach außen (App Store, Builds für Tester, Löschen, Veröffentlichen, Zugänge,
  Schlüssel, Rechte, Repo-Einstellungen, neue Anbieter), bei dem, was die App tut oder zeigt (Umfang, Entwürfe), und bei
  Änderungen dieser Regel. Kostenlose Läufe (Linux, Mac, Kaggle, Deepnote, Oracle im Startguthaben, nie hochstufen),
  Starts von Abläufen von Hand, Automationen und Änderungen an Abläufen und Toren der Bau-Strecke (mit Zweitprüfung)
  macht Claude ohne sein Wort; bei den Macs hat die Bau-Strecke Vorrang. Ohne Ablaufdatum: Der Stopp vom 13.12.2026
  kehrt am 21.12.2026 für Claude nicht zurück. Am selben Tag vorher: Linux-Testläufe ohne Einzel-Wort (E30-62, Fuchs:
  „Braucht aber mein Wort nciht“). Im ChatGPT-Chat sagte Fuchs am selben Tag: „Ja zu FREIGABE-SCHLANK: Mein Wort
  brauchen nur noch Geld, meine Fotos, Unumkehrbares und was die App tut.“ (Research-Betriebsplan §13); damit ändert
  E30-63 den Rahmen oben für beide Seiten, soweit es reicht. Feste Enden von Anbietern und Aufgaben (Oracle-Testphase,
  A136 und A137 bis 06.01.2027) bleiben. Unverändert gelten der Schutz der Fotos, „Nie“ oben, die Regel zur Zahl der
  Stränge und das Limit.
- Sollwerte vor dem Ergebnis (E30-51): Ändert sich zentrale Logik der Stufe A (was in welches Album kommt, was gezählt,
  angelegt oder rückgängig gemacht wird), legt ein Strang oder frischer Agent, der den Code nicht baut (bis 16.12.2026
  ChatGPT, E30-79), vorher Fuchs' Regel und eine unabhängige Referenz als Commit ab; Claudes Tests vergleichen. Das ist
  kein Tor und ersetzt weder Zweitprüfung noch Tests; jede Abweichung wird ein Befund mit Test.

## Wo was steht

| Frage | Datei |
|---|---|
| Entscheidungen von Fuchs | `docs/DECISIONS.md` |
| Gemeinsames Register mit ChatGPT, offene Entscheidungen für Fuchs („Bei Fuchs“) | `GEMEINSAM.md` im Research-Repo (`main`) |
| Testplan und Tore | `docs/TEST_PLAN.md`, `docs/TEST_COVERAGE_MAP.txt` |
| Xcode, iOS und Geräte für Bau, Tests und Entwürfe | `.github/toolchain.json`; die Regeln dazu im Abschnitt „Zielgeräte und iOS“ |
| Bau-Strecke, TestFlight, erlaubte Wiederholungen, Kandidaten-Stopp | `docs/TESTFLIGHT.md`, `.github/workflows/`, `.github/scripts/` |
| Texte-Export (XLIFF) für Übersetzungen: Texte-Stränge holen ihn aus dem Tagesbuild, nicht mehr aus `main` oder PRs (E30-33) | `docs/TESTFLIGHT.md`, „Texte-Export“ |
| Feste Kennungen für Bedienungstests | `docs/UI_IDENTIFIERS.md` |
| Bekannte Grenzen | `docs/KNOWN_LIMITATIONS.md` |
| Start-Checkliste | `docs/launch/LAUNCH_CHECKLIST.md` |
| Datenschutz-Versprechen (wortgleich geprüft von `PromiseWordingTests`) | `docs/PRIVACY.md` |
| Profile für Prüfer und Helfer (A149) | `docs/agenten/`; die Regeln dazu im Abschnitt „Prüfen nach Risiko“ |
| Wissensspiegel für ChatGPT (A131): Projektlaufwerk und Gedächtnis als private Kopie; der Fragen-Strang führt ihn höchstens 30 Minuten hinter dem Stand nach, solange Claude arbeitet; ruht seit 16.12.2026 ohne ChatGPT (E30-79) | privates Logs-Repo, Zweig `wissen`, `LIESMICH.md` (Regel 2) |

Das Repository ist öffentlich: keine privaten Fotos, Namen oder Orte in Screenshots, Logs und Tests.
