import Foundation
import AlbumistCore
import AlbumistMap

/// What the trip film and the trip's sheet say about a stop of the film (`TripFilmStation`).
enum FilmTexts {
    /// "Tag 3 · 14. Oktober": the station's day of the trip and its date, on its photo in the film.
    static func day(_ trip: MapTrip, _ station: TripFilmStation) -> String {
        var parts: [String] = []
        if let number = station.dayNumber(in: trip.geometry) { parts.append(String(localized: "Tag \(number)")) }
        // The local day as it is (`LocalDay`), shown in UTC so no zone moves it to another day.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        if let day = station.firstDay, let date = calendar.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12)) {
            let style = Date.FormatStyle(date: .omitted, time: .omitted, calendar: calendar, timeZone: calendar.timeZone)
            parts.append(style.day().month(.wide).format(date))
        }
        return parts.joined(separator: " · ")
    }

    /// "mit Fiesole, Settignano": the station's other places, if it has any with a name.
    static func others(_ trip: MapTrip, _ station: TripFilmStation) -> String? {
        let main = WorldMapText.placeName(trip, station.mainPlaceIndex)
        var names: [String] = []
        for index in station.placeIndices where index != station.mainPlaceIndex {
            let name = WorldMapText.placeName(trip, index)
            if name != main && name != trip.title && !names.contains(name) { names.append(name) }
        }
        guard !names.isEmpty else { return nil }
        return String(localized: "mit \(names.formatted(.list(type: .and)))")
    }

    /// The word under a number of the trip on the film's title card and closing titles (`FilmFacts`).
    static func factWord(_ kind: FilmFacts.Kind, _ count: Int) -> String {
        switch kind {
        case .days: count == 1 ? String(localized: "Tag") : String(localized: "Tage")
        case .places: count == 1 ? String(localized: "Ort") : String(localized: "Orte")
        case .photos: count == 1 ? String(localized: "Foto") : String(localized: "Fotos")
        case .highest: String(localized: "höchster Punkt")
        case .countries: String(localized: "Länder")
        }
    }

    /// A number of the trip as it shows: "184", the highest point with its unit symbol ("2.518 m"; "8,261 ft" where the
    /// iPhone measures in feet), never broken between number and unit.
    static func factNumber(_ kind: FilmFacts.Kind, _ value: Int) -> String {
        guard kind == .highest else { return value.formatted() }
        if Locale.current.measurementSystem == .us {
            return Int((Double(value) / 0.3048).rounded()).formatted() + "\u{00A0}ft"
        }
        return value.formatted() + "\u{00A0}m"
    }

    /// What VoiceOver says for the title card and the closing titles: "Toskana, September 2026, 6 Tage, 3 Orte, 184 Fotos".
    static func spokenTitle(name: String, when: String?, facts: FilmFacts) -> String {
        var parts = [name]
        if let when { parts.append(when) }
        for kind in facts.shown {
            let value = facts.value(kind)
            let word = factWord(kind, value), number = factNumber(kind, value)
            parts.append(kind == .highest ? "\(word) \(number)" : "\(number) \(word)")
        }
        return parts.joined(separator: ", ")
    }

    /// What each stop's photo says in the film: the place and its day.
    static func captions(_ trip: MapTrip, _ film: TripFilm) -> [FilmPlayer.Caption] {
        film.stations.map { station in
            FilmPlayer.Caption(place: WorldMapText.placeName(trip, station.mainPlaceIndex), detail: day(trip, station))
        }
    }
}
