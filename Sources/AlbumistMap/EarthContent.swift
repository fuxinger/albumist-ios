import Foundation
import AlbumistCore

/// What „Deine Welt“ shows on its globe (E30-111): the trips with their places, and the countries with where each got its colour.
/// Trips, countries and years are those of the one count (`TravelCount`), the places those of the map (`MapSummary`).
public struct EarthContent: Hashable, Sendable {
    public struct Trip: Hashable, Sendable, Identifiable {
        public var id: AlbumistID
        public var title: String
        /// Where its photo stands.
        public var place: GeoCoordinate
        public var year: Int
        public var countries: Set<String>
        /// The country outlined while the trip is in the middle; nil in a disputed area.
        public var mainCountry: String?
        public var cover: AssetID?
        /// All its places, most photos first, seen from near (`EarthPins`); empty when none of them is known.
        public var places: [Place] = []
    }

    /// A place of a trip on Apple's map.
    public struct Place: Hashable, Sendable {
        /// Into `TripGeometry.places`.
        public var index: Int
        /// The middle of its photos, or where its photo here was taken (`standing(_:at:)`).
        public var coordinate: GeoCoordinate
        public var cover: AssetID?
        /// Where the trip's own photo stands.
        public var isMain: Bool
    }

    /// What a tap on a country says.
    public enum Land: Hashable, Sendable {
        /// „Italien · 3 Reisen“, „Deutschland · Zuhause · 2 Reisen“
        case known(code: String, trips: Int, isHome: Bool)
        /// Only a change of planes, `counted` with the user's tap.
        case transfer(code: String, counted: Bool)
        /// Photos the passport asks about („Warst du hier?“); after a no only `isDeclined`.
        case asked(code: String, isDeclined: Bool)
        /// „hier warst du noch nicht“
        case unknown(code: String)
        /// A disputed area by its own neutral name, nobody's country (Fuchs 18.11.2026): its key, "disputed-<id>" (`DisputedAreas.area`).
        case disputed(key: String)
    }

    /// Newest first.
    public var trips: [Trip] = []
    /// Newest first: the years with a trip to show. One without a place counts in the title, but a year of it alone would be empty.
    public var years: [Int] = []
    public var home: GeoCoordinate?
    public var homeCountry: String?
    /// The countries by their first visit, all years.
    public var story = EarthStory(visits: [])
    public var sinceYear: Int?
    /// The year of every counted trip, also of one without a place.
    var tripYears: [Int] = []
    /// By year with a trip, its countries as the passport shows them, also one on no trip.
    var countriesOfYear: [Int: Set<String>] = [:]
    /// By country the passport asks about, whether the user said no.
    var asked: [String: Bool] = [:]
    /// By country how many trips led there, as its page of the passport says, and how many stayed in the home country.
    var visited: [String: Int] = [:]
    var homeTrips = 0
    var transfers: Set<String> = []
    var countedTransfers: Set<String> = []

    public init() {}

