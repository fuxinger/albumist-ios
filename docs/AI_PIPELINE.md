# Analyse und Bilderkennung

## Verwendete Modelle
Ausschließlich Apples Vision-Framework auf dem Gerät (Lizenz: Teil des iOS SDK):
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
Screenshots werden über erkannten Text in Bestellungen, Tickets, Rezepte, Chats usw.
eingeteilt; Dokumente in Rechnungen, Verträge, Kassenbons u. a. Sensible Dokumente
(Ausweis, Gesundheit, Bank) erscheinen nur, wenn der Nutzer das einschaltet.

## Zuverlässigkeit
Konfidenz ≥ 0,8 → wahrscheinlich, ≥ 0,55 → möglich, darunter unsicher (pro Kategorie
mindestens 0,35). Themenalben entstehen standardmäßig erst ab 15 Fotos mit Stufe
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
