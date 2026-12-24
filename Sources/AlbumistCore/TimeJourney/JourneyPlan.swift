import Foundation

/// Which years the journey can stop at, and which photos of each to look at first (A195). Made from what the first analysis
/// knows after the trips are found: time and place of the photos, the trips and the home. No picture has been looked at yet.
///
/// „Nur sichere Reisen: anderes Land oder weit entfernt, weil die Zuhause-Frage erst später kommt (E30-74).“ In doubt a trip or a
/// photo is left out; it is still in the suggestions, which nothing here changes.
public struct JourneyPlan: Sendable {
    /// One year and its photos, in the order they are looked at.
    public struct Year: Sendable {
        public var year: Int
        public var places: [TimeJourney.Place]
        public var candidates: [AssetSnapshot]
        /// How many photos its sure trips have.
        public var photoCount: Int
    }

    /// Oldest first.
    public var years: [Year]

    /// What a photo's country is asked of (`OfflineWorldMap.lookup`).
    public typealias Lookup = (GeoCoordinate) -> OfflineWorldMap.Match

    /// Where the user lived at a time.
    public enum Home: Sendable, Hashable {
        case place(GeoCoordinate)
        /// They said that they have none („Kein Zuhause“): every trip counts.
        case none
        /// Before the move to the one that was found: how far a trip went is measured, but not which country was home.
        case earlier
        /// Not found: days in one's own town look like a trip too, and no trip is sure.
        case unknown
    }

    /// So far from home a trip is one in any country.
    static let farAway: Double = 200_000
    /// Farther than any place on Earth: the trip detection knew no home and measured nothing (`Trip.maxDistanceFromHomeMeters`).
    static let unmeasured: Double = 30_000_000
    /// A day abroad counts from here on: across the border and back is no journey.
    static let dayTripAway: Double = 100_000
    /// Photos this near a place Albumist asks about („Bist du hier öfter?“) are left out: it may be a second home.
    static let openQuestionRadius: Double = 30_000
    /// Photos looked at per year at most (`JourneySearch`): about five seconds on an iPhone.
    public static let candidatesPerYear = 48
    /// A country is named with this part of the year's photos, or with half as many as the largest has (a year in many countries): a
    /// change of planes is not a country one was in.
    static let namedShare = 0.15
    /// Photos closer together in time than this are one moment.
    static let moment: TimeInterval = 20 * 60

    /// `home`: where the user lived then (chosen, or found by the trip detection); before a move only trips far away count, by the
    /// distance the detection measured, and where none was found no trip does. `asked`: the places with an open „Bist du hier öfter?“.
    public init(assets: [AssetSnapshot], trips: [Trip], home: (Date) -> Home, asked: [GeoCoordinate], calendar: Calendar, now: Date,
                lookup: Lookup) {
        var countries: [GeoCoordinate: OfflineWorldMap.Region?] = [:]
        func homeCountry(_ home: Home) -> OfflineWorldMap.Region? {
            guard case .place(let at) = home else { return nil }
            if let known = countries[at] { return known }
            let match = lookup(at), country = match.countryIsCertain ? match.country : nil
            countries[at] = .some(country)
            return country
        }
        var byID: [AssetID: AssetSnapshot] = [:]
        let members = Set(trips.flatMap(\.geotaggedAssetIDs))
        for asset in assets where members.contains(asset.id) && Self.mayBeShown(asset) { byID[asset.id] = asset }

        // The photos of the sure trips by the year of the clock there.
        var photos: [Int: [AssetSnapshot]] = [:], homeCountries: [AssetID: OfflineWorldMap.Region] = [:]
        var finder = TimeZoneFinder()
        for trip in trips {
            let there = trip.geotaggedAssetIDs.compactMap { byID[$0] }.filter { asset in
                guard let at = asset.usableLocation else { return false }
                return !asked.contains { GeoMath.distance($0, at) <= Self.openQuestionRadius }
            }
            guard let middle = there.min(by: { Self.distance($0, trip.centroid) < Self.distance($1, trip.centroid) })?.usableLocation else { continue }
            let match = lookup(middle)
            let then = home(trip.start), country = homeCountry(then)
            guard Self.isSure(trip, at: match, home: then, homeCountry: country) else { continue }
            let zone = finder.zone(of: match.components(language: .german), at: middle) ?? calendar.timeZone
            var clock = calendar
            clock.timeZone = zone
            for asset in there {
                guard let date = asset.creationDate, date <= now else { continue }
                photos[clock.component(.year, from: date), default: []].append(asset)
                homeCountries[asset.id] = country
            }
        }

        // The first and the last year always, between them those with the most photos.
        var kept = photos.keys.sorted()
        if kept.count > TimeJourney.maximumStops, let first = kept.first, let last = kept.last {
            let between = kept.dropFirst().dropLast().sorted { (photos[$0]!.count, $0) > (photos[$1]!.count, $1) }
            kept = ([first, last] + between.prefix(TimeJourney.maximumStops - 2)).sorted()
        }
        years = kept.compactMap { Self.year($0, photos: photos[$0] ?? [], homeCountries: homeCountries, lookup: lookup) }
    }

