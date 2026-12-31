#if ALBUMIST_OWNER
import Foundation

/// What the page says to the app (`webkit.messageHandlers.welt`).
enum OwnWorldMessage: Hashable, Sendable {
    /// It draws. `isRight`: it checked its own picture; a wrong one never shows. `rate`: the pictures a second it means to draw, where it says so.
    case ready(isRight: Bool, rate: Int?)
    /// It has the film's way and the maps for its beginning.
    case flight
    case beat(Beat)
    case failed(String)

    /// Once a second: how it runs.
    struct Beat: Codable, Hashable, Sendable {
        /// The film's time of its last picture, and when that was (milliseconds since 1970), where it says so.
        var time: Double
        var clock: Double?
        /// So many milliseconds later it is to be on the screen: the picture is that of the later moment.
        var lead: Double?
        /// Pictures a second, and milliseconds from one to the next: in the middle, and of the slowest twentieth.
        var pictures: Double
        var milliseconds: Double
        var slowest: Double
        /// How coarse it draws by itself: 0 is the finest.
        var step: Int
        var scale: Double
        /// Megabytes on the graphics chip as it reckons them.
        var graphics: Double?
        /// Pictures that came late since the last beat, and the latest of them (from edition 4 on).
        var hitches: Int?
        var worst: Hitch?
    }

    struct Hitch: Codable, Hashable, Sendable {
        var time: Double
        var milliseconds: Double
        /// What the page did just before, in its own words.
        var cause: String
    }

    init?(_ body: Any) {
        guard let words = body as? [String: Any], let kind = words["art"] as? String else { return nil }
        switch kind {
        case "bereit": self = .ready(isRight: Self.yes(words["gut"]), rate: Self.number(words["bilder"]).map { Int(min(max($0, 0), 999)) })
        case "fahrt": self = .flight
        case "fehler": self = .failed(String((words["text"] as? String ?? "").prefix(120)))
        case "takt":
            guard let time = Self.number(words["t"]) else { return nil }
            self = .beat(Beat(time: time, clock: Self.number(words["uhr"]), lead: Self.number(words["vorlauf"]),
                              pictures: Self.number(words["bilder"]) ?? 0, milliseconds: Self.number(words["ms"]) ?? 0,
                              slowest: Self.number(words["ms95"]) ?? 0,
                              step: Self.number(words["stufe"]).map { Int(min(max($0, 0), 99)) } ?? 0, scale: Self.number(words["skala"]) ?? 1,
                              graphics: Self.number(words["speicher"]).map { min(max($0, 0), Self.most) },
                              hitches: Self.number(words["ruckler"]).map { Int(min(max($0, 0), 999)) },
                              worst: Self.hitch(words["schlimm"])))
        default: return nil
        }
    }

    private static func yes(_ value: Any?) -> Bool { value as? Bool ?? ((value as? NSNumber)?.boolValue ?? false) }

    /// `[film's time, milliseconds, what ran, what it did just before, …]`
    private static func hitch(_ value: Any?) -> Hitch? {
        guard let row = value as? [Any], row.count >= 4, let time = number(row[0]), let milliseconds = number(row[1]) else { return nil }
        return Hitch(time: time, milliseconds: milliseconds, cause: String((row[3] as? String ?? "").prefix(80)))
    }

    /// The most megabytes or milliseconds it may say: a number no `Int` holds ended the app (Z835).
    static let most = 99_999.0

    static func number(_ value: Any?) -> Double? {
        let found = (value as? NSNumber)?.doubleValue ?? value as? Double ?? (value as? Int).map(Double.init)
        return found.flatMap { $0.isFinite ? $0 : nil }
    }

    /// The heights in the page's answer to `welt.orte`: the third number of each place.
    static func heights(_ answer: Any?) -> [Double]? {
        guard let rows = answer as? [Any] else { return nil }
        let heights = rows.compactMap { row in (row as? [Any]).flatMap { $0.count >= 3 ? number($0[2]) : nil } }
        return heights.count == rows.count ? heights : nil
    }

    /// The answer to `OwnWorldWord.picture`: the picture as the page tells it, and the milliseconds it waited for its frame and made it.
    struct Picture: Hashable, Sendable {
        let told: String, waited: Int, made: Int

