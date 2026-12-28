# Abgleich mit vorhandenen Alben

Quelle: `Sources/AlbumistCore/Matching/AlbumMatcher.swift`, Tests: `Tests/AlbumistCoreTests/MatchingTests.swift`.

## Verfahren
Für jeden Vorschlag P wird jedes vorhandene Album A über die **Inhalte** verglichen. Ein
invertierter Index (Foto → Alben) macht das auch bei großen Mediatheken in einem Durchgang
möglich. Der Name entscheidet in einem Fall allein: Ein bearbeitbares Album des Nutzers mit
genau dem Namen des Vorschlags ist dessen Album, sobald es mindestens ein Foto davon enthält („Gleicher Name
gewinnt“, siehe „Ein Album pro Lauf für einen Vorschlag“), außer ein anderes Album enthält den Vorschlag schon ganz.
Sonst dienen Namen als Gleichstand-Entscheider, zum Erkennen von Teilen („Italien 2019“) und
von Namenskonflikten.

## Metriken
| Metrik | Formel | Bedeutung |
|---|---|---|
| Abdeckung | \|P∩A\| / \|P\| | Wie viel des Vorschlags ist schon im Album |
| Reinheit | \|P∩A\| / \|A\| | Wie viel des Albums gehört zum Vorschlag |
| Jaccard | \|P∩A\| / \|P∪A\| | Gesamtähnlichkeit |
| fehlend | \|P \ A\| | Fotos, die ergänzt würden |
| zusätzlich | \|A \ P\| | Fotos im Album, die bleiben, aber nicht dazugehören |

## Schwellen (Standard)
Kandidat ab Reinheit ≥ 0,5 und mindestens 3 gemeinsamen Fotos. Ein Album, das den Vorschlag
zwar enthält (Abdeckung ≥ 0,5), aber zum größten Teil aus anderen Fotos besteht (Reinheit
< 0,5, z. B. „iPhone-Export“ mit einer ganzen Reise, „Familie“ mit den Hundefotos, „Italien“
mit der Stadt Rom), ist **kein** Kandidat: Es wird nur unter „Anpassen“ angeboten.
**Vollständig**: Abdeckung ≥ 0,98 und Reinheit ≥ 0,9. **Ergänzbar**: Reinheit ≥ 0,8 und
Abdeckung ≥ 0,25; bei Sammlungen (alles außer Reisen und Zeiträumen) zusätzlich: Der
Albumname sagt, dass es diese Sammlung ist, oder das Album hat schon ≥ 80 % davon (siehe
„Sammlungen“). Sonst nur „Ähnliches Album gefunden“. **Größere Sammlung**: ≥ 20 % des Albums gehören zu Geschwister-Vorschlägen
derselben Familie (z. B. ein Album „Italien“ über mehrere Italienreisen). Liegen zwei Kandidaten
weniger als 0,15 Punkte auseinander, gilt „mehrere passende Alben“.

## Status
| Status | Empfohlene Aktion |
|---|---|
| Schon vollständig vorhanden | Album so lassen (zählt als sortiert) |
| Vorhandenes Album wird ergänzt | fehlende Fotos hinzufügen |
| Ähnliches Album gefunden (passt vermutlich) | **neues Album**; das vorhandene bleibt unverändert und wird unter „Anpassen“ angeboten; zählt nicht als sortiert, nicht in „Deine ersten Alben“ |
| Mehrere passende Alben | Nutzer wählt unter „Anpassen“ |
| Gleicher Name, anderer Inhalt | das Album des Namens enthält kein Foto des Vorschlags oder kommt nicht in Frage (nicht bearbeitbar, vom Nutzer unter „Anpassen“ abgelehnt, Album eines anderen Vorschlags): neues Album mit dem Zeitraum im Namen (siehe „Neues Album neben einem gleichnamigen“). Sonst wird das Album des Namens ergänzt |
| Neues Album | anlegen im Ordner unter dem Hauptordner |
| Nicht eindeutig | Nutzer entscheidet |
| Album nicht bearbeitbar | (z. B. geteiltes Album) neues Album |

