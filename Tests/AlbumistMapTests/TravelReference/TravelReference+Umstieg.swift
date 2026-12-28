import Foundation

// A159 T1, Sollwert-Referenz `TravelReference`: P4-R5 „Reiner Umstieg“ in der neuen Fassung (P4-R5-NEU.md Abschnitt 1,
// Annahmen A9–A16, Fragen F8, F9, F11). `UmstiegsLage` rechnet je Reise einmal alles, was von keiner Antwort abhängt:
// Bodenfotos, Aufenthalte je Land (A9), Nachbarn (A10), d und Δt (A16), die Seiten S1–S4 (A11–A14), U1, U2 (A15), beide
// Fassungen von U3, U5 und „führt weiter“ (F9); für F5 b ein zweites Mal mit dem Staat jedes Gebiets.
// `Laenderregel.reinerUmstieg` wertet je Antwort U3 (F8), U4 (F11) und die Durchreise unter F9 b aus.
// Eigene Lesarten (BERICHT.md): Außerhalb von C liegt jedes Bodenfoto mit anderem oder ohne Ländercode. Ein Foto in C ohne
// Koordinaten gehört zu keinem Aufenthalt und zählt darum wie ein gewöhnliches. „Zeitlich zwischen“ (S1) heißt in der
// Reihenfolge nach Aufnahmezeit, bei gleicher Zeit nach `id`, ohne die beiden Grenzen; ein Foto aus dem Flugzeug belegt S1
// auch ohne Koordinaten. Das Zuhause einer Seite ist das erste der Liste, dessen Zeitraum das Ortsdatum enthält; gibt es
// keins oder fehlt das Ortsdatum, hat die Seite keinen Nachbarn. Ein Land ohne Aufenthalt ist kein reiner Umstieg.

extension TravelReference {
    /// A12: Ab dieser Entfernung (km) ist das Flugzeug nach Fuchs' Zahlen schneller als der Landweg
    /// (d / 900 km/h + 0,5 h < d / 250 km/h genau ab 2250/13 km).
    static let zuhauseWeit = 2250.0 / 13
    /// A11: schnellste Reise über Land (km/h)
    static let landwegKmh = 250.0
    /// A13: „weit weg“ (km)
    static let weitWeg = 300.0
    /// Z600 (28.12.2026): schnellste Kreuzfahrt (km/h, 27 Knoten). „Weit weg“ allein heißt nur dann geflogen, wenn es schneller ging als mit
    /// dem Schiff oder der Aufenthalt nur „ein paar Stunden am Flughafen“ war: Ein Tag in einer Hafenstadt neben ihrem Flughafen ist ein
    /// Besuch (E30-110 Regel 3; „ein fehlendes Land ist schlimmer“).
    static let schiffKmh = 50.0
    /// A15: „an einem Ort“ (km)
    static let einOrt = 5.0
    /// Regel 5 aus E30-106: „ein paar Stunden“ am Flughafen
    static let einPaarStunden: TimeInterval = 6 * 3600
    /// U3 nach F8 a: weniger als 24 Stunden
    static let ohneUebernachtung: TimeInterval = 24 * 3600

    /// Ein Punkt auf der Erde in Grad.
    struct Punkt: Equatable, Sendable {
        var breite: Double
        var laenge: Double
    }

    /// A16: Großkreis-Entfernung (Haversine) in km mit Erdradius 6371 km.
    static func entfernung(_ von: Punkt, _ nach: Punkt) -> Double {
        let grad = Double.pi / 180
        let phi1 = von.breite * grad, phi2 = nach.breite * grad
        let halbeBreite = (phi2 - phi1) / 2, halbeLaenge = (nach.laenge - von.laenge) * grad / 2
        let h = sin(halbeBreite) * sin(halbeBreite) + cos(phi1) * cos(phi2) * sin(halbeLaenge) * sin(halbeLaenge)
        return 2 * 6371 * asin(Swift.min(1, h.squareRoot()))
    }

    /// Eine Seite eines Aufenthalts: Nachbar (A10), d, Δt und die Gründe S1–S4, die sie zur Flug-Seite machen.
    struct Seite: Sendable {
        /// Foto-Id, „Zuhause“ oder leer (kein Nachbar)
        var nachbar: String?
        var punkt: Punkt?
        /// d in km
        var abstand: Double?
        /// Δt in Sekunden, nur bei einem Foto als Nachbar
        var zeit: TimeInterval?
        /// S1–S4, die gelten; leer heißt Landseite
        var gruende: [String] = []

