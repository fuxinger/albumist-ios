# Bekannte Einschränkungen

## iOS
- Fotos-Apps dürfen keine Smart-Alben, geteilten oder synchronisierten Alben verändern.
- Hintergrundarbeit ist nicht garantiert; iOS entscheidet über `BGContinuedProcessingTask`
  und `BGProcessingTask`, wie lange Albumist im Hintergrund rechnen darf. Endet die Zeit,
  hält iOS die App an, und die Analyse geht beim nächsten Öffnen an derselben Stelle weiter.
- Im Hintergrund ist die Analyse langsamer. Seit iOS 27 braucht eine App dort ein eigenes Recht für Apples KI-Chip (Z670); Albumist hat
  es seit E30-176. Ohne es lief Apples Bilderkennung weiter, nur langsamer: Bericht von Build 119 (iOS 27.3), rund 2.400 Fotos im
  Hintergrund ohne einen Fehler, grob gerechnet 700 bis 950 Fotos je Minute statt 3.500 bis 4.900. Wie viel das Recht bringt, zeigt die Zeile
  „photos per minute“ im Diagnosebericht (`ImageStepPace`, je Build).
- Hintergrundzeit fragt Albumist nur für Analysen an, die du selbst gestartet hast (Apples Regel,
  Entscheidung 30.11.2026, `BackgroundTimeGate`). Läufe, die die App selbst startet (neue Fotos,
  Fortsetzung nach einem Fehler oder Neustart, Kurzbefehl), laufen nur, solange Albumist offen ist;
  der Sperrbildschirm zeigt sie nicht.
- Die Erinnerungen an Reisen (A158) plant Albumist, solange es offen ist, für ein Jahr im Voraus und höchstens 30: Wer die App länger
  als ein Jahr nicht öffnet, bekommt danach keine mehr. Eine Reise, deren Fotos inzwischen gelöscht wurden, kann noch einmal eine
  Mitteilung auslösen, wenn Albumist seitdem nicht offen war; der Tipp sagt dann, dass die Reise nicht mehr da ist. „Nicht an diese
  Reise erinnern“ hängt an den Tagen der Reise: Zwei Vorschläge, die sich Tage teilen, gelten dabei als eine Reise.
- Siri (A217): Der Satz muss „Albumist“ enthalten, so will es iOS für die Sätze von Apps („Spiel meinen Film aus Italien in Albumist“).
  Ohne den Namen geht es nur mit einem eigenen Kurzbefehl, dem du einen Namen gibst. Ob Siri jeden Satz versteht, zeigt nur ein
  iPhone, kein Test. Kennt Albumist nach zehn Sekunden noch nicht jeden Film (sehr große Mediathek, App ganz neu gestartet), öffnet
  sich die Reise, und ihre Seite spielt den Film, sobald er bereit ist, oder sagt, dass es keinen gibt.
- Apps können die Fotos-App öffnen, aber nicht ein bestimmtes Album darin.
- Bei „Ausgewählte Fotos“ sieht Albumist nur diese Auswahl: Vorschläge, Reisen, Zuhause,
  Zählung und Suche entstehen nur aus diesen Fotos. Die übrigen Fotos werden beiseitegelegt,
  nicht gelöscht (Prüfbefund P1-07, behoben 20.11.): Zurück auf „Alle Fotos“ oder in einer
  anderen Auswahl kommen sie mit Analyse, Ort und Text zurück und werden nicht neu analysiert.
  Ob ein beiseitegelegtes Foto in Fotos gelöscht wurde, kann Albumist bei eingeschränktem
  Zugriff nicht wissen; es verschwindet aus der Datenbank erst, wenn Albumist wieder alle
  Fotos sieht. Der erste Lauf danach liest die Mediathek einmal ganz. Bis dahin bleiben auch
  die gespeicherten Orte und der (maskierte) erkannte Text der nicht freigegebenen Fotos in der
  Datenbank (`docs/PRIVACY.md`); „Analyse neu aufbauen“ löscht sie. Reisen, häufige Orte und
  gewählte Vorschläge behalten ihre Kennung und ihre beiseitegelegten Fotos, auch über mehrere
  Auswahlen hintereinander. Ein gewählter Vorschlag, den Albumist hält, wird dabei nicht
  losgelassen. Ausnahme: Wird „Dein Zuhause“ geändert, während nur ausgewählte Fotos freigegeben
  sind, und Albumist hält deshalb einen gewählten Vorschlag zum ersten Mal, hält es ihn mit den
  freigegebenen Fotos (die übrigen sind dem Vorschlag dann nicht bekannt); mit vollem Zugriff
  bleibt er so, bis der Nutzer ihn anlegt oder abwählt.
  Wird eine Sicherung wiederhergestellt, während nur ausgewählte Fotos freigegeben sind, kennt
  Albumist die beiseitegelegten Teile häufiger Orte nicht mehr (sie sind Analyse, nicht Teil der
  Sicherung): ein Ort, dessen Fotos gerade alle nicht freigegeben sind, bekommt mit vollem
  Zugriff eine neue Kennung, ein selbst gegebener Name geht dann verloren (zweite Prüfung von
  P1-07, selten).
- Ortsnamen über `CLGeocoder` sind von Apple begrenzt (Drosselung, gelegentliche Fehler);
  Länder und Regionen kommen immer aus der Offline-Karte. Ein Lauf in der App fragt höchstens
  40 Ortsnamen pro Minute und wartet nie darauf, das Zuhause zuerst. Was fehlt, fragt Albumist seit
  23.12.2026 (Befund Z508, A207) danach von selbst weiter, solange die App offen ist (`TownCatchUp`):
  höchstens 40 Felder von 5 km pro Minute, 400 Orte brauchen also rund 10 Minuten (gemessen im Test mit
  10.000 Fotos). Pause, ein neuer Lauf, die App im Hintergrund, Hitze, Stromsparmodus, schwacher Akku,
  der Schalter „Orte online genauer bestimmen“ und kein Netz halten es an; nach einer Ablehnung von Apple
  wartet es 30 Sekunden, dann jeweils doppelt so lange, höchstens 10 Minuten. Es geht nur bei offener App
  weiter, sonst mit der nächtlichen Verfeinerung oder beim nächsten Öffnen.
- Die Vorschläge bekommen die neuen Städtenamen gebündelt, höchstens alle 3 Minuten und einmal am Ende, nie
  während eine Vorschlagsseite oder Vorschau offen ist oder ein Album entsteht. Bis dahin steht dort noch die Region.
  Schon angelegte Alben behalten ihren Namen. Der Name einer Antwort auf „Bist du hier öfter?“ bleibt, wie er bei der
  Antwort war; ein gewähltes oder früheres Zuhause bekommt seine Stadt nachträglich.
- Bekommt ein Ort statt der Region seine Stadt, geht mit, was der Nutzer dazu entschieden hat, wenn mindestens 9 von 10 Fotos
  dieselben sind (`DecidedPlaces`, 23.12.2026). Zerfällt „Hessen“ in zwei Städte, sind beide neue, offene Vorschläge; war
  „Hessen“ ausgewählt, bleibt es mit seinen Fotos ausgewählt. Hat Albumist für „Hessen“ schon ein Album angelegt, bleibt das
  Album, wie es ist, und „Fulda“ wird als eigener Vorschlag angeboten (seit E30-116 so, Prüfung vom 23.12.2026, K5).
  Was der Nutzer antippt oder zurücknimmt, während die neuen Vorschläge entstehen, geht ebenso mit (`RenamedPlaces`, 24.12.2026).
  Grenzen: Wählt er „Hessen“ genau in den Sekunden aus, in denen es in zwei Städte zerfällt, sieht er danach die beiden offen.
  Kommen neue Fotos und Städte mit demselben Lauf, wächst ein ausgewählter Ort um die neuen Fotos wie jeder andere. Ebenso,
  wenn ihm durch die neuen Städtenamen weitere Fotos zufallen: Festgehalten wird nur, was sonst Fotos verlöre (Z650, 28.12.2026).
- Liegt ein gewähltes Zuhause zwischen zwei Städten, heißt es nachträglich nach der, deren Name zuerst kommt, und wird danach
  nicht mehr umbenannt (K1). Ändern lässt es sich unter „Dein Zuhause“.
- „Dein Zuhause“ und die Wahl eines Ortes fragen beim Öffnen nur das Feld mit den meisten Fotos um den Ort, die Wahl für
  höchstens 10 Orte. Läuft gerade eine Analyse, steht dort bis zu deren Ende die Region.
- Albumists Zähler dieser Ortsabfragen (`RequestLog`, 40 pro Minute) liegt nur im Speicher:
  Wird die App beendet und innerhalb einer Minute wieder gestartet, kennt er die Abfragen davor
  nicht, und in dieser Minute können bis zu 80 an Apple gehen. Lehnt Apple dann ab, hört ein
  Lauf in der App sofort auf; die Verfeinerung wartet. Bewusst nicht gespeichert (Zweitprüfung
  des Fixes, 18.11.).
- Die Karte der nächtlichen Verfeinerung (bei geöffneter App) nennt keine Fertig-Uhrzeit, und
  ihr Titel ist der Name des Schritts, nicht „Verfeinerung“.
- Den Schalter „Orte online genauer bestimmen“ und die Erlaubnis, Originale aus iCloud zu laden,
  liest die Analyse direkt vor jeder Ortsabfrage und jedem Laden, auch nach einer Wartezeit und
  vor einer Wiederholung (Prüfung 9.12.2026, PRIV-11, V-23). Die App gibt eine Änderung zuerst
  der Analyse und speichert sie danach (`AppModel.saveSettings`, Befund Z134). Eine Abfrage oder
  ein Laden, das schon unterwegs ist, ruft sie nicht zurück. Wartet die Ortsabfrage gerade auf
  einen freien Platz oder nach einer Ablehnung, endet das Warten spätestens 2 Sekunden nach dem
  Ausschalten (`PlaceResolutionService.waitSlice`). Wartet der Text-Schritt auf ein kühleres
  iPhone, wartet er weiter und lädt danach nichts.
- `CLGeocoder` ist seit iOS 26 als veraltet markiert. Albumist bleibt vorerst dabei (A79, Fuchs 30.11.2026): Apples
  Nachfolger (`MKReverseGeocodingRequest`) liefert keine Region (Bundesland), keinen Stadtteil, keinen See, kein Meer
  und keine Sehenswürdigkeit, die Reisenamen und Ortsschlüssel brauchen (Apples Dokumentation zum SDK von Xcode 27.2,
  geprüft 1.12.2026; Apple rät bis dahin zu `CLPlacemark`). Ziel: Der Wächter A81 meldet neue Felder je Xcode-Version,
  dann folgt der Umstieg.
- Apple erklärt die `MX…`-Klassen von MetricKit ab iOS 27.3 für veraltet (Apples Dokumentation, gelesen 28.12.2026). Der
  Nachfolger (`MetricManager`, `MetricReport`) kam erst mit iOS 27, Albumist läuft ab iOS 26: Darum bleiben sie für den
  Diagnosebericht (`EnergyMetricsSubscriber`). Der Compiler warnt davor nicht, solange die Mindestversion unter iOS 27.3
  liegt. Umstieg, sobald die Mindestversion iOS 27 ist.
- Fotos auf offenem Meer (E30-106 Regel 4, Befund Z313): Mindestens 3 km vor jeder Küste der Karte gilt eine Antwort der
  Ortssuche ohne Land und ohne Namen an Land als endgültig, das Foto hat dann kein Land. Näher an der Küste wird weiter
  gefragt, denn die Küstenlinie der Karte ist vereinfacht (Häfen liegen bis 2,2 km davor). Rockall und Helgoland stehen
  nicht auf der Karte: Nennt die Suche dort nur ein Meer, gilt auch das. Was Apple auf dem Meer antwortet, ist am iPhone
  noch nicht geprüft.
- Überseegebiete mit eigenem Ländercode (Befund Z349): Guadeloupe, Martinique, Französisch-Guayana, Réunion, Mayotte,
  Bonaire mit Saba und Sint Eustatius, Spitzbergen mit Jan Mayen, die Kokos- und Weihnachtsinseln und Tokelau sind
  eigene Länder wie Aruba oder Grönland, gleich ob Apple dort den eigenen Code oder den des Mutterlands nennt. Fotos, die
  vor dem Update schon einen Ort hatten, behalten ihn.
- Umstrittene Gebiete (Entscheidung Fuchs 18.11., `DisputedAreas`): Krim, Westsahara, Kaschmir,
  Nordzypern, Kosovo, Taiwan, Golanhöhen und Abchasien heißen mit ihrem eigenen Namen statt eines
  Landes, ihr Vorschlag ist „Unsicher“. Die Umrisse von Westsahara, Golanhöhen und Aksai Chin
  und die Umrisse auf dem Wasser (um die Krim mit der Straße von Kertsch, um Taiwan, Penghu und
  die kleinen Inseln, Kästen um Matsu, Pratas, Lieyu, Dadan, Erdan, Wuqiu und Dongding, die Gewässer im
  Norden Zyperns) sind grob (einige Kilometer). Die winzigen, unbewohnten Inseln Fuxing und
  Shiyu westlich von Lieyu liegen womöglich außerhalb des Kastens (ihre Lage ist nicht sicher
  geprüft); dort entscheidet Apples Antwort. An der Grenze
  (bis etwa 1,5 km), wo die Karte nicht sicher ist und Apple das Nachbarland nennt (etwa
  Serbien am Kosovo, Republik Zypern an der Pufferzone), gilt das Nachbarland. Orte, die vor dem Update bestimmt wurden, behalten ihr altes Land, bis „Analyse
  neu aufbauen“ sie neu bestimmt. Eine automatische Nachprüfung gibt es bewusst nicht: Die
  Entscheidungen, Titel und Alben eines Ortsvorschlags hängen an seinem Schlüssel, und für Krim,
  Nordzypern, Westsahara und Kaschmir bleibt der alte Länderschlüssel („Russland“) für den Rest
  des Landes bestehen; eine Entscheidung zu „Russland“ ließe sich nicht sauber auf „Krim“
  übertragen. Im Reisepass zählen diese Gebiete nicht als Land (ihre Reisen und Orte zählen
  mit dem Gebietsnamen); seine Weltkarte (auch als geteiltes Bild), der Globus der Startseite und die Umrisse auf Stempeln
  füllen sie nie mit einem besuchten Land (`AtlasShapes`, `PassportGeography`). Ein Tippen auf ein Gebiet öffnet nichts: Für ein Gebiet gibt es
  keine eigene Seite, und die Seite eines der Länder ergriffe Partei (`AtlasShapes.tappedCode`).
  Geprüft auf Linux (`PassportMapTests`) und auf dem Mac (`AtlasRenderingTests`). Die Suche findet sie über den Gebiets- oder Ortsnamen, nicht als
  Land. Nicht in der Liste: Südossetien, Transnistrien, Somaliland,
  Westjordanland und Ost-Jerusalem (dort gilt die Karte wie bisher). Noch nicht behandelt, offene
  Frage an Fuchs: das Shaksgam-Tal (von China verwaltet, von Indien als Teil Kaschmirs beansprucht;
  die Karte sagt sicher „China“), Arunachal Pradesh (von China beansprucht; die Karte sagt
  „Indien“) und die südlichen Kurilen (von Japan beansprucht; die Karte sagt „Russland“).
- Eine Antwort der Offline-Karte je 100-m-Feld (Befund Z229, 16.12.2026): Land und Region aus der Karte gelten für
  alle Fotos eines Feldes und kommen von der Mitte des Feldes, damit ein zweiter Lauf dieselben Regionen gibt. Fotos,
  die beim Update noch auf ihren Ort warten, können im ersten Lauf danach einmal ihre Region wechseln; ein
  Regions-Vorschlag kann dabei einmal erscheinen oder verschwinden, danach bleibt es so. Fotos mit Ort behalten ihre
  gespeicherte Region bis zur Verfeinerung oder „Analyse neu aufbauen“. Strittige Linien haben keinen Saum: Bis etwa
  70 m neben der Linie entscheidet die Mitte des Feldes, auf welcher Seite ein Foto liegt (die Linien der Karte sind
  selbst auf etwa 330 m vereinfacht).
- Ordner nach einem Sprachwechsel (E30-128, 23.12.2026): Angelegte Alben und Ordner behalten ihren Namen in Fotos. Neue Alben kommen
  in die Ordner, die schon da sind, auch wenn diese in der anderen Sprache heißen („Reisen › Italien“). Ein neues Land bekommt dort
  einen Ordner in der neuen Sprache („Reisen › Spain“), das Album heißt wie die App gerade spricht. Wer aus der Zeit davor schon
  beide Bäume hat („Reisen“ und „Trips“), behält beide; ein Land bleibt in dem, in dem sein Ordner liegt. Hast du einen Ordner
  umbenannt, in dem Albumists Alben liegen, erkennt Albumist ihn wie bisher nicht wieder und legt einen neuen an. Ordner für
  Regionen (nur Voreinstellungen ohne Bildschirm) werden nur am genauen Namen erkannt. Bei 192 von 4.138 Regionen der Karte, deren
  Name nur in einer der beiden Sprachen einen Bindestrich hat (Nordholland), wird nach dem Wechsel aus dem Vorschlag der Region ein
  häufiger Ort mit denselben Fotos.
- Sprache der Albumnamen gewechselt (Prüfbefund P1-12): Länder und Regionen aller gespeicherten Orte werden beim nächsten
  Lauf aus der Offline-Karte neu benannt (der Wechsel startet einen Lauf). Städte und Ortsteile kommen von Apples Ortssuche
  und behalten die Sprache, in der die Mediathek zuerst gefragt hat, auch die von neuen Fotos (`AnalysisPipeline.townLanguage`,
  Z471, 23.12.2026): Nach einem Wechsel zu Englisch heißt eine neue Reise „Rom, May 2026“, dafür zählt Rom nur einmal, und die
  Heimatstadt wird nie als Album vorgeschlagen. „Analyse neu aufbauen“ fragt alle Städte in der neuen Sprache. Danach haben die
  Städte neue Kennungen: Neben einem angelegten Album „Rom“ kann einmal „Rome“ vorgeschlagen werden. Hat eine Mediathek seit
  Build 108 schon Städte in beiden Sprachen, bleiben die bis zum Neuaufbau nebeneinander; neue kommen in der Sprache, in der
  die Orte der meisten Tage mit Fotos gefragt wurden, also in der der Heimatstadt. Städte, die Namen und Kennung zugleich in jeder Sprache behalten, bräuchten einen festen
  Schlüssel je Ort (Liste „Später / 1.1“). Regionen haben ihn (fester Regionsschlüssel je Mediathek, zweite Prüfung; seit der
  dritten Prüfung als Entscheidung gespeichert, `user.regionKeys`: er übersteht „Analyse neu aufbauen“ und kommt mit der
  Sicherheitskopie zurück). Die Tabelle zählt wie die Reise-Kennungen (`user.tripIdentities`) als Inhalt der Sicherheitskopie,
  auch wenn der Nutzer noch nichts entschieden hat. Offen: Eine Region, die die Offline-Karte nicht kennt (Apple nennt sie anders
  als die Karte), behält ihren Namen als Schlüssel; bei ihr entsteht nach Sprachwechsel und Neuaufbau eine neue Kennung.
