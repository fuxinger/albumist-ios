# Checkliste für den App-Store-Start

Was vor dem Verkaufsstart erledigt sein muss. Wird bei jeder Entscheidung ergänzt.

## Code und GitHub
- [ ] **Repository privat oder öffentlich: Fuchs entscheidet vor dem Start** (E30-8, A115). Am 15.11.2026 plante
      Fuchs „bis kurz vor dem Start öffentlich, weil die Mac-Läufe dann kostenlos sind“. Privat reichen die freien
      Mac-Minuten nicht (rund 190 im Monat gegen rund 4.550 je Tag heute), und Xcode Cloud fällt weg wie jeder
      bezahlte Mac (E30-15, Punkt 10). Empfehlung (E30-8): öffentlich lassen. Wird es privat, ziehen vorher
      Datenschutz-Seite und Webseite in ein eigenes öffentliches Repository um (S-04, K4).
- [ ] Dependabot-Warnungen und Sicherheits-Updates eingeschaltet (nur in den GitHub-Einstellungen möglich).
- [x] Schutzregel für `main`: kein Löschen, kein Überschreiben, Änderungen nur über geprüfte Pull Requests
      (Ruleset „main schützen“, aktiv seit 30.11.2026, zuletzt geprüft 10.12.2026).
- [ ] Zwei-Schritt-Anmeldung (2FA) für das GitHub-Konto.

## Qualität
- [ ] Testplan (`docs/TEST_PLAN.md`, Abschnitt „Tore“) für den App Store erfüllt: kein Fall mit ⛔;
      jeder Fall mit ⚪ und jede Lücke in den Tests (G5) behoben oder von Fuchs bewusst offen
      gelassen, mit Grund im Testplan; alle Punkte unter „Am iPhone prüfen“ geprüft.
- [ ] Letzte TestFlight-Version auf einem echten iPhone durchgespielt: Analyse, Wärme, Hintergrund,
      Rückgängig, Kauf, große Schrift, VoiceOver.
- [ ] Voller Härtetest im Simulator auf genau dem Stand, der eingereicht wird (50.000 Fotos,
      45 Minuten gemessen; Regel Fuchs 17.11.2026): Actions > **UI stress** > Run workflow mit
      `photos` 50000 und `minutes` 45 (oder `gh workflow run ui-stress.yml --ref main -f photos=50000 -f minutes=45`);
      Abstürze, Stillstand, Antwortzeiten und Speicher im Lauf ansehen.
- [ ] **Freigabe-Zahlen F1–F13** für genau den Stand erfüllt, der eingereicht wird (Umfang 1.0 und Zahlen freigegeben
      29.11.2026, `docs/DECISIONS.md`); eingereicht wird erst, wenn alle erfüllt sind und Fuchs es sagt
      (`docs/TESTFLIGHT.md`, „Kandidaten-Stopp“).
- [ ] **Listen „nur melden“ und „bekannte Hänger“ leer** (`.github/ui-report-only.json`, `known` in `.github/hang-gate.json`) vor dem Build, der eingereicht wird, sonst Fuchs'
      Freigabe je Eintrag (E30-15, Punkt 13); `ui_evidence.py` prüft es.
- [ ] **Kein versteckter Schalter nur für Fuchs** im Stand, der eingereicht wird (`.github/hidden-switches.json` leer;
      E30-42, Apples Prüfregel 2.5.19: keine versteckten, ruhenden oder nicht dokumentierten Funktionen; seit 16.10.2026,
      vorher Teil von 2.3.1). Solange einer in der App steckt, lehnt das große Tor jeden Build ab (`hidden_switches.py`);
      heute nur „Vollversion (Test)“ (E30-86), sie
      geht, sobald ein Kauf in Fuchs' Builds geht, spätestens vor dem ersten Build für Tester.

