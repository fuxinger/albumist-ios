import Foundation

/// What the travel atlas shows when a country is tapped: its photos grouped by year
/// (newest first), the places photographed most and how many trips led there.
public struct CountryPhotos: Hashable, Sendable {
    public struct YearGroup: Hashable, Sendable, Identifiable {
        /// The year on the clock where the photo was taken, as in the country's stamp; `nil` for photos without a capture date.
        public var year: Int?
        /// Newest first.
        public var photos: [AssetFacts]
        public var id: Int { year ?? 0 }
    }

    /// A city or town and how many photos it has.
    public struct PlaceCount: Hashable, Sendable, Identifiable {
        public var name: String
        public var count: Int
        public var id: String { name }
    }

    /// What of the country's photos is shown.
    public enum Part: Hashable, Sendable {
        case all
        case place(String)
        case withoutPlace
    }

    public var countryCode: String
    public var years: [YearGroup] = []
    public var photoCount = 0
    public var firstVisit: Date?
    public var lastVisit: Date?
    /// Cities and towns by number of photos, most photographed first (at most five).
    public var topPlaces: [String] = []
    /// Every city and town with its number of photos, most photographed first: what the photos can be narrowed to
    /// (`only(place:)`, the passport's country page, E30-109).
    public var places: [PlaceCount] = []
    /// Photos in the country whose town is not known.
    public var withoutPlace = 0
    public var tripCount = 0
    /// The photo whose colours glow behind the country: its newest photo that suits a cover
    /// (`PreviewRank`: an ordinary photo when there is one, never a sensitive document).
    public var cover: AssetID?

    public var assetIDs: Set<AssetID> { Set(years.flatMap { $0.photos.map(\.id) }) }

    /// Collects the photos taken in `countryCode`; "disputed-<id>" (`TravelAtlas.countryKey`): those in that area. `calendar`: only its
    /// time zone counts, for facts made without one. `offshore`: photos taken off its coast, which no place of theirs says (E30-174).
    public static func collect(countryCode: String, facts: [AssetFacts], offshore: Set<AssetID> = [], calendar: Calendar = .current) -> CountryPhotos {
        var result = CountryPhotos(countryCode: countryCode)
        var byYear: [Int?: [AssetFacts]] = [:]
        var places: [String: Int] = [:]
        var trips = Set<AlbumistID>()
        let key = TravelAtlas.isDisputed(countryCode) ? countryCode : countryCode.uppercased()
        // The stamp's year (`LocalDay`), whatever the iPhone's time zone and calendar: New Year's morning in Auckland is still the old
        // year in Germany (Z392 K5).
        let clock = LocalTime.wallCalendar(Calendar(identifier: .gregorian))
        for f in facts {
            let place = f.place
            guard place.map({ Self.key(of: $0) == key }) ?? false || offshore.contains(f.id) else { continue }
            let photoYear = f.wallClock(or: calendar.timeZone).map { clock.component(.year, from: $0) }
            byYear[photoYear, default: []].append(f)
            if let date = f.asset.creationDate {
                result.firstVisit = min(result.firstVisit ?? date, date)
                result.lastVisit = max(result.lastVisit ?? date, date)
            }
            if let city = place?.locality { places[city, default: 0] += 1 }
            // A photo at the airport at home belongs to a trip elsewhere (`Trip.homeAirport`).
            if !f.atHome, let trip = f.tripID { trips.insert(trip) }
        }
        result.years = byYear.map { year, photos in
            YearGroup(year: year, photos: photos.sorted(by: newestFirst))
        }
        .sorted { ($0.year ?? Int.min) > ($1.year ?? Int.min) }
        result.photoCount = byYear.values.reduce(0) { $0 + $1.count }
        result.places = places.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map { PlaceCount(name: $0.key, count: $0.value) }
        result.withoutPlace = result.photoCount - places.values.reduce(0, +)
        result.topPlaces = result.places.prefix(5).map(\.name)
        result.tripCount = trips.count
        let byDate = result.years.flatMap(\.photos)
        result.cover = PreviewPicker.firstSuited(byDate.map(\.id), count: 1, ranks: PreviewRank.ranks(of: byDate)).first
        return result
    }

    /// How many photos each town has, by country (or "disputed-<id>"): the numbers of `places`, for every country in one pass. The
    /// passport's list of places says them, so a place holds as many photos there as on its own page and on its country's.
    public static func townCounts(of facts: [AssetFacts]) -> [String: [String: Int]] {
        var counts: [String: [String: Int]] = [:]
        for f in facts {
            guard let place = f.place, let town = place.locality, let key = key(of: place) else { continue }
            counts[key, default: [:]][town, default: 0] += 1
        }
        return counts
    }

    private static func key(of place: PlaceComponents) -> String? {
        guard let key = TravelAtlas.countryKey(of: place) else { return nil }
        return TravelAtlas.isDisputed(key) ? key : key.uppercased()
    }

    /// The parts the photos can be narrowed to, all first; none when there is nothing to choose between.
    public var parts: [Part] {
        let parts = places.map { Part.place($0.name) } + (withoutPlace > 0 ? [.withoutPlace] : [])
        return parts.count > 1 ? [.all] + parts : []
    }

    /// The years with the photos of `part` alone; a year without any goes.
    public func years(of part: Part) -> [YearGroup] {
        guard part != .all else { return years }
        return years.compactMap { group in
            let photos = group.photos.filter { photo in
                let town = photo.place?.locality
                return if case .place(let name) = part { town == name } else { town == nil }
            }
            return photos.isEmpty ? nil : YearGroup(year: group.year, photos: photos)
        }
    }

    private static func newestFirst(_ a: AssetFacts, _ b: AssetFacts) -> Bool {
        switch (a.asset.creationDate, b.asset.creationDate) {
        case let (x?, y?): x != y ? x > y : a.id.rawValue < b.id.rawValue
        case (.some, nil): true
        case (nil, .some): false
        case (nil, nil): a.id.rawValue < b.id.rawValue
        }
    }
}
