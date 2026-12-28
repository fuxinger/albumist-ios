import Foundation

/// Language used for generated album titles. Album titles are user data and are
/// generated once; they are not re-translated when the device language changes.
public enum TitleLanguage: String, Sendable, Codable, CaseIterable {
    case german = "de"
    case english = "en"

    public static var deviceDefault: TitleLanguage {
        let code = Locale.preferredLanguages.first.map { String($0.prefix(2)) } ?? "de"
        return TitleLanguage(rawValue: code) ?? .english
    }
}

/// Formats date ranges in the product's preferred style (prompt §4.2):
/// - same day:          `12.07.2026`
/// - same year:         `03.08.–14.08.2026`
/// - across years:      `28.12.2025–04.01.2026`
/// The range describes the span of the photos, not a proven arrival/departure.
public struct DateRangeFormatter: Sendable {
    public var language: TitleLanguage
    /// Where the period starts: its first day is that place's date.
    public var timeZone: TimeZone
    /// Where the period ends, when that is another time zone (nil: `timeZone`). A trip from
    /// New York to Tokyo ends on Tokyo's date: its last photo, at 8 in the morning in Tokyo,
    /// was still the day before in New York.
    public var endTimeZone: TimeZone?

    public init(language: TitleLanguage = .german, timeZone: TimeZone = .current, endTimeZone: TimeZone? = nil) {
        self.language = language
        self.timeZone = timeZone
        self.endTimeZone = endTimeZone
    }

    private typealias Day = (y: Int, m: Int, d: Int)

