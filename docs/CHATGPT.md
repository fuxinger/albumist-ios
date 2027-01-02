# Zusammenarbeit mit ChatGPT: alle Regeln im Wortlaut

Am 29.12.2026 aus CLAUDE.md hierher verschoben, nichts gestrichen (A238, A264). Lesen, bevor man ChatGPT eine Aufgabe
gibt, eine Lieferung von dort annimmt, in `GEMEINSAM.md` schreibt oder an der Oracle-Queue arbeitet. Die Prüfung
`register.py` im Research-Repo vergleicht den Rahmen A128-R in dieser Datei mit `AGENTS.md`. Was für alle Stränge gilt
(E30-49, E30-51, E30-55, E30-56, E30-63 im Wortlaut, die Gegenprüfung nach E30-47 und E30-66 kurz), steht auch in
CLAUDE.md, „Freigaben, Sollwerte und ChatGPT“; weichen die Fassungen einmal voneinander ab, gilt die mit der jüngeren
Entscheidung von Fuchs, sonst CLAUDE.md. „Diese Regeln“, „Regel oben“, „Nie“, „Zweitprüfung (oben)“ und „Nicht auf das Go
eines anderen Strangs warten“ meinen im Wortlaut unten die CLAUDE.md.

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

Starten (Fuchs 2.1.2027, E30-254: „Lass mich die Chati Aufgaben starten. Bin nicht sicher ob der Wecker pro nimmt“, „Achso,
ja nur für neue. Ist klar“): Jede neue Aufgabe startet Fuchs selbst und wählt dabei die Stufe. Claude legt den Auftrag in
`handoffs/` ab und gibt ihm einen kurzen Text zum Einfügen. Korrekturen und Antworten zu einer laufenden Aufgabe schreibt
Claude direkt in Pull Request 8 des Research-Repos.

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
