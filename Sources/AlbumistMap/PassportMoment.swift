import AlbumistCore

/// The passport's two moments (draft 2, kept in draft 3, E30-109): it stamps itself once the first analysis found enough
/// countries, and after a trip to a new country that country's page is printed and stamped. Which one is due, if any.
public enum PassportMoment: Sendable, Equatable, Identifiable {
    /// „Dein Reisepass ist da“.
    case firstStamps
    /// „Neues Land! Dein 9. Land“.
    case newCountry(String)

    public var id: String {
        switch self {
        case .firstStamps: "first"
        case .newCountry(let code): code
        }
    }

    /// With fewer countries the passport opens without a show; it grows with the next one.
    static let fewestForTheFirst = 3
    /// A visit that ended longer ago is no homecoming: an old photo was read only now.
    static let longestAgo = 120
    /// More at once come from photos added or read anew, not from one trip.
    static let mostAtOnce = 3

    /// The moment due now, and the countries stamped from then on. `stamped`: those the user knows already, nil when Albumist
    /// never looked; `celebrated`: a moment was shown before. Without one the first comes as soon as there are enough countries,
    /// also when Albumist saw fewer before: with a few photos allowed only, or with trips at home alone. Of several new countries
    /// of one trip the newest celebrates for all. Countries that count only by the user's tap never do; visited
    /// later, they do, unless a yes to older photos made the visit no first one (Z789).
    public static func next(_ passport: Passport, stamped: Set<String>?, celebrated: Bool,
                            today: LocalDay) -> (moment: PassportMoment?, stamped: Set<String>?) {
        // Nothing counted yet: an app that has just started, or a library without a trip, though the passport may ask about a country there.
        guard !passport.count.trips.isEmpty else { return (nil, stamped) }
        let visited = passport.countries.filter { !$0.isTapped }, codes = Set(visited.map(\.code)), known = codes.union(stamped ?? [])
        if !celebrated, visited.count >= fewestForTheFirst { return (.firstStamps, known) }
        guard let stamped else { return (nil, known) }
        let new = visited.filter { !stamped.contains($0.code) }
        guard let newest = new.last, newest.code == visited.last?.code, new.count <= mostAtOnce,
              let lastDay = passport.lastDay(in: newest), lastDay.days(to: today) <= longestAgo else { return (nil, known) }
        return (.newCountry(newest.code), known)
    }
}

extension Passport {
    /// The last day the user was there.
    func lastDay(in country: Country) -> LocalDay? {
        count.trips.compactMap { $0.countryDays[country.code]?.max() }.max()
    }

    /// The countries the first moment stamps, a page full: the newest ones, in the order of the trips.
    public var stampedAtFirst: [Country] { Array(countries.filter { !$0.isTapped }.suffix(Self.stampsPerPage)) }
}