    private func parts(_ date: Date, in zone: TimeZone? = nil) -> Day {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone ?? timeZone
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return (c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// The first day where the period started, the last day where it ended.
    private func days(_ start: Date, _ end: Date) -> (first: Day, last: Day) {
        let a = parts(min(start, end))
        let b = parts(max(start, end), in: endTimeZone)
        // Flying from Asia to America across the date line can end a short period on an
        // earlier date than it began; it is then one day.
        return (a, (b.y, b.m, b.d) < (a.y, a.m, a.d) ? a : b)
    }

    public func format(start: Date, end: Date) -> String {
        let (a, b) = days(start, end)
        switch language {
        case .german:
            func dm(_ p: (y: Int, m: Int, d: Int)) -> String { String(format: "%02d.%02d.", p.d, p.m) }
            if a == b { return dm(a) + String(a.y) }
            if a.y == b.y { return "\(dm(a))–\(dm(b))\(b.y)" }
            return "\(dm(a))\(a.y)–\(dm(b))\(b.y)"
        case .english:
            // Unambiguous ISO-like order avoids the US/UK day-month confusion.
            func iso(_ p: (y: Int, m: Int, d: Int)) -> String { String(format: "%04d-%02d-%02d", p.y, p.m, p.d) }
            if a == b { return iso(a) }
            if a.y == b.y && a.m == b.m { return iso(a) + "–" + String(format: "%02d", b.d) }
            return "\(iso(a))–\(iso(b))"
        }
    }

    /// A trip's time in the words people use for it (first device test 15.11.: "05.08.–18.08.2023"
    /// read like a form, and the Photos album grid cut it off). English is American (en-US, like the
    /// app; senior review 5, E-03: it was "12 July 2026"), a fixed pattern, whatever the region:
    /// - one day:            `12. Juli 2026` / `July 12, 2026`
    /// - one month:          `Mai 2025` / `May 2025`
    /// - several months:     `Juli–August 2025` / `July–August 2025`
    /// - across the new year: `Dezember 2024 – Januar 2025` / `December 2024 – January 2025`
    /// `precise` names the days too (`3.–5. Mai 2025` / `May 3–5, 2025`, `30. Juni – 2. Juli 2026` /
    /// `June 30 – July 2, 2026`), for two trips that would otherwise get the same title.
    public func period(start: Date, end: Date, precise: Bool = false) -> String {
        let (a, b) = days(start, end)
        let german = language == .german
        func day(_ p: Day) -> String { german ? "\(p.d). \(monthName(p.m))" : "\(monthName(p.m)) \(p.d)" }
        func dated(_ p: Day) -> String { german ? "\(day(p)) \(p.y)" : "\(day(p)), \(p.y)" }
        if a == b { return dated(a) }
        if precise {
            if a.y == b.y && a.m == b.m { return german ? "\(a.d).–\(b.d). \(monthName(a.m)) \(a.y)" : "\(monthName(a.m)) \(a.d)–\(b.d), \(a.y)" }
            if a.y == b.y { return german ? "\(day(a)) – \(day(b)) \(a.y)" : "\(day(a)) – \(day(b)), \(a.y)" }
            return "\(dated(a)) – \(dated(b))"
        }
        if a.y == b.y && a.m == b.m { return "\(monthName(a.m)) \(a.y)" }
        if a.y == b.y { return "\(monthName(a.m))–\(monthName(b.m)) \(a.y)" }
        return "\(monthName(a.m)) \(a.y) – \(monthName(b.m)) \(b.y)"
    }

    /// The period of an album beside another one of its name, with the separator before it, each finer than the one before
    /// (E30-92 T3-F2): the years when it goes over several, the months, the days.
    func titleEndings(start: Date, end: Date) -> [String] {
        let (a, b) = days(start, end)
        return (a.y == b.y ? [] : [" \(a.y)–\(b.y)"])
            + [false, true].map { ", " + period(start: start, end: end, precise: $0) }
    }

    public func monthName(_ month: Int) -> String {
        let names: [String]
        switch language {
        case .german: names = ["Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August", "September", "Oktober", "November", "Dezember"]
        case .english: names = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
        }
        return (1...12).contains(month) ? names[month - 1] : ""
    }

    public func seasonName(_ season: Season) -> String {
        switch (language, season) {
        case (.german, .spring): "Frühling"
        case (.german, .summer): "Sommer"
        case (.german, .autumn): "Herbst"
        case (.german, .winter): "Winter"
        case (.english, .spring): "Spring"
        case (.english, .summer): "Summer"
        case (.english, .autumn): "Fall" // en-US (senior review 5, E-03: was "Autumn")
        case (.english, .winter): "Winter"
        }
    }

    public func continentName(_ continent: Continent) -> String {
        switch (language, continent) {
        case (.german, .africa): "Afrika"
        case (.german, .antarctica): "Antarktis"
        case (.german, .asia): "Asien"
        case (.german, .europe): "Europa"
        case (.german, .northAmerica): "Nordamerika"
        case (.german, .oceania): "Ozeanien"
        case (.german, .southAmerica): "Südamerika"
        case (.english, .africa): "Africa"
        case (.english, .antarctica): "Antarctica"
        case (.english, .asia): "Asia"
        case (.english, .europe): "Europe"
        case (.english, .northAmerica): "North America"
        case (.english, .oceania): "Oceania"
        case (.english, .southAmerica): "South America"
        }
    }

    /// Human readable label of a chronology bucket.
    public func label(for key: ChronologyKey) -> String {
        let c = key.components
        switch key.granularity {
        case .decade: return language == .german ? "\(c[0])er" : "\(c[0])s"
        case .year: return String(c[0])
        case .halfYear: return language == .german ? "\(c[1]). Halbjahr \(c[0])" : "H\(c[1]) \(c[0])"
        case .quarter: return "Q\(c[1]) \(c[0])"
        case .month: return "\(monthName(c[1])) \(c[0])"
        case .isoWeek: return language == .german ? "KW \(c[1]) / \(c[0])" : "Week \(c[1]) / \(c[0])"
        case .day: return language == .german ? String(format: "%02d.%02d.%04d", c[2], c[1], c[0]) : String(format: "%04d-%02d-%02d", c[0], c[1], c[2])
        case .season:
            let season = Season.allCases[c[1]]
            // The season over the turn of the year: winter in the north, summer in the south.
            if season == (key.isSouthernSeason ? .summer : .winter) {
                return "\(seasonName(season)) \(c[0] - 1)/\(String(format: "%02d", c[0] % 100))"
            }
            return "\(seasonName(season)) \(c[0])"
        }
    }
}

/// Configurable album naming template (prompt §4.2).
///
/// Variables: `{place}` `{country}` `{region}` `{city}` `{year}` `{month}` `{start}`
/// `{end}` `{range}` `{period}`. Unknown or empty variables are removed together with
/// dangling separators, so a template never produces "Rom ·" or "– 2026".
public struct NamingTemplate: Hashable, Sendable, Codable {
    public var pattern: String

    public init(_ pattern: String) { self.pattern = pattern }

    /// "Marokko, Mai 2025": the place and the time in words. The exact days stay in the
    /// suggestion's reason and in the album's photos.
    public static let tripDefault = NamingTemplate("{place}, {period}")
    /// The default up to 15.11.2026 ("Rom · 12.05.–19.05.2024").
    public static let tripDateRange = NamingTemplate("{place} · {range}")
    public static let tripWithCountry = NamingTemplate("{country} – {place} · {range}")
    public static let tripMonth = NamingTemplate("{place} – {month} {year}")
    public static let tripYearFirst = NamingTemplate("{year} – {place}")
    public static let placeOnly = NamingTemplate("{place}")

    public struct Values: Sendable {
        public var place: String?
        public var country: String?
        public var region: String?
        public var city: String?
        public var start: Date?
        public var end: Date?
        /// `{period}` names the days as well (two trips that would share a title).
        public var preciseDates: Bool

        public init(place: String? = nil, country: String? = nil, region: String? = nil, city: String? = nil, start: Date? = nil, end: Date? = nil,
                    preciseDates: Bool = false) {
            self.place = place
            self.country = country
            self.region = region
            self.city = city
            self.start = start
            self.end = end
            self.preciseDates = preciseDates
        }
    }

    public func render(_ values: Values, formatter: DateRangeFormatter) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = formatter.timeZone
        let startParts = values.start.map { calendar.dateComponents([.year, .month, .day], from: $0) }
        func dayString(_ d: Date?, isEnd: Bool = false) -> String? {
            guard let d else { return nil }
            // One day, in the time zone of where it was.
            var single = formatter
            if isEnd, let zone = formatter.endTimeZone { single.timeZone = zone }
            single.endTimeZone = nil
            return single.format(start: d, end: d)
        }
        let replacements: [String: String?] = [
            "place": values.place,
            "country": values.country,
            "region": values.region,
            "city": values.city,
            "year": startParts?.year.map(String.init),
            "month": startParts?.month.map(formatter.monthName),
            "start": dayString(values.start),
            "end": dayString(values.end, isEnd: true),
            "range": {
                guard let s = values.start else { return nil }
                return formatter.format(start: s, end: values.end ?? s)
            }(),
            "period": {
                guard let s = values.start else { return nil }
                return formatter.period(start: s, end: values.end ?? s, precise: values.preciseDates)
            }(),
        ]

        // Tokenize into literal and variable segments.
        var segments: [(isVariable: Bool, text: String)] = []
        var buffer = ""
        var index = pattern.startIndex
        while index < pattern.endIndex {
            let ch = pattern[index]
            if ch == "{", let close = pattern[index...].firstIndex(of: "}") {
                if !buffer.isEmpty { segments.append((false, buffer)); buffer = "" }
                let name = String(pattern[pattern.index(after: index)..<close])
                let value = replacements[name].flatMap { $0 }?.trimmingCharacters(in: .whitespaces)
                segments.append((true, value ?? ""))
                index = pattern.index(after: close)
            } else {
                buffer.append(ch)
                index = pattern.index(after: index)
            }
        }
        if !buffer.isEmpty { segments.append((false, buffer)) }

        // Drop literal separators adjacent to empty variables.
        var output = ""
        for (i, seg) in segments.enumerated() {
            if seg.isVariable {
                output += seg.text
                continue
            }
            let prevEmpty = i > 0 && segments[i - 1].isVariable && segments[i - 1].text.isEmpty
            let nextEmpty = i + 1 < segments.count && segments[i + 1].isVariable && segments[i + 1].text.isEmpty
            let isSeparator = seg.text.trimmingCharacters(in: CharacterSet(charactersIn: " ·–-—/|,")).isEmpty
            if isSeparator && (prevEmpty || nextEmpty || output.isEmpty) { continue }
            output += seg.text
        }
        return AlbumTitle.sanitize(output)
    }
}

public enum AlbumTitle {
    public static let maxLength = 120

