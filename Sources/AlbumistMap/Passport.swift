import Foundation
import AlbumistCore

/// The passport („Reisepass“, draft 3, „So bauen“, Fuchs 22.12.2026, E30-109), made from the one count (`TravelCount`), so
/// its numbers are those of the start page, the map and a film's end. It takes over from the atlas of 1.0's first builds:
/// an overview, the own world map, a stamp for each country, a page for each country and a free one at the end.
///
/// - A country keeps its number (1 is the first ever visited) in every year chosen: the number stands on the map, in the
///   list and on the country's page.
/// - The overview and the map show one year when one is chosen (`overview(year:)`, `countries(year:)`); stamps and
///   countries are always all.
/// - The home country is never a page (P4-R4), a country Albumist saw only a change of planes in is none until a tap
///   counts it (P4-R5); then its page says so (`Country.isStopover`).
public struct Passport: Sendable, Equatable {
    /// A visa page holds eight stamps.
    public static let stampsPerPage = 8

    /// A visited country: its stamp and its page.
    public struct Country: Sendable, Equatable, Identifiable {
        public var code: String
        /// Its place among all countries by first visit, from 1.
        public var number: Int
        /// The local day of the first photo there, whose month the stamp says.
        public var firstDay: LocalDay
        /// The trips that went there, newest first.
        public var tripIDs: [AlbumistID]
        /// The local days there, from the first to the last photo of each trip.
        public var days: Int
        /// Its towns, those with the most photos first.
        public var towns: [String]
        /// Its best photo that may be shown large and shared (`TravelCount.Cover`); none: the page shows the outline.
        public var cover: AssetID?
        /// On every trip only a change of planes, counted by the user's tap.
        public var isStopover: Bool
        /// Counted only because the user said yes to „Warst du hier?“, also a change of planes; the page has the way back.
        public var isTapped: Bool
        /// The user's yes counts some of its photos, though a trip counts it too: the page has the way back here as well (Z793).
        public var hasAnswer = false

        public var id: String { code }
        /// Its first photo is on no trip and counts by a yes: the stamp says its month, not that of the first trip.
        public var beganOnNoTrip = false
        /// The trip that brought it into the passport, whose card has the stamp; nil for a change of planes and for one that began on no trip.
        public var firstTrip: AlbumistID? { isStopover || beganOnNoTrip ? nil : tripIDs.last }
        public var continent: Continent? { Continent.forCountryCode(code) }

        /// A moment in the month its stamp says, for a date's words (`LocalDay.middleOfMonth`).
        public var firstMonth: Date { firstDay.middleOfMonth }
    }

    /// The countries by the trip that brought them; of several on one trip the newest.
    public var countriesByFirstTrip: [AlbumistID: Country] {
        Dictionary(countries.compactMap { country in country.firstTrip.map { ($0, country) } }, uniquingKeysWith: { $1 })
    }

    /// The pages in their order; the first is page 1.
    public enum Page: Hashable, Sendable {
        case overview
        case map
        /// A page of stamps, counted from 0 (`stamps(on:)`).
        case stamps(Int)
        case country(String)
        /// Room for the next country.
        case next
    }

    /// A trip named on the overview: the longest and the one with the most photos. The app says its name (`TripName`); the count knows only
    /// where it mostly went, which stands for a trip without one.
    public struct NamedTrip: Sendable, Equatable {
        public var id: AlbumistID
        public var place: String
        public var days: Int
        public var photos: Int
    }

    /// What the overview says of all years, or of one.
    public struct Overview: Sendable, Equatable {
        public var year: Int?
        /// Oldest first visit first.
        public var countryCodes: [String]
        /// Those among the 195 states (P4-R11): Hong Kong is a country of the passport and none of them.
        public var stateCount: Int
        public var continents: Set<Continent>
        public var townCount: Int
        public var tripCount: Int
        /// The days of its trips together, a day of two trips once, and their photos.
        public var days: Int
        public var photoCount: Int
        public var sinceYear: Int?
        public var longestTrip: NamedTrip?
        public var mostPhotographedTrip: NamedTrip?
        /// In a year: its countries first visited then, by number.
        public var newCountryCodes: [String]
    }