    public init(count: TravelCount, summary: MapSummary) {
        let passport = Passport(count: count)
        let drawn = Dictionary(summary.trips.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        trips = count.trips.reversed().compactMap { trip in
            // Without a photo on the map it has no place on the globe (`TripGeometry.destination`).
            drawn[trip.id].flatMap { $0.geometry.destination.isPlausible ? $0 : nil }.map { map in
                Trip(id: trip.id, title: map.title, place: map.geometry.destination, year: trip.firstPhoto.year, countries: Set(trip.countries.keys),
                     mainCountry: trip.mainCountry.flatMap { $0.count == 2 ? $0 : nil }, cover: map.geometry.places.first?.coverCandidates.first,
                     places: Self.places(map.geometry))
            }
        }
        tripYears = count.trips.map(\.firstPhoto.year)
        countriesOfYear = Dictionary(uniqueKeysWithValues: count.years.map { ($0, Set(count.only(year: $0).countryCodes)) })
        asked = Dictionary(count.openCountries.map { ($0.code, $0.isDeclined) }, uniquingKeysWith: { first, _ in first })
        let shown = Set(trips.map(\.year))
        years = count.years.filter(shown.contains)
        visited = Dictionary(passport.countries.map { ($0.code, $0.tripIDs.count) }, uniquingKeysWith: +)
        homeTrips = passport.homeTrips.count
        home = summary.home?.coordinate
        homeCountry = count.homeCountry
        sinceYear = count.sinceYear
        transfers = Set(count.transferCountries)
        countedTransfers = Set(passport.countries.filter(\.isStopover).map(\.code))
        story = EarthStory(visits: zip(count.countries, passport.countries).compactMap { country, page in
            let places = country.tripIDs.lazy.compactMap { drawn[$0] }.compactMap { Self.place(in: country.code, on: $0.geometry) }
            guard let place = places.first else { return nil }
            return .init(code: country.code, number: page.number, year: country.firstVisit.year, place: place)
        })
    }

    static func places(_ trip: TripGeometry) -> [Place] {
        let known = trip.places.enumerated().filter { $0.element.coordinate.isPlausible }
        guard let main = trip.destinationIndex, known.contains(where: { $0.offset == main }) else { return [] }
        return known.sorted { ($1.element.photoCount, $0.offset) < ($0.element.photoCount, $1.offset) }.map {
            Place(index: $0.offset, coordinate: $0.element.coordinate, cover: $0.element.coverCandidates.first, isMain: $0.offset == main)
        }
    }

    /// Near, each photo stands where it was taken (E30-133): down to a street the middle of its place, up to three kilometres away, would be
    /// three screens beside it. `covers`: the photos on the trips' cards; one taken somewhere else on its trip stays out of the street, and the
    /// main place shows its own there. `location`: where a photo was taken. `mayShow`: a place's own photo may be known as a document since
    /// the map was made; it shows none then (BEFUNDE Z653).
    public func standing(_ covers: [AlbumistID: AssetID], mayShow: (AssetID) -> Bool = { _ in true },
                         at location: (AssetID) -> GeoCoordinate?) -> EarthContent {
        var content = self
        for trip in trips.indices {
            for place in trips[trip].places.indices {
                let known = trips[trip].places[place], own = known.cover.flatMap { mayShow($0) ? $0 : nil }
                content.trips[trip].places[place].cover = own
                for photo in [known.isMain ? covers[trips[trip].id] : nil, own].compactMap({ $0 }) {
                    guard let taken = location(photo), taken.isPlausible,
                          GeoMath.distance(taken, known.coordinate) < TripGeometry.placeRadiusMeters * 2 else { continue }
                    (content.trips[trip].places[place].coordinate, content.trips[trip].places[place].cover) = (taken, photo)
                    break
                }
            }
        }
        return content
    }

    /// The place of a trip in a country with the most photos; the trip's own when none of its places says the country.
    static func place(in code: String, on trip: TripGeometry) -> GeoCoordinate? {
        trip.places.filter { $0.countryKey == code }.max { $0.photoCount < $1.photoCount }?.coordinate
            ?? (trip.destination.isPlausible ? trip.destination : nil)
    }

    /// Nothing to show on the globe. A trip without a place counts all the same (`tripCount`).
    public var isEmpty: Bool { trips.isEmpty }

    public func trips(year: Int?) -> [Trip] {
        year.map { year in trips.filter { $0.year == year } } ?? trips
    }

    /// How many trips, as on every other screen.
    public func tripCount(year: Int?) -> Int {
        year.map { year in tripYears.count { $0 == year } } ?? tripYears.count
    }

    /// The countries visited, without home: what the title counts.
    public func countries(year: Int?) -> Set<String> {
        guard let year else { return Set(visited.keys) }
        return countriesOfYear[year] ?? []
    }

    /// The countries in colour: those visited, and home, where all began; of one year those of its trips, home when one went there.
    public func coloured(year: Int?) -> Set<String> {
        guard let homeCountry, !trips.isEmpty, year == nil || trips(year: year).contains(where: { $0.mainCountry == homeCountry }) else {
            return countries(year: year)
        }
        return countries(year: year).union([homeCountry])
    }

    /// What the words over the cards say of `key`, a country's code or a disputed area's key: what the one count knows of it, never
    /// what the photos of a trip say besides (two photos on the way are no visit, a change of planes is none).
    public func land(_ key: String) -> Land {
        guard key.count == 2 else { return .disputed(key: key) }
        if key == homeCountry { return .known(code: key, trips: homeTrips, isHome: true) }
        if countedTransfers.contains(key) { return .transfer(code: key, counted: true) }
        if let trips = visited[key] { return .known(code: key, trips: trips, isHome: false) }
        if transfers.contains(key) { return .transfer(code: key, counted: false) }
        return asked[key].map { .asked(code: key, isDeclined: $0) } ?? .unknown(code: key)
    }

    /// What a finger on the globe means at `place`: a disputed area by itself, else the country there; beside the coast the nearest
    /// one of the user's within `slack` degrees, for small ones are hard to hit. Nil: the sea.
    public func tapped(_ place: GeoCoordinate, in shapes: [AtlasShape], slack: Double) -> Land? {
        if let area = AtlasShapes.disputedArea(at: place, in: shapes) { return .disputed(key: "disputed-" + area) }
        let own = Set(visited.keys).union(transfers).union([homeCountry].compactMap { $0 })
        if let code = AtlasShapes.filledCode(at: place, in: shapes, visited: own)
            ?? AtlasShapes.filledCode(at: place, in: shapes, visited: Set(shapes.map(\.code)))
            ?? AtlasShapes.tappedCode(at: place, in: shapes, visited: own, slackDegrees: slack), code.count == 2 { return land(code) }
        return nil
    }
}