Grundsatz (Prüfung 16.11.2026): Albumist ändert ein Album des Nutzers nur, wenn der Abgleich
sicher ist („wird ergänzt“). „Passt vermutlich“ ändert nie etwas von selbst und zählt im Ring
nicht als sortiert. Unklar heißt nicht erledigt.

**Was als sortiert zählt** (Ring, „davon in deinen Alben“, Bereichsübersicht, alle über
`AlbumMatcher.sortingAlbums`): das Album bei „schon vollständig“ und „wird ergänzt“. Bei
„Mehrere passende Alben“ nur Alben, die zu ≥ 80 % aus dem Vorschlag bestehen (das beste und
die gleich guten). „Ähnliches Album gefunden“ und nicht bearbeitbare Alben zählen nie.

**„Deine ersten Alben“ und „Empfohlene auswählen“** nehmen dieselben Vorschläge
(`ProposalDecision.isSafeToAcceptUnseen`): mindestens wahrscheinlich, nicht persönlich, kein
Name nötig, klare Aktion, kein „Ähnliches Album gefunden“.

**Albumists eigenes Album** für einen Vorschlag bleibt dessen Album, auch wenn der Vorschlag
stark wächst („2026“ im Januar angelegt): Es wird ergänzt, nie ein zweites angelegt.

**Gespeicherte Ergebnisse** tragen die Version der Regeln (`AlbumMatcher.version`). Sind sie
älter, gleicht die App beim Start einmal neu ab. Eine ausgewählte, noch nicht ausgeführte
Entscheidung, die ein Album ergänzen würde, das nach den neuen Regeln nicht mehr sicher passt
(z. B. „ergänzen“ aus „Deine ersten Alben“ auf jetzt nur „Ähnliches Album gefunden“), ist danach
wieder offen. Die Übersicht sagt es: „N Vorschläge neu geprüft: bitte noch einmal ansehen“.
Wieder offen ist auch, was gegen „Gleicher Name gewinnt“ geht, einmal beim ersten Abgleich
nach Ergebnissen älter als Version 5 (zweite Prüfung 19.11.2026; nie bei späteren Versionen,
dann ist es die Wahl des Nutzers unter dieser Regel): ein neues Album für einen Vorschlag, der jetzt das Album seines Namens ergänzt
(sonst gäbe es ein zweites „Italien“; nicht, wenn der Nutzer dem neuen Album einen anderen
Namen gegeben hat), und eine Entscheidung über ein Album des Nutzers, das jetzt dem Vorschlag
seines Namens gehört (die Reise „Italien · Mai 2019“, die „Italien“ behalten oder ergänzen
sollte). Diese zählen nicht für den Hinweis in der Übersicht, dessen Text („nur noch, wenn
sie sicher passen“) einen anderen Grund nennt.
Seit Version 8 (E30-90 Punkt 16) ist auch „ergänzen“ wieder offen, wenn das gleichnamige Album kein Foto des Vorschlags
enthält, auch wenn der Nutzer es selbst gewählt hatte (gespeichert ist nicht, von wem die Wahl kam); er wählt es dann
unter „Anpassen“ noch einmal.
Ausgeführte und angefangene Pläne bleiben unberührt. Neue Ergebnisse mit Versionsstempel,
die wieder geöffneten Entscheidungen und die Zahl für die Übersicht werden in einem Schritt
gespeichert: Endet die App mittendrin, ist nichts gespeichert, und der nächste Start
wiederholt es.

## Konfliktstrategien
- Fotos, die der Nutzer selbst aus einem Album entfernt hat, werden nie wieder hinzugefügt.
- Vor der Ausführung werden Fingerabdrücke aller betroffenen Alben verglichen; hat sich ein
  Album seit der Vorschau geändert, wird der Plan blockiert und neu vorgeschlagen.
- Doppelte neue Titel im selben Ordner blockieren; ein fremdes Album mit gleichem Titel im
  Zielordner ist nur ein Hinweis.
- Zusammenführen ähnlicher Alben ergänzt das größte Album; die anderen bleiben bestehen.