    /// Trims, collapses whitespace and strips dangling separators.
    public static func sanitize(_ title: String) -> String {
        var t = title.replacingOccurrences(of: "\n", with: " ")
        while t.contains("  ") { t = t.replacingOccurrences(of: "  ", with: " ") }
        t = t.trimmingCharacters(in: CharacterSet(charactersIn: " ·–-—/|,").union(.whitespacesAndNewlines))
        if t.count > maxLength { t = String(t.prefix(maxLength)).trimmingCharacters(in: .whitespaces) }
        return t
    }

    /// Normalized form used for name-similarity checks (never for identity).
    public static func normalized(_ title: String) -> String {
        PlaceKey.normalize(title)
    }

    /// Token set for fuzzy comparison.
    public static func tokens(_ title: String) -> Set<String> {
        Set(normalized(title).split(separator: "-").map(String.init).filter { $0.count > 1 })
    }
}

/// A name the user typed for a suggestion ("Dahoam" for a personal place). Blank input is no
/// name: saving it would show an empty title and drop the "Name fehlt" note (review of the
/// name field, 18.11.); the outer spaces are not part of the name. "–" or "/" alone is blank too: an album gets no such name
/// (`AlbumTitle.sanitize`, BEFUNDE Z644).
public enum UserTitle {
    public static func stored(_ typed: String) -> String? {
        AlbumTitle.sanitize(typed).isEmpty ? nil : typed.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The name "Namen vorschlagen" gives a trip: the suggested name with the trip's time as a trip's own name says it
    /// ("Mustersee, Juli 2025", `NamingTemplate.tripDefault`), with its days when a name in `taken` is already the same.
    /// The suggested name and the year alone gave three trips to one place one name (Fuchs 17.12.2026, A160 F4:
    /// „Dreimal das gleiche“).
    /// - Parameter taken: The names of the other suggestions and of the albums, as `AlbumTitle.normalized` gives them.
    public static func suggestedTrip(_ name: String, range: DateInterval?, formatter: DateRangeFormatter, taken: Set<String>) -> String {
        guard let range else { return name }
        let plain = name + ", " + formatter.period(start: range.start, end: range.end)
        guard taken.contains(AlbumTitle.normalized(plain)) else { return plain }
        return name + ", " + formatter.period(start: range.start, end: range.end, precise: true)
    }
}
