import Foundation
import AlbumistMap

/// What a pin of the map for laypeople says, in the user's language: its name on the map and its
/// VoiceOver label ("Portugal, 3 Reisen, und 2 weitere Stecknadeln"; in English "Portugal,
/// 3 trips, and 2 more pins"). The globe prototype keeps its German `GlobePinLabel`.
///
/// `bundle` is the app's own; tests pass the English one to see the English words.
enum WorldMapPinText {
    static func label(for pin: MapPin, groupSize: Int, bundle: Bundle = .main) -> String {
        var parts = [name(of: pin, bundle: bundle), count(of: pin, bundle: bundle)]
        if groupSize > 1 {
            let more = groupSize - 1
            parts.append(String(localized: "und \(more) weitere Stecknadeln", bundle: bundle))
        }
        return parts.joined(separator: ", ")
    }

    /// What the pin shows on the map: for a group its countries, "3 Länder" for three countries, "5 Länder" for world
    /// regions with five countries in all (`total`, their counts added up), else its name. "2 Weltgegenden" was a word
    /// nobody uses, and one word for one thing (A159 point 9). The pin (`WorldMapPin`) and its size for grouping
    /// (`WorldMapPinMeasure`) both say it so.
    static func shownName(of pin: MapPin, members: Int, total: Int, bundle: Bundle = .main) -> String {
        switch pin.level {
        case .worldRegion: members > 1 ? String(localized: "\(total) Länder", bundle: bundle) : name(of: pin, bundle: bundle)
        case .country: members > 1 ? String(localized: "\(members) Länder", bundle: bundle) : name(of: pin, bundle: bundle)
        case .trip, .place: name(of: pin, bundle: bundle)
        }
    }

    static func name(of pin: MapPin, bundle: Bundle = .main) -> String {
        if let title = pin.title, !title.isEmpty { return title }
        switch pin.level {
        case .worldRegion:
            return pin.region.map { regionName($0, bundle: bundle) } ?? String(localized: "Region", bundle: bundle)
        case .country:
            return pin.countryKey.map { countryName($0, bundle: bundle) } ?? String(localized: "Land", bundle: bundle)
        case .trip:
            return String(localized: "Reise", bundle: bundle)
        case .place:
            return String(localized: "Ort", bundle: bundle)
        }
    }

    static func count(of pin: MapPin, bundle: Bundle = .main) -> String {
        let n = pin.count
        switch pin.level {
        case .worldRegion: return String(localized: "\(n) Länder", bundle: bundle)
        case .country: return String(localized: "\(n) Reisen", bundle: bundle)
        case .trip, .place: return String(localized: "\(n) \(n.formatted()) Fotos", bundle: bundle)
        }
    }

    /// A country's name in the user's language; a disputed area's key ("disputed-…") gets no
    /// country's name.
    static func countryName(_ key: String, bundle: Bundle = .main, locale: Locale = .current) -> String {
        guard key.count == 2 else { return String(localized: "Umstrittenes Gebiet", bundle: bundle) }
        return locale.localizedString(forRegionCode: key) ?? key
    }

    // One exhaustive switch that names each world region: a new region cannot be forgotten, and
    // splitting it would only hide the list.
    // swiftlint:disable:next cyclomatic_complexity
    static func regionName(_ region: WorldRegion, bundle: Bundle = .main) -> String {
        switch region {
        case .northernEurope: String(localized: "Nordeuropa", bundle: bundle)
        case .westernEurope: String(localized: "Westeuropa", bundle: bundle)
        case .southernEurope: String(localized: "Südeuropa", bundle: bundle)
        case .easternEurope: String(localized: "Osteuropa", bundle: bundle)
        case .northernAfrica: String(localized: "Nordafrika", bundle: bundle)
        case .westernAfrica: String(localized: "Westafrika", bundle: bundle)
        case .middleAfrica: String(localized: "Zentralafrika", bundle: bundle)
        case .easternAfrica: String(localized: "Ostafrika", bundle: bundle)
        case .southernAfrica: String(localized: "Südliches Afrika", bundle: bundle)
        case .northernAmerica: String(localized: "Nordamerika", bundle: bundle)
        case .centralAmerica: String(localized: "Mittelamerika", bundle: bundle)
        case .caribbean: String(localized: "Karibik", bundle: bundle)
        case .southAmerica: String(localized: "Südamerika", bundle: bundle)
        case .centralAsia: String(localized: "Zentralasien", bundle: bundle)
        case .easternAsia: String(localized: "Ostasien", bundle: bundle)
        case .southEasternAsia: String(localized: "Südostasien", bundle: bundle)
        case .southernAsia: String(localized: "Südasien", bundle: bundle)
        case .westernAsia: String(localized: "Westasien", bundle: bundle)
        case .australiaAndNewZealand: String(localized: "Australien und Neuseeland", bundle: bundle)
        case .melanesia: String(localized: "Melanesien", bundle: bundle)
        case .micronesia: String(localized: "Mikronesien", bundle: bundle)
        case .polynesia: String(localized: "Polynesien", bundle: bundle)
        case .antarctica: String(localized: "Antarktis", bundle: bundle)
        }
    }
}
