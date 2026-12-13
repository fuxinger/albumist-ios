import Foundation

/// Which trip film the app plays (Fuchs 4.12.2026, E30-42 in `docs/DECISIONS.md`: „gemessen wird mit einem Build nur für
/// Fuchs, in dem der neue Film hinter einem versteckten Schalter steckt, der bisherige Film bleibt Standard“). Testers
/// never see the switch.
public enum FilmEdition: String, Codable, Hashable, Sendable, CaseIterable {
    /// Today's film, exactly as main plays it (Build 58's flights, landing at 3.8 km, the line the map draws with its
    /// pen): the standard, for everyone.
    case today
    /// The new film of the film review (4.12.2026, „Gesamtfilm“), directed from the trip's own data (`FilmDirection`):
    /// only behind the hidden switch, until Fuchs releases it. Its larger changes stay there (E30-42: „Größere
    /// gestalterische Änderungen bleiben bis zu Fuchs' ausdrücklicher Freigabe in der Demo, der bisherige Film der App
    /// bleibt bis dahin.“).
    case journey
}

/// The map under the new film (E30-42, decision 4: „Gezeichnete Karte und Satellit bekommen die gleiche Chance;
/// entschieden wird nach Wirkung und nach Speicher, Wärme, Flüssigkeit und Ladezeit auf echten iPhones“): Apple's drawn
/// map, muted and light, or its satellite map. Today's film always plays on the satellite map.
public enum FilmMapLook: String, Codable, Hashable, Sendable, CaseIterable {
    case drawn
    case satellite
}

/// What the hidden switch chose (kept on the iPhone in the user defaults, `FilmSwitchStore`): the film and, for the new
/// film, its map. Anything unknown or not set is today's film, so a tester never gets the new film by chance.
public struct FilmSwitch: Hashable, Sendable {
    public var edition: FilmEdition
    /// The new film's map, as chosen; today's film ignores it (`mapLook`).
    public var map: FilmMapLook

    /// Today's film; the drawn map stays chosen for when the new film is switched on.
    public static let standard = FilmSwitch(edition: .today, map: .drawn)

    public init(edition: FilmEdition, map: FilmMapLook) {
        self.edition = edition
        self.map = map
    }

    /// From the user defaults' raw values (nil where nothing is stored).
    public init(storedEdition: String?, storedMap: String?) {
        edition = storedEdition.flatMap(FilmEdition.init(rawValue:)) ?? Self.standard.edition
        map = storedMap.flatMap(FilmMapLook.init(rawValue:)) ?? Self.standard.map
    }

    /// The map the film plays on: the chosen one in the new film, the satellite map in today's.
    public var mapLook: FilmMapLook { edition == .journey ? map : .satellite }
}