- Fotos an einer Grenze (Z630, 28.12.2026): Bis 3 km neben der Grenzlinie der Karte im iPhone, in winzigen Ländern wie Monaco bis 10 km
  und in Gebieten ohne eigenes Länderkürzel immer (Z737), fragt Albumist Apple je Feld von 100 m statt 5 km, und Apples Antwort bestimmt das
  Land. In einem Gebiet ohne Kürzel (Dhekelia auf Zypern, Guantánamo) zählt nur ein Land, das höchstens 30 km entfernt ist, nicht das, dem
  der Stützpunkt gehört. Im selben Feld von 100 m kann weiter ein Foto von der anderen Seite das Land bestimmen. Die Linie der Karte liegt an manchen Grenzen über 3 km daneben (gemessen an europäischen Landgrenzen: 1 von 100
  Stellen); dort bekommen Fotos das falsche Land. Ohne „Orte online genauer bestimmen“ gilt die Karte allein: bis 1,5 km neben
  ihrer Linie haben Fotos kein Land, dahinter an manchen Grenzen das falsche. Antworten von vor diesem Stand fragt
  der nächste Lauf dort einmal neu; der Ort ändert sich dabei nur, wo das Land falsch war. Bis Apple geantwortet hat (spätestens
  über Nacht), gilt dort das Land der Karte ohne Ort: An echten Mediatheken stimmte es an Grenzen bei 448 von 480 Fotos, die nach
  der ersten Analyse noch warteten. Kurz kann der Pass also ein Land zu viel zeigen, und ein Länder-Album, das in dieser Zeit angelegt
  wird, ein Foto von nebenan enthalten; nennt Apple danach ein anderes Land, nimmt Albumist es nicht von
  selbst aus dem Album. Wer die Online-Bestimmung vor der Antwort ausschaltet, behält das Land der Karte (Z675). Sind nur Länder
  gewählt, haben Fotos bis 1,5 km neben der Linie bis zur Antwort keins, die übrigen das der Karte. Ebenso fragt Albumist auf Wasser
  ohne Land der Karte, wenn zwei Länder höchstens 10 km entfernt sind (Bodensee, Genfersee, Öresund, Gibraltar). Auf offener
  See gilt eine Antwort weiter für 5 km (E30-106, Regel 4).
- Der Ort eines Feldes (Z455, 23.12.2026): Apple wird je Feld von 5 km (über Nacht 1 km) einmal gefragt, für das Foto in der Mitte
  der Fotos, die gerade nachgeschlagen werden; später dazugekommene Fotos bekommen dieselbe Antwort. Liegen zwei Orte in einem
  Feld, kann die Reise darum nach dem Nachbarort heißen (höchstens rund 7 km weit), bis die Verfeinerung über Nacht genauer fragt.
  Felder, die zuerst mit „Ausgewählte Fotos“ gefragt wurden, fragt der erste Lauf mit allen Fotos einmal neu; ohne Internet gilt
  bis dahin die alte Antwort. Wer vor diesem Stand gewechselt hat, bekommt das nicht
  nachträglich, wohl aber mit „Analyse neu aufbauen“. Bleibt so: erst ein Probejahr, dann alle Jahre, und eine Mediathek, die mit
  vollem Zugriff wächst; sonst wechselten die Namen von Reisen mit neuen Fotos. Felder mit Fotos aus einem Album von Albumist
  oder aus dem Vorschlag einer Stadt (offen, abgelehnt oder gelöscht) bleiben auch, ihr Ort gehört zur Kennung des Albums. Offen
  und älter als Z455: Fragt die Verfeinerung über Nacht genauer und liegt das Feld in zwei Orten, kann neben einem angelegten
  Stadt-Album der Nachbarort als zweites Album mit denselben Fotos vorgeschlagen werden (Befunde-Liste); auch das löst erst der
  feste Schlüssel je Ort.
- Gleichnamige Orte im selben Land, deren Fotos höchstens 25 km auseinanderliegen, führt die App als einen (`TownKeys`, Z375). So
  sind auch Kansas City in Missouri und Kansas City in Kansas ein Album; zwei weiter entfernte „Neustadt“ bleiben zwei. Die
  Zahl der Städte in Reisepass und Karte geht dagegen nur nach Land und Name: Dort sind sie eine Stadt (Befunde-Liste). Hatte
  eine Stadt vorher mehrere Vorschläge („Singapur“, „Singapur 2“), gilt für den gemeinsamen, was der Nutzer an einem davon
  entschieden hat (abgelehnt, benannt, ein Foto herausgenommen, ein Album angelegt), auch nach „Analyse neu aufbauen“ und einer
  Wiederherstellung: Wer nur „Singapur 2“ abgelehnt hatte, findet das ganze „Singapur“ unter den abgelehnten. Hat er an
  mehreren etwas entschieden, gilt die Entscheidung am größeren, und nimmt er sie zurück, die andere. Ein Album, das schon in
  Fotos steht, bleibt unverändert, auch „Singapur 2“. Ein Album mehrerer Reisen dorthin heißt jetzt nach der Stadt, wo es nach
  dem Land hieß, weil kein Stadtteil genug Fotos hatte; was am alten entschieden war, gilt für das neue nicht.
- Eine Reise im Ausland heißt seit 30.12.2026 nach den Orten, an denen man war (E30-223), vorher oft nach der Region. Ihr Album
  behält seinen Namen, und Albumist kennt es an seiner Kennung. Nur wer alle Daten von Albumist verloren hat (gelöscht, keine
  Sicherung) und in ein solches Album eigene Fotos gelegt hat, bekommt für die Reise ein neues Album vorgeschlagen: Über den
  Namen findet Albumist das alte nicht mehr. Der Vorschlag steht vorher da, angelegt wird nichts von selbst.
- Nahe der Grenze einer Region steht Apples Name für sie neben dem der Karte („TX“ neben „Texas“, „BS“ neben „Kanton
  Basel-Stadt“; am Mac gemessen 23.12.2026). Das betrifft nur Alben je Region und Reisetitel nach einer Region, keine Städte.
- Dänische Städte (U-03, Bedienbarkeits-Prüfung 28.11.): Apples Ortssuche nennt dort den
  Postbezirk und auf Dänisch, „København V“. Albumist nimmt den Bezirk weg (`TownNames`, auch
  bei schon gespeicherten Orten, einmal); die Stadt heißt „København“ in jeder Sprache, nicht
  „Kopenhagen“/„Copenhagen“, damit ihre Kennung nicht an der Sprache hängt. Dafür bräuchte eine
  Stadt einen festen Schlüssel wie die Regionen (Liste „Später / 1.1“). Bezirke ohne Buchstaben
  (Valby, Vanløse) und ausgeschriebene („Aalborg Øst“) bleiben eigene Orte, falls Apple sie so
  liefert; ein Gerätebeleg fehlt. Einmal beim Update: Entscheidungen zu einem Vorschlag
  „København V“ hängen an der alten Kennung, der Vorschlag „København“ kommt neu.
- Fotos in ihrer eigenen Leuchtkraft (HDR, A194, 23.12.2026): Nur Fotos, die mit HDR aufgenommen sind, leuchten, und nur auf
  einem iPhone mit HDR-Bildschirm (nicht auf dem iPhone SE). Wie hell es wird, entscheidet iOS nach Helligkeit und Umgebung; bei
  voller Bildschirmhelligkeit in der Sonne bleibt oft kaum etwas übrig. Fotos unter 100 Punkten Kantenlänge, Videos in Rastern,
  die kurze Bewegung eines Live Photos und der Reisefilm zeigen die gewöhnliche Helligkeit; das Leuchten eines Live Photos
  beginnt nach der Bewegung. Liegt vom Foto nur eine kleine Fassung auf dem iPhone (iCloud, offline), bleibt es gewöhnlich, bis
  das große da ist. Liefert Apples Fotos-Schnittstelle ein Foto ohne sein Leuchten, liest Albumist es aus der Fotodatei, aber nur
  für das Vollbild, langes Drücken und das große Titelbild und nur bis 25 Millionen Bildpunkte; Karten und Kacheln bleiben dann
  gewöhnlich. Ob in Fotos „HDR vollständig anzeigen“ ausgeschaltet ist, kann eine andere App nicht lesen; Albumist richtet sich
  nach Stromsparmodus, Hitze und „Kontrast erhöhen“.

## Ortszeit (Tage, Monate, Jahre)

- Tage, Monate und Jahre eines Fotos sind die der Uhr am Aufnahmeort (Prüfbefund P1-15,
  Entscheidung 19.11.2026). Die Zeitzone nennt online der Ort selbst; offline kommt sie aus dem
  Land, in einem Land mit mehreren Zonen aus dem nächsten Bezugsort (IANA `zone.tab` und die Orte
  in `tools/country_time_zones_extra.txt`). Bis etwa 50 km an einer Zonengrenze kann das offline
  die Nachbarzone sein (Bullhead City in Arizona bekommt die Zeit von Laughlin am anderen Ufer).
  Wo die Uhren früher anders gingen (Indiana bis 2007, North Dakota bis 2010, Teile Russlands),
  kann ein älteres Foto nahe einer solchen Grenze offline eine Stunde daneben liegen. Kaschmir,
  die Golanhöhen und Abchasien haben offline keine Zone (dort gilt die Heimatzone).
- Fotos ohne Ort (auch mit einem Ort nur aus dem Bildinhalt) zählen außerhalb von Reisen in der
  Heimatzone, der Zeitzone des Zuhauses: des in „Dein Zuhause“ gewählten, sonst des gefundenen,
  auch bei einem Update unterwegs (zweite Prüfung von P1-15). Nur solange kein Zuhause bekannt
  ist, ist es die Zeitzone des iPhones bei der ersten Analyse. Die Heimatzone wird gespeichert,
  bleibt auf Reisen und nach „Analyse neu aufbauen“, die Sicherung nimmt sie mit; nach einem
  Umzug in ein Land mit anderer Zeit folgt sie dem neuen Zuhause, sobald Albumist es findet oder
  es gewählt wird. Es gibt nur eine Heimatzone, keine je früherem Zuhause: Fotos ohne Ort aus der
  Zeit vor dem Umzug zählen dann in der neuen. Zwei Zuhause mit etwa gleich vielen Tagen, einen
  halben Tag auseinander (München und Auckland), behalten die Zone, die sie haben: in der Zeit
  des einen hat das andere die meisten Tage, die Zone wechselte sonst mit jeder Analyse. Eine
  gespeicherte Zone, die das System nicht kennt (aus der Sicherung eines neueren iPhones), bleibt
  gespeichert; solange gilt die des iPhones.
- Ein Foto ohne Ort, das eine Reise über seine Zeit hält (aus einer Kamera ohne GPS, ein im
  Messenger empfangenes Bild), zählt in der Zone des Reiseziels: der häufigsten unter den Fotos
  der Reise, auch wenn sie über mehrere Zonen ging. Außerhalb einer Reise gilt für ein Foto ohne
  Ort die Heimatzone, auch wenn es woanders entstand.
- „Nur 2026“ sieht sich die Fotos an, die nach ihrer Uhr in 2026 liegen, so weit ihre Orte bei
  der Analyse bekannt sind. Bekommt ein Foto erst später einen Ort mit einer anderen Zone (online,
  nahe einer Zonengrenze) und rückt dadurch ins Jahr, kommt es mit der nächsten Analyse dazu.
- Weiter in der Zeitzone des iPhones: die Fotos eines Landes (ihre Jahre und Tage), der
  Vorschlag für „Seit wann wohnst du dort?“ und die Tage in der Reise-Werkstatt.
  Ein Foto der Silvesternacht in New York steht also im Album „Dezember 2026“, unter den Fotos
  der USA auf einem iPhone mit deutscher Zeit aber unter 2027. Eigene Zeiträume und Regeln „von–bis“ sind
  feste Zeitpunkte und bleiben es.
- In der Heimatzone, nicht in der Zeit jedes Fotos: die Erkennung von Reisen und Zuhause (welche
  Tage zu Hause waren). Eine Reise ins Ausland wird danach in der Zeit ihres Ziels eingeordnet
  (Tagesausflug, Wochenende, Halte), wie bisher.
- Die Tage einer Reise sind Kalendertage auf der Uhr ihrer Zeitzone, auch in Nächten mit
  Zeitumstellung (Befund Z190): Ein Abend, der nach der Herbst-Umstellung bis 03:59 geht, bleibt
  ein Tagesausflug, und ein Tag, der um 01:00 beginnt (Chile, Azoren, Ägypten), zählt ganz, auch im
  Reisepass, in der Zeitleiste, bei der Fertig-Zeit und auf der Startseite (Befund Z191). Ein
  Datum, das ein Ort beim Wechsel über die Datumsgrenze übersprungen hat (Samoa und Tokelau
  30.12.2011, Teile von Kiribati 31.12.1994, Kwajalein 21.8.1993), zählt dabei mit: Ein Abend über
  diesen Sprung zählt zwei Tage statt einen und ist dann kein Tagesausflug (Befund Z192).
- Ein Foto, das durch die Ortszeit in einen anderen Monat rückt (am Monatsende im Ausland), wird
  dem Album seines neuen Monats zum Ergänzen angeboten; aus dem schon angelegten Album des alten
  Monats nimmt Albumist es nicht heraus.

## Reisen

- Fotos mit dem Ort des Zuhauses mitten in einer Reise (Prüfbefund P1-14, zweite Prüfung):
  ob der Nutzer wirklich zu Hause war oder ein Foto von dort geschickt bekam, zeigt das Foto
  nicht. Geht die Reise weit weg dort weiter, wo sie aufhörte, gilt ein Aufenthalt zu Hause
  nur, wenn man mindestens einen ganzen Tag (24 Stunden) zu Hause sein konnte, vom Ankommen
  nach dem letzten Reisefoto bis zum Aufbruch zum nächsten, je auf dem schnellsten Weg, oder
  wenn das nächste Reisefoto 36 Stunden nach dem ersten möglichen Foto zu Hause kommt: In einem
  ganzen Tag lag eine Nacht, egal wo Mitternacht fällt (Befund Z296, Regel F2; vorher
  entschieden Kalendertage, und dieselben Fotos ein paar Stunden später wurden eine Reise).
  Offen bleiben seltene Fälle: Wer abends nach Hause fliegt, dort übernachtet und nach weniger
  als einem Tag zu Hause wieder am selben Ort fotografiert, bekommt eine Reise statt zwei, auch
  mit Fotos am Abend und am Morgen zu Hause; und ein geschicktes Foto von zu Hause teilt die
  Reise, sobald zwischen zwei Reisefotos ein ganzer Tag zu Hause möglich war (von Rom aus
  26 Stunden 34 Minuten), auch wenn es nur am Nachmittag entstand (dritte Prüfung). Die
  Reise-Werkstatt (Teilen/Zusammenführen) korrigiert beides.
- Zwei weit entfernte Reiseziele ohne Foto dazwischen (Fuchs 16.12.2026, E30-69 (2), Befund Z290): Liegen beide Orte
  mehr als 300 km von zu Hause und mindestens 150 km auseinander, bleiben sie eine Reise, solange höchstens drei
  Kalendertage ohne Foto dazwischen liegen. Der Tag jedes Fotos gilt auf der Uhr seines Ortes, aus der Länge gerechnet
  (eine Stunde je 15 Grad, an der Datumsgrenze nach einer festen Karte auf der richtigen Seite), ohne Netz und bei jeder
  Analyse gleich. Die gesetzliche Uhr weicht davon bis zu drei Stunden ab (Sommerzeit; Spanien und Frankreich auf
  mitteleuropäischer Zeit; der Westen Chinas auf Pekinger Zeit): Ein Foto bis zu drei Stunden nach Mitternacht zählt dann
  für den Tag davor, am anderen Rand einer Zeitzone die letzte Stunde vor Mitternacht für den Tag danach. An der Grenze
  von drei zu vier Tagen entscheidet die Uhrzeit, so will es die Regel (die Regel F2 der Zufallstests hat dort eine
  Ausnahme). Sonst bleiben 72 Stunden: bei Orten unter 150 km auseinander und bei Orten näher als 300 km an zu Hause,
  wo sonst lange Wochenenden mit Tagen zu Hause ohne Foto dazwischen eine einzige Reise würden (Leseart des Bau-Strangs
  nach der Fable-Prüfung, M5, bis Fuchs anders entscheidet). Zwischen zwei Orten, die mindestens 150 km auseinanderliegen,
  trennt seit 22.12.2026 jedes Foto zu Hause, das auf dem Hin- und Rückweg möglich war, auch kurz vor der nächsten
  Abreise (E30-91 R11, Befunde Z294, Z374). Liegen beide Orte näher beieinander oder ist das Foto am Flughafen nahe zu
  Hause entstanden, wo man auch umsteigt (4 km um ihn, auch in einer Wohnung dort), bleibt es bei den 10 Stunden. Die Reise-Werkstatt korrigiert beides.