    /// The year with the names of its places and the photos to look at; nil when no place of it is sure.
    private static func year(_ year: Int, photos: [AssetSnapshot], homeCountries: [AssetID: OfflineWorldMap.Region], lookup: Lookup) -> Year? {
        // Twice as many as are looked at, for those whose place is not sure or not named.
        let sample = order(photos).prefix(2 * candidatesPerYear).compactMap { asset -> (AssetSnapshot, OfflineWorldMap.Region)? in
            guard let at = asset.usableLocation, let place = place(lookup(at), homeCountry: homeCountries[asset.id]) else { return nil }
            return (asset, place)
        }
        var counts: [OfflineWorldMap.Region: (count: Int, first: Date)] = [:]
        for (asset, place) in sample {
            let date = asset.creationDate ?? .distantFuture
            let known = counts[place] ?? (0, date)
            counts[place] = (known.count + 1, min(known.first, date))
        }
        let least = min(namedShare * Double(sample.count), Double(counts.values.map(\.count).max() ?? 0) / 2)
        let named = counts.filter { Double($0.value.count) >= least }
        guard !named.isEmpty else { return nil }
        // With more than two the largest come first, as only two are said; else in the order of the year.
        let order = named.sorted {
            named.count > 2 ? ($0.value.count, $1.value.first) > ($1.value.count, $0.value.first) : $0.value.first < $1.value.first
        }
        return Year(year: year, places: order.map { TimeJourney.Place(german: $0.key.nameDE, english: $0.key.nameEN) },
                    candidates: Array(sample.lazy.filter { named[$0.1] != nil }.map(\.0).prefix(candidatesPerYear)), photoCount: photos.count)
    }

    /// Enough years to look at any photo for.
    public var isWorthwhile: Bool { years.count >= TimeJourney.minimumStops }

    /// Photos only, no screenshot, no panorama („Panoramen weglassen“), with a size that fills the frame.
    static func mayBeShown(_ asset: AssetSnapshot) -> Bool {
        guard asset.kind == .image, !asset.isScreenshotLike, !asset.subtypes.contains(.panorama), asset.usableLocation != nil,
              asset.pixelWidth > 0, asset.pixelHeight > 0, min(asset.pixelWidth, asset.pixelHeight) >= 900 else { return false }
        return (0.4...2).contains(Double(asset.pixelWidth) / Double(asset.pixelHeight))
    }

    private static func distance(_ asset: AssetSnapshot, _ to: GeoCoordinate) -> Double {
        asset.usableLocation.map { GeoMath.distance($0, to) } ?? .greatestFiniteMagnitude
    }

    static func isSure(_ trip: Trip, at match: OfflineWorldMap.Match, home: Home, homeCountry: OfflineWorldMap.Region?) -> Bool {
        if home == .none { return true }
        guard home != .unknown, trip.maxDistanceFromHomeMeters < unmeasured else { return false }
        if trip.maxDistanceFromHomeMeters >= farAway { return true }
        guard let homeCountry, match.countryIsCertain, let country = match.country, country != homeCountry else { return false }
        return trip.kind != .dayTrip || trip.maxDistanceFromHomeMeters >= dayTripAway
    }

    /// The country, at home the region („nur Inland: Gegend statt Land“); nil when it is not sure.
    static func place(_ match: OfflineWorldMap.Match, homeCountry: OfflineWorldMap.Region?) -> OfflineWorldMap.Region? {
        guard match.disputedArea == nil, match.countryIsCertain, let country = match.country else { return nil }
        guard country == homeCountry else { return country }
        return match.regionIsCertain ? match.region : nil
    }

    /// The photos of a year so that any first part of them is spread over all of it: one of each moment before a second one, the
    /// moments in turns from all over the year; within a moment a favourite first, then an upright one.
    static func order(_ photos: [AssetSnapshot]) -> [AssetSnapshot] {
        let sorted = photos.sorted { ($0.creationDate ?? .distantPast, $0.id.rawValue) < ($1.creationDate ?? .distantPast, $1.id.rawValue) }
        var moments: [[AssetSnapshot]] = []
        var last: Date?
        for photo in sorted {
            let date = photo.creationDate ?? .distantPast
            if let last, date.timeIntervalSince(last) < moment { moments[moments.count - 1].append(photo) } else { moments.append([photo]) }
            last = date
        }
        var bursts = Set<String>()
        let ranked = spread(moments.count).map { index in
            moments[index].enumerated().sorted { a, b in
                (score(a.element), -a.offset) > (score(b.element), -b.offset)
            }.map(\.element).filter { photo in
                // One picture of a burst is enough.
                photo.burstIdentifier.map { bursts.insert($0).inserted } ?? true
            }
        }
        var out: [AssetSnapshot] = []
        out.reserveCapacity(photos.count)
        for round in 0..<(ranked.map(\.count).max() ?? 0) {
            for moment in ranked where round < moment.count { out.append(moment[round]) }
        }
        return out
    }

    private static func score(_ photo: AssetSnapshot) -> Int {
        (photo.isFavorite ? 2 : 0) + (photo.orientation == .landscape ? 0 : 1)
    }

    /// 0..<count so that any first part lies spread over all of it: the bits of the position turned around (0, 4, 2, 6, 1, 5, 3, 7).
    static func spread(_ count: Int) -> [Int] {
        guard count > 2 else { return Array(0..<max(0, count)) }
        let bits = Int.bitWidth - (count - 1).leadingZeroBitCount
        return (0..<(1 << bits)).compactMap { position in
            var turned = 0
            for bit in 0..<bits where position & (1 << bit) != 0 { turned |= 1 << (bits - 1 - bit) }
            return turned < count ? turned : nil
        }
    }
}
