import Foundation
import AlbumistCore

extension Passport {
    /// What stands on the picture to share, for VoiceOver: whoever does not see the preview knows what they give away (review D-37).
    /// Only what the picture shows: no home, no place, no trip by name (docs/PRIVACY.md). `year`: of the overview and the map.
    public func spokenShare(_ page: Page, year: Int? = nil, words: ProposalWords) -> String {
        switch page {
        case .overview: spokenOverview(year: year, words)
        case .map: spokenMap(year: year, words)
        case .stamps(let index):
            stamps(on: index).map { "\(words.countryName($0.code)), \(words.month($0))" }.joined(separator: "; ")
        case .country(let code): country(code).map { spokenPage($0, words) } ?? ""
        case .next: ""
        }
    }

    private func spokenOverview(year: Int?, _ words: ProposalWords) -> String {
        let shown = overview(year: year)
        let trips = words.counted(shown.tripCount, "Reise", "Reisen", "trip", "trips")
        if let year {
            let names = shown.countryCodes.map(words.countryName).joined(separator: ", ")
            let new = shown.newCountryCodes.map(words.countryName).joined(separator: ", ")
            let parts = [shown.countryCodes.isEmpty ? nil : "\(words.countries(shown.countryCodes.count)): \(names)", trips,
                         words.counted(shown.days, "Reisetag", "Reisetage", "travel day", "travel days"),
                         words.counted(shown.photoCount, "Foto", "Fotos", "photo", "photos"),
                         new.isEmpty ? nil : words.t("neu im Pass: ", "new in the passport: ") + new].compactMap { $0 }
            return words.t("Im Jahr \(year): ", "In \(year): ") + parts.joined(separator: "; ")
        }
        var parts = [words.countries(shown.countryCodes.count)]
        if let since = shown.sinceYear { parts.append(words.t("unterwegs seit \(since)", "travelling since \(since)")) }
        parts.append(words.t("\(shown.stateCount) von \(WorldStates.codes.count) Ländern der Welt",
                             "\(shown.stateCount) of the world’s \(WorldStates.codes.count) countries"))
        parts.append(words.t("\(shown.continents.count) von 7 Kontinenten", "\(shown.continents.count) of 7 continents"))
        if shown.townCount > 0 { parts.append(words.counted(shown.townCount, "Ort", "Orte", "place", "places")) }
        parts.append(trips)
        if let first = countries.first, let newest = countries.last {
            parts.append(words.t("erstes Land: ", "first country: ") + "\(words.countryName(first.code)) \(first.firstDay.year)")
            parts.append(words.t("neuestes Land: ", "newest country: ") + "\(words.countryName(newest.code)) \(newest.firstDay.year)")
        }
        return parts.joined(separator: "; ")
    }

    /// The map colours every country, its list under it names the newest ones.
    private func spokenMap(year: Int?, _ words: ProposalWords) -> String {
        let shown = countries(year: year)
        let count = words.countries(shown.count) + (year.map { words.t(" im Jahr \($0)", " in \($0)") } ?? "")
        guard !shown.isEmpty else { return count }
        return count + ": " + shown.reversed().map { "\(words.countryName($0.code)) \($0.firstDay.year)" }.joined(separator: ", ")
    }

    private func spokenPage(_ country: Country, _ words: ProposalWords) -> String {
        let number = words.t("Land Nummer \(country.number)", "country number \(country.number)")
        let visit = country.isStopover ? words.t("Zwischenstopp", "stopover") : words.t("erster Besuch", "first visit")
        return "\(words.countryName(country.code)), \(number), \(visit) \(words.month(country))"
    }
}

private extension ProposalWords {
    func t(_ german: String, _ english: String) -> String { language == .german ? german : english }
    func countryName(_ code: String) -> String { locale.localizedString(forRegionCode: code) ?? code }
    func countries(_ count: Int) -> String { counted(count, "Land", "Länder", "country", "countries") }

    func counted(_ count: Int, _ one: String, _ many: String, _ englishOne: String, _ englishMany: String) -> String {
        "\(count.formatted(.number.locale(locale))) " + (count == 1 ? t(one, englishOne) : t(many, englishMany))
    }

    /// The month of the stamp: „März 2019“.
    func month(_ country: Passport.Country) -> String {
        country.firstMonth.formatted(Date.FormatStyle(locale: locale, timeZone: .current).month(.wide).year())
    }
}