## Sonderfälle
Smart-Alben (Favoriten, Screenshots …) werden nicht als Ziel verwendet. Geteilte und
synchronisierte Alben sind nur lesbar. Ausgeblendete Fotos zählen nur mit Zustimmung.

### Sammlungen: Name oder Menge (Zweitprüfung 16.11.2026)
Eine Sammlung (Land, Ort, Jahr, Monat, Kategorie, Medientyp …) ergänzt ein Album des Nutzers,
das nur einen Teil von ihr enthält, nur wenn
- der Albumname nichts sagt, was nicht auch im Namen des Vorschlags steht („Italien“ für
  Italien, „2019“ für 2019, „Winter 2025/2026“ für „Winter 2025/26“), oder er ein Wort mit
  ihm teilt, das kein Datum ist („Unsere Hunde“ für Hunde, „Urlaub in Italien“ für Italien),
- oder das Album schon ≥ 80 % der Sammlung enthält.
Sonst ist es nur „Ähnliches Album gefunden“: Das Jahr 2019 ergänzt nicht „Italien 2019“ mit
Fotos von zu Hause, die Kategorie Hunde nicht „Bello“ mit allen anderen Hunden, der Monat
Mai 2024 nicht „Italien, Mai 2024“. Monate, Jahreszeiten und Zahlen zählen als Datum.

### Teil-Alben bei Ländern und Orten
Ein kleineres Album mit anderem Namen ist bei einer Orts-Sammlung ein Teil, nicht das
Album: „Rom · 2024“ enthält nur Italien-Fotos, ist aber Rom. Albumist schlägt nie vor, es
mit Fotos aus ganz Italien zu ergänzen. Ergänzt wird nur ein Album, das ein Wort mit dem
Ort teilt („Urlaub in Italien“). Ein Album, das schon den ganzen Ort enthält, zählt weiter
als vollständig. Unter „Anpassen“ kann man ein Teil-Album trotzdem wählen.

