# Albumist auf dem eigenen iPhone: TestFlight einrichten

Mit TestFlight läuft Albumist als echte App auf dem iPhone, mit der echten Mediathek und ohne
Zeitlimit. Eine neue Version testet, baut, signiert und lädt GitHub zu TestFlight hoch, sobald
jemand den Lauf startet (Actions > **TestFlight** > Run workflow auf `main`,
`.github/workflows/testflight.yml`) oder morgens der tägliche Build startet, und nur, wenn jedes
Tor des Laufs grün ist; seit 19.11.2026 ohne deinen Klick (Abschnitt „Hochladen ohne Klick“ und
`docs/launch/FREIGABE_EINRICHTEN.md`).
Alles hier geht vom Windows-PC im Browser oder vom iPhone aus; ein Mac ist nicht nötig.

## 1. Apple Developer Program beitreten (einmalig, 99 € im Jahr)

- Am einfachsten auf dem iPhone mit der App **Apple Developer** (App Store): Konto > Jetzt
  registrieren. Alternativ im Browser: https://developer.apple.com/programs/enroll/
- Als **Einzelperson** anmelden. Dann steht dein Name im App Store als Anbieter. Für einen
  Firmennamen braucht Apple eine D-U-N-S-Nummer, das dauert länger.
- Apple prüft deinen Ausweis. Die Freischaltung dauert meist ein bis zwei Tage.

## 2. Bundle-ID und App anlegen

1. https://developer.apple.com/account/resources/identifiers/list öffnen, **+** > App IDs > App.
   - Beschreibung: `Albumist`
   - Bundle ID: **Explicit**, `app.albumist.ios`
   - Keine besonderen Funktionen ankreuzen. Speichern.
2. https://appstoreconnect.apple.com > Apps > **+** > Neue App.
   - Plattform iOS, Name `Albumist`, Primärsprache Deutsch,
     Bundle-ID `app.albumist.ios`, SKU `albumist-ios`, Zugriff: Vollzugriff.

## 3. Schlüssel für GitHub erzeugen

1. App Store Connect > Benutzer und Zugriff > **Integrationen** > App Store Connect API >
   Team-Schlüssel > **+**.
2. Name `GitHub`, Zugriff **Admin** (nur damit kann GitHub das Verteilungszertifikat in der
   Cloud verwenden).
3. **Schlüssel laden** (`AuthKey_XXXXXXXXXX.p8`). Das geht nur ein einziges Mal; Datei gut
   aufheben.
4. Notieren: **Schlüssel-ID** (in der Tabelle) und **Issuer-ID** (über der Tabelle).
5. Team-ID: https://developer.apple.com/account > Mitgliedschaft > **Team-ID** (10 Zeichen).

## 4. Vier Secrets in GitHub eintragen (in der Umgebung `testflight-upload`)

Seit 18.11.2026 liegen sie nicht mehr als Repository-Secrets, sondern als Secrets der
GitHub-Umgebung `testflight-upload`, die nur der Zweig `main` benutzen darf. Anlegen, die Regel
`main` setzen und die Secrets dort speichern: `docs/launch/FREIGABE_EINRICHTEN.md`.

| Name | Inhalt |
|---|---|
| `ASC_KEY_ID` | Schlüssel-ID |
| `ASC_ISSUER_ID` | Issuer-ID |
| `ASC_KEY_P8` | Inhalt der .p8-Datei (mit Editor öffnen, alles kopieren, auch die Zeilen BEGIN und END) |
| `APPLE_TEAM_ID` | Team-ID |

Danach baut GitHub einen TestFlight-Build, sobald jemand Actions > **TestFlight** > Run workflow
auf `main` startet oder der tägliche Build startet, und lädt ihn hoch, wenn alles grün ist.

## 5. Auf dem iPhone installieren

1. App Store Connect > Albumist > **TestFlight** > Interne Tests > Gruppe anlegen (zum Beispiel
   „Ich“) und dich selbst hinzufügen.
2. App **TestFlight** aus dem App Store laden und mit derselben Apple-ID anmelden.
3. Albumist erscheint dort, sobald Apple den ersten Build verarbeitet hat (meist 5 bis
   30 Minuten nach dem Hochladen).

Käufe in TestFlight kosten nichts (Testumgebung von Apple). Damit „Freischalten“ funktioniert,
braucht es in App Store Connect einen In-App-Kauf vom Typ „Nicht verbrauchbar“ mit der
Produkt-ID `app.albumist.ios.unlock`.

## Abstürze und Feedback abholen

Was Tester in TestFlight schicken (Feedback mit Screenshot und Kommentar, Absturzberichte mit
Absturzprotokoll), fragt GitHub jeden Morgen um 06:00 UTC von selbst ab
(`.github/workflows/asc-feedback.yml`, Skript `.github/scripts/asc_feedback.py`). Von Hand:
Actions > **TestFlight feedback** > Run workflow.

- **encrypted** (täglich und Standard, seit 20.11.2026): Kommentare, Screenshots und
  Absturzprotokolle der letzten 14 Tage, mit openssl verschlüsselt an das Zertifikat
  `.github/feedback-recipient.pem` (Fingerabdruck fest im Skript); hochgeladen wird nur die
  verschlüsselte Datei (Artefakt **testflight-feedback-encrypted**, 7 Tage), die Zusammenfassung
  zeigt nur Anzahlen. Lesen mit dem privaten Schlüssel: `tools/feedback_inbox.py`
  (`docs/launch/FREIGABE_EINRICHTEN.md`, „Freiwillig“). Erlaubt auch bei öffentlichem Repository.
- **counts** (von Hand): die Zusammenfassung des Laufs zeigt nur, wie viele
  Feedbacks und Abstürze jeder Build hat, und das Datum des neuesten. Kommentare, Gerätedaten,
  Screenshots und Absturzprotokolle werden dabei gar nicht erst abgefragt, nichts wird
  gespeichert oder hochgeladen. Die Inhalte selbst stehen in App Store Connect > Albumist >
  TestFlight > Feedback (Screenshots und Abstürze).
- **full** (Kommentare, Screenshots, vollständige Absturzprotokolle mit den obersten Zeilen in
  `report.md`, alles im Artefakt **testflight-feedback**, 7 Tage) geht nur, solange das Repository
  **privat** ist. Auch dann zeigt die Zusammenfassung des Laufs nur die Anzahlen und „Details im
  Artefakt“, denn Zusammenfassungen bleiben etwa 90 Tage stehen. Das Skript fragt GitHub selbst danach; bei einem
  öffentlichen Repository bricht es mit „Mode full is refused“ ab, bevor irgendetwas abgeholt wird.
  Grund: die Zusammenfassung eines öffentlichen Repositorys kann jeder lesen, das Artefakt jeder
  mit GitHub-Konto laden, und Screenshots einer Foto-App können eigene Fotos der Tester zeigen.
- **Bevor das Repository wieder öffentlich wird:** alle Läufe von „TestFlight feedback“, die mit
  full liefen, löschen (Actions > TestFlight feedback > Lauf öffnen > „…“ > Delete workflow run).
  Damit verschwinden ihre Protokolle und Artefakte.
- E-Mail-Adressen und Namen der Tester holt das Skript nie, auch nicht bei full. Texte der Tester
  erscheinen nur als Text (kein HTML, keine Links, keine Erwähnungen) und nie im Protokoll des Laufs.
- Eigener Schlüssel, nicht der des Uploads (seit 18.11.2026): den Upload-Schlüssel bekommt nur
  der Upload-Job. Der Feedback-Schlüssel hat die Rolle **Developer** und
  liegt als Secrets `ASC_FEEDBACK_KEY_ID`, `ASC_FEEDBACK_ISSUER_ID` und `ASC_FEEDBACK_KEY_P8` in
  der Umgebung `asc-feedback`, die nur `main` benutzen darf; der erste Job prüft das
  (`docs/launch/FREIGABE_EINRICHTEN.md`, „Freiwillig“). Bis es die Umgebung gibt, holt ein
  zweiter Job mit den gleichnamigen Repository-Secrets ab und warnt, dass sie noch nicht auf
  `main` beschränkt sind; eine Umgebung mit anderer Regel macht den Lauf rot. Abgeholt wird nur
  auf `main`. Ohne die Secrets meldet der Lauf nur „Skipped“. Mit einer Rolle ohne Lesezugriff meldet er „HTTP 403“ und nennt
  die fehlende Rolle (Admin, App Manager oder Developer geht). Die Rolle eines Schlüssels lässt
  sich nicht ändern: neuen Schlüssel mit passender Rolle erzeugen, alten widerrufen, die drei
  Secrets ersetzen. Geprüft 16.11. (damals noch mit dem Upload-Schlüssel): Feedback und Abstürze
  lassen sich lesen (Lauf 43969243298); mit einem Developer-Schlüssel noch nicht erprobt.
- Der tägliche Lauf und „Run workflow“ gehen erst, wenn die Datei in `main` ist (GitHub plant
  und startet Workflows nur von dort). In einem öffentlichen Repository schaltet GitHub den
  Zeitplan nach 60 Tagen ohne Aktivität ab; dann Actions > TestFlight feedback > „Enable workflow“.
- Noch nicht mit echten Daten erprobt (bisher gab es kein Feedback und keinen Absturz): das Abholen
  der Absturzprotokolle (`crashLog`) und das Laden der Screenshots. Beides ist nur mit
  nachgebauten Antworten getestet und läuft ohnehin nur bei full.

## Gut zu wissen

- Interne Tester (bis 100 Personen aus dem eigenen Team) brauchen keine Prüfung durch Apple.
  Externe Tester per Link brauchen eine kurze Beta-Prüfung beim ersten Build.
- Ein TestFlight-Build läuft 90 Tage.
- Die Bundle-ID `app.albumist.ios` lässt sich nach dem ersten Hochladen nicht mehr ändern.
- Ablauf in GitHub (ein Lauf, Profi-Analyse, 17.11.2026): Actions > **TestFlight** > Run workflow
  auf `main` (oder `gh workflow run testflight.yml --ref main`). Der Lauf prüft genau diesen Commit
  selbst: nebeneinander CI (Regeln, Kern-Tests, iOS-Tests auf einem Mac), den kleinen Härtetest (seit A166,
  22.12.2026, daneben statt danach) und den Release-Kurztest (unten), nach CI die UI-Tests
  (kleines Tor: nur zwei Gruppen, Abschnitt „Zwei Tore“), bei beiden Toren. Nur wenn alles grün ist (seit 19.11.2026 ohne Klick, `docs/launch/FREIGABE_EINRICHTEN.md`),
  baut ein Mac das Archiv, prüft es, signiert es beim Export, lädt es hoch und setzt „Was testen“;
  danach bekommt der Commit das Git-Tag `build-<Nummer>`. Zwei bis zweieinhalb Stunden bis zum
  Upload-Job, wenn alle UI-Gruppen laufen (die UI-Tests allein 75–100 Minuten); läuft keine
  (Abschnitt „UI-Tests: nur betroffene Gruppen“), bestimmt der langsamere von CI und Härtetest die
  Dauer, bei beiden Toren: 50–67 Minuten bis zum UI-Tor (A166, Abschnitt „Härtetest neben CI“). Dann
  15–20 Minuten bis zum Hochladen, „Was testen“ setzt derselbe Job meist wenige Minuten danach
  (höchstens 20). Kein Teil wartet auf andere Läufe. Ein zweiter TestFlight-Lauf wartet, bis der
  erste ganz fertig ist. Wiederholungen nach einem
  Simulator-Ausfall und Tests, die erst in der Wiederholung grün wurden, zählt der Job „Repeats and
  flaky tests“ für UI-Tests, Härtetest und Release-Kurztest zusammen.
- Release-Kurztest (Prüfbefund P5-03, 19.11.2026): alle UI-Tests laufen auf einem Debug-Build mit
  Test-Schaltern; die Release-Fassung, die hochgeladen wird, startete vorher kein Test. Der Job
  „Release build smoke test (UI)“ baut die UI-Tests mit `-configuration Release` und lässt einen
  Test laufen (`App/AlbumistUITests/ReleaseSmokeUITests.swift`): Einführung, Beispiel-Mediathek und
  Analyse, empfohlene Vorschläge, ein Plan in den Gratis-Alben, in Fotos angelegt, ohne
  Test-Schalter wie bei einem neuen Nutzer. Bei beiden Toren, neben CI und Härtetest (rund
  15–20 Minuten, kürzer als der Härtetest; der Simulator startet erst nach dem Release-Bau, seit 4.12.2026: daneben
  brauchte der Bau auf dem Mac mit 3 Kernen und 7 GB 22–29 statt 8–9 Minuten und einmal über 75, Lauf 47415575827),
  und er muss grün sein, sonst wird nicht hochgeladen; ein
  übersprungener Test zählt als Fehler. Nie mehr als fünf Macs zugleich: im TestFlight-Lauf laufen
  höchstens drei UI-Gruppen gleichzeitig, die längste (Gerätebedingungen) zuerst; die zwei kurzen
  warten auf einen Mac und sind trotzdem vor ihr fertig, der Lauf dauert also nicht länger.
  Ein roter Release-Kurztest gilt nur für seinen Lauf: „Re-run failed
  jobs“ macht ihn nicht grün, ein neuer Lauf auf derselben App startet ihn aber neu (anders als
  eine UI-Gruppe und der Härtetest, deren Rot das UI-Tor für diese App und diesen Testcode behält). Der tägliche
  Build startet keinen neuen Lauf auf einem Commit, der schon in einem TestFlight-Lauf war (oder
  nur Doku dazu bringt); von Hand erst die Ursache beheben. **Ungeprüft bis zum ersten Lauf auf einem Mac.**
- Kein Push in `main` startet einen Build (16.11.: das Zusammenführen der Webseite startete sonst einen Build mit altem
  App-Stand), ein Merge nur, wenn sein Pull Request das Label `build` hat (seit 28.12.2026, Abschnitt „Von selbst
  zusammenführen und bauen“). Sonst startet von selbst nur der tägliche Build mit kleinem Tor (`daily-build.yml`, Abschnitt
  „Zwei Tore“); er lädt seit 19.11.2026 ohne
  Klick hoch, wenn alles grün ist, als internen Build nur für dich. Läufe auf anderen Zweigen als `main` tun nichts (der erste Job läuft nur
  auf `main`, die Umgebung lässt nur `main` zu). Der alte Release-Zweig `claude/sortly-app` lädt
  nichts mehr hoch (Beschluss Fuchs 18.11., Zweig bleibt bestehen): seit 1358f7f lässt sich seine
  `testflight.yml` nur von Hand starten und bricht sofort ab, ohne Secrets, ohne Mac, ohne
  Push-Auslöser.
- Ist ein Test rot: den Fehler beheben und einen **neuen** Lauf starten (wackelnde Tests werden
  gezählt und behoben, nie versteckt). Ein roter Test wird nie per Wiederholung grün: der
  Upload-Job eines späteren Versuchs liest alle Schritte der früheren Versuche und lädt nicht
  hoch, wenn einer in einem Test, einer Regel, einem Bau oder beim Archiv scheiterte
  (`.github/scripts/earlier_attempts.py`). **Re-run failed jobs** hilft nur, wenn die Technik
  versagt hat: Runner oder Container nicht gestartet, Simulator nicht hochgefahren, gebaute Tests,
  Checkout oder XcodeGen (festgelegte Version aus `.github/toolchain.json`, mit Prüfsumme, Schritt „Install XcodeGen“) nicht angekommen,
  seit E30-215 auch die Simulator-Laufzeit (Schritt „Select pinned Xcode“, der sie lädt, wenn sie im Abbild fehlt), Hochladen zu
  App Store Connect abgebrochen. Maßgeblich ist der Schritt, nicht die Ursache: geht der Runner
  mitten in einem Testschritt verloren (etwa „Run UI tests“), wird der Lauf dort abgebrochen
  oder hakt „Generate Xcode project“, braucht es ebenfalls einen
  neuen Lauf. Erlaubte Ausfälle stehen als Warnung in der Zusammenfassung des Upload-Jobs und in
  der Nachricht des Tags („attempt 2; earlier attempts: …“). Kann der Upload-Job die früheren
  Versuche nicht lesen (GitHub-API antwortet nicht), lädt er ebenfalls nicht hoch; dann nur ihn
  wiederholen. Die gebauten UI-Tests bleiben für **Re-run failed jobs** 3 Tage liegen; danach
  einen neuen Lauf starten. Hat ein Lauf schon hochgeladen (es gibt den Tag `build-<Nummer>` des
  Laufs), hält jede Wiederholung im ersten Job und am Anfang des Upload-Jobs an („Not uploaded by
  this run yet“): dieselbe Build-Nummer nähme App Store Connect nicht noch einmal; ein neuer Build
  braucht einen neuen Lauf. Dasselbe gilt über Läufe hinweg: war eine UI-Gruppe für genau diese
  App und genau ihren Testcode einmal rot, zählt ein späteres Grün derselben Kombination nicht,
  auch nicht aus einem anderen Lauf. Erst eine Änderung am Test oder an der App (die Korrektur)
  macht sie wieder hochladbar.
- Kein Notfall-Weg ohne Tests: den Schalter **force** (lud ohne jeden Test hoch) hat Fuchs am
  17.11.2026 gestrichen; er ist seit 18.11. auch aus `testflight.yml` und den Skripten entfernt
  (Prüfbefund G5-02/G6-02). Auch ein eiliger Build wartet auf CI, UI-Tests, Härtetest und das
  UI-Tor. Ein Test in `.github/scripts/tests/test_workflows.py` schlägt fehl, sobald ein
  Workflow wieder eine Eingabe oder ein Skript einen Schalter zum Überspringen bekommt. Die
  einzige Wahl ist das Tor (groß oder klein, beide von Fuchs beschlossen, Abschnitt „Zwei Tore“).
- Welcher Build an Tester gehen darf (Entscheidungen 10 und 12, 18.11.2026): `docs/TEST_PLAN.md`,
  Abschnitt „Tore“. Dieser Lauf setzt die Tests des großen Tors durch; Fälle mit ⛔ im Testplan
  prüft vor jeder Weitergabe an Tester der Koordinator. Offene Fälle ohne ⛔ halten keinen Build auf.
- Härtetest (Regel Fuchs, 17.11.2026, und Entscheidung 4): vor jedem TestFlight-Build, mit beiden
  Toren, der kleine Durchgang mit 10.000 Fotos und 15 Minuten Messung (rund 45 Minuten); auch vor
  dem täglichen Build mit kleinem Tor, denn er lädt auch hoch. Er
  läuft im TestFlight-Lauf neben CI (A166, 22.12.2026; vorher erst danach) und muss grün sein, sonst wird nicht hochgeladen;
  grün heißt, test12 ist rechtzeitig durchgelaufen (ein übersprungener test12 zählt als Fehler).
  Für Test, Simulator-Neustart und den erlaubten zweiten Versuch gilt zusammen dieselbe Frist ab Testbeginn
  (48 Minuten bei 10.000 Fotos und 15 Messminuten, höchstens 130 Minuten). Ein später Erfolg zählt als Fehler.
  Für einen Handstart unter Actions > **UI stress** > Run workflow die Vorgaben unverändert lassen (oder `gh workflow run
  ui-stress.yml --ref <Zweig>`). Der volle Durchgang mit 50.000 Fotos läuft nur wöchentlich nachts
  (Sonntag 00:40 UTC, erst wenn der Workflow in `main` ist; in einer eigenen Gruppe, die
  Mac-Warteschlange ersetzt ihn nie) und vor dem Start im App Store. Der letzte volle Durchgang,
  Lauf 44116350940 (17.11.), ist **fehlgeschlagen**: zu Beginn von Schritt 4 stand die
  Fortschrittszeile 13,7 s still (Grenze 10 s). Die Korrektur (9ff0dfc) ist in diesem Stand; ein
  neuer voller Durchgang damit steht aus.
- **Seit 26.11.2026 keine gemeinsame Schlange `mac-queue` mehr** (Befund des Koordinators: GitHub
  hält je Gruppe nur einen wartenden Lauf und bricht ihn still ab, sobald ein weiterer kommt; so
  verdrängte ein Härtetest den wartenden UI-Lauf eines anderen Strangs). Jetzt hat jeder Pull
  Request eine eigene Gruppe (`ui-pr-<Nummer>`, Rauchtest eines Entwurfs `ui-smoke-<Nummer>`),
  jeder Zweig-Lauf von Hand `ui-branch-<ref>`, jeder Zweig-Härtetest `stress-branch-<ref>`, `main`
  `mac-queue-main` und `stress-main`. Einen wartenden Lauf ersetzt nur ein neuerer desselben PRs
  oder Zweigs (er prüft den neueren Stand). Läufe verschiedener Stränge warten auf einen freien
  Mac in der Warteschlange des Kontos (fünf Macs), die nie etwas abbricht. Der folgende Punkt
  beschreibt den Stand davor.
- Mac-Warteschlange (Profi-Analyse, 17.11.2026): UI-Läufe und Härtetests aller Zweige laufen
  nacheinander, nie zwei zugleich. Es wartet höchstens einer; startet ein weiterer, ersetzt er den
  wartenden, der dann als „abgebrochen“ erscheint und später neu gestartet werden muss. Ein
  TestFlight-Lauf steht nicht in dieser Schlange: seine UI-Tests und sein Härtetest gehören nur zu
  ihm, nichts hält sie auf oder ersetzt sie. Darum TestFlight starten, wenn die Schlange leer ist.
  Ebenfalls außerhalb: der wöchentliche volle Härtetest und Pull Requests aus Forks (je eine
  eigene Gruppe). **Beim ersten TestFlight-Lauf prüfen**, dass UI-Tests und Härtetest nicht auf
  `mac-queue` warten (ihre Gruppen heißen `testflight-ui-<Lauf-ID>` und
  `testflight-stress-<Lauf-ID>`); in echt gelaufen ist das noch nicht.
- Eine GitHub-Version (Workflow **Release**) braucht weiter einen grünen CI-Lauf und einen grünen
  Lauf **UI flow** genau dieses Commits; die Tests im TestFlight-Lauf zählen dafür nicht
  (`.github/scripts/ci_gate.py`). Das Tor liest alle Seiten der CI- und UI-Läufe dieses Commits. Auch das älteste Rot
  oder eine frühere Wiederholung sperrt das Tag. Fehlen Läufe oder widersprechen sich die Seiten, bleibt es gesperrt.
  Übersteigt der Text der Veröffentlichung mit Schlusszeile 125.000 Zeichen, nimmt `release_notes.py` je Rubrik die neuesten
  Einträge, soweit sie hineinpassen, und verlinkt auf die vollständige `docs/CHANGELOG.md` des veröffentlichten Commits.
  Einträge „Nur in Fuchs' eigenen Builds“ lässt der Auszug aus.
- Welcher Commit in einem Build steckt: die App trägt ihn in ihrer Info.plist (`AlbumistCommit`,
  daneben die Build-Nummer `CFBundleVersion` und das Xcode `DTXcodeBuild`). Vor dem Hochladen prüft
  der Lauf alle drei. Archiv und Export laufen im selben Job auf demselben Mac, dazwischen wird
  nichts weitergereicht. Gebaut wird mit dem festgelegten Xcode aus
  `.github/toolchain.json`, nie mit einer Beta. Nach dem Hochladen trägt der Commit das Git-Tag
  `build-<Nummer>` (`git show build-41` zeigt den Code von Build 41 und in der Nachricht des
  Tags, ob die Tests liefen).

## UI-Tests: nur betroffene Gruppen (Regel Fuchs, 17.11.2026)

Die UI-Tests laufen in sechs Gruppen (`.github/ui-groups.json`): große Mediathek und
Durchklick-Test (`large-library`, seit 27.11.: nicht in Pull Requests, sondern vor jedem Upload,
nachts um 02:10 UTC auf main und von Hand), Apples Audit einmal auf dem kleinen iPhone
(`contrast`; bis S5, 29.11., dazu `accessibility`: der Rundgang ist jetzt Bildtest im Mac-Job von CI,
`docs/TEST_PLAN.md` „S5“), übrige Abläufe mit Kauf und
Suche (`flow-other`), Gerätezustände (`device`), voller Ablauf mit Video (`flow-full`); bis zu
vier zugleich (im TestFlight-Lauf drei). Ein Pull Request braucht mit dem Bau („UI build“) und dem Mac-Job „Core and app
tests hard (macOS)“ für seine vier Gruppen sechs Macs, das Konto hat fünf. Darum startet `contrast`, die kürzeste
(„after_build“ in `.github/ui-groups.json`), seit E30-121 (23.12.2026) im Job `ui-late` erst, wenn der Bau nach 3 bis 4
Minuten fertig ist, auf dessen Mac; so fragt der UI-Lauf nie mehr als fünf Macs an. Vorher standen alle vier zugleich
an, und in 4 von 6 vollen Läufen bekam `contrast` vor der längsten Gruppe einen Mac. Laufen weniger als vier Gruppen
(`ui_evidence.MAC_GROUPS`) oder wird der Mac-Job übernommen, startet `contrast` mit den anderen. Bekommt sie keinen Mac,
ersetzt `ui-watch` sie wie jede Gruppe, und ohne ein eigenes Grün bleibt „UI verdict (full)“ rot
(`test_a_late_group_that_never_started_keeps_the_verdict_red`). Vom 27.11. bis dahin wartete sie („after_core“) auf den
Mac-Job, seit A74 (30.11.) nur noch in Läufen von Hand mit `large-library`: Der letzte Lauf von #53 (46487845723) hatte
nur `contrast` geplant und 39 Min. darauf gewartet, während ein einziger Mac arbeitete. Seit 27.11. spät startet ein Push auf einen bereiten PR keinen Mac-Job
von CI mehr („iOS build and tests (macOS)“, rund 29 Min.): alles, was er testet, testet der
volle Lauf selbst (App bauen und ihre Unit-Tests mit StoreKit in „Core and app tests hard
(macOS)“, UI-Tests bauen in „UI build“, die Kerntests seit A176 in „Core tests (Linux)“;
`test_workflows.py` `ReadyPullRequestTests` prüft es Schritt für Schritt). Vorher fragte so ein Push sechs Macs an, und `contrast` wartete 22 Min.
(Lauf 46048374332). Entwürfe, `main`, Läufe von Hand und TestFlight behalten den CI-Mac-Job; auf `main` seit A75
nur, wenn der volle Lauf des Pull Requests nicht schon genau diesen Inhalt getestet hat (Abschnitt „Gleiches nicht
doppelt prüfen“). Den Text-Export für Übersetzungen (kein Test) gibt es seit E30-33 (3) nur noch im TestFlight-Lauf
(Tagesbuild) und in CI von Hand (Abschnitt „Texte-Export“). Wo der Mac-Job nicht läuft (TestFlight, schneller Lauf, Nachtlauf), ist `contrast` eine
gewöhnliche Gruppe. Einige Stunden am 27.11. lief der Kontrast-Test als zweite Phase von
`accessibility` auf dem gelöschten Simulator; das kostete die Gruppe 5 Minuten Löschen und
Neustart und machte sie zur längsten (45 Min., Lauf 45973048317). Verteilung seit 27.11. abends:
AlbumistFlowUITests test5 und test7 in `flow-full`,
DeviceConditionUITests test08 in `flow-other` (vor dem Kauf-Test verbrauchten Flow-Test 5 und 7
die Vorschläge der Demo-Mediathek, er musste erst Pläne zurücknehmen: 345 statt 111 s).
**Seit A176 (22.12.2026, Fuchs: „Bau das aus was Linux machen kann“):** Die Leistungsmessungen (`PerformanceUITests`), „100 Prozent
nur einmal“ (Show test1) und das Halten der Versionszeile (Show test5) laufen jede Nacht statt in jedem vollen Lauf (Abschnitt
„Nachtlauf: Tempo und langsame Bedienungstests“) und als sechste Gruppe `slow-tests` vor jedem Build für Tester (nur das große Tor
prüft sie, denn den Nachtlauf liest kein Tor; ein Mac mehr, rund 34 Minuten, nur wenn sie für diese App noch nicht grün sind); die Karte (`WorldMapUITests`) kam von `flow-other` nach `flow-full`. Test-Minuten je
Gruppe, Median der vollen Läufe 19.–22.12. und danach erwartet: flow-other 45 → 27, device 35 → 26, flow-full 26 → 27, contrast 16; dazu
je Job 6–14 Minuten Bau übernehmen und Simulator starten. Ziel: kein Mac-Job eines vollen Laufs über 40 Minuten (vorher bis 54).
**Seit A184 (23.12.2026)** gibt es die Gruppe `undo` (aus `device` und `flow-other`: Flow test1c, Device test05, test07 und test08, Frame
test3), und die Karte ist wieder in `flow-other`. Solange der Schalter `merge_gate` auf `small` steht, hat ein Pull Request nur `flow-full`
und `undo`, alles andere läuft nachts (Abschnitt „Kleines Tor, solange nur Fuchs testet“); mit `full` gilt das Folgende.
Ein Pull Request läuft also mit vier Gruppen (seit A184 fünf, höchstens drei davon zugleich), und sein „UI verdict (full)“ prüft `large-library` und `slow-tests` nicht; das
große Tor jedes TestFlight-Laufs prüft beide (das kleine und das schnelle Tor prüfen wie bisher nur
ihre Gruppen). Ein Release (`ci_gate.py`) zählt Läufe von Pull Requests und den Nachtlauf
(„UI verdict (night)“) nicht mehr und braucht einen vollen Lauf von Hand auf dem Commit. Die Zählung großer Listen (0 bis 50.000 Fotos) prüfen die
Linux-Tests bei jeder Änderung (`ListBoundaryTests`). Seit 18.11. läuft
eine Gruppe nur noch, wenn es für sie kein grünes Ergebnis für genau diese App und genau ihren
Testcode gibt.

- **Fingerabdruck der App**: eine Prüfsumme über alle Dateien, aus denen die App gebaut wird.
  Gezählt wird alles außer UI-Tests (`App/AlbumistUITests`), Unit-Tests (`App/AlbumistTests`,
  `Tests`), `docs/`, Markdown-Dateien im obersten Ordner (`README.md` usw.; eine `.md` in
  `App/` zählt mit), `.github/` (außer `.github/toolchain.json` mit dem festgelegten Xcode und
  XcodeGen, das zählt mit), `scripts/`, `tools/` und `design/`. Also zählen unter anderem
  `App/Albumist/**`, `Sources/**`, `Package.swift`, `App/project.yml` mit den Build-Einstellungen,
  Ressourcen und die StoreKit-Datei. Eine neue, unbekannte Datei zählt zur App: im Zweifel
  läuft eine Gruppe einmal zu viel, nie einmal zu wenig. Gleicher Fingerabdruck heißt:
  Byte für Byte dieselben Dateien.
- **Fingerabdruck einer Gruppe**: ihre Testdateien, alle Hilfsdateien, die diese benutzen (zum
  Beispiel `UITestOnboarding.swift`), ihre Zeile in `.github/ui-groups.json` und alles, über
  das jede Gruppe läuft: die beiden UI-Workflows (`ui.yml`, `ui-stress.yml`) und jede Datei
  unter `.github/`, die sie nennen, und jedes Skript, das ein solches Skript nennt oder
  importiert (`ui_tests.py`, `pick_simulator.py`, `toolchain.py`, `ui_evidence.py`, ...; ohne
  die Unit-Tests in `tests/` und ohne `ui-groups.json`, dort zählt nur die Zeile der Gruppe).
  Eine Änderung daran lässt alle Gruppen laufen; eine Änderung an einem Workflow oder Skript,
  das kein UI-Job ausführt (`testflight.yml`, `ci.yml`, `ci_gate.py`, ...), lässt jedes grüne
  Ergebnis stehen (Prüfer 5, P5-08 c). Im Zweifel zählt jede Datei unter `.github/`: wenn ein
  UI-Workflow fehlt oder `ui_tests.py` nicht erreicht, ein Skript nicht lesbar ist oder ein
  Name sich nicht auflösen lässt (ein Skript- oder Pfadname aus einer Variablen, ein Pfad, den
  es nicht gibt), und wenn ein Skript Code startet, den der Leser nicht sieht: ein zur Laufzeit
  gebauter Shell-Befehl (`shell=True`, `os.system`, `bash -c`, `python -c`), `exec`, `eval`,
  `compile`, oder ein Ordner unter `.github/`, den es auflistet (`glob`, `listdir`, `walk`).
  Datendateien zählen mit jeder Endung.
  Swift-Dateien der UI-Tests zählen mit ihrem Code, nicht Byte für Byte: Kommentare,
  Einrückung und Leerzeilen zählen nicht, Zeichenketten und Regex-Literale schon (Zeichen für
  Zeichen). Ein geänderter Kommentar ist also keine Änderung des Tests: ein rotes Ergebnis
  bleibt rot (Prüfer B, G5-04). Kann das Skript eine Datei nicht sicher lesen (etwa `a/b` statt
  `a / b`, das könnte ein Regex-Literal sein), zählt sie Byte für Byte; ein Unit-Test verlangt,
  dass alle Swift-Dateien der UI-Tests sicher lesbar sind.
  Welche Datei welche benutzt, liest `.github/scripts/ui_groups.py` bei jedem Lauf aus den
  Swift-Dateien (auch Klassen, deren Kopf über mehrere Zeilen geht, und Code in `\(…)` von
  Zeichenketten); keine Liste von Testnamen ist fest eingetragen. Im Zweifel streng: eine
  Swift-Datei der UI-Tests, die keiner Gruppe zugeordnet werden kann, zählt für alle Gruppen;
  eine Gruppe, die keinen Test auswählt, ist ein Fehler (der Plan bricht ab), ebenso ein
  Gruppenname, der nicht in einen Job-Namen passt. Übersicht von Hand:
  `python3 .github/scripts/ui_groups.py map`.
- Daraus folgt: **nur Testcode geändert** → nur die Gruppen, deren Dateien sich geändert haben;
  **gemeinsame Hilfsdatei geändert** → jede Gruppe, die sie benutzt; **irgendetwas an der App
  geändert** → alle Gruppen. Welche Gruppen eine Änderung wieder laufen lässt:
  `python3 .github/scripts/ui_groups.py affected --base <alter Commit>`.
- Jeder Gruppen-Job trägt beide Fingerabdrücke im Namen, zum Beispiel
  „UI device conditions [device app 1a2b3c4d5e6f tests 9f8e7d6c5b4a]“. Daran finden spätere
  Läufe das Ergebnis wieder (`.github/scripts/ui_evidence.py`). Gezählt wird ein grünes
  Ergebnis nur, wenn Git für den getesteten Commit dieselben Fingerabdrücke ausrechnet, und
  nur aus diesem Repository (nie aus einem Fork). Ein Pull-Request-Lauf testet GitHubs
  Merge-Commit; er steht deshalb im Namen des Laufs („[merge <sha>] …“).
- **Lückenlos gelesen**: Plan und Gate lesen jeden Lauf von `ui.yml` und `testflight.yml` der
  letzten 90 Tage (so lange hält GitHub Läufe; keiner vor dem 18.11.2026, als die Job-Namen
  die Fingerabdrücke bekamen). Bewusst nicht ab einem Commit-Datum: ein Rot auf einem Commit,
  der später umgeschrieben (rebase, amend) oder dessen Zweig gelöscht wurde, bleibt so im
  Blick. Ein Zeitraum mit mehr als 1000 Läufen (so viele liefert die API je Abfrage) wird
  geteilt. Die Jobs eines Laufs werden gelesen, wenn sein Commit diese App haben kann: Git
  kennt den Commit und er hat diese App, oder Git kennt ihn nicht (dann zählt sein Rot, sein
  Grün nicht). Läufe dieser App, die für keine Gruppe den jetzigen Testcode haben, liest der
  Aufruf zuletzt und nur, solange Anfragen übrig sind (sie braucht nur die Liste „Rot mit
  älterem Testcode“). Jeder Aufruf darf höchstens 300 API-Anfragen machen (das Token eines
  Laufs hat 1000 je Stunde für das ganze Repository; jeder UI-Lauf ruft zweimal auf, die Zahl
  steht als `UI_API_CALLS` im Log). Reicht das nicht oder antwortet die API nicht, laufen im
  Plan alle Gruppen und das Gate ist rot. **Grenze:** das passiert erst bei mehr als rund 200
  Läufen in 90 Tagen, deren Commit diese App und den jetzigen Testcode einer Gruppe hat (oder
  die Git nicht kennt), zusätzlich zur Laufliste (100 Läufe je Anfrage). Dann sperrt das Gate
  jeden Upload dieses Stands, bis sich die App ändert oder `MAX_CALLS` in
  `ui_evidence.py` erhöht wird, und sagt das so (dass eine Wiederholung gleich endet), statt wie
  vorher „re-run this job when the API answers“. Ein Zwischenspeicher der ausgewerteten Läufe (als Artefakt)
  würde das aufheben; er ist noch nicht gebaut. Ein dauerhaftes Verzeichnis der roten Ergebnisse außerhalb
  von GitHubs Laufliste gibt es nicht (es bräuchte ein Schreib-Token in den Testläufen;
  Artefakte laufen ab wie die Läufe).
- **Beispiel** (die Nacht zum 18.11.): Commit 4bb7fdd änderte nur eine Wartezeit in
  `AlbumistFlowUITests.swift`. Bisher liefen danach alle fünf Gruppen (über 80 Minuten). Jetzt
  laufen „voller Ablauf“ und „übrige Abläufe“ (beide haben Tests in dieser Datei);
  Gerätezustände, Barrierefreiheit und Kontrast übernimmt der Lauf aus dem letzten grünen Lauf
  mit derselben App und demselben Testcode. Die Zusammenfassung des Jobs „UI plan“ zeigt für
  jede Gruppe, woher ihr Grün kommt oder warum sie läuft.
- **Rot bleibt rot** (wie bei „Re-run failed jobs“): Ist eine Gruppe für dieselbe App und
  denselben Testcode irgendwann rot gewesen, zählt kein späteres Grün dieser Kombination, egal
  aus welchem Lauf und in welchem Modus (schnell oder voll). Ein fehlgeschlagener Testschritt sperrt schon während des Hochladens.
  Erst wenn der Job beendet ist, lässt sich sein Log prüfen. Bei „UI Mac n“ ist der Schritt selbst auch bei einem Testfehler grün.
  Solange offen ist, ob der Mac die Fehlerdateien hochlädt, wartet die Freigabe auf die Klärung.
  Die fertigen Gruppen eines früheren Versuchs reichen dafür nicht. Rot heißt: „Run UI tests“ hatte
  begonnen, ist nicht grün geworden, und das Log zeigt ein Testergebnis, nämlich die Zeile
  `UI_RESULT <Gruppe> fail` von `ui_tests.py` (ältere Logs: ein gescheiterter Testfall) oder
  das Zeitlimit des Jobs. Damit ein Hänger nicht als „kein Ergebnis“ endet, stoppt
  `ui_tests.py` einen Durchgang, der 12 Minuten vor dem Zeitlimit des Jobs (150 Minuten) noch
  läuft. Läuft dabei gerade ein Test, ist das rot (`UI_HANG`, ein Befund, keine Wiederholung);
  läuft keiner (zwischen zwei Tests, vor dem ersten), war nur die Zeit um (`UI_DEADLINE`,
  kein Ergebnis). Eine Wiederholung nach einem Simulatorfehler beginnt nur, wenn noch
  mindestens 30 Minuten bis zu dieser Frist bleiben (und nach dem Zurücksetzen noch 10);
  sonst hat die Gruppe kein Ergebnis. Gescheiterte Testfälle und `: error: -[`-Zeilen
  erscheinen schon während des Durchgangs im Log (`UI_LIVE`), sodass auch ein Abbruch danach
  rot bleibt. Ein Job, der nach seinem vollen Zeitlimit nicht grün endete, ist ebenfalls rot. Ein Log, das GitHub nicht mehr hat
  (Antwort 404 oder 410; GitHub löscht Logs spätestens mit dem Lauf), zählt als Rot, und ein
  solches Rot bleibt bestehen, bis sich App oder Test ändern; Gate und Tabelle sagen dann „log
  gone“. Antwortet die API auf ein Log nur nicht (dreimal), gibt es kein Urteil wie bei einer
  nicht lesbaren Laufliste: der Plan lässt alle Gruppen laufen, das Gate ist rot und sagt „re-run
  this job“ (Prüfer 5, P5-08 d; vorher wurde daraus ein Rot ohne gescheiterten Test). Ein
  wackelnder Test wird so gezählt und behoben, nie durch Wiederholen versteckt. Die Gruppe darf
  zur Beobachtung noch einmal laufen; ihr Grün steht dann als „red before for this key“ in der
  Tabelle und zählt für TestFlight nicht. Ein Test, der einen Schritt in sich selbst noch
  einmal versucht und das mit `UI_FLAKY_RETRY <Test> <Grund>` meldet (Gerätetest test07), wird
  wie ein erst in der Wiederholung grüner Test als wackelnd gezählt und gezeigt
  (`flaky-*.json`, FLAKY-Zeile, Zusammenfassung, Warnung im Gate bei übernommenen Ergebnissen),
  blockiert aber nicht: gezählt und behoben, nicht gesperrt. Scheitert er trotz seines eigenen
  zweiten Versuchs, ist er ohnehin rot. Kein Ergebnis (weder Rot noch Grün): „Run UI tests“
  hat nie begonnen (Simulator nicht gestartet, Lauf vorher abgebrochen, gebaute Tests fehlen:
  Schritt „Built tests present“); ein Abbruch oder verlorener Runner mitten in den Tests, ohne
  dass im Log etwas gescheitert ist (**laufende Testläufe nie abbrechen**, Regel des
  Besitzers); oder jeder Durchgang scheiterte allein am Simulator oder an XCTest, auch die
  Wiederholung (`ui_tests.py` endet mit 75 und `UI_RESULT <Gruppe> infra`, der Job scheitert
  im eigenen Schritt „No test result (simulator or XCTest failed in every pass)“). Dazu zählt
  seit 18.11.2026 ein Absturz von XCTests Dienst `testmanagerd` („Critical process testmanagerd
  crashed“, „Lost connection to the application“; Lauf 44202318875, Versuch 2, Gruppe
  flow-other): die betroffenen Tests laufen einmal neu wie nach einem Simulatorfehler, gezählt
  und sichtbar als wackelnd (auch „app lost + daemon crash in <Test>“, wenn die App im selben
  Test ohne Absturzbericht verloren ging); rot wird es, wenn dabei ein Test aus Gründen der App
  scheitert oder `testmanagerd` im selben Test noch einmal abstürzt (dann wohl von der App
  ausgelöst, etwa durch einen riesigen Bedienungshilfen-Baum). **Meine Entscheidung vom 18.11.2026, vom
  Besitzer zu bestätigen:** einen Test, der schon begonnen hatte, nach dem Verlust von
  `testmanagerd` oder CoreSimulator noch einmal laufen zu lassen, geht über die Regel „Ausfall
  der Technik vor dem ersten Test = kein Ergebnis“ hinaus. Wurde ein Rot
  nur durch eine gemeinsame Datei (Hilfsdatei, Skript, Workflow) zu einem neuen Schlüssel,
  ohne dass sich eine eigene Testdatei der Gruppe änderte, warnen Plan und Gate („UI red
  cleared by a shared change“): prüfen, ob das wirklich die Korrektur war.
- **Bekanntes Rot sofort** (Tempo-Plan 20.11.): ist eine Gruppe schon rot für dieselbe App und
  ihren Testcode, scheitert der Linux-Job „UI known red (verdict will be red)“ in der ersten
  Minute und nennt die Läufe. Die Gruppen laufen trotzdem, das Urteil bleibt der Job „UI
  verdict“.
- **Längere Wartezeiten in Tests brauchen einen gemessenen Grund** (Regel 17.11.): wer ein
  `timeout` oder eine Wartezeit verlängert, nennt im Commit die Messung (Lauf und gemessene
  Sekunden), so wie 4bb7fdd („say how long it took“). Eine reine Verlängerung ohne Messung ist
  keine Korrektur.
- **Eine Zeitgrenze wird nur mit Eintrag gelockert** (Regel 19.11., Prüfer 5, P5-13: Build 36
  kam aus 4bb7fdd, das nur eine Wartezeit von 5 auf 20 s verlängerte; die langsame App war damit
  leiser): wer in einem Test (`App/AlbumistUITests`, `App/AlbumistTests`, `Tests`) ein `timeout:`,
  ein `limit:` von `timed(...)`, eine Obergrenze `< .seconds(…)` oder ein `.timeLimit` erhöht,
  oder in einem Workflow ein `timeout-minutes`, legt im selben Pull Request oder Push eine Zeile
  in `docs/IMPROVEMENTS.md` an, die „Zeitgrenze gelockert“ sagt und die Datei nennt: warum, die
  Messung (Lauf, Sekunden), der alte Wert und was die Grenze wieder enger macht. Sie steht als
  offener Punkt (🔜), bis die Ursache behoben ist. CI prüft das im Job „App rules and strings“
  (`.github/scripts/time_limit_rule.py`, Schritt „Time limits only loosened with an entry“) und
  zählt die Einträge (`TIME_LIMIT_ENTRIES`, davon offen). Auch mit einem neuen oder geänderten Kommentar
  hinter `timeout-minutes` braucht eine Erhöhung den Eintrag. Neue oder kürzere Grenzen brauchen keinen.
  Nicht gesehen werden eine ganz gelöschte Grenze und eine aus Variablen berechnete.
- **TestFlight**: der Lauf ruft die UI-Tests mit „auto“ auf (kleines Tor: nur `flow-full` und
  `contrast`, Abschnitt „Zwei Tore“). Vor dem Hochladen prüft der Job
  **UI gate** auf Linux, dass jede Gruppe des Tors für genau diese App und ihren Testcode grün
  ist (aus diesem Lauf oder einem früheren) und keine dafür rot war; ein Rot, das `.github/ui-report-only.json` ganz
  erklärt, zählt dort als „reported only“ (Abschnitt „Nur melden, gezählt“). Seine Zusammenfassung nennt jede
  übernommene Gruppe mit Lauf und Commit und listet deren wackelnde Tests (Test erst in der
  Wiederholung grün); das Tag `build-<Nummer>` nennt sie ebenfalls („UI groups: device reused
  from run …“). Antwortet die GitHub-API nicht, lädt der Lauf nicht hoch; dann nur diesen Job
  wiederholen, außer der Lauf hat ein nur gemeldetes Rot: dann einen neuen Lauf starten (Abschnitt „Nur melden,
  gezählt“).
- **Urteil jedes UI-Laufs**: der letzte Job **UI verdict (full)** bzw. **UI verdict (quick)**
  macht dieselbe Prüfung wie das Gate von TestFlight, auch wenn keine Gruppe laufen musste.
  Das Freigabe-Gate (`ci_gate.py`, Workflow „Release“) verlangt einen grünen Job
  „UI verdict (full)“.
- **Schnellmodus** (`quick`): Läufe von Hand mit `quick` und der Rauchtest eines Entwurfs (seit
  26.11.; ein PR auf „Ready“ läuft voll). Die Tests bekommen
  `ALBUMIST_UI_QUICK=1` (im Workflow als `TEST_RUNNER_ALBUMIST_UI_QUICK`), und
  `DeviceConditionUITests.test11_LargeLibrary` (große Mediathek, rund 25 Minuten) überspringt
  sich. Im Schnellmodus hat jede Gruppe einen anderen Test-Fingerabdruck (sicherheitshalber
  alle, nicht nur die, deren Dateien den Schalter sichtbar lesen), und ihr Job heißt
  „… (quick)“. Ein schnelles Grün zählt nie als volles: TestFlight und die Freigabe verlangen
  volle Ergebnisse. Ein schneller Lauf darf dagegen ein volles Grün übernehmen. Ein Rot sperrt
  in beiden Modi. Für die Freigabe eines Commits, der nur schnelle Läufe hat: „UI flow“ von
  Hand ohne `quick` starten; dann laufen alle Gruppen ohne volles Grün für diesen Stand.
- Von Hand: Actions > **UI flow** > Run workflow, Feld **groups**: `auto` (Vorgabe), `all`
  (alle Gruppen), Gruppennamen (`large-library contrast flow-other device flow-full`) oder
  `auto` mit Namen (von diesen nur die, die `auto` laufen ließe; so plant das kleine Tor, P1), und
  **quick** (aus = voller Lauf). In **TestFlight** gibt es dafür **ui_groups** (`auto` oder
  `all`); TestFlight läuft immer voll.

## Messung der Mac-Läufe (18.11.2026)

Gemessen aus den Job-Protokollen der Läufe zu Commit 4bb7fdd (Pull Request 1): UI-Lauf
44202318875, CI-Lauf 44202319006, CodeQL-Lauf 44202319351. Zeiten in Minuten.

| Job | Start bis Xcode bereit | Gebaute Tests laden und entpacken | Warten auf den Simulator | Tests (davon reine Testzeit) | Ganzer Job |
|---|---|---|---|---|---|
| UI-Bau (bauen und hochladen) | 0,1 | – | – | Bau 1,4 | 1,7 |
| Gerätezustände | 0,2 | 4,0 | 2,4 | 59,6 (58,2; test11 allein 25,9) | 66,7 |
| voller Ablauf mit Video | 0,2 | 0,1 | 5,1 | 12,2 (10,0) | 18,1 |
| übrige Abläufe (rot) | 0,3 | 0,7 | 4,3 | 55,8 (53,5) | 61,8 |
| Barrierefreiheit (rot) | 0,2 | 0,0 | 4,9 | 24,1 (22,1) | 30,2 |
| Kontrast | 0,2 | 1,7 | 2,3 | 13,1 (11,8) | 17,9 |
| CI: Kern-Tests Linux | 0,6 (Container) | – | – | 3,9 (Bau 2,2, Lasttest 1,7) | 4,7 |
| CI: iOS (macOS) | 0,3 | – | – | Kern 3,8, App bauen und testen 9,8, UI-Tests bauen 0,6, Texte 0,9 | 15,6 |
| CodeQL Swift (macOS, rot) | 1,1 | – | – | Bau 24,4, dann Abbruch | 26,2 |

- Der UI-Lauf dauerte 72,8 Minuten: Kern-Tests Linux 4,3, UI-Bau 1,7, dann die längste Gruppe
  (Gerätezustände) 66,7. Gebaut wird schon nur einmal (UI-Bau), die Gruppen laden das Ergebnis.
- Bauen ist billig (UI-Bau 1,4 Minuten). Ein Bau-Cache auf dem Mac lohnt sich darum nicht;
  es gibt weiter keinen (Regel: nur, wenn er nachweislich keinen alten Stand ausliefern kann).
- Jede Gruppe wartet 2,3–5,1 Minuten auf den Simulator, obwohl er schon ab der ersten
  Sekunde im Hintergrund startet; dazu 1,3–2,3 Minuten im Testschritt vor dem ersten Test (App
  und Test-Runner installieren). Wo die Simulator-Minuten bleiben (Start, Fotozugriff,
  Einstellungen), zeigen ab jetzt die Zeilen `UI_BOOT_TIMING` im Schritt „Wait for the
  simulator“. Ein vorgewärmter Simulator geht auf GitHubs Macs nicht: jeder Job bekommt eine
  frische Maschine.
- Laden und Entpacken der gebauten Tests dauerte bei zwei Gruppen 1,7 und 4,0 Minuten statt
  Sekunden, weil der Simulator gleichzeitig startet und die Platte belegt. Nicht geändert.
- Barrierefreiheit startete 14 Minuten später als die anderen Gruppen: alle fünf Macs waren
  belegt (CIs iOS-Job, drei Gruppen und 26 Minuten lang die CodeQL-Swift-Analyse, die am Ende
  scheiterte). Kontrast wartet ohnehin, bis eine Gruppe fertig ist (damals höchstens vier
  zugleich; seit 20.11. fünf, GitHub hält die sechste, solange CIs Mac-Job läuft).

Umgesetzt (18.11.):

| Änderung | Ersparnis |
|---|---|
| Nur betroffene UI-Gruppen (oben) | Teständerung nur in `AccessibilityUITests.swift`: rund 37 statt 73 Minuten; Änderung nur in `AlbumistFlowUITests.swift`: zwei statt fünf Gruppen, rund 115 Mac-Minuten weniger (die Dauer bestimmt dann „übrige Abläufe“, rund 62 Minuten) |
| TestFlight ohne Änderung an App und Tests seit dem letzten grünen UI-Lauf | UI-Tests rund 2 statt 75–100 Minuten; der Lauf dauert dann etwa CI 20 + Härtetest 45 + Hochladen 15 Minuten (seit A166, 22.12.2026, laufen CI und Härtetest nebeneinander) |
| TestFlight: die Kern-Tests unter Linux laufen nicht zweimal (CI hat sie für denselben Commit gerade bestanden) | rund 5 Minuten bis zum UI-Bau |
| CodeQL Swift nicht mehr bei jedem Pull Request, sondern nachts, und nur das Kernpaket | 26 Mac-Minuten je Push; im gemessenen Lauf hätte Barrierefreiheit 14 Minuten früher begonnen |

Vorschläge, noch nicht umgesetzt (Entscheidung nötig, nach dem Kürzen der UI-Tests neu messen):

1. ~~Gruppen neu verteilen~~ umgesetzt 20.11. (Tempo-Plan): Gerätezustände test05, test07,
   test08 und test11 bilden die Gruppe `device-flows`, bis zu fünf Gruppen zugleich. Gemessen
   vorher (Pull Requests seit 18.11., Schnellmodus, Job-Median): übrige Abläufe 55,8, Gerätezustände
   43,3 Minuten. Erwartet: längste Gruppe rund 43 statt 56 Minuten (schlechtester Fall rund 50
   statt 65). TestFlight (drei zugleich, voller Modus, Barrierefreiheit als vierte gestartet):
   rund 70–76 Minuten für die Gruppen, vorher rund 68–74 (sechs Jobs auf drei Macs gehen nicht
   unter etwa 70); mit dem vollen Lauf vor dem Merge laufen dort meist keine Gruppen mehr.
2. Im TestFlight-Lauf die UI-Tests schon nach den Linux-Teilen von CI starten statt nach dem
   iOS-Job (rund 16 Minuten früher). Kostet Mac-Minuten, wenn der iOS-Job dann rot wird, und
   weicht von „erst schnell, dann teuer“ ab.

## Tempo-Plan (Analyse 20.11.2026, Zweig `ci/tempo`)

Gemessen an den Pull-Request-Läufen seit 18.11. 17:00 UTC (die heutige Strecke): Push bis
UI-Urteil im Median 73, höchstens 131 Minuten; Push bis CI-Urteil 32 (höchstens 48). Davon
Mac-Warteschlange im Median 0,4, aber bis 63 Minuten; die längste UI-Gruppe (übrige Abläufe)
56 Minuten im Median, davon 2–4 Minuten „Wait for the simulator“ und 4–5 Minuten erstes
Onboarding. Rot seit 16.11.: 87 Läufe, davon 25 App-Fehler, 22 Testfehler, 24 Umgebung, 2
Bau-Strecke, 14 veraltet; seit der heutigen Strecke 25 (4 App, 6 Test, 14 Umgebung, 1 Strecke).

Auf dem Zweig umgesetzt (kein Schritt fällt weg, kein Tor wird weicher, kein Test wird
übersprungen oder wiederholt):

| Stufe | vorher (Median / schlechtester) | nachher (erwartet) |
|---|---|---|
| Übersetzungsfehler nur auf dem Mac bis rot | 27 Minuten (61e9b8c) | rund 12 Minuten |
| CI-Urteil je Push | 32 / 48 | gleich (rund 31) |
| UI-Gruppen, längste Gruppe | 56 / 65 | rund 43 / 50 |
| Push bis UI-Urteil | 73 / 131 | rund 60 / 105 |
| Rot, das für diese App und diesen Testcode schon feststand | 69 Minuten (8b71209) | rund 1 Minute (Job „UI known red“) |
| TestFlight, großes Tor, Gruppen laufen dort | 129 (ohne Konkurrenz) / 156 | etwa gleich (Gruppenphase rund 70–76 statt 68–74) |
| TestFlight, kleines Tor | 89 | gleich |

Geänderte Regeln: „höchstens fünf Macs je Push“ (16.11.) wird „fünf laufen, die sechste wartet
in GitHubs Schlange“ (UI-Gruppen außerhalb von TestFlight fünf zugleich). Alle anderen bleiben:
kein Cache, Rot bleibt rot, „Re-run failed jobs“ nur für die Technik, Merge nur grün ohne
Wiederholung, voller UI-Lauf und Härtetest vor jedem Upload, Freigabe vor dem Hochladen.

### Voller UI-Lauf einmal vor dem Merge (Entscheidung Fuchs 20.11. 17:12 Uhr)

Regeländerung: Der volle UI-Lauf läuft einmal vor dem Merge, nicht noch einmal im
TestFlight-Lauf. Der volle Lauf vor jedem Upload bleibt Pflicht; das UI-Tor von TestFlight
weist ihn über die Fingerabdrücke nach, statt ihn zu wiederholen.

- **Vor dem Merge, seit 26.11. (Umbau Stufe 1, Entscheidung Fuchs „alles wie empfohlen“)**:
  Ein Pull Request wird als **Entwurf** geöffnet. Solange er Entwurf ist, läuft bei jedem Push
  nur der **Rauchtest** (`ui_groups.SMOKE_TESTS`: kompletter Ablauf `test1` und Rückgängig aus
  dem Verlauf `test1c`, schnell, ein Mac, rund 25 Minuten mit Bau; Urteil „UI verdict
  (smoke)“; zählt für keine Gruppe). Ist der letzte Commit drin, stellt der Strang den PR auf
  **„Ready for review“**: dann startet von selbst der volle UI-Lauf (alle Gruppen ohne volles
  Grün für diesen Inhalt, voll, mit „Core and app tests hard (macOS)“), und sein „UI verdict (full)“ ist
  das Merge-Tor. Nichts mehr von Hand starten. Danach läuft bei einem Fix-Push wieder der volle
  Lauf, übernimmt aber jede Gruppe, deren App- und Testschlüssel gleich blieb (nur ein reiner
  Testfix lässt also nur die betroffene Gruppe laufen). „UI supersede“ bricht beim Wechsel auf
  „Ready“ den noch laufenden Rauchtest desselben Commits ab. Bei „Ready“ und nach einem Push
  bricht es nur Läufe ab, die GitHub eindeutig diesem Pull Request zuordnet. Ein Lauf von Hand (`gh workflow run
  ui.yml --ref <zweig> -f quick=false`) geht weiter, ist aber nicht mehr nötig.
- **Merge-Tor**: „UI verdict (full)“ dieses Laufs grün auf dem letzten Commit des Zweigs. Es
  verlangt für jede Gruppe ein volles Grün (nie ein schnelles) für genau den App- und
  Test-Fingerabdruck, kein Rot für diesen Schlüssel (auch kein rotes Rauchtest-Ergebnis für
  diesen App- und Rauchtest-Schlüssel: ein Rot wird nie durch „Ready“ grün gelaufen), und bei
  einem Lauf von Hand im Schritt „Merge content same as this commit“ (der PR-Lauf testet ohnehin
  den Merge-Commit), dass der Merge in `main` dieselben Fingerabdrücke hat (`ui_evidence.py
  merge-content`, `git merge-tree`). Hat `main` seitdem App oder Testcode geändert oder gibt es
  Konflikte, ist er rot: `main` in den Zweig holen und den vollen Lauf neu starten (Gruppen mit
  gleichem Schlüssel werden übernommen, kosten also keinen Mac).
- **Sicherungs-Pushes ohne Lauf (E30-26, Punkt 6, Fuchs 2.12.2026)**: Jeder Push auf einen Entwurf kostete rund
  45 Mac-Minuten (CI-Mac-Job und Rauchtest, Messung A100), auch eine reine Sicherung. Ein Push, der nur sichert, trägt
  darum `[skip ci]` in der Nachricht seines letzten Commits: GitHub startet für diesen Commit keinen Ablauf, weder für
  `push` noch für den Pull Request (am 30.11. an #55 geprüft: kein Lauf). Den Rauchtest nur, wenn der Strang ihn
  braucht. Solange der letzte Commit `[skip ci]` trägt, hat der PR keine Prüfungen, und GitHub startet auch bei
  „Ready for review“ nichts: „Ready“ also erst auf einem Commit ohne `[skip ci]`. Das Merge-Tor bleibt der volle Lauf,
  und vor „Ready“ ist alles Prüfbare auf Linux oder im Mac-Kurzbeweis grün (`CLAUDE.md`, Punkt 9).
- **Linux-Prüfungen ohne Mac: `[linux]`** (Bau-Strang nach E30-63, 22.12.2026, Befund Z364): Trägt die Nachricht des
  letzten Commits eines Entwurfs `[linux]`, laufen Regeln, SwiftLint und Kerntests, aber weder der Mac-Job von CI noch
  der Rauchtest. Danach „Ready“: Der volle Lauf prüft alles, was die beiden prüfen. Dasselbe gilt ohne die Marke, wenn der
  PR „Ready“ ist, bevor der Entwurf seinen Mac bestellt: `mac_needed.py` fragt GitHub direkt davor (CI: Job „Mac still
  needed for this draft“ nach den Linux-Prüfungen; `ui.yml`: Schritt „Smoke test still needed?“). Ist etwas unklar oder
  nicht lesbar, läuft der Mac wie bisher. Kein Tor zählt das Übersprungene als getestet: Das Merge-Tor bleibt „UI verdict
  (full)“, `main` und TestFlight fragen nie. Anlass: In den Läufen seit 15.12. waren 14 von 20 fertigen Mac-Jobs von CI auf
  PRs doppelt (619 von 960 Mac-Minuten), in 6 davon war der PR schon „Ready“, bevor der Job seinen Mac bestellte.
- **Auschecken ohne die alten Bilder** (Bau-Strang, 22.12.2026): Die Geschichte des Repositorys ist 6,7 GB groß, fast alles
  alte Testfotos und Bilder. Jobs, die jeden Commit brauchen (Plan und Urteil von `ui.yml` und `ui-stress.yml`, das
  UI-Tor von TestFlight, der Tagesbuild), holen sie mit `filter: blob:limit=1m`: alle Commits, von den Dateien über 1 MB
  nur die des eigenen Stands. Gemessen: 7 statt 78 Sekunden (Lauf 50981675416), 104 MB statt 6,7 GB, Plan und Tor Zeichen
  für Zeichen gleich (Lauf 50982299263). Die größte Datei, die ein Fingerabdruck liest, hat 188 KB; ab 500 KB wird
  `test_ui_groups.py` rot. Braucht ein Schritt doch eine alte große Datei, holt git sie nach; bekommt er sie nicht, gilt
  der Commit als nicht lesbar (nichts wird übernommen), nie als „Datei gibt es nicht“ (`ui_groups.GitTree.read`).
- **Zeitgrenzen hart vor dem Merge** (Regel 26.11., Koordinator für Fuchs): Auf einem Pull
  Request melden Zeitgrenzen auf der Wanduhr nur (`TimingLimit`, `TIMING_OVER`, gezählt). Der
  volle Lauf prüft sie hart: seit A176 (22.12.2026) im Job „Core tests (Linux)“ von `ui.yml` (vorher
  dieselben Kerntests auf dem Mac), dazu App-Bau und App-Unit-Tests im Job „Core and app tests hard (macOS)“.
  „UI verdict (full)“ ist nur grün, wenn beide Jobs grün sind. Nur ein reiner Doku-Pull-Request meldet weiter nur;
  die Kerntests eines Entwurfs laufen in CI, dort nur gemeldet (Z719).
- **Kerntests nur noch auf Linux** (A176, Fuchs 22.12.2026: „Bau das aus was Linux machen kann“): Der volle Lauf eines
  Pull Requests baut und testet das Paket nicht mehr auf dem Mac. Dieselben Tests laufen im selben Lauf auf Linux, das
  Urteil verlangt sie dort grün, und zwar über alle Versuche des Laufs: Ein roter Linux-Kerntest eines früheren Versuchs
  bleibt rot, auch nach „Re-run failed jobs“ (`earlier_attempts.py --job "Core tests (Linux)"`). Auch ein neuer Lauf auf
  demselben Commit hilft nicht: Das Urteil eines vollen Laufs liest den Job in jedem anderen Lauf und Versuch desselben
  Commits, seit Z719 auch in denen von CI (`linux_gate.py --other-runs`, ohne Antwort von GitHub rot), und meist endet der Lauf schon beim Planen
  (`linux_gate.py`, seit A176 auch für einen vollen Lauf von Hand und je Lauf gezählt, weil CI auf Pull Requests die
  Zeitgrenzen nur meldet). Hat ihn nur ein neuer Push abgebrochen, zählt er nicht. Fehlte nur ein Download (Container, apt), darf der Job neu laufen. Gemessen: Im Lauf
  51058112858 kosteten Bau und Kerntests 14,6 der 49,9 Mac-Minuten dieses Jobs. Die Grenzen tragen auf Linux: In den 155
  Linux-Jobs von `ui.yml` seit dem 14.12. (12 davon schon hart) gab es keine einzige überschrittene Zeitgrenze.
  Auf dem Mac laufen die Kerntests weiter jede Nacht (`nightly.yml`), in jedem TestFlight-Lauf, in CI auf Entwürfen und
  von Hand; auf `main` nur, wenn der volle Lauf nicht schon genau diesen Inhalt geprüft hat (`changes.py`). **Was so vor dem Merge nur noch die App-Tests sehen**: Stellen des Pakets, die nur Apples
  Systeme übersetzen (`#if canImport(Darwin)`): `AppleOnlyCoreTests` (App-Tests) prüft sie, und `PlatformBranchTests`
  (Linux) wird rot, sobald eine neue dazukommt. Ein Kerntest, der nur auf dem Mac nicht baut oder nur dort rot ist,
  zeigt sich in der Nacht oder im TestFlight-Lauf, nicht mehr vor dem Merge. Ein Owner-Build, bei dem Fuchs `ci`
  annimmt, hat für seine App keine Kerntests auf dem Mac mehr, nur die auf Linux; ein Rot dort nennt das Tor seit A176
  und hält an (Wort `core-linux`, „Viertes Tor“).
- **Bei einem Entwurf laufen die Kerntests nur in CI** (Z719, seit 28.12.2026): Bis dahin liefen sie für jeden Commit eines Pull Requests zweimal
  zugleich, in `ci.yml` und in `ui.yml`, seit dem 26.12. in 261 von 261 Teilen, und die 20 Linux-Plätze des Kontos waren die Warteschlange. Der
  UI-Lauf eines Entwurfs ist kein Tor, und CI prüft jeden seiner Commits mit denselben Tests und denselben nur gemeldeten Zeitgrenzen. Der volle
  Lauf nach „Ready“, jeder Lauf von Hand und jeder Push auf einen bereiten Pull Request rechnen sie weiter selbst, mit harten Grenzen. Ein Rot des
  Entwurfs bleibt eines. Das Urteil liest jeden Versuch der UI- und CI-Läufe an diesem Commit. Ein fehlgeschlagener Kerntest zählt ab dem
  roten Schritt, auch während der Job noch das Log hochlädt oder danach abgebrochen wird. Ein laufender Test allein ist kein Rot.
  Im UI-Lauf eines Entwurfs heißt kein Job mehr „Core tests (Linux)“, denn einen ausgelassenen Job dieses Namens zählte GitHub als bestanden.
- **Die Kerntests laufen in Teilen nebeneinander** (Z413, Z509, 23.12.2026): Bis dahin baute und prüfte ein einziger Rechner alles; das
  dauerte 17 bis 30 Minuten, und auf einem langsamen Rechner stoppte die Wache Tests, die alle noch liefen (Lauf 51433037777). Jetzt sind
  es vier Jobs „Core tests, <Teil> (Linux)“ und in CI ein fünfter für den Lasttest (`core_parts.py`, Tabelle `PARTS`), je mit 20 Minuten
  Wache (bis 28.12.2026: 10; auf einem langsamen Rechner reichten sie der Analyse nicht mehr, der längste grüne Lauf brauchte 12,9). „Core tests (Linux)“ ist die Summe: grün nur, wenn jeder Teil grün ist; der Name bleibt für den Schutz von `main` und
  das Urteil. **Rot kommt aus den Teilen, grün nur aus der Summe**: `linux_gate.py`, `owner_gate.py` und `earlier_attempts.py` lesen beides,
  auch über frühere Versuche und Läufe. Jeder Test läuft in genau einem Teil, und ein Teil, in dem kein Test lief, ist rot
  (`test_core_parts.py`). Eine neue Testreihe der Analyse läuft von selbst im Teil „engine“, ein neues Testprogramm braucht einen Eintrag in
  der Tabelle. „Re-run failed jobs“ wiederholt nur den Teil, dem ein Download fehlte, und die Summe.
  Bekommt ein Teil keinen Rechner, startet der Wächter den Lauf wie bisher neu (`requeue_no_runner.py only_judges`): Die Summe ist dann
  auch rot, urteilt aber nur.
- **Die Tests der Bau-Skripte laufen auf allen Kernen** (Z805, 31.12.2026; `script_tests.py`, Job „App rules and strings“ in `ci.yml`): jede
  Testdatei in einem eigenen Prozess, vier zugleich. Nacheinander brauchten sie auf GitHub 151 bis 278 Sekunden (29 Läufe vom 29. und
  30.12.2026), der ganze Job bis an seine Grenze von 300. Am 30.12. brach GitHub ihn 2 Sekunden nach dem letzten grünen Schritt ab, und ein Build stand
  (Lauf 52737765322). Jetzt sind es 86 Sekunden (erster grüner Lauf), die Grenze des Jobs bleibt; eine
  Datei, die hängt, wird nach 180 Sekunden beendet und ist mit ihrem Namen rot. Auch jeder volle UI-Lauf wartet auf diesen Job, bevor er einen Mac
  holt. Grün nur, wenn jede Datei sagt, dass sie mindestens einen Test ausgeführt hat und alle bestanden sind; eine Datei, die vorher endet, nichts
  ausführt oder nicht lesbar ist, ist rot. Im Log steht am Ende `SCRIPT_TESTS: … red: none`, davor jede rote Datei mit ihrem Fehler.
- **Der Teil „engine“ läuft auf GitHubs Arm-Rechnern** (T29, A188, 30.12.2026; `runs-on` von `core-linux-part` in `ci.yml` und `ui.yml`),
  kostenlos für öffentliche Repos, dieselbe Prozessor-Familie wie im iPhone. Schneller ist er dort in der Mitte nicht, aber gleichmäßiger:
  in vollen Läufen 770 statt 768 Sekunden, der langsamste von zehn 819 statt 1.030 (22 grüne Jobs auf Arm, 49 auf x86, 28. bis 30.12.2026).
  Die ersten vier Jobs hatten noch nach einer Minute Gewinn ausgesehen (705 statt 759). „load“ (611, 619, 804 und 833, in
  der Mitte 712 statt 704) und „map“ gewinnen nichts, was sich belegen lässt, und bleiben auf x86. Der Lasttest käme auf Arm seinen Zeitgrenzen
  auch näher: „early suggestions“ braucht dort bis 79 % seiner Grenze, auf x86 bis 70 %. Keine Grenze wurde geändert.
- **Was der Compiler schon übersetzt hat, übersetzt CI für die Kerntests auf Linux nicht noch einmal** (T39, E30-224, 30.12.2026;
  `core_cache.py`, Job `core-linux-part` in `ci.yml`): Swift legt jedes Ergebnis unter dem Inhalt von allem ab, was es dafür gelesen hat
  (Dateien, Module, C-Köpfe, Schalter, eigene Fassung), nie unter einer Uhrzeit. Eine geänderte Datei wird darum immer neu übersetzt.
  Zwischen den Läufen reist nur dieser Speicher, nie ein Bau-Ordner; einen solchen hatte die Bau-Strecke bis 16.11.2026, und er versteckte
  eine Änderung im Kern.
  - **Wer ihn hat**: In CI liest ein Pull Request den Speicher seines letzten Pushs oder den von `main` und sichert, was dazukam. Ein Push auf
    `main` liest nie: Er übersetzt alles neu und sichert das, ein Schaden kann sich also nicht vererben. **Der volle Lauf vor dem
    Zusammenführen (`ui.yml`), TestFlight-Läufe, der Nachtlauf, Läufe von Hand, die App und jeder Mac haben keinen.** So ist jeder Stand vor
    und nach dem Merge auch ohne Speicher geprüft. `CacheTests` (`test_workflows.py`) wird rot, sobald ein anderer Job einen bekommt.
    Übernimmt Fuchs' eigener Build die Kerntests aus CI (A189, A190), können die mit Speicher gelaufen sein.
  - **Er kann Zeit kosten, nie ein Ergebnis**: Kam er nicht ganz an, wird er vor dem Bau gelöscht; musste das Laden abgebrochen werden, baut
    der Teil ganz ohne. Scheitert ein Bau mit ihm oder dauert er länger als 10 Minuten, zählt dieser Bau nicht: Alle seine Prozesse beendet,
    Speicher und Bau-Ordner weg, einmal neu ohne ihn, und nur dieser Bau entscheidet (`CORE_CACHE_DROPPED`, „Erlaubte Wiederholungen“). Ein
    echter Fehler im Code wird so erst nach dem zweiten Bau rot. Nachgestellt mit dem echten Teil „map“: zufällige Bytes im Speicher, ein
    Fehler im Code, ein Stopp mitten im Bau.
  - **Im Log** steht je Teil `CORE_CACHE <Teil>: 52 of 60 compile jobs from the cache, …`. Zum Gegenprüfen eines Verdachts: `ci.yml` von Hand
    auf dem Zweig starten, das übersetzt alles neu. `VERSION` in `core_cache.py` um eins erhöhen verwirft alle Speicher, auch einen
    beschädigten, der sonst bei jedem Push wieder geladen und verworfen würde.
  - **Gemessen** am 30.12.2026 in CI, derselbe Code noch einmal (Läufe 52661828286 und 52663235165), Laden und Übersetzen zusammen, in
    Klammern bisher in der Mitte: „core“ 30 Sekunden (348), „load“ 32 (285), „libraries“ 13 (202), „engine“ 18 (168), „map“ 13 (135). Mit
    leerem Speicher, wie bei jedem Push auf `main`, dauert es eher länger als ohne; je eine Messung: „core“ 354, „load“ 441, „libraries“ 282,
    „engine“ 173, „map“ 145. Seit dem 29.12. bauten 17 von 30 CI-Läufen der Pull Requests Code, den ein früherer Lauf schon übersetzt hatte.
    Nach einer Änderung im Kern (`AlbumistCore`) hilft er kaum: Alles hängt an ihm.
  - **Im Alltag** (40 CI-Läufe von Pull Requests am 30.12.2026): Kamen „core“ und „load“ aus dem Speicher, dauerte der längste Teil in der
    Mitte 655 statt 830 Sekunden. Das gelang nur in 7 Läufen. In rund 8 weiteren war der Speicher da und wurde weggeworfen, weil er größer
    war als die Grenze von damals (900 MB; Z799); in den übrigen war der Kern geändert.
  - **Platz**: GitHub hält je Repo 10 GB kostenlos vor und löscht das am längsten Ungelesene; die Grenze wird nie erhöht (das kostet Geld).
    Ein Speicher fasst entpackt bis 688 MB für einen Stand und bis 1.259 MB mit einer Änderung im Kern darauf, gepackt bis 263 MB. Über
    1.500 MB (`LIMIT_MB`) wird er nicht mehr gelesen: Der Bau beginnt leer und sichert einen frischen. Den Speicher für genau diesen Code
    liest ein Lauf in jeder Größe, denn unter seinem Namen ließe sich kein kleinerer sichern.
- **Höchstens acht Kerntests zugleich, auch auf Linux** (Z700, 28.12.2026; `core_parts.py`, `AT_ONCE`, und `nightly.yml`): Bis dahin
  begannen alle 1.309 Tests der Analyse auf einmal. Jeder wartete minutenlang auf einen Thread, während seine Zeitgrenze schon lief; auf
  einem langsamen Rechner wurde so jedes Mal ein anderer rot, ohne Fehler der App (fünf Jobs am 28.12.: Läufe 52203680179, 52207857782,
  52207857810, 52217306355, 52230748720). Mit acht beginnt die Grenze eines Tests erst, wenn er an der Reihe ist; die gemeldete Dauer
  zählt das Warten weiter mit. CI und Nachtlauf setzen bei den Lasttests ausdrücklich `--no-parallel`. So laufen auch
  „Journal load“ und „Load test“ im selben Testprogramm nacheinander.
  **Der Thread Sanitizer bleibt ohne Grenze**: Er sucht Zugriffe zur selben Zeit, dort ist das Gedränge gewollt.
- **Rote Kerntests auf dem Mac halten die App-Tests nicht auf** (Z505): In CI und TestFlight liefen sie nach einem Rot oder einem Stopp der
  Kerntests bisher gar nicht (Lauf 51405948142). Der Job bleibt rot, sagt aber jetzt beides.
- **Zweiter App-Bau und Lasttest**: Der zweite App-Bau des Mac-Jobs ist nur der Release-Bau (unten, Z185).
  Den Lasttest (20.000 und 100.000 Fotos) hat der volle Lauf seit 2.12.2026 nicht mehr (A100 1e, Entscheidung Fuchs
  „Nur den Lasttest weglassen“, E30-27): Er kostete 5,7 der 41,5 Minuten dieses Jobs (Median aus 8 Läufen, 1.–2.12.;
  wie lang der Job ohne ihn ist, zeigen die ersten Läufe mit 1e), und seine 3 Rots nur auf dem Mac seit 20.11. waren
  alle Messungen der Wanduhr unter Last (2 Zeitgrenzen, 1 Mess-Test). Er läuft in jedem CI-Lauf auf Linux (auf einem
  Pull Request melden seine Zeitgrenzen nur; auf `main` nach dem Merge und im TestFlight-Lauf sind sie hart, seine
  Speichergrenzen immer) und jede Nacht auf Linux und dem Mac (`nightly.yml`; kein Tor fragt den Nachtlauf ab). Nachts
  laufen seine Tests einzeln nacheinander, und auf dem Mac haben die fünf Wanduhr-Grenzen, die auf Linux-Tempo eingestellt
  sind (längster Stillstand beim Aufholen, frühe Vorschläge, `FactsByID` und zwei der Zählung), denselben Spielraum wie dort (`LoadTests.machinePace` 1,5:
  GitHubs Macs brauchen rund 1,5-mal so lange; BEFUNDE Z287). Auf Linux misst der Test seit 28.12.2026 einmal das Tempo des Rechners
  an einer festen Rechenaufgabe ohne App-Code (`MachineSpeed`, Zeile `LOAD_MACHINE` im Log): Auch dort ist etwa jeder zweite anderthalbmal
  so langsam (dort gemessen: 51 ms gegen 34), und am 28.12. stoppte das einen Build (Z739). Die 34 ms gelten für dieses Swift im Debug-Bau
  und werden mit einer neuen Swift-Version neu gemessen. Vor TestFlight prüft ihn also nur Linux. Seine Zeitgrenzen sind vor dem Merge nirgends mehr hart (Ausnahme von der Regel
  26.11., E30-27): Eine Überschreitung zeigt sich erst als Rot auf `main`.
- **Release-Bau vor dem Merge** (Z185, 13.12.2026): Derselbe Job baut die App und ihre UI-Tests zuletzt noch einmal so,
  wie der Release-Kurztest des TestFlight-Laufs sie baut (Schritt „Build for testing (Release, as in TestFlight)“:
  `build-for-testing`, Schema `AlbumistUI`, Release, `generic/platform=iOS Simulator`; `ReleaseBuildBeforeTheMergeTests`
  vergleicht jedes Wort mit dem Schritt „Build for testing (Release)“ von `testflight.yml`, erlaubt sind nur der eigene
  Ordner und `COMPILER_INDEX_STORE_ENABLE=NO`). Sein Grün zählt nur mit diesem Schritt (`ui_evidence.CORE_TEST_STEPS`),
  ein Rot dort ist keine Technik. Anlass: main ebec0db baute nicht in Release (ein Name, den nur der Debug-Bau hat), und
  der Tagesbuild vom 13.12. lud nichts hoch; vorher baute kein Lauf vor dem Merge Release. Der Bau für den Simulator,
  nicht der fürs Gerät (Zweitprüfung Z185, M1): Er scheiterte an jenem Tag, und er übersetzt auch den Code, den nur der
  Simulator hat (die Demo-Mediathek der UI-Tests, rund 570 Zeilen); fürs Gerät allein gibt es eine Zeile. Den Gerätebau
  (Archiv) macht weiter nur der TestFlight-Lauf; auf Linux prüft `ReleaseBuildSourceTests` (PR #122) beide Fassungen
  im Quelltext. Er läuft allein und zuletzt, der Simulator wird vorher beendet (neben einem startenden Simulator
  brauchte derselbe Bau 27 statt 7,5 Minuten), auch nach roten Tests (dann zeigt ein Lauf auch einen Release-Fehler).
  Kosten: allein 7,5–9 Minuten (Mac-Beweise 47430968826, 47431488657); seine Dauer steht im Log (`RELEASE_BUILD … s`).
  Der Job darf darum 65 statt 50 Minuten laufen (grüne Jobs vom 10.–12.12.: 33,6–44,5 Minuten ohne ihn); Jobs der
  älteren `ui.yml` ohne den Schritt behalten ihre 50 (`ui_evidence.core_time_limit`, auch für `flaky_history.py`).
  Seit Z590 (28.12.2026) sind es 115: In der Nacht auf den 27.12. brauchte der Job grün 60 Minuten (Lauf 52043578495, neue Bilder für
  Zeitreise, Weltkugel und Selbsttest), dazu kommen rund 4 für die dunklen Bilder in normaler Schrift (Z588, nur im
  englischen Durchgang) und rund 10 für die Tests des großen Selbsttests (#279). Seit E30-215 (29.12.2026) 120: Der Mac lädt
  eine Simulator-Laufzeit, die im Abbild fehlt, selbst.
  Grenze: Die UI-Tests gehören nicht zum Schlüssel des Jobs; ändert ein PR nur sie, übernimmt der Lauf ein früheres
  Grün, und ihr Release-Bau kommt erst im TestFlight-Lauf (sie haben keinen Code nur für Debug, Stand 13.12.).
- **GitHub erzwingt es** (seit 30.11.2026, 23:45 Uhr deutscher Zeit; Regelsatz „main schützen“, von Fuchs
  eingerichtet, P5-09): `main` lässt sich nicht löschen und nicht per Force-Push ändern, Änderungen kommen nur über
  einen Pull Request (ohne Pflicht-Freigabe), und dessen letzter Commit braucht diese Pflicht-Prüfungen: „UI verdict
  (full)“ (seit 26.11. ohne „UI stress verdict“, unten), „iOS build and tests (macOS)“, „Core tests (Linux)“, „App
  rules and strings“ und „SwiftLint“. Ein Doku-PR bekommt sie ohne Mac (Abschnitt „Umbau-Stufe S7“). „Require
  branches to be up to date before merging“ bleibt aus (Koordinator 1.12.2026, A85): Ändert `main` nach dem grünen
  Urteil App- oder Testcode, prüfen CI beim Push auf `main` und der nächste UI-Lauf dort (nachts, Tagesbuild,
  TestFlight: nur Gruppen ohne Grün für genau diesen Stand) das Zusammenspiel.
- **TestFlight (großes Tor)**: unverändert `ui_groups: auto`; es laufen nur Gruppen ohne volles
  Grün für genau diesen Inhalt (nach Stufe 1 meist keine), das UI-Tor prüft alle Gruppen wie
  bisher. Härtetest, Release-Kurztest, frühere Versuche, Upload-Bedingungen und Freigabe bleiben
  unverändert. Großes Tor dann rund 85–90 statt 129–156 Minuten (CI rund 30, Härtetest rund 45
  neben dem Release-Kurztest, Hochladen rund 10; seit A166, 22.12.2026, läuft der Härtetest neben CI);
  letzter Push bis Upload rund 2,5 statt 3,5–4 Stunden. Unterscheidet sich der Inhalt doch (etwas kam nach dem vollen Lauf auf `main`),
  laufen die betroffenen Gruppen im TestFlight-Lauf wie bisher: langsamer, nie ungeprüft.
- (Stand vor dem 26.11.2026; seitdem hat jeder PR eine eigene Gruppe, siehe oben, und ein anderer
  PR verdrängt keinen wartenden vollen Lauf mehr.) Achtung Mac-Warteschlange: der volle Lauf wartet in `mac-queue`; ein neuer Push auf
  einen anderen Pull Request auf „Ready“ kann ihn dort ersetzen (GitHub hält je Gruppe einen
  wartenden Lauf; Rauchtests von Entwürfen haben je PR eine eigene Gruppe und ersetzen ihn nie).
  Neu starten durch „Convert to draft“ und wieder „Ready for review“, nicht mit „Re-run all
  jobs“ (ein zweiter Versuch zählt für die Freigabe nie). Darum einen PR erst auf „Ready“
  stellen, wenn kein anderer voller Lauf wartet.

### Härtetest einmal vor dem Merge (Entscheidung Fuchs 20.11. 17:20 Uhr)

**Ersetzt am 26.11.2026 (Umbau Stufe 1, Entscheidung Fuchs „alles wie empfohlen“):** Der kleine
Härtetest ist **kein Merge-Tor mehr**. Er läuft vor jedem TestFlight-Upload (beide Tore,
unverändert) und jede Nacht auf `main` (`ui-stress.yml`, Montag bis Samstag 00:40 UTC der kleine
Durchgang, übernommen, wenn `main` für diesen Inhalt schon ein Grün hat; Sonntag der volle mit
50.000 Fotos). Ein roter nächtlicher Durchgang ist ein Befund wie jeder rote Lauf: sofort beheben.
Von Hand auf einem Zweig geht er weiter (z. B. bei Änderungen an Analyse oder Speicher). Der Rest
dieses Abschnitts beschreibt den Stand vom 20.11.

Regeländerung: Der kleine Härtetest (10.000 Fotos, 15 Minuten) läuft einmal vor dem Merge,
neben dem vollen UI-Lauf, und TestFlight übernimmt sein Grün, wenn der Inhalt nachweislich gleich
ist. Ohne passendes Grün läuft er im TestFlight-Lauf wie bisher, nie ungeprüft.

- **Starten**: auf dem Zweig zuerst Actions > UI stress > Run workflow (Vorgaben 10000/15;
  `gh workflow run ui-stress.yml --ref <zweig>`), dann den vollen UI-Lauf. Der Härtetest hat
  eine eigene Gruppe `stress-branch` (eine für alle Zweige), wartet also nicht hinter dem
  UI-Lauf in `mac-queue`; höchstens ein Zweig-Härtetest belegt einen Mac zugleich.
- **Schlüssel**: wie bei den UI-Gruppen. Der Job heißt `UI stress 10000 photos [stress-10000-15
  app … tests …]`: App-Fingerabdruck und Test-Fingerabdruck des Härtetests (der volle
  Fingerabdruck der Gruppe, die `test12` nennt, also Testdatei, Hilfsdateien und Harness samt
  `ui-stress.yml`, dazu Fotos und Minuten; `ui_evidence.py stress_fingerprint`). Rot bleibt rot
  für diesen Schlüssel wie bei den Gruppen.
- **Wiederverwenden**: der erste Job „Stress plan (key, reuse)“ lässt den Lauf aus, wenn es für
  genau diesen Inhalt ein grünes Ergebnis dieser Größe und kein rotes gibt (Lauf von Hand und
  TestFlight; der wöchentliche Lauf läuft immer).
- **Merge-Tor**: zusätzlich „UI stress verdict“ grün auf dem letzten Commit des Zweigs. Der
  Merge-Inhalt-Schritt des vollen UI-Laufs deckt den Härtetest mit ab (sein Schlüssel folgt aus
  dem der Gruppe).
- **TestFlight**: ruft den Härtetest in jedem Lauf auf (beide Tore); er läuft nur ohne passendes
  Grün. Das UI-Tor prüft ihn immer (`ui_evidence.py gate --stress 10000-15`), der Upload braucht
  ihn grün wie bisher. Release-Kurztest, Archiv-Prüfung, frühere Versuche, Upload-Bedingungen
  und alle Tore laufen in jedem TestFlight-Lauf.
- **Macs und Dauer vor dem Merge**: voller UI-Lauf (fünf Gruppen zugleich) und Härtetest wollen
  sechs Macs, das Konto hat fünf. Der Härtetest startet zuerst (sein Plan braucht eine halbe
  Minute, die UI-Gruppen kommen erst nach Plan, Linux-Kern und Bau, rund 8 Minuten). Er belegt
  einen Mac rund 40–50 Minuten; die Gruppen laufen so lange auf vier. Erwartet: Härtetest fertig
  nach rund 50, voller UI-Lauf nach rund 70 Minuten (ohne Härtetest rund 57).
- **TestFlight danach**: mit übernommenen Gruppen und Härtetest bestimmt der Release-Kurztest
  (rund 25 Minuten) die Dauer: großes Tor rund 65–70 statt 129–156 Minuten.

Noch nicht umgesetzt, Entscheidung nötig:

1. **Label statt Lauf von Hand** (später, wenn gewünscht): ein Label `full-ui` startet den vollen
   Lauf des Pull Requests.
2. **TestFlight vor Pull Requests**: UI-Läufe von Pull Requests warten, solange ein
   TestFlight-Lauf seine Gruppen braucht (Lauf 44629523806: Gruppen warteten 17–82 Minuten).
3. **Bekannt rote Gruppen nicht mehr laufen lassen**: ihr Grün zählt nicht; spart je Fall
   20–55 Mac-Minuten, zeigt aber nicht mehr, ob das Rot wiederkommt.
4. **Pushes bündeln** (Agenten-Regel): 30 von 42 Pushes kamen weniger als 70 Minuten nach dem
   vorigen; 12 % der Mac-Minuten gingen an abgebrochene UI-Läufe.
5. **P5-05 Stufe 1** (eine vorbereitete Demo-Mediathek je Gruppe statt Onboarding in jedem Test):
   rund 4–5 Minuten je Gruppe; braucht Testcode-Änderungen.

### Erlaubte Wiederholungen (Umgebungsfehler): die einzige Liste (Stand 2.12.2026)

Regel: Wackelndes wird gezählt und an der Ursache behoben, nie still wiederholt, und kein Lauf oder Test wird
wiederholt, bis er grün ist. Von selbst wiederholt wird nur, was diese Tabelle nennt, immer gezählt; im Zweifel ist es
ein echter Fehler. Steht in der Spalte „gezählt“ ein „nein“, fehlt die Zählung dort noch (Ziel: gezählt; Befund Z83,
A103 Ü4). Eine neue Ausnahme braucht eine Entscheidung mit Datum und eine Zeile hier (Koordinator 1.12.2026,
A85, Prüfbefund P-07; vorher standen die Fälle verteilt in `CLAUDE.md`, den Projektvorgaben und hier). Wie diese
Wiederholungen für die Freigabe-Zahl F2 („grün ohne Wiederholung“) zählen, entscheidet Fuchs.

| Fehler | Wiederholung | sichtbar | gezählt |
|---|---|---|---|
| Simulator startet nicht (UI-Gruppen, Härtetest, Release-Kurztest); auch: der Simulator verlässt „Booted“ vor dem ersten Test (`UI_WATCHDOG`) | bis 3 Boot-Versuche, `FLAKY_BOOT` | Zusammenfassung, Anmerkung | ja, `flaky_history.py` („Failed boot attempts“) |
| Simulator startet nicht (CI-Mac-Job) | bis 3 Boot-Versuche, `FLAKY_BOOT` | Anmerkung und Zusammenfassung | nein, Ziel: gezählt (Z83; nur Log und Anmerkung, `flaky_history.py` liest CI nicht) |
| Simulator oder XCTest bricht in einem UI-Durchgang ab (genaue Muster `ui_tests.py` `INFRA`, `STRONG_REAL` geht vor), auch ein Absturz von testmanagerd in einem laufenden Test (Entscheidung 18.11.) | einmal, nur die nicht bestandenen Tests, auf gelöschtem Simulator, `FLAKY_RETRY`; stürzt testmanagerd im selben Test wieder ab: rot | Zusammenfassung, Anmerkung | ja („passed on repeat“) |
| App-Start zu spät: jeder Fehler des Durchgangs ist ein Start-Fehler („Failed to launch“ oder „Timed out while launching“), kein Absturzbericht, der App-Prozess startete 30 s oder später nach der Anfrage (Regel 26.11.). „does not have a process ID“ ist kein Start-Fehler und bleibt rot, außer die nächste Zeile (Z4) greift (Befund Z78, 2.12.2026) | einmal auf frischem Simulator; ist die Wiederholung nicht grün: rot, echter Befund | Zusammenfassung, Anmerkung | ja |
| XCTest verlor die App, obwohl sie oben war (Z4, 27.11., `lost_while_up`) | einmal; nicht grün: rot | Zusammenfassung, Anmerkung | ja |
| Testlauf hängt vor dem ersten Test (`test runner hung before the tests`): XCTest beendete ihn nach 600 s oder mehr („Test crashed with signal abrt while preparing to run tests“); seit Xcode 27.2 auch, wenn xcodebuild insgesamt 120 s oder mehr lief, mit dem Wortlaut „The test runner crashed while preparing to run tests: AlbumistUITests-Runner at -[XCTWaiter(StallHandling) handleStalledWait:]“ (Z539, Bau-Strang nach E30-63, 24.12.2026, mit Zweitprüfung). Sein eigener Absturzbericht (SIGABRT, `handleStalledWait` im abgestürzten Faden) zählt dann nicht; jeder andere Bericht, ein begonnener Test oder ein anderer Fehler bleibt rot | einmal; hängt er wieder: rot | Zusammenfassung, Anmerkung | ja |
| Kontrastprüfung hängt zweimal, die drei anderen Prüfarten werden fertig (Koordinator 27.11.) | genau einmal nur die Kontrastprüfung, nachdem die App im Hintergrund war und zurückkam (derselbe Bildschirm), `UI_FLAKY_RETRY` (`AccessibilityUITests.contrastHangRetry`); hängt sie wieder: echter Befund. Wird sie fertig und findet etwas: nie wiederholt | Log, Zusammenfassung | ja, in der Tageskennzahl ausgewiesen |
| Barrierefreiheitsprüfung eines Bildschirms wird nicht fertig (A28, 26.11.) | ein zweiter Versuch, nachdem die Mac-Last unter 300 ist (höchstens 120 s), `UI_FLAKY_RETRY`; wird auch er nicht fertig: rot | Log, Zusammenfassung | ja |
| Ein Schritt im Test, den der Simulator unter Mac-Last verschluckt (`UI_FLAKY_RETRY <Klasse.Test> <Grund>`): „Home“ ohne Wirkung nach 8 s (noch ein Druck, dann die Einstellungen-App nach vorn), App lässt sich nicht aktivieren (höchstens drei Versuche), Bedienungshilfen-Server der App noch nicht da (nur diese Meldung), Tipp ohne Wirkung nach 10 s (Zusammenlegen-Frage, Einstellungen), Tipp unter der Tab-Leiste (oberer Rand des Elements), Demo-Knopf vor dem Tipp verschwunden, App vom Mac beendet und von XCTest erst spät als beendet gelesen (Z22), langsamer Plan in Gerätetest 07 (ein weiteres Album einmal); seit 22.12.2026 (Bau-Strang nach E30-63, mit Zweitprüfung): die Zeile der Analyse (seit 23.12.2026 oben in den Einstellungen, E30-134) verschwand genau beim Tipp, weil die Nachprüfung der App begann (Z305: nur wenn sie binnen 3 s nach dem Tipp weg ist, noch ein Tipp, sobald sie wieder da ist), Tipp neben ein Popover ohne Wirkung nach 5 s (Z314: noch einer, nur solange Popover und freie Fläche unverändert dastehen); seit 23.12.2026 (Fragen-Strang nach E30-63, Z492): die Frage „Alles rückgängig machen?“ in Gerätetest 07 kam später als 8 s nach dem Tipp (nur länger gewartet, höchstens 30 s, kein zweiter Tipp) | wie im Test beschrieben, nur bei genau dieser Lage; jede andere Abweichung bleibt rot | Log, Zusammenfassung | ja („retries inside a test“) |
| Kein Mac zugeteilt (seit 30.11., A73; Ersatz seit 2.12., E30-30; sechs statt zwei Neustarts seit 22.12., E30-113) | eine Testgruppe im vollen Lauf eines Pull Requests: einmal im selben Lauf ersetzt (Job `ui-replace`, nur in dem Versuch, in dem die Gruppen zum ersten Mal starten, eine Welle, genau der Eintrag des Plans); behält der Lauf seine Macs (A186, 23.12.2026), statt dessen je Mac, der noch fehlt, weitere Anfragen nach 2,5, 10,5 und 13 Minuten (A248, 28.12.2026; vorher eine nach 6 Minuten; Jobs `mac-1-again` bis `mac-2-fourth`, nur in Versuch 1, zusammen zählen sie als ein Neustart); das Hochladen (A209, 24.12.2026) fragt in jedem Versuch nach 2,5 Minuten ein zweites Mal (`release-again`), ein Neustart beginnt dort mit dem UI-Tor; alles andere (UI-Build, core-macos, TestFlight mit Tagesbuild, CI, Nachtlauf, Härtetest, seit 22.12.2026 auch Mac-Probe, CodeQL und Code checks, ein Ersatz ohne Mac, eine später verlorene Gruppe): bis 6 Neustarts je Lauf, sofort (E30-113, Fuchs 22.12.2026; vorher 2), `ui-requeue.yml`, für Läufe des Taktgebers dieser selbst; ein Ersatz zählt als einer davon. Nur Jobs, die keinen Schritt liefen, nie ein roter Test, nie ein überholter Stand (ein neuerer Lauf desselben Ablaufs; bei einem Pull Request auch ein neuerer Commit) | Anmerkung, Zusammenfassung | ja, per API: Ersatz `UI_LOST_REPLACED`, Neustart `RUNNER_NOT_ACQUIRED_REQUEUE` („Jobs ohne Mac“, Abschnitt unten) |
| Nachtlauf wich einem PR-Lauf (E30-22, Fuchs 2.12.2026) | Neustart im Fenster des Termins, höchstens 2-mal, `CONDUCTOR_DISPATCH … restart: run N was cancelled (k of 2)`; ein Rot vor dem Abbruch bleibt rot (`CONDUCTOR_NIGHT_RED`) | Lauf des Taktgebers | ja, im Log des Taktgebers |
| „Re-run failed jobs“ von Hand | nur wenn allein Technik rot war (Runner, Download, Checkout, Simulator-Start; `earlier_attempts.py`); ein Lauf in Versuch 2 zählt für ein Release-Tag nie (`ci_gate.py`). Verliert GitHub den Runner (Mac) vor dem Testschritt, ist das Technik: einmal neu, gezählt. Verliert er ihn mitten im Testschritt (etwa „Run UI tests“), gibt es kein Testergebnis: Der Job wird nicht neu gestartet, der nächste volle Lauf prüft mit (Befund Z67, #71 am 2.12.2026; Fragen-Strang und Bau-Strecke 2.12.: Das lockert nichts, die Liste ist nur so streng wie das Werkzeug). Nach einem Rot, das das TestFlight-Tor nur gemeldet hat, hilft kein Wiederholen: neuer Lauf (Abschnitt „Nur melden, gezählt“). Nach einem UI-Build, der mit Mac rot endete, starten die Gruppen neben dem neuen Build; hat er nach 5 Minuten keinen Mac, enden sie rot und geben ihren Mac frei (B3, Abschnitt „Kürzere Läufe ohne weniger Prüfungen“) | Upload-Job („Earlier attempts of this run“) | ja, als früherer Versuch |
| StoreKit-Testsitzung hat eine Erstattung nicht vermerkt (Z10) | `refundTransaction` noch einmal, `STOREKIT_REFUND_REISSUED` | Anmerkung, Zusammenfassung (CI) | nur in CI (Anmerkung mit Anzahl) |
| Ubuntu-Paketquelle (apt) | 2 Versuche, dann Azure-Kopie (auch für Arm, A188), 2 weitere, `CI_INFRA_RETRY` | seit 20.11. Anmerkung und Zusammenfassung | nein, Ziel: gezählt (Z83) |
| Simulator-Laufzeit fehlt im Abbild und lässt sich nicht laden (Netz, Platz, mehr als 7 Minuten; E30-215, 29.12.2026) | ein zweiter Versuch im selben Schritt („Select pinned Xcode“), `CI_INFRA_RETRY runtime:`; scheitert auch er: rot mit Grund, nie grün. Kein Test lief, darum zählt es als Technik wie „Install XcodeGen“ (`earlier_attempts.py`): kein Rot der App, „Re-run failed jobs“ ist erlaubt | Anmerkung und Zusammenfassung | im Log jedes Mac-Jobs (`RUNTIME_FETCH` mit Dauer, `CI_INFRA_RETRY`), noch nicht in `flaky_history.py` (Ziel: gezählt; Z83) |
| Bau der Kerntests auf Linux mit dem Speicher des Compilers scheitert oder dauert länger als 10 Minuten (T39, 30.12.2026) | einmal ohne ihn, mit leerem Bau-Ordner; nur dieser Bau entscheidet, `CORE_CACHE_DROPPED` (`core_cache.py`). Kein Test wird wiederholt | Anmerkung, Log | nein, Ziel: gezählt (Z83) |
| Artefakt-Upload ETIMEDOUT | nur der Retry-Record (`ui.yml`, `testflight.yml`): ein zweiter Versuch nach 60 s, `FLAKY_UPLOAD` | Log | nein, Ziel: gezählt (Z83); andere Uploads: „Re-run failed jobs“ als Technik, vom Upload-Job gelistet |
| StoreKit „no product“ | keine | – | – (bleibt ein roter Testlauf, bis eine genaue Signatur vereinbart ist) |
| Hängender Test (`swift_test_watch.py`, `UI_HANG`) | keine, immer rot | Anmerkung, Zusammenfassung | als Testfehler |

### Nur melden, gezählt: höchstens 7 Tage, leer vor einem Build für Tester (Fuchs 29.11. und 1.12.2026)

Hängt oder scheitert ein UI-Test zum zweiten Mal an derselben Stelle ohne belegte App-Schuld, stellt ihn der Strang
binnen einer Stunde auf „nur melden, gezählt“: ein Eintrag in `.github/ui-report-only.json` (Felder im Kopf der Datei)
und eine Zeile in den Befunden. Ein roter Job, dessen jeder Fehler genau ein Eintrag erklärt, zählt dann im Tor als
„green, REPORTED ONLY“, mit Warnung; jeder andere Fehlertext, ein Absturz oder ein Hänger bleibt rot
(`ui_evidence.py`, `reported_only`). Rot bleibt auch, was kein Testfall zeigt (Gegenprüfung A103, Prüfer A, Ü1,
2.12.2026: ein neuer Fund des Main-Thread-Prüfers neben einem gelisteten Fehler zählte als gemeldet): eine Zeile
`UI_QUALITY_GATE <Gruppe> red` (neue Hänger oder Funde des Main-Thread-Prüfers), `UI_REPORT_CUT` (der Bericht ist
gekürzt, Fehlerzeilen können fehlen), der SwiftUI-Navigationsfehler, ein Durchgang, den die Zeitgrenze des Jobs
gestoppt hat („did not end before the job's deadline“; die Tests danach liefen nie), und jede `UI_VERDICT`-Zeile eines
Durchgangs, der nicht grün war, mit einem Grund, den die geprüften Zeilen nicht erklären. Erklärt sind nur „an error
was recorded“, „a test failed“, „a test suite failed“, „failures counted“, „accessibility finding“ und der Text eines
gelisteten Fehlers im Ergebnisbündel (`result bundle: …`, auch dessen erste 200 Zeichen, ohne Leerzeichen an den
Enden), wenn das Log diesen Fehler mit seiner Fehlerzeile zeigt. Rot bleiben also auch ein rotes Urteil ohne Grund,
ein nicht lesbares Ergebnisbündel (gibt `xcresulttool` unter Last nach 300 s auf, bleibt auch ein nur gemeldeter Fehler
rot; Befund Z85) und Gründe über mehrere Zeilen. Nach einem Simulator-Fehler ersetzt das Urteil der erlaubten
Wiederholung das „retry“ des Durchgangs; fehlt die Wiederholung (übersprungen, nicht möglich, nichts zu wiederholen),
bleibt es rot. Zeigt schon der erste Durchgang den Fehler eines nicht gelisteten Tests (etwa des Tests, in dem
testmanagerd abstürzte), bleibt es ebenfalls rot, auch wenn die Wiederholung nur gelistete Fehler zeigt (Befund Z88). Die Kopie einer Fehlerzeile sofort im Log (`UI_LIVE`) kürzt `ui_tests.py` nach 400 Zeichen; gekürzt muss
sie nur der Anfang des gelisteten Texts sein, es entscheidet die ganze Zeile aus dem Bericht des Durchgangs. Ein Job
ohne Zeile `UI_RESULT` seiner Gruppe (abgebrochen, Runner verloren, `ui_tests.py` gestoppt) gibt nach gelisteten
Fehlern kein Ergebnis statt „gemeldet“, denn die Tests danach liefen nie; ohne Eintrag bleibt er rot wie bisher
(Zweitprüfung von Ü1, Runde 1: S1, M1–M4, K2). Schon vor `UI_RESULT` bleibt ein SwiftUI-Navigationsfehler oder ein
rotes Qualitätstor bei Abbruch rot. Dafür reicht schon der gezählte neue Hänger im Modus `fail` oder die Fehlermeldung
des Main-Thread-Prüfers, auch ohne die gemeinsame Zeile `UI_QUALITY_GATE`. Seit der Entscheidung vom 1.12.2026 (E30-15,
Punkt 13; `ui_evidence.py`, `report_only_split`, `report_only_notes`):

- **Höchstens 7 Tage.** `since` beginnt mit dem Datum des Eintrags (JJJJ-MM-TT). Der Eintrag gilt 7 Kalendertage, sein
  Datum mitgezählt (seit 1.12. bis 7.12.); danach erklärt er keinen Fehler mehr, und derselbe Fehler ist wieder rot.
  Ein Datum in der Zukunft gilt gar nicht (ein Tippfehler im Jahr hebelte sonst die Grenze aus). Plan und Urteil warnen dann („UI report only expired“).
  Verlängern kann nur Fuchs: `extended_until` (Datum) und `extended_by` (seine Worte mit Datum).
- **Leer vor einem Build für Tester oder den App Store.** Das große Tor von `testflight.yml` prüft mit
  `ui_evidence.py gate --testers`: Steht ein Eintrag ohne Fuchs' Freigabe für Tester (`testers_ok`, seine Worte mit
  Datum) in der Liste, ist das UI-Tor rot und nichts wird hochgeladen, auch wenn alle Gruppen grün sind. Der Tagesbuild
  und der Schnell-Build (nur für Fuchs) prüfen das nicht.
- **Auch im TestFlight-Lauf (seit 2.12.2026).** Das UI-Tor (`ui-gate` in `testflight.yml`) läuft, sobald der UI-Ablauf
  oder der UI-Rauchtest fertig ist, grün oder rot, und wertet die Liste aus wie das Urteil eines Pull Requests, mit
  einem Unterschied: Es liest keine Logs, die die Gruppen-Jobs selbst aufbewahren (fehlt GitHub das Log eines nur
  gemeldeten Rots, bleibt es rot, also kein Upload). Der Upload braucht das Tor grün. Abgebrochen oder übersprungen:
  kein Tor, kein Upload.
- **Nach einem roten UI-Ablauf ist das Tor streng (`--ui-red`, Zweitprüfung Runde 1, S1).** Dann darf nur ein Rot
  stehen, das die Liste abdeckt: Jeder andere Job des Ablaufs (UI-Plan, UI-Build und die übrigen) muss grün oder
  übersprungen sein, je Job der letzte Versuch. Eine Gruppe, deren Job in diesem Lauf geplant war, zählt nur mit diesem
  Job, grün oder nur gemeldet; ein Grün aus einem anderen Lauf springt für sie nicht ein, und ein Rot ihres Schlüssels
  irgendwo hält weiter auf. Ohne das hätte ein Simulator, der nicht startet, ein Durchgang ohne Ergebnis, ein roter Bau
  oder ein Job ohne Mac über ein älteres Grün desselben Stands zum Upload geführt (nachgespielt auf Build 52). Ein Job
  ohne Mac macht das Tor rot, wenn GitHub den UI-Ablauf als `failure` meldet; meldet es ihn als `cancelled`, läuft das
  Tor nicht, und es wird ebenso nichts hochgeladen. In beiden Fällen startet `ui-requeue.yml` den Lauf mit diesem Job
  neu, denn das Tor urteilt nur. Vorher übersprang der Lauf das
  Tor bei jedem roten Gruppen-Job: Build 53 (Lauf 46803029597, kleines Tor) lud nichts hoch, obwohl der einzige Fehler
  von `flow-full` der Text eines Z38-Eintrags war; das Tor, für diesen Lauf nachgespielt, war grün. Der Lauf bleibt
  als Ganzes rot, denn der Gruppen-Job ist rot; ob hochgeladen wurde, zeigen der Upload-Job und der Tag
  `build-<Nummer>`, dessen Text die Gruppe „(red, reported only)“ nennt und am Ende „except the reds reported only“
  sagt; wer Fuchs den Build meldet, nennt sie auch in der 5-Minuten-Prüfliste dieses Builds (Projektvorgaben, „Vor
  jedem Build“; „Prüfliste vor einem Build“ weiter unten). Wiederholen hilft danach nicht, auch nicht nur für das
  Tor oder den Upload (etwa wenn die API nicht antwortete oder ein Secret fehlte): Die früheren Versuche
  (`earlier_attempts.py`) zählen das Rot des Gruppen-Jobs als Test und halten den Upload auf. Dann einen neuen Lauf
  starten (Actions › TestFlight › Run workflow); der Tagesbuild startet auf demselben Commit keinen zweiten. Für den
  Härtetest gibt es keine solche Liste; er muss grün sein.
- Eine Datei mit einem unklaren Eintrag (kein Datum vorn, Verlängerung ohne Fuchs' Worte oder nicht nach `since`,
  `testers_ok` ohne Worte) lehnt `ui_evidence.py` ab; der Linux-Test „CI scripts (unit tests)“ prüft die Liste im Repo.

### Härtung von Urteil und Läufer (BAU-LISTE Punkt 6, 2.12.2026)

Aus der Gegenprüfung A103 (Härtungspaket, Nr. 7). Jede Regel ist an echten Mac-Ausgaben getestet, grüner und roter Fall
(Z26). Sie macht das Urteil strenger, mit einer Ausnahme (Ü3), die aus einem Rot nur „kein Ergebnis“ macht, nie ein Grün.

- **Exit 0 nur mit passendem Log (A103 Nr. 15, B-R1-13):** Endet xcodebuild mit 0, gilt der Durchgang nur dann als
  grün, wenn sein Log keinen gescheiterten Test, keine gescheiterte Testgruppe, kein „TEST FAILED“, keine gezählten
  Fehler und keinen unbeendeten Test zeigt (`ui_tests.zero_exit_red`); sonst ist er rot und wird nicht wiederholt.
  Erwartete Fehler (XCTExpectFailure) zählen nicht. Eine echte Mac-Ausgabe, in der XCTExpectFailure griff, fehlt noch
  (in 137 UI-Job-Logs vom 1. und 2.12. griff keins sichtbar). Ein gezählter Fehler bei Exit 0 kann es aber nicht geben:
  Dann wäre die Testgruppe gescheitert, und xcodebuild endete mit 65.
- **Letzter Blick (Ü5):** Nach dem Ende des Durchgangs liest die Rechte-Wache das Log ein letztes Mal, damit auch Fehler
  der letzten Sekunden als `UI_LIVE` im Job-Log stehen.
- **Bildtest-Zeilen (Z45):** Der englische App-Test-Schritt von core-macos (`ci.yml`, `ui.yml`) zeigt die
  `SCREEN_`-Zeilen der Bildtests (bis zu 500) nach dem großen Auszug; sein Exit-Status bleibt der von xcodebuild.
- **Kein klebendes Rot nach einem Abbruch in einer erlaubten Wiederholung (Ü3):** Hat `ui_tests.py` einen Durchgang als
  Technik beurteilt (`UI_VERDICT <Gruppe> <Durchgang>: retry`), läuft er noch einmal; die Fehlerzeilen, die er davor
  spiegelte, sind kein Ergebnis. Wird der Lauf in der Wiederholung abgebrochen, zählen vor der letzten solchen Zeile nur
  fail-Urteile, danach jede Fehlerzeile (`ui_evidence.red_in_log`). Abnahme an fünf echten Logs (`fixtures/ue3`):
  142475965033 und 142051210038 kein Ergebnis; 143161634032, 142024654336 und 141964601547 rot.
- **Leeres Log ist rot (A103 Nr. 05):** Ein leeres Log (nur Leerzeichen oder BOM) zählt wie ein fehlendes, also rot
  („log gone“), auch wenn die gesicherte Ausgabe leer ist. Ein abgebrochenes Log ohne Fehlerzeile bleibt „kein
  Ergebnis“.
- **Listen nur vollständig:** Lauf- und Job-Listen gelten nur als gelesen, wenn die erste Seite eine ganzzahlige
  `total_count` nennt und am Ende mindestens so viele verschiedene Kennungen da sind. Sonst gilt die Liste wie bei einem
  API-Fehler als nicht lesbar: Der Plan lässt alle Gruppen laufen, das Urteil ist rot. Doppelte Einträge (ein Lauf, der
  beim Blättern dazukam) werden entfernt, ohne Abbruch.
- **Frühere Versuche nur mit ganzer Job-Liste (B-R3-01):** `earlier_attempts.py` nimmt eine Job-Liste nur, wenn sie
  vollständig zu diesem Lauf und Versuch passt und jeder rote Job seine Schritte zeigt (ohne Schritte nur ohne Runner,
  `runner_id` 0 oder leer). Sonst ist sie nicht lesbar und das Ergebnis rot (`valid_answer`).
- **Nur-melden-Einträge mit Beleg:** Ein Eintrag in `ui-report-only.json` deckt ein Rot nur, wenn die Logs beider
  genannten Jobs genau diesen Test als gescheitert zeigen. Ist das nicht lesbar, deckt der Eintrag nichts, und es kommt
  die Warnung „UI report only not proven“. Das kostet rund 1 bis 2 s je Beleg-Log und nur dann, wenn ein Eintrag ein Rot
  abdecken würde.
- **TestFlight-Tor nur bei rotem Testschritt (Z76):** Im TestFlight-Tor zählt ein Job dieses Laufs nur als „nur
  gemeldet“, wenn außer „Run UI tests“ kein Schritt rot ist; sonst hält das Tor und nennt den Schritt. Nicht mit zählen
  die Schritte, die laut `ui.yml` scheitern dürfen (`continue-on-error`: „Upload video of the sorting show“, „Upload
  test output“, erster Versuch von „Keep the retry record for the run summary“, Liste `MAY_FAIL_STEPS`); ein Test
  gleicht diese Liste mit `ui.yml` ab.
- **Einstellungen nach dem Vorlauf beendet (Z106):** Der Vorlauf des Main-Thread-Prüfers (`ui_tests.mtc_preflight`)
  startet die Einstellungen-App. Hing danach `simctl terminate` (3 von 23 Läufen), blieb sie vorn, und die App startete
  mit dem Rücksprung „◀ Settings“ in der Statusleiste. Jetzt prüft der Vorlauf, ob der Prozess noch läuft, und beendet
  ihn dann hart (`UI_MTC_PREFLIGHT ... still ran after simctl terminate: killed`). Ob das den einmaligen Fund „Element
  has no description“ ohne Element auf der Startseite erklärt (Tagesbuild 46916890340), ist offen: Im Mac-Beweis
  46948729946 kam er in 24 Prüfungen der Startseite nicht wieder, auch nicht mit dem Rücksprung.
- **Diagnose für Funde ohne Element (Z106):** Meldet Apples Barrierefreiheits-Prüfung einen Fund ohne Element, schreibt
  `AccessibilityUITests` eine Zeile `A11Y_NOELEMENT <Bildschirm> | <Art> | <Innenleben>` mit Prozess, Elementklasse und
  Kennung (`UITestFindingDump`), damit sich ein neuer Fund dieser Art zuordnen lässt. Die Prüfung bleibt hart.
  Seit Z626 (28.12.2026) nennt sie bei „Element has no description“ dazu jeden Teil des Bildschirms ohne Namen mit Art, Lage und ob er
  in Apples Karte liegt (`A11Y_UNNAMED`) und fragt die Beschreibungen einmal allein nach. Anlass: zwei solche Funde auf der Karte mit
  offener Reise (Lauf 52184928583), beim nächsten Lauf mit demselben Bild keiner (52206504549).

## Umbau-Stufe S7 (30.11.2026): Merge-Tor immer da, Reihenfolge, Testpläne

**1. „UI verdict (full)“ auf jedem Pull Request.** Bis S7 hatten `ci.yml`, `ui.yml` und
`ui-supersede.yml` bei Pull Requests `paths-ignore: ['**.md']`. GitHub wendet das auf den ganzen
Pull Request an: Ein Pull Request nur aus `*.md` bekam keinen einzigen Check, ein Pflicht-Check
„UI verdict (full)“ hätte ewig gewartet. Ein Pull Request mit Text unter `docs/`, der nicht `.md`
ist (etwa `TEST_COVERAGE_MAP.txt`), startete dagegen den vollen Lauf mit allen Macs. Jetzt:

- Kein Pfadfilter mehr bei Pull Requests (Push auf `main` und CodeQL behalten ihren).
- `ui.yml`, Job „UI plan“, Schritt „Documentation only?“ (`ui_evidence.py docs-only`): Ändert der
  Merge-Commit gegenüber seiner Basis (erster Elternteil) nur Doku (`*.md`, `docs/`), und sind der
  App-Fingerabdruck, jeder Gruppen-Fingerabdruck (voll und schnell) und der des Rauchtests gleich
  (`ui_groups.docs_only`), dann laufen weder Plan noch „UI build“, Gruppen, „UI late“ oder
  „Core and app tests hard (macOS)“. Das Urteil prüft nur „Core tests (Linux)“ (Zeitgrenzen nur gemeldet; der Linux-Job liest
  `docs/PRIVACY.md` wortgleich, `PromiseWordingTests`) und ist grün. Jeder Fehler, jede andere Datei
  (auch eine `.md` in `App/`, die ändert den App-Fingerabdruck) heißt: Lauf wie bisher.
- `ci.yml`: Der Job „Changes“ (`changes.py`) setzt bei so einem Pull Request `code=false`, auch wenn
  er keinen getesteten Vorgänger findet; der macOS-Job startet nicht. Die Linux-Jobs laufen.
- Erwartete Dauer bis zum grünen Urteil (Jobs seit 27.11. abends, grüne Läufe): Plan 0,8 Min.
  (p90 1,3), „Core tests (Linux)“ 7,4 (p90 11,3), Urteil unter 1: **rund 9, höchstens etwa 13
  Minuten, 0 Mac-Minuten.** Vorher: kein Check (nur `*.md`) oder ein voller Lauf (rund 55–70
  Minuten, vor S6 rund 180 Mac-Minuten: Gruppen-Mediane oben, macOS-Job 26,8, Bau 3) für einen
  Text unter `docs/`.
- Tests: `test_ui_groups.py` DocsOnlyTests, `test_ui_evidence.py` DocsOnlyCommandTests,
  `test_changes.py`, `test_workflows.py` DocsOnlyPullRequestTests (kein Mac-Job, Urteil ohne Mac).
- Die Änderung an `ui.yml` und `ui_evidence.py` ändert die Test-Fingerabdrücke aller Gruppen
  (Gerüst): Im ersten vollen Lauf danach laufen alle Gruppen einmal.
- **Nur auf GitHub prüfbar (kein Mac nötig):** der erste echte Doku-Pull-Request (erwartet: „UI
  verdict (full)“ grün nach rund 10 Minuten, kein Job auf `xcode-27`). Offen für den main-Schutz:
  „Core tests (Linux)“ heißt in `ci.yml` und `ui.yml` gleich; ob GitHub bei zwei Checks gleichen
  Namens beide verlangt, ist hier nicht belegt. Sicherer Pflicht-Check ist „UI verdict (full)“ (es
  prüft den Linux-Job seines eigenen Laufs).

**2. Reihenfolge der Gruppen (längste zuerst).** Die Reihenfolge in `.github/ui-groups.json` ist die
Startreihenfolge. Geprüft mit den grünen Gruppen-Jobs seit 27.11. 18:00 UTC (heutige Aufteilung,
Job-Minuten, GitHub-API): large-library 48,2 (n = 1), flow-other 46,0 Median / 61,7 p90 (n = 21),
device 47,8 / 59,6 (23), flow-full 37,6 / 43,6 (20), contrast 20,1 / 22,7 (20). S6 nimmt erwartet
device rund 15, flow-full rund 9,5 und flow-other 2–6 Test-Minuten ab: dann flow-other ~41,
device ~33, flow-full ~28, contrast ~20. Die heutige Reihenfolge (large-library, flow-other,
device, flow-full, contrast) ist damit schon „längste zuerst“, nach Median und p90: **unverändert**.
Im Pull Request starten ohnehin alle drei Gruppen zugleich (max-parallel 4); die Reihenfolge zählt
in TestFlight (drei zugleich): Dort ergibt sie mit den Zahlen oben ~61 Minuten Gruppenphase, das
Optimum für drei Macs (large-library allein, die übrigen 122 Minuten passen nicht in zwei Macs zu je
60); contrast vor flow-full ergäbe ~69.
Umgesetzt am 30.11. als A74 (vorher hier Kandidat; Anlass Fuchs: „Wieso war der Lauf jetzt wieder
solange?“): `contrast` startet im Pull Request mit den anderen Gruppen, statt auf den macOS-Job zu
warten. Gemessen an den bereiten PR-Läufen seit 29.11. (GitHub-API: Jobzeiten, `contrast` rechnerisch
ab dem Ende von „UI build“ gestartet): Viel spart es, wenn nur wenige Gruppen laufen (46375923230 mit
zwei Gruppen, accessibility und contrast: 89 Min., mit A74 rechnerisch ~50; 46347700768: 93 statt ~82; der letzte Lauf von #53,
46487845723: rund 30 Min. weniger); im vollen Lauf nur, wenn macOS-Job und `contrast` zusammen länger dauern als die längste
Gruppe (seit S5 macOS-Job 34–42 Min. + `contrast` 20–30 gegen flow-other ~46 und device ~48 im
Median; 46393720937: 0 Min.). Dafür belegt ein voller Lauf jetzt alle fünf Macs, solange `contrast`
läuft (rund 20–30 Min.); ein Mac-Job daneben wartet so lange.

**3. Xcode-Testpläne: bewusst nicht gebaut.** Ein `.xctestplan` je Gruppe würde Zeit nur sparen, wenn
er etwas schneller ausführt. Das tut er nicht: Die Auswahl je Gruppe ist schon eine Zeile
(`ui_tests.py`, `-only-testing`/`-skip-testing`), gebaut wird einmal (`build-for-testing`), und die
Eigenschaften, die ein Testplan zusätzlich hätte, nutzen wir absichtlich nicht (paralleles Testen
ist aus, `-parallel-testing-enabled NO`, 3 Kerne und 7 GB je Mac; Wiederholen bis grün verbietet
CLAUDE.md). Die Wiederholung nach einem Simulator-Fehler wählt ihre Tests zur Laufzeit
(`-only-testing` plus `-skip-testing` für Bestandenes); das kann kein fester Testplan, die Flags
blieben also. Der große Teil von `ui_groups.py` sind Fingerabdrücke und die Prüfung „jeder Test in
genau einer Gruppe“, nicht die Auswahl; Testpläne müssten dort zusätzlich gelesen werden. Dazu
käme neue Mac-Maschinerie (Testpläne im XcodeGen-Schema, eine `.xctestrun` je Plan), die erst einen
Mac-Kurzbeweis bräuchte. Gewinn: 0 Minuten belegbar, mehr Code. Neu bewerten, wenn Xcode Cloud
kommt (Stufe 9 des Umbau-Plans), denn Xcode Cloud wählt Tests über Testpläne.

## Keine langen roten Läufe (A71, 30.11.2026)

Fuchs: „rote Läufe sollten vermieden werden. Zumindest die langen“ und „Lange Prüfungen auch nur, wenn
unbedingt notwendig“. Am 30.11. gingen zwei volle Läufe von PR #53 an ungeprüften neuen Prüfzeilen verloren
(BEFUNDE Z25, Z26), je rund eine Stunde Mac-Zeit, ohne App-Fehler. Seitdem:

- **Linux zuerst** (`ui.yml`, Job „UI plan“, Schritt „Linux checks of this commit“ nach dem Planen, `linux_gate.py`):
  nur im UI-Lauf eines Pull Requests, nicht von Hand, nachts oder in TestFlight. Ist auf dem Kopf-Commit
  „App rules and strings“, „SwiftLint“ oder „Core tests (Linux)“ schon rot, scheitert der Plan, und kein Mac startet;
  das Urteil ist nach Minuten rot statt nach einer Stunde („UI plan is failure … red Linux checks“). Die zwei
  schnellen Prüfungen werden bis 4 Min. abgewartet (alle 15 s gelesen). Die Kerntests (8 bis 15 Min.) zählen nur,
  wenn sie beim Planen schon fertig sind; nach einem Push laufen sie meist noch, dann bekommt auch ein Commit mit
  roten Kerntests seinen Lauf. Hat eine Prüfung mehrere Läufe auf dem Commit (CIs und der eigene Kerntest-Job von
  `ui.yml`, ein neu geöffneter Pull Request, ein Neustart), zählt der neueste mit Ergebnis: ein noch laufender
  neuerer hält nie auf, ein abgebrochener zählt nicht, ein roter Kerntest des Entwurfs (in CI) hält auch den vollen Lauf
  desselben Commits auf (ein roter Test wird in einem neuen Commit behoben, nie wiederholt). War das Rot kein
  Test, sondern Technik (apt in „Install SQLite headers“, ein Download, der Runner; am 19.11. viermal), wird dieser
  Linux-Job einmal neu gestartet; sein neuer Lauf ist dann der neueste und zählt, danach der UI-Lauf (Zweitprüfung
  von A71, Runde 2, M1). Fehlend oder unlesbar hält nie auf; höchstens 4 Min. plus ein Lesen. Belegt mit den echten Prüfergebnissen von sechs Commits (rot:
  13725a99, 4a10b6f5, be07af56; grün: 87828a0b, 7bd7f2a7, dc4d82b7); die Verdrahtung prüft `test_workflows.py`
  `LinuxGateWiringTests`. Der Mac-Job von CI (Entwürfe, main, von Hand) wartet seit A71 auch auf SwiftLint.
- **Prüfzeilen als Skript mit echten Ausgaben**: Der deutsche Bildlauf zählt mit `screen_pass.py`, getestet an
  Auszügen der Läufe 46443587120 (grün) und 46393720937 (rot), also an den Zeilen, die der Schritt ins Job-Log
  schrieb (die ganze Datei ist ein Artefakt, das der Proxy nicht lädt), an echten Swift-Testing-Zeilen und an
  einem von Hand geschriebenen leeren Lauf.
- **Nur, was nötig ist**: Zwischenstände bleiben Entwurf (Rauchtest), App-Änderungen werden vor main gebündelt,
  Doku-PRs laufen ohne Mac (S7), reine Sicherungen tragen `[skip ci]` und starten nichts (E30-26). Der volle Lauf vor
  main bleibt das Tor.

## Jobs ohne Mac (Z28, 30.11.2026)

Findet GitHub eine Weile keinen Mac für einen Job (am 30.11. 15 bis 83 Min.), bricht es ihn ab und schreibt an ihn
„The job was not acquired by Runner of type hosted even after multiple attempts“. Der Job lief keinen Schritt, also
lief kein Test, aber der Lauf ist rot. Am 30.11. traf das zwei volle UI-Läufe von PR #53 (46443587120, 46487845723),
einen CI-Lauf von PR #55 (46463243590) und den TestFlight-Tagesbuild (46436899782); geholfen hat nur „Re-run failed
jobs“ von Hand.

Seitdem startet `ui-requeue.yml` (Regeln in `.github/scripts/requeue_no_runner.py`) genau diese Jobs selbst neu,
sobald ein beobachteter Lauf rot endet. **Das wirkt erst ab main**: GitHub startet `workflow_run` nur aus der Fassung
der Datei auf dem Standardzweig; auf einem Zweig oder in einem Pull Request tut sie nichts.

- **Beobachtet**: UI flow, CI, TestFlight (auch der Tagesbuild), Nightly, UI stress und seit dem 22.12.2026 (E30-113,
  Fuchs: „Ja“) auch Mac proof, CodeQL und Code checks, also jeder Ablauf mit einem eigenen Mac-Job. Nicht: Thread
  Sanitizer für sich (von Hand); Gründe im Kopf von `ui-requeue.yml`. Mac-Proben eines Zweigs laufen nebeneinander:
  Eine Probe gilt nur dann als überholt, wenn ein neuerer Lauf denselben Namen trägt (`run-name` in `mac-proof.yml`,
  dieselben Eingaben wie die Concurrency-Gruppe). Die einmalige
  Simulator-Probe (`sim-snapshot-probe.yml`, Messung vom 28.11.: rund 80 s je Gruppe, nicht gebaut) ist seit A84 entfernt.
- **Nur wenn alles stimmt**, sonst kein Neustart: Ein Job des letzten Versuchs lief keinen Schritt und trägt GitHubs
  Satz; jeder andere rote Job urteilt, sammelt oder wartet nur (etwa „UI verdict (full)“, „UI build has a Mac“); der Lauf kommt aus diesem
  Repository; bei einem Pull Request ist der offen und sein Kopf noch der Commit des Laufs; kein neuerer Lauf desselben
  Workflows auf dem Zweig (TestFlight und Nightly: auf keinem Zweig); der Lauf wurde nicht als Ganzes abgebrochen (von
  Hand, durch Concurrency oder `ui-supersede.yml`); höchstens sechs Neustarts je Lauf (nach Versuch 1 bis 6), sofort
  und ohne Pause (seit 22.12.2026, E30-113; vorher zwei). Grund: Am 22.12. bekamen 39 Jobs keinen Mac; der Härtetest
  von #207 (51105415535) bekam erst im vierten Versuch einen, eine Mac-Probe (51125411496) erst im fünften, jeweils
  von Hand gestartet. Wer wartet, steht bei GitHub nicht in der Schlange. Rot auf einem Job mit Mac beendet es immer.
- **Läufe, die ein Ablauf gestartet hat** (seit 22.12.2026, E30-113): GitHub startet `ui-requeue.yml` nicht für Läufe,
  die der Taktgeber oder ein anderer Ablauf mit dem eigenen Token gestartet hat. Vom 10. bis 22.12. kam keiner von 57
  Nachtläufen, Tagesbuilds und nächtlichen Durchgängen beim Wächter an; am 22.12. blieb der nächtliche UI-Lauf
  50956806863 so ohne Ergebnis („UI build“ ohne Mac um 03:04 UTC). Darum sieht der Taktgeber (`conductor.py`,
  `requeue_no_runner.sweep`), während er schläft, alle 5 Minuten selbst nach: rote Läufe des Tokens aus den letzten 24
  Stunden, deren Versuch höchstens 60 Minuten her ist, jeder Versuch einmal, nach genau denselben Regeln. Der Blick
  hält keinen Nachtlauf auf (nach einer Minute fragt er nichts mehr, und unter viereinhalb Minuten vor einem Termin
  entfällt er; antwortet GitHub so langsam wie gerade noch erlaubt, sind es höchstens 45 Sekunden) und macht den Taktgeber
  nie rot. Hat der Wächter einen Neustart geprüft, sieht der Taktgeber nach der Fünf-Minuten-Pause wieder nach
  eigenen Nachtläufen und den wartenden Macs. Das gilt auch bei verlorener Antwort auf einen Neustart.
- **TestFlight-Tor nur wegen Jobs ohne Mac rot (Z77, 2.12.2026):** Das Tor zählt beim Neustart nur dann als „urteilt
  nur“, wenn jeder seiner Fehler nur nennt, was die Jobs ohne Mac ohne Ergebnis ließen (`check_gate`). Ist es aus einem
  anderen Grund rot (ein älteres Rot einer Gruppe, ein Eintrag in `ui-report-only.json` oder `hang-gate.json` vor einem Build für Tester),
  startet `ui-requeue.yml` nicht neu, denn das Tor wäre danach wieder rot. GitHub zeigt höchstens 10 Fehler je Schritt;
  steht der andere Grund weiter hinten, kann ein unnötiger Neustart passieren (nur Mac-Zeit, nie ein falscher Upload).
- **Kein Wiederholen bis grün**: Ein roter Job, der Schritte begonnen hat, verhindert den Neustart. Ab Versuch 2 auch
  einer aus einem früheren Versuch, gelesen wie vor dem Upload (`earlier_attempts.py`): Ist dort ein Job (außer Urteil
  und Zusammenfassung) in einem Schritt außerhalb der Technik rot gewesen, gibt es keinen Neustart, auch wenn jemand
  danach von Hand „Re-run failed jobs“ gedrückt hat; sonst liefe der rote Test ein drittes Mal (Zweitprüfung von A73,
  M1). Neu gestartet wird mit „Re-run failed jobs“: die Jobs ohne Mac und die Jobs danach (Urteil, Zusammenfassung).
  `earlier_attempts.py` zählt einen Job ohne Schritt als Technik, im UI-Urteil (core-macos) wie vor dem
  TestFlight-Upload. Die Regel des Tagesbuilds „no re-run until green“ (`daily_build.py`, Bedingung 4) verbietet nur
  einen NEUEN TestFlight-Lauf desselben Stands; ein Neustart im selben Lauf fällt unter den Schritt „Earlier attempts
  of this run“ des Upload-Jobs. Für ein Release-Tag zählt ein Lauf in Versuch 2 nie (`ci_gate.py`: nur ein erster
  Versuch); das galt für den Neustart von Hand genauso, ein neu gestarteter Stand von main braucht dafür einen neuen
  Commit.
- **Grenzen** (Zweitprüfung von A73, K6 und K7): Zwischen der Prüfung auf neuere Läufe und dem Neustart liegen etwa
  zwei Abfragen. Kommt genau dann ein Push oder ein neuer Lauf dazu (oder zeigt die Liste ihn noch nicht), sieht der
  Wächter ihn nicht; der Neustart könnte dann einen wartenden neueren Lauf derselben Gruppe verdrängen oder in CI einen
  laufenden abbrechen. Bei einem Pull Request schließt die Prüfung seines Kopf-Commits das meiste aus. Regel 9 aus
  `CLAUDE.md` (kein Mac bei roten Linux-Prüfungen) fragt der Wächter seit Z719 vor jedem Neustart eines Pull Requests neu
  (`requeue_no_runner.red_linux`): Ist an diesem Commit eine Linux-Prüfung rot, gibt es keinen Neustart. Bis dahin sah er nur die
  Kerntests des eigenen Laufs; App-Regeln oder SwiftLint, die erst nach dem Planen rot wurden, sah er nicht.

**Gezählt und sichtbar**: Jeder Neustart schreibt `RUNNER_NOT_ACQUIRED_REQUEUE <Workflow> run <id> attempt <n>: <Jobs>`
ins Log, in die Zusammenfassung des Wächter-Jobs (bei Nachtläufen: des Taktgebers) und als Warnung. Ohne Neustart steht dort eine Zeile
`NO_REQUEUE <Workflow> run <id> attempt <n>: <Grund>`. Lehnt GitHub den Neustart ab: `REQUEUE_FAILED …`, der Wächter-Job
ist rot, dann von Hand „Re-run failed jobs“. Fehlt eine Antwort der API: `NO_REQUEUE run … no decision (…)`, rot, dann
den Wächter-Job neu starten. Die Tageskennzahl (`flaky_history.py`) liest das noch nicht: Sie gehört zum UI-Harness, und
jede Änderung dort ließe alle grünen Gruppen neu laufen. Zählen (im Klon; eine Zeile je Neustart seit dem Datum):

```sh
for flow in ui-requeue.yml conductor.yml; do
  gh api "repos/{owner}/{repo}/actions/workflows/$flow/runs?created=>=2026-12-01&per_page=100" --paginate --jq '.workflow_runs[].id'
done | while read -r run; do
  gh api "repos/{owner}/{repo}/actions/runs/$run/jobs" --jq '.jobs[].id' | while read -r job; do
    gh api "repos/{owner}/{repo}/check-runs/$job/annotations" --jq '.[].message | select(startswith("RUNNER_NOT_ACQUIRED_REQUEUE"))'
  done
done
```

Gemessen am 22.12.2026: Nach einem Versuch, den der Wächter selbst gestartet hat, startet GitHub ihn wieder (Härtetest
51105415535, Versuche 2 und 3). Nach einem Lauf, den das Token eines Ablaufs begonnen hat, nie (oben: der Taktgeber
sieht selbst nach).

### Ersatz im selben Lauf (Fuchs 2.12.2026, 15:26: „Ja, kleine Lösung bauen“, E30-30)

Bis 2.12. kam eine Testgruppe ohne Mac erst nach dem Ende des ganzen Laufs wieder dran: PR #74 (46866312711),
flow-full, contrast und flow-other ohne Mac von 11:02:47 bis 11:17:48 UTC, Neustart durch `ui-requeue.yml` um 11:48:20.
Seither ersetzt der volle Lauf eines Pull Requests eine solche Gruppe sofort, einmal und gezählt. Die Regeln stehen in
`.github/scripts/ui_replace.py`, die Prüfung in `tests/test_ui_replace.py` (gegen die gespeicherten echten Joblisten
von #74, #75, #79 und #207, Minute für Minute nachgespielt).

- **Wo**: nur im vollen Lauf eines fertigen Pull Requests aus diesem Repository, nur in dem Versuch, in dem die Gruppen
  zum ersten Mal starten. Das ist Versuch 1 oder, wenn vorher schon der UI-Build keinen Mac bekam, der Versuch, in dem er
  einen hat (seit 22.12.2026, E30-113: Lauf 51168494683 verlor in Versuch 1 den UI-Build und in Versuch 2
  flow-full und contrast; dann wurde device rot, und niemand startete die beiden neu). Der Job heißt
  „UI groups without a Mac (replace once, Z28)“ (`ui-watch`, Linux). Nie in TestFlight (auch nicht im Tagesbuild), in
  CI, im Nachtlauf, in einem Entwurf, einem Fork, bei Dependabot oder in einem Lauf von Hand (außer dem Mac-Beweis
  unten).
- **Was**: nur die Testgruppen des Jobs `ui`. Der UI-Build und core-macos bleiben beim Neustart nach dem Lauf. Ohne
  UI-Build läuft keine Gruppe, also wird auch nichts ersetzt (#75, 46848285102).
- **Woran erkannt**: Der Wächter liest etwa einmal je Minute die Jobs seines Versuchs. Eine Gruppe ist verloren, wenn
  GitHub ihren Job ohne Runner und ohne begonnenen Schritt beendet hat und an ihm „The job was not acquired by Runner
  …“ steht, wie für `ui-requeue.yml`. Steht dort „The run was canceled by …“ (Abbruch von Hand oder durch
  `ui-supersede.yml` nach einem neuen Push), ist das kein Verlust: kein Ersatz.
- **Eine Welle**: Ab dem ersten Verlust wartet der Wächter, bis keine Gruppe mehr auf einen Mac wartet, höchstens
  120 Sekunden (bis 22.12.2026 60; in 51168494683 brach GitHub zwei Gruppen 75 Sekunden nacheinander ab). Dann gibt er alle bis dahin verlorenen Gruppen auf einmal an den Job `ui-replace` und endet. Eine Gruppe,
  die erst danach verloren geht, und ein Ersatz, der selbst keinen Mac bekommt, gehen den alten Weg (Neustart nach dem
  Lauf).
- **Genau der Plan**: `ui-replace` bekommt den Eintrag der Gruppe aus der Matrix des Plans Byte für Byte, also dieselben
  Tests unter denselben Fingerabdrücken. Er läuft mit demselben Namen, denselben Umgebungsvariablen und denselben
  Schritten wie `ui` (YAML-Anker, wie `ui-late`). Urteil und Zusammenfassung warten auf ihn (`needs`). Ein grüner Ersatz
  zählt wie jede Gruppe, ein roter hält das Urteil rot, auch gegen ein älteres Grün.
- **Eigene Artefakte**: `ui-out-<Gruppe>-replacement-attempt-<n>`, `ui-results-<Gruppe>-replacement` und
  `ui-flaky-<Gruppe>-replacement-attempt-<n>`. Urteil und Zusammenfassung lesen sie mit (`ui_evidence.kept_log`).
- **Mac-Reihe**: Zwischen GitHubs Abbruch und dem Ersatz wartet der Lauf für `mac_queue.py` weiter auf Macs. So nimmt
  kein späterer voller Lauf den Mac, den der Ersatz braucht. Der Ersatz braucht höchstens die Macs, die die verlorenen
  Gruppen bekommen hätten (höchstens vier Gruppen zugleich, ohne Deckel, E30-32).
- **Neustart danach** (`requeue_no_runner.py`): Ein Job ohne Mac, dessen Gruppe im selben Lauf einen Ersatz mit
  begonnenem Schritt hat, ist erledigt. Sind alle erledigt, gibt es keinen Neustart (`NO_REQUEUE … replaced in this
  run`). Ein Ersatz zählt als einer der sechs automatischen Starts, in welchem Versuch er auch lief. Der Wächter selbst sperrt keinen Neustart; er liest nur, und sein Schritt gilt für `earlier_attempts.py`
  als Technik.
- **Grenzen**: Der Wächter schaut höchstens 72 Minuten (GitHubs längste gesehene Wartezeit bis „not acquired“: 70,6
  Minuten, 46724749468). Er liest höchstens 100-mal (rund einmal je Minute, dazu die Anmerkungen verlorener Gruppen)
  und hört auf, wenn weniger als 500 Abfragen der Stunde übrig sind; die Pläne und Urteile anderer Läufe behalten ihre.
  Nach drei Fehlern hintereinander, ohne übrige Abfragen oder bei einer Matrix, die er nicht Byte für Byte
  wiederfindet: kein Ersatz und eine Warnung `UI_REPLACE_UNCHECKED`. Am Zeitlimit ebenso, außer eine Gruppe ist schon
  verloren: Dann ersetzt er die bis dahin verlorenen Gruppen (eine Welle) und nennt die noch wartenden, ohne sie zu
  ersetzen (Zweitprüfung Z28, K5). Der Wächter wird nie selbst rot.
- **Auch bei schon rotem Urteil** (Grenze, Zweitprüfung Z28, M1; Befund Z99): Der Wächter fragt nicht, ob das Urteil
  ohnehin rot wird („UI known red“, Linux-Kerntests erst nach dem Planen rot). Er ersetzt dann wie sonst, so wie dort
  auch die übrigen Gruppen weiterlaufen: Ihr Grün kann ein späterer Lauf mit derselben App und denselben Tests
  übernehmen. Das kostet im seltenen Fall „rot und ohne Mac“ eine Gruppenlaufzeit; ein neuer Push bricht den Lauf ab.
- **Schalter**: Die Repository-Variable `UI_REPLACE_LOST` mit dem Wert `off` (Settings > Secrets and variables >
  Actions > Variables) schaltet den Ersatz ab; dann gilt nur der alte Weg. Gedacht für den Fall, dass der erste echte
  Ersatz danebengeht. Er wirkt auf jeden Wächter, der danach startet; ein Wächter, der schon läuft, ersetzt noch
  (`ui-replace` liest den Schalter nicht; Zweitprüfung Z28, K8).
- **Preis**: Der Lauf zeigt rot (der Job ohne Mac bleibt „cancelled“), auch wenn „UI verdict (full)“ grün ist; das
  Merge-Tor ist allein das Urteil. „Re-run failed jobs“ von Hand lässt die ersetzte Gruppe ein zweites Mal laufen (es
  nimmt jeden abgebrochenen Job); besser einzelne Jobs neu starten (auch das nimmt die Jobs mit, die von ihm abhängen:
  „UI build“ neu gestartet startet alle Gruppen neu). Dasselbe tut ein Neustart durch `ui-requeue.yml` wegen eines
  anderen Jobs ohne Mac (etwa core-macos); seine Zeile nennt diese Gruppen („also again …“). Das kostet die Minuten der
  Gruppe noch einmal, und ein Rot dort hält das Urteil rot, auch gegen das Grün des Ersatzes (Befund Z99).
- **Ab wann**: Die Jobs in `ui.yml` wirken im Lauf jedes Pull Requests, dessen Merge-Stand sie enthält. Die neue
  Neustart-Regel wirkt erst ab main (wie oben).

**Gezählt und sichtbar**: Der Wächter schreibt genau eine Zeile ins Log und in seine Zusammenfassung:
`UI_LOST_REPLACED <Gruppen> run <id> attempt <n>: …` (ersetzt; dazu eine Warnung), `UI_LOST_NONE …` (keine Gruppe
verloren), `UI_REPLACE_UNCHECKED …` (nicht zu Ende geprüft, kein Ersatz; Warnung) oder `UI_REPLACE_PROOF …`
(Mac-Beweis; Warnung). Zählen (im Klon; eine Zeile je Lauf mit Ersatz seit dem Datum):

```sh
gh api "repos/{owner}/{repo}/actions/workflows/ui.yml/runs?event=pull_request&created=>=2026-12-02&per_page=100" \
  --paginate --jq '.workflow_runs[].id' | while read -r run; do
  gh api "repos/{owner}/{repo}/actions/runs/$run/jobs?filter=all&per_page=100" \
    --jq '.jobs[] | select(.name == "UI groups without a Mac (replace once, Z28)") | .id' | while read -r job; do
    gh api "repos/{owner}/{repo}/check-runs/$job/annotations" --jq '.[].message | select(startswith("UI_LOST_REPLACED"))'
  done
done
```

**Mac-Beweis** (`CLAUDE.md` Regel 8): ein Lauf von Hand auf dem Zweig des Pull Requests,
`gh workflow run ui.yml --ref <Zweig> -f groups=contrast -f quick=true -f replace_proof=contrast`. Dann startet der Job
`ui` nicht, und der Wächter gibt contrast an `ui-replace`, als hätte GitHub der Gruppe keinen Mac gegeben (nach je einer
Abfrage der Jobs und einer Anmerkung, damit auch die Rechte gezeigt sind). Das zählt nie als echter Verlust
(`UI_REPLACE_PROOF`). Kosten: UI-Build und contrast, rund 29 Mac-Minuten; core-macos läuft im schnellen Lauf nicht.
„UI verdict (quick)“ bleibt rot, weil die anderen Gruppen nicht liefen; seine Tabelle zeigt contrast grün „here“ aus dem
Ersatz. Ohne die Eingabe `replace_proof` ändert sich an keinem Lauf etwas.

## Wie GitHub die Macs vergibt (A186, A187, Fuchs 23.12.2026, 04:46: „Ein richtig guter Test in git.“)

Gemessen an allen 2.190 Anfragen vom 13.11. bis 23.12.2026, bei denen nicht unsere eigene Fünfer-Grenze bremste:

- GitHub sieht genau dreimal nach einem Mac: sofort, nach 5 und nach 10 Minuten. Nach 15 Minuten bricht es den Job ab.
- Wer wartet, hat keinen Platz in einer Schlange: Oft bekommt eine spätere Anfrage vor der älteren einen Mac. Eine Abfrage „ist ein Mac frei?“ gibt es nicht.
- Knappheit kommt in Phasen von mehreren Stunden, vor allem werktags zwischen 13 und 22 Uhr deutscher Zeit. Von 4 bis 10 Uhr und am Wochenende gibt es
  fast immer Macs. An Knappheitstagen ging jede zweite Anfrage sofort durch.
- Nie im Minutentakt neu anfragen: GitHubs Bedingungen für Actions verbieten eine Last ohne Verhältnis zum Nutzen, bis zur Sperre des Kontos.
- Es ist ein Losverfahren: Fand ein Blick nichts, findet einer in den nächsten 10 Sekunden in 3 bis 9 von 100 Fällen einen Mac, einer 1,5 bis 2,5 Minuten
  später in 21, einer 3,5 bis 5 Minuten später in 28 (1.076 Anfragen vom 1. bis 23.12.2026). Eine zweite Anfrage gehört also zwischen die Blicke der ersten.

`.github/scripts/mac_waits.py` spielt damit durch, wie ein kurzer Lauf (A184) am besten zu seinen Macs kommt. Es lernt die Phasen aus der Aufzeichnung
(`tests/fixtures/mac_waits.json`, nur Zeiten) und fragt GitHub dafür nichts. An 213 echten Startzeiten aus Knappheitstagen:

| Plan | 9 von 10 Läufen fertig nach | Anfragen je Lauf |
|---|---|---|
| wie heute: Bau, dann je Testteil ein eigener Mac | 59 min | 3,5 |
| Mac behalten: Der Mac, der baut, testet weiter | 50 min | 3,3 |
| dazu nur ein weiterer Mac, jeder nimmt den längsten offenen Teil, zweite Anfrage nach 6 Minuten (Plan für A186) | 43 min | 2,5 |
| dasselbe, aber versetzt: weitere Anfragen nach 2,5, 10,5 und 13 Minuten, solange ein Mac fehlt (A248, seit 28.12.2026) | 39 min | 2,9 |
| alles auf einem Mac | 66 min | 1,2 |

Das Modell ist etwas zu günstig: An Knappheitstagen sagt es 53 % „sofort ein Mac“ voraus, in echt waren es 48 %. Die Pläne rechnen alle mit denselben Phasen,
ihr Abstand ist darum verlässlicher als die einzelne Zahl. Kein Ablauf nutzt das Skript, es ist nie ein Tor.

- Vor jeder Änderung, wie ein Lauf seine Macs anfragt: `mac_waits.py best`. Der Test `test_it_is_the_best_plan_we_may_use` wird rot, sobald ein anderer Plan besser ist.
- Für den Morgenbericht: `mac_waits.py day 1`. Der Film steht dort in einer eigenen Zeile.
- Neue Zeiten dazu: `mac_waits.py record <von> <bis> <Datei> <alte Aufzeichnung>`; es lernt die Phasen gleich neu.

### Zweite Anfrage für das Hochladen (A209, Fuchs 24.12.2026, 00:41: „wir müssen den Github mac Runner Algorithmus knacken“)

Seit dem 28.12.2026 ist das die Reserve: Meist signiert und lädt Linux hoch, und niemand fragt einen Mac an („Ein Mac reicht“, unten).

Der Hochlade-Job (`release`) wartete an 18 Builds seit 16.12.2026 im Mittel 11 Minuten auf seinen Mac, bis zu 72. Seitdem fragt der TestFlight-Lauf
2,5 Minuten nach der ersten Anfrage ein zweites Mal (`release-more`, `upload_mac.py`; `release-again`), wenn die erste noch keinen Mac hat. GitHub sieht so
alle 2,5 statt alle 5 Minuten nach; gerechnet mit 19 % je Blick sind das nach 15 Minuten 72 statt 47 % (etwas zu günstig, die Blicke hängen zusammen).

- Beide Jobs haben dieselben Schritte (YAML-Alias), dieselben Tore und dieselbe Umgebung. Es lädt immer nur einer hoch: der Mac, der in diesem
  Versuch zuerst begonnen hat (`upload_mac.py mine`, aus GitHubs Liste der Jobs; in derselben Sekunde die erste Anfrage). Gefragt wird vor dem Archiv und noch
  einmal danach, vor den letzten Toren und dem Schlüssel. Der andere endet nach Sekunden, grün. Ohne Antwort von GitHub ist der Schritt rot, nie wird auf Verdacht hochgeladen.
- Ein rotes Archiv holt der andere Mac nicht nach, und hat ein Mac dieses Laufs schon hochgeladen (in irgendeinem Versuch), hält der Schritt auf.
- Ein Artefaktname taugt als Sperre nicht: GitHub nimmt denselben Namen in einem Lauf zweimal an (Nachweis 24.12.2026, gefunden in der Zweitprüfung).
- Die Versions-Markierung folgt dem Mac, der hochgeladen hat (`tag`).
- Lädt keiner der beiden hoch, obwohl alle Tore grün sind und nichts anderes rot ist, wird der Job „Upload missing“ (`uploaded`) rot. Ohne ihn
  sähe so ein Lauf grün aus. Dann den Job „UI gate“ neu starten.
- Kommt der eine nie zu einem Mac, während der andere hochlädt, sieht der Lauf bei GitHub rot aus, obwohl der Build oben ist. Er wird nicht neu gestartet;
  es gilt der grüne Schritt „Upload to TestFlight“ samt Markierung `build-<Nummer>`. Die Kennzahl zählt ihn als grün. Fehlte nur dem Job mit der Markierung
  ein Runner, startet `ui-requeue.yml` nur ihn neu.
- Der Taktgeber bricht für die überzählige Anfrage keinen Nachtlauf ab, sobald einer der zwei seinen Mac hat. Die Schlange der vollen Läufe (`mac_queue.py`)
  zählt sie noch als Warten, höchstens 12 Minuten länger (Befund Z527).
- Bekommen beide keinen, startet `ui-requeue.yml` den Lauf ab dem UI-Tor neu (`actions/jobs/<id>/rerun`), damit der Abstand der zwei Anfragen bleibt.
  „Re-run failed jobs“ ließe die Wartezeit dazwischen aus. Höchstens 6-mal wie bisher.

### Unsere fünf Mac-Plätze (A211, Befund Z528, 24.12.2026; Fuchs: „Der Github mac Runner Algorithmus ist noch nciht zu Ende geknackt“)

Gemessen an 420 Anfragen vom 22. bis 24.12.2026: GitHub zählt auch eine WARTENDE Anfrage als einen der fünf Macs des Kontos. Unter fünf unterwegs
bekommt jede zweite Anfrage binnen 11,5 Minuten einen Mac; von 121 Anfragen mit fünf und mehr vor sich bekamen ihn 4 sofort, und für die anderen beginnen
GitHubs 15 Minuten nicht einmal. 74 von 194 Anfragen eines Builds, eines vollen Laufs oder von CI standen so hinter fünf eigenen, 64 davon nur wegen
Läufen, die warten können: in 62 Fällen war ein kurzer Mac-Lauf unter den fünf, in 44 der Stresslauf, in 16 die Nachtprüfung.

- **Wer warten kann, fragt erst, wenn Platz ist** (`mac_places.py`): Kein Build und kein voller Lauf wartet auf einen Mac, und mit den eigenen Macs sind
  höchstens fünf unterwegs, wartende mitgezählt. Für das Hochladen eines laufenden Builds bleibt ein Platz frei.
- **Kurze Mac-Läufe** (`mac-proof.yml`): Der Linux-Job „Mac place“ wartet davor, der Reihe nach, der ältere zuerst. Nach höchstens drei Stunden geht es
  ohne Platz weiter, mit Warnung. Das Warten wird nie rot. Niemand muss mehr von Hand auf einen Build achten.
  Eine Film-Probe (Modus `filmbox`) prüft er vorher zwei Sekunden lang auf Linux (`test_film_box.py`, bei `landen` auch `test_landen.py`):
  Fehlt der kleinen Film-App ein Name der großen, wird er rot und fragt nach keinem Mac. Von vier roten Läufen Ende Dezember 2026 hätte das
  drei abgefangen, jeder hielt einen Mac 9 bis 13 Minuten. Mit `waits=true` entfällt die Prüfung, weil der fertige Stand erst danach kommt.
  Bekommt die Probe keinen Mac, beginnt ihr erlaubter Ersatz wieder bei „Mac place“. Würde das einen weiteren bestandenen
  Job wiederholen, bleibt der Ersatz aus. Bei alten Proben ohne diesen Vorgänger prüft der Wächter den Platz vor der Anfrage selbst.
  Sind weniger als 500 API-Aufrufe übrig, fragt die Platzprüfung frühestens ab dem von GitHub gemeldeten
  Rücksetzzeitpunkt erneut ab. Die Grenze von 1.200 Aufrufen für den ganzen Wartejob bleibt bestehen.
- **Nachtläufe** (`conductor.py`, `Slot.macs`): `CONDUCTOR_HOLD … (A211)`, bis die Macs des Laufs in die fünf passen, spätestens 30 Minuten vor dem Ende
  seines Fensters startet er trotzdem. Wartet danach ein Build oder ein Pull Request drei Minuten auf einen Mac, weicht er wie bisher (E30-22, E30-121).
- **Noch nicht dabei:** die weiteren Anfragen der vollen Läufe (`ui.yml`; jede Änderung dort startet alle UI-Gruppen neu) und Modelltests aus
  dem Research-Repo.

### Mehrere Pull Requests, ein Ergebnis für den Build (24.12.2026)

So kamen #233 und #242 für Build 117 in einem Zug nach main, und der Build brauchte nur noch den Mac zum Hochladen (28 Minuten vom Start bis TestFlight):

1. Der letzte PR der Reihe nimmt main und den fertigen Kopf jedes PRs davor in seinen Zweig, löst die Konflikte und prüft auf Linux.
2. Alle gehen auf „Ready“. Der volle Lauf des letzten prüft den gemeinsamen Stand. Am Kopf eines enthaltenen PRs ändert sich danach nichts mehr; sonst
   holt der letzte ihn neu herein und läuft noch einmal.
3. Zusammengeführt wird der Reihe nach, jeder mit eigenem grünem „UI verdict (full)“, der letzte ohne neuen Commit. `git rev-parse origin/main^{tree}`
   ist dann gleich dem Baum des geprüften Kopfes.
4. `ui_evidence.py plan` nennt beide Gruppen „reuse“: Der kleine TestFlight-Lauf übernimmt das Ergebnis.

Seit 24.12.2026, 18:20 deutscher Zeit, ist das der normale Weg zu einem Build für Fuchs (A221): zwei bis drei fertige PRs in einem Zug, und nur der letzte
geht auf „Ready“. Enthält er die anderen ganz, wird nur er zusammengeführt; die übrigen werden geschlossen, mit dem Beleg, dass ihr Kopf in seinem
enthalten ist. So kamen #248, #251 und #252 mit #254 in Build 120. Ist „UI verdict (full)“ grün, folgen Zusammenführen und TestFlight-Start in einem
Zug mit `zug.sh` (Projektlaufwerk, `sortly-review/bau-strecke/tools/`): Es prüft den vollen Kopf-Commit, die fünf Pflichtprüfungen und danach den Baum
von `main`. Seit 28.12.2026 hält es auch an, wenn in einem CI-Lauf des Pull Requests eine Zeitgrenze riss (nächster Abschnitt). Auf „Ready“ stellt
`bereit.sh` (dort): erst, wenn der Rauchtest des letzten Pushs in der Liste der Läufe steht. Sonst entsteht er nach dem vollen Lauf, und GitHub lehnt
den Merge trotz grünem Urteil ab (Z364: #199 und #276).

Gemessen an 12 Builds bis 24.12.2026: vom Start des vollen Laufs bis hochgeladen im Median 108 Minuten, 9 von 10 unter 152. GitHubs Mac-Vergabe ist nur
rund ein Viertel davon. Je Testgruppe kostet allein der Start des Simulators rund 6 Minuten (Läufe 51502963510, 51606529012, 51634982571).

### Gerissene Zeitgrenzen vor dem Zusammenführen (Z696, 28.12.2026)

Die Zeitgrenzen des Lasttests sind vor dem Merge nirgends hart (E30-27): CI meldet sie auf einem Pull Request nur, die Prüfung bleibt grün. Bei #277
rissen vier CI-Läufe dieselbe Grenze, niemand sah es, und Build 128 wurde daran rot (Z695). Der letzte Lauf vor dem Merge hielt sie sogar, mit 8,7 von
10 s auf einem schnellen Rechner: Nur auf den Kopf zu sehen hätte nicht gereicht. Bei #281 riss sie nur ein Lauf, den ein neuer Push nach seinem
Lasttest abgebrochen hatte (52229036441, 14,8 s); der Kopf hielt mit 9,8 s, und CI auf `main` wurde nach dem Merge rot (52236586392).

- **Vor dem Merge:** `zug.sh` liest jeden CI-Lauf des Pull Requests, auch abgebrochene und jeden Versuch. Riss in einem davon eine Grenze, nennt es sie
  und hält an. Weiter geht es nur mit `--grenze="Zahl: Grund"`, nachdem jemand mit früheren Läufen verglichen hat (E30-183). Wer von Hand oder mit
  GitHubs automatischem Merge zusammenführt, sieht selbst nach: In keinem CI-Lauf des Pull Requests darf der Schritt „Time limit exceeded in this part“
  gelaufen sein (Jobs „Core tests, … (Linux)“, seit #286; sonst ist er übersprungen).
- **Auf dem Pull Request:** Die Pflichtprüfung „Core tests (Linux)“ von CI trägt jede gerissene Grenze ihres Laufs als Warnung, und sie steht oben in der
  Zusammenfassung (`owner_gate.py held`). In einem abgebrochenen Lauf steht sie nur am Teil selbst.
- **Vor dem Build von Fuchs:** Eine gerissene Grenze in irgendeinem Lauf des Zweigs heißt, dass der Build auf CI von `main` wartet, statt den Lasttest
  des Pull Requests zu übernehmen (A190); seit #286 auch dann, wenn ein neuer Push den Lauf abgebrochen hat.
- **Unabhängig vom Rechner:** Der Lasttest vergleicht den längsten Stillstand beim Aufholen mit der Rechnung ohne die Zeile aus Z122, gemessen im selben
  Lauf (`LoadTests+CatchUp.swift`). Über 45 % gilt wie eine gerissene Zeitgrenze: auf dem Pull Request gemeldet, sonst hart. Gemessen vom 11. bis
  28.12.2026: ohne den Fehler 28 bis 38 % (142 CI-Läufe und 37 Nachtläufe, Linux und Mac), mit ihm 49 bis 55 %. Die 10 s hielten auch mit dem Fehler
  manchmal: 8,7 und 9,8 s, auf `main` einmal genau 10,0 s (52240064962).
- **Wie oft das vorkommt:** In 231 fertigen CI-Läufen von Pull Requests seit dem 17.12.2026 riss neunmal eine Grenze: siebenmal Z695, je einmal knapp
  „labels later“ (11,0 von 10 s) und `TravelCount.make` (2,02 von 2 s). Dazu Z695 in zwei abgebrochenen.

## Gleiches nicht doppelt prüfen (A75, Befund Z30, 1.12.2026)

Gemessen vom 27.11. bis 1.12.2026 (rund 4 Tage, an den echten Läufen; Skript und Zahlen im Pull Request): Der
Mac-Job von CI lief nach 12 von 20 Merges auf `main` noch einmal für genau den Inhalt, den der volle Lauf des Pull
Requests schon grün getestet hatte (352 von 569 Mac-Minuten). „Core and app tests hard (macOS)“ lief in 11 von 66
Läufen für eine App und Kerntests, die schon grün getestet waren (296 von 1.586 Mac-Minuten). Seitdem gilt, wie bei
den UI-Gruppen seit 18.11.: Was für genau diesen Inhalt grün ist und nirgends rot, läuft nicht noch einmal.

- **Kerntests übernehmen** (`ui_evidence.py plan` und `gate --core`, `ui_groups.core_fingerprint`): Der Job „Core
  and app tests hard (macOS)“ trägt wie die UI-Gruppen seine Fingerabdrücke im Namen, „Core and app tests hard
  (macOS) [core app <App> tests <Tests>]“. Zum Test-Fingerabdruck gehören die
  Unit-Tests der App (`App/AlbumistTests/**`), die Dateien außerhalb der App, die sie lesen (heute keine), und alles,
  worüber jede UI-Gruppe läuft (Workflows und Skripte, oben); die Kerntests (`Tests/**`) nicht mehr, seit sie nur noch
  auf Linux laufen (A176, 22.12.2026): Ändert ein Pull Request nur Kerntests, übernimmt er das Grün dieses Jobs. Hat ein früherer voller Lauf genau diesen Schlüssel grün getestet
  (jeder Testschritt grün, `ui_evidence.CORE_TEST_STEPS`) und gibt es für ihn kein Rot, startet der Job nicht; das
  Urteil prüft dieses Grün noch einmal. Ein Rot wird nie übernommen: dann läuft der Job, und sein eigenes Ergebnis
  zählt, über alle Versuche des Laufs (`earlier_attempts.py`). Ein Hänger bis zum Zeitlimit des Jobs (120 Minuten seit
  E30-215, 115 seit Z590, 65 seit Z185, vorher 50; `ui_evidence.core_time_limit`, seit Z590 nennt der Job seine Grenze selbst als Schritt) ist ein Rot, auch wenn GitHub ihn als „cancelled“ meldet
  (Job 141422545063). Was nur die Kerntests lesen (`docs/PRIVACY.md`
  für `PromiseWordingTests`, die Quelltexte der UI-Tests für die Quelltext-Tests), gehört nicht zum Schlüssel: Diese
  Tests laufen für jeden Commit auch auf Linux („Core tests (Linux)“, jedes Urteil am Merge-Tor verlangt sie grün), und der
  TestFlight-Lauf lässt alle Kerntests für den hochgeladenen Commit auf dem Mac laufen. Belegt an der Messung: Zwei
  der 11 Läufe waren in Wirklichkeit rot. Einer an einem Kerntest, der im selben Lauf auch auf Linux rot war (Lauf
  46373823523, das Urteil wäre trotzdem rot), einer an einer Zeitgrenze, die auf dem ausgelasteten Mac wackelte
  (`blockingWorkIsBounded`, Lauf 46341539415). So ein Wackeln zeigt sich seitdem erst im nächsten Lauf mit anderem
  Schlüssel oder im TestFlight-Lauf, nicht in jeder Wiederholung desselben Inhalts.
- **CI auf `main` nur, wenn nötig** (`changes.py`): Nach einem Merge startet der Mac-Job von CI („iOS build and
  tests (macOS)“) auf `main` nicht, wenn der volle UI-Lauf des Pull Requests einen Merge-Commit mit genau demselben
  Inhalt (Git-Baum) grün getestet hat und sein Urteil dabei die Mac-Jobs geprüft hat (seine Schritte „macOS core
  tests with hard time limits“ und „UI groups green for this app and test code“ grün, im neuesten Versuch). Seit
  27.11. testet der volle Lauf alles, was dieser Job testet (`ReadyPullRequestTests`). Nicht gezählt werden ein
  Doku-Lauf (kein Mac lief, sein Grün stützt sich auf den Stand davor), ein Entwurf (Rauchtest), ein Lauf aus einem
  Fork und ein Pull Request, der nicht nach `main` ging. Es zählt nur der neueste volle Lauf des PR-Kopfs: Ist er rot,
  läuft der Job, auch wenn ein früherer grün war. Ändert der Merge `ci.yml`, läuft der Job immer (der volle Lauf
  prüfte den Inhalt, nicht den neuen Job). Für die Suche nach dem Pull Request darf „What changed“ Pull Requests
  lesen (`pull-requests: read`, über `testflight.yml` und `ci.yml` weitergereicht). Änderte sich `main` zwischen dem Lauf und dem Merge
  („Require branches to be up to date“ ist aus), ist der Inhalt ein anderer, und der Job läuft wie bisher. So ein
  Commit gilt für den nächsten Push als getestet: Ein Doku-Merge danach wird mit ihm verglichen, nicht mit einem
  älteren. Ist die API nicht lesbar, läuft der Job.
  **Auch nach reiner Doku-Differenz** (P2, E30-33 (2), Fuchs 2.12.2026): Unterscheidet sich `main` vom getesteten
  Merge-Commit nur in Dateien unter `docs/` und in `.md`-Dateien der obersten Ebene, und liest keine dieser Dateien ein
  Test auf dem Mac (`ui_groups.core_reads`: die App-Tests und die Paket-Tests mit Plattform-Bedingung), gilt das als
  derselbe Inhalt (Zeile `CHANGES … only in documentation no test on the Mac reads`). Anlass: Nach PR #74 lief der
  Mac-Job 47 Min. ohne neuen Prüfinhalt, weil während des vollen Laufs drei Doku-PRs gemergt wurden (`CLAUDE.md`,
  `docs/DECISIONS.md`, `docs/TESTFLIGHT.md`); seit 27.11. 2 von 23 Mac-Läufen auf `main`, 86 Mac-Minuten. Doku, die
  Paket-Tests ohne Plattform-Bedingung lesen (etwa `docs/PRIVACY.md` für `PromiseWordingTests`), testet „Core tests
  (Linux)“ in jedem CI-Lauf. Jede andere Datei, eine Datei nur auf einer Seite, eine `.md` unterhalb der obersten
  Ebene, ein gekürzter Baum der API oder eine nicht lesbare Testliste: Der Job läuft. Getestet an den echten Läufen
  von #74 (übersprungen) und #49 (nur `CLAUDE.md` anders, übersprungen) und an abgeleiteten roten Fällen
  (`test_changes.py`). Dafür liest der Job jede Testdatei. Sein Checkout hat keine Dateiinhalte, darum holt er sie zuerst
  zusammen (`GitTree.prefetch`; Befund Z548, 24.12.2026: einzeln geholt brauchte er 130 bis 315 statt 15 Sekunden).
  **Grenzen:** Ein Release-Tag (`release.yml`, `ci_gate.py`, bisher nie benutzt) verlangt den Mac-Job auf genau dem
  Commit. Dafür zählt nur die CI eines Pushs oder Handstarts. Ein Pull Request prüft den Test-Merge, obwohl GitHub den
  Kopf-Commit nennt. Sein Rot oder eine Wiederholung sperrt weiterhin. Fehlt der Nachweis, CI von Hand auf dem Commit starten.
  **Was dabei wegfällt** (Zweitprüfung 1.12.2026, an den echten Läufen nachgerechnet): Weil 6 der 12 Merges oben
  `ci.yml` änderten, entfallen in der Messzeit nur 6 Läufe, rund 168 statt 352 Mac-Minuten (etwa 40 am Tag; mehr, sobald
  sich `ci.yml` seltener ändert); von 23 CI-Läufen auf `main` seit 27.11. 9 statt 15. Der einzige rote Mac-Job auf
  `main` in dieser Zeit (Lauf 46505258952, `ScreenImageTests` mainScreens en-light-375, ein Wackler auf einem Inhalt,
  den der volle Lauf von PR #53 grün getestet hatte, Lauf 46487845723) wäre trotzdem gelaufen, denn #53 änderte
  `ci.yml`. Wackelt ein Test nach einem Merge ohne `ci.yml`, erscheint das nicht mehr als „Rot auf main“, sondern im
  nächtlichen Mac-Job (`nightly.yml`: sauberer Build und alle App-Tests auf `main`, jede Nacht) oder in einem späteren
  Lauf mit anderem Inhalt; der Wackler wird gezählt und repariert (Befund Z34). So entschieden vom Koordinator am
  1.12.2026; zurück auf den alten Stand geht es mit einem kleinen PR (`MAIN_SKIP_WORKFLOW` in `changes.py`).
- **Texte-Export** (E30-33 (3), Fuchs 2.12.2026): Der Mac-Job von CI exportiert die Texte für Übersetzungen
  (`xcodebuild -exportLocalizations`, Englisch) nur noch im Tagesbuild (kleines Tor; seit E30-121, 23.12.2026, nicht mehr
  mit den anderen Toren, wo er 2,7 bis 4,2 Minuten des Builds kostete) und in einem CI-Lauf
  von Hand, nicht mehr auf `main`, in Entwürfen oder Pull Requests. Kein Test und kein Skript liest ihn; vorher kostete
  er in jedem dieser Läufe rund 5,6 Mac-Minuten (vom 30.11. bis 2.12. 18 Exporte, 100 Mac-Minuten). **Texte-Stränge
  holen den Export aus dem Tagesbuild:** Lauf „TestFlight daily build …“, Job „Tests / iOS build and tests (macOS, TestFlight)“,
  Schritt „Export strings for translation“. Er schreibt die Datei als Zeilen `XLIFF <base64>` ins Job-Log
  (`gh api repos/<owner>/<repo>/actions/jobs/<job>/logs`, dann `sed -n 's/^[^ ]* XLIFF //p' | tr -d '\n' | base64 -d`)
  und als Artefakt `localizations` (7 Tage; im Cloud-Container sperrt der Proxy Artefakte, das Log geht). Brauchen sie
  ihn früher: CI von Hand auf dem Zweig starten (Actions > CI > Run workflow), das kostet einen Mac-Job. Solange das kleine
  Tor gilt (A184), hat der Tagesbuild keinen Mac-Job von CI und damit keinen Export: Dann bleibt nur CI von Hand.
- **Nachtlauf von Hand** (A72): `ui.yml` und `ui-stress.yml` haben die Eingabe `night`. `gh workflow run ui.yml -f night=true` läuft
  wie der nächtliche Zeitplan: nur `large-library`, Urteil „UI verdict (night)“, ohne „Core and app tests hard
  (macOS)“, nie schnell; mit dem kleinen Tor (A184) alle Gruppen und „Core and app tests hard (macOS)“. So kann ein Taktgeber den Nachtlauf pünktlich starten, statt auf GitHubs Zeitplan zu warten,
  der Stunden zu spät kam (Z29).
- **Der Mac-Teil von CI startet im TestFlight-Lauf neben den Linux-Tests** (E30-121, 23.12.2026; Job `ios-release`,
  dieselben Schritte wie `ios`). Vorher wartete er dort 13,1 bis 18,1 Minuten auf Tests, die auf `main` schon grün waren
  (Läufe 50925747529, 51078660110, 50563516933). Ist einer rot oder abgebrochen, lädt der Lauf wie bisher nichts hoch: Das
  UI-Tor und der Upload verlangen den ganzen aufgerufenen Ablauf „Tests“ grün (`test_workflows.py`,
  `test_a_red_or_stopped_linux_test_beside_a_green_mac_job_stops_the_upload`).

## Nachtlauf: Tempo und langsame Bedienungstests (A176, 22.12.2026)

`nightly.yml` hat dafür einen eigenen Mac-Job, „Speed and slow UI tests (macOS)“, und einen kurzen Linux-Job, „Speed against its own
average“ (`speed.py`):

- **Tempo**: `PerformanceUITests` misst App-Start (Median aus fünf), Blättern (nur unter dem Hänger-Wächter) und eine ganze Analyse der
  Demo-Mediathek. Die Tests nehmen die Zeit selbst und schreiben sie ins Log (`UI_PERF`). Bis A176 liefen sie in jedem vollen Lauf (6,5
  Mac-Minuten) und konnten nicht rot werden: App-Start und Blättern hatten seit mindestens dem 16.11. gar keinen Wert (XCTest schrieb
  keinen, 78 volle Läufe vom 5. bis 22.12. ohne einen), und die Analyse verglich niemand.
- **Grenze**: rot, wenn ein Wert fehlt oder über dem Faktor mal dem Median der letzten 14 Nächte auf `main` liegt (gleiches Xcode, iOS und
  Gerät; Analyse 1,6, App-Start 2,0; unter sieben Nächten nur gemeldet). Die Analyse lag in 78 Läufen nie über dem 1,41-Fachen des Medians
  der 14 davor. Das zeigt einen Trend im Simulator, nie das Tempo eines iPhones. Zum Median zählen nur Nächte, deren Tempo-Urteil grün
  war: Mit den roten wäre doppelt so langsam nach sieben Nächten das Übliche und von selbst grün. Ist ein langsamerer Wert gewollt, kommt
  die Nummer des letzten roten Laufs mit dem Grund in `speed.COUNT_FROM`; dann melden sieben Nächte nur und bilden den neuen Mittelwert.
  Ein grünes Urteil gilt nie für einen späteren Messversuch. Es nennt den gelesenen Messjob als `SPEED_JOB`.
  Kommen mehrere Messjobs infrage und fehlt die eindeutige Zuordnung, scheitert der Vergleich.
  Das Skript geht zurück, bis es 14 passende Werte je Messgröße hat, höchstens 60 Tage: Nach einem neuen Xcode passt keine ältere Nacht.
  Widersprüchliche Seiten oder ein erschöpftes Abrufbudget machen die Prüfung rot.
- **Langsame Bedienungstests**: „100 Prozent nur einmal“ (Show test1, 7,7 Minuten: zwei gebremste volle Analysen) und das Halten der
  Versionszeile (Show test5, 1 Minute). Beide verließen den vollen Lauf erst, als eingebaute Fehler zeigten, dass Linux dieselben fängt
  (`docs/TEST_PLAN.md`, „A176“).
- **Dauer**: 34 Minuten auf einem Mac (Bau 9,0, Tempo 13,5, langsame Tests 10,7; Lauf 51186967641). Bekommt der Job keinen Mac, wird er
  neu gestartet wie die anderen Mac-Jobs der Nacht; das rote Tempo-Urteil ohne Werte hält das nicht auf.
- Auf einem Zweig: `gh workflow run nightly.yml --ref <Zweig> -f only_speed=true` (ein Mac).
- **Nur die Kerntests auf einem Mac** (Z589, 25.12.2026): `-f only_core=true` baut den Kern mit seinen Tests und lässt Kern-, Stress- und
  Lasttests laufen, ohne die App. Gedacht für Zweige, die etwas ändern, das nur auf Apples Systemen anders baut (`Locked`, `#if os(macOS)`).
  Dieser Kernlauf prüft das festgelegte Xcode und braucht weder die iOS-Laufzeit noch XcodeGen, das App-Projekt oder einen Simulator.
- **Acht Kerntests auf einmal** (Z589, 25.12.2026): Ohne Grenze beginnen alle 1.278 Tests der Analyse zugleich. Eine Analyse von 104 Fotos
  dauerte so auf dem Mac 350 s, mit acht Tests auf einmal 9 s. Der Nachtlauf auf dem Mac setzt darum
  `SWT_EXPERIMENTAL_MAXIMUM_PARALLELIZATION_WIDTH=8`. Schneller fertig ist er damit nicht: rund 23 Minuten für alle Kerntests.
  Der Mac-Job von `ci.yml` (Entwürfe, `main`, Builds für Tester) macht es seit Z590 (28.12.2026) genauso, Linux seit Z700 (am selben Tag).

## Nachtläufe pünktlich (A72, Fuchs 30.11.2026 „Ok“; Befund Z29)

GitHub startete diese Woche jeden Zeitplan dieses Repositorys Stunden zu spät (Startzeit der Läufe vom 24.11. bis
30.11.): den Tagesbuild (03:30 UTC) um 12:01 bis 14:15 UTC, `nightly` (01:00) um 08:08 bis 10:34, den UI-Nachtlauf
(02:10) um 10:11 bis 11:27, die Code-Prüfungen (23:30) um 03:53 bis 07:02 am nächsten Morgen, also 4,4 bis 12,8 Stunden
spät, jeden Tag. Damit belegen die Nachtläufe tagsüber Macs neben den Läufen der Pull Requests.

- **Schritt 1, nur messen** (`conductor.yml`, 1.12.2026 ~07:05 UTC in `main`): ein stündlicher Zeitplan, der nur seine
  Startzeit schreibt. Ergebnis bis 1.12. 18:40 UTC: **kein einziger Lauf**. Am selben Tag startete GitHub den Tagesbuild
  (03:30), den UI-Nachtlauf (02:10) und die TestFlight-Rückmeldungen (06:00) gar nicht, `nightly` (01:00) erst um 16:51
  UTC (Befund Z43). GitHub schreibt selbst, dass Zeitpläne unter Last verspätet und manche verworfen werden. Ein Zeitplan
  taugt also nicht einmal als Taktgeber.
- **Schritt 2, der Taktgeber** (`conductor.yml` „Conductor“, `conductor.py`; 1.12.2026): Die Nachtläufe haben keinen
  Zeitplan mehr. Ein Lauf des Taktgebers schläft bis zum nächsten Termin, startet den Ablauf auf `main`
  (`workflow_dispatch` mit dem Token des Laufs, wie `daily-build.yml` TestFlight startet) und übergibt nach höchstens 290
  Minuten an seinen nächsten Lauf (Eingabe `since`: bis wann er geprüft hat); um diesen bittet er schon zu Beginn, damit
  ein Lauf, der unterwegs stirbt, trotzdem einen Nachfolger hat. Immer nur ein Lauf (Gruppe `conductor`).
  Liegt `since` bei der Übernahme noch in der Zukunft, ist es das geplante Ende. Der Nachfolger prüft dann Abbrüche
  ab Beginn des vorigen Laufs und in jedem Fall die selbst angeforderten Abbrüche. Das ändert keine Startentscheidung.
  Die Termine (UTC, wie die alten cron-Zeilen; `conductor.py` `TIMETABLE`):

  | Zeit (UTC) | Ablauf | Eingaben | Fenster |
  |---|---|---|---|
  | 23:30 | `code-checks.yml` | | 3 h |
  | 00:40 | `ui-stress.yml` | `night`, sonntags 50.000 Fotos / 45 min (nie übernommen), sonst 10.000 / 15 (wartet auf den Härtetest von TestFlight desselben Stands, übernimmt ihn ohne Mac; Z128) | 3 h |
  | 01:00 | `nightly.yml` | | 3 h |
  | 01:10 | `sanitize.yml` (Thread Sanitizer, nur Linux, weicht nie; seit A189, vorher ein Teil von `nightly.yml`) | | 3 h |
  | 01:30 | `codeql.yml` | | 3 h |
  | 02:10 | `ui.yml` | `night` | 3 h |
  | 03:30 | `daily-build.yml` | | 6 h |
  | 07:00 | `kennzahl.yml` (nur Linux, weicht nie) | `days`: donnerstags 7, sonst 1 | 3 h |

  Ein Termin gilt als erledigt, sobald sein Ablauf auf `main` einen Lauf seit dem Termin hat, den ein Zeitplan oder ein
  Ablauf (`github-actions[bot]`) gestartet hat; ein Lauf von Hand zählt nicht. Solange das Fenster offen ist und kein
  solcher Lauf da ist, startet der Taktgeber ihn, auch verspätet. Schließt sich ein Fenster ohne Lauf, wird der Lauf des
  Taktgebers rot (`CONDUCTOR_MISSED`), einmal entlang der Kette; ein Lauf ohne `since` (erster nach dem Merge, Neustart)
  meldet Lücken des Vortags nur als Warnung. Ist die Laufliste nicht lesbar, startet er nur, was seit der letzten Prüfung
  fällig wurde, und sieht nach 5 Minuten wieder nach; ebenso nach einem gescheiterten Start. Nachholen nach einer
  abgerissenen Kette startet einen verspäteten Termin nach dem anderen, 5 Minuten auseinander (5 Macs im Konto). Ein
  Lauf endet nie vor 15 Minuten (kein Lauf Rücken an Rücken, auch wenn `conductor.py` abstürzt). Bricht die Kette doch
  ab, startet sie der nächste Push auf `main` oder der stündliche Zeitplan des Taktgebers neu. **Anhalten:** erst den
  wartenden Lauf der Gruppe abbrechen, dann den laufenden; sicher nur mit Actions > Conductor > Disable workflow.
  Jeder Hop zeigt einen abgebrochenen Lauf: den zu Beginn erbetenen Nachfolger, den die Übergabe ersetzt. **Kosten:** ein Linux-Job rund um die Uhr, im öffentlichen Repository kostenlos; er belegt einen der 20
  gleichzeitigen Jobs, keinen Mac. `asc-feedback.yml` (nur Linux) behält seinen Zeitplan.
  **Nachtläufe weichen PR-Läufen (E30-22, E30-31 (1), Fuchs 2.12.2026):** Wartet ein Mac-Job eines PR-Laufs, startet
  der Taktgeber keinen Nachtlauf (`CONDUCTOR_HOLD`); wartet er 180 s (geschätzt, nicht gemessen), bricht der Taktgeber
  seinen eigenen neuesten Nachtlauf ab (`CONDUCTOR_YIELD`, einen je Durchgang). Abbrechen darf er nur einen Lauf, den er
  selbst gestartet hat (`workflow_dispatch` von `github-actions[bot]` auf `main` eines Nacht-Workflows, vor dem Abbruch
  neu gelesen). Nie einen fremden Lauf, nie einen Lauf von Hand, nie den Tagesbuild oder TestFlight.
  Scheitert schon das Nachlesen, prüft er den Nachtlauf beim nächsten Blick wieder. Bleibt die Antwort auf den
  Abbruch selbst aus, sendet derselbe Taktgeber-Job die Anforderung kein zweites Mal. Ein abgebrochener
  Nachtlauf gilt nicht als erledigt: Er startet in einer Lücke seines Fensters neu, höchstens zweimal; sonst wird der
  Taktgeber rot (`CONDUCTOR_MISSED`, oder `CONDUCTOR_YIELDED`, wenn erst nach dem Fensterende abgebrochen wurde). Ein
  abgebrochener Tagesbuild bleibt wie bisher erledigt; ein abgebrochener Nachtlauf von Thread Sanitizer dagegen
  startet nicht neu und wird am Ende seines Fensters als `CONDUCTOR_MISSED` rot gemeldet (Z450, 23.12.2026). Nach dem Abbruch prüft der Taktgeber die fertigen Jobs und Logs,
  weil GitHub das Log eines laufenden Jobs nicht herausgibt (404): Ein Rot, das vor dem Abbruch feststand, bleibt rot
  (`CONDUCTOR_NIGHT_RED`; für UI-Logs entscheidet `ui_evidence.red_in_log`, für die Kerntests die Swift-Zeilen,
  für Datenrennen die Meldung von Thread Sanitizer), ein verlorenes oder nicht lesbares Log ebenso; alles andere ist kein Ergebnis, nie grün. Solange ein eigener Nachtlauf
  läuft, sieht der Taktgeber alle 5 Minuten nach. Ein Rot in Schritten ohne Zeilen während des Laufs (App-Tests, Thread
  Sanitizer, Builds, CodeQL) bleibt „kein Ergebnis“, auch wenn der Kurzbefund es nach dem Abbruch zitiert (er zählt dabei
  nicht mit, Zweitprüfung M3); ohne fertigen Neustart endet der Termin als `CONDUCTOR_MISSED`.
  **Kein gleicher Härtetest neben TestFlight (Z128, Prüfung C-FND06-03, 9.12.2026; Zweitprüfung M1 und K3):** Der
  nächtliche Härtetest mit 10.000 Fotos ist derselbe Durchgang (Schlüssel `stress-10000-15`), den jeder TestFlight-Lauf
  mit großem und kleinem Tor macht (das schnelle Tor und das Tor `owner` machen keinen; der Taktgeber erkennt sie am
  Laufnamen). Am 7.12. liefen Build 65 (Lauf 47719549258, ab 00:00 UTC) und der Taktgeber-Lauf 47723915218 (ab 00:40)
  mit demselben Schlüssel nebeneinander: 53 Mac-Minuten umsonst. Deshalb liest der Taktgeber die TestFlight-Läufe, die
  genau den heutigen Stand von `main` prüfen (von Hand oder als Tagesbuild), samt ihren Jobs. Kann deren Härtetest noch
  kommen, wartet der Termin (`CONDUCTOR_HOLD … TestFlight run N`, alle 5 Minuten neu geprüft), spätestens bis 30 Minuten
  vor dem Fensterende (`TWIN_MARGIN_MINUTES`; eine fehlende Nacht kostet mehr als ein doppelter Durchgang). Ist dessen
  Härtetest grün zu Ende, startet der Termin, und `ui-stress.yml` übernimmt den grünen Durchgang ohne Mac (am 7.12. wäre
  das um 01:30 gewesen, vor dem Ende des Laufs um 01:44). Weil er dafür keinen Mac braucht, wartet er auf keinen PR-Lauf
  (`CONDUCTOR_NO_HOLD`), und für einen wartenden PR bricht der Taktgeber ihn nicht ab, solange er keinen Mac belegt und
  auf keinen wartet (`CONDUCTOR_SPARE`; abgebrochen wird dann der nächstneuere eigene Nachtlauf). Muss er doch selbst
  testen, weicht er wie jeder Nachtlauf. Ohne grünen Durchgang dieses Laufs (rot, abgebrochen oder von ihm selbst
  übernommen) weicht er ebenso; wartet ein PR bis zum Fensterende, endet der Termin als `CONDUCTOR_MISSED`. Ist die
  TestFlight-Liste nicht lesbar, wartet er nicht (`CONDUCTOR_TESTFLIGHT_UNREADABLE`). Der Sonntagsdurchgang mit 50.000
  Fotos ist ein anderer Schlüssel und wartet nie. Bleibt offen: Startet ein TestFlight-Lauf erst, während der Nachtlauf
  schon läuft, oder liegt zwischen beiden nur ein Doku-Commit, laufen beide (kostet nur Mac-Zeit, nie ein falsches
  Ergebnis).
  **Fenster beim Ausfall der Laufliste (B-R4-05, 2.12.2026):** Schließt sich das Fenster eines Termins, während die
  Laufliste nicht lesbar ist, schiebt der Taktgeber `since` nicht über das Fensterende hinaus; sobald die Liste wieder
  antwortet, meldet er den Termin genau einmal, erledigt oder als `CONDUCTOR_MISSED`.
  **Sie weichen auch einem TestFlight-Lauf (E30-121, Fuchs 23.12.2026):** Am 22.12. wartete das Hochladen von Lauf 50925747529
  neben den Nachtläufen 18,7 Minuten auf einen Mac. Ein wartender Mac-Job eines TestFlight-Laufs zählt jetzt wie der eines
  PR-Laufs: kein neuer Nachtlauf, nach 180 s weicht der neueste eigene (`mac_waiting`).
  **Nächte ohne Änderung (E30-121):** `code-checks.yml`, `nightly.yml`, `sanitize.yml`, `codeql.yml` und der UI-Nachtlauf entfallen, wenn `main` zur
  Zeit des Termins noch genau der Commit war, den ihr letzter Nachtlauf grün geprüft hat (`CONDUCTOR_UNCHANGED`, weder
  gestartet noch verpasst; `main_unchanged`). Es zählt nur der neueste beendete Nachtlauf (nach einem roten läuft er wieder)
  und nur sechs Nächte lang: Was sich ohne Commit ändert (Datum, Mac-Abbild von GitHub), wird mindestens einmal in der Woche
  geprüft. Antwortet GitHub nicht, läuft die Nacht wie bisher. Seit 2.12. hatten 7 von 21 Nächten keinen neuen Commit.
  **Noch offen:** Fertig ist A72, wenn der Tagesbuild an drei Tagen hintereinander binnen 30
  Minuten nach 03:30 UTC startet (Startzeiten: `CONDUCTOR_DISPATCH … late=…s` im Lauf des Taktgebers).

## Volle Läufe der Reihe nach (A100 Schritt 2, Fuchs 2.12.2026; ohne Deckel seit E30-32)

Fuchs: „Diese langen Wartezeiten sind ein echtes Problem“, um 03:03 Uhr: „Höchsten 3 macs aber nur wenn was anders
wichtiges ausgeht“ und „Sunst natürlich alle“. Gemessen vorher: vom „Ready for review“ bis zum Urteil im Median 85 Min.
für 51–57 Min. Arbeit, zwei volle Läufe gleichzeitig in 31 % der Zeit. GitHub gibt einen frei werdenden Mac irgendeinem
wartenden Job, nicht dem ältesten: Am 1.12. wartete der volle Lauf 46752856472 von 21:48 bis 23:12 auf seinen letzten
Mac, während der frühere 46748528487 auch noch wartete.

- **Der Reihe nach** (`ui.yml`, Job „UI plan“, Schritt „Mac queue …“, `mac_queue.py`): Jeder Mac-Job wartet auf den
  Plan-Job. Der Schritt gibt einen vollen Lauf erst frei, wenn kein früher erstellter voller Lauf (in derselben Sekunde:
  die kleinere Laufnummer) mehr auf Macs wartet. So startet der erste sofort, der zweite, sobald der erste alle seine
  Macs hat, und nimmt dann jeden frei werdenden. **Voll** sind der Lauf eines bereiten Pull Requests dieses
  Repositorys, ein Lauf von Hand (von einer Person) und TestFlight. **Nicht:** der Rauchtest eines Entwurfs, Doku-PRs,
  Läufe ohne Mac-Job, Dependabot, Forks (deren Lauf wartet selbst aber auf seine Reihe), die Nachtläufe (Zeitplan oder
  Taktgeber), Mac-Proben, CI, ein überholter Lauf desselben Zweigs und Läufe geschlossener Pull Requests. **Wartet**
  heißt: ein Mac-Job hat noch keinen Mac (eine Gruppe, die der Lauf selbst mit `max-parallel` zurückhält, zählt nicht),
  sein Planen oder sein UI-Build läuft noch, deren Mac-Jobs sind noch nicht gelistet (bis 2 Min.), oder eine Gruppe
  bekam keinen Mac und ihr Ersatz kommt noch (Z28: solange `ui-watch` läuft oder vor höchstens 2 Min. grün endete).
  Grenze: Verliert eine Gruppe ihren Mac, während ihr UI-Build noch läuft, ist `ui-watch` noch nicht gelistet (er
  wartet auf den Build), und der Lauf gilt bis dahin nicht als wartend; ein späterer voller Lauf kann dann vor dem
  Ersatz Macs bekommen (Zweitprüfung Z28, K4; Befund Z99, nur Reihenfolge, kein Tor). Ein Lauf, den GitHub nach
  einem Neustart ohne einen Job hängen lässt (2.12.2026: UI-Lauf 46918941678 von #82; Abbrechen lehnt GitHub mit 409
  ab), steht in keiner der Status-Listen, die die Reihe liest, und hält niemanden auf; nur die Liste nach Zweig zeigt
  ihn (Befund Z101).
- **Linux danach noch einmal** (Schritt „Linux checks of this commit again (after the Mac queue)“, `linux_gate.py
  --wait 0`): Ein Lauf kann bis 90 Min. warten, lang genug für die Linux-Kerntests seines Commits. Sind sie bis dahin
  rot, scheitert der Plan-Job und kein Mac startet (A71, CLAUDE.md Regel 9; Zweitprüfung M2). Ein Abruf, kein Warten;
  offen oder nicht lesbar hält nichts auf. Beim vollen Handstart prüft der zweite Blick wie der erste nur die
  Kerntests des gewählten Commits.
- **Wie viele Macs**: immer alle 5, die Gruppen 4 gleichzeitig (`max-parallel` im Job „ui“ von `ui.yml`), auch wenn
  gerade etwas anderes auf einen Mac wartet (Fuchs 2.12.2026, 15:34, E30-32). Ein wartender Mac-Beweis, CI- oder
  TestFlight-Job bekommt einen frei werdenden Mac nur, wenn GitHub ihn diesem Job gibt (bei allen 5 werden Macs rund 28,
  39, 39, 48 und 53 Min. nach der Freigabe frei, Mediane). Vorfahrt hat er nicht: Am 1.12. wartete der Mac-Job von CI im
  Lauf 46749588562 72 Min., während vier später angelegte Mac-Jobs starteten (Zweitprüfung von E30-32, M1). TestFlights UI-Ablauf wartet auf seine Reihe und behält seine 3 Gruppen
  neben Härtetest und Release-Rauchtest; das ist kein Deckel. Ein späterer voller Lauf wartet in der Reihe.
- **Bis E30-32 gab es einen Deckel**: Wartete bei der Freigabe ein Mac-Job einer Mac-Probe, von CI (nicht der des
  eigenen Commits) oder von TestFlight außerhalb seines UI-Ablaufs auf einen Mac, nahm der Lauf höchstens 3 (die Gruppen
  2 gleichzeitig neben „Core and app tests hard (macOS)“, ohne ihn 3), und sein Build-Job hieß „UI build (at most 3 Macs,
  N groups at once)“. Das kostete den ganzen Lauf rund 31 Min. (ab der Freigabe mit 5 Macs rund 52 Min., mit 3 rund
  84 Min.; Mediane der grünen Mac-Jobs 30.11.–2.12.), traf seit #75 keinen Lauf und seit 30.11. gerechnet 1 von 32.
  `mac_queue.py` liest den alten Namen noch, solange ein Lauf von vorher läuft.
- **Hält nie auf**: Ist GitHub nicht lesbar oder die API knapp, geht der Lauf sofort mit allen Macs, ohne geprüfte
  Reihe (wie vor A100), ebenso nach 90 Min. Warten (bis E30-32 nach dem Warten nur mit 3; Zweitprüfung R2-K3).
  Knapp heißt: weniger als 500 Abrufe der Stunde übrig (mehr, als ein Urteil höchstens braucht:
  300, gemessen 10 bis 31) oder 250 für diesen Lauf. Der Verlaufsbericht `flaky_history.py` hört schon bei 800 auf: In
  einer knappen Stunde hört zuerst der Bericht auf, der nichts entscheidet, dann die Reihe, zuletzt Plan und Urteil
  (Zweitprüfung R2-M1: mit 600, der Grenze des Berichts, gab die Reihe im Modell des Abends vom 1.12. bei 2 bis 3 von 8
  vollen Läufen auf, mit 500 und dem Bericht bei 800 bei keinem). Jeder dieser Fälle ist eine Warnung
  „Mac queue (counted)“ mit `MAC_QUEUE_UNCHECKED …` im Log und in der Zusammenfassung. Zählen wie bei „Jobs ohne Mac“
  oben, mit den Jobs „UI plan (which groups run)“ von `ui.yml` und `testflight.yml` und
  `startswith("MAC_QUEUE_UNCHECKED")`. Der Schritt scheitert nie (`continue-on-error`, 95 Min.). Bricht GitHub ihn an
  seiner eigenen Zeitgrenze ab (nur, wenn ein Abruf über die Wartezeit hinaus hängt), geht der Lauf wie jeder andere
  mit 4 Gruppen, ohne `MAC_QUEUE_UNCHECKED` (der Schritt steht dann rot im Plan-Job). Jeder
  Schritt des Plan-Jobs hat eine eigene Zeitgrenze, der Job 135 statt 10 Min. (`docs/IMPROVEMENTS.md`). Ein Abbruch
  oder ein verlorener Runner im Warteschritt sperrt den TestFlight-Upload nach „Re-run failed jobs“ nicht: Der Schritt
  prüft nichts und zählt in `earlier_attempts.py` als Maschinerie (Zweitprüfung M1).
- **Sichtbar**: Log und Zusammenfassung des Plan-Jobs nennen den Platz in der Reihe, wer davor wartet und warum, eine
  Schätzung (frühestens, wahrscheinlich, spätestens; kein Versprechen), die Wartezeit (`MAC_QUEUE go after N min`)
  und warum er ging. **API**: ein ganzer Blick liest die aktiven Läufe (drei Listen: laufend, wartend,
  noch einmal laufend, weil ein Lauf zwischen zwei Abrufen von „wartend“ auf „laufend“ springen kann, gerade wenn er
  seine Macs bekommt; Zweitprüfung K2), die offenen Pull Requests (nur, wenn ein anderer PR-Lauf aktiv ist) und die
  Jobs jedes aktiven Laufs mit Mac-Job; beim Warten liest er jede Minute nur die Jobs des ersten wartenden Laufs davor,
  alle 10 Minuten und vor der Freigabe wieder alles. Am 1.12. abends nachgespielt: 12 Abrufe beim Start, 83 in 39 Min.
  Warten; drei wartende Läufe zugleich brauchen rund 380 je Stunde. Laut GitHub hat das Token 1.000 Abrufe je Stunde
  und Repository; die Logs vom 1.12. passen nur knapp dazu. Wie viele der Stunde übrig sind, steht deshalb in
  `MAC_QUEUE_API_CALLS` und wird nach dem Merge gemessen (R2-M1). Gemessen am 2.12.: Die API gab dem Token 5.000
  Abrufe je Stunde (`MAC_QUEUE_API_CALLS 4 (left in the hour: 4977)`, Lauf 46912414660); gerechnet wird weiter
  sparsam, falls GitHub die kleinere Zahl wieder anwendet.
- **Grenzen** (Zweitprüfung, Runde 1; selten oder ohne Wirkung auf Tore):
  - „UI known red“ und die Linux-Kerntests von `ui.yml` brauchen den Plan-Job und starten erst nach dem Warten; ein
    schon bekannt roter Lauf wartet seine Reihe ab und meldet sich dann (M2b). Spätere volle Läufe warten hinter ihm,
    und nach dem Warten nimmt er trotzdem seine Macs („The groups still run“), obwohl sein Urteil schon feststeht.
    Nur rote Linux-Prüfungen seines Commits halten ihn auf (Linux danach noch einmal; R2-K4).
  - Eine späte Gruppe (`ui-late`, eigenes `max-parallel` 1; seit E30-121 `contrast` in jedem Lauf mit vier Gruppen) wird gegen das
    `max-parallel` der Gruppen gerechnet; wartet sie, kann ein späterer Lauf vorbeiziehen (K1).
  - Gleiche Sekunde: Hat der Rauchtest eines Zweigs die höhere Nummer als der volle Lauf desselben Commits, gilt der
    volle als überholt; echt war es bisher umgekehrt (K4). Wird ein PR zurück auf Entwurf gestellt, während sein voller
    Lauf wartet, zählt dieser als Rauchtest, spätere Läufe warten nicht mehr auf ihn (K5).
  - Ein neuer Versuch eines Laufs behält seine Erstellzeit und steht damit vorn in der Reihe; „Re-run failed jobs“
    (auch A73, `requeue_no_runner.py`) startet den Plan-Job nicht neu, die Mac-Jobs gehen also an der Reihe vorbei
    (K7). Was wiederverwendet wird, steht vor dem Warten fest; wird währenddessen ein passendes Grün fertig, läuft die
    Gruppe trotzdem (nur Mac-Zeit, K9). Wartende Plan-Jobs belegen je einen der 20 Plätze des Kontos für gleichzeitige
    Jobs (K11).
  - Getestet an echten Antworten der API (`test_mac_queue.py`, `fixtures/a100-queue`: der Abend des 1.12.
    nachgespielt, Momentaufnahmen vom 2.12. um 00:13 und 02:33 UTC), die Verdrahtung in `test_workflows.py`
    (`FullRunQueueWiringTests`, `LinuxGateWiringTests`).

## Kürzere Läufe ohne weniger Prüfungen (E30-29, Fuchs 2.12.2026)

- **Frühere Läufe gebündelt holen** (#79, `ui_evidence.Verifier.prefetch`): Plan, Urteil und TestFlight-Tor lesen
  frühere Läufe und brauchen deren Commits; die meisten fehlen im Klon des Runners (Merge-Commits geschlossener Pull
  Requests). Statt einzeln (285 `git fetch` im Lauf 46848285102) fragt `git cat-file --batch-check` in einem Aufruf,
  was fehlt, und `git fetch` holt es in Bündeln von 200. Kennt GitHub einen Commit nicht mehr, lehnt es das ganze Bündel
  ab: dann wird halbiert, bis er allein steht; nach 8 abgelehnten Commits wird ein Bündel noch einmal ganz versucht,
  aber nicht mehr geteilt, der Rest kommt einzeln wie früher. Ein verschwundener Commit ergibt wie vorher kein
  App-Ergebnis. Die Zeile `UI_PREFETCH` nennt fehlende Commits, Abrufe, verschwundene und Sekunden. Gemessen im vollen
  Lauf 46889634897: „Plan the UI groups“ 72 → 25 s, Urteil 188 → 26 s, zusammen rund 3,5 Minuten je vollem Lauf.
  Seit 23.12.2026 (Z449) liest es danach nur noch die Commits, deren Ordner `Sources` derselbe ist wie in diesem Stand
  (`Verifier.may_have`, ein einziger git-Aufruf für alle; nur wenn nach der App dieses Stands gefragt ist): Jeder andere hat
  sicher eine andere App, solange unter `Sources` nur gewöhnliche Dateien liegen (ein Script-Test hält das fest: git
  vergleicht dort auch das Ausführen-Recht einer Datei, der Fingerabdruck nicht). Die Zeile `UI_SOURCES` nennt, wie viele es nicht las.
- **Simulator hochfahren, während der UI-Build läuft** (BAU-LISTE B3, A103 Nr. 6; Fuchs 2.12.2026 „Kürzen zum
  Schluss?“; `wait_build.py`). Gemessen in den vollen Läufen 46889634897, 46866312711 und 46848285102: Eine Gruppe
  braucht 4,5 bis 5 Minuten, bis ihr Simulator bereit ist (Start 150–165 s, Fotozugriff 40–65 s, Statusleiste rund
  60 s), und sie bekam ihren Mac erst nach dem UI-Build (3,3 Minuten). Jetzt brauchen die Gruppen statt des Builds den
  Linux-Job „UI build has a Mac“: Er wird grün, sobald der Build einen Mac hat (oder schon grün fertig ist). Dann holt
  sich jede Gruppe ihren Mac, fährt den Simulator hoch und wartet im Schritt „Wait for the UI build“, bis der Build grün
  fertig ist; erst danach lädt sie seine Produkte. Nicht früher, sonst könnten vier Gruppen die freien Macs belegen
  und auf einen Build warten, der selbst auf einen Mac wartet. Erwartet: rund 3 Minuten weniger je vollem Lauf; eine
  Gruppe gewinnt nichts, solange Build, macOS-Job und vier Gruppen zusammen sechs Macs wären (die Messung vorher und
  nachher steht im PR).
  Endet der Build ohne Mac (Z28) oder abgebrochen, bevor er lief, wird „UI build has a Mac“ rot und keine Gruppe
  startet, wie bisher. Endet er rot, nachdem er seinen Mac hatte (etwa ein Übersetzungsfehler), sind die Gruppen schon
  gestartet: Ihr Schritt „Wait for the UI build“ wird rot, sobald der Build rot ist (kein Test lief, der Build-Job sagt
  warum). Das kostet je Gruppe die Minuten bis dahin, im Beweislauf 46921210017 rund 3 bis 5 Mac-Minuten je Gruppe,
  vorher 0 (Zweitprüfung B3, K2). Beide Schritte zählen als Technik (`earlier_attempts.py`), und ein Rot von „UI build
  has a Mac“ verhindert den Neustart eines Builds ohne Mac nicht (`requeue_no_runner.py`). Gibt es zwei Build-Jobs, fehlt er auch nach 2 Minuten noch, oder antwortet die
  API bis zur Grenze nicht (150 bzw. 60 Minuten), ist das Warten rot. Gelesen wird alle 10 s (nach 10 Minuten alle
  30 s, die API-Abfragen des Tokens teilen sich alle Läufe) bzw. alle 30 s; die Zeile `UI_BUILD_WAIT` nennt die
  Wartezeit und die Zahl der Abfragen. In `ui-late` (braucht den Build selbst) endet der Schritt nach einer Abfrage.
  Grenze: Startet jemand nach einem Build, der mit Mac rot endete (etwa der Upload seiner Produkte), „Re-run failed
  jobs“, bleibt „UI build has a Mac“ aus dem früheren Versuch grün; die Gruppen holen sich dann gleich Macs neben
  ihrem neuen Build. Bekommt der Build so binnen 5 Minuten keinen Mac, endet jede schon gestartete Gruppe rot
  (`UI_BUILD_WAIT done red: … for 5 min while this group has a Mac`), statt bis zu 60 Minuten einen Mac zu halten,
  auf den der Build vielleicht wartet (Zweitprüfung B3, M1); dann noch einmal „Re-run failed jobs“, sobald der Build
  gelaufen ist. Bekommt der Build dabei gar keinen Mac, startet `ui-requeue.yml` ihn nicht von selbst neu (die roten
  Gruppen haben Schritte begonnen); dann von Hand. Den Neustart eines Builds ohne Mac aus Versuch 1 (Z28) betrifft das
  nicht: Dort ist „UI build has a Mac“ rot und läuft mit.
- **Mac-Beweis für die UI-Maschinerie** (`mac-proof.yml`, Modus `ui`; `ui_tests.py watch`): ein Mac, nur eine
  UI-Testklasse, keine Tore. Der Beweis schaut dem frisch gestarteten Simulator feste Minuten zu (`SIM_WATCH`-Zeilen mit
  den fleißigsten Prozessen), lässt die Tests laufen und kann danach (Eingabe `control`) den Simulator löschen, neu
  starten und gleich lange zuschauen.
- **Überlebt der Schlüsselbund das Löschen der App?** (`mac-proof.yml`, Modus `keychain`; `keychain_proof.py`): eine kleine
  App mit genau den Schlüsselbund-Aufrufen von Albumist (`AlbumMemoryItems.swift`) schreibt 500 Einträge, wird gelöscht und
  neu installiert und liest sie wieder; rund 7 Minuten auf einem Mac. Apple verspricht es nicht, darum mit jeder neuen
  iOS-Version einmal (A173).
- **Neues iOS, bevor GitHubs Abbild es hat** (`toolchain.py xcode --runtime`, A147; E30-215, Fuchs 29.12.2026: „Und bring mal das
  Update auf 27.3 zu Ende“): Ein neues Xcode kommt zuerst ohne seinen Simulator ins Abbild (`install_runtimes: none`), der
  Simulator erst mit einem späteren Abbild (bei 27.1 und 27.2 zehn bis dreizehn Tage nach dem Release Candidate; bei 27.3 fehlte
  er am 29.12.2026 noch). Fehlt er, lädt ihn jeder Mac-Job, der die App baut oder testet, selbst von Apple: 9 GB in 117, 137,
  124 und 153 s (vier Macs, 29.12.2026), dazu höchstens eine Minute, bis Xcode die iPhones dazu angelegt hat. Seine Zeit steht im Log
  (`RUNTIME_FETCH`). Sobald das Abbild ihn hat, wird nichts mehr geladen; umzustellen ist dann nichts. Geprüft wird danach wie immer:
  andere Baunummer als in `.github/toolchain.json` ist rot. Die Zeitgrenzen der Mac-Jobs sind dafür 5 Minuten höher, außer den UI-Gruppen
  (150) und den Macs, die zwei Gruppen nacheinander prüfen (345): Dort passt es in die Reserve. Ohne den Simulator laufen nur CodeQL
  (nur das Kernpaket) und der Job `capability` in `linux-upload.yml`, der nie wieder startet.
- **Grün ohne einen einzigen Test gibt es nicht** (`tests_ran.py`, Befund Z631, 28.12.2026): `xcodebuild` meldet „TEST
  SUCCEEDED“ auch dann, wenn die genannte Testklasse gar nicht existiert (Mac-Beweis 52189543838). Jeder Schritt, der
  App-Tests startet (`mac-proof.yml`, `ui.yml`, `ci.yml`, `nightly.yml`, `sanitize.yml`), wird deshalb rot, wenn weder „Test
  run with 1 …“ noch „Executed 1 …“ oder mehr im Log steht. Die Bedienungstests prüfen das schon in `ui_tests.py`.
  Vor dem Bau prüft `only_testing.py` im Job `proof` jeden Namen einzeln. Für Swift Testing zählt die mit `@Test` markierte Funktion
  im genannten Typ mitsamt ihren äußeren Parameternamen, etwa `mainScreens(_:)`. Eine Hilfsfunktion im selben Typ zählt nicht.
- **Versucht und verworfen: Kopien eines vorbereiteten Simulators** (A221, 28.12.2026, Mac-Beweis 52201028205, ein Mac): Bis die Tests
  beginnen können, braucht ein frischer Simulator 268 s, ein gelöschter 264 s, eine Kopie (`simctl clone`, 6 bis 8 s) 100 bis 113 s.
  Kopieren lässt sich aber nur ein ausgeschaltetes Gerät: Die erste Gruppe müsste noch einmal starten (rund 100 s mehr). Gewonnen wären
  höchstens 50 s, und nur, wenn ein Mac beide Gruppen macht. Das eingepackte Gerät (733 MB) für andere Macs bereitzulegen, brächte rund
  1,5 Minuten je Mac, legte aber Apples Simulator-Dateien öffentlich ab. Das Messprogramm steht in 52d8e50.
- **Versucht und verworfen: Dienste im Simulator abschalten** (Widgets über `com.apple.chronod`, Push über
  `com.apple.apsd`, Sperrbildschirm-Motive über `com.apple.PosterBoard`, die nach dem Start zu den fleißigsten Prozessen
  gehören). Von innen nach dem Start antwortete `launchctl list` über `simctl spawn` nicht binnen 30 s (Mac-Beweis
  46876102389), und mit `simctl boot --disabledJob=` liefen die drei Dienste trotzdem, mit Prozessnummern aus dem
  Start (46883350024). Der Simulator braucht nach „booted“ rund 130 bis 180 s, bis er ruhig ist, egal ob in dieser Zeit
  der Fotozugriff oder die Ruhephase wartet; beides parallel zu machen, bringt darum fast nichts.

## Code-Scanning (CodeQL)

- Python und Workflows: bei jedem Pull Request, auf Linux.
- Swift: nachts um 01:30 UTC und von Hand, nur das Kernpaket (`Sources/**`). Die App selbst
  lässt sich zurzeit nicht analysieren: unter dem CodeQL-Werkzeug kann der Compiler Xcodes
  Makro-Helfer nicht starten („swift-plugin-server … Bad CPU type in executable“, Lauf
  44202319351), und die App braucht Makros (`@Observable`, `@State`). Das Kernpaket braucht
  keine. **Der Swift-Code der App (`App/Albumist`) wird von CodeQL also zurzeit nicht geprüft.**
  Die Kern-Analyse meldet unter der eigenen Kategorie `/language:swift-core`; Warnungen aus
  früheren App-Analysen (Kategorie `/language:swift`) werden von ihr weder bestätigt noch
  geschlossen (Schritt 1 unten).
- Die ReDoS-Warnung in `test_summary.py` ist behoben (keine verschachtelten Wiederholungen mehr).
- Die Warnung „cache poisoning“ in `nightly.yml` ist behoben (18.11.): Der nächtliche Lauf
  testet den Stand, auf dem er läuft (nachts main, von Hand der gewählte Branch), statt einen
  anderen Branch auszuchecken. Ein Test prüft, dass kein geplanter Workflow einen anderen Ref
  auscheckt, und dass nur die Kerntests auf Linux einen Actions-Cache lesen (T39, 30.12.2026).

## Veraltete Schnittstellen: Wächter A81 (nur melden, 4.12.2026)

Albumist baut auf der neuesten stabilen Technik (CLAUDE.md, Immer 11, E30-12): Was Apple als veraltet markiert, wird
ersetzt, sobald es einen stabilen Nachfolger gibt. Damit das niemand übersieht, zählt der Wächter A81 die Warnungen.

- **Wo:** im Job „UI build“ jedes UI-Laufs (Rauchtest, voller Lauf, Nacht, TestFlight), Schritt „Deprecated APIs (A81,
  report only)“. Dieser Bau übersetzt die App, ihre Pakete und die UI-Tests jedes Mal von vorn; `deprecations.py` liest
  sein Log und findet jede Warnung, die etwas Veraltetes nennt („deprecated“). Die Unit-Tests der App und der Kern auf
  macOS laufen dort nicht durch den Compiler und zählen nicht mit.
- **Bekannt** ist, was in `.github/deprecations.json` steht: Datei, Warnung, wie oft in dieser Datei, und warum es
  bleibt. Verglichen wird ohne Zeilennummer, Verschieben im Code ändert also nichts; eine weitere Nutzung derselben
  Schnittstelle in derselben Datei ist neu.
- **Was er meldet:** jede neue Warnung als Hinweis am Lauf und als Zeile `DEPRECATED_NEW` im Log, die bekannten als
  `DEPRECATED_KNOWN`, die Summe als `DEPRECATED_COUNT`, dazu eine Tabelle in der Job-Zusammenfassung. Steht etwas in der
  Liste, das der Bau nicht mehr zeigt, nennt die Zusammenfassung es (dann aus der Liste nehmen).
- **Nur melden:** Der Schritt macht weder den Bau noch das Urteil rot (`continue-on-error`, Ausgang immer 0). Soll er
  sperren, braucht das vorher eine Zweitprüfung (CLAUDE.md, „Prüfen nach Risiko“).
- **Neue Warnung:** die Schnittstelle durch ihren stabilen Nachfolger ersetzen; geht das noch nicht, mit Grund in die
  Liste. `python3 .github/scripts/deprecations.py build-log.txt --list` gibt die Einträge eines Logs aus, den Grund
  (`why`) schreibt ein Mensch. Eine neue Xcode-Version kann den Text einer Warnung ändern: dann meldet der Wächter sie
  neu, und sie wird neu geprüft.
- **Grundlinie (4.12.2026, Xcode 27.2):** in der App zwei Warnungen, beide in
  `App/Albumist/Platform/SystemServices.swift` (`CLGeocoder` und `reverseGeocodeLocation`, mit Grund A79 in der
  Liste), in den Paketen und den UI-Tests keine (Rauchtest von PR #97, UI-Lauf 47351820038:
  `DEPRECATED_COUNT 2 known 2 new 0`, der Schritt rund 1 s). Der Mac-Beweis 47343442842 zeigte außerhalb dieses Baus
  noch die Unit-Tests der Käufe (`buyProduct(productIdentifier:)` viermal, veraltet seit iOS 17) und eine Warnung aus
  Apples eigenem StoreKitTest; die zählt der Wächter nicht (Befunde-Liste, Z116).
- **Was er nicht sieht:** Der Compiler warnt erst, wenn die Mindestversion der App so neu ist wie das iOS, das eine
  Schnittstelle für veraltet erklärt (nachgestellt mit Swift 6.4, 28.12.2026). Was Apple ab iOS 27.x abkündigt, meldet er
  bei Mindestversion iOS 26 also nicht. Darum mit jedem neuen Xcode Apples Seiten der benutzten Schnittstellen nachlesen;
  Fundstellen stehen in `docs/KNOWN_LIMITATIONS.md` (seit iOS 27.3: die `MX…`-Klassen von MetricKit).
- **Noch Ziel:** dass der Wächter neue Felder von Apples Nachfolger für Ortsnamen je Xcode-Version meldet (A79,
  `docs/KNOWN_LIMITATIONS.md`); das kann ein Zählen von Warnungen nicht.

## Unbenutzter Code: Wächter A179 (23.12.2026)

Beim Aufräumen (A179, Fuchs 23.12.2026: „Passt“) lagen Teile im Code, die nichts mehr benutzte, manche seit Wochen, obwohl
Periphery sie jede Nacht nannte: Der Bericht machte nie rot. Seitdem scheitert der Ablauf „Code checks“ bei neuem.

- **Wo:** `code-checks.yml`, nachts um 23:30 UTC auf `main` (nur nach einer Änderung), von Hand und in einem Pull Request, der
  den Wächter selbst ändert. Kein Merge wartet darauf; er steht wie jeder Nachtlauf in der Kennzahl und im Morgenbericht.
- **Bekannt** ist, was in `.github/periphery-baseline.json` steht: je Datei die Deklaration und wie oft. Ohne Zeilennummer,
  Verschieben ändert also nichts. Darin stehen Teile, deren Nutzung Periphery nicht sieht (Kurzbefehle, Vorschauen, nur vom
  Kern-Test auf Linux benutzt), und kleine Reste. Am 30.12.2026 (Z794, 21 neue Funde in Lauf 52637174408) kamen 14 dazu, jeder nachgesehen:
  Hilfen in `AlbumistTestSupport`, `frontLit`, `OwnWorldTrack.end` und `OwnWorldFiles(all:)` brauchen nur die Tests; `OwnWorldThread.takt`
  geht als JSON an die Seite des Films; `OwnWorld.look` steht nur im Debug-Bau und fragt die Seite beim Mac-Beweis. Vier Funde waren toter
  Code und sind gelöscht, drei gehören zum Sonnen-Widget und gehen mit dessen Korrektur; vier alte Einträge gibt es nicht mehr.
- **Was rot macht:** nur ein Fund „unused“ im Code der App oder des Kerns über die Liste hinaus (`PERIPHERY_NEW` im Log,
  Hinweis an der Zeile). Gezählt, aber nie rot: nur geschriebene Werte, unnötiges `public`, Parameter, Importe, der Code
  der Tests und Werte, die als Bindung (`$name`) benutzt sind. Im ersten Lauf (24.12.2026, 51527898825) waren alle fünf
  neuen Funde von dieser Art, keiner war toter Code.
- **Nur für Tests gebaut:** Heißt der Teil „…ForTesting“ oder sagt sein Kommentar „for the tests“, wird er nie rot.
- **Dann:** den Code entfernen, oder ihn eintragen, wenn er doch benutzt wird. Die passende Liste des Laufs liegt als
  `baseline.json` im Artefakt „periphery“; verschwundene Einträge nennt das Log als `PERIPHERY_GONE`.

## Hänger-Tor: rot ab 10 Sekunden (A110, S-27, 10.12.2026)

Der Hänger-Wächter der UI-Läufe (Fuchs 16.11.2026, „Hänger-Wächter 250 ms“) meldet seit dem 21.11. jeden Stillstand
des Hauptfadens der App ab 250 ms. Seit A110 macht ein Stillstand im eigenen Code der App ab 10 Sekunden seine Gruppe
rot: Das ist die Grenze aus den Projektvorgaben („Keine Anzeige steht über 10 Sekunden still, solange gearbeitet
wird“). Anlass war Z158: Der Hauptfaden stand am 9.12. 53 Minuten still, und trotzdem bestand jeder Test der Gruppe.

- **Wo:** in jeder Gruppe, die `ui_tests.py run` startet (volle Läufe, Rauchtest, Nacht, Härtetest, die UI-Gruppen
  im TestFlight-Lauf, Mac-Beweis „ui“), nach dem letzten Durchgang (`quality_gates`). Einstellungen in
  `.github/hang-gate.json`: `hangs.mode` „fail“, `limit_ms` 250 (ab da gemeldet), `fail_ms` 10000 (ab da gezählt). Wie
  bei `limit_ms` zählt ein Stillstand ab 50 ms darunter, weil der Wächter bis zu einem Takt zu kurz misst. Der
  Release-Kurztest im TestFlight-Lauf prüft keine Hänger: Der Release-Build hat keinen Wächter
  (`UITestSupport.isRunning` ist dort immer falsch); `testflight.yml` sagt das mit `--no-hang-watch`, und im Log steht
  „not checked: the app under test has no hang watch (Release build)“.
- **Was zählt:** nur die Art `app` (eigener Code auf dem Stapel, `HangKind`), nicht in `known`. XCTests eigenes
  Lesen des Bildschirms (`test`), der Start (`start`), eine App im Hintergrund (`inactive`), ein ganzer Prozess ohne
  Rechenzeit auf einem überlasteten Mac (`starved`) und iOS allein (`system`) bleiben gemeldet, auch über 10 s (im
  vollen Lauf von #115 ein Stillstand `system` von 15,6 s). Seit 30.12.2026 sehen bei `system`, `unknown` und `test` auch die
  späteren Lesungen mit (nächster Punkt).
- **Die späteren Lesungen zählen mit (Z798, seit 30.12.2026):** Die Art kommt aus einer einzigen Lesung 0,2 s nach Beginn. Im
  Nachtlauf 52650679563 stand die App beim Blättern in „Ohne Album“ 153,6 s still; diese eine Lesung sah nur iOS, also `system`,
  und die Gruppe blieb grün. In 213 Mac-Jobs vom 14. bis 30.12. gab es fünf solche ungezählten Stillstände ab 10 s: diesen, einen
  von 15,0 s, in dem unsere Datumszeile auf unser eigenes Aufräumen wartete (Z797, Lauf 52297111376, zwei Tage bevor es in einer Nacht
  auffiel), und drei des Simulators (zweimal der Shader-Übersetzer, einmal die Tastatur; 13,6 bis 18,5 s). Ein Stillstand ab `fail_ms`,
  den die erste Lesung `system`, `unknown` oder `test` nennt, zählt darum als `app`, wenn eins davon gilt:
  - eine spätere Lesung (2 s, 5 s, dann alle 5 s) sah eigenen Code, den nicht XCTest aufgerufen hat; seine Stelle steht dann in
    `UI_HANG_APP` und gilt auch für `known`. Bei `test` muss der Stapel ganz sein: Eine Lesung hält die 64 innersten Zeilen, und XCTest
    steht ganz unten;
  - er ist `system` oder `unknown`, der Hauptthread rechnete bei der Lesung aller Threads (10 s) selbst (ab 50 % eines Kerns, gleich
    welchen Zustand Mach nennt), und bis dahin sah keine Lesung XCTest oder den Shader-Übersetzer: iOS rechnet dort nur für unsere
    Ansichten;
  - er ist `system` oder `unknown` und länger als `system_up_to_ms` (30 s in `.github/hang-gate.json`; der längste harmlose war 18,5 s),
    worauf auch immer er wartete. Ohne ganze Zahl dort zählt jeder ab `fail_ms`.

  Die App misst den Beginn, der UI-Test rechnet ihn aus Ende und Dauer zurück. Weichen die gerundeten Uhrzeiten um
  höchstens eine Zehntelsekunde ab, ordnet das Skript die Lesungen nur bei eindeutiger Zuordnung in beide Richtungen zu.
  Mehrdeutige Lesungen entlasten keinen Hänger und belegen keine Wartezeit auf Metal. Eine Lesung in Metal oder
  XCTest erklärt nur die Rechenzeit dieses Hängers, nie die eines anderen von gleicher Dauer.
  Die Lesungen gehören zum Hänger über seine Dauer (`UI_FACT main stall`); fehlt diese Zeile, über die letzte Lesung (höchstens 6 s vor
  dem Ende). Ein Stillstand ab `fail_ms`, den nur die Datei der App kennt, weil seine Zeile im System-Log verloren ging (Z107: 1 von 26
  Starts), wird als `unknown` mitgeprüft. Scheitert die Prüfung selbst, zählt jeder davon. Nie still: `UI_HANG_LATE` nennt den Beweis und
  was die erste Lesung sah; jeder andere Stillstand ab `fail_ms`, der nicht zählt (auch `start`, `inactive`, `starved`), steht als
  `UI_HANG_LONG` mit dem, was die Lesungen sahen, als Warnung am Lauf und als Zahl in `UI_HANG_GATE` („1 long not counted“).
  **Bekannte Grenze:** Wartet der Hauptthread unter 30 s auf einen eigenen Hintergrund-Thread, ohne dass eine Lesung unseren Code auf ihm
  selbst sieht, bleibt die Gruppe grün. `UI_HANG_LONG` nennt diesen Thread („a thread of ours beside it“); rot macht er nicht, weil
  auch jede laufende Analyse so einen Thread hat. Solche Warnungen von Hand lesen. Tests: `test_hang_late.py` gegen diese Fälle.
- **Apples Shader-Übersetzer zählt nicht als eigener Code (Z168, seit 23.12.2026):** Die Art kommt aus einer einzigen Lesung
  0,2 s nach Beginn. Im vollen Lauf 51352477410 (#223, Gruppe undo) sah sie eine Karte beim Aufbau, und die vier späteren
  Lesungen (2, 5, 10 und 15 s) sahen alle Apples Zeichnen auf den Shader-Übersetzer des Simulators warten, auf einem Mac mit
  Last 411: 18,2 s, die nicht unsere waren, und eine rote Gruppe. Ein Stillstand `app` ab `fail_ms` gilt darum als `system`,
  wenn die eigenen Lesungen der App (`UI_FACT main stack …`) es beweisen: jede fällige Lesung ist da (2 s, 5 s, dann alle 5 s;
  mindestens drei, höchstens 6 s auseinander vom Anfang bis zum Ende), jede steht im Übersetzer (`MTLCompiler…`) und zeigt
  außer dem Programmstart keine Zeile von Albumist. Dazu muss die Lesung aller Threads (`UI_STALL_THREADS`, bei 10 s) ganz da
  sein, und keiner davon darf eigener Code sein, der wartet oder selbst in Metal steckt: Weltkugel und Film übersetzen ihre
  Shader neben dem Hauptthread, und dann wartet er auf uns. Fehlt etwas, ist es abgeschnitten oder zeigt es etwas anderes,
  bleibt die Gruppe rot; ebenso über `shader_up_to_ms` (30 s, in `.github/hang-gate.json`; ohne ganze Zahl dort gilt die Regel
  nicht), bei einem zweiten Hänger gleicher Dauer ohne eigenen Beweis (gleich welcher Art) und wenn die Prüfung selbst
  scheitert. Ein Stillstand von 9.950 bis 9.999 ms bleibt immer rot, weil es dort erst zwei Lesungen gibt. Nie still:
  `UI_HANG_SHADER` mit den Lesungen, eine Warnung am Lauf und die Zahl in `UI_HANG_GATE` („1 in Metal's shader compiler“).
  Tests: `test_hang_shader.py` gegen diesen Lauf, den Fall vom 10.12. (15,6 s, Job 148986315018), Z158 und Z395.
- **Was im Log steht:** wie bisher `UI_HANG_COUNT` je Art und `UI_HANG_APP` je Stelle, jetzt mit „new, 1x 10000 ms or
  more“ (zählt) oder „new, under 10000 ms“ (nur gemeldet); dazu je Gruppe eine Zeile `UI_HANG_GATE <Gruppe> mode fail,
  counts from 10000 ms: <neu> new, <bekannt> known (longest app hang … ms)`. Rot heißt: `::error` „hang(s) of 10000 ms or
  more“ mit der längsten zählenden Stelle (Dauer, Abschnitt, Stapel; so steht sie auch im Kurzbefund) und
  `UI_QUALITY_GATE <Gruppe> red`; das Urteil zählt die Gruppe rot, „nur melden“ deckt das nie (Abschnitt „Nur melden,
  gezählt“). Scheitert ein Bericht oder das Schreiben der Zusammenfassung, warnt der Lauf. Jeder bereits gezählte
  Befund bleibt erhalten, die andere Prüfung läuft unabhängig weiter. Ein fehlerhafter Wert von `fail_ms` zählt
  ab 250 ms (mit Warnung), nie milder.
- **Grundlinie:** kein App-Stillstand ab 10 s in den vollen Läufen 48468407347 (#114, höchstens 3,5 s) und 48497961201
  (#115, je Gruppe höchstens 1,7 bis 3,1 s), in der Nacht 48473046176 (large-library, 5,8 s) und in den Härtetests
  vom 4. bis 9.12. (10.000 und 50.000 Fotos, höchstens 4,8 s); der längste davor 8,1 s (flow-full in 48337978925 auf
  einem stark belasteten Mac). Der dritte volle Lauf der Grundlinie ist der Lauf des Tor-PRs selbst. Die Tests
  (`.github/scripts/tests/test_hang_gate.py`) prüfen das Tor gegen diese echten Mac-Zeilen: grün für die Grundlinie,
  rot für Z158 (3.196.980 ms) und den gewollten Stillstand der Mac-Beweise (`stall_proof`: 12.541 ms, und 12.111 ms im
  Mac-Beweis 48641979696 mit diesem Tor).
- **Ist eine Gruppe rot:** die Zeilen `UI_STALL_THREADS` und `UI_STALL_THREAD` desselben Durchgangs lesen (seit #114
  liest die App nach 10 s Stillstand die Stapel aller Fäden). Dieselben Lesungen druckt der Test am Testende und bei jedem neuen Start (für
  die beendete App) aus der Datei des Starts als `UI_FACT UI_STALL_THREADS …` (Z107, 13.12.2026: der Weg über das System-Log verlor eine ganze
  Lesung; fehlt sie in beiden, nennt die Kopfzeile aus der Datei wenigstens den Zeitpunkt). Wartet der Hauptfaden auf einen anderen Faden oder eine
  Sperre, ist das ein Fehler der App: beheben, mit Test. Rechnet er nur langsam auf einem überlasteten Mac, kommt die
  Stelle mit ihrem Befund in `known` (Feld `stack`: ein Teil der Stapelzeile, Feld `why`: Befund, Feld `up_to_ms`:
  Obergrenze in Millisekunden, höchstens das Doppelte von `fail_ms`), oder `fail_ms` wird
  mit Beleg in einem eigenen PR angehoben (Plan A110: dann 20 s statt 10 s). Z158 steht absichtlich nicht in `known`: kommt
  er wieder, ist die Gruppe rot und die Lesung aller Fäden zeigt die Ursache. Ein roter Lauf wird nicht wiederholt
  (die Sperre auf den Fingerabdruck gilt wie für jeden roten Test). Ein Eintrag in `known` gilt nur bis
  zu seiner Obergrenze `up_to_ms` (Z169, seit 22.12.2026); darüber zählt dieselbe Stelle wieder („known up to … ms: …; 1x
  longer“), und ohne ganze Zahl dort gilt der Eintrag gar nicht (mit Warnung). `stack` nennt die Stelle ab dem innersten
  Rahmen ihrer Zeile, damit andere Arbeit an derselben Ansicht rot bleibt. Ein Eintrag kommt nur mit Beleg aus
  `UI_STALL_THREADS` hinein, dass die Stelle nur rechnet, und jeder angenommene Hänger ab `fail_ms` ist eine Warnung am Lauf.
- **Leer vor einem Build für Tester oder den App Store (Z395, seit 23.12.2026).** Das große Tor ist rot, solange in `known`
  (Hänger oder Main Thread Checker) ein Eintrag ohne Fuchs' Freigabe steht (`testers_ok`, seine Worte mit Datum), wie bei
  „nur melden“ (E30-15), auch wenn alle Gruppen grün sind; ebenso, wenn `mode` nicht `fail` ist oder die Datei nicht lesbar.
  Es hält schon im ersten Job an, vor jedem Mac (`ui_evidence.py testers-lists`, beide Listen), und sein UI-Tor prüft es noch
  einmal (`gate --testers`). Die Builds nur für Fuchs prüfen das nicht.
- **Bekannte Stellen (Stand 22.12.2026, eine):** Z395, erster Aufbau der Startseite (`MainTabs.init` aus `RootView.body`), bis
  15 s. Im vollen Lauf 51024167950 von #206 (Gerätegruppe, Job 157589944545) stand der Hauptfaden dort 11,8 s, in 1 von
  35 Starts. Dieser Start war schon vor dem ersten Code der App langsam: 30,8 s bis dahin (die anderen 34: 4,6 bis 8,8 s),
  dann 15,2 s Laden bei 1,85 s Rechenzeit (die anderen 0,6 bis 1,7 s bei 0,9 bis 2,3 s). Steht die Warnung an einem Lauf,
  diese Zahlen des Starts vergleichen (`UI_FACT app process …`, `UI_FACT app load …`): War er nicht langsam, ist es ein
  Befund der App. Die Last `load(1m)` taugt dafür nicht: Bei 567 und 648 starteten andere normal.
- **Rot bleibt rot, auch bei Technik-Fehlern:** Scheitert zusätzlich jeder Durchgang der Gruppe am Simulator oder an
  XCTest, ist die Gruppe trotzdem rot und nicht „kein Ergebnis“: Der gemessene Hänger ist ein Messwert der App, wie die
  SwiftUI-Warnungen aus demselben Log. Vorher hätte ein grüner zweiter Versuch per „Re-run failed jobs“ ihn verloren
  (Zweitprüfung von PR #117, M1). Dasselbe gilt für einen neuen Fund des Main-Thread-Prüfers.
- **Blinder Durchgang:** Der Log-Mitschnitt startet einmal je Durchgang, vor xcodebuild (Befund Z167). Im Mac-Beweis
  48641983678 lief der Simulator nach der Vorprüfung des Main-Thread-Prüfers nicht, als der Mitschnitt begann; er
  endete sofort und nahm nichts von der App auf. Zwei Fälle werden darum gemeldet: Steht im Systemlog der Gruppe kein
  Start der App (jeder Start schreibt seine Zeile `UI_FACT main thread checker …`) und keine Hänger-Zeile, oder endet
  der Mitschnitt eines Durchgangs vor dem Durchgang (`UI_SYSLOG_ENDED <Gruppe> <Durchgang>`, auch wenn ein anderer
  Durchgang der Gruppe aufnahm), steht `UI_HANG_UNCHECKED <Gruppe>: <Grund>` im Log, mit Warnung, aber nicht rot, wie
  eine Gruppe ohne Main-Thread-Prüfer (`UI_MTC_UNCHECKED`). Ziel: Die Wochenkennzahl zählt solche Durchgänge (bis
  dahin die Warnung am Lauf und die Zeile im Log).
- **Grenze:** Gezählt wird ein Stillstand, sobald er endet. Wird die App mitten im Stillstand beendet, fehlt seine
  Zeile `UI_MAIN_HANG`; dann zeigen nur `UI_MAIN_STALL … has not answered for …` und meist ein roter Test den Fall.
- **Stufe 2 (später, eigener Befund):** die häufigen kurzen Stellen beheben oder begründet eintragen und die Grenze
  in Schritten senken, jeder Schritt mit drei vollen Läufen als Grundlinie und eigenem Tor-PR
  (`sortly-review/bau-strecke/haenger-tor-plan-2026-12-09.md` auf dem Projektlaufwerk).

## Kurzbefund bei jedem roten Lauf (BAU-LISTE B2 #10, Fuchs 4.12.2026: „Ja 1 und 2 kann man machen“)

Ein roter Lauf soll sich mit einem Abruf erklären, ohne dass jemand lange Logs liest (das kostet Limit).

- **Wo:** am Ende jedes Test- und Bau-Jobs der Schritt „Upload Kurzbefund (only when red)“ (lokale Action
  `.github/actions/kurzbefund`, Skript `.github/scripts/kurzbefund.py`): die UI-Gruppen, „UI build“, die Kerntests auf
  Linux und macOS in `ui.yml` und `ci.yml`, die Nachtläufe (`nightly.yml`, Thread Sanitizer in `sanitize.yml`), der
  Härtetest (`ui-stress.yml`), der Release-Rauchtest von TestFlight und beide Mac-Beweise (`mac-proof.yml`). Nicht im
  Upload-Job von TestFlight (dessen Logs und Secrets bleiben dort) und nicht im Browser-Bau von `ci.yml` (kein Test).
- **Wann:** nur wenn der Job schon rot ist oder abgebrochen wurde (`if: failure() || cancelled()`). Der Schritt
  entscheidet nichts: `continue-on-error`, höchstens 3 Minuten, vor dem Hochladen der Ergebnis-Bündel; als
  „Upload “-Schritt zählt er als Maschinerie (`earlier_attempts.py`, `flaky_history.py`) und steht in
  `MAY_FAIL_STEPS` (`ui_evidence.py`, Z76).
- **Was drinsteht** (höchstens rund 60 Zeilen, Englisch wie die Logs): die Art (test red, build red, no result,
  cancelled, red without test output), die Schritte mit id, die nicht bestanden, die fehlgeschlagenen Tests mit Meldung
  und `Datei:Zeile`, Compilerfehler, gerissene Zeitgrenzen, die Urteilszeilen der Bedienungstests, die Berichte des
  Thread Sanitizers, ob ein Absturzbericht oder ein Hänger bis zur Frist im Log steht, die Hänger der App, bekannte
  Texte der Maschinerie (BEFUNDE Z22) und ein paar Logzeilen um den ersten Fehler. Wo das Log jeden Test nennt (swift
  test), dazu die Zahlen nach den Regeln der Job-Zusammenfassung (`test_summary.py`).
- **Lesen:** `gh api repos/fuxinger/albumist-ios/check-runs/<Job-Nummer>/annotations` liefert ihn als Hinweis
  „Kurzbefund …“; dazu das Artefakt `kurzbefund-<Job>` und die Job-Zusammenfassung. Ein UI-Lauf und ein Härtetest
  erklären sich am Urteil: „UI verdict“ und „UI stress verdict“ fassen alle roten Jobs ihres Laufs in einem Hinweis
  zusammen (je Job der gescheiterte Schritt und sein Kurzbefund; der Kurzbefund eines Jobs, der in einer späteren
  Wiederholung grün wurde, fällt weg) und legen das Artefakt `kurzbefund` ab. Im TestFlight-Lauf sind beide Urteile
  übersprungen; dort fasst der Job „Repeats and flaky tests“ (Linux, nach UI-Durchgang, Härtetest und Release-Rauchtest,
  nichts wartet auf ihn) alle bis dahin roten Jobs des Laufs ebenso in einem Hinweis zusammen, sobald einer davon rot
  ist (Zweitprüfung M2, 9.12.2026). Der Job hat dafür 15 statt 5 Minuten, jeder neue Schritt höchstens 3: Ein Job, dem
  die Zeit ausgeht, machte einen hochgeladenen Lauf rot.
- **Die Logs der Gruppen bleiben unberührt:** `ui_evidence.py` beurteilt eine UI-Gruppe und den Härtetest nach ihrem
  Log (ein Abbruch ohne Testergebnis ist dort „kein Ergebnis“, nicht rot; „nur melden“). Eine kopierte Logzeile nach
  den Tests könnte das ändern, und ein Hinweis steht ebenfalls im Log. Deshalb schreiben diese Jobs ihren Kurzbefund
  nur in die Zusammenfassung und das Artefakt (`--quiet`), und das Urteil gibt den Hinweis. Jede Zeile des Textes
  beginnt mit „#“, „-“, „|“, „`“ oder einem Leerzeichen, nie wie eine Logzeile. Die übrigen Jobs schreiben ihn laut ins
  Log; der Taktgeber, der das Log eines abgebrochenen Nachtlaufs liest (`conductor.red_before_cancel`), lässt ihn dabei
  weg (`kurzbefund.without`, Zweitprüfung M3): Er entsteht erst nach dem Abbruch und zitiert Dateien des Jobs, etwa die
  Kerntests auf dem Mac, die nur in `build/core.log` schreiben; ein zitiertes Rot wäre sonst ein Rot, das das Log vor
  dem Abbruch nie zeigte. So ändert der Kurzbefund nirgends ein Ergebnis.
- **Test-Maschinerie:** `ui.yml` und `ui-stress.yml` nennen das Skript und die Action; beide und, was das Skript lädt
  (`test_summary.py`), zählen damit zum Fingerabdruck aller Gruppen und des Härtetests (`ui_groups.harness_files`,
  über alle Verweise): Eine Änderung daran lässt alle Gruppen und den Härtetest neu laufen, einen vollen Lauf lang
  (Zweitprüfung K5).
- **Tests:** `.github/scripts/tests/test_kurzbefund.py` gegen gespeicherte echte Ausgaben (rote UI-Nacht 47968584243,
  „Failed to terminate“ 47733734432, 50.000er-Härtetest 47588972937, Kerntests auf Linux, Nachtlauf mit Zeitgrenze,
  Compilerfehler, kein Testergebnis, die Joblisten von Lauf 48251522500 und vom roten TestFlight-Lauf 47446098124, das
  Log des Mac-Beweises 148333595181 mit Kurzbefund) und gegen die Abläufe selbst (jeder Test-Job hat den Schritt, die
  Gruppen leise, TestFlight fasst zusammen).

## Zahlen für Morgenbericht und Kennzahl (BAU-LISTE B2 #9, Fuchs 4.12.2026: „Ja 1 und 2 kann man machen“)

Was ein Strang jeden Morgen und jeden Donnerstag Abruf für Abruf zusammensuchte, liest ein Lauf von `kennzahl.yml`
(„Kennzahl“, Skript `.github/scripts/kennzahl.py`) in einem Zug und legt es klein ab.

- **Wann:** Der Taktgeber startet ihn um 07:00 UTC (`conductor.py` `TIMETABLE`), vor dem Morgenbericht (08:45 deutscher
  Zeit) und der wöchentlichen Kennzahl (donnerstags 07:10 UTC): donnerstags über 7 Tage, sonst über den letzten Tag. Von
  Hand mit beliebig vielen Tagen: `gh api -X POST repos/fuxinger/albumist-ios/actions/workflows/kennzahl.yml/dispatches
  -f ref=main -f "inputs[days]=3"`. Nur Linux, kein Mac, kein Secret, nur Leserechte; er weicht keinem PR-Lauf.
- **Was zuerst steht:** die Grenzen der Projektvorgaben (E30-15). Jeder volle UI-Lauf eines PRs von „Ready“ (Start des
  Laufs) bis zu seinem Urteil unter 70 Minuten; jeder Lauf ab 70 Minuten steht mit Nummer da. Höchstens 1 von 10
  fertigen UI-Läufen (UI-Ablauf, TestFlight, Härtetest, je Versuch) rot ohne echten Fehler: Die roten Versuche werden
  mit den Regeln von `flaky_history.py` eingeordnet (Test rot, nur Urteil, kein Ergebnis, Maschinerie, abgebrochen).
  Sicher unecht sind „kein Ergebnis“ und Maschinerie; Test rot, nur Urteil (etwa die Sperre nach einem Rot derselben App)
  und abgebrochen muss jemand einordnen. Darum steht der Anteil als „mindestens“ und „höchstens“: über der Grenze
  („OVER“, Fuchs erfährt es sofort) nur, wenn schon „mindestens“ darüber liegt, sonst „to judge“.
  Steht ein Lauf auf zwei Seiten, liest die Kennzahl seine Jobs einmal und zählt jeden Versuch einmal.
  Bei widersprüchlichen oder abgeschnittenen Listen steht `KENNZAHL_INCOMPLETE` im Log. Ein „OVER“ bleibt bestehen,
  die übrigen Grenzen stehen dann auf „to judge“.
- **Dann:** je voller Lauf die Zeit bis zum Urteil, bis zum ersten Mac, das Warten in der Mac-Reihe (Zeile
  `MAC_QUEUE go after … min` des Plan-Jobs), der längste Mac-Job, die Mac-Minuten und der Versuch (Median, p75 und
  längster wie die Kennzahl seit A100); ein Urteil ohne Mac (Doku-PR) zählt nur mit. Die roten Versuche mit ihren roten
  Jobs; `main` (neuester Lauf je Nachtlauf, Tagesbuild und TestFlight); der neueste Build-Tag mit seinem Commit; die
  offenen PRs mit dem vollen Urteil ihres neuesten Commits und ihrem neuesten UI-Lauf; die Einträge in
  `.github/ui-report-only.json` mit den Tagen, die sie noch gelten (ein Build für Tester braucht eine leere Liste oder
  Fuchs' Freigabe je Eintrag). Nicht hier: der Mac-Leerlauf trotz bereiter Arbeit (A31, `mac_idle.py`) und die offenen
  Befunde (`BEFUNDE-STATUS.md` liegt nicht im Repository).
- **Lesen aus einem Container (drei Abrufe):** den neuesten Lauf
  (`gh api "repos/fuxinger/albumist-ios/actions/workflows/kennzahl.yml/runs?per_page=1"`), seinen Job
  (`actions/runs/<Lauf>/jobs`) und dessen Log (`actions/jobs/<Job>/logs`, die Zeilen `KENNZAHL_…`: Fenster, Grenzen, je
  voller Lauf, je roter Versuch, `main`, Build, PRs, „nur melden“); die Kopfzeile und je Grenze darüber eine Warnung stehen
  auch als Hinweise am Job (`check-runs/<Job>/annotations`). Das Artefakt `kennzahl` (`kennzahl.md`, `kennzahl.json`,
  14 Tage) und die Job-Zusammenfassung mit derselben Tabelle gibt es nur im Browser: Der Proxy der Container lässt keine
  Artefakte durch, und die REST-API gibt Job-Zusammenfassungen nicht heraus.
- **Nie rot, nie im Weg:** Nichts wird ins Repository geschrieben, nichts entschieden. Das Skript endet immer mit 0, der
  Schritt hat `continue-on-error` und 10 Minuten; das Skript hört nach 480 Sekunden oder 250 Abrufen auf und lässt 800
  Abrufe der Stunde für Plan und Tor übrig (`flaky_history.Api`). Was es nicht lesen konnte, steht im Bericht („Stopped
  early“), der Rest bleibt.
- **Vorher und nachher (gemessen 9.12.2026):** Dieselben Zahlen brauchten 35 Abrufe mit 1,45 MB Antworten (ein Tag)
  und 99 Abrufe mit 4,6 MB (eine Woche, 1,6 Minuten). Jetzt liest ein Strang drei Abrufe; die Zeilen `KENNZAHL_…` eines
  Tages sind rund 5 KB.
- **Tests:** `.github/scripts/tests/test_kennzahl.py` gegen GitHubs echte Antworten vom 9.12.2026 (roter Fall: vier volle
  Läufe ab 70 Minuten; grüne Fälle: dieselben Antworten ohne die langsamen und ohne die roten Läufe), die Grenzen an
  ihren Kanten, Abbruch nach Abrufen, Stundenrest und abgerissener Verbindung, ohne Token, die Liste „nur melden“ und
  die Einbindung in Taktgeber und Ablauf; `test_conductor.py` mit dem Termin um 07:00.

## Schritte für den Besitzer (18.11.2026)

1. Nach dem Zusammenführen: Security > Code scanning. Die ReDoS-Warnung schließt sich beim
   nächsten Scan von selbst, ebenso „Cache poisoning“ in `nightly.yml` (Ursache entfernt).
   Alte Swift-Warnungen in `App/…` aus der früheren Kategorie `/language:swift`: Security >
   Code scanning > **Tool status** > CodeQL > die Konfiguration `/language:swift` > **Delete
   configuration** (ihre Warnungen schließen sich dann). Oder jede einzeln > **Dismiss alert**
   > „Won't fix“, Begründung: „App/Albumist wird zurzeit nicht analysiert (Makros unter
   CodeQL, docs/TESTFLIGHT.md); Befund von Hand geprüft.“ Vorher kurz lesen: ein echter
   Befund dort ist weiter ein Befund, nur prüft ihn niemand mehr automatisch.
2. Falls in den Branch-Regeln (Settings > Branches oder Rules) „Analyze (swift)“ als
   Pflicht-Check eingetragen ist: entfernen, denn er läuft bei Pull Requests nicht mehr.
3. Settings > Code security > Code scanning: „Default setup“ muss aus bleiben (die Datei
   `codeql.yml` ist das „Advanced setup“; beide zugleich gehen nicht).
4. Beim ersten Lauf nach dem Zusammenführen laufen alle UI-Gruppen einmal (ältere Läufe tragen
   noch keine Fingerabdrücke). Erst danach werden Ergebnisse übernommen.

## Hochladen ohne Klick (Entscheidung Fuchs 19.11.2026; ersetzt Nr. 5 vom 18.11.)

Ein Build geht von selbst zu TestFlight, nur von `main` und nur, wenn jedes Tor seines Laufs grün
ist: CI mit seinem Tor, UI-Tests und UI-Tor, Härtetest, Release-Kurztest und die früheren Versuche
des Laufs (`earlier_attempts.py`: ein roter Test wird nie durch Wiederholen grün). Einzige Ausnahme:
ein Rot in den UI-Tests, das die Liste „nur melden, gezählt“ abdeckt; das UI-Tor zählt es als
gemeldet (Abschnitt „Nur melden, gezählt“). Keine Eingabe
überspringt eines davon. Der Upload-Job von `testflight.yml` läuft in der GitHub-Umgebung
`testflight-upload`, die nur der Zweig `main` benutzen darf. Die vier Secrets (`ASC_KEY_ID`,
`ASC_ISSUER_ID`, `ASC_KEY_P8`, `APPLE_TEAM_ID`) liegen nur dort: GitHub gibt sie allein diesem Job.
Kein anderer Job eines Workflows nennt sie (Test in `.github/scripts/tests/test_workflows.py`); die
Jobs davor brauchen sie nicht.

- **Einrichten** (einmalig, etwa 5 Minuten): `docs/launch/FREIGABE_EINRICHTEN.md`. Bis dahin
  hält jeder TestFlight-Lauf im ersten Job „Upload setup“ an (vor jeder Mac-Minute), und der
  tägliche Build startet nicht.
- **Warum der erste Job das prüft** (`.github/scripts/upload_approval.py`): nennt ein Job eine
  Umgebung, die es noch nicht gibt, legt GitHub sie ohne jede Regel an, und der Job liefe von
  jedem Zweig aus. Der erste Job lässt den Lauf darum nur weiter, wenn die Umgebung besteht und
  nur der Zweig `main` sie nutzen darf (genau eine Regel `main`; fehlt sie, oder steht dort
  „Protected branches“, ein Muster, ein zweiter Zweig oder eine Tag-Regel, hält der Lauf an). Diese
  Regel ist jetzt der einzige Zaun: wer auf `main` schreiben darf, kann hochladen; den Schutz von
  `main` stellst du in den Einstellungen ein (P5-09). Verlangt dort nichts einen Pull Request für
  `main` (weder ein Ruleset noch der klassische Zweigschutz), steht im ersten Job die Warnung
  „main ist nicht geschützt: wer auf main pushen kann, kann hochladen“ (nur eine Warnung, der
  Lauf geht weiter); kann der Lauf den klassischen Zweigschutz nicht lesen (er braucht dafür
  Admin-Rechte), sagt die Warnung das. Ist noch ein Prüfer eingetragen, steht eine
  Warnung im Lauf, und der Upload wartet weiter auf deinen Klick. Ob die alten Repository-Secrets
  gelöscht sind, kann kein Job prüfen, ohne sie zu lesen: das ist Schritt 5 der Anleitung.
- Der Upload-Job prüft zuerst, dass alle vier Secrets da sind (nur ob, nie ihren Inhalt),
  liest die früheren Versuche des Laufs, archiviert, prüft das UI-Tor direkt vor dem Upload noch
  einmal, lädt hoch und setzt „Was testen“ (höchstens 20 Minuten Warten, meist wenige).
- **UI-Tor noch einmal direkt vor dem Upload** (Z128, Prüfung C-FND06-05, 9.12.2026): Zwischen dem
  Job „UI gate“ und dem Upload liegen das Warten auf einen Mac und das Archiv (10–20 Minuten). Build 65
  (7.12.2026) lud neun Minuten nach seinem Tor hoch, während ein anderer Lauf mit demselben Schlüssel
  noch lief; ein Rot dort wäre zu spät gekommen. Der Schritt „UI gate again right before the upload“
  führt dieselben Zeilen mit denselben Eingaben noch einmal aus (`test_workflows.py` prüft, dass sie
  gleich bleiben), nach der Archiv-Prüfung und bevor der Schlüssel auf dem Mac liegt: Jedes Rot dieser
  App und ihres Testcodes seit dem Tor stoppt den Upload; ein noch laufender Job zählt wie im Tor als
  kein Ergebnis. Wiederholen kann nichts verdecken (er entscheidet nur aus den gespeicherten
  Ergebnissen, `earlier_attempts.py`). Nachgestellt am 9.12. mit Build 65s Lauf aus einem flachen
  Checkout wie im Upload-Job: grün, 39 s, 22 API-Aufrufe, 3 `git fetch`.
- **Feedback-Abruf**: `asc-feedback.yml` hat einen eigenen Schlüssel mit Rolle Developer
  (Abschnitt „Abstürze und Feedback abholen“).
- **Privates Repository** (GitHub-Hilfe „Managing environments for deployment“, gelesen am
  19.11.2026): mit GitHub Free gibt es Umgebungen, ihre Secrets und ihre Zweig-Regeln nur in
  öffentlichen Repositorys; GitHub Pro, Team und Enterprise haben sie auch in privaten. Eine
  Regel, die die API in einem privaten Repository mit Free noch zeigt, setzt GitHub nicht durch,
  und der Lauf kann den Tarif nicht lesen. Darum hält der erste Job in einem privaten Repository
  immer an (mit Hinweis auf GitHub Free), außer die Repository-Variable `UPLOAD_PRIVATE_PLAN_OK`
  steht auf `true`; die setzt der Eigentümer erst, wenn sein Tarif Umgebungen in privaten
  Repositorys hat. Dann gelten dieselben Prüfungen wie im öffentlichen Repository.

## Probe: Signieren und Hochladen ohne Mac (A221 b, E30-156, Fuchs 24.12.2026: „Ja, testen“)

Eine einzelne Probe, kein Weg zum Ausliefern und kein Tor: Nimmt Apple einen Build an, den ein Mac nur gebaut und Linux
signiert und hochgeladen hat? `testflight.yml` ist davon unberührt. Alles startet nur von Hand.

1. **Bauen:** „Mac proof“ (`mac-proof.yml`) auf `main`, `mode: archive`, `commit:` der Commit des neuesten Builds (Tag `build-<n>`). Der Mac
   archiviert mit denselben Schaltern wie `testflight.yml`, ohne Team, Commit und Nummer, und druckt die Prüfsumme (`HANDOVER`).
2. **Hochladen:** „Linux upload (probe)“ (`linux-upload.yml`), nur auf `main`, in der Umgebung `testflight-upload`:

| `step` | Was passiert |
|---|---|
| `check` | liest nur: Zertifikate, neuester Build und seine Rechte, ist `DISTRIBUTION_KEY` da; dazu jede Probe, die schon bei Apple ist, mit Empfängerkreis und Vergleich, und was aus den letzten fünf Uploads wurde, mit Apples Grund (ein abgelehnter Build taucht sonst nirgends auf) |
| `certificate` | ein Verteilungszertifikat für unseren eigenen Schlüssel und ein Profil dazu; was da ist, wird genommen, nie widerrufen. Liegt ein anderer Schlüssel als beim ersten Mal da, stoppt es, statt ein zweites anzulegen |
| `capability`, `profile` | schaltet das eine Recht aus E30-176 bei Apple ein und erneuert unsere Profile („Der KI-Chip im Hintergrund“ und „Das echte Widget“, unten) |
| `widget-look`, `widget` | was die eine Erweiterung bei Apple braucht („Eine Erweiterung in der App“, unten): erst nur nachsehen, dann nur anlegen, was fehlt |
| `sign` | trägt Nummer, Commit und die Sperre für äußere Tester ein, signiert, liest die Signatur mit eigenem Code nach und vergleicht mit dem, was Apple im neuesten Build gelesen hat: Rechte (die aus der eigenen Datei der App dürfen neu oder weg sein, der Lauf nennt sie), Mindest-iOS, SDK, Symbole; dazu das festgelegte Xcode. Lädt nichts hoch |
| `upload` | dasselbe, lädt danach hoch, wartet auf Apples Urteil und vergleicht, was Apple in beiden Builds liest |

- **Nummer:** `<neuester Build>.<n>`, zum Beispiel `120.1`. Ein echter Build hat immer eine ganze Zahl; die Probe stößt mit keinem
  zusammen und ist älter als der nächste. Ist ein neuerer Build da oder unterwegs oder läuft gerade ein TestFlight-Lauf, stoppt die
  Probe. Es gibt nur eine: Hat Apple eine angenommen, lädt `upload` keine zweite hoch.
- **Herkunft:** Das Archiv muss aus einem grünen Lauf von `mac-proof.yml` auf `main` kommen und den Commit des Tags `build-<n>` haben.
- **Schlüssel:** `DISTRIBUTION_KEY` (RSA, 2048 Bit, PEM) legt Fuchs selbst in der Umgebung ab. Apple bekommt nur die Signieranfrage.
  Eine signierte App nennt sein Team; sie wird darum nie als Artefakt abgelegt, und im öffentlichen Log stehen weder Team noch Name.
- **Antwort unklar:** Ein Schreibbefehl an Apple wird nie wiederholt. Bleibt das Ergebnis offen, ist der Lauf rot; `check` holt den
  Vergleich nach, sobald Apple den Build fertig hat. Ist er nicht nur für interne Tester, wird `check` rot, und der Build muss auf
  Fuchs' Wort in App Store Connect ablaufen.

## Ein Mac reicht: Linux signiert und lädt hoch (A221 c, E30-170, Fuchs 28.12.2026: „Ja mach vorziehen sofort schnell fetig“)

**Warum**: Bisher brauchte ein Build zwei Macs nacheinander, einen für den vollen Lauf und einen für Archiv und Hochladen. Vom Start des vollen Laufs
bis zum Hochladen dauerte das in der Mitte 108 Minuten, gerechnet sind es jetzt rund 60. Nachgemessen wird am ersten echten Build.

**Wie**:

1. **Archiv** (`ui.yml`, letzte Schritte von `mac-1` und `mac-2`; `mac_keep.py archive`): Der Mac, der im vollen Lauf eines Pull Requests nichts mehr zu
   testen hat, baut aus einer frischen Arbeitskopie das Archiv, ohne Signatur und ohne Team (`unsigned_archive.py build`, dieselben Schalter wie der
   Mac-Weg). Es liegt 7 Tage als Artefakt `unsigned-app-<Fingerabdruck der App>-<Bau-Skripte>` bereit. Das Urteil wartet nicht darauf, und ein Fehler dabei färbt
   nichts rot. Gibt es für diese App schon eins, baut niemand ein zweites. Scheitert `xcrun symbols` oder fehlt eine nicht leere
   `.symbols`-Datei, gibt der Mac kein Archiv weiter. So bleibt der Neubau möglich. Der Vergleich mit Apples letztem Build gilt weiterhin.
   Hat der erste Mac die Startmarke hinterlassen und ist sein Job ohne Archiv zu Ende, darf der letzte aktive Mac
   desselben Laufs nach allen Gruppenergebnissen übernehmen. Er verwendet die vorhandene Startmarke weiter.
2. **Suchen** (`testflight.yml`, Job `release-linux`; `archive_source.py`): Es zählt nur ein Archiv mit genau dem Fingerabdruck der App in `main`, für den
   das UI-Tor eben grüne Gruppen verlangt hat, aus einem Lauf von `ui.yml` für einen Pull Request dieses Repositorys, und nur, wenn Git bestätigt, dass
   der getestete Commit genau diese App enthält und sein Archiv mit denselben Bau-Skripten entstand wie in `main` (`RECIPE`). Baut ein Mac es noch,
   wartet der Job ab Beginn der Suche höchstens 30 Minuten. Die bisherige Bauzeit zählt dabei nicht mit.
   Auch wenn ein zweiter Mac übernimmt, beginnt die Wartezeit nicht von vorn.
3. **Signieren und hochladen** (`linux_upload.py sign`, `send`): Nummer des Laufs, Commit von `main` und „nur für interne Tester“ kommen hinein, dann
   unsere Signatur, ein eigener Leser prüft sie nach und vergleicht mit dem letzten Build, den Apple angenommen hat. Direkt vor dem Hochladen laufen
   dieselben zwei Tore noch einmal wie auf dem Mac.
4. **Apples Antwort** (Job `apple`, für beide Wege; `arrived`, `accepted`): Ein grünes Hochladen ist noch kein Build (Build 123, Z579). Der Job wartet, bis
   Apple die Datei gelesen hat, setzt „Was testen“ und ist rot mit Apples Grund, wenn Apple ablehnt. „Der Build ist da“ heißt: dieser Job ist grün.
   Apples Eintrag zum Hochladen kann auf „in Bearbeitung“ stehen bleiben, obwohl der Build schon gültig ist (Z773, Build 137: eine halbe Stunde
   gewartet, dann rot). Darum zählt auch: Apple führt den Build mit genau dieser Nummer als gültig (`VALID`). Jeder andere Stand zählt nicht.

| Ausgang von `release-linux` | Was folgt |
|---|---|
| hochgeladen | Markierung und Apples Antwort; kein Mac wird angefragt |
| Hochladen bestätigt, danach scheitert „Remove keys“ (Linux) oder „Remove key“ (Mac) | Der Job bleibt rot. Markierung und Apples Antwort folgen trotzdem. Kein zweiter Versand. |
| kein Archiv, ein Geheimnis fehlt, etwas geht vor dem Hochladen schief, oder Apple nimmt die Datei nicht an und hat sicher nichts davon | grün mit gelber Warnung, ein Mac baut und lädt hoch wie bisher (`release`, `release-more`, `release-again`) |
| ein Tor ist rot, der Build sendet seinen Bericht und die App hat nicht genau einen internen Tester (E30-162; dann die Gruppen in App Store Connect ändern und „Re-run failed jobs“), Apple hat den Build abgelehnt, oder es ist offen, ob Apple ihn hat | rot, kein Upload, auch nicht über den Mac: Dieselbe Nummer geht nie zweimal hoch |

- **Immer über den Mac:** das Tor `big` (Builds für Tester und den App Store), denn Fuchs' Ja galt seinen eigenen Builds.
- **Nie über den Mac:** eine App mit einer Erweiterung („Eine Erweiterung in der App“, unten). Solange eine in `main` ist, gibt es diese Reserve nicht.
  Darum fragt schon der erste Job des Builds, ob es das Archiv genau dieser App gibt oder ein Mac es gerade baut („Upload archive there or on its
  way“, `archive_early.py`, Z807), und stoppt sonst vor jedem Test. Am 30.12.2026 hatte Lauf 52744275565 dafür fast zwei Stunden gebraucht: Nach dem
  vollen Lauf des letzten Pull Requests war noch ein anderer nach `main` gekommen, und diese App hatte nie ein Mac gebaut. Dann braucht es
  den vollen Lauf eines Pull Requests, der alles aus `main` enthält und in dem mindestens eine Testgruppe läuft (sonst holt er keinen Mac), und nach
  dessen Merge den Build neu. Antworten GitHub oder git dabei nicht binnen 200 Sekunden, läuft der Build weiter, und `release-linux` entscheidet am
  Ende wie bisher. Der Tagesbuild versucht es jeden Morgen neu, denn ein Stopp im ersten Job zählt nicht als Test (`daily_build.py`): Bis es das
  Archiv gibt, ist er jeden Morgen nach rund zwei Minuten rot, ohne einen Mac.
- **Schalter:** `way: mac` beim Start eines einzelnen Laufs; für alles die Repository-Variable `LINUX_UPLOAD` mit dem Wert `off` (setzt nur Fuchs). Dann
  baut auch kein Mac mehr ein Archiv vorab.
- **Neues Xcode oder neues iOS:** Der Vergleich mit dem letzten Build schlägt an, der Mac-Weg baut diesen einen Build, der nächste geht wieder über Linux.
  **Mit einer Erweiterung in der App** gibt es den Mac-Weg nicht. Dann lädt Linux auch diesen Build hoch (seit 29.12.2026, für den ersten Build mit Xcode
  27.3): Nur die SDK- und die Plattform-Nummer dürfen anders sein als im letzten Build, und nur, wenn App und Erweiterung vom Xcode aus
  `.github/toolchain.json` kommen, ihr SDK zu dem iOS dort gehört und keine Beta ist. Mindest-iOS, Symbole und jedes Recht, das nicht in der eigenen Datei
  der App steht, müssen gleich sein. Der Lauf nennt es („Another Xcode“), und stoppt er, nennt er den Grund.
- **Ein neues Recht der App** hält Linux nicht auf, der Lauf nennt es („A new right“). Es muss vorher bei Apple eingeschaltet sein („Der KI-Chip im
  Hintergrund“, unten).
- **Nach einem offenen Ausgang** ist „Re-run failed jobs“ erlaubt: `send` fragt Apple zuerst nach der eigenen Nummer. Ist der Build da, geht nichts
  noch einmal hinaus, und Markierung und Apples Antwort folgen; ein liegen gebliebener Upload wird erst entfernt; klappt das nicht sicher, bleibt es rot.
  Finden wir die Nummer schon bei Apple, nennen Tag und Zusammenfassung den Versuch, der den Eingang bestätigt hat.
  Wann genau der Versand war und welches Archiv er benutzt hat, bleibt dann offen. Apples Entscheidung über den Build folgt gesondert.
  Ein Mac lädt in so einem Lauf nichts hoch (`upload_mac.py mine`). Hat Apple den Build abgelehnt, hilft nur ein neuer Lauf mit behobener Ursache.
- **Pull Requests aus fremden Konten, Doku-PRs und Dependabot:** Sie gehen im vollen Lauf den alten Weg oder brauchen keinen Mac, also entsteht kein Archiv;
  ein Build danach geht über den Mac.
- **Geprüft** von `test_archive_source.py`, `test_mac_keep.py` (`ArchiveTests`, `SettledTests`), `test_unsigned_archive.py`, `test_linux_upload.py`
  (`BuildTests`) und `test_upload_mac.py` (`LinuxWayTests`: jeder Ausgang jedes Schritts und welche Jobs danach laufen).

## Der KI-Chip im Hintergrund: ein eigenes Recht der App (E30-176, Fuchs 28.12.2026: „Ja, einbauen“; Z670)

**Warum**: Seit iOS 27 darf eine App im Hintergrund nur mit dem Recht `com.apple.developer.background-tasks.continued-processing.inference` auf Apples KI-Chip
(Neural Engine) rechnen (Versionshinweise zu iOS 27, 174796039 und 179282606). Apple verlangt dafür keinen Antrag. Ein Recht muss an vier Stellen stimmen,
sonst nimmt Apple den Build nicht oder das Recht fehlt still:

1. **App:** `App/Signing/Albumist.entitlements` (`App/project.yml`, `CODE_SIGN_ENTITLEMENTS`). Ohne die Datei ist alles wie vorher.
2. **Bei Apple eingeschaltet** für `app.albumist.ios`. Apples Schnittstelle kennt dieses Recht nicht (Liste `CapabilityType`, Version 4.6.1), nur Xcode oder
   die Webseite können es. Darum exportiert ein Mac einmal eine winzige App mit unserer Kennung und dem Recht (`app_right.py`); Xcode schaltet es dabei ein.
   Hochgeladen wird nichts, und ein neues Zertifikat verlangt niemand.
3. **Unser Profil** für das Signieren unter Linux: Das Einschalten macht es bei Apple ungültig. `linux_upload.py profile` legt es unter demselben Namen für
   dasselbe Zertifikat neu an und liest nach, dass es das Recht gibt, ebenso das der Erweiterung. Gelöscht werden nur diese zwei; Builds, die schon bei Apple sind, berührt das nicht.
4. **Mac-Weg:** Das Archiv trägt keine Signatur, und Xcodes Export gibt der App nur die Rechte, die er darin findet. `app_right.py embed` schreibt sie vorher hinein.

**Ablauf** (von Hand, nur auf `main`, wenn kein TestFlight-Lauf unterwegs ist): „Linux upload (probe)“ mit `step: capability` macht 2 und 3 nacheinander,
mit einem Mac für wenige Minuten. `step: profile` macht nur 3, falls es dort hängen blieb; `step: check` zeigt den Stand.

| Fall | Was folgt |
|---|---|
| App ohne Recht, Profil mit Recht (Reihenfolge egal) | wie bisher über Linux, die App bekommt das Recht nicht |
| App mit Recht, bei Apple noch nicht eingeschaltet | Linux stoppt vor dem Hochladen, der Mac-Weg baut; Xcode schaltet es dabei ein (danach `step: profile`) oder der Lauf ist rot |
| erster Build mit Recht | geht über Linux; der Lauf nennt das neue Recht („A new right“, seit 29.12.2026) |
| Mac kommt nicht, Export rot | nichts ist geändert oder nur 2; `capability` noch einmal starten |
| Einschalten klappt mit Xcode nicht | auf Apples Webseite: Identifiers, `app.albumist.ios`, Background Inference anhaken (nur Fuchs), danach `step: profile` |
| Profil gelöscht, neues noch nicht da | Builds gehen über den Mac-Weg, mit einer Erweiterung in der App gar nicht; `step: profile` noch einmal |
| Recht unterwegs verloren | Job „Apple's answer to the build“ bleibt grün und warnt: „A right is missing“ |

Ein weiteres Recht braucht Fuchs' Wort und eine Zeile in `linux_upload.py`, `SWITCHED_ON`; `test_linux_upload.py` hält sonst an. Geprüft von
`test_app_right.py` und `test_linux_upload.py` (`ProfileTests`).

## Eine Erweiterung in der App: das Widget (A213, E30-181, Fuchs 28.12.2026: „Ja, dann Test auf meinem iPhone“; seit 29.12.2026 A254, E30-203)

**Warum**: Ein Widget ist ein eigenes Programm in der App (`PlugIns/AlbumistWidget.appex`, Ziel `AlbumistWidget` in `App/project.yml`, Quelltext in
`App/Albumist/SunWidget/Widget`). Es braucht bei Apple eine eigene Kennung und ein eigenes Profil und wird für sich signiert. Fuchs' Ja gilt dieser einen
Erweiterung, nur in seinen eigenen Builds; ihr einziges weiteres Recht ist der gemeinsame Ordner (nächster Abschnitt).

- **Linux nimmt genau diese eine** (`linux_upload.py`, `EXTENSION`): zuerst wird sie signiert, dann die App, danach liest unser eigener Prüfer beide
  Signaturen nach. Vor dem Signieren stoppt jede andere: eine zweite Erweiterung, auch eine leere, ein Framework, eine App für die Uhr, eine
  andere Kennung oder Art, eine andere Version oder Nummer als die App, kein eigenes Profil oder das der App. Eine App ohne Erweiterung geht wie bisher.
- **Der Mac-Weg nimmt keine** (`app_right.py embed`): Xcodes Export legte sonst Kennung und Profil von selbst bei Apple an. Geht der Linux-Weg nicht
  (kein passendes Archiv, ein Profil fehlt oder ist ungültig), endet der Lauf dort rot mit dem Grund, es wird kein Mac angefragt und nichts hochgeladen
  („Upload handed to a Mac“, `app_right.py no-extension`). „Re-run failed jobs“ ist danach erlaubt.
- **Nie zu Testern, auch nicht leer**, aus drei Gründen: `.github/hidden-switches.json` nennt sie, also stoppt das große Tor vor jedem Mac; das große Tor geht
  nur über den Mac, der keine Erweiterung nimmt; und was Linux signiert, ist immer nur für interne Tester. `test_hidden_switches.py` verlangt für jede
  Erweiterung in `App/project.yml` einen Eintrag mit ihrem Startpunkt (`@main`).

**Reihenfolge**, damit `main` immer hochladbar bleibt: (1) Die Bau-Strecke zur Erweiterung kommt nach `main`, noch ohne die Erweiterung und ohne deren Zeilen in
`unsigned_archive.py`: Diese Änderung berührt keinen Fingerabdruck, sie braucht also keinen Mac. (2) `widget-look`, dann `widget`: Scheitert das, betrifft es
keinen Build. (3) Ein Build ohne Erweiterung ist über Linux bei Apple gültig geworden, mit allen Rechten der App (E30-176) und dem heutigen Xcode. (4) Erst dann kommt die Erweiterung selbst nach `main`, wenn das Archiv ihres vollen Laufs da ist (`unsigned-app-…`), danach der
Build. Bis Apple ihn gültig nennt, kommt keine andere Änderung der App nach `main`.

**Rückweg**, wenn der Build mit ihr scheitert: diesen zweiten Pull Request ganz zurücknehmen, die Bau-Strecke aus dem ersten bleibt. App und Testgruppen
haben dann wieder genau ihre alten Fingerabdrücke, also zählen der grüne volle Lauf davor und 7 Tage lang sein Archiv, und der Mac-Weg steht wieder offen.
Kennung und Profil bleiben bei Apple und stören keinen Build.

**Bei Apple anlegen** (von Hand, nur auf `main`, „Linux upload (probe)“): `step: widget-look` liest nur und sagt, was fehlt. `step: widget` legt an, was fehlt:
die Kennung `app.albumist.ios.widget` und das Profil „Albumist Linux upload widget (A213)“ für unser eines Zertifikat, je ein Versuch, nie neben einem
TestFlight-Lauf, auch nicht bei „Re-run failed jobs“. Geändert oder gelöscht wird nie etwas. Das Profil der App muss vorher gültig und nachher dasselbe sein.

| Fall | Was folgt |
|---|---|
| Kennung oder Profil ist schon da und stimmt | es bleibt, nur das andere wird angelegt |
| etwas ist da und stimmt nicht (andere Art, anderes Team, anderes Zertifikat, ungültig) | rot, nichts wurde geändert |
| Apple lehnt ab oder antwortet nicht | rot, kein zweiter Versuch; `widget-look` sagt, was bei Apple steht |
| Build mit Widget, aber noch kein Profil | Linux stoppt vor dem Hochladen, kein Mac wird angefragt: rot, nichts hochgeladen |

**Bleibt nur in Fuchs' Builds**, bis ein eigener Pull Request das Widget für alle öffnet; was dazugehört, steht im Eintrag der Liste. Geprüft von
`test_widget_upload.py`, `test_app_right.py`, `test_unsigned_archive.py`, `test_hidden_switches.py` (`ExtensionTests`) und `SunWidgetSourceTests` (Linux).

### Das echte Widget und sein gemeinsamer Ordner (E30-203, vorbereitet 28.12.2026)

Das echte Widget zeigt Fotos, die die App ihm hinlegt. Beide lesen dafür denselben Ordner auf dem iPhone, bei Apple „App Group“ genannt:
`group.app.albumist.ios`. Das ist für beide Programme ein Recht (`com.apple.security.application-groups`), und zwar eine Liste statt an oder aus.
Was jedes verlangt, steht in `App/Signing/Albumist.entitlements` und `App/Signing/AlbumistWidget.entitlements`, was es höchstens verlangen darf, in
`linux_upload.py` (`MAY_ASK`). Die zweite Datei gibt es erst mit dem echten Widget; ohne sie gilt alles oben unverändert.

**Reihenfolge**, damit `main` immer hochladbar bleibt:

| Schritt | Wer | Was |
|---|---|---|
| 1 | Strang | Diese Skripte kommen nach `main`. Kein Fingerabdruck ändert sich, kein Mac läuft. Danach einmal „Linux upload (probe)“, `step: check`: Nimmt Apple die neue Frage „App Groups an?“ an? |
| 2 | Fuchs | Apples Website, rund 5 Minuten, während kein TestFlight-Lauf unterwegs ist: „Identifiers“, dort eine „App Group“ `group.app.albumist.ios` anlegen; dann bei `app.albumist.ios` und `app.albumist.ios.widget` „App Groups“ einschalten, „Configure“, den Ordner anhaken, speichern. Apples Schnittstelle kann beides nicht |
| 3 | Strang, sofort danach | „Linux upload (probe)“, `step: profile`: Apple macht mit Schritt 2 unsere Profile ungültig, dieser Schritt macht beide neu und liest nach, was sie geben. Bis dahin geht gar kein Build zu Apple, auch keiner ohne das Widget. `step: check` zeigt den Stand, ohne etwas zu ändern |
| 4 | Strang | Das Widget mit beiden Dateien kommt nach `main`, wenn das Archiv seines vollen Laufs da ist. Der Build geht über Linux |

- **Schritt 2 nur halb gemacht** (nur eine Kennung, oder der Ordner nicht angehakt): `step: profile` macht trotzdem beide Profile neu, damit Builds ohne das
  Widget sofort wieder gehen, und wird rot mit dem, was auf der Website fehlt. Danach Schritt 3 noch einmal.
- **Ist der Ordner nirgends an** (nicht gespeichert), bleibt der Schritt grün und sagt es bei beiden Profilen („the shared folder is not on“).
- **Rückweg:** auf der Website „App Groups“ bei beiden Kennungen ausschalten, dann `step: profile`. Der Ordner selbst stört keinen Build.
- **Ein neues oder weggefallenes Recht aus der eigenen Datei hält Linux nicht mehr auf.** Vorher verlangte der Vergleich mit dem neuesten Build genau dieselben
  Rechte; der erste Build mit einem neuen Recht brauchte darum den Mac-Weg, den eine App mit Erweiterung nicht hat. Jetzt nennt der Lauf den Unterschied
  („A new right“, „A right is gone“). Jedes andere Recht muss weiter gleich sein.
- **Der Mac-Weg nimmt auch dieses Widget nicht.** Vor dem ersten Build für Tester und für den App Store, die nur über ihn gehen, braucht er einen eigenen
  Pull Request (Entwurf liegt beim Strang) und einen Kurzbeweis auf dem Mac, der nichts hochlädt: Xcodes Export mit zwei Programmen und einem Ordner ist unbewiesen.
- **Vor dem Signieren stoppt:** ein anderer Ordner, nur eins der beiden Programme mit dem Ordner (das Widget bliebe leer), ein Profil ohne ihn. Ein Ordner,
  der nur im Profil steht, kommt nie in die Signatur.
- **Fehlt einem Programm sein Recht in dem, was Apple gelesen hat,** warnt der Job „Apple's answer to the build“; der Build bleibt gültig.
- **Geprüft** von `test_shared_folder.py`. Mit rcodesign 0.29.0 und einem Wegwerf-Schlüssel am 28.12.2026 auf Linux beide Programme echt signiert und
  nachgelesen. Unbekannt bis zum ersten Build: wie Apple die Liste in seiner Antwort schreibt; gezählt wird nur, ob der Name ganz darin steht.

## Zwei Tore: täglicher Build und Build für Tester (Entscheidung Fuchs 18.11.2026, Nr. 10)

Seit 23.12.2026 gilt für alles, was nur Fuchs bekommt, das noch kleinere Tor im Abschnitt „Kleines Tor, solange nur Fuchs testet“ (A184).
Die Spalte „Kleines Tor“ dieser Tabelle gilt wieder, wenn der Schalter dort auf `full` steht; dann gehört auch `undo` dazu.

| | Kleines Tor: täglicher Build, nur für dich | Großes Tor: Tester und App Store |
|---|---|---|
| Start | jeden Morgen um 03:30 UTC von selbst (`daily-build.yml`), wenn sich die App geändert hat; nach dem Merge eines Pull Requests mit dem Label `build` (Abschnitt „Von selbst zusammenführen und bauen“); von Hand: TestFlight > Run workflow, **gate** `small` | von Hand: Actions > TestFlight > Run workflow, **gate** `big` (Vorgabe) |
| CI | Regeln, Kern-Tests Linux, iOS-Bau mit Kern- und App-Tests auf dem Mac | gleich |
| UI-Tests | nur die Gruppen `flow-full` (ganzer Ablauf mit Video; seit 2.12. auch die Über-Seite, Show test4, rund 1 Minute: A100 1d; seit A176 auch die Karte mit Film und Reisepass, rund 8,5, dafür ohne die Leistungsmessungen, 6,5) und `contrast` (Apples Audit einmal auf dem kleinen iPhone; bis S5, 29.11., auch `accessibility`), je Job rund 35–45 Minuten, nebeneinander, nach CI; seit E30-33 (1) nur die davon ohne Grün für genau diese App und ihren Testcode (`auto flow-full contrast`, Absatz unter der Tabelle) | alle Gruppen (`auto`: jede ohne Grün für genau diese App und ihren Testcode) |
| UI-Tor | diese zwei Gruppen grün für genau diese App und ihren Testcode, keine davon je rot dafür (ein Rot, das `.github/ui-report-only.json` ganz erklärt, zählt als „reported only“, seit 2.12.2026 auch hier) | alle Gruppen, gleiche Regeln; dazu sind `.github/ui-report-only.json` und die angenommenen Hänger (`known` in `.github/hang-gate.json`, Z395) leer, oder Fuchs hat jeden Eintrag für Tester freigegeben (`testers_ok`; `ui_evidence.py gate --testers`, Entscheidung Fuchs 1.12.2026, E30-15) |
| Härtetest 10.000 Fotos | ja (vor jedem Upload: Regel 17.11., Entscheidung 4), neben CI (A166, 22.12.2026) | ja |
| Release-Kurztest | ja (P5-03: die Release-Fassung einmal gestartet), daneben | ja |
| Bis zum UI-Tor, ohne Warten auf Macs | 50–67 Minuten (A166: CI und Härtetest nebeneinander; vorher 85–133), wenn beide UI-Gruppen übernommen sind | 2–2,5 Stunden (ohne UI-Gruppen wie das kleine Tor) |
| Hochladen | von selbst, wenn alles grün ist (seit 19.11.2026; jeden Tag, an dem sich die App geändert hat) | von selbst, wenn alles grün ist (seit 19.11.2026) |
| Erkennbar an | Laufname „TestFlight daily build (small gate, only for the owner)“, Nachricht des Tags, letzte Zeile von „Was testen“ | Laufname „TestFlight“ |
| Für wen | nur dich (interne Tests); App Store Connect sperrt ihn für externe Tester und die Einreichung (seit 1.12.2026, A85) | Tester und App Store |

### Von selbst zusammenführen und bauen (A221, E30-170, 28.12.2026)

Zwischen dem grünen Urteil und dem Start des Builds lagen im Mittel 8 Minuten Handgriffe, bei Build 121 waren es 18. Beides geht
jetzt ohne einen Strang, der gerade hinsieht, aber nur für einen Pull Request, den sein Strang vorher ausdrücklich anmeldet:

1. **Zusammenführen:** Nach „Ready“, wenn nichts mehr nachkommt und die nötige Zweitprüfung bestanden ist, schaltet der Strang
   GitHubs eigenes automatisches Zusammenführen ein: `gh api -X PUT repos/fuxinger/albumist-ios/pulls/<n>/ccr/auto_merge -f
   merge_method=squash`. GitHub führt zusammen, sobald alle Pflichtprüfungen des Rulesets „main schützen“ auf dem Kopf-Commit grün
   sind, und nie vorher. Das Merge-Tor ist dasselbe wie von Hand; ein neuer Commit muss wieder grün werden.
2. **Bauen:** Hat der Pull Request beim Merge das Label `build`, startet `build-after-merge.yml` danach TestFlight mit dem kleinen
   Tor, nach denselben Regeln wie morgens (`daily_build.py`: kein zweiter Lauf neben einem laufenden, kein zweiter Build derselben
   App). Zwei solche Merges und der Morgenlauf gehen nacheinander (eine Gruppe, `daily-build`), beurteilt wird immer das neueste
   `main`. Startet nichts (zum Beispiel, weil der Build davor noch läuft), steht der Grund als Warnung am Lauf „Build after
   a merge“; antwortet GitHub nicht, ist er rot. Der Strang sieht nach dem Merge darum einmal dort nach. Ohne das Label startet ein
   Merge nichts. Der Auslöser ist `pull_request` (geschlossen), nicht `push`: Eine Squash-Nachricht enthält alle Commit-Texte, und ein
   `[skip ci]` darin hält jeden Push-Ablauf auf (so bei #253, #257 und #263); hier zählt nur der Kopf-Commit. Fehlt der Lauf
   nach dem Merge ganz, trug der Kopf-Commit `[skip ci]`: Build von Hand starten. `pull_request_target`
   geht nicht: GitHub blockiert es seit 2.12.2026 in öffentlichen Repositories, der Lauf endet rot ohne einen Job (28.12.2026, nach #277).

Ein Strang ohne Zweitprüfung, die CLAUDE.md verlangt, meldet nichts an: GitHub prüft das nicht. Das große Tor startet immer von Hand.

**Tagesbuild übernimmt ein Grün** (E30-33 (1), P1, Fuchs 2.12.2026 „Ja, alle drei“): Bis dahin liefen `flow-full` und
`contrast` in jedem Tagesbuild neu, auch wenn genau dieser Stand im vollen Lauf seines Pull Requests schon grün war
(rund 60 Mac-Minuten je Build; in den 7 Tagen bis 2.12. hätten 5 von 8 Tagesbuilds alles übernehmen können, 1 einen
Teil; nachgespielt an den Tagesbuilds 46 bis 53). Seitdem plant der UI-Ablauf des kleinen Tors `auto flow-full contrast`
(`ui_evidence.py plan`): Es läuft nur die der zwei Gruppen, die für genau diese App und ihren Testcode kein Grün hat
oder dafür rot war. Das UI-Tor prüft beide wie vorher, aus diesem Lauf oder einem früheren; Härtetest,
Release-Kurztest und Upload-Bedingungen bleiben. Laufen beide nicht, plant der UI-Ablauf nichts, und kein Mac startet
für ihn. Das große Tor übernimmt ein Grün so schon seit 20.11.

Restgefahr (Zweitprüfung P1, M1; Befund Z100): Der Tagesbuild war bis dahin eine zweite Stichprobe dieser zwei Gruppen.
Nachts laufen sie nicht (der einzige nächtliche UI-Lauf ist `large-library`), also sieht ein Test, der nur manchmal
scheitert, nach P1 nur noch den vollen Lauf seines Pull Requests; ist der grün, übernimmt der Tagesbuild. Ein Grün
zählt nur, wenn das UI-Tor den Commit des früheren Laufs holen kann (`git fetch`); scheitert das Holen, meldet das Tor
„no green full result“ und einen grünen Job, „whose name does not match its commit“, und der Tagesbuild ist rot ohne
Testfehler. Das ist Technik (ein Download): „Re-run failed jobs“ für das UI-Tor (Zweitprüfung P1, K1).

Builds aus dem kleinen und dem schnellen Tor sperrt App Store Connect für externe Tester und die Einreichung: der
Export setzt bei beiden `testFlightInternalTestingOnly` (beim kleinen Tor seit 1.12.2026, A85, Prüfbefund P-01; vorher
hielt nur eine Absprache den Tagesbuild von Testern fern, und er ist meist der neueste in der Liste). An Tester und in
den App Store geht nur ein Build des großen Tors.

Prüfliste vor einem Build (E30-26, Punkt 3, Fuchs 2.12.2026): Die ganze Liste „Vor jedem Build“ der Projektvorgaben
(Bildschirmfotos jeder Phase, Durchgang wie ein neuer Nutzer, hell, dunkel, größte Schrift, kleines und großes iPhone,
Apples automatische Barrierefreiheits-Prüfung, 5-Minuten-Prüfliste) gilt vor jedem Build des großen Tors, also für Tester
und den App Store. Der Tagesbuild (kleines Tor, nur für Fuchs) startet von selbst und behält seine automatischen
Prüfungen (Tabelle oben), den Härtetest mit 10.000 Fotos und die 5-Minuten-Prüfliste für Fuchs; die übrigen Punkte der
Liste verlangt er nicht. Für Tester ändert sich nichts.

### Kleines Tor, solange nur Fuchs testet (A184, E30-123, Fuchs 23.12.2026, 02:48: „Ja“)

Fuchs sagte Ja zu diesem Vorschlag: „Vor deinem Build muss nur noch grün sein: alle Linux-Tests, dass die App baut, und der große
Durchgang auf dem Mac, der auch Alben anlegt und rückgängig macht. … Alles andere läuft einmal pro Nacht … Vor dem ersten Build für
Tester gilt wieder das volle Programm.“ Es gibt dafür **einen Schalter**: `"merge_gate"` ganz oben in `.github/ui-groups.json`. Nur das
genaue Wort `"small"` stellt das kleine Tor; fehlt die Zeile, steht dort etwas anderes oder ist die Datei nicht lesbar, gilt das volle.

| Mit dem Schalter auf `small` | Pflicht | Einmal pro Nacht auf `main`, hält nichts auf |
|---|---|---|
| Pull Request, „UI verdict (full)“ (der Name bleibt, damit der Schutz von `main` gleich bleibt) | „Core tests (Linux)“, „UI build“, die Gruppen `flow-full` und `undo`; dazu wie immer App-Regeln, SwiftLint und CI auf Linux | `flow-other`, `device`, `contrast`, `large-library` und „Core and app tests hard (macOS)“ (`ui.yml`, 02:10 UTC) |
| `main` nach dem Merge | Linux | der Mac-Job von CI entfällt (`changes.py`) |
| Fuchs' Build (`small`, auch der Tagesbuild) | CI auf Linux, `flow-full` und `undo` grün für genau diese App und ihren Testcode, aus diesem Lauf oder übernommen (seit A189 auch die Kerntests, aus CI auf `main` oder, seit A190, des Pull Requests, unten) | der Mac-Job von CI, der Härtetest mit 10.000 Fotos (`ui-stress.yml`), der Release-Kurztest, Thread Sanitizer (seit A189), Tempo und langsame Bedienungstests (`nightly.yml`) |
| Fuchs' Sofort-Build (`owner`) | dieselben, aus früheren Läufen | dieselben; sie werden nur genannt |
| **Build für Tester und den App Store (`big`)** | **alles wie bisher; dieses Tor liest den Schalter nicht** | nichts |

- **Die zwei Gruppen**: `flow-full` ist der Hauptablauf (Analyse, alle Alben anlegen, Länder-Alben, abgebrochener Plan), `undo` alles, was
  Alben zurücknimmt oder einen unterbrochenen Plan fortsetzt (Rückgängig aus dem Verlauf, „Löschen“ abgelehnt oder nicht beantwortet,
  weiter oder zurück nach einem Abbruch, ein Album entfernen). Zwei statt einer: Der Hauptablauf macht aus jeder Reise ein Album, danach
  hat die Demo-Mediathek keine zwei unsortierten Fotos mehr, die `undo` für seine Pläne braucht. Sie laufen nebeneinander, die längere
  bestimmt die Zeit (erwartet rund 28 und 19 Minuten je Job, gemessen wird im ersten Lauf). Welche Tests hinein müssen, hält
  `test_ui_tests.py` mit Namen fest.
- **Kein Bildschirm wird doppelt geprüft** (28.12.2026): `test1_FullFlow` rief Apples Barrierefreiheits-Prüfung auch auf fünf Bildschirmen
  auf, die `AccessibilityUITests/test6` (Gruppe `contrast`) hart prüft: Willkommen, Startseite, Vorschläge, ein Vorschlag, Plan. Im
  Hauptablauf standen ihre Funde nur im Log. Das waren 146 der 1.201 Sekunden von `flow-full` (Lauf 52196043434); sie entfallen dort.
  Die zehn Prüfungen auf Bildschirmen, die `test6` nicht öffnet, bleiben.
- **Die Nacht wird nie von selbst grün**: „UI verdict (night)“ ist rot, wenn eine Gruppe oder „Core and app tests hard (macOS)“ rot,
  abgebrochen oder ohne Mac ist. Kommt der ganze Lauf nicht oder bricht er ab, sagt es der Taktgeber (`CONDUCTOR_MISSED`,
  `CONDUCTOR_YIELD`). Ein Rot der Nacht ist ein Befund für die Liste und bleibt es bei gleichem Stand auch in der nächsten Nacht, seit dem
  Nachtrag aus der Zweitprüfung auch bei „Core and app tests hard (macOS)“ (vorher zählte dort nur der letzte Lauf). Die Urteile der Pull
  Requests und das Tor des Builds nennen jedes Rot der Nacht mit Link („red at night“), sperren aber nicht.
- **Ein geänderter Test muss sich bauen lassen**: Ändert ein Pull Request nur Bedienungstests einer Nacht-Gruppe, läuft keine Gruppe, aber
  „UI build“ (3 bis 4 Minuten auf einem Mac), und das Urteil verlangt ihn grün (`ui_evidence.py needs_build`). Dasselbe gilt für die
  App-Tests (`App/AlbumistTests`, Z507): Ändern sich sie, die App oder `ui.yml`, übersetzt „UI build“ sie mit (`needs_app_tests`, Zeile
  `APP_TESTS_BUILD` im Log mit der Dauer); ausgeführt werden sie weiter nachts. Bis zum 23.12.2026 fiel das erst nachts auf: Zwei Zeilen aus
  #227, die sich nicht übersetzen ließen, kamen so nach `main`. Bekannte Grenze: Sind alle Gruppen für diese App schon grün und kommt nur
  aus `main` ein neuer App-Test dazu, der nicht zu ihr passt, läuft kein Bau, und erst die Nacht zeigt es. Sonst kostete jede Notiz nach
  dem vollen Lauf noch einmal einen Mac.
- **Hinweis am Pull Request, welche Nacht-Gruppen er trifft** (Befund Z592, 27.12.2026): Die Nächte ab dem 24.12.2026 waren rot, weil
  Startseite, Weltkugel, Reisepass und Ergebnisseite sich geändert hatten und die Tests der Nacht noch die alten Bildschirme kannten;
  am Pull Request sagte das niemand. Der Schritt „Night-only UI tests this change may touch“ in „App rules and strings“
  (`night_hint.py`) nennt jetzt die Gruppen, deren Tests eine Kennung neben den geänderten Zeilen benutzen, die kein Test des Pull
  Requests benutzt (Zeilen `NIGHT_HINT`, ein Hinweis an den Prüfungen, ein Absatz in der Zusammenfassung). Er ist nie rot. Dann vor dem
  Zusammenführen die genannten Testdateien ansehen und im Zweifel nur diese Gruppen auf dem Zweig starten (`ui.yml`, Feld `groups`).
  Grenze: Eine Änderung ohne Kennung in der Nähe (zum Beispiel eine Regel, welche Reise oben steht) sieht er nicht.
- **Zurück auf das volle Tor** (vor dem ersten Build für Tester): `"merge_gate": "full"` in einem eigenen PR. Sein voller Lauf holt alle
  Gruppen nach, die für diesen Stand kein Grün haben. Der Schalter ändert keinen Fingerabdruck: Was nachts grün war, gilt weiter, was rot
  war, sperrt dann wieder. Das große Tor verlangt auch ohne diesen PR alles, und ein stehendes Rot von „Core and app tests hard (macOS)“ für
  diese App und ihre Tests sperrt es ebenso.
- **Geprüft** von `test_small_gate.py`: jedes Tor mit beiden Stellungen des Schalters, je Rot, Abbruch und „kein Mac“ im Pflichtteil.
- **Vor Fuchs' Build läuft kein Linux-Test zweimal** (A189, E30-125, Fuchs 23.12.2026, 06:29: „Aber das muss trotzdem auf jeden Fall
  schneller werden“, „Nicht nur den schnelltest“; Anlass: Build 105, Lauf 51244689994, war nach 71 Minuten rot, weil Thread Sanitizer auf
  einem langsamen Rechner nicht in 60 Minuten fertig wurde). Nur in seinem eigenen Build mit dem kleinen Tor:
  - **Thread Sanitizer** läuft einmal pro Nacht auf `main` und hält den Build nicht mehr auf (vorher 40 bis 71 Minuten je Build). Weil
    er nur noch nachts läuft, hat er dort einen eigenen Lauf (`sanitize.yml`, 01:10 UTC): Er braucht keinen Mac und weicht deshalb
    keinem Pull Request. Ein Rot der Nacht ist ein Befund, und Fuchs erfährt es sofort.
  - **„Core tests (Linux)“** (15 bis 20 Minuten) übernimmt der Job „Upload setup“ (`owner_gate.py linux`), wenn sie samt Lasttest
    (20.000 und 100.000 Fotos) für genau diese Dateien (derselbe Git-Baum, nicht nur dieselbe App) schon mit harten Zeitgrenzen grün
    waren: in CI auf `main` direkt nach dem Merge, in einem früheren TestFlight-Lauf oder, seit A190, in CI des gerade
    zusammengeführten Pull Requests. Dort melden die Zeitgrenzen nur; der Schritt „Time limits held on <Merge-Commit>“ läuft nur,
    wenn alles grün war und keine einzige Grenze überschritten wurde, und nur er zählt, zusammen mit dem grünen vollen UI-Lauf desselben
    Kopfes. Es zählt nicht, wenn CI auf diesem Zweig in den letzten drei Tagen irgendwo rot war oder eine Zeitgrenze riss (auch an einem
    anderen Commit, in einem ersten Versuch, in einem abgebrochenen Lauf oder von Hand gestartet) oder wenn CI für diesen Kopf irgendwo rot war oder noch läuft. Liegt nach dem Merge genau dieser Stand in `main`, wartet der Build auf nichts mehr (Build 108, 23.12.2026: 13 von 31
    Minuten Warten auf den Lasttest, den der Pull Request eine Stunde vorher schon bestanden hatte).
  - Fehlt dieses Grün (etwas davon trifft zu, oder `main` hat inzwischen andere Dateien) und läuft CI auf `main` noch, reicht für den
    Start das Grün des vollen oder nächtlichen UI-Laufs (ohne Lasttest); direkt vor dem Hochladen wartet der Build dann auf CI, höchstens
    12 Minuten (`linux --last`). Ohne deren Grün, nach einem Rot oder wenn GitHub nicht antwortet, wird nicht hochgeladen. Dann in diesen
    Minuten nichts anderes nach `main` bringen: Ein neuer Push bricht CI ab, und der Build muss neu starten.
  - Läufe aus einem Fork und reine Doku-Läufe zählen nicht. War für diese App und diese Kerntests irgendein UI-Lauf, TestFlight-Lauf oder
    CI auf `main` rot (auch ein Commit, den git nicht lesen kann; so weit zurück, wie GitHub Läufe behält), oder gibt es kein solches Grün,
    laufen sie wie vorher im Build selbst. Auch bei einem CI-Handstart auf `main` sperrt ein roter Kerntest die Übernahme und nach einer
    Übernahme das Hochladen. Beim kleinen Tor sperrt er auch den Sofort-Build, außer Fuchs nimmt ihn als `core-linux` ausdrücklich an.
    Das Grün eines solchen Handstarts wird nicht übernommen.
  - App-Regeln (rund 1,5 Minuten) laufen weiter in jedem Build.
  Für Tester und den App Store (`big`) und für das schnelle Tor ändert sich nichts.

### Ein Mac, den wir haben, wird nicht zurückgegeben (A186, Fuchs 23.12.2026, 04:30: „Wir müssen du mac Logik von Github durschauen“)

**Warum**: GitHub sucht für einen Job sofort, nach 5 und nach 10 Minuten einen freien Mac und bricht ihn nach 15 ab (1.005 Anfragen seit
1.12.2026, `sortly-review/bau-strecke/mac-warten-2026-12-23.md`). Bisher fragte jeder Teil einzeln an. In Lauf 51229408459 bekam der
UI-Build seinen Mac erst im dritten Versuch, gab ihn nach vier Minuten zurück, und beide Gruppen warteten danach 25 Minuten.

**Wie**: Ein Pull Request mit dem kleinen Tor fragt zwei Macs gleichzeitig an (`mac-1`, `mac-2`; bei nur einer Gruppe einen). Beide tun
dasselbe: Sie nehmen sich, was noch offen ist, das Längste zuerst. Wer zuerst kommt, baut. Kommt der andere währenddessen, nimmt er sich die
längere Gruppe und startet schon seinen Simulator; wer gebaut hat, nimmt danach, was übrig ist. Kommt nur einer, macht er alles nacheinander.
Solange ein Mac fehlt, wird er nach 2,5, 10,5 und 13 Minuten nachgefragt (nächster Absatz, nur in Versuch 1); danach gilt der Neustart des
ganzen Laufs wie bisher.

**Versetzt fragen** (A248, 28.12.2026; bis dahin eine zweite Anfrage nach 6 Minuten): Jeder Blick von GitHub ist eine eigene Ziehung, und seit
dem 22.12. trifft nur etwa jeder vierte. Darum schaut jede weitere Anfrage dann, wenn keine andere schaut: `mac-more`, `mac-more-third` und
`mac-more-fourth` warten auf Linux bis 2,5, 10,5 und 13 Minuten nach der ersten Anfrage (`mac_keep.ROUNDS`) und fragen genau so viele Macs
nach, wie noch fehlen; sind alle da, endet die Kette. Durchgerechnet auf zwei Wegen: mit den Phasen der Aufzeichnung bis 23.12. (`mac_waits.py`)
sind neun von zehn Läufen nach 39 statt 43 Minuten fertig, mit der Trefferquote seit 22.12. (24 bis 28 von 100 je Blick) nach 45 bis 48 statt
57 bis 62, und „gar kein Mac“ fällt von 2 bis 4 auf unter 1 von 100 Läufen. Dafür fragt ein Lauf auf knappen Tagen rund ein Drittel öfter an,
weiter weniger als vor A186. Nur was fehlt und nicht immer zwei: Das kostet nach derselben Rechnung unter einer Minute und halbiert die Macs,
die umsonst kommen. Grenze: Auf knappen Tagen hält etwa jeder vierte volle Lauf eine Zeit lang alle fünf Plätze des
Kontos, meist einen Mac und vier wartende Anfragen, im Mittel 4 und höchstens 7 Minuten (nachgespielt in der Zweitprüfung); ein Build, der
genau dann fragt, wartet so lange mit. Der Schalter für alle weiteren Anfragen ist die Repository-Variable `UI_REPLACE_LOST` (`off`).

**Drei oder vier Gruppen statt zwei: gemessen und nicht gebaut** (A188, 30.12.2026). Eine weitere Gruppe kostet rund 8,5 Minuten, nicht 2,5 wie
zuerst angenommen: Simulator löschen und neu starten 4,5, Anfang und Ende der Tests 2,6, der erste Test auf einem frischen Simulator 1,5
länger (13 grüne volle Läufe seit 28.12.). Mit den Ankunftszeiten der Macs in den 12 vollen Läufen seit 28.12. 12:41 (ein dritter kam in 3 von 12)
ist der letzte Test im Schnitt nach 39 Minuten fertig, mit drei Gruppen nach 45, mit vier nach 48. Die zwei Gruppen von heute sind für zwei
Macs fast gleich lang, weil der Mac, der baut, später anfängt. **Wann es sich lohnt**: wenn der dritte Mac fast immer binnen 5 Minuten nach dem
zweiten kommt; dann sparen drei Gruppen mit drei Anfragen 1 bis 2 Minuten, und 4 bis 5, wenn GitHub alle drei sofort gibt. Die Aufteilung dafür und
die Rechnung: `sortly-review/bau-strecke/mac-warten/testgruppen-gemessen-2026-12-30.md`.

**Durchgerechnet** mit allen 2.190 Anfragen seit 13.11.2026 (`mac_waits.py`, „Wie GitHub die Macs vergibt“; Bau, Tests und Warten). Nachgemessen wird
am ersten echten Lauf.

| | Mitte | neun von zehn | 99 von 100 | Anfragen je Lauf |
|---|---|---|---|---|
| Tage mit wenig Macs, vorher | 32 min | 59 min | 106 min | 3,5 |
| Tage mit wenig Macs, jetzt | 31 min | 43 min | 70 min | 2,5 |
| übrige Tage, vorher | 28 min | 34 min | 64 min | 3,1 |
| übrige Tage, jetzt | 28 min | 34 min | 44 min | 2,1 |

- **Nie zwei gleiche Teile zugleich**: Ein Mac nimmt sich eine Arbeit, indem er das Artefakt `ui-take-<Arbeit>-attempt-<n>` hochlädt. Jeden
  Namen gibt es je Lauf nur einmal, GitHub lehnt den zweiten ab (`mac_keep.py ask`).
- **Je Gruppe ein eigenes Ergebnis mit ihrem Fingerabdruck**: der Job `kept` auf Linux unter dem gewohnten Namen „UI <Titel> [<Gruppe> app …
  tests …]“. Sein Schritt „Run UI tests“ druckt die Ausgabe des Macs und endet wie die Tests dort; `ui_evidence.py` liest ihn wie jede Gruppe.
- **Ein Rot bleibt rot**: Eine Gruppe mit fertigem Ergebnis testet in diesem Lauf niemand noch einmal. Von mehreren zählt das rote, auch ein
  abgebrochenes, in dem schon ein Test gescheitert war; jeder Mac legt seines unter eigenem Namen ab (`…-attempt-<n>-by-<job>`). Ging der Mac
  mitten im Test verloren, zählt, was in seinem Log steht; fehlt es, rot, bis Fuchs die Nummer des Mac-Jobs in
  `.github/ui-evidence-unreadable.json` freigibt (A51). Ohne Ergebnis gibt es keinen Job, und das Urteil ist rot („missing“).
- **Danach das Archiv** (A221 c): Wer nichts mehr zu testen hat, baut das Archiv für den Build („Ein Mac reicht“). Darum wartet der Job
  `mac-results` selbst auf die Ergebnisse der Gruppen (`mac_keep.py settled`, alle 30 Sekunden) und nicht auf das Ende der Macs. Fehlt am Ende ein
  Ergebnis, ist er rot, und „Re-run failed jobs“ holt nur diese Gruppe nach.
- **Zwei Läufe mit demselben Stand zugleich**: Der Job einer Gruppe erscheint erst, wenn jede Gruppe seines Laufs ein Ergebnis hat. Hat dort ein Mac
  eine Gruppe nicht grün beendet, bleibt das Urteil offen und die Freigabe gesperrt („UI red not settled“). Scheitert der Download des
  Ergebnisses, gilt das auch im eigenen Lauf. Erst wenn der Gruppenjob desselben Laufs das Ergebnis auswertet, entscheidet der Befund.
  Geht der Mac mitten im Test verloren, lässt GitHub dessen Schritt für immer offen stehen (Lauf 52896811600, 31.12.2026); auch das
  sperrt. Das Log eines verlorenen Macs holt ein eigener Schritt: Antwortet GitHub dort nicht, bleibt die Gruppe offen, bis
  „Re-run failed jobs“ es gelesen hat, längstens 14 Tage (so lange gibt es die Marke des Macs). „Re-run all jobs“ spielt genau diese Gruppe
  noch einmal, auch wenn ein anderer Lauf sie schon grün hat. Es sperren nur Gruppen, die das jeweilige Tor überhaupt verlangt; solange noch
  kein Gruppenjob da ist, zur Sicherheit auch der ganze Lauf.
- **Der überzählige Mac hält nichts auf**: Seine Anfragen enden nach höchstens 22 Minuten, früher ist ein Lauf ohnehin nicht fertig. Findet er
  nichts mehr zu tun, endet er sofort. Ein grünes Urteil startet nichts neu (`requeue_no_runner.py`), und der nächste volle Lauf wartet nur auf den
  ersten Mac (`mac_queue.py`).
- **Schalter**: `"keep_mac"` in `.github/ui-groups.json`. Nur `true` schaltet es ein; er ändert keinen Fingerabdruck. Alle anderen Läufe (Nacht,
  von Hand, TestFlight, volles Tor, mehr als zwei Gruppen) laufen wie bisher mit `build`, `ui` und `ui-replace`.
- **Pull Requests aus fremden Konten** gehen den alten Weg: je Teil eine Anfrage, keine zweite.
- **Grenze**: Ist der Mac, der baut, verloren oder der Build rot, endet auch der andere rot, ohne Test. Bei verlorenem Mac dann von Hand
  „Re-run all jobs“, nicht nur die roten: Die nachgefragten Macs gibt es nur in Versuch 1. Fertige Gruppen testet auch dann niemand noch
  einmal. Endet `ui_tests.py` ohne sein Wort `UI_RESULT` (Absturz des Skripts), hilft nur ein neuer Lauf.
- **Geprüft** von `test_mac_keep.py`: jede Reihenfolge der ersten zehn Schritte zweier Macs, jedes Ende einer Gruppe, die Bedingungen der Jobs.

### Drittes Tor: Schnell-Build nur für Fuchs (Entscheidung Fuchs 26.11.2026, Regeltext vom Koordinator freigegeben)

Ein Build nur für Fuchs als internen Tester, in rund 30–40 statt 70 Minuten:
TestFlight > Run workflow auf `main`, **gate** `fast`.

- **Läuft**: CI mit allen schnellen Tests (auch Datensicherheit, Rückgängig, Käufe, harte
  Zeitgrenzen auf macOS), der Release-Kurztest und der UI-Rauchtest (`test1` kompletter Ablauf und
  `test1c` Rückgängig aus dem Verlauf, `ui_groups.SMOKE_TESTS`). Die zwei Mac-Jobs laufen neben CI
  statt danach; der Release-Kurztest tut das seit 26.11. mit jedem Tor. Ein rotes CI sperrt den
  Upload wie immer. Thread Sanitizer (Linux) und UI-Tor (`ui_evidence.py gate --smoke-only`) wie
  bei den anderen Toren.
- **Läuft nicht**: kein 10k-Härtetest, keine weiteren UI-Gruppen.
- **Gesperrt** (Job „Upload setup“, `fast_gate.py`, schließt im Zweifel): Hat sich seit dem letzten
  TestFlight-Build (`build-<Nummer>`) etwas außerhalb von Ansichten, Karte, Texten, Tests und
  Dokumenten geändert (Analyse, Zählung, Alben anlegen/rückgängig, Käufe, Speicher, Modell und
  Plattform-Code der App, StoreKit, Paket- und Projektdateien, die Bau-Strecke `.github/` und das
  Datenschutz-Manifest), bricht der Lauf ab und nennt die Dateien. Dann gilt das kleine oder das
  große Tor. Gesperrt sind auch die Ansichten, die kaufen, Pläne umsetzen oder zurücknehmen, Alben
  oder Reisen ändern oder nach dem Löschen fragen (`UnlockButton`, `PlanReviewView`,
  `PlanReceiptView`, `OverviewView`, `DeleteQuestionNote`, `ManagedAlbumsView`,
  `TripWorkshopView`, `SettingsView`), und die Texte der Zugriffsfragen (`InfoPlist.xcstrings`).
  Auch `AlbumsView` und `Albums/AlbumTiles` sind gesperrt, weil sie das Album für „Rückgängig“ auswählen, und jede Ansicht, die
  Alben anlegt, Fotos herausnimmt oder zusammenführt (ein Test in `test_fast_gate.py` findet neue von selbst).
- **Schalter auf Fuchs' Wort** (Fuchs 2.12.2026, 19:03: „Bau sofort einen Schalter ein“; E30-35 (3), E30-36): Stehen
  Fuchs' eigene Worte in der Eingabe **owner_word** (eine Zeile, mindestens 20 Zeichen ohne Leerzeichen, mit einem Datum
  wie 2.12. oder 2.12.2026; geprüft im Schritt „The owner's words checked“, `owner_gate.py words`), wendet „Upload
  setup“ die Pfadprüfung von `fast_gate.py` nicht an und sagt das als Warnung und in der Zusammenfassung. Alles unter
  „Läuft“ läuft trotzdem, ein rotes CI oder UI-Tor sperrt den Upload weiter, und der Build bleibt nur intern
  (`test_workflows.py`, `test_fast_gate_owner_switch_only_with_his_words`; `test_owner_gate.py`).
- **Erkennbar an**: Laufname „TestFlight fast build (fast gate, internal only)“, Nachricht des
  Tags, letzte Zeile von „Was testen“ („Schnell-Build, nur intern“). Geht nie an externe Tester
  oder in den App Store; dafür bleibt das große Tor. Das hält App Store Connect selbst fest: der
  Export setzt beim Schnell-Tor `testFlightInternalTestingOnly`, so lässt sich der Build keiner
  externen Gruppe zuweisen und nicht zur Prüfung einreichen.

### Viertes Tor: Direkt-Upload auf Fuchs' Wort (Fuchs 2.12.2026, 19:10: „Ich wollte ihn sofort!!!! Die Prüfungen waren schon grün!!!“; 19:11: „Nein; sofort!“; E30-36)

TestFlight > Run workflow auf `main`, **gate** `owner`, Fuchs' eigene Worte in **owner_word** (eine Zeile, mindestens
20 Zeichen ohne Leerzeichen, mit Datum; sonst bricht „Upload setup“ im Schritt „The owner's words checked“ ab,
`owner_gate.py words`). Der Tag nennt die Worte.

- **Mit dem kleinen Tor** (A184, Schalter `merge_gate`): Es zählen nur `flow-full`, `undo` und die Linux-Prüfungen von CI (die Kerntests
  auch aus einem vollen UI-Lauf, A189). Härtetest, die anderen Gruppen, `core-macos` und Thread Sanitizer werden genannt und sperren nicht; der Mac-Job von CI und der Release-Kurztest
  sperren auch nicht und stehen noch nicht in der Zusammenfassung.
- Meldet ein Mac für diese App einen möglichen Fehler, bevor das Ergebnis der Gruppe feststeht, sperrt auch der
  Direkt-Upload mit „UI red not settled“. Das gilt bei der ersten Prüfung und unmittelbar vor dem Senden.
  Erst wenn die Gruppe feststeht, gelten für sie die Regeln zu `owner_accepts`.
- **Läuft**: kein neuer Test in diesem Lauf. Das UI-Tor (`owner_gate.py gate --groups flow-full --stress 10000-15`)
  liest nur frühere Ergebnisse genau dieser App (ihr Fingerabdruck) und lässt „Archive and upload to TestFlight“ nur
  zu, wenn
  - der volle Ablauf (`flow-full`) und der Härtetest mit 10.000 Fotos für ihren Testcode grün und nie rot waren;
  - keine andere UI-Gruppe für ihren Testcode rot war und `core-macos` nicht rot war, auch nicht mit älterem Testcode,
    solange es für den heutigen kein Grün hat (eine Gruppe ganz ohne Ergebnis sperrt nicht, die Zusammenfassung nennt sie);
  - „Core tests (Linux)“ (`core-linux`) in keinem UI-Lauf dieser App mit denselben Kerntests rot war (seit A176,
    22.12.2026: die einzige Stelle vor dem Merge, die sie mit harten Zeitgrenzen prüft);
  - CI (jeder Job „Tests / …“), Thread Sanitizer und der Release-Kurztest in einem früheren TestFlight-Lauf dieser App
    grün waren und in keinem TestFlight-Lauf dieser App rot (ein Job, der ohne Mac keinen Schritt lief, zählt nicht
    als rot, ein abgebrochener Test schon).
- **Annehmen nur auf Fuchs' Wort** (Eingabe **owner_accepts**, nur mit `owner`): Ein Rot oder ein fehlendes Grün geht
  nur durch, wenn Fuchs es mit Namen annimmt, durch Leerzeichen getrennt: UI-Gruppen, `core-macos`, `core-linux` (seit
  A176: „Core tests (Linux)“ der UI-Läufe, die einzige Stelle vor dem Merge mit den Kerntests), `ci`, `tsan`,
  `release-smoke`. Nie `flow-full`, den Härtetest oder einen roten Rauchtest: Auf ihnen steht der Build. Ein Wort, das
  nichts annimmt, ist ein Fehler (Tippfehler). Vorher nennt der Strang Fuchs jedes Rot dieser App; eingetragen wird
  nur, was er ausdrücklich annimmt. Zusammenfassung, Tag und „Was testen“ nennen jedes angenommene Wort.
- **Läuft nicht**: CI, Thread Sanitizer, Release-Kurztest, UI-Rauchtest und alle übrigen UI-Gruppen.
- **Danach**: Der Tagesbuild baut dieselbe App nicht noch einmal, sagt aber in seiner Zusammenfassung, dass der letzte
  Build ein Owner-Build ohne neuen Test war; ob das kleine Tor für diese App noch einmal läuft, entscheidet Fuchs (von
  Hand). Als Testlauf zählt ein Owner-Build dort nie (`daily_build.py`, Bedingungen 3 und 4).
- **Erkennbar an**: Laufname „TestFlight owner build (no new test, internal only)“, eine Warnung mit Fuchs' Worten,
  „Was testen“ sagt „no new test in this run“. Nur intern wie der Schnell-Build (`testFlightInternalTestingOnly`).
- **Geschichte**: Bis zur Zweitprüfung am Abend des 2.12. (eine Runde, zwei schwere Funde) las das Tor nur `flow-full`
  und den Härtetest; ein Rot anderer Gruppen, von `core-macos`, CI, Thread Sanitizer oder dem Release-Kurztest derselben
  App ging still durch. Behoben mit #90, in `main` seit dem Bündel #91 (1c05f0b).
- Tests: `test_owner_gate.py` (48 Tests, auch gegen die echten Läufe 46916890340 und 46938410115),
  `test_workflows.py` (`test_owner_build_only_on_earlier_greens`), `test_fast_gate.py`.

- Alle Tore laufen in `testflight.yml` (Eingabe **gate**), damit Build-Nummern, Tags und „ein
  TestFlight-Lauf zur Zeit“ bleiben, wie sie sind. `daily-build.yml` (Linux, eine Minute, ohne
  Secrets) startet nur den Lauf; `.github/scripts/daily_build.py` entscheidet, ob.
- **Der tägliche Build startet nicht** (die Zusammenfassung von Actions > Daily build sagt,
  warum), wenn: die Umgebung `testflight-upload` noch nicht eingerichtet ist; ein TestFlight-Lauf
  läuft oder wartet; die App seit dem letzten hochgeladenen Build gleich ist (nur Doku, Tests
  oder Bau-Strecke geändert; derselbe Fingerabdruck der App wie bei den UI-Tests, verglichen mit
  den Tags `build-<Nummer>`); oder genau dieser Commit, oder ein früherer mit derselben App, nach
  dem nur Doku (`*.md`, `docs/`) dazukam, schon einmal in einem TestFlight-Lauf war (rot, abgelehnt
  oder abgebrochen): ein roter Test wird in einem neuen Commit behoben, der Code, Tests oder die
  Bau-Strecke ändert, nie durch Wiederholen grün, und einen abgelehnten Build bietet er nicht jeden
  Tag neu an, auch nicht, wenn danach nur Doku dazukommt. Von Hand geht es trotzdem.
- Morgenlauf und Merge setzen `automatic=true`. Sobald der bestellte Lauf in der Gruppe `testflight` an der Reihe ist,
  prüft er die Build-Tags für die tatsächlich bestellte App erneut. Hat ein Handstart dieselbe App inzwischen hochgeladen
  oder ist der Vergleich unklar, stoppt die Automatik vor den Tests. Sie stoppt auch, wenn ein TestFlight-Lauf genau diesen Commit
  inzwischen geprüft hat: Ein Rot wird nie grün wiederholt. Bei einem direkten Handstart bleibt `automatic` aus.
- Fehlt der Tag, lesen beide Automatiken auch die Jobs aller noch sichtbaren TestFlight-Versuche derselben App.
  Ein belegter Versand oder eine verlorene Antwort sperrt die nächste Bestellung bis zur Klärung, auch nach einem
  Owner-Build und nach Änderungen nur an Tests. Ein Owner-Build, der schon am Tor scheiterte, sperrt so keinen Tagesbuild.
- Der tägliche Build achtet nicht auf die Mac-Warteschlange (eigene Gruppen wie jeder
  TestFlight-Lauf); er braucht höchstens vier Macs zugleich (zwei UI-Gruppen, den Härtetest und den
  Release-Kurztest), um
  03:30 UTC sind die nächtlichen Läufe meist fertig.
- **Nicht in `nightly.yml`**: dessen Jobs sind seit 18.11. bewusst unverändert der Vergleichslauf
  für den StoreKit-Fall („no product“), und ein TestFlight-Build braucht die Laufnummern von
  `testflight.yml` (Build-Nummer) und dessen Gruppe `testflight`.
- **Kleines Tor = CI + `flow-full` + `contrast` + Härtetest + Release-Kurztest**, 50–67 Minuten
  bis zum UI-Tor, wenn beide UI-Gruppen übernommen sind. Den Härtetest verlangen deine Regel vom 17.11. und
  Entscheidung 4 vor jedem Upload, und auch der tägliche Build lädt hoch. Die Dauer bestimmt darum der
  langsamere von CI und Härtetest; die Fable-Analyse (P6-02) wünschte höchstens 20 Minuten.
- **Härtetest neben CI** (A166, Fuchs 22.12.2026: „Sofort bauen und übernehmen wenn möglich und sinnvoll“, auf seine
  Frage „Und wieso wird der iPhone Build immer länger?“): Bis dahin begann der Härtetest erst nach CI, obwohl er nichts
  von CI braucht. Gemessen an zehn Tagesbuilds vom 15. bis 18.12. (72 bis 86), ohne das Warten auf Macs: CI auf dem Mac
  29–54, Härtetest 33–63 Minuten; bis zum UI-Tor nacheinander 85–133 (im Mittel rund 105), nebeneinander 50–67 (im
  Mittel rund 57, aus denselben Zeiten gerechnet). Hochgeladen wird weiter nur, wenn beide grün sind. Der Preis: Ist CI
  rot, lief der Härtetest umsonst (ein Mac, 33–63 Minuten), und der Lauf endet erst mit ihm; so lange warten ein
  Neustart und der nächste TestFlight-Lauf. Sein Ergebnis zählt für genau diese App und diesen Testcode trotzdem weiter.
  Einen solchen Lauf nicht von Hand abbrechen: Speichert GitHub das Log des abgebrochenen Härtetests nicht, zählt er
  für diese App rot (`ui_evidence.red_in_log`). Neben CI laufen höchstens drei Macs (CI, Härtetest, Release-Kurztest);
  mit den UI-Gruppen danach ändert sich nichts. Das schnelle Tor und das Tor `owner` haben weiter keinen Härtetest.

### Versteckte Schalter nur für Fuchs: nie in einem Build für Tester (E30-42; Prüfung seit 12.12.2026)

Fuchs' Entscheidung E30-42 (4.12.2026): ein Build nur für ihn, in dem der neue Reisefilm hinter einem versteckten
Schalter steckt; Tester sehen ihn nie. Der Schalter steckt im Code jedes Builds (Einstellungen, Zeile „Version“ 3 s
halten, dann erscheint „Reisefilm (Test)“). Nur für Fuchs bauen das kleine, das schnelle und das vierte Tor (`small`,
`fast`, `owner`; App Store Connect hält ihre Builds bei den internen Testern, `testFlightInternalTestingOnly`). Das große
Tor baut für Tester und den App Store; dort widerspräche ein versteckter Schalter auch Apples Prüfregel 2.5.19
(versteckte, ruhende oder nicht dokumentierte Funktionen; seit 16.10.2026, vorher Teil von 2.3.1). Gefunden in der
Zweitprüfung von #120 (S1): Bis dahin hielt nichts den Schalter aus dem großen Tor. Seit 17.12.2026 steht dort ein
zweiter: die Test-Freischaltung „Vollversion (Test)“ (E30-86, Abschnitt „Kauf (Test)“ der Einstellungen, in Fuchs'
Builds von Anfang an an), damit Fuchs nach den Gratis-Alben weitertesten kann, solange ein Kauf in TestFlight den
Vertrag für kostenpflichtige Apps braucht (A86).

- **Die Liste**: `.github/hidden-switches.json` nennt jeden versteckten Schalter nur für Fuchs einmal: Name,
  Entscheidung, Datum, was er tut, wann und wie er geht, und seine Merkmale im Quelltext (je Datei die Texte, an denen
  die Prüfung ihn erkennt). Ein späterer Schalter braucht nur einen Eintrag; ohne Schalter steht dort `"switches": []`.
  Der dritte, „Entwurf (Test)“ vom 17.12.2026 (E30-84), ging mit Fuchs' Wahl am 21.12.2026: „Es wird Entwurf A“
  (E30-100).
- **Großer Selbsttest** (seit 28.12.2026, E30-161, E30-162, E30-164): ganz unten in den Einstellungen prüft ein Knopf alles (jeden Bildschirm, jeden
  Film, dann alle Regeln; ein zweiter prüft nur kurz),
  was Albumist aus Fuchs' Mediathek gemacht hat, und packt Ergebnis, Diagnose und je Foto Zeit, Ort und Art in eine
  verschlüsselte Datei, die er selbst teilt; nie Bilder, erkannten Text, Personen, Dateinamen oder Namen von Alben. Der
  ganze Code (`App/Albumist/OwnerCheck`) steckt nur mit der Bau-Bedingung `ALBUMIST_OWNER` in der App (`App/project.yml`);
  geprüft von `OwnerCheckSourceTests` und `OwnerReportTests` (Linux) und `OwnerCheckTests` (Mac). Er nennt auch jedes Land
  mit Fotos, das nicht zählt, mit Grund, und wo Karte und gespeicherte Antwort nahe einer Grenze verschiedene Länder nennen
  (Z629, Z630), dazu die Zahl der Fotos auf See und auf Seen. Die Länder stehen nur in der verschlüsselten Datei.
  Kurzbeweis auf dem Mac am 28.12.2026 (Lauf 52204470320): 6 Tests in 22 s, davon ein ganzer Durchgang in 1 s, 703 s mit dem Bau.
  Er probt auch das Bearbeiten von Reisen, 90 Sekunden lang und bei jedem Mal andere Folgen: nur an einer Kopie der
  Datenbank, die danach gelöscht wird (`OwnerCopy`, `OwnerEdits`), nie an der echten und nie in Fotos (`OwnerEditsTests`).
  Ein zweiter Knopf spielt jeden Reisefilm einmal von selbst und legt in den Bericht, was jeder gemessen hat: Ruckler, graue
  Stellen, Sprünge der Linie, fehlende Fotos, Speicher, Wärme (`OwnerFilms`, `OwnerFilm`, `OwnerFilmTests`). Ein Film so
  gespielt zählt nicht als angesehen (`FilmRequest.isCheck`). Nach jedem Film zählt er, was von ihm noch im Speicher liegt, und nach dem
  letzten, was eine Speicherwarnung freigibt (`OwnerFilmWatch`, Z802). Reicht Speicher oder Wärme für einen Teil des Durchgangs nicht, nennt der
  Bericht den Grund (`OwnerStop`); das Bearbeiten kommt vor den Fotos, die am meisten Platz brauchen, und der Bildschirm bleibt an (Z803).
  Ein dritter Knopf öffnet jeden Bildschirm von selbst, hell und dunkel mit größter Schrift, und misst Ladezeit, Ruckler,
  leere Seiten, Titelbilder und abgeschnittene Texte (`OwnerScreens`, `OwnerScreen`, `OwnerScreenTests`, `OwnerScreensTests`).
  In den Bericht kommen nur die Art des Bildschirms und seine Nummer.
  Jeder Durchgang sucht außerdem jedes Land, jeden Ort, Monat und jedes Jahr (`OwnerSearches`), vergleicht die Fotos jeder Reise an
  allen Stellen (`OwnerSameNumbers`), dazu Name und Zahlen auf Karte, Weltkarte, im Film, im Pass und bei Siri (`TripFigures`), und liest
  Titelbilder und Filmfotos noch einmal groß (`OwnerPicture`, `OwnerPictureReader`): In den Bericht kommen Regel und Nummer, nie Bild, Text
  oder Name. Nach dem Durchgang stellt die Seite höchstens zehn kurze Fragen (`OwnerQuestions`).
  **Echte Alben** legt er nur nach einem eigenen Tipp und einer Bestätigung an, im Ordner „Albumist Test“, und entfernt sie sofort wieder;
  der Plan wird vor jeder Änderung gelesen und darf nur Neues anlegen oder nur dieses entfernen (`OwnerAlbumTrial`, G101).
  Sagt die Seite „Testalben sind noch da“, gehören sie weg, bevor ein Build ohne den Selbsttest kommt: Der kennt sie nicht mehr
  (sonst löscht Fuchs den Ordner „Albumist Test“ selbst in Fotos).
  **Senden (E30-162):** Nach dem ersten Tipp schickt er den verschlüsselten Bericht selbst an ein Postfach bei Oracle, das Dateien
  nur annimmt und nie herausgibt, danach je Build einmal von selbst (nachts am Strom); ein Schalter stellt das ab, „Teilen“ bleibt
  der Ausweg (`OwnerInbox`, `OwnerSending`). Netz-Code steht nur in `OwnerInbox.swift`, und es geht nur eine Datei hinaus, die mit
  der Marke der Verschlüsselung beginnt. Die Adresse steht nie im Repo: Sie liegt als Secret `OWNER_INBOX` in der Umgebung
  `testflight-upload` und kommt erst beim Hochladen in die App (`owner_build.py stamp`); fehlt sie, bietet der Build nur „Teilen“.
  **Nur solange Fuchs allein testet:** Trägt die App die Adresse, liest `linux_upload.py` unmittelbar vor dem Hochladen bei Apple, wie
  viele verschiedene Personen in den internen Gruppen sind. Genau eine: weiter. Mehrere, keine oder keine lesbare Antwort: rot, nichts
  geht hinaus, auch nicht über den Mac (dort derselbe Blick im Schritt „Upload only to Fuchs when the app sends“). Gelesen werden nur
  Kennungen, im Log steht nur die Zahl; bei Apple ändert sich nichts. Der Schritt `check` von `linux-upload.yml` zeigt die Zahl jederzeit.
  Kommt später jemand dazu, sieht er bei Apple auch ältere Builds: Vor dem ersten Tester laufen darum alle Builds mit Adresse ab.
  **Nur in Fuchs' Builds:** Ein Release-Bau hat die Bedingung nicht von selbst (`ALBUMIST_OWN_BUILD` in `App/project.yml`); nur das
  Archiv für die Tore small, fast und owner setzt sie (`unsigned_archive.py`, `testflight.yml`). Vor dem Signieren liest
  `owner_build.py check` die fertige App: Beim großen Tor dürfen weder die Marke des Selbsttests noch die Adresse darin sein,
  sonst wird nichts hochgeladen (`test_owner_build.py`).
- **Eigene Landschaft im Film** (seit 28.12.2026, E30-186, A244): ganz unten in den Einstellungen lädt Fuchs eine Landschaft
  aus einer Datei, die er selbst wählt, und spielt den heutigen Film einer erfundenen Reise darauf ab, abwechselnd mit Apples
  Karte zum Vergleich. Die Datei bringt auch die Reise mit ihren Straßen mit (`reise` in `paket.json`) und, ab Fassung 5, die Linie, die ihre Seite selbst
  zeichnet (`faden.js`, `welt.linie`). Ab Fassung 8 bringt sie ein Bild von genau oben mit (`oben`): Es liegt auf der Albumseite am Filmende
  statt Apples Bild (`OwnWorldAbove`); wo die Seite weiter reicht als das Bild, geht das Meer seines Rands weiter, und wo dort Land wäre, bleibt Apples Bild.
  Ab Fassung 10 endet der Film an jedem Halt weich im Foto (`foto.js`, `welt.fotos`, `OwnWorldPhotos`, seit 30.12.2026, E30-227): Die Seite zeichnet Licht
  und Unschärfe, die App legt das Foto darüber (`FilmSoftLanding`), beide nach denselben Zeiten; die Seite bekommt nie ein Foto. Die Kartendateien liegen nie im Repo und nie im Build. Code: `App/Albumist/OwnWorld` und die Zeilen im
  Film hinter `ALBUMIST_OWNER`; geprüft von `OwnWorldSourceTests` und `OwnWorldThreadTests` (Linux). Ob die Seite die Linie auch auf die Straßen zeichnet,
  misst `fadenlage.js` mit `fadenlage.py` an ihren echten Bildern, vor jeder neuen Fassung von Hand auf Linux; die beiden liegen wie die Karten nur auf
  dem Projektlaufwerk (`film-eigene-welt-a244/werkzeuge`) und müssen eine um 3 Punkte versetzte Linie finden. Dort legen `weich.cjs` und `karten.cjs` auch
  die Fotos der App über die echten Bilder der Seite, je Halt vom Lichtpunkt bis zurück, zum Ansehen vor jeder neuen Fassung. Der Beweis auf dem Mac läuft von Hand:
  `mac-proof.yml`, Modus `filmbox`, `only_testing=welt`, mit einer erfundenen Insel (`.github/film-box/insel`) statt der Karten.
  Der Mac nimmt nur auf, der Job „Film on its own ground, measured“ misst danach auf Linux. Der Anhang `welt-<Lauf>` lässt sich 5 Tage
  lang ohne Mac neu messen: `python3 .github/scripts/own_world_proof.py measure <ordner>` (braucht ffmpeg). Apples Karte ist darin nie
  zu sehen: Darüber liegt Schwarz, und nimmt sie im Film doch einmal das Bild, wird die Aufnahme gelöscht. Die Seite des Albums, auf die
  die App sonst Apples Bild des Landes druckt, ist im Beweis gezeichnet (seit Lauf 52346474450). Seit 30.12.2026 prüft er auch, dass die Seite
  jedes Foto annimmt und ihr Licht weniger als einen Punkt neben dem Foto liegt. Auch die Insel zeichnet die Linie selbst; zuletzt gemessen in
  Lauf 52425839404 (29.12.2026, großes iPhone, 24 Minuten): 276 Stellen, höchstens 0,47 Punkte daneben, der eingebaute Fehler von 3 Punkten 20 von 20 Mal erkannt.
  **Wohin ein Foto sieht** (A272, seit 30.12.2026, `OwnWorldLandings`, Regeln in `OwnWorld/Core/Landing*.swift`): Bringt die Landschaft `netz.mlpackage` mit
  (Facebooks DETR, Apache 2.0, 42 MB, nie im Repo und nie in der App), sagt es je Foto, wo Himmel, Berg, Wasser und Boden sind. Albumist zieht die
  Himmelskante an den Farben nach und vergleicht sie mit den Höhen der Landschaft, einmal beim Laden und nur auf dem iPhone. Die Regeln sind an 547
  freien Fotos gemessen (von Hand auf Linux: 145 sicher erkannt, an falschen Orten 0,24 bis 0,66 %); keine Grenze wird gelockert, um mehr zu finden.
  Core ML läuft auf keinem Linux: `mac-proof.yml`, Modus `filmbox`, `only_testing=landen`, macht das Netz aus den veröffentlichten Gewichten
  (`.github/film-box/landen/network.py`), hält es gegen PyTorch und lässt die App fünf gezeichnete Fotos eines erfundenen Berglands beurteilen
  (`land.py`, `FilmBoxLanden.swift`): dreimal muss sie die Richtung auf ein Grad finden, zweimal darf sie nie sicher sein.
  **Genau im Foto landen** (A272, seit 30.12.2026, `OwnWorld+Exact.swift`, `OwnWorldExact`, `OwnWorldApproach`, `OwnWorldReveal`): An einem Halt mit genau einem
  sicher erkannten Foto führt die App die Kamera vor dem Film bis an dessen Stelle (`OwnWorldApproach`). Die Seite zeichnet einmal, was sie von dort sieht
  (`welt.sicht`), die App rechnet daraus neben dem Bildschirm, in welcher Reihenfolge und mit welchen Farben das Foto entsteht (rund 0,2 s je Foto), und
  merkt es sich neben der Landschaft; gezeichnet wird es von der Seite (`welt.genau`). Das Foto kommt nur aus der Landschaftsdatei und verlässt das iPhone nie.
  Nimmt die Seite ein Foto nicht an oder ist der Weg zu hastig oder zu nah am Berg, bekommt sie den Flug ohne diesen Weg, und der Film endet dort weich. Der
  Bericht nennt nur Zahlen („stops with an exactly found photo“). In Städten endet der Film vorerst weich: Die Regeln für Häuserkanten sind noch
  nicht in der App (A272, ruht seit 30.12.2026 auf Fuchs' Wort). Bilder je Halt zeichnet `genau.cjs` (Projektlaufwerk, `film-eigene-welt-a244/a272-app`)
  in Chromium, vor jeder neuen Fassung von Hand.
- **Sonnen-Widget** (seit 29.12.2026, E30-203, A254): das Widget „Sonne“ für den Home-Bildschirm, klein, mittel und groß. Die Sonne trägt das Datum
  über einem Foto einer Reise, wandert mit dem Tag und geht nach einem Tipp unter; der nächste Tipp spielt den Film der Reise. Unten in den
  Einstellungen steht der Schalter „Nächster Termin im Widget“. Es ersetzt den Bewegungstest „Fenster (Test)“ und „Vier Balken (Test)“ (E30-181).
  Es kommt mit einem eigenen Pull Request für alle; bis dahin hält das große Tor an.
- **Die Prüfung** (`hidden_switches.py check`, Schritt „No hidden switch in a build for testers“ im Job „Upload setup“,
  Linux, wenige Sekunden, vor jeder Mac-Minute): Sie liest die Liste und die genannten Dateien aus dem Commit. Sind alle
  Merkmale eines Schalters da, steckt er in der App: Das große Tor bricht ab und nennt den Schalter, die Entscheidung,
  den Grund und was zu tun ist: den Schalter entfernen, sobald Fuchs über den Film entschieden hat; bis dahin baut ein
  Build für Fuchs mit `small`, `fast` oder `owner`. Diese drei laufen weiter und nennen den Schalter in einem Hinweis.
  Ein unbekanntes Tor zählt wie das große.
- **Entfernt**: Ist kein Merkmal mehr da, geht das große Tor von selbst durch. Eine Warnung bittet dann, den Eintrag zu
  löschen, und die Skript-Tests in CI bleiben rot, bis er gelöscht ist (`test_hidden_switches.py`, „the list fits the
  code“).
- **Keine stille Lücke**: Fehlt nur ein Teil der Merkmale (umbenannt oder verschoben), zählt der Schalter weiter als in
  der App: Das große Tor bricht ab und nennt die fehlenden Merkmale, die drei anderen warnen, und die Skript-Tests des
  Pull Requests, der umbenennt, werden rot. Fehlt die Liste, ist sie kaputt oder kann git eine Datei nicht lesen, bricht
  das große Tor ebenso ab (die anderen warnen). Solange der Filmschalter in der App steckt, verlangt ein Test seinen
  Eintrag: Wer den Eintrag löscht statt des Schalters, sieht rot.
- Der Job „Upload setup“ checkt dafür auch `App/Albumist` aus (Sparse-Checkout); Merkmale stehen nur in Dateien, die er
  auscheckt (geprüft).
- Ein Abbruch hier ist ein rotes „Upload setup“ wie beim schnellen Tor: kein Test lief, der Tagesbuild zählt den Lauf
  nicht als getestet (`daily_build.py`, Bedingung 4), und nach einem „Re-run“ lädt der Lauf nie hoch (der Schritt ist
  für `earlier_attempts.py` keine Technik). Nach der Korrektur startet ein neuer Lauf.
- Kein Ablauf startet das große Tor von selbst: `daily-build.yml` startet nur `small`, die Uhr (`conductor.py`) nur die
  Nachtläufe, den Tagesbuild und die Kennzahl, und `ui-requeue.yml` startet nur Jobs ohne Mac neu (ein Abbruch hier lief
  auf Linux). Wer TestFlight von Hand ohne Wahl des Tors startet, bekommt `big` (Vorgabe) und den Abbruch, solange der
  Schalter in der App steckt.
- Tests: `test_hidden_switches.py` (19 Tests, seit dem zweiten und dritten Schalter auch deren Abbruch im großen Tor):
  grüner und roter Fall je Tor an den echten Dateien der App, der Schalter entfernt, ein Merkmal umbenannt, fehlende und
  kaputte Liste, git ohne Antwort; die Zeilen des Schritts in einem Repository aus den echten Dateien; kein Mac nach
  einem Abbruch; die drei Tore nur für Fuchs sind genau die, deren Export `testFlightInternalTestingOnly` setzt; der
  Stand des Repos.

## Kandidaten-Stopp: nach dem Release-Kandidaten nur Fehlerkorrekturen (Fuchs 1.12.2026, E30-15)

Der **Release-Kandidat** ist der Build des großen Tors, der eingereicht werden soll; wann es so weit ist, sagt Fuchs.
Alles, was Fuchs für 1.0 beschlossen hat, ist fertig, bevor er entsteht (bis zum 16.12.2026 als Ausnahmen vom
damals eingefrorenen Umfang: E30-5, E30-12, E30-16, E30-17; seit E30-75 ist der Umfang nicht mehr eingefroren). Danach kommen nach
`main` nur Fehlerkorrekturen (Prüfbefund D-04). Neue Technik, eine neue Xcode-Version und Funde des Wächters gegen
veraltete Schnittstellen (A81) gehen in 1.0.1. Eingereicht wird nur ein Stand, der F1–F13 selbst erfüllt (Umfang 1.0
in `docs/DECISIONS.md`). Was eine Änderung danach neu starten lässt (Tabelle: Bau-Strecke 1.12.2026 nach D-04, der
Koordinator kann sie ändern):

| Änderung nach dem Kandidaten | startet neu |
|---|---|
| Store-Texte, Store-Bilder, Doku, Regeln; Bau-Strecke bei gleichem App-Fingerabdruck | nichts |
| nur Testcode (App nachweislich gleich) | die betroffenen Testgruppen (F2) |
| Oberfläche: Texte in der App, Anordnung, Bedienung, Farben | ein neuer Build des großen Tors mit allen Prüfungen des Stands: F2 bis F5 und F11 (die Härtetests laufen vor jedem Upload ohnehin) |
| Analyse, Zählung, Alben anlegen oder rückgängig, Kauf, Hintergrundarbeit, Datenspeicher, neue Xcode-Version | dazu die Fristen mit Menschen: F6 (14 Tage ohne Absturz), F7 (7 Tage ohne Hänger am iPhone), F12 (14 Tage ohne Meldung zu falschen Alben, Rückgängig oder verlorenen Entscheidungen); bei der Analyse auch F8 und F9 neu messen |

F1 (unechte rote Läufe, 7 Tage) zählt fortlaufend über alle Läufe und startet nie neu. F10 (keine offenen Befunde)
und F13 (Start-Checkliste) gelten immer für den eingereichten Stand.