        var flug: Bool { !gruende.isEmpty }
        /// Landseite mit einem Nachbarn (Durchreise, F9)
        var landMitNachbar: Bool { nachbar != nil && !flug }

        /// Kontrolle: „Zuhause, 4307,4 km: Flug S3“, „M11, 57,8 km, 1 h 45 min: Land“, „kein Nachbar: Land“.
        var text: String {
            var teile = [nachbar ?? "kein Nachbar"]
            if let abstand { teile.append("\(TravelReference.komma(abstand)) km") }
            if let zeit { teile.append(TravelReference.spanneText(zeit)) }
            return teile.joined(separator: ", ") + ": " + (flug ? "Flug " + gruende.joined(separator: " ") : "Land")
        }
    }

    /// Durchreise (F9 neu): Der Nachbar danach liegt weiter vom Nachbarn davor entfernt als das erste Foto des Aufenthalts
    /// (sonst Hin und Zurück, ein Ausflug).
    struct Weiter: Sendable {
        /// Nachbar danach bis Nachbar davor (km)
        var nachbarn: Double
        /// erstes Foto des Aufenthalts bis Nachbar davor (km)
        var erstes: Double

        var ja: Bool { nachbarn > erstes }
        var text: String {
            let links = TravelReference.komma(nachbarn), rechts = TravelReference.komma(erstes)
            return ja ? "ja: \(links) km > \(rechts) km" : "nein: \(links) km ≤ \(rechts) km"
        }
    }

    /// Ein Aufenthalt in einem Land (A9) mit allem, was von keiner Antwort abhängt.
    struct Aufenthalt: Sendable {
        var land: String
        /// in zeitlicher Folge
        var fotoIds: [String]
        /// U1: alle Fotos am Flughafen
        var amFlughafen: Bool
        /// Regel 5 aus E30-106: alle Fotos höchstens 1,5 km von der Mitte des Flughafens
        var amGebaeude: Bool
        /// U2: größter Abstand zweier Fotos (km)
        var abstand: Double
        /// U3 nach F8 a: vom ersten bis zum letzten Foto
        var spanne: TimeInterval
        /// U3 nach F8 b: Zahl der Ortsdaten; leer, wenn einem Foto das Ortsdatum fehlt
        var ortsdaten: Int?
        var davor: Seite
        var danach: Seite
        /// leer, wenn eine Seite keinen Nachbarn hat
        var weiter: Weiter?

        var u2: Bool { abstand <= TravelReference.einOrt }
        func u3(_ f8: FrageF8) -> Bool { f8 == .a ? spanne < TravelReference.ohneUebernachtung : ortsdaten == 1 }
        func u4(_ f11: FrageF11) -> Bool { f11 == .a ? davor.flug && danach.flug : davor.flug || danach.flug }

        /// U1–U3: nur Stunden an einem Flughafen, geflogen oder nicht.
        func nurAmFlughafen(_ f8: FrageF8) -> Bool { amFlughafen && u2 && u3(f8) }
        /// Regel 5 aus E30-106 (Fuchs 22.12.2026): „ein paar Stunden an einem Flughafen“, höchstens sechs.
        var einPaarStunden: Bool { amGebaeude && spanne <= TravelReference.einPaarStunden }

        /// U1–U4: Der Aufenthalt ist ein Umstieg.
        func istUmstieg(_ antworten: Antworten) -> Bool { nurAmFlughafen(antworten.f8) && u4(antworten.f11) }

        /// F9 (neu), ohne U5 (prüft der Aufrufer): an einem Ort, ohne Übernachtung, zwei Landseiten mit Nachbarn, führt weiter;
        /// Flughafen oder Bahnhof spielt keine Rolle.
        func istDurchreise(_ f8: FrageF8) -> Bool {
            u2 && u3(f8) && davor.landMitNachbar && danach.landMitNachbar && (weiter?.ja ?? false)
        }

        /// Kontrolle: „D1–D3 (3): Flughafen ja, 0,0 km, 1 h 30 min, 1 Ortsdatum“.
        var text: String {
            let fotos = fotoIds.count == 1 ? (fotoIds.first ?? "") : "\(fotoIds.first ?? "")–\(fotoIds.last ?? "")"
            let daten = ortsdaten.map { $0 == 1 ? "1 Ortsdatum" : "\($0) Ortsdaten" } ?? "Ortsdatum fehlt"
            return "\(fotos) (\(fotoIds.count)): Flughafen \(amFlughafen ? "ja" : "nein"), \(TravelReference.komma(abstand)) km, "
                + "\(TravelReference.spanneText(spanne)), \(daten)"
        }

