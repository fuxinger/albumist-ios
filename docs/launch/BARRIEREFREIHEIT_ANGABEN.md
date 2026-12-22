# Barrierefreiheits-Angaben im App Store (Accessibility Nutrition Labels)

Stand 21.11.2026, geprüft am Code von `main` (1017fae). Für Fuchs, Schritt für Schritt.

## Das Wichtigste in drei Sätzen

1. Apple zeigt seit iOS 26 auf jeder Produktseite einen Kasten „Bedienungshilfen“. Steht dort
   nichts, heißt es „Der Entwickler hat noch keine Angaben gemacht“. Für eine App, die auf
   Featuring hofft, ist ein voller Kasten Pflicht.
2. **Veröffentlichen geht erst, wenn Albumist live im App Store ist** (Apple: „you can only
   publish support for devices that have a live version on the App Store“). Vorher kannst du die
   Antworten als Entwurf speichern. Plan: Entwurf jetzt oder kurz vor dem Einreichen, „Publish“ am
   Starttag.
3. Ein Haken heißt: Man kann **alle üblichen Aufgaben** der App nur mit dieser Hilfe erledigen.
   Bei Albumist sind das: einrichten, Zugriff erlauben, Analyse starten und pausieren, Vorschläge
   ansehen und ändern, Alben anlegen, rückgängig machen, Karte und Suche, Kauf, Einstellungen.
   Ist ein Fehler groß genug, gilt der Haken nicht (Apple: „If bugs are significant enough to
   change your answer … don't indicate support“).

## Wo du klickst

Wer: Kontoinhaber, Admin, App Manager oder Marketing.

1. [App Store Connect](https://appstoreconnect.apple.com) → **Apps** → **Albumist**.
2. Links in der Seitenleiste **App Accessibility** (deutsch: „App-Bedienungshilfen“).
3. **Get Started**. Ist noch keine Version live, die Geräte auswählen: nur **iPhone** (Albumist
   gibt es nur fürs iPhone, `TARGETED_DEVICE_FAMILY: "1"` in `App/project.yml`). **Save**.
4. **Add iPhone Support** → **Yes** („unterstützt mindestens eine Hilfe“) → **Next**.
5. Die Haken aus der Tabelle unten setzen → **Next**. Die Antworten liegen jetzt als **Entwurf**.
6. Optional **Add URL**: Link zu einer Seite „Bedienungshilfen“ auf der Albumist-Webseite (gibt
   es noch nicht; Vorschlag: kurzer Abschnitt auf der Support-Seite, siehe unten).
7. Am Starttag, sobald Albumist live ist: **App Accessibility** → **Publish**. Sichtbar für alle
   nach bis zu 24 Stunden.
8. Bei jedem Update: **Edit** neben iPhone → ändern → **Save** → **Publish**. Apple verlangt, die
   Angaben bei jedem Update neu zu prüfen.

## Was du ankreuzt

Legende: ✅ ankreuzen · 🔎 ankreuzen, wenn der kurze Test am iPhone (unten) klappt · ⬜ nicht ankreuzen

| Hilfe (Apple-Name) | Antwort | Beleg im Code und in den Tests |
|---|---|---|
| **VoiceOver** | 🔎 | Beschriftungen für Knöpfe und Bilder (Stand 1.12.: 67× `accessibilityLabel`, 66× `accessibilityElement`, 23× Kopfzeilen-Merkmal); die UI-Gruppe „contrast“ prüft mit Apples `performAccessibilityAudit` „fehlende oder nutzlose Beschreibung“ und schlägt fehl (`App/AlbumistUITests/AccessibilityUITests.swift`, `test6_MainScreensAuditedOnce`); die Bildtests (`App/AlbumistTests/ScreenImageTests.swift`) schlagen bei Knöpfen ohne Namen auf den Hauptbildschirmen fehl (Karte, Reiseblatt und Film sind noch nicht darunter, siehe unten). Ansagen bei Fortschritt (`AccessibilityNotification`). Der Audit prüft Bildschirm für Bildschirm, nicht einen ganzen Ablauf mit Wischgesten, darum der kurze Test. |
| **Voice Control** (Sprachsteuerung) | 🔎 | Voice Control nutzt dieselben Beschriftungen; jeder Knopf hat einen sichtbaren oder vorgelesenen Namen (eigener Test: kein Knopf ohne Namen, kein Knopf heißt „chevron.right“). Eigene Sprachnamen (`accessibilityInputLabels`) gibt es keine; nötig nur, wenn ein Name lang oder unaussprechlich ist. Darum Test. |
| **Larger Text** (Größerer Text, mind. 200 %) | 🔎 | Dynamic Type überall (Systemschriften, Stand 1.12.: 33× `@ScaledMetric`), eigene Anordnung bei den größten Stufen (52× `isAccessibilitySize`). Apples Audit bei größter Schrift, dunkel, englisch, mit „Bewegung reduzieren“ (`test6_MainScreensAuditedOnce`), dazu die Bildtests der Hauptbildschirme bei größter Schrift auf dem kleinen iPhone (375 pt; das größte iPhone nur in normaler Schrift; `ScreenImageTests`, Willkommen eingeschlossen); abgeschnittener Text schlägt fehl. Apples eigener Dynamic-Type-Audit läuft bewusst nicht (Kopfkommentar von `AccessibilityUITests.swift`). Feste Größen: die Seiten im Reisepass (eine Zeichnung; bei den Bedienungshilfe-Schriftgrößen stehen ihre Worte als wachsende Zeilen darunter, `PassportPageRows`) und sein Teilen-Bild, Flagge in `CountryPhotosView.swift`, Symbole in `TripWorkshopView.swift` und `PlanReviewView.swift` (Schmuck, für VoiceOver ausgeblendet), Fortschrittsring. **Befund:** In der Sortier-Schau steht die Zahl der einsortierten Fotos fest in 56 pt (`SortingShow.swift`, `wideNumber(size: 56)`); sie wächst nicht mit. Vor dem Haken prüfen, ob sie bei größter Schrift woanders lesbar ist, sonst an den App-Strang. |
| **Dark Interface** (Dunkle Oberfläche) | ✅ | Albumist folgt dem Dunkelmodus von iOS (Entscheidung Fuchs 19.11.: kein eigener Schalter), eigene Farben mit Dunkel-Variante in `Theme.swift`; UI-Tests laufen hell und dunkel. Fotos selbst sind Inhalt und zählen nicht. |
| **Differentiate Without Color Alone** (Ohne Farbe unterscheidbar) | 🔎 | Zustände stehen als Text und Symbol da, nicht nur als Farbe (z. B. „Vorhandenes Album wird ergänzt“, „Neues Album“, `Presentation.swift`). Auf der Karte heißt „besucht“ Farbe, aber dieselbe Info steht in der Länderliste mit Zahlen. Test mit dem Graustufen-Filter. |
| **Sufficient Contrast** (Ausreichender Kontrast, 4,5:1 Text, 3:1 Bedienelemente) | 🔎 | UI-Test schlägt bei „Contrast failed“ fehl (Apples Audit in `test6_MainScreensAuditedOnce`, deutsch hell und englisch dunkel, nur auf den Bildschirmen seines kurzen Rundgangs). „Kontrast erhöhen“ zeigen die Bildtests (`ScreenImageTests`, eine eigene Variante je Bildschirm), messen den Kontrast dort aber nicht. **„Transparenz reduzieren“ ist seit dem Umbau S5 (29.11.) ungetestet** (`docs/TEST_PLAN.md`, „S5“); vor A78 (Liquid Glass) braucht es eine Variante in den Bildtests, zuerst als kurzer Mac-Beweis (Bau-Strecke, F-08). Eigene Farben reagieren auf „Kontrast erhöhen“ (`colorSchemeContrast` in `Theme.swift`, `PhotoGlow.swift`). Offen: Apples Systemfarbe für Nebentext liegt hell bei 3,3:1 und wird im Test nur gemeldet („contrast nearly passed“ in `AccessibilityUITests.swift`). Apple prüft mit „Kontrast erhöhen“ an; dann wird diese Systemfarbe dunkler. Test 4 unten klärt es. |
| **Reduced Motion** (Bewegung reduzieren) | ✅ | Jede Dauer-Animation fragt die Einstellung ab (42 Stellen): Lichtband über dem Mosaik und auf der Analysekarte aus, Einblenden statt Federn und Vergrößern (`ScanShow.swift`, `AnalysisProgressCard.swift`, `SortingShow.swift`), Reisepass ohne umschlagende Seiten (`PassportBook.swift`). UI-Test läuft mit „Bewegung reduzieren“ an. |
| **Captions** (Untertitel) | ⬜ | Albumist hat keine eigenen Videos und keinen Ton. Eigene Videos des Nutzers sind seine Inhalte. Nicht ankreuzen. |
| **Audio Descriptions** (Audiobeschreibungen) | ⬜ | Wie oben: keine eigenen Videos. Nicht ankreuzen. |

**Ergebnis heute:** 2 sichere Haken, 5 nach einem kurzen Test, 2 bleiben leer (gehören nicht zu
Albumist). Klappen die Tests, sind es 7 von 7 möglichen.

## Wichtig: Karte und „Reise abspielen“

Die Haken gelten für die Version, die live geht. Das neue Design und die Karte „Deine Welt“ (Apples
flache Karte mit Stecknadeln, kein Globus) mit „Reise abspielen“ sind seit 30.11. in `main` (#51),
also in jeder Fassung; vor „Publish“ müssen sie dasselbe erfüllen wie der Rest. Stand am Code laut
Karte-Strang (29.11., `App/Albumist/Map/World/`):

- **Bewegung reduzieren:** Die Karte dreht und bewegt sich nie von selbst. Ist „Bewegung
  reduzieren“ an, springt sie beim Antippen einer Stecknadel, beim Start von „Reise abspielen“
  und beim Öffnen von „Deine Welt“ direkt an die Stelle, statt hinzufliegen; die Fotogeschichte
  blättert dann nicht von selbst weiter. Der Film startet nur auf Tippen und hat „Anhalten“ und
  „Schließen“; die Route zeichnet er auch mit „Bewegung reduzieren“ (nicht „alles steht still“
  zusagen).
- **VoiceOver:** Jede Stecknadel ist ein Knopf mit Namen und Zahlen, dazu der Hinweis „Zoomt
  hinein“ (Gruppe) oder „Öffnet die Fotos“. Benannt sind auch das Zuhause, „Schließen“, „Karte
  wird geladen“, „Anhalten“/„Weiter“ im Film, „Foto öffnen“ im Raster, „Vorheriges Foto“/„Nächstes
  Foto“ und „Foto x von y“. Das Blatt unten listet alle Reisen als Knöpfe und hat „Alle Länder als
  Liste“ (im Reisepass). Eine VoiceOver-Zusammenfassung der ganzen Karte gibt es nicht; nicht
  zusagen.
- **Ohne Farbe:** noch am Build prüfen, ob Route und besuchte Länder auch ohne Farbe erkennbar
  sind (Liste oder Symbol daneben).
- **Kontrast und größte Schrift:** Stecknadeln und Knöpfe liegen auf Material-Hintergrund, runde
  Knöpfe wachsen mit der Textgröße. Die Kartenbilder selbst prüft die Kontrastprüfung nicht:
  keine Kontrastzusage für die Karte. Neue Seiten kommen in `AccessibilityUITests` (Regel für jede
  neue Seite).
- **Stand der Prüfung (F-08, 1.12.2026):** Apples Audit durchquert die Karte nur auf dem Weg zur
  Länderliste; die Karte selbst, das Reiseblatt und der Film „Reise abspielen“ sind nicht im Audit und nicht in den Bildtests.
  Vor „Publish“ kommen sie in den Audit (Bau-Strecke und Senior-Prüfung), und die offenen mittleren
  Befunde der Senior-Prüfung 4 (S-20) müssen erledigt sein. Bis dahin für Karte und Film nur ankreuzen,
  was der kurze Test am iPhone unten zeigt.

## Kurzer Test am iPhone (etwa 30 Minuten, mit der letzten TestFlight-Version)

So werden aus den 🔎 echte Haken. Was nicht klappt, schickst du mir als Bildschirmfoto, und es
wird ein Befund mit Test.

1. **VoiceOver** (Einstellungen › Bedienungshilfen › VoiceOver, oder dreimal Seitentaste, wenn so
   eingestellt): Albumist löschen und neu laden, dann nur mit Wischen und Doppeltippen: „Los geht’s“
   → „Weiter“ → vollen Zugriff erlauben (die Analyse beginnt von selbst) → pausieren und weiter →
   einen Vorschlag öffnen und ein Foto herausnehmen → Alben anlegen → rückgängig machen → Reisepass
   öffnen, eine Seite blättern und schließen → in der Suche „Rom“ suchen und ein Foto groß ansehen → eine Reise aufteilen und wieder
   zusammenlegen → einen Albumnamen ändern → Einstellungen › Vollversion: Kaufblatt öffnen (im
   TestFlight kostenlos) und „Kauf wiederherstellen“ → Beispielfotos anlegen und wieder entfernen.
   Klappt jeder Schritt und wird alles verständlich vorgelesen: Haken.
2. **Voice Control** (Bedienungshilfen › Sprachsteuerung): erst unter Sprachsteuerung › Befehle
   nachsehen, wie die deutschen Befehle heißen (etwa „Namen einblenden“, „Tippe …“), dann denselben
   Weg wie bei VoiceOver per Sprache. Ein Feld per Sprache ausfüllen (z. B. Namen für einen häufigen
   Ort diktieren). Klappt alles: Haken.
3. **Ohne Farbe** (Bedienungshilfen › Anzeige & Textgröße › Farbfilter › Graustufen): „Vorschläge“,
   einen geöffneten Vorschlag, Vorschau, „Alben“ und Reisepass ansehen. Ist überall klar, was neu,
   ergänzt, fertig oder besucht ist: Haken.
4. **Größte Schrift und Kontrast** (Anzeige & Textgröße › Größerer Text ganz nach rechts, dazu
   „Kontrast erhöhen“ an): denselben Weg kurz abgehen, besonders das Anlegen der Alben (Zahl in
   der Sortier-Schau). Alles lesbar, nichts überlappt: beide Haken.

## Vorschlag für die Bedienungshilfen-Seite (optional, kurz)

Für die Support-Seite der Webseite, Abschnitt „Bedienungshilfen“:

> Albumist unterstützt VoiceOver, Sprachsteuerung, „Größerer Text“ bis zur größten Stufe, den
> Dunkelmodus, „Kontrast erhöhen“, „Transparenz reduzieren“ und „Bewegung reduzieren“. Jede
> Version wird vor dem Erscheinen automatisch mit Apples Barrierefreiheits-Prüfung getestet.
> Fehlt dir etwas? Schreib mir: [Support-Adresse].

English (support page):

> Albumist supports VoiceOver, Voice Control, Larger Text up to the largest size, Dark Mode,
> Increase Contrast, Reduce Transparency, and Reduce Motion. Every version is tested
> automatically with Apple’s accessibility audit before release. Missing something? Write to me
> at [support address].

(Lektorat 26.11.: Apples Namen der Einstellungen, „Schreib mir“ statt „uns“ wie überall, wo
Albumist als eine Person spricht; englische Fassung ergänzt.)

Erst veröffentlichen, wenn die vier Tests oben gemacht sind.

Quellen: Apple, App Store Connect Hilfe, „Overview of Accessibility Nutrition Labels“, „Manage
Accessibility Nutrition Labels“ und die Kriterienseiten je Hilfe
(developer.apple.com/help/app-store-connect/manage-app-accessibility/…), gelesen am 21.11.2026.