        init?(_ answer: Any?) {
            guard let row = answer as? [Any], row.count == 3, let told = row[0] as? String,
                  let waited = number(row[1]), let made = number(row[2]) else { return nil }
            (self.told, self.waited, self.made) = (told, Int(min(max(waited, 0), most).rounded()), Int(min(max(made, 0), most).rounded()))
        }
    }

    /// `kamera` in its answer to `welt.fahrt`: the way it looks along itself; nil without one.
    static func ways(_ answer: Any?) -> [[Double]]? {
        guard let rows = (answer as? [String: Any])?["kamera"] as? [Any], !rows.isEmpty else { return nil }
        let ways = rows.compactMap { row in (row as? [Any]).map { $0.compactMap(number) } }
        return ways.count == rows.count ? ways : nil
    }
}

/// What the app says to the page, as the script it runs there. Every number goes in as JSON, so nothing can break the script.
enum OwnWorldWord {
    /// Answers with the page's own answer.
    static let flight = "return await window.welt.fahrt(JSON.parse(werte))"
    /// Metres above the sea: a landscape in the mountains may count its own from higher up.
    static let heights = "const grund = window.welt.stand?.().ort?.h || 0; return window.welt.orte(JSON.parse(orte)).map(p => [p[0], p[1], p[2] + grund])"
    /// Whether the page can let a photo arise in its landscape at all.
    static let arises = "return typeof window.welt.sicht === 'function' && typeof window.welt.genau === 'function'"
    /// After the flight: what the page draws in the photos' directions (`OwnWorldSight`), and then which photos arise there and how.
    static let sight = "return await window.welt.sicht(JSON.parse(fotos), breite)"
    static let exact = "return await window.welt.genau(JSON.parse(fotos))"
    /// After the flight: the page draws the line itself (`OwnWorldThread`). Answers with true once it has every road.
    static let thread = """
        const linie = JSON.parse(weg);
        return window.welt.linie({...linie, faden: window.welt.orte(linie.halte).map(p => ({p}))}) === linie.wege.length;
        """
    /// After the line: the photos the film ends in (`OwnWorldPhotos`). Answers with how many the page takes, and where it shows each one's place
    /// as its landscape begins to go out of focus.
    static let photos = """
        const grund = window.welt.stand?.().ort?.h || 0;
        const liste = JSON.parse(fotos).map(foto => ({...foto, ort: [foto.ort[0], foto.ort[1], foto.ort[2] - grund]}));
        const zahl = await window.welt.fotos(liste);
        return [zahl, liste.map(foto => window.welt.fotoOrt?.(foto.halt) ?? null)];
        """
    /// The page's picture as it is on the screen, drawn in the same moment: a copy taken later is empty. With the milliseconds until that moment
    /// came and those the picture took.
    static let picture = """
        const von = performance.now();
        return await new Promise(fertig => requestAnimationFrame(() => {
            const ab = performance.now(); let bild = '';
            try { bild = document.querySelector('canvas').toDataURL('image/jpeg', 0.95); } catch (e) {}
            fertig([bild, ab - von, performance.now() - ab]);
        }));
        """

    static func flight(_ track: OwnWorldTrack, look: OwnWorldLook, below: Double, height: Double, lead: Double) -> String? {
        struct Way: Encodable {
            var werte: [[Double]]
            var takt: Double
            var ab: Double
            var unten: Double
            var hoehe: Double
            var vorlauf: Double
            var blick: String
        }
        let way = Way(werte: track.values, takt: OwnWorldTrack.rate, ab: track.start, unten: below, hoehe: height, vorlauf: lead, blick: look.view)
        return (try? JSONEncoder().encode(way)).flatMap { String(data: $0, encoding: .utf8) }
    }

    /// `clock`: the milliseconds since 1970 of the screen's clock at 0.
    static func order(_ order: OwnWorldClock.Order, clock: Double) -> String {
        switch order {
        case .halt(let time): "window.welt.halt(\(time))"
        case .play(let time, let now, let pace): "window.welt.spiele({t:\(time),uhr:\(clock + now * 1_000),tempo:\(pace)})"
        }
    }
}
#endif
