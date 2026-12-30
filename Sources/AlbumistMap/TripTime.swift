import Foundation
import AlbumistCore

extension LocalDay {
    /// The day with `LocalTime.day`'s number (days since 1 January 2001 on the photo's own clock).
    public init(wallDay: Int) {
        self.init(dayNumber: wallDay + 11_323)
    }
}

/// When a trip was, in words, as the start page and the trip's own page say it (A144 version 2, K2, K3): by its first and
/// last day on the clocks where its photos were taken, never by the iPhone's (E19-1; second check 22.12.2026, M5).
public enum TripTime {
    /// "Oktober 2024", "September – Oktober 2024", "Dezember 2024 – Januar 2025"; the month alone where the name says the
    /// year ("Roma 2024": "Oktober"), and nothing where the name says the month too ("Kyoto, Oktober 2024").
    /// `short`: "Okt. 2024", where the whole words are too long.
    public static func words(from first: LocalDay, to last: LocalDay, title: String, short: Bool = false, locale: Locale = .current) -> String {
        let first = LocalDay(dayNumber: first.dayNumber), last = LocalDay(dayNumber: max(first.dayNumber, last.dayNumber))
        let startFull = text(first, withYear: true, short: short, locale), lastFull = text(last, withYear: true, short: short, locale)
        let months = NameSaysWhen.months(from: (first.year, first.month), to: (last.year, last.month))
        let said = NameSaysWhen.check(title, months: months)
            || title.localizedStandardContains(startFull) || title.localizedStandardContains(lastFull)
        guard !said else { return "" }
        // Short, the month alone has no full stop in German ("Sep" beside "Sept. 2024"): it is taken from the one with its year.
        func month(_ day: LocalDay, _ full: String) -> String {
            short ? full.replacingOccurrences(of: " \(day.year)", with: "") : text(day, withYear: false, locale)
        }
        let startMonth = month(first, startFull), lastMonth = month(last, lastFull)
        let yearSaid = title.contains(String(first.year)) && title.contains(String(last.year))
        if first.year == last.year, first.month == last.month { return yearSaid ? startMonth : startFull }
        if first.year == last.year { return yearSaid ? "\(startMonth) – \(lastMonth)" : "\(startMonth) – \(lastFull)" }
        return "\(startFull) – \(lastFull)"
    }

    /// A trip's name and its time apart, as its cards show them (Fuchs 23.12.2026, E30-138, E30-139): the place alone, "Kyoto",
    /// and "Oktober 2024" over or under it. The name Albumist gave ("Kyoto, Oktober 2024", `ownName`) loses the time at its
    /// end; where it names the days, which tells two trips to one place in one month apart, the time is its own words
    /// ("12.–16. Oktober 2024"). A name the user gave stays whole, with the time only where it does not say it (`words`).
    public static func apart(from first: LocalDay, to last: LocalDay, title: String, ownName: Bool,
                             locale: Locale = .current) -> (name: String, when: String) {
        let years = min(first.year, last.year)...max(first.year, last.year)
        guard ownName, let ending = NameSaysWhen.ending(of: title), ending.years.allSatisfy(years.contains) else {
            return (title, words(from: first, to: last, title: title, locale: locale))
        }
        return (ending.name, ending.namesDays ? ending.time : words(from: first, to: last, title: ending.name, locale: locale))
    }

    /// `words` beside no name: the map and the film say it this way. They read every photo by the clock at the trip's end and said
    /// "November 2024" of a trip that began in Munich on the evening of 31 October, against "Oktober – November 2024" on its card (Z793).
    public static func words(of geometry: TripGeometry, short: Bool = false, locale: Locale = .current) -> String {
        words(from: geometry.firstDay, to: geometry.lastDay, title: "", short: short, locale: locale)
    }

    /// "Oktober".
    static func month(_ day: LocalDay, locale: Locale) -> String { text(day, withYear: false, locale) }

    private static func text(_ day: LocalDay, withYear: Bool, short: Bool = false, _ locale: Locale) -> String {
        var calendar = Calendar(identifier: .gregorian)
        let utc = TimeZone(secondsFromGMT: 0) ?? .current
        calendar.timeZone = utc
        let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: utc).month(short ? .abbreviated : .wide)
        return Date(timeIntervalSince1970: Double(day.dayNumber) * 86_400).formatted(withYear ? style.year() : style)
    }
}

extension FilmJourney {
    /// The places the film of a trip counts, in the trip's order (`FilmDirection.placeCount`, what its paper and its closing
    /// titles say), from the trip's photos as the film takes them (`TripPhotos.collect` with their looks): the start page,
    /// the trip's page and its card on the globe say the same number and the same places. They counted the stations of
    /// today's film (`TripFilm`), at most 14, and the film said another number a tap later (second check 22.12.2026, M1).
    /// A place the trip came back to stands twice, as in the film. About linear in the photos: off the main thread.
    public static func countedPlaces(geometry: TripGeometry, ownFacts: [AssetFacts], choices: Int) -> [TripFilmStation] {
        let photos = TripPhotos.collect(geometry: geometry, ownFacts: ownFacts, looks: true)
        return FilmJourney(geometry: geometry, photos: photos, choices: choices).countedPlaces
    }

    /// From the film's first stop to its last (`FilmDirection.placeCount`).
    public var countedPlaces: [TripFilmStation] {
        guard let first = direction.stops.first, let last = direction.stops.last else { return [] }
        return Array(places[first...last])
    }
}