- Fotos am Flughafen nahe zu Hause (E30-91 R4, `Trip.homeAirport`): Im Reise-Album und in seinen Tagen sind die letzten
  Fotos vor und die ersten nach der Reise, wenn sie im Umkreis von 4 km um einen Flughafen und näher an ihm als am
  Zuhause entstanden, der Weg zum nächsten Reisefoto ein Flug sein kann (ab 173 km) und höchstens ein Tag und die
  Flugzeit dazwischen liegen. Wer jemanden abholt, danach zu Hause kein Foto macht und am nächsten Tag weit wegfährt, hat
  das Foto vom Abholen im Album; wer am Flughafen wohnt, hat dort keins. Ein anderes Foto zu Hause zwischen Flughafen
  und Reise beendet die Reihe, auch ein zugeschicktes. Seit Z391 sind auch die Fotos vom Umsteigen am Heimatflughafen
  mitten in einer Reise im Album, wenn die Reise danach an einem anderen Ort weitergeht (ab 150 km); geht sie dort
  weiter, wo sie war, gelten sie als zugeschickt. Gemessen wird vom letzten Foto der Reise davor zum
  ersten danach, auch wenn es aus dem Flugzeugfenster ist. Wer also auf beiden Seiten ein Foto aus dem Fenster
  oder von einem Ort in der Nähe hat, hat die Fotos vom Flughafen nicht im Album: Das ist von einem Fahrtag mit einem zugeschickten Foto nicht zu
  unterscheiden, und ein fremdes Foto im Album wäre schlimmer. Auf Karte und Film stehen diese Fotos nicht (Fotos zu Hause werden nie gezeichnet), in der
  Fotozahl der Reise schon, und eins kann ihr Titelbild sein.
- Tägliches Pendeln (E30-91 R7): Keine Frage „Bist du hier öfter?“, wenn die meisten Besuche an einem Ort an einem Tag
  beginnen und enden, in Wochen mit mindestens drei solchen Tagen. Wer nur an zwei Tagen je Woche pendelt, wird gefragt,
  ebenso, wer in diesen Wochen zu Hause nur morgens fotografiert: Dann ist jede Arbeitswoche ein Aufenthalt.
- „Kein Zuhause“ (E30-106 Regel 1, Befund Z360): Das Leben im Wohnmobil ist eine Reise, die man teilen kann. Als Zuhause
  zählt dann nur noch ein Ort, an dem man mindestens zwei Monate und die Hälfte der Zeit war. Reichen die Fotos selbst
  noch keine zwei Monate zurück, ist darum auch der Alltag eine Reise. Wer das nicht will, teilt oder verbindet in der
  Reise-Werkstatt.
- Ein paar Stunden am Flughafen und zurück (E30-106 Regel 5, Befunde Z361, Z388, Z389) zählen weder als Land noch als
  Stadt und geben kein Stadtalbum, auch im Heimatland: wenn alle Fotos dort höchstens 1,5 km vom Mittelpunkt des
  Flughafens und innerhalb von sechs Stunden entstanden und das Zuhause mehr als 173 km entfernt ist. Ein Tag in der
  Altstadt neben dem Flughafen (Salzburg, Innsbruck) bleibt so ein Besuch. Das gilt für jede Reise, die in keinem dritten
  Land war. Fotos im Heimatland, zum Beispiel am Abflughafen, Fotos aus dem Flugzeug und Stunden an einem Flughafen im
  Ausland ändern daran nichts. Der Preis: Ein Tag an vielen großen Flughäfen zählt als Besuch, weil ihr Terminal weiter vom
  Mittelpunkt liegt (Frankfurt, Madrid, Hongkong, Stuttgart), auch ein langer Umstieg dort auf einer Reise, die sonst nur im
  Heimatland oder an Flughäfen war. Wer für wenige Stunden in eine Stadt fliegt, die noch näher an ihrem Flughafen liegt
  (Gibraltar), tippt das Land im Reisepass an. War die Reise auch in einem dritten Land, gilt der Halt als Umstieg, wenn
  alle Fotos dort höchstens 4 km vom Flughafen und innerhalb eines Tages entstanden: Auch ein Tag in Salzburgs Altstadt
  zwischen zwei Flügen zählt dann erst nach einem Tipp. Auf einer Kreuzfahrt ist ein Tag in einem Hafen neben dem Flughafen
  ein Besuch, auch wenn der nächste Hafen weit weg ist (Befund Z600): Über 300 km gelten nur als geflogen, wenn es schneller
  ging als mit dem schnellsten Kreuzfahrtschiff (50 km/h) oder der Halt nur ein paar Stunden am Flughafen dauerte. Der Preis:
  Ein Tag in einer Stadt an ihrem Flughafen zwischen zwei Flügen zählt als Besuch, wenn die nächsten Fotos davor oder danach
  erst Tage später entstanden. Ab fünf Fotos schlägt Albumist den Tag am Flughafen weiter als
  eigene Reise vor, auch wenn bis zur Hälfte seiner Fotos im Heimatland abseits eines Flughafens entstand. Mit weniger Fotos
  ist er keine Reise, und die Fotos zählen für das Album ihres Orts wie andere. Wer auf einer längeren Reise umsteigt, kann
  für die Stadt am Flughafen selten noch ein Stadtalbum bekommen.
- „Warst du hier?“ (E30-173, E30-174, 28.12.2026): Jedes Land mit einem Foto am Boden, das nicht von selbst zählt, steht als blasser Stempel
  im Reisepass: zu wenige Fotos, keine Reise, nur ein Umstieg oder nur vom Wasser aus. Ein Tipp zählt es überall, eine Reise entsteht dadurch
  nicht, und in der Liste der Orte ändert sich nichts. Hat eine Reise nur ein oder zwei Aufnahmen aus dem Land oder stieg man dort nur um, zählt es nach
  dem „Ja“ auch in ihrem Film (Z789). Dasselbe Foto mehrmals geladen ist eine Aufnahme (Z778). Zählt ein „Ja“ ältere Fotos
  ohne Reise mit, war das Land schon in deren Jahr neu: Der Atlas bietet dieses Jahr nur an, wenn darin auch eine Reise begann, und die Reise danach
  bekommt weder den Stempel auf ihrer Karte noch „Neues Land!“. Vom Wasser aus gilt ein Land bis zwölf Seemeilen vor seiner Küste, nach der
  Karte im iPhone und nur, wenn für das Foto feststeht, dass es in keinem Land liegt. Nie gefragt wird nach dem Land deines Zuhauses, auch
  eines früheren, nach umstrittenen Gebieten, Bildschirmfotos und Fotos aus dem Flugzeug. Ein falscher Ort in einem Foto (etwa aus einer
  Nachricht) fragt also auch; „Nein“ nimmt die Frage weg.
- Fotos ohne Ort einer Reise („Vielleicht passend“) in eigenen Alben (A160 F13, Befund Z297): Sie zählen in einem Album
  nur bis zur Zahl seiner Reisefotos als Teil der Reise. Ein Album mit wenigen Reisefotos zwischen vielen Fotos ohne Ort
  (eine Feier, ein Chat) bleibt darum ein fremdes Album, und die Reise bekommt ihr eigenes. Hält ein eigenes Album die
  Reise schon ganz, legt Albumist dort keine angenommenen Fotos ohne Ort nach, die dem Album fehlen; das geht von Hand in
  Fotos. Beim Album eines regelmäßig besuchten Ortes zählen sie im eigenen Album nie mit (Z367): Trägt es einen anderen
  Namen und enthält neben allen Fotos des Ortes viele ohne Ort, nennt Albumist es nur „möglicherweise passend“ und legt,
  wenn man es nicht auswählt, ein eigenes Album an.
- Reisen als Alben (A102): Fotos hängt neue Alben hinten an einen Ordner; die neueste Reise steht im
  Ordner ihres Landes also unten, nicht oben (Befunde-Liste S-41, Kandidat für 1.0.1).
- Urlaube am selben Ort bei wenigen Fotos zu Hause (Befunde Z193, Z207, Z218, Z219, Z223, Z231, Z255; Entscheidung Fuchs
  15.12.2026, E30-53 „Nie ausblenden, nachfragen“): Jeder Urlaub an einem Ort, an den man immer wieder fährt, ist eine
  Reise, auch der vierte und jeder weitere im Jahr; ab der vierten Ankunft binnen eines Jahres fragt „Bist du hier
  öfter?“, auch wenn die Ankünfte nur Tage auseinanderliegen (Befund Z232, Fuchs 15.12.2026, E30-58: „28-Tage-Grenze
  streichen“; Test `fourStaysCloseTogetherAreFourTripsAndAskedAbout`). Hängt eine Reise ohne Foto zu Hause
  dazwischen an eine andere an („Japan & Spanien“), zählt jedes ihrer Ziele als eigene Ankunft (E30-73, Befund Z266,
  Test `theFourthArrivalCountsAlsoAsPartOfATripToTwoPlaces`): ein Ort mit mindestens einem Tag (dort die meisten Fotos
  des Tages), ab 150 km von den anderen Zielen; ein Ausflug näher am Urlaubsort und ein Umstieg ohne eigenen Tag zählen
  nicht eigens. Gefragt wird dann auf den Reisen dorthin und auf der Startseite, auf der gemeinsamen Reise mit dem
  Namen des Orts („Bist du öfter in Barcelona?“), denn „hier“ wäre dort ihr Hauptort; einen Ort ohne Stadtnamen
  fragt sie wie die Startseite nicht. Ein Ort, an dem man nie vor allem war, nur als Nebenziel von Reisen wie der Abend
  beim Umsteigen vor jedem Urlaub, wird nicht gefragt (Test `anEveningOnTheWayIsNotAskedAbout`); man kann ihn unter
  „Dein Zuhause“ als Ort hinzufügen. „Keine Reise, hier bin ich öfter“ meint auf jeder Reise ihren Hauptort und steht nicht im
  Menü, solange ihre Karte nach einem Ort fragt (Test `notATripOnATripToTwoPlacesMarksItsOwnPlace`). Fragt eine Reise nach beiden
  Zielen, kommt nach „Nein“ zum Hauptort die Frage zum anderen Ziel auf dieser Reise erst mit der nächsten Analyse (auf
  dessen eigenen Reisen und der Startseite steht sie gleich); ein Album, das Reisen sammelt, fragt nur nach dem Ort, an dem
  seine Reisen vor allem waren (Befund Z299). Eine Reise, die man in der Reise-Werkstatt teilt, ist dabei eine
  Ankunft (Test `aHolidaySplitByHandIsOneStay`). „Ja“ nimmt die Aufenthalte dort aus den
  Reisen, „Nein, das sind Reisen“ hält sie als Reisen, auch wenn man
  im Jahr darum mehr dort ist als zu Hause (Z219), nur nie am Ort, an dem man über die ganze Mediathek am meisten ist:
  Ein „Nein“ an der eigenen Stadt ändert so nichts (Tests `theAnswerNoForTheHomeTownChangesNothing`,
  `theAnswerNoForThePlaceTheUserIsMostAtChangesNothing`). Zieht man an einen Ort, zu dem man „Nein“ gesagt hat, bleiben
  die Aufenthalte dort Reisen, bis man ihn unter „Dein Zuhause“ als Zuhause wählt oder dort als Ort hinzufügt (Befund
  Z224, Test `aMoveToThePlaceAnsweredNoKeepsItsStaysTrips`). Die Antwort „Ja, hier bin ich öfter“ gilt für alles im Umkreis, auch für
  Urlaube wenige Kilometer daneben (Befund Z216), und zwei Orte binnen 15 km zählen für die Rückfrage als einer (Befund Z217). Ein
  zweiter Ort, keine 30 km vom Zuhause, ist nie eine Reise (Test `aSecondPlaceNearHomeIsNoTrip`).
- Zuhause aus den Fotos (A249, `HabitualArea`, seit 30.12.2026 eine Regel statt vieler Ausnahmen): Zu jeder Zeit wohnt man an einem Ort.
  Zuhause kann ein Ort sein, an dem man einmal fünf Wochen am Stück war (jeder Fototag steht für die Woche um ihn, nie mehr als drei Wochen
  ohne Foto dort) oder zu dem man über mindestens vier Monate eines Jahres verteilt immer wieder kam: mindestens fünfmal für höchstens vier
  Tage oder öfter als alle zwei Monate. Dieselbe Ferienwohnung in allen Schulferien ist damit keins. Welcher dieser Orte wann das Zuhause
  war, entscheidet die Zeit dort, nicht die Zahl der Fotos oder Fototage; ein Umzug zählt erst, wenn dadurch mindestens fünf Wochen mehr zu
  Hause liegen. Bis zu einem Jahr anderswo mit Rückkehr ist eine Reise (E30-83), ebenso ein Ort, von dem man binnen zwei Monaten weiterzog
  (E30-106, Test `weeksInEachCityAreAJourney`). Die Sollwerte stehen fest, bevor die Regel sie sah: 91 erfundene Lebensläufe, je mit und
  ohne Antwort auf „Dein Zuhause?“ (Test `HomeLives`). Diese Grenzen bleiben. In allen hilft die Antwort auf „Dein Zuhause?“ sofort, mit
  einem Tag bei „Seit wann“ für die Zeit ab diesem Tag; davor entscheiden weiter die Fotos (Test
  `weekendsInOneTownCountAsHomeUntilTheAnswer`):
  - Reichen die Fotos keine fünf Wochen zurück oder gibt es vom Zuhause weniger als fünf kurze Abschnitte, zum Beispiel nur vier Wochen in
    jedem Sommer, nimmt Albumist kein Zuhause an (E30-172: Urlaube sind immer Reisen). Bis zur Antwort kann so auch ein Tag zu Hause eine
    Reise sein; gefragt wird nach dem Ort, an dem man am meisten war (Tests `holidaysAloneAreAllTrips`, `aNewLibraryHasAHomeAfterFiveWeeks`,
    `aHomePhotographedInOneBlockAYearStaysHomeBesideHolidaysInOneTown`, `aHomePhotographedInOneSeasonIsAskedAbout`).
  - Wer nichts zu Hause fotografiert, aber mindestens fünfmal für zwei bis vier Tage in derselben Stadt war, über das Jahr verteilt: So
    sieht auch ein selten fotografiertes Zuhause aus, darum gilt die Stadt bis zur Antwort als Zuhause (Test
    `weekendsInOneTownCountAsHomeUntilTheAnswer`). Ebenso ein Urlaub von fünf Wochen und mehr an einem Ort oder ein Ort, an dem man sechsmal
    im Jahr Urlaub macht. Und wer zu Hause nur alle paar Monate eine Woche lang fotografiert, daneben aber ein halbes Jahr lang vier Tage je
    Woche anderswo: Dann gilt der andere Ort (Test `theDaysAtHomeBesideAWeeklyCommuteAreNoHolidaysOnceAnswered`).
  - Die ersten fünf Wochen nach einem Umzug sind eine Reise, solange noch nicht mehr Fotos vom neuen Ort da sind; danach nicht mehr. Wer in
    dieser Zeit noch oft am alten Ort ist, wartet länger, bis der neue fünf Wochen mehr hat (mit zwei Abenden je Woche dort bis zu zwölf).
    Sind an einem Tag Fotos an beiden Orten, zählt der, an dem das letzte Foto des Abends entstand; ohne Foto am Abend zählen beide.
  - Wer immer wieder zwischen zwei Orten hin und her fährt, für den bleibt die Erkennung, wie sie bis zum 30.12.2026 für alle war
    (`HomeRule`, `CommuterArea`): Aus den Fotos lässt sich nicht sicher sagen, welcher der beiden Orte das Zuhause ist, und jede Regel dafür
    machte in anderen Lebensläufen Wochenenden daheim zu Reisen. Das sind alle Mediatheken, in denen man viermal in höchstens 13 Wochen vom
    einen Ort zum anderen kam (Orte ab 20 km Abstand), irgendwann in der ganzen Zeit: Arbeit in einer anderen Stadt, auch wenn man nur jedes
    zweite oder dritte Wochenende heimfährt, ein Partner oder eine Wohnung für die Wochenenden, jeden Monat ein Wochenende bei den Eltern,
    tägliches Pendeln mit Fotos bei der Arbeit, nach einem Umzug oft in der alten Stadt (Tests `WeeklyReturnsTests`). Für sie gilt weiter:
    - Die Wochen bei der Arbeit sind Reisen mit „Bist du hier öfter?“, ein „Ja“ beendet sie (Fuchs 16.12.2026, E30-72; Tests
      `WeeksToAndFroTests`, `aWeeklyCommuteIsAskedAbout`). Fuchs will, dass für solche Pendler nach zwei Monaten beide Orte Zuhause sind,
      von selbst und ohne eine Frage in der App (30.12.2026, E30-226). Das ist noch nicht erfüllt: Zeit und Ort der Fotos allein reichen
      dafür nicht.
    - Zwei Wohnungen im Wechsel, eine Woche hier und eine dort: Die Wochen am zweiten Ort sind Reisen mit Rückfrage (Test
      `aWeekHereAndAWeekThere`).
    - Wer umgezogen ist und jedes zweite oder dritte Wochenende in der alten Stadt verbringt, bekommt dafür keine Reisen (Test
      `weekendsInTheOldTownEverySecondOrThirdWeekAreNoTrips`).
    - Wer nur jedes zweite oder dritte Wochenende heimfährt, für den gilt der Arbeitsort als Zuhause, sobald er länger dort arbeitet, als er
      vorher daheim gewohnt hat; dann sind die Wochenenden daheim Reisen, bis zur Antwort. Vorher nicht (Test
      `aWeekendAtHomeEverySecondOrThirdWeekIsAtHome`).
    - Endet das Pendeln mit einem Umzug an den Arbeitsort, sind die Wochen davor keine Reisen mehr (Test
      `weekendsAtHomeStayAtHomeWhateverComesAfter`). Ist man mehr dort als zu Hause oder länger als ein Jahr, ist der Ort Alltag ohne Frage
      (Befund Z260).
    - Endet die Mediathek an einem Arbeitstag, können Tage zu Hause Reisen sein; sie verschwinden mit dem nächsten Foto daheim. Umgekehrt
      nach einem Umzug: Ist das neueste Foto in der alten Stadt, sind die Tage am neuen Ort Reisen mit Rückfrage (Befund Z259, Test
      `afterAMoveTheNewHomeIsAskedAboutWhileTheNewestPhotoIsAtTheOldOne`).
    - Fotos bei der Arbeit und zu Hause am selben Tag können Reisen ergeben (Tests `aDailyCommuteGoingOnIsNoTrip`,
      `aCommuteWithFewWeekendsPhotographedIsNoTrip`, `aCommuteWithAPhotoADayAtHomeIsNoMove`).
    - Wer jeden Monat am selben Ort ist und dort mehr fotografiert als zu Hause, dem fehlt ein Teil dieser Besuche; „Nein, das sind Reisen“
      oder „Dein Zuhause“ bringt sie zurück (Befund Z226, Tests `theAnswerNoKeepsThePlacesStaysTrips`,
      `theAnswerNoLeavesTheOtherPlaceToItsOwnQuestion`, `monthsMostlyAtAnotherPlaceAreTripsOnlyWhenTheUserSaysSo`). Zieht er an diesen Ort,
      können Tage am neuen Wohnort Reisen sein (Befund Z224, Tests `aMoveToThePlaceAnsweredNoKeepsItsStaysTrips`,
      `everydayLifeAfterAMoveToAPlaceAnsweredNoIsNoTrip`).
    - Auch was die neue Regel an anderen Stellen behebt, fehlt ihnen: Wer nur im Urlaub fotografiert hat und dann zu pendeln beginnt, für
      den kann ein mehrmals besuchter Urlaubsort wieder als Zuhause gelten; diese Urlaube sind dann keine Vorschläge mehr. „Dein Zuhause“
      hilft sofort.
  - Fängt jemand an zu pendeln oder kommt das Update, ändert sich dadurch kein Album und keine Reise, die der Nutzer gewählt oder benannt hat:
    Sie wird weiter so gefunden wie vorher, mit späteren und ohne gelöschte Fotos, bis er sie abwählt oder ihr Album entfernt (Tests
    `HomeRuleChangeTests`, `HomeRuleChangeCasesTests`). Urlaube, die in ihr liegen, sind so lange keine eigenen Vorschläge. Zurück wechselt die Erkennung nicht, solange die
    Fotos in der Mediathek sind; löscht man die Fotos vom Pendeln oder gibt unter „Ausgewählte Fotos“ nur einen Teil frei, kann sie es, und
    auch dann bleiben diese Reisen.
  - Auch sonst sind Besuche immer Reisen, ab der vierten Ankunft mit „Bist du hier öfter?“ (Fuchs 16.12.2026, E30-72: „Immer Reisen, mit
    Rückfrage“): die ersten Wochenenden in der alten Stadt nach einem Umzug (Test `theFirstWeekendsInTheOldTownAreTrips`), Wochenenden bei
    den Eltern (Test `aPlaceOfOneDayYearsAgoIsNoHome`), ein Sommer am See mit einem Tag zu Hause je Woche (Test
    `aSummerAtTheLakeWithADayAtHomeEveryWeek`). Alltag ohne Frage ist auch ein Ort, an dem man länger als ein Jahr zwei Fototage je Woche
    hat, oder wenn man an drei Tagen je Woche an beiden Orten fotografiert (E30-91 R7).
  - In den Tagen eines Umzugs, höchstens drei Wochen, sind beide Orte Zuhause: an den Tagen mit Fotos in beiden Wohnungen und an denen nach
    dem letzten Tag am alten Ort. Wer in dieser Zeit eine Wohnung sucht und nicht mehr heimfährt, bekommt dafür keine Reise.
  - Wer auswärts arbeitet und zu Hause so selten fotografiert, dass kein Hin und Her zu sehen ist, für den gilt nach rund drei Monaten der
    Arbeitsort als Zuhause, und die Tage zu Hause sind Reisen, bis zur Antwort. In rund 14.000 erfundenen Lebensläufen war das und Ähnliches
    neunmal deutlich schlechter als vorher. Ebenso, wer im Wechsel jeweils drei bis sechs Wochen auswärts und daheim ist (Schichten auf See,
    Montage): Mit 28 Tagen im Wechsel wurden in 12 von 54 erfundenen Mediatheken Wochen daheim zu Reisen.
  - Ist man nach den Tagen um die Fototage mehr an einem Urlaubsort als zu Hause, gilt der Urlaubsort als Zuhause: zu Hause nur alle 30 Tage
    ein Foto und neun oder zehn Urlaube von acht Tagen im Jahr am selben Ort, oder alle 21 Tage und zehn (Befund Z223, Test
    `holidaysAtOnePlaceAreTripsHoweverRarelyHomeIsPhotographed`). Ebenso, wer zu Hause nur selten fotografiert und jeden Monat an einem
    anderen Ort ist: Dann sind die Tage zu Hause Reisen, mit Rückfrage (Tests `aHomeWithFewerPhotoDaysThanAPlaceVisitedMonthlyIsAskedAbout`,
    `weeksAtHomeBetweenWeeksAtWorkAreAskedAbout`).
  - Kurz nach einem Umzug in eine Stadt, die man nur einmal im Monat fotografiert, kann ein Besuch in der alten Stadt fehlen (Test
    `aVisitToTheOldHomeAfterAMoveWithFewPhotosCanBeMissing`).
  - „Kein Zuhause“ und je drei Monate in jeder Stadt: Die erste und die letzte am Rand der Mediathek zählen als Zuhause (Befund Z776).