    /// By number.
    public var countries: [Country]
    public var homeCountry: String?
    /// Countries only hatched on the map: a tap counts them.
    public var openTransfers: [String]
    /// The countries shown pale after the stamps, each with its question („Warst du hier?“, E30-173, E30-174), and those with a no.
    public var asked: [TravelCount.OpenCountry]
    public var declined: [TravelCount.OpenCountry]
    /// The years with a trip, newest first.
    public var years: [Int]
    let count: TravelCount

    public init(count: TravelCount) {
        self.count = count
        homeCountry = count.homeCountry
        openTransfers = count.transferCountries
        asked = count.openCountries.filter { !$0.isDeclined }
        declined = count.openCountries.filter(\.isDeclined)
        years = count.years
        let trips = Dictionary(count.trips.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        countries = count.countries.enumerated().map { index, country in
            var page = Self.country(country, number: index + 1, trips: country.tripIDs.compactMap { trips[$0] }, loose: count.loose[country.code])
            page.hasAnswer = count.countsByAnswer(country.code)
            page.beganOnNoTrip = !page.tripIDs.contains { trips[$0]?.countries[country.code]?.date == country.firstVisit.date }
            return page
        }
    }

    private static func country(_ country: TravelCount.Country, number: Int, trips: [TravelCount.CountedTrip], loose: TravelCount.Loose?) -> Country {
        let code = country.code
        let newestFirst = trips.sorted { ($0.start, $0.id.rawValue) > ($1.start, $1.id.rawValue) }
        var photos: [String: Int] = [:]
        for trip in trips {
            for (town, count) in trip.towns where town.country == code { photos[town.name, default: 0] += count }
        }
        let isTapped = trips.allSatisfy { $0.tapped.contains(code) }
        // A yes is to all photos the passport asked about, also those on no trip.
        let days = trips.reduce(into: loose.map { $0.isCounted ? $0.days : [] } ?? []) { $0.formUnion($1.countryDays[code] ?? []) }
        return Country(
            code: code, number: number, firstDay: days.min() ?? LocalDay(year: country.firstVisit.year, month: 1, day: 1),
            tripIDs: newestFirst.map(\.id),
            // One day of two trips is one day there.
            days: days.count,
            towns: photos.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.map(\.key),
            cover: trips.flatMap { $0.covers.filter { $0.key.country == code }.values }.max()?.id,
            isStopover: !trips.isEmpty && trips.allSatisfy { $0.countedTransfers.contains(code) }, isTapped: isTapped)
    }

    /// Nothing to show yet: no counted trip, and no country to ask about or answered already. The start page then says how the passport
    /// fills, and no passport opens. With photos from abroad on no trip it opens, else its question never came (E30-173, Z793).
    public var isEmpty: Bool { count.trips.isEmpty && count.countries.isEmpty && count.openCountries.isEmpty }

    /// The pages: without a country (trips in the home country alone) the overview and one page waiting for the first stamp, and the
    /// map only where it shows a change of planes: there, and nowhere else, the user can count it.
    public var pages: [Page] {
        let stamps = (0..<max(1, (countries.count + asked.count + Self.stampsPerPage - 1) / Self.stampsPerPage)).map(Page.stamps)
        guard !countries.isEmpty else { return (openTransfers.isEmpty ? [.overview] : [.overview, .map]) + stamps }
        return [.overview, .map] + stamps + countries.map { .country($0.code) } + [.next]
    }

    /// The stamps of one page, by number.
    public func stamps(on page: Int) -> [Country] {
        Array(countries.dropFirst(page * Self.stampsPerPage).prefix(Self.stampsPerPage))
    }

    /// The pale stamps of one page, after its countries.
    public func asked(on page: Int) -> [TravelCount.OpenCountry] {
        let first = page * Self.stampsPerPage - countries.count
        return Array(asked.dropFirst(max(0, first)).prefix(min(Self.stampsPerPage, max(0, first + Self.stampsPerPage))))
    }

    public func country(_ code: String) -> Country? { countries.first { $0.code == code } }

    /// Where `page` lies now: itself, else the overview (a country that left, a stamps page that went with it).
    public func nearest(to page: Page) -> Page { pages.contains(page) ? page : .overview }

    /// The countries of the trips that began in `year`, by number; all without one.
    public func countries(year: Int?) -> [Country] {
        guard let year else { return countries }
        let codes = count.only(year: year).countryCodes
        return countries.filter { codes.contains($0.code) }
    }

    /// The map opens on Europe when more than half of the countries shown lie there; a tap on „Welt“ or „Europa“ decides
    /// otherwise.
    public func opensOnEurope(year: Int? = nil) -> Bool {
        let shown = countries(year: year)
        return shown.filter { $0.continent == .europe }.count * 2 > shown.count
    }

    /// On how many days one was on one of `trips`: that one ended and the next began on the same day makes it no two (Z793).
    private static func daysAway(on trips: [TravelCount.CountedTrip]) -> Int {
        trips.reduce(into: Set<Int>()) { $0.formUnion($1.firstDay.dayNumber...max($1.firstDay.dayNumber, $1.lastDay.dayNumber)) }.count
    }

    /// The overview's numbers, of one year the trips that began in it („Mein Reisejahr“).
    public func overview(year: Int? = nil) -> Overview {
        let part = year.map { count.only(year: $0) } ?? count
        func named(_ trip: TravelCount.CountedTrip) -> NamedTrip? {
            trip.mainPlace.map { NamedTrip(id: trip.id, place: $0, days: trip.days, photos: trip.photoCount) }
        }
        return Overview(
            year: year, countryCodes: countries(year: year).map(\.code), stateCount: part.stateCount, continents: part.continents,
            townCount: part.towns.count, tripCount: part.trips.count, days: Self.daysAway(on: part.trips),
            photoCount: part.trips.reduce(0) { $0 + $1.photoCount }, sinceYear: part.sinceYear,
            longestTrip: part.longestTrip.flatMap(named),
            mostPhotographedTrip: part.trips.max { ($0.photoCount, $0.start) < ($1.photoCount, $1.start) }.flatMap(named),
            newCountryCodes: year.map { year in TravelAtlas(count: count, year: year).newCountryCodes }
                .map { new in countries.map(\.code).filter(new.contains) } ?? [])
    }
}

extension LocalDay {
    /// Noon in the middle of its month: a date's words say that month in every time zone.
    public var middleOfMonth: Date {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: 15, hour: 12)) ?? .distantPast
    }
}