**Eine Reise** (BEFUNDE #3): Liegen alle Fotos eines Albums in einer einzigen erkannten Reise
(auch einer, die zu klein für einen eigenen Vorschlag ist), und hat diese Reise weniger als
80 % der Fotos des Orts, ist das Album diese Reise, ein Teil – auch ohne Jahr im Namen
(„Urlaub in Italien“). Hat man das Land nur auf dieser Reise besucht, bleibt es sein Album.
**Ausnahme:** Ein Album, das nur nach dem Ort heißt („Italien“, nach der ersten Reise
angelegt), bleibt das Album des Orts wie ohne Reisen. Die Reise wird pro Album nur einmal je
Abgleich bestimmt.

**Jahr im Namen** (Prüfung 16.11.2026, A2/A9): Steht im Albumnamen ein Jahr, das nicht im
Namen des Vorschlags steht („Italien 2019“, „Italien '19“, „Urlaub2019“, Albumists eigenes
„Italien · Mai 2024“; „2025/26“ nennt 2025 und 2026), ist das
Album eine Reise bzw. ein Teil. Keine Sammlung (Land, Ort, Kategorie, Medientyp …) ergänzt es
mit Fotos anderer Jahre. Reisen und Zeiträume sind selbst begrenzt und davon nicht betroffen.

### Alben anderer Vorschläge
Ein Album, das Albumist für einen anderen Vorschlag angelegt oder ergänzt hat (laut den
Aufzeichnungen zu verwalteten Alben), wird nie mit fremden Fotos ergänzt und nicht
angeboten. Es zählt nur, wenn es schon genau diesen Vorschlag enthält (ein Land, das man
auf einer einzigen Reise besucht hat).

### Ein Album pro Lauf für einen Vorschlag (Prüfung 16.11.2026, A5/A10)
In einem Abgleich ändert Albumist ein Album des Nutzers für höchstens einen Vorschlag:
- **Gleicher Name gewinnt** (Entscheidung Fuchs 16.11.2026): Heißt das Album genau wie ein
  Vorschlag (ohne Groß-/Kleinschreibung und Akzente, z. B. „Italien“ für das Land Italien),
  gehört es ihm – auch wenn eine Reise im selben Lauf
  es ergänzen will oder schon ganz darin steckt, und auch gegenüber zurückgestellten
  Vorschlägen. Das Land ergänzt dann „Italien“ (in der Vorschau unter „Ergänzt“, rückgängig
  zu machen); die Reise „Italien · Mai 2019“ bekommt ein eigenes Album und sieht „Italien“
  nur unter „Anpassen“. Dafür reicht ein Foto des Vorschlags im Album (Fuchs 17.12.2026, E30-90 Punkt 16,
  E30-92 T3-F1; vom 18.11. bis 22.12.2026 galt es auch ohne ein gemeinsames Foto, P1-02, davor erst ab 25 % des
  Vorschlags und 80 % des Albums): Gibt es genau ein bearbeitbares Album mit genau dem Namen des Vorschlags,
  empfiehlt Albumist, es zu ergänzen, auch wenn es wenig davon (17 % des Landes nach fünf
  Reisen) oder andere Fotos dazu enthält. Enthält es keins davon, ist es ein anderes Album gleichen Namens, auch ein
  leeres: Es bleibt, wie es ist, und der Vorschlag bekommt ein neues Album mit seinem Zeitraum im Namen. Fotos ohne Ort,
  die nur „vielleicht passen“, zählen dafür nicht. Enthält es schon alles, heißt es „Album so lassen“. Fotos ohne Ort zählen
  bei Ländern, Orten und Reisezielen nicht gegen die Reinheit dieses Albums (150 Fotos aus
  Italien und 160 ohne Ort sind ein reines Italien-Album); nur bei ihm, nicht bei Alben
  anderen Namens („Alle Fotos“, „iPhone-Export“ mit dem ganzen Land bleiben nach A1/A3 kein
  Album des Landes, dritte Prüfung 19.11.2026, S6). Enthält das Album auch andere
  Fotos mit Ort, wählt „Empfohlene auswählen“ es
  nicht von selbst aus; die Empfehlung bleibt „ergänzen“. Bei zwei bearbeitbaren Alben
  dieses Namens wählt der Inhalt eines davon (das mit mehr Fotos des Vorschlags), nie ein
  drittes; enthalten beide gleich viel, wählt der Nutzer unter „Anpassen“. Hat der Nutzer
  die Zuordnung unter „Anpassen“ abgelehnt, gilt die Regel für dieses Album nicht mehr.
  Enthält ein anderes bearbeitbares Album des Nutzers schon den ganzen Vorschlag („Italia“
  oder „Urlaub Italien“ mit allen Italien-Fotos), bleibt es dessen Album („Album so lassen“,
  die Fotos zählen weiter als sortiert), und das Album mit dem Namen bekommt nichts, außer es
  enthält selbst schon alles (dritte Prüfung 19.11.2026, M3: Zahlen gehen ohne Zutun des
  Nutzers nie zurück). Gibt die Regel „Italien“ den Vorschlag, zählen die Fotos in einem
  anderen bearbeitbaren Album, das nach dem Inhalt allein sicher passt („Urlaub in Italien“
  mit 250 der 300 Fotos: ergänzbar oder vollständig nach den Schwellen oben, kein Teil;
  oder eines von mehreren passenden Alben, also zu ≥ 80 % Fotos des Vorschlags und weniger
  als 0,15 Punkte hinter dem besten Album nach Inhalt, wie „Urlaub in Italien“ mit 70 neben
  „Italien“ mit 5),
  weiter als sortiert, und eine gewählte Entscheidung „Urlaub in Italien ergänzen“ bleibt
  bestehen. Die Regel bestimmt, welches Album ergänzt wird; die Zahl der sortierten Fotos
  senkt sie nie (letzte Prüfung 19.11.2026, N1). Alben mit Jahr („Italien 2019“) bleiben Teile und gehen weiter an
  die Reise. Ausnahmen: Albumist hat das Album schon für einen anderen Vorschlag angelegt
  oder ergänzt („Alben anderer Vorschläge“), oder ein Vorschlag mit genau diesem Namen ist
  schon vollständig darin.
- Sonst: Ein Album, das einen Vorschlag schon vollständig enthält („Album so lassen“, auch ohne dass
  man es antippt), gehört diesem Vorschlag. Kein anderer Vorschlag ergänzt es. Das gilt auch
  für Vorschläge, die man mit „Nicht jetzt“ zurückgestellt hat.
- Wollen mehrere Vorschläge dasselbe Album ergänzen, bekommt es der, dem es am ähnlichsten
  ist (Jaccard, dann Wert). Die anderen bekommen ein eigenes Album und sehen das vorhandene
  nur unter „Anpassen“.

### Neues Album neben einem gleichnamigen (Fuchs 17.12.2026, E30-90 Punkt 16; E30-92 T3-F2 bis T3-F8)
Hat irgendein Album in Fotos schon den Namen des Vorschlags, in jedem Ordner, auch ein geteiltes, ein intelligentes, ein
abgelehntes oder das eines anderen Vorschlags, und wird es nicht ergänzt, bekommt das neue Album seinen Zeitraum in den Namen
(`AlbumProposal.newAlbumTitle`, `TitleDates`). Nie entstehen so zwei Alben gleichen Namens:
- Reise: die Tage statt des Monats („Lissabon, 10.–12. Mai 2024“).
- Stadt, Land, Ort, Thema und eigener Zeitraum: innerhalb eines Jahres die Monate („Rom, Mai–August 2024“), sonst die Jahre
  („Rom 2024–2025“). Gezählt wird vom ersten bis zum letzten Foto, beide an dem Tag, den sie am Aufnahmeort hatten.
- Ist auch dieser Name vergeben (oder heißt ein anderer Vorschlag so), kommt der nächstgenauere: Jahre, Monate, Tage. Ist
  jeder vergeben, eine Zahl in Klammern („Rom 2024–2025 (2)“).
- Jahr, Monat und Jahreszeit sagen ihren Zeitraum schon selbst; sie bekommen gleich die Zahl („2024 (2)“).
- Namen gelten als gleich ohne Rücksicht auf Groß- und Kleinschreibung, Akzente und überzählige Leerzeichen. Ordner zählen
  nie. Ist kein Album gleichen Namens da, bleibt der Name ohne Zeitraum.
- Ein Name, den der Nutzer selbst eingibt, bleibt immer, wie er ihn schreibt.

Karte, Blatt „Anpassen“, Vorschau und Anlegen fragen dieselbe Regel; der Name, der dort steht, ist der des neuen Albums.
In zwei Fällen nennt erst die Vorschau den endgültigen Namen: Tragen mehrere Vorschläge eines Plans denselben Namen, behält
ihn der erste, und der zweite bekommt den nächsten; und kam das gleichnamige Album erst nach dem letzten Abgleich in Fotos
dazu, weiß die Karte noch nichts davon. „Anlegen“ auf der Karte legt dann nichts an, sondern öffnet den Vorschlag
(`QuickCreate.mayRunWithoutPreview`): Ein Name, den der Nutzer nicht gesehen hat, entsteht nie ungesehen.

### Alben, die es nicht mehr neu gibt: Orte nur aus Reisen (Fuchs 22.12.2026, E30-116)
Eine Stadt oder Region, deren Fotos alle in Reise-Alben liegen, hat keinen eigenen Vorschlag mehr, ebenso ein häufiger Ort,
dem niemand einen Namen gegeben hat („Häufiger Ort in Rom“ wäre dasselbe Album noch einmal). Hatte Albumist für einen solchen
Ort schon ein Album angelegt, bleibt es unberührt: Keine Reise ergänzt es, auch keine neue an diesen Ort, und es steht nicht
mehr unter den Vorschlägen. Eine Reise gilt in ihm auch nicht als erledigt, nur weil die meisten seiner Fotos ihre sind; sie
bekommt ihr eigenes Album, außer es enthält genau ihre Fotos.

Das gilt für jedes Album, das Albumist für einen Ort aufgezeichnet hat: eine Stadt, eine Region, einen See, die Besuche dort,
einen häufigen Ort (`PlaceAlbums`). Für welchen Ort eine Kennung steht, folgt aus den Orten der Fotos, nicht aus den heutigen
Vorschlägen oder Einstellungen, und Albumist merkt es sich zu den Aufzeichnungen (`user.placeAlbums`): Es gilt weiter, wenn die
Fotos den Ort nicht mehr nennen, etwa nach „Analyse neu aufbauen“ ohne „Orte online genauer bestimmen“. Kennt Albumist eine
Kennung gar nicht (die Städte sind noch nicht nachgeschlagen, eine alte Sicherheitskopie auf einem neuen iPhone, eine sehr alte
Version), führt ein von Albumist angelegtes Album nur ein Vorschlag mit genau seinem Namen weiter; jeder andere bekommt ein
eigenes. Das gilt nicht für Alben, die der Nutzer in Albumist von Hand angelegt hat, nicht für die einer Reise, an die sich Albumist
erinnert (`TripIdentity`), und nicht für das eigene Album eines Landes: Sie werden abgeglichen wie jedes andere Album. Ein Album
aus einem Bereich, den der Nutzer ausgeschaltet hat („Mai 2025“), bleibt dagegen geschützt, als wäre der Bereich an.

Weiterführen kann so ein Album nur derselbe Ort: der Vorschlag, für den es aufgezeichnet ist, ein Vorschlag mit demselben Ort
(die regelmäßigen Besuche das der Stadt) oder ein Ort gleichen Namens auf gleicher oder tieferer Stufe (die Stadt „Salzburg“ das
des Landes „Salzburg“, nicht umgekehrt). Bekommt der Ort später Fotos, die zu keiner Reise gehören, ist es also wieder sein
Album. Ein anderer Ort („Wohnung in Rom“, das Land „Luxemburg“ neben der Stadt) ergänzt es nie. Das eigene Album eines Landes
ist nicht gemeint, es schaltet der Nutzer ein.

### Mehrere passende Alben
Albumist ergänzt dann nichts von sich aus. Die Erklärung nennt jedes passende Album; der
Hauptknopf heißt „Album auswählen“ und öffnet die Auswahl.

## Dein Zuhause (16.11.2026)
Die Einstellungen in „Dein Zuhause“ ändern, **welche** Vorschläge entstehen (Reisen, Reisenamen,
Orte-Alben des Zuhauses), nicht wie ein Vorschlag mit vorhandenen Alben abgeglichen wird:
`AlbumMatcher` ist unverändert, `AlbumMatcher.version` bleibt. Nach einer Änderung macht
`AnalysisPipeline.resuggest` die Vorschläge neu und gleicht sie wie nach jeder Analyse ab.
Ein Vorschlag, den der Nutzer schon ausgewählt hat und den die Änderung verändern oder entfernen
würde, bleibt mit seinem Inhalt von damals (`HeldSuggestions`, Schlüssel `user.heldSuggestions`)
und wird gegen die Alben von jetzt abgeglichen; er geht erst, wenn er angelegt oder abgewählt ist.
Fotos, die nicht mehr in der Mediathek sind, fallen aus ihm heraus; bleibt keines, geht er.
Dasselbe gilt, wenn nur die Namen der Städte dazukommen (`resuggest(onlyTowns:)`, Z508): Mit denselben Fotos nimmt er den besseren
Namen, mit anderen bleibt er, wie er gewählt wurde. Bekommt ein Orts-Vorschlag mit dem Namen der Stadt eine neue Kennung, gehen
„Nicht jetzt“, die Auswahl, der eigene Name, herausgenommene Fotos und „Album passt nicht“ auf ihn über (`DecidedPlaces`).

Welcher Schritt die Vorschläge nach einer Änderung macht, ist gleich: die Änderung wird mit einer
Vormerkung (`analysis.pendingHomeChange`, die Vorschläge von vorher) in einer Transaktion
gespeichert. Wer zuerst Vorschläge macht – `resuggest`, ein Lauf, der den Lock vorher bekam, oder
der Lauf nach dem nächsten Start, wenn die App dazwischen beendet wurde –, hält die Auswahl, schreibt
den Hinweis für die Übersicht und löscht die Vormerkung in derselben Transaktion wie die neuen
Vorschläge. „Analyse neu aufbauen“ läuft über denselben Lock und löscht die Vormerkung mit.

Regeln, wann ein gewähltes Zuhause gilt:
- **„Stimmt“** auf dem erkannten Zuhause gilt ab dem Moment der Bestätigung
  (`HomeSettings.confirmedFrom`). Davor entscheidet weiter die Erkennung, in den Monaten eines
  Umzugs mit beiden Zuhause; „Stimmt“ ändert also nichts an der Vergangenheit und hält das Zuhause
  nur für spätere Fotos fest. Ohne Namen (noch kein Ort bekannt) wird „Stimmt“ nicht angeboten.
- **Ein Ort unter „Ändern“** gilt ab dem Tag, seit dem der Nutzer dort wohnt, nie für alle Zeit
  (Produktregel, Re-Review 16.11.). Nach der Wahl fragt die App „Seit wann wohnst du dort?“,
  vorgeschlagen ist der erste Einzug dort, auch nach einer Zeit woanders und zurück (Fuchs 16.12.,
  E30-77; `HomeCandidates.stayStart`, `HomeStayHistory`). Gezählt werden die Tage mit Fotos, jeder
  im Umkreis (30 km) oder woanders, je nachdem, wo die meisten seiner Fotos liegen; Tage ohne Fotos
  sagen nichts, außer zwischen zwei Tagen woanders am selben Ort, die höchstens drei Wochen
  auseinanderliegen (`HabitualArea.stayGap`, wie in der Analyse), und in mehr als einem Jahr mit
  Fotos nur woanders: Jahre in einer anderen Stadt, auch selten oder zwischen Ausflügen fotografiert
  (Fable Runde 1, S1). Eine Zeit woanders ist eine Strecke von 28 Tagen, von denen mehr als die
  Hälfte woanders sind (`moveStretchDays`, `moveShareElsewhere`); Strecken ohne einen Tag im Umkreis
  dazwischen sind eine Zeit woanders, ebenso Strecken mit nur einem Besuch im Umkreis dazwischen:
  wenn der Nutzer danach an den Ort zurückging, an dem die Zeit davor endete, und dort länger war
  als im Umkreis, vor dem Besuch oder, wenn die Mediathek dort beginnt, vor und nach ihm (Wochen am
  neuen Ort vor dem Umzug, ein Semester dort, Weihnachten zu Hause in einem Auslandsjahr, zwei
  Wochen zu Hause zwischen zwei Urlauben am selben Ort). Der Ort einer Zeit woanders ist der mit
  Fotos in den meisten Monaten ihres letzten Jahres, dann an den meisten Tagen: die Stadt, in der
  der Nutzer wohnte, nicht der Urlaubsort mit Fotos an jedem Tag. Der neueste Aufenthalt beginnt
  nach der letzten Zeit woanders an dem Tag im Umkreis, ab dem (bis heute) die Tage im Umkreis am
  weitesten vor den Tagen an diesem Ort und vor Wochen woanders liegen, die ihn einschließen (vier
  Wochen und mehr mit Fotos nur woanders); ein solcher Tag zählt doppelt, bei Gleichstand der
  neuere. So ziehen Besuche vor einem Umzug, auch jedes Wochenende, das Datum nicht zurück, und eine
  kurze Reise in den Wochen nach dem Umzug schiebt es nicht dahinter. Von dort geht der Vorschlag
  über jede Zeit woanders zurück zum Aufenthalt davor, solange (1) sie höchstens ein Jahr dauerte
  (`HabitualArea.maximumSojourn`: so zählt auch die Analyse eine Zeit weg, länger ist ein Umzug)
  und (2) der Aufenthalt davor mindestens 90 Tage dauerte, wenn sie oder die Zeit ohne Foto im
  Umkreis um sie herum länger als 90 Tage war (`shortTimeAwayDays`). Urlaube, auch zwei kurz
  hintereinander, ein Auslandsjahr, ein Urlaub im ersten Jahr nach dem Umzug und seltene Fotos zu
  Hause beenden den Aufenthalt also nicht. Nach mehr als einem Jahr woanders, wo auch immer, ist die
  Rückkehr der Vorschlag: Mit dem ersten Einzug würden die Jahre woanders nach „Stimmt“ eine
  einzige Reise (getestet). Außerdem liegt der Vorschlag nie an oder vor dem letzten Tag an einem
  Ort, an dem der Nutzer mehr als ein Jahr gewohnt hat, sondern dann am ersten Tag im Umkreis danach
  (`HomeStayHistory.residenceEnd`). Gewohnt hat er an einem Ort woanders (gruppiert wie in der
  Analyse, 15 km; Tage dort mehr als ein halbes Jahr auseinander sind getrennte Zeiten), wenn dieser
  Ort in einem Abschnitt von Kalendermonaten in mindestens drei Monaten mehr Fotos hat als der Umkreis
  (ein Monat mit Fotos an beiden zählt für keinen) und zwischen seinem ersten und letzten Tag dort in
  diesem Abschnitt mehr als ein Jahr liegt. Die Wohnzeit endet am letzten Tag dort vor dem nächsten
  Tag im Umkreis und geht über spätere Zeiten dort von zwei Wochen oder mehr weiter, bis der Nutzer 90
  Tage oder länger im Umkreis war. So enden Jahre in einer anderen Stadt auch dann, wenn der Nutzer
  dort selten fotografiert hat und mehrmals im Jahr im Umkreis war (Fable Runden 2 und 3, S1);
  Besuche von hier am alten Wohnort oder an einem dritten Ort und zwei Tage am Ort eines
  Auslandsjahres kurz davor oder danach verlängern sie nicht (Runde 3, M1, M3), ein Auslandsjahr
  selbst zählt nicht. Im Zweifel gilt das spätere Datum: Wer zu Hause selten fotografiert und an einem
  anderen Ort in mehr Monaten, etwa an einem Urlaubsort, bekommt das Ende der letzten Zeit dort
  vorgeschlagen (Befund Z289; so entschieden von Fuchs am 17.12.2026, E30-89).
  Ein zu spätes Datum ist harmlos, denn davor entscheidet die Erkennung,
  und die Reisen bleiben, wie sie waren; zu früh wäre die Zeit am alten Ort eine Reise. Der Nutzer
  sieht den Monat und kann ihn ändern (E30-77). Noch nicht erfüllt (Befund Z281): Wird der alte
  Wohnort seltener als alle drei Wochen oder nur an wenigen Tagen fotografiert, wird ein Besuch am
  neuen Ort vor dem Umzug als Beginn vorgeschlagen. Ebenso offen (Befund Z286): Zwei Wochen oder mehr
  am alten Wohnort im ersten Jahr nach dem Umzug machen das Ende dieses Besuchs zum Vorschlag, einen
  späteren Monat; die Reisen bleiben dieselben.
  Davor entscheidet die Erkennung wie nach „Stimmt“ (derselbe `confirmedFrom`). So werden die
  Jahre am alten Wohnort keine Reise, auch nicht, wenn dort vorher ein Zuhause bestätigt war.
- **Frühere Zuhause** gelten bis zu ihrem Datum (Kette, siehe `HomeSettings.home(at:)`).
- Welche Länder, Regionen und Orte ein gewähltes Zuhause sind, kommt aus den Fotos im Umkreis
  (30 km) bei jedem Vorschlagslauf (`HomeContext`), der Name bei der Wahl ist nur Ersatz: ein Ort
  mit mindestens einem Viertel der Fotos dort, oder dessen Fotos überwiegend dort liegen (ein Land
  jenseits der nahen Grenze, solange seine Fotos Alltag sind).
