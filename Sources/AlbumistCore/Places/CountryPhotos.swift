import Foundation

/// What the travel atlas shows when a country is tapped: its photos grouped by year
/// (newest first), the places photographed most and how many trips led there.
public struct CountryPhotos: Hashable, Sendable {
    public struct YearGroup: Hashable, Sendable, Identifiable {
        /// Calendar year, `nil` for photos without a capture date.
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

    /// Collects the photos taken in `countryCode`, optionally only those of one calendar year
    /// (same filter as `TravelAtlas.compute(facts:year:)`, so the numbers match the atlas), or only
    /// those of some trips (`trips`: the atlas of a year holds the trips that began in it, A159
    /// point 4, so a trip over New Year shows its photos of both years there).
    public static func collect(countryCode: String, facts: [AssetFacts], year: Int? = nil, trips only: Set<AlbumistID>? = nil,
                               calendar: Calendar = .current) -> CountryPhotos {
        var result = CountryPhotos(countryCode: countryCode)
        var byYear: [Int?: [AssetFacts]] = [:]
        var places: [String: Int] = [:]
        var trips = Set<AlbumistID>()
        let code = countryCode.uppercased()
        for f in facts {
            guard let place = f.place, place.isoCountryCode?.uppercased() == code else { continue }
            let photoYear = f.asset.creationDate.map { calendar.component(.year, from: $0) }
            if let year, photoYear != year { continue }
            if let only, !(f.tripID.map(only.contains) ?? false) { continue }
            byYear[photoYear, default: []].append(f)
            if let date = f.asset.creationDate {
                result.firstVisit = min(result.firstVisit ?? date, date)
                result.lastVisit = max(result.lastVisit ?? date, date)
            }
            if let city = place.locality { places[city, default: 0] += 1 }
            if let trip = f.tripID { trips.insert(trip) }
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
