# Featuring-Check (Stand 14.11.2026)

> Nachtrag 21.11.2026: Teils veraltet. Glasknöpfe (`glassProminent`/`glass`) gibt es im Code
> heute nicht, Liquid Glass kommt nur über die Systemleisten. Name, Icon und TestFlight sind
> erledigt. Aktuelle Unterlagen: `FEATURING_NOMINATION.md`, `BARRIEREFREIHEIT_ANGABEN.md`,
> `SCREENSHOTS_VIDEO_PLAN.md`.

Womit Apple Apps für Empfehlungen im App Store auswählt (laut Apple: Gestaltung,
Bedienbarkeit, Barrierefreiheit, Lokalisierung, Einzigartigkeit, aktuelle Apple-Technik,
gute Produktseite) und wie Albumist dasteht.

## Erledigt

| Bereich | Stand |
|---|---|
| iOS-27-Design | Systemleisten in Liquid Glass, Tab-Leiste schrumpft beim Scrollen, Suche als eigener Tab, Glasknöpfe (`glassProminent`/`glass`) |
| Apple-Technik | SwiftUI, Vision (neue Swift-API), Foundation Models auf dem Gerät (Namen, Suche in Sätzen; die Foto-Geschichte ist für 1.0 herausgenommen, E30-70), App Intents, Spotlight (`IndexedEntity`), BackgroundTasks mit Fortschritt auf dem Sperrbildschirm, StoreKit 2 |
| Siri und Kurzbefehle | „Spiel meinen Film aus Italien“, „Spiel meinen letzten Film“, „Zeig meine letzte Reise“ (A217, mit Nachfrage, wenn mehrere Reisen passen), „Neue Fotos sortieren“, „Fotos aus Italien in Albumist“, „Offene Vorschläge“, Vorschlag öffnen |
| Spotlight | Reisen mit Zeit und Fotozahl, Länder („Italien, 120 Fotos“) und offene Vorschläge, Antippen öffnet sie |
| Barrierefreiheit | VoiceOver-Beschriftungen, Dynamic Type bis zur größten Stufe mit eigenem Layout, Dunkelmodus mit eigenen Farbvarianten, Bewegung reduzieren im Reisepass, Tippflächen mindestens 44 pt, automatischer Barrierefreiheits-Audit in jedem UI-Testlauf |
| Haptik | Vibration bei Erfolg und Fehler beim Umsetzen |
| Datenschutz | alles auf dem Gerät, keine Daten erhoben, Datenschutz-Manifest, keine Fremdbibliotheken |
| Geschäftsmodell | Einmalkauf, kein Abo, keine Werbung (kommt bei Apple-Redaktionen gut an) |
| Teilen | Eine Reise mit Foto und Route und Seiten des Reisepasses als Bild (Weiterempfehlung) |
| Sprachen | Deutsch und Englisch, vollständig |
| Qualität | 180+ automatische Tests, UI-Durchlauf mit Screenshots bei jedem Stand |

## Offen, braucht einen Mac oder das Entwicklerkonto (Stand 4.12.2026)

| Was | Warum | Wer |
|---|---|---|
| App-Icon im Icon-Composer-Format (`.icon`, Glas-Ebenen) | iOS 26 und 27 zeigen Icons in Glas, Klar und Getönt; Apple achtet bei Empfehlungen darauf | erledigt: `AppIcon.icon` (DS-20, seit 21.11.2026), gebaut mit Xcode 27 auf den Macs der Bau-Strecke |
| Endgültiger App-Name | „Sortly“ war vergeben | erledigt: „Albumist“, der Name bleibt (Fuchs, E30-17, 1.12.2026) |
| Test auf echten iPhones (TestFlight) | Tempo und Wärme bei 50.000+ Fotos, iCloud-Mediatheken | läuft für Fuchs mit den Tagesbuilds; die Tester folgen |
| Nominierung in App Store Connect | 6 bis 12 Wochen vor dem Start (Text liegt in `FEATURING_NOMINATION.md`) | Entwicklerkonto |
| Barrierefreiheits-Angaben („Accessibility Nutrition Labels“) | VoiceOver, Sprachsteuerung, größerer Text, Dunkelmodus, ausreichender Kontrast, Bewegung reduzieren: alles unterstützt, nur noch eintragen | App Store Connect |
| Produktseite | Screenshots für 6,9″ (die App gibt es nur fürs iPhone), kurzes Vorschauvideo, Werbetext | Vorlagen aus den UI-Screenshots |

## Sinnvoll für ein Update (erhöht die Chancen weiter)

- Widget für Home- und Sperrbildschirm („3 neue Reisen gefunden“) und ein Kontrollzentrum-Schalter.
- Live Activity für die erste große Analyse.
- Weitere Sprachen: Französisch, Spanisch, Italienisch, Japanisch (der Katalog ist vorbereitet).
- In-App-Event zum Jahreswechsel („Ordnung für das neue Jahr“).
