# Analyse und Bilderkennung

## Verwendete Modelle
Die Analyse der Fotos nutzt ausschließlich Apples Vision-Framework auf dem Gerät (Lizenz: Teil des iOS SDK). Für die Bewegung
einzelner Fotos im Film und auf der Startseite kommt ein weiteres Modell dazu, das nur die Entfernung im Bild schätzt und ebenfalls
auf dem Gerät läuft: Depth Anything V2 in Apples Core-ML-Fassung (`App/Models/`, Lizenz liegt daneben). Es entscheidet nie, was in
ein Album kommt. Aus Vision kommen:
- `ClassifyImageRequest` – Bildklassifikation (1303 Begriffe, gezählt im iOS-26-Simulator; dass jeder verwendete Begriff
  auch unter iOS 27 existiert, prüft der Test `taxonomyUsesKnownIdentifiers` auf dem Simulator der Bau-Strecke)
- `RecognizeTextRequest` – Texterkennung (Deutsch, Englisch, Genauigkeitsstufe „accurate“)
- `DetectBarcodesRequest` – QR- und Barcodes auf Tickets und Belegen
- `CalculateImageAestheticsScoresRequest` – wie gut ein Foto als Foto ist (−1 bis 1) und ob es ein Gebrauchsbild ist
- `GenerateImageFeaturePrintRequest` – ein Foto als Zahlenreihe, nur um fast gleiche Fotos eines Films zu erkennen (unten)
Optional, nur wenn das Gerät Apple Intelligence hat und es eingeschaltet ist:
- `FoundationModels` (`SystemLanguageModel`, auf dem Gerät) für zwei Zusatzfunktionen:
  Suche in ganzen Sätzen (Satz → Suchbegriffe, danach die normale Suche) und
  Namensvorschläge für Reisealben (nur auf Knopfdruck, Nutzer übernimmt oder nicht).
  Ohne Apple Intelligence verhält sich die App genauso, nur ohne diese Extras.
Kein eigenes Modell, kein Training, kein Netzwerkzugriff für die Analyse.

## Analyseverfahren
- Klassifikation läuft auf der **lokalen Vorschau** (ca. 512 px), die Fotos auch bei
  „iPhone-Speicher optimieren“ immer auf dem Gerät hat.
- Texterkennung nur für Screenshots und dokumentähnliche Bilder; dafür wird das Original
  verwendet, aus iCloud nur mit Zustimmung und im WLAN. Videos werden nie geladen.
- Beim Lesen merkt sich Albumist, ob gar nichts auf dem Bild stand, weder Text noch Code (`TextResult.nothingOnIt`, E30-149), aber nur
  vom Original: Auf der kleinen Vorschau ist feine Schrift nicht zu lesen, und eine gescheiterte Suche nach Codes sagt nichts (Z595). Bei
  Ergebnissen von vorher fehlt das. Darum sieht der Text-Schritt jedes betroffene Foto **einmal** nach, nur auf der kleinen Vorschau,
  nie im Original und nie aus iCloud (`AnalysisPipeline.lookAgain`). Betroffen sind Fotos mit leerem Text ohne Dokument-Einordnung, die
  die gelernte Regel nicht mehr für ein Papier hält, geschätzt 50 von 1.000 Fotos.
- Ergebnisse werden versioniert gespeichert (`contentVersion`, `textVersion`).
- Bildlabels werden nur berechnet, solange „Themen“ oder „Dokumente“ an ist. Die Datenbank
  merkt sich je Foto, ob es Labels hat (`labels_version`, `labelsVersion`). Wird einer der
  Bereiche später eingeschaltet, holt der nächste Lauf im Schritt „Bildinhalte“ für genau die
  Fotos ohne Labels nur die Labels nach (`ContentAnalysisRequest.labelsOnly`, ins frühere
  Ergebnis übernommen); Fotos, die sich dadurch als Dokument zeigen, werden danach erstmals
  gelesen. Ausschalten löscht keine Labels.

