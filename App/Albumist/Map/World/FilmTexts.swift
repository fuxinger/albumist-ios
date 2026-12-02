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

    /// What each stop's photo says in the film: the place and its day.
    static func captions(_ trip: MapTrip, _ film: TripFilm) -> [FilmPlayer.Caption] {
        film.stations.map { station in
            FilmPlayer.Caption(place: WorldMapText.placeName(trip, station.mainPlaceIndex), detail: day(trip, station))
        }
    }
}
