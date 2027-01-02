# Datenschutz

## Datenverarbeitung
Alle Analysen laufen auf dem Gerät. Kein Foto wird hochgeladen; Albumist hat keinen Server, kein
Konto, keine Werbung, kein Tracking und keine Analyse-SDKs. Für Ortsnamen und Reise-Filme
schickt iOS Aufnahmeorte (nur Koordinaten und die Sprache der Ortsnamen) an Apples Kartendienst; das
ist von Anfang an so, die App sagt es vor der ersten Analyse, und der Nutzer kann es in den
Einstellungen ausschalten (siehe „Externe Dienste“).

Albumist liest die Mediathek, um Alben vorzuschlagen, und schreibt erst, wenn der Nutzer es antippt:
Ein neues Album legt „Anlegen“ auf einem Vorschlag sofort an, mit „Rückgängig“ gleich danach
(Entscheidung 7B); alles andere, auch jede Änderung an einem eigenen Album, zeigt vorher eine
Vorschau, die der Nutzer bestätigt. Es legt Alben und Ordner in Fotos an, benennt und verschiebt sie,
fügt Fotos zu Alben hinzu oder nimmt sie aus Alben heraus; „Rückgängig machen“ entfernt die Alben wieder, die
Albumist angelegt hat. Originale werden nie verändert. Fotos fügt Albumist nur auf Wunsch hinzu
(„Mit Beispielfotos ausprobieren“) und löscht nur diese eigenen Beispielfotos, mit der
Löschabfrage von iOS. Vor dem Löschen prüft Albumist jedes Foto noch einmal an Dateiname und
Aufnahmedatum; was nicht passt, bleibt.

## Speicherorte
Eine SQLite-Datenbank in *Application Support/Albumist* mit Metadaten, Analyseergebnissen (dazu gehört
der Selbsttest: Art und Anzahl der Funde und die Kennungen der betroffenen Vorschläge, `analysis.selfCheck`, sowie
Prüfzahlen der letzten Analyse je Vorschlag zum Vergleich mit der nächsten, `analysis.selfCheckRun`),
erkanntem Text (nur für die Suche) und Entscheidungen. Albumist markiert den ganzen Ordner für iOS
als „nicht ins iCloud-Backup“ und schützt ihn mit iOS-Dateischutz: verschlüsselt, sobald das iPhone
einen Code hat (`completeUntilFirstUserAuthentication`: nach einem Neustart unlesbar, bis das
iPhone einmal entsperrt wurde; stärker geht nicht, weil die Analyse auch nachts bei gesperrtem
Gerät läuft).