- Regelmäßige Orte (A274, E30-229, E30-235; bisher nur in Fuchs' eigenen Builds, `AppModel.findsRegularPlaces`): Wer von zu Hause alle zwei bis
  drei Wochen an denselben Ort kommt (mindestens fünf Ankünfte, in der Mitte höchstens 24 Tage auseinander, über vier Monate) und dort an derselben
  Stelle übernachtet, ist auch dort zu Hause; ebenso, wer zwei Monate lang jede Woche kommt, auch ohne feste Stelle. Besuche in dieser Zeit
  (`RegularPlaces`) sind dann keine eigenen Reisen mehr: Ihre Fotos kommen ins Album der Stadt, wie es kurze Besuche schon immer tun, die eine
  Gewohnheit sind (E30-50). Gefunden werden die Reisen wie bisher, nur die Vorschläge ändern sich. Gemessen an 16.000 zufälligen Menschen: 131 mit
  einem solchen Ort, 40 von 41 davon richtig nach unabhängigen Lesern und keiner klar falsch. Durch die ganze App-Logik haben 56 von 91 danach
  weniger Reisen, niemand mehr, und jedes Foto, das in einem Vorschlag stand, steht noch in einem. Eine Antwort des Nutzers für den Ort gilt
  immer, „Nein, das sind Reisen“ in „Dein Zuhause“ nimmt ihn zurück. Grenzen:
  - Besuche alle vier Wochen und seltener bleiben Reisen, so gut man den Ort auch kennt (Test `everyLifeHasItsTrips`).
  - Wer von dort weiterfährt und woanders übernachtet, ist auf Reisen: Die Reise bleibt ganz, samt den Tagen dort (Test
    `whoGoesOnFromThereIsOnAJourney`). Sagt der Nutzer „Ja, hier bin ich öfter“, beginnt sie erst nach dem Besuch. Ein Tagesausflug von dort
    gehört zum Besuch. Wer in der Gegend war, aber an keinem Tag an der Stelle selbst (5 km), hat eine Reise (Test `daysOutFromThere`). Bleibt
    neben den Besuchen eine Reise dorthin stehen, sind ihre Fotos auch im Album der Stadt, wie bei jeder Stadt.
  - Will der Nutzer das Album der Stadt nicht („Nicht jetzt“, oder in Fotos gelöscht), bleiben die Besuche Reisen: Sonst wäre für ihre Fotos
    nichts mehr vorgeschlagen (Test `whoDoesNotWantTheTownsAlbumKeepsTheTrips`). Dasselbe gilt, wenn dieses Album aus einem anderen
    Grund nicht offen ist oder ein Foto eines Besuchs in keinem Album eines Ortes stünde; das wird am Ende jeder Analyse nachgesehen (Test
    `aVisitNothingOffersIsATrip`). Auch eine Reise, aus der er ein Foto herausgenommen hat, bleibt. Nimmt er ein Foto aus dem offenen Album der
    Stadt, steht es in keinem anderen Vorschlag, wie bei kurzen Besuchen schon immer.
  - Mediathek mit dem Partner geteilt: Passen mehr als ein Viertel der Aufenthalte nicht zu den Fotos zu Hause (so schnell ist niemand), sind es
    Fotos von jemand anderem, und es bleibt bei Reisen (Test `thePhotosOfASharedLibraryMakeNoPlace`). Ist die Wohnung des Partners nah (rund
    100 km und weniger) oder gibt es in der Zeit wenige Fotos von zu Hause, sind seine Fotos nicht von eigenen zu unterscheiden: Dann gelten auch
    die eigenen, seltenen Besuche dort als regelmäßig, bis der Nutzer „Nein, das sind Reisen“ tippt.
  - Ein weiterer Besuch kann einen Ort auch wieder zurücknehmen, zum Beispiel ohne Nacht oder in einer anderen Wohnung, wenn es vorher knapp war.
  - Eine Ferienwohnung oder ein Dauercamper alle zwei bis drei Wochen zählt ebenso, auch wenn es sich wie Urlaub anfühlt. Hotels nicht: Dort ist
    man jedes Mal an einer anderen Stelle, außer man kommt jede Woche.
  - Ohne Zuhause, mit weniger als fünf Besuchen, ohne Fotos am Abend oder Morgen oder nur mit ungenauen Orten findet Albumist keinen.
  - Ein gefundener Ort wird mit jeder Analyse neu geprüft, auch von dem Zuhause aus, von dem er gefunden wurde: So kommt und geht er nicht, wenn
    die Fotos inzwischen ein anderes Zuhause zeigen (Test `aPlaceIsAskedForAgainFromItsHome`). Sprechen die Fotos vom Ort selbst nicht mehr
    dafür, sind die Besuche wieder Reisen, und die Startseite sagt, dass sich Vorschläge geändert haben.
  - Reisen dorthin, die der Nutzer gewählt, benannt, verbunden oder geteilt hat oder zu denen es ein Album gibt, bleiben Reisen (Tests
    `anUpdateLeavesWhatTheUserDecided`, `aTripJoinedOrSplitStays`). Wird das Album rückgängig gemacht, ist es ein Besuch wie die anderen.
  - Zieht jemand an den Ort, steht er nicht mehr unter „Andere Orte“, denn dann ist er „Dein Zuhause“. Die Besuche vorher sind keine Reisen;
    zurücknehmen lassen sie sich dann nicht einzeln. Eine frühere Wohnung als Ort steht dort weiter mit „Nein, das sind Reisen“.
- Routine-Besuche nur binnen eines Jahres (E30-50): Bei halbjährlichen kurzen Reisen an denselben Ort
  entscheidet ein Tag, ob drei davon binnen 365 Tagen beginnen (24.12.2024 bis 24.12.2025 sind 365 Tage,
  über den Schalttag, 24.12.2023 bis 24.12.2024, sind es 366). Sind Tagesausflüge und Städte-Alben aus (nicht ab
  Werk), stehen drei seltene Tagesausflüge an einen Ort in keinem Album. Teilt man eine Reise in der Reise-Werkstatt in
  drei kurze Teile, gelten sie als Routine-Besuche und kommen in das Album des Ortes (Befund Z271).
- Album eines Ortes mit Reisen und anderen Fotos (Befund Z269, E30-58 „andere Schwellen unverändert“): Es nimmt nur Reisen
  ab 10 Aufnahmen auf. Eine kleinere Reise zum selben Ort (5 bis 9 Aufnahmen) hat ihr eigenes Album, steht aber nicht im
  Album des Ortes (Test `thePlaceAlbumOfRepeatedTripsKeepsItsLimit`). Liegen alle Fotos des Ortes in Reisen, gibt es sein
  Album seit dem 23.12.2026 nicht mehr (E30-116); ein schon angelegtes bleibt in Fotos und bekommt keine neuen Fotos, bis
  der Ort wieder welche hat, die zu keiner Reise gehören. Eine Reise mit „Nicht jetzt“ zählt dabei weiter als Reise: Wer
  sie zurückstellt, bekommt auch kein Album ihrer Stadt. Das gilt auch für einen häufigen Ort ohne Namen, dessen Fotos alle
  in Reisen liegen („Häufiger Ort in Rom“, ein Ferienhaus); hat der Nutzer ihn benannt oder gewählt, bleibt er.
- Reise geteilt oder zusammengelegt und „Dein Zuhause“ geändert: Wird das Zuhause geändert, bevor die Teilung in den Vorschlägen steht, wendet
  Albumist zuerst die Teilung an, dann das Zuhause (Z564, 28.12.2026). Umgekehrt bleibt eine Grenze: Eine gewählte Reise, die seit einem neuen
  Zuhause so gehalten wird, wie sie war, nimmt ein späteres Teilen oder Zusammenlegen nicht an, bis ihr Album angelegt oder sie abgewählt ist (Z573).
- „Nicht jetzt“ aus einem älteren Build (Z648, 28.12.2026): Es merkte sich nicht, zu welchen Fotos es gesagt wurde. Hat es damals schon einen
  ganzen Urlaub mit versteckt, dessen Fotos erst später kamen, bleibt der versteckt, bis man „Abgelehnte Vorschläge wieder zeigen“ antippt.
  Dasselbe gilt für ein damals gelöschtes Album; das lässt sich nicht zurückholen. Seitdem gelten beide nur für die Fotos, die der
  Vorschlag oder das Album hatte.
- Eine abgelehnte Reise zerfällt in zwei (Z703, 28.12.2026): Kommen Fotos dazu, die sie teilen, bleiben beide Teile weg. „Abgelehnte Vorschläge
  wieder zeigen“ in den Einstellungen holt beide zurück, einen allein kann man dort nicht wählen. Teilt man sie selbst oder ändert man „Dein
  Zuhause“, wird der kleinere Teil vorgeschlagen, wie bisher; ebenso, wenn sie genau in dem Lauf nach „Analyse neu aufbauen“ oder nach dem
  Zurückholen der Sicherheitskopie zerfällt (Albumist weiß dann nicht mehr, was zuletzt zu sehen war) oder wenn man „Nicht jetzt“ in den Sekunden
  antippt, in denen die neuen Vorschläge schon entstehen. Umgekehrt bleibt eine offene Reise daneben mit weg, wenn ihre Fotos im Lauf davor nicht zu
  sehen waren (begrenzter Zugriff) und die neuen Fotos gerade in diesem Moment die Lücke zu ihr schließen.
- Albumist neu installiert, ohne Sicherheitskopie (A178): Hat der Nutzer das Album einer Reise umbenannt und hat sich die Reise
  seither deutlich verändert, erkennt Albumist beides nicht mehr als dasselbe und schlägt für die Reise ein neues Album vor.
- Das Album regelmäßiger Besuche in einer Stadt, die zugleich Bundesland ist (Hamburg, Berlin, Wien; A178): Baut der Nutzer die
  Analyse neu auf und kennt Albumist danach erst das Land, weil „Orte online genauer bestimmen“ aus ist oder noch nicht
  antwortet, schlägt es so lange ein neues Album mit Zeitraum vor („Hamburg 2025–2026“), statt das der Stadt zu ergänzen. Das
  Album eines Landes gleichen Namens („Salzburg“) darf das der Stadt nie füllen, und beides lässt sich dann nicht unterscheiden.
- Zeitraum im Namen eines neuen Albums neben einem gleichnamigen (E30-90 Punkt 16, Befund Z306): Er sagt, von wann bis wann
  die Fotos beim Anlegen waren. Wächst das Album später („Rom 2024–2025“ um Fotos von 2026), bleibt der Name, denn Albumist
  benennt kein Album von selbst um. Bis zur ersten Analyse nach dem Update kennen gespeicherte Vorschläge ihren Zeitraum noch
  nicht; so lange bekommt das neue Album eine Zahl („Rom (2)“). Auch Fotos, die der Nutzer aus dem Vorschlag genommen hat,
  zählen für den Zeitraum mit. Auf einem neuen iPhone ohne Albumists Aufzeichnungen gilt „Portugal 2019–2024“ wegen der
  Jahre im Namen als Teil: Kommen Fotos dazu, legt Albumist „Portugal 2019–2025“ an, statt es zu ergänzen.
- Ein Album, das nach einem abgebrochenen Plan leer blieb und erst später in Fotos auftaucht, füllte Albumist bisher über den
  Namen. Seit E30-90 Punkt 16 zählt ein leeres gleichnamiges Album nicht mehr: Der Vorschlag bekommt dann ein zweites mit
  Zeitraum, das leere bleibt (nur gelesen, nicht nachgestellt; kein Foto ist falsch).
- Routine-Besuche an einem Ort ohne Namen (Befund Z251, E30-69): Sie bleiben einzelne Reisen „Unbekannter
  Aufnahmeort, …“, wie ein einzelner Besuch dort; ein Album des Ortes gibt es ohne Namen nicht. Darum gilt auch, was
  für einen einzelnen Besuch gilt: Besuche mit weniger als 5 Aufnahmen mit Ort (E30-58), und Tagesausflüge, solange
  sie aus sind, stehen in keinem Vorschlag. Ein Besuch, der zum größten Teil (60 %) an einem benannten Ziel mit Album war, bleibt dessen
  Routine-Besuch; seine wenigen Fotos am Ort ohne Namen (zwei Fotos von der Fähre) kommen mit in dessen Album, ebenso die
  an einem zweiten regelmäßigen Ziel, das für ein eigenes Album zu wenige Fotos hat (Z330; vorher in keinem Vorschlag).
- Ein Foto in zwei Ortsalben (Z330): Hat der Nachbarort ein eigenes Album (20 Fotos ab Werk, oder selbst öfter besucht),
  steht ein Foto von dort, aufgenommen während eines Besuchs in der Stadt, in beiden Alben: im Album der Stadt, weil es
  die Besuche ganz hält (E30-50), und im Album des Orts, an dem es entstand. So ist es auch bei einer Reise und dem
  Album ihrer Stadt. Mit „Länder als eigene Alben“ (nicht ab Werk) kann das Album der Stadt nach dem Dazunehmen dieselben
  Fotos halten wie das seines Landes; beide bleiben stehen.
- „Seit wann wohnst du dort?“ schlägt den ersten Einzug vor, auch nach einer Zeit woanders und zurück (E30-77), aber
  nur nach höchstens einem Jahr woanders, an derselben Grenze, an der die Analyse eine Zeit weg von einem Umzug
  unterscheidet. Nach mehr als einem Jahr ist die Rückkehr der Vorschlag, sonst würden die Jahre woanders nach „Stimmt“
  eine einzige Reise (Test `backAfterYearsElsewhereStartsTheStayAtTheReturn`). Gezählt wird vom ersten bis zum letzten
  Tag woanders, wo auch immer: 350 Tage im Ausland und drei Wochen Reise danach sind mehr als ein Jahr, die Rückkehr
  wird vorgeschlagen, die Reisen bleiben dieselben (die Analyse zählt das Jahr an einem Ort). Bleibt ohne Folgen für die
  Reisen, aber mit einem anderen Monat: Sind die ersten Fotos ein Semester am neuen Ort, dann Monate am alten, wird der
  Beginn des Semesters vorgeschlagen (wie bei einem Jahr weg von zu Hause und zurück, Welt G4 `temporary-364`), ebenso
  der erste Tag, wenn die ersten Fotos ein Besuch und danach bis zu 90 Tage am alten Ort sind; die Analyse macht die
  Zeit am alten Ort in beiden Fällen auch ohne Datum zu einer Reise. Ein Urlaub von zwei oder drei Wochen in den ersten
  drei Wochen nach dem Umzug verschiebt den Tag hinter den Urlaub, im selben Monat. Wer nur am Wochenende am gewählten
  Ort fotografiert und unter der Woche woanders, oder zu Hause alle vier Wochen und jedes zweite Wochenende am selben Ort
  woanders, bekommt wie bisher einen späten Tag (Fable Runde 1, P6, P19). Noch nicht erfüllt (Befund Z281): Wer am
  alten Wohnort seltener als alle drei Wochen oder nur an wenigen Tagen fotografiert, bekommt nach einem Umzug einen
  Besuch am neuen Ort vor dem Umzug als Beginn vorgeschlagen (in der Testwelt März statt Juli; in Zufallswelten mit
  Fotos an 5 % der Tage 6 von 80). Der Monat steht in der Frage und lässt sich ändern. Ebenfalls offen (Befund Z283,
  Analyse): Besuche von ein paar Tagen am künftigen Wohnort vor dem Umzug sind oft keine Reise, mit und ohne Datum; bei
  Fotos zu Hause jede Woche oder seltener meist keiner. Ebenso offen (Befund Z286): Zwei Wochen oder mehr am alten
  Wohnort im ersten Jahr nach dem Umzug machen das Ende dieses Besuchs zum Vorschlag, einen späteren Monat; die Reisen
  bleiben dieselben (Test `weeksInTheOldTownWithinAYearOfTheMove`). Jahre an einem anderen Wohnort enden mit der
  Rückkehr, auch mit Besuchen hier mehrmals im Jahr; der erste Tag hier danach kann ein Besuch kurz vor der Rückkehr
  sein (ein paar Tage früher, dieselben Reisen). Noch offen bei sehr wenigen Fotos (Fable Runde 3, je 40
  Zufallswelten): Mit Fotos an 3 % der Tage, also an rund elf Tagen im Jahr, die Hälfte davon in der Stadt, und
  Besuchen hier zu Weihnachten, im April und im August oder jedes Quartal liegt der Vorschlag in 14 und 18 von 40 mehr
  als ein Jahr vor der Rückkehr, und mit „Stimmt“ kommen 69 und 164 von rund 3.400 Alltagsfotos vom anderen Ort
  zusätzlich auf Reisen (vorher 327 und 1.045); mit Fotos an 5 % der Tage in höchstens 1 von 40 mit höchstens 28
  Fotos, an 10 % in keiner. Im Zweifel gilt das spätere Datum (Befund Z289, so entschieden von Fuchs am 17.12.2026,
  E30-89): Wer zu Hause selten fotografiert und an einem anderen Ort in mehr Monaten, etwa an neun Urlauben im Jahr am
  selben Ort bei einem Foto zu Hause im Monat, bekommt das Ende der letzten Zeit dort vorgeschlagen, einen späten Monat
  wie vor E30-77; die Urlaube dort werden erst Reisen, wenn er das Jahr zurückdreht (Test
  `manyHolidaysAtOnePlaceAndAPhotoAtHomeEachMonth`).

## Reisefilm

- Weit draußen gibt Apples 3D-Karte keine Neigung und geht nicht beliebig weit hinaus (gemessen auf dem
  Mac 2.12.2026: auf einer Karte von 390 × 844 Punkten Neigung bis 14.000 km, ab 15.000 km keine mehr, auf
  einer halb so großen schon bei 9.000 km keine; beide nie weiter als 38.953 km). Die Grenze rückt also mit
  kleinerem Bildschirm näher. Der Film nimmt die Neigung deshalb zwischen 1.800 und 7.500 km Höhe sanft zurück
  und bleibt unter 36.000 km (Test `farOutWithinApplesLimits`). Weite Reisen enden darum flach von oben,
  nicht schräg. Das gilt schon für Reisen wie New York–Los Angeles: Der hochkant gehaltene Bildschirm ist
  schmal, für eine Strecke von West nach Ost steigt die Kamera hoch.
- Weite Reisen von West nach Ost: Aus der größten Höhe zeigt der hochkant gehaltene Bildschirm etwa
  8.500 km von West nach Ost. Ab etwa 7.300 km (etwa München–Bangkok, New York–Tokio) passt die ganze
  Reise nicht mehr über den Abspann; von Nord nach Süd passen auch weitere (etwa München–Kapstadt). Das
  Schlussbild und die ruhige Fassung zeigen dann die Erdkugel mit der Mitte der Reise, beide Enden im Bild,
  eines kann hinter dem Abspann liegen. Ist die Reise breiter als der Bildschirm oder liegen die Orte fast
  gegenüber (etwa München–Auckland), dreht das Bild von der Mitte zum letzten Ort, bis er zu sehen ist; das
  andere Ende liegt dann außerhalb (Zweitprüfung 2.12.2026, S1 und N4; Test `farTripsEndOnTheTrip`). Je nach
  Flugrichtung gleitet die Kamera danach unter dem Abspann näher (etwa München–Auckland, nicht Auckland–München);
  dann liegen gleich nach der Ankunft im Schlussbild beide Enden hinter dem Erdrand, die Linie bleibt zu sehen
  (Zweitprüfung 2.12.2026, Runde 3; Befunde-Liste Z90).
- Viele Orte in einer Gegend und ein ferner letzter Ort (etwa fünf Orte in Europa, dann Sydney): Der Aufstieg zum
  Schlussbild steht bis 2,8 s an der Grenze von 36.000 km und zoomt dann wieder hinein, ein Knick in der Bewegung
  (Befunde-Liste Z91). Bei mehr als sechs Orten mit langen Etappen wird das Bild weit draußen mit bis zu 32° pro
  Sekunde flach statt mit höchstens 25° (Befunde-Liste Z92). Beides kommt mit dem nächsten Karten-Schritt.
- Etappen von West nach Ost über etwa 8.000 km und fast gegenüberliegende Orte: Am höchsten Punkt des
  Flugs sind nicht beide Enden im Bild; die Kamera fliegt in größter Höhe über die Erde, bis das Ziel kommt.
  Polnahe Reisen über einige tausend Kilometer (etwa von Kapstadt in die Antarktis) passen früher nicht
  über den Abspann; Reisen wie Oslo–Spitzbergen oder Ushuaia–Antarktis passen.
- Fotos, die die Analyse noch nicht angesehen hat, zeigt der Film nach den angesehenen, damit eine frisch gefundene
  Reise Fotos hat (A70). Ist darunter ein abfotografiertes Papier, kann es im Film erscheinen, bis die Analyse das
  Foto erreicht; Screenshots erkennt Albumist auch ohne Analyse und zeigt sie nie. Ziel: solche Fotos vor dem Film
  gezielt auf dem iPhone prüfen (Fuchs 4.12.2026, E30-42, „möglichst“).
- Ohne Internet (etwa im Flugmodus) zeichnet Apples Karte nichts. Der Film wartet dann am
  Vorspann bis zu 15 s und an jedem Foto bis zu 4 s und läuft danach über einer grauen Karte,
  ohne Hinweis (Zweitprüfung 2.12.2026, K5). Ein Hinweis wie „Die Karte braucht Internet“ gilt
  für die ganze Karte und braucht einen Entwurf (Befunde-Liste).
- Feinabgleich der Kamera: Liegt ein Ort unter etwa 900 m und zielt Apples Karte dort etwas zu
  hoch, sieht die Messung genauso aus wie ein Ortspunkt, den die Karte noch auf Meereshöhe zeichnet.
  Dann bleibt der Ort, wo er ohne Feinabgleich wäre, im Test etwa 33 pt unter der Mitte, außer der
  Punkt stieg sichtbar auf (Zweitprüfung 2.12.2026, N2; Tests `readingsThatCouldBeAtSeaLevel`,
  `markerAtSeaLevelFirst`). Ob und wie lange Apples Karte Punkte so zeichnet, schreibt die
  Mac-Aufnahme mit (`FILM_MARK`).
- Ankunft neben der Mitte: Zeichnet Apples Karte beim Anflug die Berge noch grob, kann ein Ort beim
  Ankommen neben der Bildmitte liegen (Mac-Aufnahme 2.12.2026: bis an den oberen Bildrand, die Linie
  läuft im Abstieg mit). Sein Foto wächst dann aus der Bildmitte statt aus dem Ort (Test
  `photoGrowsOutOfTheMiddle`), der Diagnosebericht zählt solche Ankünfte. Ziel: Die Kamera hält Ort
  und Linie beim Anflug in der Mitte (blinde Prüfung 2.12.2026, S2; Fuchs: „Sollte schon immer mittig sein“).
- Lädt keines der drei besten Fotos einer Station (etwa nur „Ausgewählte Fotos“ freigegeben oder
  alle seit der Analyse gelöscht), wächst an ihrer Stelle eine dunkle Fläche mit dem Ortsnamen
  (Zweitprüfung 2.12.2026, K1; Befunde-Liste).
- Beim schnellen Herabfliegen kann die Linie hinter dem Stift kurz breit und eckig aussehen, solange
  Apples Karte noch Kacheln lädt (auf dem Cloud-Mac gesehen, Befunde-Liste Z105); am iPhone zu prüfen.
- Bildrate, Speicher, Wärme und Ladezeit des Films (Satellitenkarte, fertige Bilder des Bodens unter jedem Flug) lassen
  sich nur auf einem iPhone messen: Der Diagnosebericht nennt sie nach jedem Film (Z386). Der Film lädt am Anfang
  höchstens 15 s vor; was dann noch fehlt, kommt während des Films, und wo ein Bild nicht rechtzeitig da ist, zeigt er
  das nächstbeste oder Apples Karte. Lange Reisen brauchen bis zu 138 Bilder (200 Zufallsreisen, 22.12.2026; meist
  rund 60).
- Dass iOS die App wegen Speicher beendet hat, steht im Diagnosebericht erst ab iOS 27 mit dem, was sie gerade tat (A214), und nur,
  wenn Albumist selbst über seine Grenze kam. Braucht eine andere App den Speicher und iOS beendet Albumist deshalb im Hintergrund,
  zählt es nur die Tageszahl („memory pressure“). iOS liefert die Meldung nach eigenem Zeitplan, nicht für jeden Fall und nie auf
  einem Simulator: Ob sie ankommt, zeigt erst ein iPhone.
- Apples Satellitenkarte ist aus Luftaufnahmen verschiedener Tage und Jahreszeiten zusammengesetzt. Den blassen Schleier
  und die Naht nimmt der Film nur im Flug weg, wo seine eigenen Bilder des Bodens liegen. An den Orten zeigt Apples
  Karte sich selbst, mit ihrem Schleier und ihrer Naht. Die Schärfe der Aufnahmen bleibt verschieden: Rund um Siena ist
  die Stadt scharf, das Umland weicher (22.12.2026). Aus mehr als 150 km Höhe bleiben Apples Farben ganz, wie sie sind.
- Auf Zufallsreisen gerechnet, noch nicht behoben und klein (Z398): Häuser am Bildrand liegen beim Wechsel zur echten Karte
  bis 0,1 s bis zu 12 Punkte doppelt, wenn eine 3D-Landung auf einen kurzen Flug folgt; am Anfang sehr kleiner Reisen
  neigt sich die Karte schnell (bis 54° pro Sekunde); an einer Bildecke kann 0,07 s lang ein Rest von Apples Karte
  zu sehen sein (1 von 48 Reisen).
- Reisen an nur einem Ort haben noch keinen Film (E30-102, kommt später).
- Die Linie folgt der Straße nur, wo Apples Karte den Weg binnen vier Sekunden nennt: höchstens 24 Fragen je Film, keine
  für Flüge, für Wege über 600 km und für Fahrten, die näher als etwa 14 km am gerundeten Zuhause beginnen oder enden. Sonst
  läuft sie gerade, und die Kilometer dieser Fahrt sind Luftlinie. Es ist der schnellste Weg von heute, nicht der gefahrene.
- Das Schwenken der Fotos kostet Rechenzeit vor jedem Ort. Kommt es nicht rechtzeitig, bleibt das Foto ruhig. Wie lange es auf
  einem iPhone dauert und wie viele Fotos schwenkten, nennt der Diagnosebericht nach jedem Film.
- Mit „Bewegung reduzieren“ zeigt der Film die ruhige Fassung über alle seine Orte.
- Das Album um den Film (A185, 23.12.2026) fehlt bei „Bewegung reduzieren“, bei Hitze und wenn der Speicher knapp ist: Dann beginnt
  und endet der Film mit seiner Titelkarte wie bisher; der Diagnosebericht nennt den Grund. Ohne andere Reisen mit Fotos hat das
  Album nur die Seite dieser Reise. Im Stromsparmodus läuft seit 24.12.2026 der ganze Film (Z570), dort mit 30 Bildern je Sekunde;
  nur das Anhören eigener Videos und die besonders hellen Fotos (HDR) bleiben dann aus.
- Auf den Seiten bewegen sich nur Videos und Live Photos, die schon auf dem iPhone liegen, ohne Ton. Wo keines rechtzeitig bereit
  ist, kommt das beste Foto der Seite langsam näher. Ohne Internet hebt sich das Land aus Papier, ohne Apples Satellitenbild.
- Hat die Reise kein Foto vom Abend, fliegen die Bilder am Schluss in einen gezeichneten Abendhimmel. Ob ein Foto am Abend entstand,
  sagt der Sonnenstand am ersten Ort der Reise; auf sehr weiten Reisen kann das danebenliegen.
- Verwackelte Fotos (E30-117) erkennt Albumist an Apples Bewertung, nicht an der Unschärfe selbst. Ein leicht unscharfes Foto
  kann also im Film stehen, ein bewusst dunkles fehlen, außer es ist ein Favorit. Fotos, die noch nicht angesehen wurden, zählen
  als herzeigbar. Hat ein Halt nur schlechte Fotos, zeigt der Film das beste davon.
- Das Titelbild einer Reise (E30-132) wählt Apples Bewertung der Schönheit, nicht der Bedeutung: Es kann ein schönes Bild ohne
  Bezug zur Reise sein, und ein unpassendes Motiv (etwa eine Verletzung, Befund Z257) ist nur unwahrscheinlicher, nicht
  ausgeschlossen. Ein Favorit geht immer vor. Bevor die Fotos angesehen sind, steht dort das ausgeloste Bild wie bisher.
- Dasselbe Foto mehrmals geladen (Z711, 28.12.2026) zählt bei „mindestens so viele Aufnahmen“ einmal, wenn Zeit samt Sekundenbruchteil, Ort, Art und
  Seitenverhältnis gleich sind. Eine zugeschnittene Kopie zählt als eigene Aufnahme. Eine Kopie ohne Ort zählt wie jedes Foto ohne Ort nicht mit
  und wird nicht mehr als „Vielleicht passend“ neben ihrem Original angeboten. Im Album bleiben alle anderen Kopien.
  Stehen mehr als 5 gleiche auf derselben vollen Sekunde, zählt jedes einzeln: So sehen eingescannte Fotos aus, denen ein Werkzeug je Tag eine
  Zeit und einen Ort gab. Bei höchstens 5 je Tag und Ort zählen auch solche Scans als eine Aufnahme.
- Fast gleiche Fotos (E30-117): Albumist findet etwa die Hälfte und lässt lieber ein doppeltes stehen als ein eigenes Motiv weg.
  Der Vergleich dauert vor dem Film höchstens eine Sekunde; was bis dahin nicht fertig ist, bleibt im Film. Die Karte unter dem
  Film und das Blatt der Reise zeigen weiter alle Fotos.

## Deine Zeitreise (A195, E30-143)

- Sie braucht drei Jahre mit einer sicheren Reise und zwölf Fotos, die sie zeigen darf. Sicher heißt: im Ausland oder mehr als 200 km
  von zu Hause, gemessen am Zuhause von damals; Orte, zu denen Albumist noch fragt („Bist du hier öfter?“), bleiben weg. Sonst kommt
  gleich die Startseite. Kennt Albumist kein Zuhause (kaum Fotos aus dem Alltag), gibt es keine Zeitreise, außer du sagst „Kein Zuhause“.
- Gezeigt wird nur, was die Bilderkennung sicher als Landschaft oder Bauwerk erkennt, ohne Menschen. An 998 freien Reisefotos bestanden
  15 %; auf 4 davon waren Menschen klein im Hintergrund. Je Jahr werden höchstens 48 Fotos angesehen, ein Jahr nur mit Fotos von
  Menschen fehlt also.
- Fotos, die nur in iCloud liegen, fehlen. Mit „iPhone-Speicher optimieren“ können das viele sein. Ausgeblendete Fotos kommen nie vor.
- Antwortet die Fotos-App fünf Sekunden lang nicht, endet die Suche, und die Analyse geht weiter. Wird sie dabei fertig, kommt die
  Zeitreise nicht mehr von selbst, sondern nur aus den Einstellungen.
- Sind „Themen“ und „Dokumente“ ausgeschaltet, sagt nichts, was ein Foto zeigt: Dann gibt es keine Zeitreise.
- Bei Hitze oder fast leerem Akku wartet sie auf den nächsten Lauf der ersten Analyse.
- „Zeitreise ansehen“ stellt sie neu aus dem zusammen, was die Analyse gespeichert hat: Neue oder gelöschte Fotos und ein anderes
  Zuhause ändern sie.
- In HDR leuchten nur das große Foto des Jahres, solange es steht, und der goldene Punkt auf der Jahreslinie. Die Fotos, die vorbeifliegen,
  und die vielen kleinen Lichter haben die gewöhnliche Helligkeit. Ohne HDR-Bildschirm, im Stromsparmodus, bei Hitze und nach einer
  Speicherwarnung von iOS leuchtet nichts; während der ersten Analyse kann das öfter so sein.
- Ob sie auf einem iPhone 60 Bilder in der Sekunde erreicht, ist nicht gemessen (im Simulator rund 27). Der Diagnosebericht sagt es nach
  jedem Abspielen (Zeilen „time journey“).

## Sonnen-Widget (E30-203, nur in Fuchs' eigenen Builds)
- Bis Albumist das nächste Mal offen ist, zeigt es, was vorbereitet war: Ein gelöschtes Foto oder eine neue Reise merkt es erst dann. Vorbereitet
  sind sieben Tage; danach kommen dieselben Fotos wieder, nach zwei Monaten bittet es, Albumist zu öffnen.
- Auf Reisen gelten die Sonnenzeiten von zu Hause, solange die Uhr höchstens drei Stunden davon abweicht, weiter weg Licht von 7 bis 19 Uhr ohne
  eine Zeit für den Sonnenuntergang (Z781). Albumist fragt dafür nicht nach dem Standort.
- Ein neuer oder verschobener Termin steht spätestens nach einer Stunde da, wenn iOS das Widget dann zeichnen lässt (Z782).
- Liegt ein Foto nur in iCloud, steht an seinem Tag eine Landschaft von Albumist; gefragt wird einmal am Tag (Z784).

## Häufige Orte

- Ein häufiger Ort behält seine Kennung (und damit Name, „Nicht jetzt“, Entscheidung und Album)
  über seine Fotos: jede Analyse vergleicht mit den Orten der vorigen (seit der zweiten Prüfung
  vom 18.11.2026). Offen bleibt:
  - Ändern sich die Fotos eines Orts zwischen zwei Analysen um mehr als die Hälfte (viele
    gelöscht, zwei Orte zusammengewachsen oder geteilt), gilt er als neuer Ort.
  - Fiel ein Ort aus einer Analyse heraus (unter fünf Tage, etwa nach dem Löschen von Fotos),
    kennt die nächste ihn nicht mehr: kommt er wieder, bekommt er die Kennung seiner Zelle,
    wenn sie frei ist (meist seine alte). Entsteht später ein neuer Ort in derselben Zelle
    (Mittelpunkt auf drei Stellen gerundet), bekommt dieser die Kennung, wenn sie frei ist, und
    damit Name und „Nicht jetzt“ des verschwundenen Orts; ein Album des alten Orts wird mit
    den neuen Fotos nicht ergänzt (es teilt keine Fotos mit ihm), ein schon angenommenes
    „ergänzen“ dorthin ist nach der Analyse wieder offen. Ist das Album des alten Orts leer
    (alle Fotos gelöscht), bleibt es das Album der Kennung und der neue Ort kommt hinein.
    Selten (ein neuer Ort im selben Feld von etwa 110 m × 75 m); der Name lässt sich ändern.
  - Ob ein „ergänzen“ vom Vorschlag kam oder über „Anderes Album wählen“, speichert Albumist
    nicht. Hat der Nutzer selbst das Album gewählt, das für die Kennung eingetragen ist und keine
    Fotos mit dem Vorschlag teilt, wird seine Wahl deshalb einmal wieder geöffnet (die Übersicht
    sagt „Vorschläge neu geprüft“); wählt er es erneut, bleibt es. Gemerkt wird das je Vorschlag
    und Album in `user.reopenedExtensions` (wie alle `user.`-Werte auch in der Sicherheitskopie),
    bis der Vorschlag weder eine Entscheidung noch ein eingetragenes Album hat.
  - Nach „Analyse neu aufbauen“ fehlen die vorigen Orte: Kennungen werden neu vergeben, ein Ort
    allein in seiner Zelle bekommt wieder die alte; von zwei Orten einer Zelle bekommt der in
    der App zuerst gezeigte die Zellkennung, der andere Zelle und erste Foto-ID, was nicht
    immer die Kennung von vorher ist (etwa wenn ältere Fotos nachgekommen sind).

- Derselbe Ort als Ort, an dem du öfter bist, und als häufiger Ort (gleich ab der Hälfte der
  Fotos des größeren): Bleibt der häufige Ort, weil er dir gehört (benannt, gewählt oder mit
  Album), fällt der Ort, an dem du öfter bist, weg. Fotos, die nur er hatte (bei Fuchs 87 von
  509 rund um Musterstadt), sind dann in keinem dieser beiden Vorschläge; ohne anderen Vorschlag
  (etwa das Ortsalbum ihrer Stadt) bleiben sie „Unsortiert“, und ihre Reisen kommen nicht
  zurück, weil du dort öfter bist. Mit Absicht so (Entscheidung vom
  18.11.2026), damit kein zweites Album für fast dieselben Fotos vorgeschlagen wird.

## Bilderkennung
- Begriffe statt Bedeutung, mögliche Fehlzuordnungen; deshalb Schwellen und Bestätigung.
- Motiv-Alben nach der gelernten Regel (E30-149, `AI_PIPELINE.md`): Auf Reisefotos findet Albumist etwa die Hälfte der passenden Fotos
  (54 von 100, vorher 16). Hunde und Pferde auf Reisefotos erkennt es weiter selten (Hunde 2 von 17 im Prüfteil), weil sie dort klein im
  Bild sind. Einzelne Fotos, die vorher gefunden wurden, fallen heraus (28 von 162); die Suche findet sie weiter.
- „Architektur“ und „Sehenswürdigkeiten“ überschneiden sich: Viele Fotos passen in beide Alben. Zwei Alben bleiben es, solange nicht
  je 90 % ihrer Fotos dieselben sind.
- 55 Merkmale, nach denen Wörter der Suche fragen, kennt Vision nicht (etwa `monkey`, `rain`, `office`); solche Wörter finden nur, was
  andere Merkmale, Orte oder Texte hergeben. Die Liste steht in `KnownLabelTests` und darf nur kürzer werden.
- Analyse auf Vorschaubildern; kleine Motive werden eventuell nicht erkannt.
- Personen- und Haustiergruppen sind noch nicht umgesetzt (Bereich ausgeblendet).
- Bildlabels gibt es nur, solange „Themen“ oder „Dokumente“ an ist; später eingeschaltet,
  holt der nächste Lauf sie nach. Wer zwischen TestFlight-Builds mit und ohne diese Nachführung
  (Datenbank-Version 5) hin und her wechselt: ein älterer Build öffnet die neuere Datenbank,
  pflegt die Spalte `labels_version` aber nicht. Fotos, die unter dem älteren Build bearbeitet
  wurden, behalten dann ihre alte Markierung und bekommen nach dem Zurückwechseln keine neuen
  Labels; neue Fotos sind nicht betroffen (sie bekommen ihre Labels nachgeholt). Abhilfe:
  „Analyse neu aufbauen“.

## Gespeicherter Text (Bildschirmfotos, Dokumente)
- IBANs und Kartennummern werden maskiert, auch mit Punkten, Bindestrichen, Schrägstrichen,
  bis zu vier Leerzeichen oder über zwei Zeilen; Ausweise (auch die Rückseite mit der
  maschinenlesbaren Zeile) und medizinische Dokumente werden nicht als Text gespeichert
  (Prüfbefund P2-04, Masken-Version 3). Seit Version 4 (zweite Prüfung) auch mit Unterstrichen
  und mit Leerzeichen oder Unterstrich nach dem Ländercode („DE 89 3704 …“). Eine IBAN gilt
  ohne Prüfsumme nur in der gedruckten Form (Großbuchstaben, nur Leerzeichen); jede andere
  Schreibweise braucht eine gültige Prüfsumme, damit Bestell- und Rechnungsnummern wie
  „AB12-3456-7890-1234“ suchbar bleiben: eine IBAN mit Bindestrichen und einem Tippfehler
  bleibt dadurch lesbar. Die Prüfsumme gilt nur bei der IBAN-Länge des Ländercodes (dritte
  Prüfung); eine IBAN mit Trennzeichen aus einem Land, das in der Liste fehlt, bleibt lesbar,
  Bestellnummern, die vor der dritten Prüfung maskiert gespeichert wurden, bleiben maskiert
  (bis „Analyse neu aufbauen“). Kartennummern mit Schrägstrich nur in Vierergruppen
  („4111/1111/…“), damit Telefonnummern wie „04321/12345678“ bleiben; eine Amex-Nummer mit
  Schrägstrichen (4-6-5) bleibt lesbar. Andere Schreibweisen (Buchstaben zwischen den Gruppen,
  stark verlesene Ziffern) können lesbar bleiben.
- Medizinische Dokumente erkennt Albumist an Wörtern auf Deutsch und Englisch (den Sprachen der
  Texterkennung), seit Masken-Version 5 (Nebenbefund G2-03, 18.11.) auch englische Arztbriefe
  („Diagnosis“, „Discharge summary“, „Medication“, ICD-Codes). Ein Brief, der keines dieser
  Wörter nennt (etwa „Betreff: Depression, stationäre Behandlung“), wird wie ein gewöhnlicher
  Brief gespeichert (IBAN und Karten maskiert). Ein Schlüsselwort zählt nur am Wortanfang
  (zweite Prüfung: „Collab report“, „Bau-Bescheinigung“, „Rezeption“, „Libanon“, „bicycle“,
  „patiently“, „please be patient“ bleiben gewöhnlicher Text), deutsche Wörter auch am Ende
  einer Zusammensetzung („Laborbefund“, „Facharztbrief“). Englische Zusammensetzungen ohne
  Leerzeichen („misdiagnosis“) zählen deshalb nicht. Was weiter als medizinisch gilt, obwohl es
  das nicht ist (der Text wird dann nicht gespeichert und ist nicht per Volltext suchbar): eine
  Anleitung mit „Fehlerdiagnose“/„Fault diagnosis“, ein Kochrezept („Rezept“), ein Arbeitsvertrag
  mit „sick leave“, „patient“ als Eigenschaftswort nach anderen Wörtern als be/so/very/more/
  stay/remain („a patient teacher“). Ein von OCR getrenntes Wort zählt nur, wenn der
  Bindestrich am Zeilenende steht („Diag-⏎nosis“), nicht mitten in der Zeile.
- Von einem Ausweis, einem medizinischen Dokument und einem Text mit einem Geheimnis behält
  Albumist seit Masken-Version 7 nur die Einordnung (Dokumentart, wie sicher sie ist, „sensibel“),
  auch keine Felder, die die Analyse daraus liest: kein Datum, kein Händler oder Absender, keine
  Bestell- oder Rechnungsnummer, kein Betrag, kein Betreff (Prüfung 9.12.2026, PRIV-01). Was
  eine ältere Version gespeichert hat, kürzt der erste Lauf nach dem Update einmal, ohne die Fotos
  neu zu lesen; ab Version 6 liest er dafür nur die Einträge mit Dokument-Angaben (20.000
  gespeicherte Texte: 0,3 s statt 17,5 s, Debug-Bau unter Linux). Die Suche findet ein solches Dokument deshalb nur über seine Art („Rechnungen“),
  nicht über den Händler oder „mit Rechnungsnummer“, auch wenn es nur fälschlich als medizinisch
  gilt (etwa eine Rechnung über ein Buch mit „Rezepte“ im Titel). Vorschläge und Alben ändern sich
  dadurch nicht: Sie nutzen nur die Einordnung.
- Gelöschter Text wird seit der zweiten Prüfung von G2-03 in der Datenbankdatei mit Nullen
  überschrieben (`secure_delete`), der Suchindex nach dem Nachmaskieren verdichtet und das
  Protokoll geleert. Seiten, die eine ältere Version freigegeben hat, können alten Text noch
  enthalten, bis SQLite sie wiederverwendet oder die App gelöscht wird (kein `VACUUM`).
  `secure_delete` erfasst die Hilfstabellen der Volltextsuche nicht vollständig (SQLite-Doku zu
  `secure_delete` und FTS5): Fällt ein Foto aus der Mediathek, kann der Suchindex Reste seines
  Textes halten, bis er das nächste Mal verdichtet wird (nach „Analyse neu aufbauen“ und nach einer
  neuen Masken-Version). Ob und wie lange, misst ein späterer Befund (Z129).
- Geheimnisse (Sicherheitsprüfung S-10, Masken-Version 6): Ein Text mit „Passwort“, „Kennwort“,
  „Recovery Key“, „Wiederherstellungsschlüssel“, „Backup-Codes“, „Seed Phrase“, „Private Key“, einer
  PIN, TAN oder PUK mit 4 bis 8 Ziffern dahinter, „Steuer-ID“, „Sozialversicherungsnummer“,
  „Ausweisnummer“, „Passnummer“, „Kontonummer“, „BLZ“ (und den englischen Wörtern) wird ganz nicht
  gespeichert, nicht nur die Stelle nach dem Wort: Die Texterkennung liest Tabellen spaltenweise,
  der Wert steht oft Zeilen vom Wort entfernt. Dadurch sind auch harmlose Texte mit diesen Wörtern
  nicht per Volltext suchbar (ein Anmeldebildschirm mit „Passwort vergessen?“, ältere Rechnungen
  mit „Kontonummer“ und „BLZ“, ein Kontoauszug); nur die Einordnung bleibt (seit Masken-Version 7,
  siehe oben). Nicht
  erkannt: ein Passwort ohne Wort davor (auch auf einem Zettel,
  auf dem nur der Name des WLAN und der Schlüssel stehen), eine Seed Phrase ohne Namen und ohne die Nummern 1–12
  (oder in Großbuchstaben), eine PIN ohne Ziffern direkt dahinter, eine PIN mit nur einem
  Leerzeichen vor der Nummer in Kleinbuchstaben („Pin 4711“, damit „Pin 80331 München“ bleibt) oder
  mit einer Jahreszahl („PIN 2024“). Bleiben gespeichert: „Umsatzsteuer-ID“, „Steuernummer“,
  „Kundenkontonummer“ und jede „Identifikationsnummer“ ohne „Steuer“ davor (Gläubiger-, USt-,
  Fahrzeug-, Wirtschafts-Identifikationsnummer). Ein Bildschirmfoto mit einem Geheimnis behält
  seine Messenger-Zuordnung (nur die Wörter der App wie „zuletzt online“ werden dafür gespeichert),
  hat aber keine Dokumentart mehr und gilt dann wie jedes Bild ohne gespeicherten Text und ohne
  Dokumentart als sensibel: Es erscheint nicht mehr als Vorschau oder Titelbild. Ein Dokument mit
  einem Geheimnis behält seine Dokumentart (eine Rechnung mit „Kontonummer“ bleibt im Vorschlag
  „Rechnungen“) und erscheint ebenso nie als Vorschau oder Titelbild (E30-41, 9.12.2026). Laborwerte
  gelten nur an eindeutigen Wörtern als medizinisch („Laborwerte“, „Blutbild“, „Leukozyten“,
  „HbA1c“, „Kreatinin“); nicht an „Cholesterin“, „Eisen“, „TSH“ oder „CRP“, die auch auf
  Nährwertangaben und Schildern stehen, nicht an „Blutbildung“ oder „lab results“. Eine
  Laborrechnung, die einen Laborwert nennt, gilt damit als medizinisch und fehlt im Vorschlag
  „Rechnungen“, solange sensible Dokumente dort ausgeschlossen sind (sie enthält Gesundheitsdaten,
  wie schon eine Rechnung mit „Befund“ oder „Diagnose“).
- Seit Masken-Version 8 (Z596, 28.12.2026) wird auch ein Text mit einem WLAN- oder Netzwerkschlüssel, einem Code für Tür, Safe oder
  Schlüsselkasten, einer Kartenprüfnummer oder „Passwort“ in einer anderen Sprache nicht gespeichert. Ein Text, der nach einer Karte, einem
  Ausweis oder einem Zugang nur aussieht (12 bis 19 Ziffern in Kartenform mit verlesenen Stellen, zwei Daten mit mindestens zehn Jahren
  dazwischen, „Code: 4711“), bleibt durchsuchbar, das Foto ist aber kein Titelbild und nicht im Film. Das trifft auch Harmloses: einen
  Automaten mit langer Seriennummer in Vierergruppen, eine Tafel mit zwei vollen Daten, das zweite nach dem Jahr 2000. Seit
  Masken-Version 9 gilt das auch für WLAN-Schlüssel, Wiederherstellungscodes und Geheimzahlen auf Spanisch, Französisch, Italienisch,
  Türkisch, Portugiesisch und Japanisch; andere Sprachen nur, soweit ihre Wörter in der Liste stehen. Seit Masken-Version 10 (Z786,
  30.12.2026) darf bei Türen und Safes das Wort „Code“ vorn oder hinten stehen, mit bis zu drei Wörtern dazwischen („Code für die Haustür: 4711“).
  QR-, Buchungs- und Bestätigungscodes sind ausgenommen, Maße und Uhrzeiten auch. Steht nur „Der Code ist 4711“ da oder die Zahl vorn
  („4711 ist der Code für die Haustür“), ist nur das Foto kein Titelbild, der Text bleibt.
  Eine Tür ohne das Wort „Code“ zählt nur bei „Haustür“, Schlüsselbox und Schlüsselkasten; nach „Safe“ oder „Tresor“ mit vier bis acht
  Ziffern, die kein Jahr sind, ist nur das Foto kein Titelbild.
- Liegt das Original eines Bildschirmfotos oder Dokuments nur in iCloud und kommt es an drei Abenden nicht, fragt Albumist zwei Wochen lang einmal am Tag
  danach, dann einmal in der Woche, je Lauf höchstens fünf vergeblich (Z788, 30.12.2026). Wartet ein Lauf zehn Minuten am Stück vergeblich auf
  Originale, fragt er nach keinem mehr und liest neue Bilder aus der kleinen Vorschau; der nächste Lauf fragt wieder (Z800). Nach den zwei Wochen sagt die App nicht mehr, dass der Rest
  später kommt; der Text fehlt in der Suche, bis das Original kommt.
- Einen Text sucht Albumist auf einem Foto schon bei einer Spur von Papier (Z785, 30.12.2026): Eintrittskarte, Beleg, Brief, gedruckte Seite, Bank- oder
  Ausweiskarte ab jeder gespeicherten Sicherheit, `document` ab 0,3. Bis er gelesen ist, ist das Foto kein Titelbild. An 4.995 freien Reisefotos
  gezählt sind das 537 statt 502 gelesene Fotos. In ein Dokument-Album kommt so ein Foto nicht, der Text sagt nur, ob ein Name, ein Code oder ein
  Geheimnis darauf steht. Videos werden nie gelesen: Mit einer solchen Spur werden sie nie ein Titelbild und fehlen im Film. Dasselbe gilt für
  Fotos, solange das Lesen von Texten aus ist oder das Original nur in iCloud liegt und nicht geladen werden darf. Eine Spur `document` unter
  0,3 allein bleibt ungelesen (72 weitere); in der Zeitreise und im Sonnen-Widget nimmt auch sie das Foto heraus, das kostete keines der 607
  dort möglichen.
- Bordkarten und Eintrittskarten (E30-177, 28.12.2026) sind nie Kachel, Titelbild oder groß im Film, sobald ein Name oder ein Code darauf zu
  lesen ist. Erkannt werden sie an Wörtern wie „Bordkarte“, „Ticket“, „billete“ oder „搭乗券“ zusammen mit einem Namen hinter seinem Feld
  („Passagier“, „Name“), in der Form „MUSTER/ERIKA“, einer eigenen Zeile wie „Erika Muster“ oder einem Code. Ohne eines dieser Wörter
  reichen „Gate“, „Sitzplatz“, „Gleis“ oder „Boarding“ mit einem Namen hinter seinem Feld, in der Form „MUSTER/ERIKA“ oder einem Code. Im
  Zweifel ist es ein Ticket: „München / Frankfurt“ neben „Ticket“ liest sich wie ein Name, eine solche Tafel ist dann kein Titelbild. Ein
  Name in einer Zeile mit anderen Wörtern oder in anderer Schrift ohne Feld davor bleibt unerkannt. Gate, Uhrzeit, Preis oder ein
  Kennzeichen allein stören nicht.
- Nicht maskiert und nicht versprochen: Telefonnummern, E-Mail-Adressen, die Nummer der
  Gesundheitskarte. Der Text bleibt auf dem Gerät.
- Vorschauen und Titelbilder lassen sensible Dokumente weg (`PreviewRank`), erkennen sie aber
  nur aus dem, was die Analyse gespeichert hat. Im Zweifel wird ausgeblendet: Ein Bild, das die
  Bildanalyse für ein Dokument hielt, gilt als sensibel, solange sein Text es nicht als harmloses
  Dokument erklärt (Text noch nicht gelesen, Original nur in iCloud, unlesbar wegen Spiegelung
  oder Winkel, Kartennummer auf der Rückseite oder verlesen, Ausweis oder Arztbrief ohne
  erkannte Dokumentart). Ob ein gelesenes Foto ein Dokument ist, sagt die gelernte Regel (E30-149, `AI_PIPELINE.md`).
  Ebenso sensibel: jedes Bild mit leerem gespeichertem Text, außer es stand gar nichts darauf (E30-149), mit oder ohne
  Dokument-Einordnung: ein Dokument mit einem Geheimnis, das nur seine Einordnung behält (eine
  Rechnung mit „Kontonummer“ und „BLZ“; Entscheidung Fuchs 9.12.2026, E30-41, Befund Z136), und
  ein Ausweis- oder Arzt-Screenshot, wie ihn ältere Versionen ohne Einordnung speicherten (nichts
  wird dafür neu gelesen); dazu ein Bildschirmfoto, dessen Text nicht gelesen ist und das kein
  Screenshot-Thema erklärt. Auch ein harmloses Dokument mit einem dieser Wörter fehlt deshalb in
  Vorschauen (etwa eine ältere Rechnung, die „Kontonummer“ und „BLZ“ nur als Bankverbindung des
  Händlers nennt); im Album und im Vorschlag bleibt es. Was trotzdem durchrutschen kann:
  - Ein Foto, dessen Original nur in iCloud liegt und das Apple für ein Dokument hält, bleibt verborgen, bis Albumist das Original lesen
    durfte, auch wenn es ein gutes Reisefoto ist (Z595; vorher galt eine unlesbare Vorschau als „es steht nichts darauf“).
  - Bei Fotos, die vor E30-149 gelesen wurden, sieht Albumist nur auf der kleinen Vorschau nach, ob etwas darauf steht. Winzige
    Schrift ist dort nicht zu lesen: Ein Ausweis klein im Bild, den weder die Regel noch ein Merkmal als Papier erkennt, kann so
    erscheinen. Gemessen ist das nicht. Gibt es keine Vorschau oder ist sie zu klein, bleibt das Foto verborgen.
  - Ein Foto, das die Bildanalyse **nicht** für ein Dokument hielt, wird nie gelesen und gilt als
    gewöhnliches Foto, auch eine Bankkarte. Welche Bildmerkmale Vision einem Kartenfoto gibt,
    ist noch nicht auf einem Gerät geprüft (`credit_card`, `passport` und `checkbook` verbergen ein Foto seit
    E30-149 immer); Idee in `IMPROVEMENTS.md` (Kartenform ID-1).
  - Sind „Themen“ und „Dokumente“ aus, fragt die Bildanalyse keine Merkmale ab: dann zählt nur
    Visions Kennzeichen für Gebrauchsbilder, wie vor E30-149. Sind „Screenshots“, „Dokumente“ und „Messenger“ aus,
    wird kein Text gelesen: dann fehlen alle Bildschirmfotos und alle Bilder, die die Bildanalyse
    für ein Dokument hielt, in Vorschauen; bei Fotos zählt nur die Bildanalyse.
  - Fotos, die die Bildanalyse noch nicht angesehen hat (vor allem während der ersten Analyse:
    frühe Vorschläge, das Mosaik), kommen erst nach allen angesehenen gewöhnlichen Fotos, werden
    aber gezeigt, wenn es zu wenige angesehene gibt: sie füllen jeden Platz, der übrig bleibt. Ein
    Kartenfoto darunter ist dann noch nicht erkannt. Das Mosaik der ersten Analyse sieht sich je
    Abschnitt höchstens 256 Bilder an und nimmt das erste nicht angesehene, wenn darunter kein
    angesehenes Foto ist. Das geteilte Bild des Reisepasses zeigt nie ein Foto.
  - Antwortet Visions Kennzeichen für Gebrauchsbilder bei einem Foto nicht, zählt das Foto wie
    eines, das die Bildanalyse noch nicht angesehen hat (Z200), bis eine spätere Analyse mit
    Antwort es ansieht; das geschieht nur, wenn ohnehin Merkmale nachgeholt werden („Themen“ oder
    „Dokumente“ später eingeschaltet). Sein Text wird deshalb nicht gelesen. Fotos, die vor Z200
    analysiert wurden, lassen sich so nicht erkennen: Bei ihnen zählt weiter nur, was die Merkmale
    sagen. Wie oft das Kennzeichen auf einem iPhone nicht antwortet, zählt der Diagnosebericht (alle
    gespeicherten Fotos und die der letzten Analyse); ein späterer neuer Versuch ist offen (Z211).
  - Themen, die vor allem aus Bildern mit Dokument-Anschein bestehen (Whiteboards, technische
    Dokumentation), zeigen oft „Vorschau ausgeblendet“: ohne erklärenden Text gelten diese Bilder
    als sensibel, wenn die Regel sie für Papiere hält. Das Album bekommt trotzdem alle Fotos.
  - Ein Beleg, der „VISA“ oder „girocard“ nennt, gilt für Vorschauen als sensibel und fehlt dort;
    im Beleg-Album bleibt er (die Kartenwörter ändern die Dokument-Einordnung nicht). Ein Beleg,
    der „Kreditkarte“, eine IBAN oder „BIC“ nennt, ist dagegen schon länger als finanziell
    eingeordnet und fehlt deshalb im Beleg-Album, solange „Sensible Dokumente einbeziehen“ aus ist
    (Standard); das ist älteres Verhalten und hier nicht geändert.
  - Eine maskierte Bestell- oder Sendungsnummer, die die Kartenprüfung besteht, macht einen
    Screenshot zum sensiblen Dokument: er fehlt dann nur in der Vorschau.
  - Bildschirmaufnahmen (Videos) werden nie gelesen und sind in Vorschauen immer ausgeblendet
    (entschieden, für den Datenschutz): ein eingeschalteter Vorschlag „Bildschirmaufnahmen“
    zeigt „Vorschau ausgeblendet“; das Album bekommt trotzdem alle Aufnahmen.
  - Rezepte: „Rezept“ ist ein medizinisches Wort, ein Rezept-Screenshot wird deshalb ohne
    gespeicherten Text abgelegt (unverändert). Für Vorschauen zählt ein Bildschirmfoto mit dem
    Thema „Rezepte“, leerem Text und keiner oder nur einer medizinischen Einordnung ohne
    Dokumentart als Dokument. Was dabei durchrutschen kann: ein medizinischer Screenshot, den die
    Themen-Erkennung auch für ein Rezept hält (ein Beipackzettel mit „Teelöffel“ oder
    „Zubereitung“), und ein Rezept-Screenshot, der zusätzlich eine Karte, IBAN oder
    Ausweiszeile zeigt (die Einordnung behält dann nur die medizinische Stufe). Ein Rezept-
    Screenshot mit erkannter Dokumentart bleibt ausgeblendet.
  - Kartenwörter werden über alle üblichen Leerzeichen (auch schmale und ideografische),
    neben Satzzeichen (auch chinesischen und japanischen) und in Vollbreite („ＶＩＳＡ“) erkannt;
    andere Schriften für dieselben Wörter (kyrillische oder griechische Buchstaben, die wie
    lateinische aussehen) nicht.

## Suche
- Orte, denen du einen Namen gibst, findet die Suche unter diesem Namen, auch bevor ihr Album
  angelegt ist (Prüfbefund G1-05). Umbenannte Reisen und andere Vorschläge, die keine Orte
  sind, findet sie unter dem neuen Namen erst über ihr Album.
- Ein Name aus mehreren Wörtern wird als Ganzes gefunden, wie bei Städten und Alben: ein Wort
  daraus allein („Kleingarten“ für „Mein Kleingarten“) findet den Ort nicht. Beim Tippen bietet
  die Suche den ganzen Namen an.

## Jahreszeiten
- Jahreszeiten sind noch nicht als Alben wählbar. Werden sie es, gilt: Frühling und Herbst
  heißen auf beiden Halbkugeln gleich („Herbst 2026“ für April in Sydney und Oktober in
  München) und wären zwei Alben gleichen Namens; wie sie unterschieden werden, ist offen
  (Prüfbefund P1-04 hat nur Winter und Sommer benannt).

## Messenger-Herkunft
iOS speichert keine verlässliche Quell-App. Albumist nutzt nur klare Hinweise (Messenger-
Screenshots, vorhandene Alben, optional Dateinamen-Muster) und markiert alles andere als
unbekannt.

„Vielleicht passend“ bietet nicht an, was sicher über einen Messenger kam (E30-117, `ForwardedMedia`): ein Dateiname, wie ihn nur
WhatsApp, Telegram oder Signal vergeben, oder das Album „WhatsApp“ oder „Telegram“ von Fotos. Was offen bleibt:
- Bilder ohne solchen Namen und außerhalb dieser Alben (WhatsApp und Signal geben beim Sichern auf dem iPhone oft einen
  beliebigen Namen) stehen weiter unter „Vielleicht passend“.
- Ein Foto im Album „WhatsApp“ mit dem Namen einer Kamera („IMG_1234“) bleibt angeboten: Es kann das eigene sein. Der
  Diagnosebericht zählt, wie viele das sind.
- Ein Foto, dessen Dateinamen Fotos noch nicht genannt hat, bleibt angeboten, bis Albumist die Mediathek das nächste Mal ganz
  liest, spätestens nach einer Woche.
- Gespeicherte Vorschläge ändern sich erst mit der nächsten Analyse.

In Themen-Alben („Meer“, „Essen“) sind dieselben Bilder nur Beigabe: Sie zählen nicht für ein neues Album und sind nie Titelbild (E30-187, Z710).
Was offen bleibt:
- Was Albumist nicht sicher erkennt (oben), zählt wie ein eigenes Foto, auch ein Bild, dessen Dateinamen Fotos noch nicht genannt hat.
- Das Titelbild eines Albums in der Fotos-App wählt Fotos selbst; Albumist bestimmt nur, was in Albumist zu sehen ist.
- Hat ein eigenes Album genau den Namen eines Themas, das nur mit solchen Bildern groß genug wäre, zählen seine Fotos als sortiert, aber Albumist
  bietet ihm keine neuen an.

## Ring und Listen der Mediathek
- Ring und Liste „Sortiert“ folgen derselben Regel (`OrganizationStatusResolver.ringPart`,
  Entscheidung Fuchs 18.11.), werden aber zu verschiedenen Zeitpunkten neu gerechnet. Kurz
  auseinander liegen sie:
  - direkt nach „Ignorieren“, „Rückgängig“ oder „Nicht mehr ignorieren“: die Listen folgen dem
    Tippen sofort (`IgnoreChange`), der Ring erst mit der Neuzählung im Hintergrund
    (gewollt, damit keine Zahl zurückspringt; meist unter einer Sekunde, bei 50.000 Fotos
    einige Sekunden);
  - solange der Ring „Wird neu gezählt · Zuletzt X von Y sortiert“ zeigt (`RecountState`, nach
    „Analyse neu aufbauen“ oder während Fotos ihre Labels für „Themen“/„Dokumente“ nachholen):
    der Ring hält die alte Zahl, die Listen zeigen schon den neuen Stand;
  - direkt nach dem Wechsel des Jahres („Nur 2026“): die Listen werden sofort neu gemacht, der
    Ring zählt einen Augenblick später (`changeScope` stößt die Neuzählung sofort an).
- Ein Foto, das ignoriert wird, verschwindet beim Ignorieren aus „Sortiert“ oder „Nicht
  sortiert“; ist es sortiert, werden „x“ und „y“ im Ring je um eins kleiner (der Anteil kann
  dann leicht sinken). Ignorieren eines offenen Fotos oder eines Fotos von zu Hause senkt ihn nie.

## Nicht unterstützte Sammlungen
Smart-Alben, geteilte Alben, iCloud-Shared-Library-Besonderheiten, Alben aus anderen Apps
mit eingeschränkten Rechten: nur lesend.

## Kostenlose Filme und Alben (Kauf, E30-21)

So zählt die App seit der Kauf-Oberfläche (9.12.2026, E30-21, E30-28).

- Ein freier Film bleibt verbraucht, auch wenn die Fotos der Reise später gelöscht werden (Plätze werden nie frei,
  Fable B3). Fehlt eine Reise nur zeitweise (Auswahl, eingeschränkter Zugriff, abgebrochene Analyse), ist sie bei
  ihrer Rückkehr wieder frei.
- Sieht Albumist von einer frei gespielten Reise weder einen ihrer bis zu 8 Anker noch ihr erstes Foto (eingeschränkter
  Zugriff, iCloud offline), gilt der sichtbare Teil als eigene Reise und kann einen zweiten freien Film nehmen
  (Fable-Zweitprüfung 2.12.2026, Testlücke 10).
- Ein Album, das in Fotos eine neue Kennung bekommt, zählt beim nächsten Füllen als neues Album: etwa auf einem neuen
  iPhone, falls die Kennungen dort abweichen (am Gerät ungeprüft; Fable K8). Nach „Album entfernen“ oder „Rückgängig“ für
  ein einzelnes Album ist sein Platz wieder frei; holt das Rückgängig davon es zurück, zählt es wieder, einmal (Z641).
  Dieses Zurückholen hält keine Grenze an: Wer 10 Alben einzeln entfernt, 10 neue anlegt und dann jedes Entfernen zurücknimmt,
  hat 20 Alben ohne Kauf (gezählt 20, das nächste neue kostet den Kauf). Alben, die eine Version vor dem 28.12.2026 nur als Zahl
  zählte, geben beim einzelnen Rückgängig keinen Platz frei, erst beim Rückgängig der ganzen Änderung.
- Ein Album von Albumist, das Fotos eine Zeit lang nicht zeigt (iCloud-Fotos aus und wieder an), gilt solange als gelöscht, denn beides
  sieht gleich aus. Kommt es wieder, gehört es wieder Albumist, ohne Frist (Z678, 28.12.2026). Nahm man inzwischen seine Änderung zurück, entfernt
  Albumist es nicht von selbst: Es steht wieder im Verlauf und lässt sich dort zurücknehmen. Ohne vollen Zugriff wird darüber nichts entschieden.
- „Rückgängig“ für ein einzelnes Album nimmt seit 28.12.2026 auch die Ordner von Albumist mit, die dadurch leer werden (Z644), nie einen des
  Nutzers. Ordner, die schon vorher leer standen, bleiben. Fehlt gerade ein anderes Album aus dem Ordner (iCloud lädt), sieht er leer aus und geht
  mit, wie beim Rückgängig der ganzen Änderung. Ob Fotos das fehlende Album dann noch bringt, ist am Gerät ungeprüft; die Fotos bleiben immer. Nimmt man ein solches Rückgängig zurück, kommt das Album unter einer neuen Kennung
  wieder: „Rückgängig“ für die ganze Änderung, mit der es entstand, lässt es dann stehen. Man entfernt es einzeln.
- Ausgeblendete Fotos: Ist das Album „Ausgeblendet“ mit Face ID gesperrt (ab Werk seit iOS 16), nennt iOS sie keiner App. Liegt in einem
  Album von Albumist ein ausgeblendetes Foto des Nutzers, sieht Albumist es nicht, und „Rückgängig“ entfernt das Album. Das Foto bleibt in der
  Mediathek und ausgeblendet; am Gerät ungeprüft (Z644).
- Lehnt der Nutzer nach „Nur Erledigtes behalten“ die Frage von iOS ab, bleibt das noch leere Album in Fotos, kostet aber
  kein Gratis-Album, bis Albumist es füllt (E30-92 T2-F6, Z643). Ein leerer Ordner allein bleibt ebenso stehen.
- „Erneut versuchen“ nach einer Unterbrechung direkt nach dem Anlegen eines Albums, danach Rückgängig nur für den ersten
  Lauf: Das Album bleibt mit den Fotos der Wiederholung stehen und zählt nicht mehr (zugunsten des Nutzers; das
  Rückgängig der Wiederholung entfernt es; Fable N1, Test `anUndoOfAFirstRunThatOnlyMadeTheAlbumLeavesItUncounted`).
- Nach einer Rückerstattung ist kein neues Album mehr frei, aber jedes schon gezählte Album lässt sich weiter füllen,
  auch eines, das mit dem Kauf entstand (gewollt, zugunsten des Nutzers; vom Kauf-Strang am 2.12.2026 entschieden,
  vor dem Start umkehrbar; Fable K9, Test `afterARefundCountedAlbumsCanStillBeFilled`).
- Ein älterer Tester-Build liest die neue Alben-Zählung und schreibt sie ohne den Teil je Album zurück: Die Zählung sinkt
  um diese Alben (zugunsten des Nutzers, nur Tester). Eine Kopie, die sie behielt (Schlüsselbund oder UserDefaults),
  bringt sie beim Zusammenführen zurück.
- Ein neues iPhone hat drei eigene Gratis-Filme (gewollt, E30-28 (3)): Jeder Platz trägt die Marke des iPhones, auf
  dem der Film lief, und die Marke kommt mit keinem Backup mit. Schon gespielte Reisen bleiben dort frei, wenn ihre
  Plätze mit dem Backup mitkommen (am iPhone noch ungeprüft).
- Ein Gratis-Film zählt nach etwa 10 Sekunden Abspielen ab dem Tipp; die Titelkarte zählt mit. Mit dem Album (A185) zählen die
  10 Sekunden erst, wenn der Film selbst beginnt: Wer das Album schließt, hat noch keinen Film verbraucht. Bei langsamem Netz
  kann er so zählen, bevor der Flug beginnt (Z141). Pause und Hintergrund zählen nicht; wer immer vor 10 Sekunden
  schließt, bekommt nie einen ganzen Film (gewollt, E30-28 (1)).
- Alben, die ein Tester-Build vor dem 9.12.2026 je Plan gezählt hat, haben keine Album-Kennung und kosten beim
  Ergänzen noch einmal (Z143, nur Tester).
- Kommt nach 8 Sekunden kein Preis vom App Store, sagt der Kauf-Knopf „Gerade nicht verfügbar – nochmal
  versuchen“, ein Tipp lädt neu (A101 I-13). In TestFlight geht der Kauf erst mit dem Vertrag für kostenpflichtige
  Apps (A86). Bis dahin schaltet in Fuchs' eigenen Builds der Schalter „Vollversion (Test)“ alles ohne Kauf frei
  (E30-86); Builds für Tester haben ihn nicht.
- Der Diagnosebericht nennt die gespeicherte Zählung der Gratis-Alben „stored count damaged“, wenn eine Zahl unter 0
  liegt oder eine Zahl oder die Summe die größte mögliche Zahl (`Int.max`) erreicht (Z198). Die Regel dazu (Z213):
  Albumist zählt nur Alben, die es selbst angelegt hat, und keine Mediathek hält auch nur annähernd so viele. Eine
  solche Zahl kann also nicht von der App stammen und gilt als beschädigt, auch wenn sie genau `Int.max` ist oder die
  Summe genau dort endet; von einer echten Überschreitung lässt sie sich nach dem Kappen nicht mehr trennen
  (`FreeAlbumLedger.total`), und das muss sie auch nicht. Eine große Zahl darunter gilt nicht als beschädigt (wer kauft,
  kommt über 10 Alben). Die Zahlen, mit denen die App rechnet, ändert die Regel nicht.
- Seit Z210 und Z212 nennt der Diagnosebericht für beide Zähler (Gratis-Alben und Gratis-Filme), wie ihre zwei
  Kopien beim Lesen aussahen, jede für sich und bevor die App sie zusammenlegt („stored copies as read“): „ok“,
  „missing“, „not accessible“ (der Schlüsselbund gab den Eintrag nicht heraus, etwa vor der ersten Entsperrung),
  „later version“, „unreadable“, „damaged“, „not read yet“ und „none“ (keine Kopie im Schlüsselbund, etwa in
  Bedienungstests). Eine beschädigte Kopie nennt er auch, wenn die andere die Zahl schon richtig gestellt hat.
  Konnte eine Kopie nicht oder noch nicht gelesen werden, steht hinter der Zahl ihres Zählers „not checkable“: Der
  Zahl kann fehlen, was nur diese Kopie weiß. Auf den Schlüsselbund wartet der Bericht höchstens 5 Sekunden, danach
  sagt er „not read yet“ und nimmt nie einen Zustand an. Die Zustände gelten für den Start der App: Eine beschädigte
  Kopie, die die App danach neu schreibt, nennt er bis zum nächsten Start weiter. Ein Schlüssel `legacyUsed`, der
  nicht zum älteren Gesamtwert passt, gilt nur im Bericht als beschädigt (Z212). Zahlen, Tore und Schreiben hängen
  von alledem nicht ab.

## Offene technische Risiken
- **Nicht auf echten Geräten getestet.** Synthetisch geprüft: 100 000 Fotos (80 % nur in
  iCloud) in 54 s mit 563 MB Spitze auf dem Linux-Rechner der CI, ohne echte Bilderkennung.
  Laufzeit, Wärme und Akku auf iPhones sind ungemessen.
- PhotoKit kennt kein bedingtes Löschen: Kommt ein Foto in ein Album von Albumist, solange die
  Frage von iOS zum Löschen offen ist, geht das Album trotzdem (das Foto selbst bleibt in der
  Mediathek). Albumist zählt im Änderungsblock selbst noch einmal nach, direkt bevor iOS fragt
  (Prüfer 2, P2-08): Ein Foto, das vorher hineinkam (auch in den bis zu 30 Sekunden, in denen
  Albumist wartet, bis es für die Frage auf dem Bildschirm ist), hält das Album und seine Ordner;
  dann nimmt Albumist nur seine eigenen Fotos heraus. Die Frage selbst darf bis zu 300 Sekunden
  offen sein.
- Bleibt ein Album von Albumist so für eigene Fotos stehen, bleiben seine Ordner mit, und das
  Rückgängig gilt als vollständig (Z204): Albumist bietet kein „Rest rückgängig machen“ an, das
  nichts tun könnte, und nennt nach „Alles rückgängig machen“, was bleibt. Grenze (Z209): Nimmt
  der Nutzer das Album später heraus oder löscht es, bleiben die dann leeren Ordner stehen, bis er
  sie selbst löscht; Albumist bietet dafür nichts mehr an. Ebenso, wenn neben dem behaltenen
  Album auch ein eigenes Album des Nutzers im Ordner liegt (Test
  `aKeptAlbumNextToTheUsersOwnAlbumKeepsTheFoldersOnPurpose`).
- Ein beim Wiederanlauf nur über den Namen übernommenes leeres Album bleibt nach Rückgängig
  stehen (gewollt). Seit Prüfer 2, P2-01 (18.11.2026) selten: Die Kennung jedes neuen Albums
  und Ordners steht schon im Änderungsblock im Journal, bevor Fotos speichert; übernommen wird
  nur noch, wenn dieses Schreiben scheiterte (z. B. voller Speicher) oder bei Plänen älterer
  Versionen. Albumist sagt es dann nach dem Rückgängig („Etwas bleibt in Fotos“, mit Name und
  Ordner), und der Plan bleibt im Verlauf.
- Wird ein Hinzufügen in ein Album des Nutzers unterbrochen und ist der Ausgang unklar, nimmt
  Rückgängig ein dort doch angekommenes Foto nicht heraus (gewollt, zweite Gegenprüfung 1.1).
  Der Änderungsbeleg zeigt den Schritt als nicht bestätigt; nach dem Rückgängig (auch nach
  „Alles rückgängig machen“) sagt Albumist, wie viele Fotos in welchem Album bleiben, und der Plan
  bleibt im Verlauf statt zu verschwinden (P2-01).
- Zwei Pläne füllen dasselbe Album (Prüfer 2, P2-09, entschieden 26.11.2026): Rückgängig nimmt
  nur Fotos heraus, die kein anderer angenommener Vorschlag dort haben will (`ChangePlan.wanted`,
  `UndoPlanner.keptForOthers`); Albumist sagt danach, wie viele Fotos in welchem Album bleiben.
  Das spätere Rückgängig des anderen Vorschlags nimmt sie mit. Grenze: Pläne aus Versionen vor
  dieser Änderung haben ihre Wünsche nicht aufgeschrieben; für sie zählt, was sie selbst
  hinzugefügt haben, und ihr Rückgängig verhält sich wie vorher. Ein unterbrochener Plan, der
  mit „Alles zurücknehmen“ zurückgeht, prüft andere Pläne nicht (er legt nur Fehlendes dazu).
  Behält ein Rückgängig ein von Albumist angelegtes Album für einen anderen Vorschlag, gibt es
  das Gratis-Album trotzdem zurück; hat der andere Vorschlag dort nichts hinzugefügt, zählt das
  Album danach nicht mehr (zugunsten des Nutzers). Das Rückgängig eines Plans nimmt auch Fotos
  aus seinen Alben, die er dort haben wollte und die von Albumist sind, wenn kein anderer Plan
  sie mehr will (so gehen die Fotos mit, die ein früheres Rückgängig für ihn ließ).
- Beispielfotos entfernen (Prüfer 2, P2-05): Gelöscht wird nur ein Foto, dessen Dateiname und
  Aufnahmedatum im Löschblock selbst noch zu einem Beispielfoto passen
  (`SampleLibrary.isSample`), egal was in der gespeicherten Liste steht; ein Album nur, solange
  es nichts anderes hält, ein Ordner nur, solange alles darin mitgeht. Hat der Nutzer Name oder
  Datum eines Beispielfotos in Fotos geändert, bleibt es: Albumist sagt, wie viele Fotos
  geblieben sind, und vergisst sie. Offen: Nach Löschen und Neuinstallieren von Albumist ist die
  Liste weg; die Beispielfotos bleiben dann als normale Fotos in der Mediathek, und „Entfernen“
  wird nicht mehr angeboten (die Prüfung könnte sie wiederfinden, das ist noch nicht gebaut).
- Das Journal schreibt mit `synchronous = FULL`, aber ohne `PRAGMA fullfsync` (Prüfer 2,
  P2-07): Nach einem Stromausfall kann auf Apple-Geräten der letzte Eintrag fehlen, obwohl Fotos
  die Änderung hat. Seit P2-01/P2-07 legt „Fortsetzen“ dann nichts doppelt an (die Kennung neuer
  Alben steht in einem eigenen Eintrag im Änderungsblock), und Fotos des ersten offenen Schritts,
  die schon im Album liegen, gelten in Albumists eigenem Album als seine, im Album des Nutzers
  als unklar (Rückgängig lässt sie und nennt sie). `fullfsync` ist nicht eingeschaltet: Es kostet
  bei jedem Journal-Eintrag eine volle Leerung des Gerätespeichers, und wie lange das auf einem
  iPhone bei Hunderten Schritten dauert, ist nicht gemessen. Offen für eine Messung auf dem Gerät.
- Nimmt der Nutzer während einer Unterbrechung alle Fotos aus einem Album, das der Plan gerade
  angelegt hat, und tippt danach „Rest anlegen“, legt Albumist sie wieder hinein: Das lässt sich
  nicht von einer Anfrage unterscheiden, die Fotos nie erreicht hat (gewollt, `DECISIONS.md`).
  Rückgängig nimmt genau diese Fotos wieder heraus.
- Benennt der Nutzer ein Album zwischen Ausführen und Abschluss um, zeigt der Beleg den Namen
  zum Zeitpunkt der Ausführung.
- Die Sicherung der Entscheidungen (I12) erkennt eine andere Mediathek an den Album-Kennungen.
  Mit iCloud-Fotos auf einem neuen iPhone können die Kennungen abweichen; dann kommen nur die
  Entscheidungen zurück, nicht Alben und Verlauf. Seit PRIV-15 (22.12.2026) entscheidet nicht mehr eine
  einzige Albumliste: Fehlende Alben werden einzeln erfragt, die Liste zweimal gelesen, und was dann noch
  nicht passt, bleibt neben der Sicherung liegen (`AlbumsAside`) und kommt von selbst zurück, sobald
  mindestens die Hälfte seiner Alben da ist. Kommen sie dann erst nach und nach, gelten die noch fehlenden wie
  sonst als gelöscht, bis Fotos sie wieder zeigt (Z678). Mit eingeschränktem Fotozugriff wartet die Prüfung, bis Albumist alle
  Fotos sehen darf. Auf echten Geräten (Backup und Wiederherstellen) ist das noch ungetestet.
- Albumist gelöscht und neu installiert (A173, E30-108): Alben, Verlauf und Rückgängig kommen ohne Frage zurück,
  sobald Albumist alle Fotos sehen darf (`AlbumMemoryKeeper`; Schlüsselbund dieses iPhones). Was nicht zurückkommt:
  - Änderungen, die schon rückgängig gemacht sind, und Änderungen, deren Alben der Nutzer alle selbst gelöscht hat,
    stehen nicht mehr im Verlauf (Rückgängig täte dort nichts). Der Verlauf nennt die heutigen Albumnamen, denn das
    Merkbuch enthält keine Namen.
  - Das Rückgängig von „Album entfernen“ und vom Umbenennen oder Verschieben bestehender Alben, und andere eigene
    Entscheidungen (Regeln, Ausnahmen, Einstellungen, eigene Namen): Sie gehen mit der App verloren.
  - Ein neues iPhone: Die Einträge bleiben auf dem alten, und die Album-Kennungen können dort andere sein. Möglicher
    nächster Schritt: `PHCloudIdentifier` in der Sicherung.
  - Ein Foto, das der Nutzer aus dem Album nahm und selbst wieder hineinlegte, ohne dass Albumist dazwischen offen war,
    ist von einem Foto von Albumist nicht zu unterscheiden: Rückgängig nimmt es aus dem Album (das Foto bleibt in der
    Mediathek). Und nahm der Nutzer ein Foto heraus, das eine spätere Änderung wieder hineinlegte, gehört es danach nur
    noch zu dieser.
  - Dass Einträge im Schlüsselbund das Löschen der App überleben, verspricht Apple nicht; es ist seit Jahren so und auf
    dem Simulator mit iOS 27.2 gemessen (500 von 500, Lauf 51075704229). Mit jeder neuen iOS-Version prüft es
    `mac-proof.yml`, Modus `keychain`, und Fuchs einmal am iPhone.
  - Zeigt Fotos ein Album schon, aber noch nicht alle seine Fotos (iCloud lädt), gelten die fehlenden als vom Nutzer
    herausgenommen: Rückgängig lässt sie später im Album. Ohne Neuinstallation ist das seit 28.12.2026 anders (Z678, Z644):
    Fehlt ein Foto in der ganzen Mediathek, gehört es wieder Albumist, sobald es im Album zurück ist.
  - Fehlt ein Album von Albumist gerade überall in Fotos und nimmt ein Rückgängig alles andere aus seinem Ordner,
    sieht der Ordner leer aus und geht mit, wie ohne Neuinstallation.
  - Ein Eintrag bleibt, solange sein Album fehlt, auch für immer; in der App gibt es keinen Knopf, der das Merkbuch
    löscht (vor dem App Store prüfen).
- Ein Album, das erst in Fotos erscheint, nachdem seine Änderung zurückgenommen wurde (Fotos hatte nicht geantwortet;
  N-02), steht seit 22.12.2026 als eigene Zeile im Verlauf und lässt sich dort zurücknehmen. Es zählt nicht als
  Gratis-Album (zugunsten des Nutzers).
- Aus einer Reise genommene Fotos (Z594) holt nur das „Rückgängig“ direkt danach zurück; später gibt es in der App noch keinen Weg.
  Trennt man eine zusammengelegte Reise wieder und hatte alle Fotos eines Teils herausgenommen, steht dieser Teil leer da.
- Reise-Werkstatt (I07): Teilen und Zusammenlegen geht nur, solange Albumist das Reise-Album
  noch nicht angelegt hat (sonst erst rückgängig machen) und kein unterbrochener Plan darauf wartet, es
  fertig anzulegen (erst „Rest anlegen“ oder rückgängig machen). Tage richten sich nach der Zeitzone des
  Geräts, nicht nach der am Reiseort.
  Zusammenlegen geht nur mit dem direkten Nachbarn: Liegt dazwischen eine Reise, deren Album schon steht oder die abgewählt ist,
  fehlt das Angebot (Z828, Test `aTripThatStaysIsNeverJoinedOver`).
- Reiseart (Tagesausflug, Wochenende) richtet sich nach der Zielzeitzone nur, wenn die
  Online-Ortsbestimmung sie geliefert hat; sonst nach dem Gerätekalender.
- Eine Änderung nur der GPS-Genauigkeit eines Fotos wird nicht als Ortsänderung erkannt.
- Verhalten bei sehr großen Alben in einer PhotoKit-Transaktion (Schritte sind auf 500
  Fotos begrenzt).
- Die Apple-Intelligence-Funktionen sind im Cloud-Simulator nicht verfügbar und deshalb
  ungetestet; sie sind abgesichert (bei Fehler oder Nichtverfügbarkeit greift die normale Suche).
- StoreKit-Kauf ist erst mit App-Store-Connect-Eintrag testbar.
- Der frühere Arbeitsname „Sortly“ steht nur noch in gespeicherten Namen, die bleiben müssen (Datenbank-Datei älterer Builds, Schlüssel der Album-Einträge).
- Der Selbsttest auf dem iPhone (A157) prüft, ob Albumists Ergebnis zu sich selbst passt. Eine Reise, die gar nicht erkannt
  wurde, oder ein falscher Ort fällt ihm nicht auf. Mit einer Zweitwohnung oder mit
  wenigen Fotos von zu Hause (23.12.2026) kann sich mit der Tageszeit ändern, welcher Ort als Zuhause gilt, und damit, welche
  Tage Reisen sind; das zählt er als Verdacht (V5), nicht als Fehler, weil nur der Nutzer weiß, wo er wohnt. Eine zweite Analyse vergleicht er nur, wenn Fotos, Alben, Einstellungen und Entscheidungen seit der
  vorigen gleich geblieben sind und die vorige keine Vorschläge vor ihrem Ende gezeigt hat (22.12.2026). Liegt das Zuhause so nah
  an einem Flughafen, dass ohne die Fotos dort kein Zuhause mehr zu erkennen ist, kann er nachts nicht immer sagen, ob eine
  gedrehte Welt dieselben Reisen gäbe; dann steht in der Diagnose „cannot be told with this library“ statt einer Zahl. Dasselbe
  gilt für die gedrehte Welt, wenn jemand „Kein Zuhause“ gewählt hat (23.12.2026).
- Nimmt man das letzte Foto eines Landes heraus, während die Weltkarte offen ist, steht das Land dort noch, bis man sie schließt
  (Z674, 28.12.2026); Pass, Zahlen und Siri rechnen sofort neu.
- Fehlen in der Liste der Fotos-App auf einmal alle oder mindestens ein Viertel (und zwanzig) der Fotos, die Albumist kennt (Z632,
  28.12.2026), fragt Albumist einige davon einzeln nach. Kennt Fotos sie, war die Liste unvollständig: Der Lauf endet und kommt von
  selbst wieder. Kennt Fotos sie nicht, verschwinden sie aus Albumist, ihre Analyse bleibt aber einen Tag aufgehoben. Wer wirklich so
  viele Fotos löscht, merkt davon nichts, außer dass bis dahin jeder Lauf die ganze Mediathek liest. Ob iOS wirklich je eine leere
  Liste nennt, ist nicht belegt.