        /// Kontrolle je Antwort: die erfüllten Bedingungen und „Umstieg“, „Durchreise“ oder „kein Umstieg“.
        func art(_ antworten: Antworten, u5: Bool) -> String {
            let erfuellt = [amFlughafen, u2, u3(antworten.f8), u4(antworten.f11), u5]
            let liste = erfuellt.enumerated().filter { $0.element }.map { "U\($0.offset + 1)" }.joined(separator: " ")
            let art = istUmstieg(antworten) ? "Umstieg" : (u5 && istDurchreise(antworten.f8) ? "Durchreise" : "kein Umstieg")
            return (liste.isEmpty ? "–" : liste) + ": " + art
        }
    }

    /// Ein Bodenfoto: Reisefoto mit Koordinaten, nicht aus dem Flugzeug, nicht `zuHause` (NOTIZEN Lesart 4).
    struct Bodenfoto: Sendable {
        var foto: Foto
        var punkt: Punkt
        /// Ländercode, unter F5 b der Staat eines Gebiets
        var land: String?
    }

    /// P4-R5 (neu) für eine Reise: ihre Aufenthalte je Land und alles, was von keiner Antwort abhängt.
    struct UmstiegsLage: Sendable {
        /// Land → Aufenthalte in zeitlicher Folge (A9)
        var jeLand: [String: [Aufenthalt]] = [:]
        /// Bodenfotos der Reise ohne Ländercode und außerhalb jedes Gebiets (U5)
        var ohneLand = 0
        /// Aufenthalte in Gebieten ohne Ländercode (U5): zählen für „woanders“ wie die in einem Land
        var gebiete: [Aufenthalt] = []
        /// Kontrolle: „Reise.Land#n“ (Fotos, U1–U3), „….davor“, „….danach“, „….weiter“ → Text
        var texte: [String: String] = [:]

        init() {}

        /// `karte` bildet Gebiete mit eigenem Ländercode auf ihren Staat ab (F5 b) oder ist leer.
        init(_ reise: Reise, fotos: [String: Foto], datum: [String: Ortsdatum], zuhause: [Zuhause], karte: [String: String]) {
            let alle = reise.fotoIds.compactMap { fotos[$0] }.filter { !$0.zuHause }.sorted(by: frueher)
            let boden = alle.compactMap { foto -> Bodenfoto? in
                guard !foto.imFlugzeug, let punkt = foto.punkt else { return nil }
                return Bodenfoto(foto: foto, punkt: punkt, land: foto.land.map { karte[$0] ?? $0 })
            }
            let umgebung = Umgebung(boden: boden, flug: alle.filter(\.imFlugzeug), datum: datum, zuhause: zuhause)
            ohneLand = boden.count { $0.land == nil && $0.foto.gebiet == nil }
            // A9: Ein Aufenthalt ist eine größte Folge von Bodenfotos in einem Land; Flugzeugfotos und Fotos ohne Koordinaten
            // sind nicht in `boden` und trennen darum keinen.
            var start = 0
            while start < boden.count {
                var ende = start
                while ende + 1 < boden.count, boden[ende + 1].land == boden[start].land,
                      boden[start].land != nil || boden[ende + 1].foto.gebiet == boden[start].foto.gebiet { ende += 1 }
                if let land = boden[start].land {
                    let aufenthalt = umgebung.aufenthalt(land, von: start, bis: ende)
                    jeLand[land, default: []].append(aufenthalt)
                    trage(aufenthalt, "\(reise.id).\(land)#\(jeLand[land]?.count ?? 0)")
                } else if let gebiet = boden[start].foto.gebiet {
                    gebiete.append(umgebung.aufenthalt(gebiet, von: start, bis: ende))
                }
                start = ende + 1
            }
        }

        private mutating func trage(_ aufenthalt: Aufenthalt, _ name: String) {
            texte[name] = aufenthalt.text
            texte[name + ".davor"] = aufenthalt.davor.text
            texte[name + ".danach"] = aufenthalt.danach.text
            if let weiter = aufenthalt.weiter { texte[name + ".weiter"] = weiter.text }
        }
    }

    /// Die Bodenfotos einer Reise mit dem, was ein Aufenthalt zum Rechnen braucht.
    struct Umgebung {
        let boden: [Bodenfoto]
        /// Fotos der Reise aus dem Flugzeug (S1, A14)
        let flug: [Foto]
        let datum: [String: Ortsdatum]
        let zuhause: [Zuhause]

