import Foundation
import AlbumistCore
import AlbumistMap

/// What „Deine Welt“ says (E30-111, draft 1).
@MainActor
enum EarthWords {
    /// Under the title: „8 Länder · 12 Reisen“; trips at home alone „3 Reisen“.
    static func subtitle(_ content: EarthContent, year: Int?) -> String {
        let countries = content.countries(year: year).count, trips = content.tripCount(year: year)
        guard trips > 0 else { return String(localized: "Noch keine Reise") }
        return Counted.join([countries > 0 ? String(localized: "\(countries) Länder") : nil, String(localized: "\(trips) Reisen")].compactMap { $0 })
    }

    /// The earth for VoiceOver: which countries have their colour. The trips are the cards below.
    static func earth(_ content: EarthContent, year: Int?) -> String {
        let names = content.countries(year: year).map(PassportStyle.countryName).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        let coloured = names.isEmpty ? nil : String(localized: "Farbe haben: \(names.formatted(.list(type: .and))).")
        let home = content.homeCountry.map { String(localized: "\(PassportStyle.countryName($0)) ist dein Zuhause.") }
        return [String(localized: "Weltkugel."), content.isEmpty ? nil : coloured, content.isEmpty ? nil : home].compactMap { $0 }.joined(separator: " ")
    }

    /// Down on Apple's map, whose countries have no colour of their own: which trip is in the middle.
    static func map(_ trip: String?) -> String {
        trip.map { String(localized: "Karte. In der Mitte: \($0).") } ?? String(localized: "Karte")
    }

    /// „Oktober 2024 · 6 Tage · 16 Fotos“: over several lines a dot ends one and never begins the next.
    static func line(_ card: PassportTrip?, of trip: EarthContent.Trip) -> String {
        (card?.line ?? String(trip.year)).replacingOccurrences(of: " · ", with: "\u{00A0}· ")
    }

    /// What a tap on the earth found.
    struct Land {
        var name: String
        var line: String
        /// Where the passport has a page for it.
        var country: String?
    }

    static func land(_ land: EarthContent.Land) -> Land {
        switch land {
        case .known(let code, let trips, let isHome):
            let line = Counted.join([isHome ? String(localized: "Zuhause") : nil, trips > 0 ? String(localized: "\(trips) Reisen") : nil].compactMap { $0 })
            // Counted by the user's yes in the passport, though no trip led there.
            return Land(name: PassportStyle.countryName(code), line: line.isEmpty ? String(localized: "zählt mit") : line, country: isHome ? nil : code)
        case .transfer(let code, let counted):
            let line = counted ? String(localized: "nur umgestiegen, zählt mit") : String(localized: "nur umgestiegen")
            return Land(name: PassportStyle.countryName(code), line: line, country: counted ? code : nil)
        case .asked(let code, let isDeclined):
            let line = isDeclined ? String(localized: "zählt nicht mit") : String(localized: "Warst du hier? Dein Reisepass fragt danach.")
            return Land(name: PassportStyle.countryName(code), line: line)
        case .unknown(let code):
            return Land(name: PassportStyle.countryName(code), line: String(localized: "hier warst du noch nicht"))
        case .disputed(let key):
            return Land(name: PassportStyle.countryName(key), line: String(localized: "Umstrittenes Gebiet"))
        }
    }

    /// The large year or number of the story, and what stands under it.
    static func story(_ telling: EarthModel.Telling) -> (large: String, small: String) {
        switch telling {
        case .home(let year): (String(year), String(localized: "Zuhause"))
        case .quiet(let year): (String(year), " ")
        case .step(let year, .country(let code, let number)):
            (String(year), String(localized: "\(PassportStyle.countryName(code)) · \(ordinal(number)) Land"))
        case .step(let year, .two(let first, let second)):
            (String(year), [first, second].map(PassportStyle.countryName).formatted(.list(type: .and)))
        case .step(let year, .several(let count)): (String(year), String(localized: "\(count) neue Länder"))
        case .total(let countries, let since): (String(localized: "\(countries) Länder"), String(localized: "seit \(String(since))"))
        }
    }

    /// „6.“, in English “6th”.
    private static func ordinal(_ number: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .ordinal
        formatter.locale = Bundle.main.preferredLocalizations.first.map(Locale.init(identifier:)) ?? .current
        return formatter.string(from: NSNumber(value: number)) ?? "\(number)."
    }

    /// The same in one sentence, for VoiceOver.
    static func told(_ telling: EarthModel.Telling?) -> String {
        guard let telling else { return "" }
        let words = story(telling)
        return "\(words.large), \(words.small)"
    }
}

/// The globe's lines in the diagnostic report: how long its pictures took and how much memory, or why it could not be drawn. No place, no
/// country.
enum EarthDiagnostics {
    private static let key = "world.earth.last", tileKey = "world.earth.tile", turnKey = "world.earth.tileTurn"
    private static let mapKey = "world.earth.map", passageKey = "world.earth.passage"

    static func store(loadMilliseconds: Int, megabytes: Int) {
        UserDefaults.standard.set("geladen in \(loadMilliseconds) ms, \(megabytes) MB Bilder", forKey: key)
    }

    /// Apple's map over the globe: how long it took until it could be seen.
    static func store(mapMilliseconds: Int) {
        UserDefaults.standard.set("Apples Karte nach \(mapMilliseconds) ms", forKey: mapKey)
    }

    /// The longest wait between two pictures on the last way from the globe to the map.
    static func store(passageMilliseconds: Int) {
        UserDefaults.standard.set("Übergang, längste Pause \(passageMilliseconds) ms", forKey: passageKey)
    }

    static func store(problem: String) {
        UserDefaults.standard.set("nicht gezeichnet: \(problem.prefix(300))", forKey: key)
    }

    /// The start page's tile (`EarthStill`): how long its one picture took, and the memory of the earth's pictures meanwhile.
    static func store(tileMilliseconds: Int, megabytes: Int) {
        UserDefaults.standard.set("gezeichnet in \(tileMilliseconds) ms, kurz \(megabytes) MB Bilder", forKey: tileKey)
    }

    static func store(tileProblem: String) {
        UserDefaults.standard.set("nicht gezeichnet: \(tileProblem.prefix(300))", forKey: tileKey)
    }

    /// The tile's one turn to a new trip (`EarthStill.turn`): how evenly its pictures came.
    static func store(_ turned: EarthStill.Turned) {
        UserDefaults.standard.set("\(turned.pictures) Bilder, das längste stand \(turned.longest) ms", forKey: turnKey)
    }

    static func lines() -> [String] {
        [("Weltkugel", [key, mapKey, passageKey]), ("Weltkugel auf der Kachel", [tileKey]), ("Letzte Drehung zur neuen Reise", [turnKey])]
            .compactMap { name, keys in
                let known = keys.compactMap { UserDefaults.standard.string(forKey: $0) }
                return known.isEmpty ? nil : "\(name): \(known.joined(separator: ", "))"
            }
    }
}