Für das Widget „Sonne“ (bisher nur in Fuchs' eigenen Builds, E30-203) rechnet Albumist einige Reisefotos in kleine Bilder um, für die nächsten
sieben Tage. Sie liegen mit Reisename, Monat, erstem Tag und Kennung der Reise und der Foto-Kennung in einem Ordner auf dem iPhone, den nur
Albumist und sein Widget lesen können: gleicher Dateischutz, nicht im Backup. Dazu die Zeiten der Sonne an deinem Zuhause für zwei Monate, auf
die Minute gerundet (aus ihnen lässt sich höchstens die Gegend abschätzen), die Kennungen der Fotos, die nicht passen oder gerade nur in iCloud
liegen, und ein paar Zahlen für den Diagnosebericht, darunter die Zeit des letzten Tipps. Das Foto selbst bleibt unberührt. Ein Foto, das du
löschst, ausblendest oder in Albumist ignorierst, verschwindet daraus, sobald Albumist das nächste Mal offen ist, auch während einer Analyse;
alles zusammen mit „Analyse neu aufbauen“ oder ohne Fotozugriff. Die kleine Größe
zeigt nie ein eigenes Foto, weil iOS sie auch auf CarPlay und auf den Bildschirmen im Zuhause zeigt.

Bei „Ausgewählte Fotos“ behält die Datenbank, was sie über die übrigen, gerade nicht
freigegebenen Fotos schon weiß: Metadaten, Orte, Analyseergebnisse und den erkannten Text in der
verkleinerten, maskierten Fassung (strengere Masken gelten auch für sie). Ab dem nächsten
Analyse-Lauf nach der Änderung zeigt, zählt und durchsucht Albumist sie nicht, bis sie wieder
freigegeben sind; ist die Analyse pausiert, erst nach „Fortsetzen“. Bis dahin können Zahlen, Suche
und Spotlight noch den letzten Stand zeigen; die Fotos selbst gibt iOS nur heraus, wenn sie
freigegeben sind. Gelöscht wird das erst, wenn Albumist
wieder alle Fotos sieht und ein Foto dann fehlt, oder mit „Analyse neu aufbauen“ (Ergebnisse,
Orte und Text aller Fotos).

Startet Albumist nicht und du tippst „Neu aufbauen“, legt es die alte Datenbank beiseite (Ordner `Quarantine` daneben, höchstens zwei,
gleicher Dateischutz, kein Backup), damit sich der Fehler noch untersuchen lässt. Nach 30 Tagen löscht Albumist sie beim nächsten Start, mit
„Analyse neu aufbauen“ sofort (seit 28.12.2026, Z602).

Eine kleine Kopie nur der Entscheidungen liegt in *Application Support/Albumist Backup*
(`decisions.json`, gleicher Dateischutz) und ist Teil des Geräte-Backups: Ausnahmen, Regeln,
Einstellungen (auch Länder, die nur zählen, weil du im Reisepass Ja gesagt hast, oder zu denen du Nein gesagt hast, und Reisen, an die Albumist
dich nicht erinnern soll, als Kennung mit ihren Tagen), eigene
Namen, Reise-Kennungen, Kennung und Zeit der Reisen, die nach einem Update wie vorher bleiben (`user.tripsAsBefore`), die von Albumist
angelegten Alben und der Verlauf
(Album- und Foto-Kennungen, Albumtitel), dazu die Regionen, aus denen die Fotos stammen
(`user.regionKeys`), die Heim-Zeitzone, ausgewählte Vorschläge mit Titel, Fotos, Zeitraum und Orten
(`user.heldSuggestions`), die Namen der Orte, für die Albumist ein Album angelegt hat
(`user.placeAlbums`), die Foto-Kennungen der Orts-Vorschläge, zu denen du etwas entschieden hast
(`user.decidedPlaces`), und der Reisen, die du nicht wolltest (in den Ausnahmen), die Titel im Hinweis nach einem Wechsel des Zuhauses
(`user.homeChangeNotice`) und deine Antworten „Stimmt“ im Selbsttest (Kennungen der Reisen und der Fotos
mit Datum in der Zukunft, `user.selfCheckConfirmed`). Die Datei selbst ist nur komprimiert, nicht eigens verschlüsselt:
geschützt ist sie wie das Backup (verschlüsselt in iCloud-Backups und verschlüsselten
Computer-Backups). Zu den Entscheidungen gehören auch Orte als Koordinaten: dein Zuhause und frühere
Zuhause, wenn du sie festgelegt oder bestätigt hast, und jeder Ort, zu dem du die Frage „Bist du
hier öfter?“ beantwortet hast (mit deiner Antwort, dem Namen und deiner eigenen Bezeichnung). Ohne
sie kämen diese Antworten nach einer Wiederherstellung nicht zurück. Sonst kein erkannter Text,
keine Analyseergebnisse (Orte und Koordinaten der einzelnen Fotos, Bildinhalte), keine Bilder. Sie verlässt das Gerät nur mit dem Backup des Nutzers.
Die Foto-Kennungen darin (Reise-Kennungen `user.tripIdentities`, gewählte Vorschläge
`user.heldSuggestions`, entschiedene Orte `user.decidedPlaces`, „Stimmt“ im Selbsttest `user.selfCheckConfirmed`) schließen bei „Ausgewählte Fotos“ auch die gerade nicht freigegebenen
Fotos ein, bis Albumist wieder alle Fotos sieht.

Was die Kopie beim Start zurückbringen soll, aber (noch) nicht in die Datenbank kam, etwa bei vollem
Speicher, merkt sich die Datenbank (`identity.restoreOpen.*`, nur das Merkzeichen, kein Inhalt;
lässt sich nicht einmal das schreiben, kommt es mit dem nächsten Schreiben dazu, nie ein Wert ohne
es). Bis alles zurück ist, wird die Kopie nicht überschrieben, und Albumist legt keine Alben an,
ändert keine und macht nichts rückgängig. Fehlen Entscheidungen oder ließ sich etwas nicht
übernehmen, wartet auch jede Analyse, die nächtliche eingeschlossen; jeder Start, jede Rückkehr in
die App und „Erneut versuchen“ auf der Übersicht versuchen es wieder. Warten nur die Alben-Einträge
und der Verlauf darauf, dass Albumist alle Fotos sehen darf, läuft die Analyse schon. Hat der Nutzer
inzwischen eine Datenschutz-Einstellung strenger gestellt (etwa „Orte online genauer bestimmen“ ausgeschaltet) oder die
Erinnerungen an Reisen abgelehnt, bleibt es dabei, auch wenn die Kopie sie lockerer hatte. Kann Albumist die Kopie gar nicht lesen (beschädigt
oder von einer neueren Version), legt es sie unverändert daneben ab
(`decisions-unreadable-<Zeit>.json`, gleicher Ordner, gleicher Dateischutz, weiter Teil des
Geräte-Backups), damit keine neue Kopie sie ersetzt, und beginnt ohne sie; brauchte die Datenbank
sie, sagt es die Übersicht. Ebenso bleibt ein einzelner Wert dieser Daten, den diese Version nicht
lesen kann, unverändert erhalten, unter eigenem Namen (`unreadable.<Name>.<Zeit>`) in der Datenbank
und damit in der Kopie; Albumist liest ihn nicht mehr und arbeitet ohne ihn weiter. Andere Daten als
die oben genannten kommen so nicht dazu.
Es werden **keine Bildkopien** gespeichert. Wenige Werte liegen in `UserDefaults`
(Onboarding erledigt, die verbrauchten Gratis-Alben mit den Kennungen der bekannten
Kauf-Transaktionen, die gespielten Gratis-Filme
(wie im Schlüsselbund, siehe unten), Stand einer unterbrochenen Analyse, Stand der Bewertungsfrage,
Diagnose-Zähler für den Diagnosebericht ohne Foto- oder Albumnamen, die Akku-Abschnitte der
Analyse (Akkustand, Anzahl Fotos, Dauer, Wärme, Stromsparmodus), je Build die Anzahl der Fotos und die Sekunden der Analyse
bei offener App und im Hintergrund (die letzten vier Builds) und die Zahlen aus Apples
MetricKit der letzten 7 Tage (CPU- und GPU-Zeit, Hänger mit Dauer, wie oft iOS die App beendet hat und warum, ihr höchster
Speicherbedarf, die Dauer der App-Starts, Art eines Absturzes als Ausnahmetyp und Signal, keine Aufrufstapel), ab iOS 27 dazu
höchstens 20 einzelne Ereignisse daraus (Art, Tag, Build und was Albumist gerade tat, nur feste Wörter wie „film“, „analysis“ oder
„start page“; diese Wörter sagt Albumist dafür auch iOS auf dem Gerät) sowie die Kennungen der von
Albumist angelegten Beispielfotos, damit „Beispielfotos wieder entfernen“ genau diese findet, und auf der
Startseite „Reisen“ der Stand des Film-Angebots (gezeigt, Zahl der App-Starts, vorbei), ob „Deine Zeitreise“ schon lief, wie flüssig und
mit wie viel Speicher (nur Zahlen, A195), die Kennungen
der Reisen, deren Film schon mit dem ganzen Album lief (danach beginnt er mit dem kurzen), ob Filme Ton haben, der Stand der Frage
nach dem Zuhause (beantwortet oder nicht, die übersprungenen Orte als Prüfwert ihrer Lage, ohne Namen), für die Erinnerungen an
Reisen, an welchen Tagen iOS zuletzt eine bekam, ob schon ein Film lief und welche Reise du auf der Mitteilung abgewählt hast
(Kennung und erster Tag, bis es in den Einstellungen steht), wie oft Siri, ein Kurzbefehl oder die iPhone-Suche eine Reise oder einen
Film geöffnet hat (nur Zahlen), und
ob der Hinweis zur Karte ohne Ortsnamen ausgeblendet ist, für den Reisepass, welche Länder schon gestempelt gezeigt wurden (nur
ihre Länderkürzel, damit „Neues Land!“ einmal kommt) und welche Hinweise du schon befolgt hast, für die Weltkugel, welche Länder ihre Farbe
schon bekommen haben (auch nur ihre Länderkürzel), und wie lange ihre Bilder zum Laden brauchten, dazu die Stellung des versteckten Test-Schalters für den Reise-Film: welcher
Film und welche Karte, nur zwei Wörter, E30-42).
Die kleine Weltkugel der Startseite zeichnet das iPhone einmal und legt das Bild in seinen Cache-Ordner (je eine Datei für hell und dunkel,
A197, E30-145), damit die Kachel beim nächsten Start sofort da ist: ein Bild der Erde mit den besuchten Ländern, dazu die Kennungen der
Reisen, ihre Orte und die Mitte des Heimatlandes, nie das Zuhause selbst und kein Foto; nach einer neuen Reise bis zu ihrer Drehung
auch das Bild davor. Die Dateien haben denselben Dateischutz wie die
Datenbank, sind kein Teil eines Backups, und „Analyse neu aufbauen“ löscht sie.
Die neue Startseite mit dem Faden (bisher nur in Fuchs' eigenen Builds, A299) merkt sich im Cache-Ordner, was das iPhone in den höchstens zwölf
zuletzt gezeigten Fotos ihrer Seiten gefunden hat: wo Gesichter und Menschen sind und was vorne steht, hinter dem der Faden verschwindet, dazu
seine Farben in 12 mal 30 Punkten, an denen es wiedererkannt wird, nie das Foto selbst. So ist es beim nächsten Öffnen sofort da. Die Dateien
haben denselben Dateischutz wie die Datenbank, sind kein Teil eines Backups und gehen nach 30 Tagen, in denen das Foto nicht gezeigt wurde;
„Analyse neu aufbauen“ und das Ausschalten der neuen Startseite löschen sie sofort.
Apples Kartenbilder für die Flüge eines Reise-Films warten auf dem Speicherplatz des iPhones statt im Arbeitsspeicher (24.12.2026): kein Foto,
in Dateien, die schon beim Anlegen ihren Namen verlieren. Sie bleiben für das nächste Ansehen und sind weg, sobald der Film einer anderen
Reise beginnt oder Albumist beendet wird; in ein Backup kommen sie nie.
Die verbrauchten Gratis-Alben (je Album seine Kennung in Fotos und die Kennungen der Pläne, die es angelegt
oder ergänzt haben; aus älteren Versionen je Plan eine Kennung und eine Zahl) und die gespielten Gratis-Filme
(je Reise ein Prüfwert ihrer Kennung, bis zu 8 Prüfwerte von Foto-Kennungen und die Marke des iPhones, auf dem
der Film lief) liegen zusätzlich im Schlüsselbund des iPhones, je in einem eigenen Eintrag; keine Namen, keine
Orte, keine Fotos. Sie liegen nur auf diesem Gerät und in seinem verschlüsselten Backup, nie im
iCloud-Schlüsselbund, und bleiben dort auch, wenn du die App löschst, damit eine Neuinstallation nicht neue
Gratis-Alben oder Gratis-Filme schenkt (Sicherheitsprüfung K4, 30.11.2026; E30-21). Die Marke des iPhones ist
eine Zufallskennung in einem eigenen Eintrag, der sich nie auf ein anderes iPhone übertragen lässt, auch nicht
mit einem Backup; ein neues iPhone hat so drei eigene Gratis-Filme (E30-28).
Damit Albumist seine Alben nach dem Löschen und Neuinstallieren wiederfindet (Verlauf und Rückgängig, ohne Frage;
Fuchs 22.12.2026, E30-108), merkt es sie sich ebenfalls im Schlüsselbund, je Änderung und Album in einem eigenen
Eintrag: die Kennung des Albums oder Ordners in Fotos, die Kennung und die Zeiten der Änderung, ob Albumist es angelegt
oder nur ergänzt hat, die Kennungen der Vorschläge dahinter und je hinzugefügtem Foto einen Prüfwert von 6 Bytes, der
nur für dieses Album gilt. Keine Namen, keine Orte, keine Fotos und keine Foto-Kennungen. Diese Einträge sind nur auf
diesem iPhone lesbar, nie im iCloud-Schlüsselbund und auch nicht mit einem Backup auf einem anderen iPhone. Was
Albumist rückgängig macht, verschwindet auch dort; Einträge zu Alben, die Fotos nicht mehr zeigt, bleiben liegen,
weil ein Album auch nur eine Weile fehlen kann.
Für Spotlight und Siri legt Albumist im lokalen Spotlight-Index des iPhones nur Ländernamen mit
Fotoanzahl, die Titel offener Vorschläge und deine Reisen ab (A217, E30-151): je Reise ihren Namen, ihre Zeit („Juli 2025“), die
Zahl ihrer Fotos und die Namen ihrer Länder. Kein erkannter Text, keine Bilder, keine Städte außer in einem Namen, keine
Koordinaten. Der Index wird nach jeder Analyse und jedem neuen Namen ersetzt und ist nach „Analyse neu aufbauen“ leer.
Er bleibt auf dem iPhone; Apple: „The indexes you create using Core Spotlight remain on device, and are private to the owner of
the device. Devices don’t share indexed data with Apple, or synchronize that data with the person’s other devices.“
(https://developer.apple.com/documentation/corespotlight, gelesen 24.12.2026).

### Siri
„Spiel meinen Film aus Italien in Albumist“ (A217): Den gesprochenen Satz versteht Siri, nach Apples Regeln für Siri. Welche Reise
gemeint ist, sucht Albumist auf dem iPhone heraus; Siri bekommt dafür nur Name, Zeit und Fotozahl der Reisen, zwischen denen sie
fragt. Bilder bekommt sie nie, und alles davon braucht ein entsperrtes iPhone. In den Sätzen, die Albumist bei iOS anmeldet, stehen
nur Ländernamen, nie der Name einer Reise. Albumist bietet seine Reisen keinem Modell auf einem Server an: Es folgt keinem von
Apples Schemata für Siri AI (dort dürfen Apps aus dem App Store nur Inhalte nach diesen Schemata zeigen,
https://developer.apple.com/documentation/appintents/siri-ai-developer-preview, gelesen 24.12.2026) und gibt nichts zum Teilen
heraus; `TripVoiceSourceTests` hält das fest. Ändert Apple das, wird es neu geprüft, spätestens vor dem App Store.
Der Zähler dazu (`tripVoice.use`) steht oben bei `UserDefaults` und in der Diagnose, die du selbst schickst.

### Datensparsamkeit beim erkannten Text
Die Analyse liest den vollen Text, gespeichert wird nur eine verkleinerte Fassung
(`TextMinimizer`):
- Ausweise, Pässe, Führerscheine und medizinische Dokumente: **kein Text** wird gespeichert,
  nur die Einordnung („Dokument, sensibel“). Sie sind deshalb nicht per Volltext suchbar.
  Auch was die Analyse daraus liest (Datum, Händler oder Absender, Bestell- und Rechnungsnummer,
  Betrag), behält Albumist nicht (`DocumentInfo.classificationOnly`, Prüfung 9.12.2026).
  Erkannt werden sie an Wörtern auf Deutsch und Englisch (z. B. „Arztbrief“, „Diagnose“,
  „Diagnosis“, „Discharge summary“, ICD-Codes); Grenzen in `KNOWN_LIMITATIONS.md`.
  Gelöschter Text wird in den Tabellen der Datenbankdatei mit Nullen überschrieben
  (`secure_delete`), nicht nur als frei markiert. Der Suchindex kann Reste gelöschter Einträge
  halten, bis Albumist ihn verdichtet (nach „Analyse neu aufbauen“ und nach jeder neuen
  Masken-Version); Grenzen in `KNOWN_LIMITATIONS.md`.
- Texte mit einem Geheimnis: ebenfalls **kein Text** (auch kein Betreff), nur die Einordnung
  (Sicherheitsprüfung S-10, 29.11.2026). Gemeint sind Passwörter, Wiederherstellungsschlüssel,
  Backup-Codes und Seed Phrases (auch nur als 12 nummerierte Wörter), PIN, TAN und PUK mit ihrer
  Nummer, Steuer-ID, Sozialversicherungs-, Ausweis-, Pass- und Kontonummern und die BLZ, auf
  Deutsch und Englisch; seit dem 28.12.2026 (Z596) auch Schlüssel für WLAN und Netzwerk, Codes für Tür,
  Safe und Schlüsselkasten, die Kartenprüfnummer und „Passwort“ in vielen anderen Sprachen (Zettel in der
  Ferienwohnung), dazu WLAN-Schlüssel, Wiederherstellungscodes und Geheimzahlen in den Sprachen der Reiseländer, seit dem 30.12.2026 (Z786) auch
  „Code Haustür“, „Digicode“ und „código puerta“. Laborwerte („Blutbild“, „Leukozyten“, „HbA1c“) gelten als medizinisch.
  Texte, die eine ältere Version gespeichert hat, werden nach dem Update einmal nachgeprüft,
  ebenso ihre gelesenen Angaben (Masken-Version 10).
  Albumist erkennt sie an festen Wörtern vor dem Wert; was es dabei nicht erkennt (etwa ein
  Passwort ohne Wort davor), steht in `docs/KNOWN_LIMITATIONS.md`.
- IBANs und gültige Kartennummern (Luhn-Prüfung) werden in allen anderen Texten maskiert.
- „Analyse neu aufbauen“ löscht den gesamten Suchindex.

### Sensible Dokumente in Vorschauen
Fotos von Bankkarten, Kontoauszügen, Ausweisen und medizinischen Dokumenten und von Dokumenten,
deren Text ein Geheimnis nennt (etwa eine Rechnung mit Kontonummer und BLZ), erscheinen nicht als
Vorschau oder Titelbild, **wenn die Analyse sie erkannt hat** (`PreviewRank`, `PreviewPicker`;
iPhone-Test Build 36: der Vorschlag „Häufiger Ort in Musterstadt“ zeigte unter seinen acht
Vorschaufotos eine Bankkarte mit lesbarer Nummer). Was die Analyse nicht erkennen kann, steht in
[KNOWN_LIMITATIONS.md](KNOWN_LIMITATIONS.md) („Vorschauen und Titelbilder“). Im Zweifel wird ein
Bild ausgeblendet. Das gilt für die Vorschaufotos und den Farbschein eines Vorschlags, die
Titelbilder in den Listen (Vorschläge, „Deine ersten Alben“, Alben, „Schon gefunden“, Tage der
Reise-Werkstatt), die Vorschau und den Beleg eines Plans, die Sortier-Show, das Mosaik der
ersten Analyse, „Gerade angesehen“ in den Details der Analyse-Karte, den Farbschein über den
Fotos eines Landes und die Bilder im Reisepass (Kupferstiche, Film-Bühne).
„Deine Zeitreise“ (A195) ist strenger: Sie zeigt nur Reisefotos, auf denen die Bilderkennung des iPhones sicher Landschaft oder
Sehenswürdigkeiten und keine Menschen, Dokumente oder Bildschirme sieht, und lädt dafür nichts aus iCloud.
Damit ein Reise-Film von fast gleichen Fotos nur das beste zeigt, vergleicht das iPhone kurz vor dem Start die kleinen
Vorschauen einiger Fotos (Apples Vision, ohne Netz). Was es dabei ausrechnet, steht nur im Arbeitsspeicher und ist weg, sobald
Albumist beendet wird; der Diagnosebericht nennt nur Anzahl und Dauer.
- **Sensibel** ist ein Foto, dessen Dokument-Einordnung finanziell, Ausweis oder medizinisch
  sagt; in dessen gespeichertem Text eine Kartennummer oder IBAN maskiert wurde oder ein Wort
  einer Bankkarte oder eines Kontoauszugs steht („Visa Debit“, „girocard“, „Kontostand“); dessen Text nach
  einer Kartennummer, einem Ausweis oder einem Zugang nur **aussieht** (eine verlesene Ziffer, ein Ausweis ohne
  lesbare Überschrift, „Code: 4711“; Z596, `TextMinimizer.mayShowSecret`): Der Text bleibt dann durchsuchbar; und
  jedes Foto, das die Bildanalyse für ein Dokument hielt, dessen Text es aber nicht als
  harmloses Dokument erklärt (Text noch nicht gelesen, unlesbar, keine Dokumentart erkannt).
  Ob ein Foto ein Dokument ist, sagt seit dem 24.12.2026 eine gelernte Regel (E30-149, `ContentAnalysis.isPaper`); solange sein
  Text nicht gelesen ist, zählt dazu die alte. Merkmale einer Bankkarte oder eines Reisepasses verbergen ein Foto immer, ebenso
  jede Spur eines Dokuments auf einem Bild, das Apple für nützlich und nicht für sehenswert hält (Z596).
  Liegt das Original nur in iCloud, liest Albumist höchstens die kleine Vorschau. Was dort nicht zu lesen ist, gilt nie als „es steht
  nichts darauf“: Ein solches Foto bleibt verborgen, bis das Original gelesen ist (Z595).
  Ebenso sensibel: jedes Bild, dessen gespeicherter Text leer ist, außer im gelesenen Original stand nachweislich gar nichts darauf
  (E30-149; bei früher gelesenen Fotos sieht Albumist dafür einmal auf der kleinen Vorschau auf dem iPhone nach), auch wenn seine
  Dokument-Einordnung ein gewöhnliches Dokument sagt: Ein Dokument mit einem Geheimnis behält nur
  seine Einordnung (siehe oben), eine Rechnung mit „Kontonummer“ und „BLZ“ bleibt eine Rechnung
  und erscheint trotzdem wie ein Ausweis nie als Vorschau (Entscheidung Fuchs 9.12.2026, E30-41);
  dazu jedes Bildschirmfoto, dessen Text nicht gelesen ist (noch nicht, oder nie, weil das
  Lesen aus ist) und das kein Screenshot-Thema erklärt. **Bildschirmaufnahmen** (Videos) werden
  nie gelesen und sind deshalb immer ausgeblendet (entschieden): ein eingeschalteter Vorschlag
  „Bildschirmaufnahmen“ zeigt „Vorschau ausgeblendet“.
- **Dokument** (ein Bildschirmfoto, dessen gelesener Text es erklärt, oder ein Dokument, das sein
  Text erklärt: Brief, Ticket, Beleg) füllt nur die Plätze, für die es zu wenige gewöhnliche
  Fotos gibt. Ein Rezept-Screenshot (Thema „Rezepte“) zählt als Dokument, auch wenn das Wort
  „Rezept“ ihn zum medizinischen Papier ohne gespeicherten Text machte; ein Bildschirmfoto mit
  Ausweis, Karte, Kontoauszug oder erkannter Dokumentart bleibt sensibel.
- **Noch nicht angesehen**: Fotos, die die Bildanalyse noch nicht angesehen hat, kommen erst nach
  allen angesehenen gewöhnlichen Fotos. Ebenso Fotos, bei denen Apples Prüfung auf Dokumente und
  Belege nicht antwortete (dann kann ein abfotografierter Brief unerkannt sein); sie stehen auch
  nicht unter „Gerade angesehen“ (Z200). Das geteilte Bild des Reisepasses (es verlässt das Gerät)
  zeigt nie ein Foto.
- Entschieden: Gibt es zu wenige andere Fotos, zeigt die Vorschau **weniger Kacheln**, statt mit
  sensiblen Dokumenten aufzufüllen; „+N“ zählt weiter alle Fotos des Vorschlags. Besteht ein
  Vorschlag oder Album nur aus sensiblen Dokumenten, steht statt eines Bildes „Vorschau
  ausgeblendet“ mit dem Symbol für ausgeblendete Fotos; ein Tippen zeigt wie immer alle Fotos.
- Nichts wird aus einem Vorschlag oder Album genommen: Die Fotos bleiben darin und erscheinen
  in der Liste aller Fotos.

## Berechtigungen
- Fotos, Lesen und Schreiben (voll oder ausgewählte Fotos). Lesen für die Vorschläge; Schreiben
  (Alben und Ordner anlegen, Fotos hinzufügen oder aus Alben nehmen) erst, wenn der Nutzer es
  antippt („Anlegen“ für ein neues Album, sonst der Knopf unter der Vorschau), und nur mit vollem
  Zugriff. Ohne Zugriff funktioniert die App nicht. Der Berechtigungstext
  (`NSPhotoLibraryUsageDescription`, Deutsch in `App/project.yml`, Englisch in
  `App/Albumist/Resources/InfoPlist.xcstrings`) nennt beides in einem Satz: aus den Fotos (Lesen) werden Alben (Schreiben).
- Ein Bild zu den Fotos hinzufügen (`NSPhotoLibraryAddUsageDescription`): nur, wenn der Nutzer im Teilen-Blatt des Reisepasses
  „Bild sichern“ antippt, und nur dieses Bild. Beim Teilen eines Fotos bietet Albumist „Bild sichern“ nicht an.
- Keine Standortberechtigung: Orte stammen aus den GPS-Daten der Fotos.
- Keine Berechtigung für Bewegung: Das große Foto der Startseite und der „Zeitreise“ antwortet leicht, wenn du das iPhone kippst (E30-155).
  Dafür liest Albumist die Bewegungssensoren, solange so ein Foto vor dir steht (`PhotoTiltSensor`, die einzige Stelle). iOS fragt dafür
  nicht. Was sie sagen, rückt nur das Foto; es wird nicht gespeichert und nicht weitergegeben. Wie nah die Dinge in dem Foto sind, rechnet
  das iPhone selbst aus, mit demselben Modell wie im Film; auch das wird nicht gespeichert.
- Hintergrundverarbeitung (nachts beim Laden) und Fortsetzen der Analyse im Hintergrund mit
  Fortschritt auf dem Sperrbildschirm (`BGContinuedProcessingTask`, vom Nutzer gestartet).
- Mitteilungen (optional, nach dem Onboarding gefragt): „Analyse fertig“ mit der Zahl der
  Vorschläge und, nur wer es einschaltet, die Erinnerung am Jahrestag einer Reise („Heute vor einem Jahr“, „Da ging deine Reise
  los. Weißt du noch, wohin?“). Beide ohne Fotos, Orte, Reise- oder Albumnamen auf dem Sperrbildschirm. Albumist gibt iOS
  die nächsten Erinnerungen auf dem Gerät selbst, höchstens 30 für ein Jahr, ohne Server: den Text, den Tag und dazu, unsichtbar, die
  Kennung der Reise und ihren ersten Tag, damit ein Tipp sie öffnet. Schaltest du die Erinnerungen aus, sind alle geplanten weg.

- Kalender, lesen (`NSCalendarsFullAccessUsageDescription`), bisher nur in Fuchs' eigenen Builds (E30-203): erst, wenn der Nutzer in den
  Einstellungen „Nächster Termin im Widget“ einschaltet. Das Widget „Sonne“ liest dann die Termine von heute und morgen auf dem iPhone,
  jedes Mal neu, und zeigt den nächsten mit Uhrzeit und Titel. Gespeichert, geändert oder weitergegeben wird keiner; im Diagnosebericht steht
  nur, ob das Lesen erlaubt ist. Ist das iPhone gesperrt, verdeckt iOS den Termin.

## Externe Dienste
- **Apple-Geocoder**: Für Ortsnamen werden einzelne Aufnahmeorte als Koordinaten
  (genau, wie sie im Foto stehen, keine Fotos) und die Sprache der Ortsnamen (`preferredLocale`, die Sprache
  der Albumnamen) an Apples Kartendienst gesendet; wie bei jedem Internetdienst sieht Apple dabei
  die IP-Adresse des Geräts. Gefragt wird je Gegend einmal: während der Analyse, danach bei geöffneter App weiter, bis jede
  Stadt bekannt ist, beim Öffnen von „Dein Zuhause“ und nachts beim Laden (seit 23.12.2026, Z508; dieselben Angaben wie
  vorher, nur früher). Von Anfang an eingeschaltet, ohne Frage beim ersten Start (Entscheidung Fuchs
  21.12.2026, E30-98; ersetzt die Wahl vom 1.12.2026, E30-20): Die Zugriffs-Seite des Onboardings sagt es
  vor „Weiter“ und damit vor der ersten Analyse, und wo es sich ausschalten lässt. Der Schalter „Orte online
  genauer bestimmen“ steht in den Einstellungen unter „Datenschutz“. Wer ihn ausgeschaltet oder früher „Nur
  Länder und Regionen“ gewählt hat, behält das, auch nach einer Wiederherstellung;
  lassen sich die Einstellungen oder ihre Sicherung nicht mehr lesen, zählt die Wahl, soweit sie noch lesbar ist, sonst
  ist der Schalter aus, und die App sagt es. Ausgeschaltet: keine Anfrage mehr; neue Fotos bekommen nur Länder und Regionen
  aus der Offline-Karte, schon gefundene Städte bleiben, bis die Analyse neu aufgebaut wird. Albumist liest den Schalter direkt vor jeder Anfrage, auch nach jeder Wartezeit und vor jeder
  Wiederholung: Ist er aus, geht keine Anfrage mehr hinaus; nur eine, die schon unterwegs war, kann
  noch eine Antwort bringen (Prüfung 9.12.2026; Grenzen in `KNOWN_LIMITATIONS.md`). Namen, die du
  Orten gibst, und Suchbegriffe gehen nie dorthin: Die Suche nach einem selbst benannten Ort liest
  den Namen nur aus dem Suchindex im Speicher des iPhones.
- **Weltkugel („Deine Welt“):** Sie zeichnet das iPhone selbst aus Bildern, die in der App liegen; dafür geht nichts ins Internet.
- **Apples Karte („Deine Welt“):** Sie öffnet sich über den Karten-Knopf der Weltkugel, und beim Vergrößern kommt sie von selbst über die
  Weltkugel, bis auf die Straße (E30-133). Damit sie dann schon da ist, lädt sie die Gegend, die die Kugel gerade zeigt, sobald dort eine
  Reise aus der Nähe zu sehen ist; für die ganze Erde lädt sie nichts (`EarthMap`). Die Karte lädt ihre Kartenbilder von Apple, nur für die
  Ausschnitte, die sie zeigt; dabei sieht Apple diesen Ausschnitt und die IP-Adresse des
  Geräts. Weil die Karte deine Reisen zeigt, liegt dieser Ausschnitt meist um deine Reiseziele:
  Apple erfährt daraus ungefähr die Gegend. Der Reise-Film zeigt auf dieser Karte
  nacheinander die Orte einer Reise; die Ausschnitte des nächsten Flugs lädt er schon verdeckt, unter dem Vorspann
  und während ein Foto den Bildschirm füllt, damit er nicht auf die Karte warten muss (Karte, 2.12.2026). Es sind
  dieselben Ausschnitte, die der Film danach zeigt, nur früher. Dazu lädt er ab dem Vorspann Bilder des Bodens
  für seine Flüge, dieselben Ausschnitte mit etwas Rand (Apples Kartenschnappschüsse), und fragt vor dem Start für eine,
  höchstens zwei Stationen, an denen er landet, Apples Dienst „Umsehen“ (Look Around), ob es dort 3D-Ansichten gibt.
  Dafür schickt er den genauen Aufnahmeort des Fotos, das er
  dort zeigt: nur Koordinaten, nie ein Foto oder einen Namen (Reisefilm-Update; Fuchs 21.12.2026). Liegt der nahe an deinem
  heutigen Zuhause oder zeichnet die Karte das Foto nicht, schickt er stattdessen den Aufnahmeort eines anderen Fotos dieser
  Station oder den Ort der Station. Damit das Licht im Film der Straße folgt und die Kilometer stimmen, fragt er vor dem Start
  Apples Karte nach dem Weg mit dem Auto von Station zu Station, höchstens 24 Fragen je Film. Dafür schickt er Start und Ziel
  jeder Fahrt und bis zu drei Orte dazwischen, an denen du fotografiert hast: nur Koordinaten, nie ein Foto oder einen Namen.
  Nach Fahrten, die an deinem Zuhause oder in seiner Nähe beginnen oder enden, fragt er nie: Nichts, was näher als 7 km an deinem
  heutigen Zuhause, dem zur Zeit einer Reise oder einem früheren liegt, das du eingetragen hast, geht dafür an Apple
  (`FilmRoadAsk.nearHome`, `MapHome.known`, `DrawnPhotos`). Kennt Albumist das heutige oder das am Anfang oder Ende der Reise nicht,
  auch bei „Kein Zuhause“, fragt er nach keinem Weg. Dort und ohne Antwort läuft die Linie gerade (Film, 23.12.2026).
  Wie nah die Dinge in einem Foto sind, damit es im Film ein wenig schwenken kann, rechnet das iPhone selbst aus, mit einem
  Modell, das in der App liegt (`FilmSwingMaker`); dafür geht nichts hinaus, und das Ergebnis wird nicht gespeichert.
  Das Album, das den Film öffnet und schließt (A185), zeichnet das iPhone selbst. Für das Land, das sich aus der Seite hebt, lädt es
  Apples Satellitenbild der Gegend der Reise und bis zu sieben nähere um den Punkt, an dem der Film beginnt (Apples
  Kartenschnappschüsse), dieselbe Gegend, die der Film danach zeigt; wie hoch die Berge sind, steht in der App. Fotos anderer Reisen,
  die im Album liegen, kommen aus der Mediathek auf dem iPhone. Damit sich ein Live Photo auf der Seite bewegt, legt die App seinen
  kurzen Film als Kopie in ihren vorübergehenden Ordner (`tmp`) und entfernt sie sofort danach (spätestens beim nächsten Start);
  das Original bleibt unverändert, und aus iCloud lädt sie dafür nichts (`PhotoMotion`, 23.12.2026).
  Für den Ton des Films (E30-146) hört das iPhone, während der Film läuft, in einige deiner Videos und Live Photos von den Orten der
  Reise hinein und nimmt daraus kurze Stücke mit dem Klang des Ortes (`FilmSoundListener`, `FilmOwnSound`). Das macht Apples
  Klangerkennung auf dem iPhone: Nichts geht hinaus, nichts wird geschrieben oder gespeichert, nichts aus iCloud geladen, und ein
  Stück, in dem sie eine Stimme erkennt, spielt der Film nicht. Das Mikrofon benutzt Albumist nie. Alle anderen Geräusche und die
  Musik liegen in der App.
  Beginnt die Reise zu Hause,
  zeigt er zuerst die Gegend um dein Zuhause, auf etwa 10 km gerundet (`MapHome.gridMeters`, wie das Haus
  auf der Karte). Fotos, Album- und Ortsnamen und die
  Stecknadeln gehen nicht dorthin: Die Stecknadeln, Wege und Zahlen zeichnet das iPhone selbst über
  die Kartenbilder. Die Karte folgt demselben Schalter
  „Orte online genauer bestimmen“: Ausgeschaltet steht unter „Deine Welt“ nur der
  Reisepass, dessen Weltkarte auf dem iPhone liegt (A43, 29.11.2026; E30-109).
- **iCloud-Fotos:** Originale von Screenshots/Dokumenten werden nur mit Zustimmung über
  Apples Fotosystem geladen. Zustimmung und WLAN prüft Albumist direkt vor jedem Laden, auch nach
  einer Pause, weil das iPhone warm ist; ein Laden, das schon läuft, bricht es nicht ab (Prüfung
  9.12.2026).
- **App Store (StoreKit):** einmaliger Kauf, abgewickelt von Apple.

## Datenschutzentscheidungen
Gesichtsgruppen sind besondere personenbezogene Daten (DSGVO Art. 9) und werden nur nach
ausdrücklichem Einschalten verarbeitet (noch nicht verfügbar). Ausgeblendete Fotos sind
standardmäßig ausgeschlossen. Sensible Dokumente werden nicht automatisch vorgeschlagen.
Datenschutz-Manifest: `App/Albumist/Resources/PrivacyInfo.xcprivacy` (keine erhobenen Daten).

## Teilen
Was du teilst oder per Kurzbefehl abrufst, geht nur dorthin, wohin du es schickst, und nur, wenn du
es auslöst. Albumist selbst schickt nichts davon an den Entwickler; bei ihm kommt nur an, was du ihm
selbst schickst, etwa die Diagnose (Prüfbefund V-05, 1.12.2026). Diese Wege gibt es:
- **Eine Seite des Reisepasses als Bild:** wird auf dem Gerät gezeichnet und über das iOS-Teilen-Menü
  weitergegeben. Es enthält Ländernamen, Stempel mit Monat und Jahr und Zahlen, keine Ortsnamen, keine Fotos und nicht dein
  Zuhause; vor dem Teilen siehst du genau dieses Bild. Es hat keine EXIF- oder GPS-Daten und kein Kartenbild von Apple.
- **Eine Reise als Bild** („Als Bild teilen“ auf der Seite einer Reise, „Bild teilen“ am Ende ihres Films; A68, E30-135): wird auf dem
  Gerät gezeichnet, ohne Internet, und über das iOS-Teilen-Menü weitergegeben. Es zeigt den Namen der Reise, Land und Monat, Tage,
  Orte und Fotos als Zahlen, den Weg als Linie zwischen Städten mit ihren Namen (bei einer Reise in eine Stadt den Umriss des Landes)
  und auf Wunsch ein Foto, das du aussuchst. Nie darauf: dein Zuhause, etwas in dessen Nähe, Namen von Hotels oder Sehenswürdigkeiten
  und ein Kartenbild von Apple. Zu einer Reise nahe an deinem Zuhause gibt es kein Bild. Vor dem Teilen siehst du genau dieses Bild.
  Solange Albumist kein Zuhause sicher erkennt, gilt das alles für den Ort, nach dem „Dein Zuhause?“ fragt.
  Die Datei wird neu gezeichnet: Sie sagt nichts über Ort, Zeit oder Kamera des Fotos. Bildschirmfotos, Dokumente und Ausweise bietet
  Albumist dafür nicht an, und es lädt für das Bild nichts aus iCloud. Die Diagnose nennt vom letzten geteilten Bild nur Zahlen
  (Zahl der Orte, Größe, Dauer), keinen Namen.
- **„Liste teilen“** (Beleg einer Änderung): Zahlen und die Namen der angelegten oder ergänzten Alben, keine Fotos.
- **Ein Foto** in der Fotoansicht: Albumist gibt die Datei weiter, wie Fotos sie teilt (die
  bearbeitete Fassung, sonst das Original), mit ihren Aufnahmedaten (EXIF), auch dem Aufnahmeort,
  wenn das Foto einen hat. Dafür legt die App kurz eine Kopie in ihrem eigenen vorübergehenden
  Ordner (`tmp`) an und entfernt sie danach wieder (spätestens beim nächsten Start); das Original
  in der Mediathek bleibt unverändert. Das Foto geht nur an das Ziel, das du im Teilen-Menü
  wählst (Sicherheitsprüfung K1, 30.11.2026).
- **Kurzbefehl „Offene Vorschläge“** (auch über Siri): gibt die Titel und Fotozahlen der offenen
  Vorschläge an die App Kurzbefehle weiter, ohne dass Albumist sich öffnet; von dort gehen sie
  dorthin, wohin dein Kurzbefehl sie schickt.
- **Kurzbefehle für Reisen und Filme** (auch über Siri): In der App Kurzbefehle wählst du eine Reise nach Name, Zeit und Fotozahl
  aus. Sie öffnen die Reise oder ihren Film in Albumist und geben nichts weiter.
- **Diagnose:** siehe „Sicherheitsprüfung“ unten; du siehst den Text vor dem Senden.

## Sicherheitsprüfung (14.11.2026)
| Bereich | Ergebnis |
|---|---|
| Netzwerk | Kein eigener Netzwerkcode (`URLSession` o. ä. kommt nicht vor). Nur Apple-Dienste: Geocoder, die Kartenbilder der Karte „Deine Welt“ und ihres Reise-Films und dessen Fragen nach „Umsehen“ und den Wegen mit dem Auto (alles mit einem Schalter abschaltbar), iCloud-Fotos (Zustimmung), StoreKit. |
| Diagnose | Nur auf Wunsch über das Teilen-Menü: App- und iOS-Version, Gerätemodell, Fotozugriff, Zahlen und Zustände der letzten Pläne mit Fehlercodes, Akkuverbrauch der Analyse (Akkustände, Fotoanzahl, Dauer, Wärme), Fotos pro Minute bei offener App und im Hintergrund je Build, Zahlen der letzten Analyse (angesehene Fotos, gelesene Texte, offene Ortsnamen, bei wie vielen Fotos Apples Prüfung auf Dokumente nicht antwortete), MetricKit-Zahlen (CPU-/GPU-Zeit, Hänger, Beendigungen, höchster Speicherbedarf, Dauer der App-Starts, Art eines Absturzes, ab iOS 27 auch, ob iOS die App wegen zu viel Speicher beendet hat und was sie gerade tat, nur als festes Wort wie „film“ oder „analysis“; die MetricKit-Zahlen gibt iOS der App auf dem Gerät, Albumist sendet nichts) und wie der letzte Reise-Film lief (Zahl der Stationen, Bilder pro Sekunde, Ruckler, Wartezeiten auf die Karte, wie lange die sichtbare Karte noch lud oder zeichnete, wie oft das Laden der Karte scheiterte, wie weit ein Ort beim Ankommen neben der Bildmitte lag und wie weit ein Foto in einem Bild höchstens sprang (in Bildpunkten), Zahl der Fotos, wie viele davon schwenkten und wie lange das Ausrechnen dauerte, Stromsparmodus und Wärme des iPhones; nur beim neuen Film hinter dem Test-Schalter zusätzlich welcher Film und welche Karte, an wie vielen Orten zwei Fotos standen und der höchste Speicherbedarf in MB, E30-42; `FilmMeasurement`), wie das große Foto auf das Kippen antwortete (wie viele Fotos Tiefe hatten oder warum nicht, wie lange das Ausrechnen dauerte, Sekunden, Bilder pro Sekunde und wie oft es von selbst anhielt; nichts von dem, was die Sensoren sagten; `PhotoTiltMeasurement`) und zum Kauf, ob die Vollversion gekauft ist (oder noch nicht gelesen), wie viele Gratis-Filme auf diesem iPhone verbraucht und wie viele insgesamt gezählt sind, ob die Kennung dieses iPhones für die Gratis-Filme gelesen wurde (nur ja oder nein), wie viele Gratis-Alben verbraucht sind, ob einer der beiden gespeicherten Zähler beschädigt ist oder sich gerade nicht prüfen lässt, und wie die zwei gespeicherten Kopien beider Zähler (in der App und im Schlüsselbund) beim Lesen aussahen, nur als Zustand wie „ok“, „fehlt“, „nicht zugänglich“ oder „beschädigt“ (`Purchases.diagnosticLine`). Dazu der Selbsttest (A157, E30-106 Punkt 9): je Prüfung nur ihre Art, wie oft sie anschlug (auch in bis zu fünf Builds davor) oder warum sie nicht lief, die Zahl der geprüften Fotos, die Dauer und zu jeder Art, die anschlug, ein fest eingebautes, erfundenes Beispiel, für alle gleich und nie aus deiner Mediathek (`SelfCheckRecord.reportLines`). Keine Fotos, Album- oder Ortsnamen, keine Foto-Kennungen. |
| Speicherung | Datenbank verschlüsselt (Dateischutz), nicht im Backup, keine Bildkopien, sensible Texte nicht gespeichert, Kontonummern maskiert. Nur die Entscheidungen liegen als kleine Kopie im Geräte-Backup. |
| SQL | Nur gebundene Parameter, keine zusammengesetzten SQL-Texte aus Nutzereingaben. |
| Käufe | Nur von Apple signierte Transaktionen (`.verified`) schalten frei; Test-Freischaltung existiert nur in Debug-Builds. |
| Fotos | Geschlossene Operationsmenge: Alben/Ordner anlegen, ergänzen, umbenennen, verschieben; Mitgliedschaften entfernen; beim Rückgängigmachen die eigenen Alben löschen. Kein Code verändert Medien. Medien angelegt und gelöscht werden nur die eigenen Beispielfotos (`SamplePhotos`, auf Wunsch, Löschen mit der iOS-Abfrage); die allgemeine Schreib-Schnittstelle (`PhotoKitLibrary`) kann keine Medien löschen. |
| Protokolle | Keine Logausgaben mit Fotodaten oder Texten. |
| Demo-Mediathek | Nur im Simulator enthalten (`#if targetEnvironment(simulator)`), nie in App-Store-Builds. |
| Datenschutz-Manifest | Keine erhobenen Daten, kein Tracking; begründete API-Nutzung: UserDefaults (CA92.1), Dateizeitstempel (C617.1: Änderungsdatum der eigenen Entscheidungs-Kopie `decisions.json` im App-Container), Systemstartzeit (35F9.1: Zeitmessung zwischen zwei Bildschirmen in der App). |
