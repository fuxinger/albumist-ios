import AlbumistCore

/// What stands behind the passport's numbers: a tap on „Orte“, „Reisen“ or „Kontinente“ shows exactly the things the number
/// counted (limit: „Dieselbe Zahl ist in allen Ansichten gleich“).
extension Passport {
    public struct Place: Sendable, Equatable, Identifiable {
        public var name: String
        /// All photos there, also those of no counted trip: as many as its page shows (`CountryPhotos.townCounts`). In one year those of
        /// its trips.
        public var photos: Int
        /// Its best photo that may be shown large; nil: none may.
        public var cover: AssetID?
        public var id: String { name }
    }

    /// The places of one country.
    public struct PlaceGroup: Sendable, Equatable, Identifiable {
        public var country: String
        /// The most photographed first.
        public var places: [Place]
        /// Home stands last, under its own name.
        public var isHome: Bool
        public var id: String { country }
    }

    /// A continent with its visited countries, by number.
    public struct ContinentGroup: Sendable, Equatable, Identifiable {
        public var continent: Continent
        public var countries: [Country]
        public var id: Continent { continent }
    }

    /// The counted trips, the newest first, of one year those that began in it.
    public func trips(year: Int? = nil) -> [TravelCount.CountedTrip] {
        Self.newestFirst(year.map { count.only(year: $0) }?.trips ?? count.trips)
    }

    /// Under a country in the list of one year: of each of its trips that year the town there with the most photos, the newest trip first,
    /// each town once. The trip's own main place could lie in another country ("Italien" over "Innsbruck", A229).
    public func towns(of country: Country, year: Int) -> [String] {
        var towns: [String] = []
        for trip in trips(year: year) where country.tripIDs.contains(trip.id) {
            let there = trip.towns.filter { $0.key.country == country.code }.max { ($0.value, $1.key.name) < ($1.value, $0.key.name) }
            if let name = there?.key.name, !towns.contains(name) { towns.append(name) }
        }
        return towns
    }

    /// The trips in the home country alone: they count as trips, their country does not (P4-R4).
    public var homeTrips: [TravelCount.CountedTrip] {
        guard let homeCountry else { return [] }
        return Self.newestFirst(count.trips.filter { $0.countries.isEmpty && $0.towns.keys.contains { $0.country == homeCountry } })
    }

    public func trip(_ id: AlbumistID) -> TravelCount.CountedTrip? { count.trips.first { $0.id == id } }

    /// The trips with the photos the passport asks about in `country`, or that the user said yes to: a change of planes, two photos on the
    /// way. The newest first.
    public func trips(askedIn country: String) -> [TravelCount.CountedTrip] {
        Self.newestFirst(count.trips.filter { $0.few[country] != nil || $0.tapped.contains(country) })
    }

    /// Every place of the trips by country, the newest country first, home last. `photos`: how many each town has
    /// (`CountryPhotos.townCounts`); a day out there without a counted trip has photos too.
    public func places(year: Int? = nil, photos all: [String: [String: Int]]) -> [PlaceGroup] {
        var photos: [String: [String: Int]] = [:], covers: [TravelCount.Town: TravelCount.Cover] = [:]
        for trip in trips(year: year) {
            for (town, number) in trip.towns { photos[town.country, default: [:]][town.name, default: 0] += number }
            for (town, cover) in trip.covers { covers[town] = max(covers[town] ?? cover, cover) }
        }
        let numbers = Dictionary(countries.map { ($0.code, $0.number) }, uniquingKeysWith: { first, _ in first })
        return photos.map { country, towns in
            let counted = towns.map { name, photos in (key: name, value: year == nil ? all[country]?[name] ?? photos : photos) }
            let places = counted.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.map { name, photos in
                Place(name: name, photos: photos, cover: covers[TravelCount.Town(country: country, name: name)]?.id)
            }
            return PlaceGroup(country: country, places: places, isHome: country == homeCountry)
        }
        .sorted { a, b in
            if a.isHome != b.isHome { return b.isHome }
            return (numbers[b.country] ?? 0, a.country) < (numbers[a.country] ?? 0, b.country)
        }
    }

    /// The continents with a visited country, the one with the most first.
    public func continents(year: Int? = nil) -> [ContinentGroup] {
        let groups = Dictionary(grouping: countries(year: year).filter { $0.continent != nil }) { $0.continent }
        return Continent.allCases.compactMap { continent in groups[continent].map { ContinentGroup(continent: continent, countries: $0) } }
            .sorted { ($1.countries.count, $0.continent.rawValue) < ($0.countries.count, $1.continent.rawValue) }
    }

    /// The seven less those visited.
    public func openContinents(year: Int? = nil) -> [Continent] {
        let visited = Set(continents(year: year).map(\.continent))
        return Continent.allCases.filter { !visited.contains($0) }
    }

    /// The countries the Europe view of the map leaves out: a button there says how many lie farther away.
    public func countriesFarFromEurope(year: Int? = nil) -> Int { countries(year: year).filter { $0.continent != .europe }.count }

    private static func newestFirst(_ trips: [TravelCount.CountedTrip]) -> [TravelCount.CountedTrip] {
        trips.sorted { ($0.start, $0.id.rawValue) > ($1.start, $1.id.rawValue) }
    }
}