## Kategorien
Die Taxonomie (`ImageTaxonomy` in `ContentClassifiers.swift`) ordnet Vision-Begriffe rund
40 Themen zu (Fahrzeuge, Tiere, Essen, Natur, Sport, Wohnen, Beruf, Weiteres) mit
Ober- und Unterkategorien. Alle verwendeten Begriffe wurden gegen die tatsächlich
unterstützte Liste geprüft (App-Test `taxonomyUsesKnownIdentifiers`).
**Gelernte Regel für 16 Motive** (`AlbumRule`, A183, E30-149, 24.12.2026): Meer, Berge, Wald, Sonnenuntergänge, Sehenswürdigkeiten,
Architektur, Gerichte, Boote, Flugzeuge, Züge, Hunde, Katzen, Pferde, Autos, Motorräder und Fahrräder. Bis dahin zählte nur das eigene
Merkmal des Motivs ab 0,8. Jetzt wiegt die Regel alle Merkmale, die Vision einem Foto gibt: Jedes zählt mit
m(p) = ln((p + 0,01) / 0,01) / ln(101) mal seinem Gewicht, dazu das höchste der eigenen Merkmale; über der Schwelle gehört das Foto zum
Motiv. Kein eigenes Modell und kein neuer Blick auf ein Foto: Es sind die Merkmale, die Albumist schon gespeichert hat. Gewichte und
Schwellen (`AlbumRuleTable`) sind im Research-Repo an echten Fotos gelernt und dort einmal an anderen geprüft worden: Von 100 passenden
Reisefotos findet Albumist 54 statt 16, und wie vorher sind etwa 3 von 100 Fotos in den Alben falsch. Die Tabelle wird nie von Hand
geändert. Alle übrigen Kategorien, auch Seen, Kunst, Vögel und Blumen, gehen weiter nach ihren eigenen Merkmalen.

Entschieden wird an einer Stelle (`ImageTaxonomy.categories(from:)`), darum stimmen Alben, Suche und Übersicht überein:
- Sagt die Regel ja, ist das Foto „wahrscheinlich“ vom Motiv, auch ohne dessen eigenes Merkmal.
- Sagt sie nein, gilt das eigene Merkmal wie bisher, aber höchstens als „möglich“: Die Suche findet das Foto weiter, ein Album
  schlägt es nicht mehr vor. Was schon in einem Album liegt, bleibt dort.

Vorgeschlagen werden höchstens acht Motive, die größten zuerst. Ein Motiv, dessen Album Albumist schon angelegt hat oder das der Nutzer
gewählt hat, behält seinen Platz, solange es genug Fotos hat; bei mehr als acht solchen Motiven stehen alle da, und kein neues kommt dazu.
Ein Motiv über der Mindestzahl, das nicht gezeigt wird, zählt nur für den Ring: Ein eigenes Album davon behält seine Fotos als sortiert
(`Suggestions.withheld`). Der Diagnosebericht zählt je Motiv die Fotos nach der neuen Regel, nach
der alten und nach beiden (`AlbumRuleReport`).

**Titelbilder und Film** (`ContentAnalysis.isPaper`, E30-149): Belege, Dokumente und Schilder sind kein Titelbild und nicht im Film.
Bis dahin reichte dafür Visions Kennzeichen für Gebrauchsbilder; so fehlten 60 von 1.000 guten Reisefotos, mit der gelernten Regel 24.
Ein Papier ist ein Foto, wenn eins davon gilt:
- Die Regel (Block `papers` der Tabelle) sagt es. Sie wiegt alle Merkmale, das Kennzeichen und Visions Bewertung der Schönheit.
- `document`, `receipt`, `printed_page`, `envelope` oder `ticket` ab 0,5, oder `credit_card`, `passport` oder `checkbook` überhaupt.
- Eins der fünf ersten Merkmale überhaupt (gespeichert ab 0,1) auf einem Bild mit Visions Kennzeichen für Gebrauchsbilder (Z596): eine
  Bankkarte auf dem Schreibtisch mit `document` 0,15. Gemessen an 2.998 freien Reisefotos: 3 gute Fotos mehr verborgen, 1 von 1.000.
- Es galt bisher als Dokument (`isDocumentLike`), und sein Text ist noch nicht gelesen.
- Der Regel fehlt etwas (das Kennzeichen, die Bewertung oder jedes Merkmal): Dann gilt `isDocumentLike` wie bisher.

Welche Fotos gelesen werden, entscheidet weiter `isDocumentLike`; Dokumente-Alben und „Gerade angesehen“ ändern sich nicht. Ein leerer
Text verbirgt ein Foto nur noch, wenn darauf etwas stand (Ausweis, Passwort) oder niemand weiß, ob etwas darauf stand (`PreviewRank`).
„Es stand nichts darauf“ sagt nur das gelesene Original: Liegt es allein in iCloud, bleibt das Foto verborgen (`readsOriginal`, Z595).
Ein Text, der nach einer Karte, einem Ausweis oder einem Zugang nur aussieht, verbirgt das Foto ebenso (`TextMinimizer.mayShowSecret`, Z596).
Der Diagnosebericht zählt die Papiere jetzt und vorher, die wieder erscheinen, und die, bei denen noch nicht nachgesehen wurde.