## Marke und Recht
- [ ] Markenprüfung „Albumist“ (EUIPO, DPMA, USPTO) und Domain.
- [ ] Webseite mit Datenschutz, Support und Impressum online (PR 2, GitHub Pages).
- [ ] **Neue Fassung der Webseite veröffentlichen** (A191; Fuchs 28.12.2026: „Erst vor dem App Store“): Die
      Datenschutz-Seite nennt dann auch die Wege und Look Around des Reise-Films, die an Apple gehen, und die Startseite
      die 3 Filme gratis. Vorher noch einmal gegen die App prüfen. Ein Merge von `website/` nach `main` veröffentlicht sofort.
- [ ] **EU-Händlerstatus** (Gesetz über digitale Dienste, R-03): In App Store Connect › Business den
      Status als Händler angeben, **früh**, denn Apple prüft die Angaben, und das kann dauern. Ohne
      bestätigten Status bietet Apple die App in der EU nicht an. Als Händler zeigt Apple Anschrift,
      Telefonnummer und E-Mail auf der EU-Produktseite; sie müssen zum Impressum passen (welche
      Anschrift öffentlich steht, entscheidet Fuchs, gleiche Frage wie beim Impressum A25; der Schritt selbst ist A86;
      Hintergrund in `website/ANLEITUNG.md`, „Händler-Angaben bei Apple“).
- [ ] **`SECURITY.md`**: die App-Store-Version als unterstützt eintragen (heute nennt die Datei nur den neuesten
      TestFlight-Build und `main`); ab dem Starttag täglich Support, Bewertungen und Sicherheitsmeldungen ansehen
      (E30-15, Punkt 16).
- [ ] **Pressemappe** (`docs/launch/PRESS_KIT.md`) fertig, sobald Design und Karte stehen, mit Fuchs' eigenen
      Sätzen für Zitat und „Über dich“ (A19).
- [ ] **Bilder der Erde nur frei:** Die Weltkugel (E30-111) nutzt NASAs gemeinfreies „Blue Marble“ und die gemeinfreien Nachtlichter
      der NASA, dazu Relief und Meerestiefe von Natural Earth (`App/Albumist/Map/Resources/EarthImageSource.txt`); vor dem Einreichen prüfen, dass kein anderes Erdbild im
      App-Paket steckt.

## App Store Connect: Pflichtangaben beim Einreichen (Plugin-Prüfung 15.11., W7, W8, K6)
- [ ] **Version 1.0.0** im Projekt setzen: `App/project.yml` steht noch auf `MARKETING_VERSION: 0.1.0`
      und `CFBundleShortVersionString: "0.1.0"` (beide ändern, Build-Nummer kommt aus der TestFlight-Pipeline).
      Erst kurz vor dem Einreichen ändern, nicht jetzt.
- [ ] **Erster In-App-Kauf mit der ersten Version einreichen** (W7): Produkt `app.albumist.ios.unlock`
      (Nicht-Verbrauchsartikel) in App Store Connect anlegen, Preis, Name und Beschreibung (DE, EN),
      **Screenshot der Freischalt-Karte** für die Prüfung, Prüfnotiz zum Kauf. Feldgrenzen: Anzeigename
      höchstens 30, Beschreibung höchstens 45 Zeichen (Texte in `APP_STORE_DE.md` / `APP_STORE_EN.md`,
      „In-App-Kauf“, R-07). Auf der Versionsseite
      unter „In-App-Käufe und Abonnements“ **an Version 1.0 anhängen**. Ohne das sieht der Prüfer
      „Preis wird geladen …“ (seit W7 nicht mehr tippbar) und lehnt nach 2.1 ab.
      Familienfreigabe: zum Start aus (E30-15, Punkt 5), nach den ersten Wochen neu entscheiden (die App zählt
      geteilte Käufe schon mit).