        /// Der Aufenthalt aus den Bodenfotos `start` bis `ende` (eine größte Folge in `land`).
        func aufenthalt(_ land: String, von start: Int, bis ende: Int) -> Aufenthalt {
            let fotos = boden[start...ende]
            let erstes = boden[start], letztes = boden[ende]
            let vorher = start > 0 ? boden[start - 1] : nil
            let nachher = ende + 1 < boden.count ? boden[ende + 1] : nil
            // S1 (A14): ein Foto aus dem Flugzeug zwischen Nachbarfoto und Aufenthalt; ohne Nachbarfoto irgendwann davor bzw. danach.
            let flugDavor = flug.contains { flugfoto in
                (vorher.map { frueher($0.foto, flugfoto) } ?? true) && frueher(flugfoto, erstes.foto)
            }
            let flugDanach = flug.contains { flugfoto in
                frueher(letztes.foto, flugfoto) && (nachher.map { frueher(flugfoto, $0.foto) } ?? true)
            }
            let amGebaeude = fotos.allSatisfy { $0.foto.flughafen && !$0.foto.nurUmkreis }
            let spanne = letztes.foto.zeitUTC.timeIntervalSince(erstes.foto.zeitUTC)
            let einPaarStunden = amGebaeude && spanne <= TravelReference.einPaarStunden
            let davor = seite(erstes, nachbar: vorher, flugzeug: flugDavor, einPaarStunden: einPaarStunden)
            let danach = seite(letztes, nachbar: nachher, flugzeug: flugDanach, einPaarStunden: einPaarStunden)
            var abstand = 0.0
            for (index, foto) in fotos.enumerated() {
                for anderes in fotos.dropFirst(index + 1) { abstand = Swift.max(abstand, entfernung(foto.punkt, anderes.punkt)) }
            }
            var weiter: Weiter?
            if let dort = davor.punkt, let dann = danach.punkt {
                weiter = Weiter(nachbarn: entfernung(dann, dort), erstes: entfernung(erstes.punkt, dort))
            }
            let daten = fotos.map { datum[$0.foto.id] }
            return Aufenthalt(
                land: land, fotoIds: fotos.map(\.foto.id), amFlughafen: fotos.allSatisfy(\.foto.flughafen),
                amGebaeude: amGebaeude, abstand: abstand, spanne: spanne,
                ortsdaten: daten.contains(nil) ? nil : Set(daten.compactMap { $0 }).count, davor: davor, danach: danach,
                weiter: weiter)
        }

        /// Die Seite vor `hier` (erstes Foto) oder nach `hier` (letztes Foto): S2 und S4 bei einem Foto als Nachbarn, S3 beim
        /// Zuhause (A10–A13); `flugzeug` ist S1. S4 nur schneller als ein Schiff oder nach ein paar Stunden am Flughafen (Z600).
        func seite(_ hier: Bodenfoto, nachbar: Bodenfoto?, flugzeug: Bool, einPaarStunden: Bool) -> Seite {
            var seite = Seite(gruende: flugzeug ? ["S1"] : [])
            if let nachbar {
                let abstand = entfernung(nachbar.punkt, hier.punkt)
                let zeit = abs(hier.foto.zeitUTC.timeIntervalSince(nachbar.foto.zeitUTC))
                seite.nachbar = nachbar.foto.id
                seite.punkt = nachbar.punkt
                seite.abstand = abstand
                seite.zeit = zeit
                if zeit / 3600 < abstand / landwegKmh { seite.gruende.append("S2") }
                if abstand > weitWeg, einPaarStunden || zeit / 3600 < abstand / schiffKmh { seite.gruende.append("S4") }
            } else if let daheim = geltendesZuhause(zuhause, am: datum[hier.foto.id]) {
                let abstand = entfernung(daheim.punkt, hier.punkt)
                seite.nachbar = "Zuhause"
                seite.punkt = daheim.punkt
                seite.abstand = abstand
                if abstand > zuhauseWeit { seite.gruende.append("S3") }
            }
            return seite
        }
    }

    /// Zahl mit einer Nachkommastelle und Komma, kaufmännisch gerundet („57,8“).
    static func komma(_ wert: Double) -> String {
        let zehntel = Int((wert * 10).rounded())
        return "\(zehntel / 10),\(zehntel % 10)"
    }

    /// Zeitspanne auf ganze Minuten gerundet („1 h 45 min“, „53 min“, „13 h“).
    static func spanneText(_ sekunden: TimeInterval) -> String {
        let minuten = Int((sekunden / 60).rounded())
        if minuten < 60 { return "\(minuten) min" }
        return minuten % 60 == 0 ? "\(minuten / 60) h" : "\(minuten / 60) h \(minuten % 60) min"
    }
}
