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
        // The way's unit under its number, as Fable's „1.240 km“ (miles where the iPhone measures in miles).
        case .kilometers: Locale.current.measurementSystem == .us ? "mi" : "km"
        }
    }

    /// A number of the trip as it shows: "184", the highest point with its unit symbol ("2.518 m"; "8,261 ft" where the
    /// iPhone measures in feet), never broken between number and unit.
    static func factNumber(_ kind: FilmFacts.Kind, _ value: Int) -> String {
        if kind == .kilometers, Locale.current.measurementSystem == .us { return Int((Double(value) / 1.609_344).rounded()).formatted() }
        guard kind == .highest else { return value.formatted() }
        if Locale.current.measurementSystem == .us {
            return Int((Double(value) / 0.3048).rounded()).formatted() + "\u{00A0}ft"
        }
        return value.formatted() + "\u{00A0}m"
    }

    /// Beginning A's line at the top of the paper (Fable's idea 7: „SEPTEMBER 2026 · 9 TAGE“): the trip's time, if the
    /// name does not say it, and its days.
    static func openingTop(when: String?, days: Int) -> String {
        let count = factNumber(.days, days) + " " + factWord(.days, days)
        guard let when, !when.isEmpty else { return count }
        return when + " · " + count
    }

    /// „312 Fotos“ under the trip's name in beginning A.
    static func photos(_ count: Int) -> String {
        factNumber(.photos, count) + " " + factWord(.photos, count)
    }

    /// Beginning B's three lines, one after the other at the bottom (Fable: „Unten wechseln drei Zeilen im Takt: „9 Tage“,
    /// „6 Orte“, „312 Fotos““).
    static func midstLines(_ facts: FilmFacts) -> [String] {
        [FilmFacts.Kind.days, .places, .photos].map { factNumber($0, facts.value($0)) + " " + factWord($0, facts.value($0)) }
    }

    /// Beginning A's personal line (Fable's idea 7: „Dein längster Tag: 87 Fotos“), when the trip's numbers give one
    /// (`FilmFacts.busiestDay`). The count grouped like every count of photos (`photos(_:)`: „1.204 Fotos“).
    static func personal(_ facts: FilmFacts) -> String? {
        facts.busiestDay.map { String(localized: "Dein längster Tag: \(photos($0))") }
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

    /// The line in a time jump's veil (Fable's idea 3: „Zwei Tage später · 900 km“): when the next stop comes after the
    /// one the camera leaves, and how far it lies; the distance alone without days.
    static func jump(days: Int?, meters: Double) -> String {
        let distance = jumpDistance(meters)
        guard let days, days >= 0 else { return distance }
        let when: String
        switch days {
        case 0: when = String(localized: "Am selben Tag")
        case 1: when = String(localized: "Am nächsten Tag")
        default:
            // „Zwei Tage später“ up to twelve, then figures, in the language the app shows.
            let formatter = NumberFormatter()
            formatter.numberStyle = .spellOut
            formatter.locale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "de")
            let word = days <= 12 ? formatter.string(from: NSNumber(value: days)) ?? days.formatted() : days.formatted()
            when = String(localized: "\(word) Tage später")
        }
        return when.prefix(1).uppercased() + when.dropFirst() + " · " + distance
    }

    /// The small line in a flight (Fable's idea 8: „Im Flug steht unten klein „Am nächsten Morgen · 84 km““, at most six
    /// words; version 2 „Reisemagazin“: „Tag 3 · 84 km“): the next stop's day when it comes the next day, the days between
    /// from two on („Zwei Tage später · 32 km“), the way alone on the same day or without days („14 km weiter“).
    static func leg(days: Int?, day: Int?, meters: Double) -> String {
        let distance = jumpDistance(meters)
        guard let days, days > 0 else { return String(localized: "\(distance) weiter") }
        if days == 1, let day { return String(localized: "Tag \(day)") + " · " + distance }
        return jump(days: days, meters: meters)
    }

    /// The line at the film's high point (Fable's version 2, Ort 4: „eine Zeile „Hier hast du die meisten Fotos
    /// gemacht““), the stop with the most photos (Fable's idea 56).
    static var mostPhotos: String { String(localized: "Hier hast du die meisten Fotos gemacht") }

    /// The words under a side place's postcard (film review 4.12.2026, probe „Streiflicht“: „Montalcino · Tag 3“): the
    /// place and its day of the trip, the place alone without one, as VoiceOver hears them ...
    static func postcard(place: String, day: Int?) -> String {
        postcardLines(place: place, day: day).joined(separator: " · ")
    }

    /// ... and as the postcard shows them: the place on one line, its day on the next (second check of #120, 4.12.2026:
    /// in one line a long name broke it as „Castellina in Chianti · Tag“ over a lonely „18“).
    static func postcardLines(place: String, day: Int?) -> [String] {
        [place] + (day.map { [String(localized: "Tag \($0)")] } ?? [])
    }

    /// „310 km“, from 100 on to ten (miles where the iPhone measures in miles), never broken between number and unit.
    static func jumpDistance(_ meters: Double) -> String {
        let miles = Locale.current.measurementSystem == .us
        let value = miles ? meters / 1_609.344 : meters / 1_000
        let rounded = value >= 100 ? (value / 10).rounded() * 10 : max(value.rounded(), 1)
        return Int(rounded).formatted() + (miles ? "\u{00A0}mi" : "\u{00A0}km")
    }

    /// What each stop's photo says in the film: the place and its day.
    static func captions(_ trip: MapTrip, _ film: TripFilm) -> [FilmPlayer.Caption] {
        captions(trip, stations: film.stations)
    }

    /// The same for the new film's stops (E30-42, `FilmJourney.stations`).
    static func captions(_ trip: MapTrip, stations: [TripFilmStation]) -> [FilmPlayer.Caption] {
        stations.map { station in
            FilmPlayer.Caption(place: WorldMapText.placeName(trip, station.mainPlaceIndex), detail: day(trip, station))
        }
    }
}