- [ ] **Was gratis ist, steht im Store** (Prüfregel 2.3.2, A191): Beschreibung und In-App-Kauf in App Store Connect
      nennen auf Deutsch und Englisch die 3 Reisen als Film und die 10 Alben, wortgleich mit `APP_STORE_DE.md` und
      `APP_STORE_EN.md` (Texte vom 23.12.2026 oder neuer; die vom 9.12. nannten nur die Alben).
- [ ] **Startpreis** (R-07; zum Start 6,99 €, danach 9,99 €, Entscheidungen Fuchs 1.12. E30-21 und 2.12. E30-28;
      ersetzt 4,99 € und 6,99 € vom 25.11.): beim In-App-Kauf unter Preise (Price Schedule) den Startpreis 6,99 € und
      eine **geplante Preisänderung** mit Enddatum auf 9,99 € anlegen, damit der Preis von selbst auf 9,99 € geht.
      Die App zeigt „Zum Start 6,99 €“ ohne durchgestrichenen Preis und nimmt den Preis immer aus StoreKit (E30-28). Am letzten Tag des Startpreises den Werbetext
      „Startwoche“ gegen „Danach“ tauschen, deutsch und englisch („Launch week“ gegen „After“; `APP_STORE_DE.md`
      und `APP_STORE_EN.md`, „Werbetext“ / „Promotional text“; ohne neue Prüfung möglich).
      Preise erst kurz vor dem Start und nur mit dem OK von Fuchs eintragen.
- [ ] **App-Datenschutz** („Nutrition Label“): „Keine Daten erfasst“. Begründung für die Angaben:
      Fotos und Analyse bleiben auf dem Gerät; „Orte online genauer bestimmen“ schickt Koordinaten und
      die Sprache der Ortsnamen an Apples eigenen Kartendienst, nicht an uns; mit demselben Schalter lädt die Karte
      „Deine Welt“ ihre Kartenbilder von Apple (der gezeigte Ausschnitt, meist um die Reiseziele, im Reise-Film auch der nächste Ort schon vorab; keine Fotos und keine Namen),
      und der Reise-Film fragt dort nach den Wegen zwischen den Orten und nach „Umsehen“ und schickt dafür deren Koordinaten; der Kauf läuft über Apple; die Diagnose teilt
      der Nutzer nur selbst über das Teilen-Menü (freiwillige Support-Anfrage, keine laufende Erfassung).
      Keine Tracking-Domains, kein Werbe-SDK. Datenschutz-URL eintragen (siehe unten).
- [ ] **Datenschutz-Manifest** (`PrivacyInfo.xcprivacy`) mit den genutzten „Required Reason“-APIs
      (UserDefaults, Dateizeitstempel, Systemstartzeit) prüfen, vor dem Einreichen im Archiv nachsehen.
- [ ] **E-Mails nach dem Upload lesen** (R-07): Nach jedem Upload schickt Apple Hinweise per E-Mail
      („ITMS-…“, etwa zu fehlenden Gründen im Datenschutz-Manifest oder veralteten Schnittstellen).
      Sie blockieren oft nicht sofort, aber später das Einreichen: vor dem Einreichen alle lesen und beheben.
- [ ] **Altersfreigabe-Fragebogen**: überall „Keine“ → 4+. Kein Webzugang, keine Nutzerinhalte zwischen Nutzern.
      Seit 16.11.2026 gehören die Fragen „Shared Location“ und „Dating and Relationships“ dazu (Apple-Meldung vom
      02.11.2026); jede App muss sie bis 12.01.2027 beantworten, Albumist spätestens mit der Einreichung. Vorher
      klären, ob Apple das Teilen einer Reise oder einer Seite des Reisepasses als geteilten Standort zählt (A142-04).
- [ ] **Exportangabe** (Verschlüsselung): `ITSAppUsesNonExemptEncryption = false` steht schon in der
      Info.plist (nur Apples eigene HTTPS/Systemverschlüsselung, keine eigene Kryptografie). In App
      Store Connect bestätigen, keine Unterlagen nötig.