extension Passport {
    /// The two lines at the foot of the overview, in the letters of a real passport's machine-readable zone: 44 characters,
    /// nothing personal in them, no home (a shared picture has them too).
    public func machineLines(year: Int? = nil, words: ProposalWords) -> [String] {
        func word(_ german: String, _ english: String) -> String { words.language == .german ? german : english }
        let shown = overview(year: year)
        let countries = shown.countryCodes.count
        let counted = countries > 0
            ? "\(countries)<" + (countries == 1 ? word("LAND", "COUNTRY") : word("LAENDER", "COUNTRIES"))
            : "\(shown.tripCount)<" + (shown.tripCount == 1 ? word("REISE", "TRIP") : word("REISEN", "TRIPS"))
        let when = year.map(String.init) ?? shown.sinceYear.map { word("SEIT", "SINCE") + "<\($0)" } ?? word("REISEPASS", "PASSPORT")
        return [Self.machineLine("P<<ALBUMIST<<\(when)<<\(counted)"),
                Self.machineLine(shown.countryCodes.map(CountryCode.alpha3).joined(separator: "<"))]
    }

    /// `text` in capital letters, digits and „<“, cut or filled to 44; codes are cut between two of them.
    static func machineLine(_ text: String) -> String {
        let length = 44
        let allowed = text.uppercased().map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "<" }
        var line = String(allowed.prefix(length))
        if allowed.count > length, allowed[length] != "<", let end = line.lastIndex(of: "<") { line = String(line[..<end]) }
        return line.padding(toLength: length, withPad: "<", startingAt: 0)
    }
}