Screenshots werden über erkannten Text in Bestellungen, Tickets, Rezepte, Chats usw.
eingeteilt; Dokumente in Rechnungen, Verträge, Kassenbons u. a. Sensible Dokumente
(Ausweis, Gesundheit, Bank) erscheinen nur, wenn der Nutzer das einschaltet.

## Zuverlässigkeit
Konfidenz ≥ 0,8 → wahrscheinlich, ≥ 0,55 → möglich, darunter unsicher (pro Kategorie
mindestens 0,35); bei den 16 Motiven der gelernten Regel entscheidet diese über „wahrscheinlich“. Themenalben entstehen standardmäßig erst ab 15 Fotos mit Stufe
„wahrscheinlich“. Reisen und Orte beruhen auf GPS und gelten als sicher bzw. wahrscheinlich;
Fotos ohne GPS werden nur zeitlich zugeordnet und als „nur vorgeschlagen“ markiert.

Für die Suche zählt ein Vision-Begriff ab Konfidenz 0,5 (`LabelKeywords`). Begriffe für das,
was hinter fast jedem Foto im Freien liegt (Himmel: `sky`, `blue_sky`, `cloudy`, `sky_other`),
zählen erst ab 0,9 und nur, wenn Visions eigene Eichung sie für sicher hält: „Himmel“ findet
Fotos, auf denen der Himmel das Motiv ist, nicht jedes Foto mit einem Streifen Himmel
(I-07, 2.12.2026). Der Wert 0,9 ist geschätzt und noch nicht an echten Fotos gemessen.
Titelbilder zeigen ein Foto, das Vision schlecht bewertet (Ästhetik-Wert unter 0: dunkel,
unscharf), nur, wenn kein besseres da ist; ein Favorit des Nutzers gilt nie als schlecht.

**Nicht herzeigbar** (`PreviewRank.unfit`, E30-117) ist ein Foto mit einem Ästhetik-Wert unter −0,5, das kein Favorit ist:
verwackelt, schwarz, aus Versehen ausgelöst. Es ist nie Titelbild und kommt nie in den Film; gibt es an einem Halt oder in
einem Album nichts anderes, erscheint das beste davon (`TripPhotos.showsUnfitAlone`). Die Grenze ist an echten Fotos gemessen
(A180, 23.12.2026).

**Titelbild** (`BeautifulCovers`, E30-132) einer Reise ist ein Favorit, sonst das Foto mit dem höchsten Ästhetik-Wert,
verglichen in Zehnteln (`CoverLook.step`); bei gleichem Zehntel das zuerst aufgenommene, damit es ruhig bleibt, während
Fotos dazukommen. Ein Foto ohne Wert zählt als mittel (0). An letzter Stelle der vier Versuche steht das neueste gute Foto,
weil es am ehesten in voller Größe auf dem iPhone liegt. Vorschläge, die keine Reise sind, losen unter ihren zwölf besten,
ohne die Titelbilder der Reisen darin. Gemessen an 300 echten freien Reisen mit 3.958 Fotos (23.12.2026): Der mittlere Wert
des Titelbilds steigt von 0,45 (ausgelost) auf 0,68, Titelbilder unter 0 sinken von 6,3 % auf 0,3 %; beim Wachsen auf 1.000
Fotos wechselt es im Mittel 3,0-mal (ausgelost 6,5-mal, immer das neueste 999-mal). Nebeneinander ohne Kennzeichnung
angesehen war es bei 27 von 40 Reisen besser, bei 5 schlechter.

**Fast gleich** (`AlikePhotos`, E30-117) sind zwei Fotos, die höchstens 180 s auseinander liegen und deren Feature-Prints
höchstens 0,40 voneinander entfernt sind. Gemessen an 300 echten Reisen findet das etwa die Hälfte der Paare, die ein Mensch
gleich nennt, und liegt bei 3 von 82 falsch; eine höhere Grenze bringt mehr falsche als richtige dazu. Verglichen wird erst
kurz vor dem Film, höchstens 120 Fotos und höchstens eine Sekunde lang; die Zahlenreihen bleiben nur im Arbeitsspeicher.

## Trainings- bzw. Beispielstrategie
Kein Training. Die Logik wird mit synthetischen Bibliotheken getestet (`AlbumistTestSupport`).
Für spätere Tests mit echten Bildern werden nur frei lizenzierte Bilder (CC0/gemeinfrei)
mit Lizenzliste verwendet.

## Bekannte Grenzen
Klassifikation erkennt Begriffe, keine Bedeutung (ein Spielzeugauto ist auch „Auto“).
Die Vorschau kann bei kleinen Motiven zu grob sein. Gesichter und Haustier-Identitäten sind
noch nicht umgesetzt. Siehe `KNOWN_LIMITATIONS.md`.