- [ ] **Support-URL** und **Datenschutz-URL** (Webseite, siehe „Marke und Recht“) eintragen; beide
      müssen auch nach dem Privatstellen des Repos erreichbar sein (K4).
- [ ] **Barrierefreiheits-Angaben** als Entwurf speichern, am Starttag „Publish“
      (`docs/launch/BARRIEREFREIHEIT_ANGABEN.md`; vorher die vier Kurztests am iPhone).
- [ ] **Karten-Prototyp** (Sandbox-Seite) vor der ersten Einreichung entfernt (`APP_REVIEW_NOTES.md`).
- [ ] **Featuring-Bewerbung** mindestens 3 Wochen, besser bis 3 Monate vorher
      (`docs/launch/FEATURING_NOMINATION.md`).
- [ ] **Öffentlicher TestFlight-Link für die Redaktion** (F-04, vor der Featuring-Bewerbung; Apple:
      „We don't feature games that we haven't played“). In App Store Connect › TestFlight eine
      **externe Gruppe** anlegen (z. B. „Redaktion“), unter „Testinformationen“ Beschreibung,
      Feedback-E-Mail, Kontakt und Datenschutz-URL ausfüllen, einen Build zuordnen und zur
      **Beta-App-Prüfung** einreichen (beim ersten Build ein bis zwei Tage). Danach „Öffentlichen Link
      aktivieren“, Höchstzahl klein halten (z. B. 100). Ein Build läuft nach 90 Tagen ab: vor dem
      Absenden und bis zum Featuring-Datum einen frischen Build in der Gruppe haben, sonst ist der Link
      leer. Der Kauf ist in TestFlight kostenlos (Sandbox). Feedback aus dieser Gruppe kommt mit der
      täglichen Abholung wie das der eingeladenen Tester. Entscheidung von Fuchs, weil der Link für
      jeden offen ist, der ihn hat.
- [ ] **Quellordner für Werbegrafik** (F-14): Apple fragt beim Featuring Bilder per E-Mail an,
      oft kurzfristig. Ordner nach `PRESS_KIT.md` Abschnitt 10 (Icon 1024 px und Ebenen,
      Bildschirmfotos ohne Rahmen und Text, Kopfbild) außerhalb des öffentlichen Repos füllen.
      **Rollen-E-Mails prüfen:** In App Store Connect die Benachrichtigungen des eigenen Kontos (Name
      oben rechts) öffnen: Mails zu App-Status, Featuring und Marketing sind an, und die hinterlegte
      Adresse wird gelesen (auch den Spam-Ordner einmal prüfen).
- [ ] **Nur bei Einreichung ab April 2027: Bildschirmfotos für „iPhone Duo“** (F-16). Laut Apples
      Seite „Screenshot specifications“ (gelesen in der Featuring-Prüfung 30.11.2026) sind sie ab April
      2027 Pflicht für Apps mit iOS-27.1-SDK oder neuer; Albumist baut mit Xcode 27.3
      (`.github/toolchain.json`). Vor dem Einreichen die Seite erneut lesen. Albumist ist nur für
      iPhone hochkant gebaut, läuft aber seit Build 63 (Xcode 27.2) auf dem Duo schon über das ganze Display,
      und geprüft hat das noch niemand. Ob, was dort kaputt aussieht, als Fehler von 1.0 gilt (Empfehlung, nach
      einem kurzen Blick im Duo-Simulator) und nur die volle Duo-Anpassung auf „Später / 1.1“ bleibt, entscheidet
      Fuchs (A115).
- [ ] **Geräte und Länder** (E30-15, Punkte 2 und 3): Mac und Apple Vision Pro in App Store Connect abwählen; auf
      dem iPad läuft Albumist als iPhone-App, dafür vorher ein Testlauf. Verfügbar in allen Ländern außer China,
      Englisch als Rückfallsprache.
