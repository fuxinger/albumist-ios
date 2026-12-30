# App Store – Deutsch (Produktseite)

Stand 26.11.2026: Lektorat und App-Store-Prüfung (Sprache, Apples Grenzen und Schreibweisen,
jede Aussage am Code gegengeprüft), danach unabhängige Zweitprüfung eingearbeitet. Ersetzt die
Fassung vom 21.11.
Die Karte „Deine Welt“ ist seit 30.11. in jeder Fassung (#51); die Ersatzzeilen ohne Karte sind
gestrichen. Alle Zeichenzahlen mit Python nachgezählt.

## Leitgedanke (nur intern)

Albumist **ergänzt die Fotos-App**: Alles, was es macht, landet als echtes Album in Apples
Fotos-App, auf dem iPhone und mit iCloud-Fotos auch auf Mac und iPad. Wir sagen, was Albumist
hinzufügt, und vergleichen uns nicht mit Apple Fotos (T-01, 1.12.2026). Vier Wörter tragen den
Unterschied: **echte Alben · privat · vorher ansehen · rückgängig.** Dazu: einmal zahlen, kein Abo.

Ohne Namen zu nennen (Apple verbietet Namen anderer Apps) heben wir uns ab von:
- Apples Sammlung „Reisen“: zeigt Reisen nur an. → „echte Alben in deiner Fotos-App“
- Themen-Apps im Abo (34,99 €/Jahr) → „Einmal zahlen. Kein Abo.“
- Regel-Apps, in denen man alles selbst einstellt → „findet deine Reisen von selbst“

Regeln für jeden Satz:
- Nichts Absolutes, das die App nicht hält. Im Fließtext kein „jede Reise“ (eine Reise braucht für ihr
  eigenes Album mindestens 5 Aufnahmen mit Ort, `TripSettings.minShots`, E30-58); in Untertitel und
  Bildzeilen ist es als Versprechen erlaubt.
- „Deine Fotos“ statt „nie ein Foto“ (die App löscht auf Wunsch ihre eigenen Beispielfotos).
- **Datenschutz überall gleich und genau:** „Albumist lädt keine Fotos hoch“ oder „Kein Foto
  wird hochgeladen“ (so sagt es die App) und „die Analyse läuft auf deinem iPhone“, aber nie
  „alles bleibt auf dem iPhone“ oder „kein Foto verlässt dein iPhone“. Für
  Ortsnamen und Reise-Filme gehen Koordinaten und die Sprache der Ortsnamen an Apples Kartendienst (von Anfang
  an, ausschaltbar; E30-98), mit der Karte auch Anfragen für Kartenbilder, und mit iCloud-Fotos liegen Fotos ohnehin in iCloud. Redaktionen
  legen Produktseite, Pressetexte und Datenschutzerklärung nebeneinander.
- **Wortlaut-Prüfung im Code:** `Tests/AlbumistCoreTests/PromiseWordingTests.swift` vergleicht den
  Satz zu Ortsnamen, „Kein Foto wird hochgeladen“ und die Überschrift „EIN ORDNER FÜR JEDES
  LAND“ Wort für Wort mit der App und verbietet einige falsche Wörter (Liste im Test). Diese
  Stellen nur zusammen mit dem Test ändern. Reine `.md`-Änderungen starten keine Tests, ein Fehler
  fiele erst beim nächsten App-Lauf auf.
- **Ein Satz überall (21.12.2026, E30-98):** App, Produktseite, Webseite und `docs/PRIVACY.md` sagen denselben Satz zu
  den Aufnahmeorten, ohne eine Zahl: Der Reise-Film darf Apples Kartendienst nach dem genauen Ort eines Fotos fragen.
- Keine Fachwörter. Knopfnamen genau wie in der App, in „…“.
- Albumist spricht als **ich** (eine Person, kein Team), wie Webseite, Pressemails und
  Featuring-Bewerbung. Die Leser werden geduzt, wie in der App.
- Schreibweisen wie Apple: iPhone, iPad, Mac, iCloud-Fotos, Fotos-App, Sperrbildschirm,
  Dunkelmodus, „Größerer Text“, „Bewegung reduzieren“, Apple Intelligence, Apple Account.
  Keine Mehrzahl von Produktnamen („iPhone-Modelle“, nicht „iPhones“) und „iPhone“ nie in
  Versalien (darum keine Zwischentitel mit „IPHONE“).
- „Tippen auf“ für Knöpfe („tippe auf „Jetzt anlegen““), „eingeben“ für Suchtext.
- „Anlegen“ für Alben (wie der Knopf), nicht „machen“ oder „erstellen“; „rückgängig machen“ wie
  der Knopf.
- „Teilen“ bedeutet in der App „an andere schicken“ (Share). Für das Zerlegen einer Reise darum
  „aufteilen“ schreiben, sonst liest man „Reise teilen“ als „Reise weiterschicken“.

## Felder

**Name (max. 30):** `Albumist – Fotos sortieren` (26)

> Name, Untertitel und Schlüsselwörter sind die einzigen Felder, die Apples Suche liest. Eine
> neue App wird über „Fotos sortieren“ gefunden, nicht über „Albumist“. Flighty macht es genauso
> („Flighty – Live Flight Tracker“). Unter dem Icon steht weiter nur „Albumist“.

**Untertitel (max. 30):** `Echte Alben für jede Reise` (26)

**Kategorie:** Foto & Video (Haupt), Reisen (zweite).

**Preis:** 9,99 € einmalig, zum Start 6,99 € (Entscheidungen Fuchs 1.12.2026, E30-21, und 2.12.2026, E30-28;
ersetzt 6,99 € und 4,99 € vom 25.11.2026). Der Preis steht nur in App Store Connect, in keinem Text und keinem Bild.

> Stand 9.12.2026: Seit E30-21 schaltet der Kauf alle Reisen als Film und unbegrenzt Alben frei; frei bleiben die
> ersten 3 Reisen als Film und die ersten 10 Alben. Seit 23.12.2026 (A191) sagen das auch der Werbetext der Startwoche,
> die Beschreibung und der In-App-Kauf auf dieser Seite: Apple verlangt, dass die Beschreibung nennt, was extra kostet
> (Prüfregel 2.3.2; `LaunchTextsTests.storeTextsNameTheFreeMovies`). In App Store Connect steht noch nichts davon;
> die neue Store-Seite (A96, zuerst als Entwurf für Fuchs) übernimmt diese Sätze.

**Werbetext (max. 170, ohne neue Prüfung änderbar). Ohne Preis**, weil derselbe Text auch in
Österreich und der Schweiz (Franken) erscheint und nach der Startwoche sonst falsch wäre:

- Startwoche: `Nur in der Startwoche günstiger: beliebig viele Reise-Filme und Alben, einmal zahlen, kein Abo. Albumist findet deine Reisen und legt echte Alben in deiner Fotos-App an.` (169)
- Danach: `Jahre voller Fotos, endlich in Ordnung: Albumist findet deine Reisen und legt echte Alben in deiner Fotos-App an. Erst ansehen, dann anlegen, jederzeit rückgängig.` (163)

> Der Werbetext der Startwoche sagt, *was* günstiger ist: Der Download ist ohnehin kostenlos,
> günstiger ist die Vollversion. Am letzten Tag des Startpreises gegen „Danach“ tauschen.

**Schlüsselwörter (max. 100 Byte, ohne Leerzeichen, nichts aus Name und Untertitel):**
```
urlaub,urlaubsfotos,fotoalbum,reisen,album,ordnen,aufräumen,bilder,weltkarte,länder,screenshots
```
(95 Zeichen, 97 Byte; Apple zählt Byte, Umlaute zählen doppelt.) Deutsche Suche trennt
zusammengesetzte Wörter nicht und erkennt Ein- und Mehrzahl nicht sicher, darum „urlaubsfotos“,
„fotoalbum“, „reisen“ und „album“ eigens. Bewusst nicht drin: Wörter aus Name und Untertitel,
„app“, Namen anderer Apps, „speicher“ oder „löschen“ (locken Leute, die Speicher frei räumen
wollen; das macht Albumist nicht).

**Beschreibung** (max. 4.000; diese Fassung 3.392 Zeichen mit Zeilenumbrüchen):

```
Tausende Fotos und kein einziges Album? Albumist findet deine Reisen und legt sie als echte Alben in deiner Fotos-App an. Du siehst alles vorher, und Albumist lädt keine Fotos hoch.

REISEN WERDEN ALBEN
Albumist erkennt Urlaube und Ausflüge von selbst, auch solche, die Jahre zurückliegen, und trennt sie vom Alltag zu Hause. Reisen bekommen ein eigenes Album mit Ort und Zeit im Namen, etwa „Gardasee, August 2026“. Die Alben erscheinen in Apples Fotos-App, mit iCloud-Fotos auch auf Mac und iPad.

ERST ANSEHEN, DANN ANLEGEN
Albumist zeigt dir vorher jedes Album mit seinen Fotos. Nimm Fotos heraus, ändere Namen, teile Reisen auf oder lege sie zusammen. Erst wenn du bestätigst, ändert sich etwas.

ANDERS ÜBERLEGT?
Eine Liste zeigt genau, was Albumist angelegt hat, und „Rückgängig machen“ nimmt es zurück. Bleibt doch etwas, sagt dir die App das. Deine Fotos löscht und verändert Albumist nie. Hast du schon passende Alben, ergänzt Albumist sie, statt sie doppelt anzulegen.

DEINE WELT
Eine Karte mit allen Orten, an denen du fotografiert hast: Länder, Reisen und Orte als Stecknadeln, jede zum Antippen. „Reise abspielen“ macht aus einer Reise einen ruhigen Film: Er fliegt auf der Karte von Ort zu Ort und zeigt deine Fotos. Dazu dein Reisepass zum Blättern: ein Stempel für jedes Land, in dem du auf Reisen fotografiert hast, auch als Bild zum Teilen.

AUS SUCHTREFFERN WERDEN ALBEN
Gib „Hunde Italien 2023“ ein, und Albumist zeigt dir die passenden Fotos. Auf iPhone-Modellen mit Apple Intelligence versteht die Suche auch Beschreibungen in eigenen Worten wie „Strand in Italien letzten Sommer“. Aus den Treffern legst du auf Wunsch gleich ein Album an.

EIN ORDNER FÜR JEDES LAND
In Fotos liegen deine Reisen im Ordner ihres Landes. Städte, in denen du mehrmals warst, bekommen ein eigenes Album, auf Wunsch auch ganze Länder. Dazu schlägt Albumist Orte vor, an denen du oft bist. Die Namen vergibst du selbst.

MEHR ALS REISEN
Dazu kommen Alben für:
• Screenshots nach Inhalt: Bestellungen, Tickets, Rezepte
• Dokumente wie Rechnungen und Kassenbons
• Themen wie Hunde, Strand oder Essen
• Monate und Jahre, wenn du magst

PRIVAT VON ANFANG AN
Die ganze Analyse läuft auf deinem iPhone. Kein Foto wird hochgeladen, und es gibt kein Konto, kein Tracking und keine Werbung. Für Ortsnamen und Reise-Filme schickt iOS Aufnahmeorte (nur Koordinaten und die Sprache der Ortsnamen) an Apples Kartendienst – das kannst du in den Einstellungen ausschalten.
Kartenbilder kommen von Apple, nur für die Gegenden, die Karte und Reise-Film zeigen. Derselbe Schalter stellt auch das ab; dann gibt es keine Karte und keine Reise-Filme.

LÄUFT IM HINTERGRUND WEITER
Große Mediatheken brauchen Zeit. Du kannst Albumist dabei verlassen: Solange iOS es erlaubt, analysiert die App weiter und zeigt den Fortschritt auf dem Sperrbildschirm. Auch neue Fotos bekommen Vorschläge, und Siri kann die Analyse für dich starten oder den Film einer Reise abspielen.

EINMAL ZAHLEN, KEIN ABO
Die ersten 3 Reisen als Film und die ersten 10 Alben sind kostenlos. Mitgezählt werden auch eigene Alben, die Albumist ergänzt. Danach schaltest du mit einem einmaligen Kauf beliebig viele Reise-Filme und Alben frei.

Albumist unterstützt VoiceOver, „Größerer Text“, den Dunkelmodus und „Bewegung reduzieren“.

Albumist entwickle ich allein. Fragen oder Ideen? Schreib mir über die Support-Seite. Ich lese jede Nachricht.
```

Was sich gegenüber dem 21.11. geändert hat (Lektorat):
- „Erst wenn du „Alben jetzt anlegen“ tippst“ hieß wörtlich „den Text eintippen“. Richtig:
  „auf „…“ tippst“.
- „teile oder verbinde Reisen“ las sich als „Reisen weiterschicken“. Jetzt „teile Reisen auf
  oder lege sie zusammen“ (die App sagt „zusammenlegen“).
- Überschrift „SUCHEN, WIE DU SPRICHST“ passte nicht zum Beispiel „Hunde Italien 2023“. Jetzt
  beides: Stichwörter für alle, eigene Worte mit Apple Intelligence (`SmartAssistant.searchKeywords`,
  Beispiel aus `SearchView.swift`). Die Featuring-Bewerbung sagt dasselbe.
- „sortiert es weiter“ (im Hintergrund) klang, als lege die App Alben ohne Zustimmung an. Im
  Hintergrund wird nur analysiert, darum „analysiert die App weiter“.
- „mit einem Tipp“ (= Hinweis) → „mit einem Fingertipp“, wie Apple.
- „Wir lesen jede Nachricht“ → „Ich lese jede Nachricht“: eine Stimme mit Webseite und Presse.
- Satzzeichen in Aufzählungen einheitlich (keine Punkte am Ende).

Nach der unabhängigen Zweitprüfung (26.11.):
- **Datenschutz genau wie in der Datenschutzerklärung:** „kein Foto verlässt dein iPhone“ →
  „Albumist lädt keine Fotos hoch“; „schickt iOS nur den Aufnahmeort an Apple“ → der Satz der App,
  Wort für Wort (siehe unten).
- „PRIVAT AUF DEINEM IPHONE“ → „PRIVAT VON ANFANG AN“ (wie die Webseite; Apple erlaubt „iPhone“
  nicht in Versalien). „Auf iPhones“ → „Auf iPhone-Modellen“.
- „FOTOS SCHNELL FINDEN“ → „AUS SUCHTREFFERN WERDEN ALBEN“: Suchen kann die Fotos-App selbst; was
  sie ergänzt, ist das Album aus den Treffern. „ganze Sätze“ → „Beschreibungen in eigenen Worten“
  (das Beispiel ist kein Satz).
- Bedienungshilfen standen in der Datenschutz-Liste; jetzt eigene Zeile mit Apples Namen
  („Größerer Text“ statt „große Schrift“).
- Werbetext der Startwoche sagt, was günstiger ist. In-App-Kauf „Beliebig viele Alben“ statt
  „Unbegrenzte Alben“ (aus dem Englischen übersetzt).
- Kleinigkeiten: „analysiert die App weiter“ (vorher zwei „es“ mit verschiedenem Bezug), „Neue
  Fotos sortierst du … ein“ (den Fingertipp macht der Mensch), „statt sie doppelt anzulegen“,
  „ALLES LÄSST SICH RÜCKGÄNGIG MACHEN“ wie der Knopf (seit 1.12. „ANDERS ÜBERLEGT?“, V-09: Rückgängig lässt in seltenen Fällen etwas stehen und sagt es), „Flagge und Fotozahl für jedes Land“,
  „Albumist entwickle ich allein“ als Bezug für das „ich“ am Schluss.

Nach dem Abgleich mit der Wortlaut-Prüfung im Code (26.11.):
- Die Fassung vom 21.11. hatte drei Stellen umformuliert, die `PromiseWordingTests` Wort für Wort
  mit der App vergleicht; der Test wäre beim nächsten App-Lauf rot geworden. Wieder wortgleich:
  „Kein Foto wird hochgeladen“, der Satz zu Ortsnamen (er nennt auch die Sprache der Ortsnamen,
  „nur Koordinaten“ allein stimmte nicht) und die Überschrift „LÄNDER, AUF WUNSCH AUCH STÄDTE“
  (Städte-Alben gibt es nur auf Wunsch, `PlaceSettings`).
- Länder und Städte darum als eigener Abschnitt vor „MEHR ALS REISEN“; Datenschutz als kurzer
  Absatz statt Liste, weil der Satz der App ein ganzer Satz ist (die Listen haben keine Punkte).

Nach dem Abgleich mit der App in `main` (29.11.):
- Den Knopf „Alben jetzt anlegen“ gibt es nicht mehr. Die Vorschau sagt „Jetzt anlegen“, und
  „Anlegen“ auf einer einzelnen Vorschlagskarte legt ein neues Album sofort an (mit „Widerrufen“).
  Darum „Erst wenn du bestätigst, ändert sich etwas“: Das stimmt für beide Wege und bleibt richtig,
  wenn ein Knopf noch einmal umbenannt wird.
- Siri: Der Kurzbefehl öffnet Albumist und startet die Analyse neuer Fotos (`Shortcuts.swift`);
  angelegt wird erst nach deiner Bestätigung. „Neue Fotos sortierst du später mit einem Fingertipp
  oder per Siri ein“ versprach mehr (Senior-Prüfung 29.11.) → „Auch neue Fotos bekommen
  Vorschläge, und Siri kann die Analyse für dich starten.“ Ebenso Pressemappe („sucht die App nach
  neuen Fotos“) und Featuring (“checks for new photos”).
- Karte: In 1.0 zeigt „Deine Welt“ Apples flache Karte mit Stecknadeln (`App/Albumist/Map/World/`);
  den Globus gab es nur im Prototyp (Karte-Strang 29.11.). Darum „Eine Karte mit allen Orten …“
  und „„Reise abspielen“ zeigt eine Reise als ruhigen Film“. „Station für Station“ und „teile
  deine Welt als Bild“ fallen weg: Als Bild teilen lassen sich der Reisepass
  (`Views/Passport/PassportShareView.swift`) und seit A68 eine einzelne Reise (`Views/TripShare/`), nicht die Karte. Gleicher Wortlaut in Pressemappe und Featuring.
- Karte für alle (30.11., #51): „Deine Welt“ öffnet in jeder Fassung die Karte, darum keine
  Ersatzzeilen und keine Marken mehr. Der Reisepass (bis 22.12. der Reise-Atlas, E30-109) steht als Satz unter
  DEINE WELT: Er steht auf der Startseite neben der Karte, und seine Seiten lassen sich als Bild teilen (seit A68 auch eine
  Reise, von ihrer Seite und vom Ende ihres Films aus; in der Beschreibung steht das noch nicht).

Nach den neuen Standards für Reisen und Länder (Fuchs 2.12.2026, E30-23, A102):
- Ab Werk liegt jede Reise als eigenes Album im Ordner ihres Landes („Reisen › Portugal“). Städte,
  in denen man mehrmals war, bekommen ein eigenes Album, nie das Zuhause; ein Album mit allen Fotos
  eines Landes gibt es nur mit dem Schalter „Länder als eigene Alben“ (`PlaceSettings`). „LÄNDER,
  AUF WUNSCH AUCH STÄDTE“ versprach das Gegenteil, darum „EIN ORDNER FÜR JEDES LAND“, auf der
  Webseite ebenso. `PromiseWordingTests` prüft die Texte zusammen mit den Standards der App.
- Die Zeichenzahl war seit einigen Änderungen nicht mehr nachgezählt; jetzt mit Zeilenumbrüchen
  gezählt, wie App Store Connect zählt.

Prüfvermerke (vor dem Einreichen abhaken):
- [ ] Erster Absatz (sichtbar vor „mehr“) mit dem eingereichten Build gegenlesen.
- [ ] „Sprachsteuerung“ erst in die Zeile „Albumist unterstützt …“, wenn der Test aus
      `BARRIEREFREIHEIT_ANGABEN.md` bestanden ist.
- [ ] Familienfreigabe ist heute **aus** (`App/StoreKit/Albumist.storekit`: `"familyShareable":
      false`). Wird sie eingeschaltet (in App Store Connect danach nicht mehr ausschaltbar), unter
      EINMAL ZAHLEN ergänzen: „Mit der Familienfreigabe für alle in deiner Familie.“
- [ ] „Hunde Italien 2023“ und „Strand in Italien letzten Sommer“ sind die Beispiele der App
      selbst (`SearchView.swift`), „Als Album anlegen“ der Knopf bei den Treffern. Vor dem
      Einreichen mit der Demo-Mediathek ausprobieren, die eigenen Worte auf einem iPhone mit
      Apple Intelligence.
- [ ] Datumsbeispiel = Vorlage ab Werk (`NamingTemplate.tripDefault`, `NamingTests.swift`,
      `defaultTripTemplate`).
- [ ] Siri: „Neue Fotos sortieren mit Albumist“ (`Shortcuts.swift`) und „Spiel meinen letzten Film in Albumist“ (`TripIntents.swift`).
- [ ] Stecknadeln für Länder, Reisen und Orte und den Knopf „Reise abspielen“
      (englisch “Play Trip”) am fertigen Build prüfen.
- [ ] Mit der Demo-Mediathek am fertigen Build: Reisen liegen in Fotos im Ordner ihres Landes,
      eine Stadt mit mehreren Besuchen hat ein eigenes Album.

**Neuerungen:** Für die erste Version gibt es dieses Feld in App Store Connect nicht („This
property isn’t available for the first version of the app“, App Store Connect Hilfe, Platform
version information). Vorlage für das erste Update, mit echten Änderungen füllen:
> Neu in dieser Version: [eine Neuerung, die man sieht]. Außerdem: [Verbesserung]. Danke für alle
> Nachrichten! Schreib mir gern weiter über die Support-Seite.

**In-App-Kauf** (`app.albumist.ios.unlock`, Nicht-Verbrauchsartikel):
- Anzeigename (max. 30): `Albumist freischalten` (21)
- Beschreibung (max. 45): `Reise-Filme und Alben ohne Limit. Einmalkauf.` (45)

> Korrektur 26.11.: Die Grenzen sind 30 und 45 Zeichen (App Store Connect Hilfe, In-App Purchase
> information), nicht 35 und 55. Die alte Beschreibung (50 Zeichen) hätte App Store Connect
> abgelehnt.

**Copyright:** `2026 [Name von Fuchs oder Firma]` (ohne ©, Apple setzt es selbst).