- [ ] **Vorbestellung** beim Festlegen des Starts entscheiden (E30-15, Punkt 18; den Start bestimmt Fuchs).
- [ ] **Video-Gespräch mit Apples App-Prüfung** (A263, T27): 30 Minuten, auf Deutsch möglich, dienstags und donnerstags.
      Zwei bis drei Wochen vor dem Einreichen anfragen (beide Januar-Runden 2027 waren am 29.12.2026 schon voll).
      Fragenliste: Zugriff auf Fotos, eigene Landschaft, Kauf. Es ist nur Rat, keine Zusage.
      https://developer.apple.com/help/app-review/before-submitting-for-review/app-review-appointment/
- [ ] **Webseite und Links** (A263, T32, gehört zu A25): Vorschaubild für verschickte Links; Apples Band, das in Safari
      zum App Store führt (braucht die Nummer der App, erscheint erst nach dem Start); Apples Zähl-Links für die eigenen
      Beiträge, sie zeigen Zahlen frühestens 24 Stunden nach Beginn und ab fünf Personen, die darüber laden.
- [ ] **Notiz für App Review** aus `docs/launch/APP_REVIEW_NOTES.md` einfügen, **nur den englischen
      Block** (R-07), kein Login nötig. Unter „Contact Information“ Name, Telefon und E-Mail für
      Rückfragen von App Review eintragen (R-07).
- [ ] **Bildschirmaufnahme** nach dem Drehbuch in `APP_REVIEW_NOTES.md` (echte Mediathek, ca. 70 s)
      aufnehmen und bei der Prüfnotiz als Anhang hochladen (K6, R-06).
- [ ] Kategorie (Foto & Video), Untertitel, Schlüsselwörter, Bildschirmfotos und Video nach
      `SCREENSHOTS_VIDEO_PLAN.md`, Texte aus `APP_STORE_DE.md` / `APP_STORE_EN.md`; Copyright-Zeile.
- [ ] **Karte ohne Testseite** (A43): In der App-Store-Fassung öffnet der Karten-Knopf der Weltkugel („Deine Welt“ auf der Startseite) die Karte;
      es gibt keine Messseite, keine Kamera-Probe und kein „Messwerte“ mehr (App Review läuft wie TestFlight in der
      Sandbox und sähe sonst die Testseite). Geprüft von `WorldMapReleaseSourceTests` (Linux) und
      `WorldMapUITests`; vor dem Einreichen auf dem iPhone einmal antippen, auch mit ausgeschaltetem
      „Orte online genauer bestimmen“ (dann steht unter „Deine Welt“ nur der Reisepass).
- [ ] Vor dem Einreichen auf einem Gerät mit leerer Mediathek prüfen: Die Startseite „Reisen“
      zeigt „Noch keine Fotos“ mit „Mit Beispielfotos ausprobieren“; Beispielfotos anlegen, Alben
      anlegen. Dann auf der Startseite die Reise vom Februar 2025 (drei Stationen
      in den Dolomiten) mit ihrem Abspielen-Knopf starten: Sie läuft als Film (R-02; so steht es in der
      Prüfnotiz). Dafür muss „Orte online genauer bestimmen“ an sein, wie von Anfang an (E30-98). Zum Schluss Beispielfotos wieder entfernen (nur die Beispielfotos und
      ihre Alben verschwinden). Ebenso mit 30 oder mehr Fotos ohne Ort (E30-13): „Fotos ohne Ort“
      bietet denselben Knopf.
- [ ] Ab dem ersten Update: „Phasenweise Veröffentlichung für automatische Updates“ einschalten, täglich
      Abstürze und Rezensionen ansehen, bei Problemen pausieren (`docs/launch/PHASED_RELEASE.md`). Die
      Bewertungsbitte kommt nur nach neuen Alben ohne Fehler, höchstens einmal je Version
      (`ReviewPromptPolicy`).
