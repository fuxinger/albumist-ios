#if ALBUMIST_OWNER
import Foundation
import AlbumistCore
import AlbumistMap

/// The countries there are photos of (Fuchs 28.12.2026: „Das darf natürlich nicht sein!!!“, findings Z629 and Z630): the one count of
/// the app (`TravelCount`) says which are visited, and this says of every other one why it is not. It goes through the photos on its own
/// way, not through the count's, so that a mistake there does not hide here too.
struct OwnerCountries {
    enum Why: String, CaseIterable {
        /// The passport shows it, or says so in another way.
        case counted
        case planes = "change of planes"
        /// „Warst du hier?“ (E30-173), also after a no.
        case asked = "the passport asks"
        case home
        case disputed = "disputed area"
        /// No photo of it was taken on the ground.
        case flight = "only in flight"
        /// There are photos on the ground, and nothing on any screen says so.
        case few = "too few photos for a trip"
        case fewOnATrip = "too few on a larger trip"
        /// The same, but all within a few hours and one at an airport: the app does not call it a change of planes when a place is a few
        /// kilometres off (the first report of Build 127, Z689).
        case maybePlanes = "too few, perhaps a change of planes"
        case notSuggested = "its trip is not suggested"
        case noTrip = "enough photos, no trip"
        case unexplained

        var isMissing: Bool {
            switch self {
            case .counted, .planes, .asked, .home, .disputed, .flight: false
            case .few, .fewOnATrip, .maybePlanes, .notSuggested, .noTrip, .unexplained: true
            }
        }
    }

    /// Two countries at whose border photos were taken: the one they are said to be in, and one near.
    struct Pair: Hashable { var said: String, near: String }

    private(set) var countries: [OwnerReport.Country] = []
    private(set) var borders: [OwnerReport.Border] = []
    private(set) var waters: [OwnerReport.Water] = []

    init() {}

    /// `least`: the photos a trip needs (`TripDetector.Configuration.minPhotos`). `counted`: the trips the app suggests as trips. `flights`:
    /// the tests' own. `precision`: how large a cell each photo's place was asked for, metres (`ResolvedPlace.precisionMeters`).
    init(facts: [AssetFacts], count: TravelCount, counted: Set<AlbumistID>, least: Int, map: OfflineWorldMap?, precision: [AssetID: Double] = [:],
         flights given: FlightJudgement? = nil) {
        var all: [String: Photos] = [:]
        let flights = given ?? AirborneFilter.judge(facts.map(\.asset))
        for fact in facts where !fact.asset.isScreenshotLike {
            guard let place = fact.gpsPlace, let code = Self.code(place), let date = fact.asset.creationDate else { continue }
            let trip = fact.tripID, isOnGround = flights.isOnTheGround(fact.id)
            var photos = all[code] ?? .init(isDisputed: place.isoCountryCode == nil)
            if fact.atHome { photos.atHome += 1 } else if !isOnGround { photos.inFlight += 1 } else {
                photos.onGround += 1
                photos.first = min(photos.first ?? date, date)
                photos.last = max(photos.last ?? date, date)
                if let trip { photos.trips[trip, default: 0] += 1 }
                if let spot = fact.asset.usableLocation, Airports.airport(at: spot) != nil { photos.atAirport += 1 }
            }
            all[code] = photos
        }
        countries = all.map { code, photos in
            .init(code: code, onGround: photos.onGround, atAirport: photos.atAirport, inFlight: photos.inFlight, atHome: photos.atHome,
                  trips: photos.trips.count, why: Self.why(code, photos, count: count, counted: counted, least: least).rawValue)
        }.sorted { ($1.onGround, $0.code) < ($0.onGround, $1.code) }
        if let map { (borders, waters) = (Self.borders(facts, map, precision), Self.waters(facts, map)) }
    }

    private struct Photos {
        var isDisputed: Bool
        var onGround = 0, atAirport = 0, inFlight = 0, atHome = 0
        /// On the ground, by trip.
        var trips: [AlbumistID: Int] = [:]
        var first: Date?, last: Date?

        var isLikeAChangeOfPlanes: Bool {
            guard atAirport > 0, let first, let last else { return false }
            return last.timeIntervalSince(first) <= 6 * 3_600
        }
    }

    private static func why(_ code: String, _ photos: Photos, count: TravelCount, counted: Set<AlbumistID>, least: Int) -> Why {
        if count.countryCodes.contains(code) { return .counted }
        if photos.isDisputed { return .disputed }
        if code == count.homeCountry || photos.atHome > 0 { return .home }
        if count.transferCountries.contains(code) { return .planes }
        if count.openCountries.contains(where: { $0.code == code }) { return .asked }
        if photos.onGround == 0 { return .flight }
        let suggested = photos.trips.filter { counted.contains($0.key) }
        if suggested.contains(where: { $0.value >= count.rules.minimumPhotos }) { return .unexplained }
        if photos.isLikeAChangeOfPlanes, photos.onGround < least { return .maybePlanes }
        if !suggested.isEmpty { return .fewOnATrip }
        if !photos.trips.isEmpty { return .notSuggested }
        return photos.onGround < least ? .few : .noTrip
    }

    /// The country's code, or the disputed area's name with "disputed-" before it.
    private static func code(_ place: PlaceComponents) -> String? {
        if let code = place.isoCountryCode, !code.isEmpty { return code.uppercased() }
        return place.disputedArea.flatMap { $0.isEmpty ? nil : "disputed-\($0)" }
    }

    /// The photos at a border as the app sees one (`PlaceRaster.isAtABorder`), by the country they are said to be in and the other one: how
    /// many, for how many of them the map names the other one itself, and how many have their country from an answer for a large cell. The
    /// map is drawn simply: against exact borders the photos it doubted were right, and those that an answer from another place had put into
    /// the wrong country were not among them (Z688). An answer for the photo's own small cell counts more than the map.
    private static func borders(_ facts: [AssetFacts], _ map: OfflineWorldMap, _ precision: [AssetID: Double]) -> [OwnerReport.Border] {
        let policy = PlaceResolutionPolicy(deepestLevel: .locality, onlineAllowed: true, language: .german)
        var raster = PlaceRaster(map: map, policy: policy, refining: true), pairs: [Pair: OwnerReport.Border] = [:]
        var known: [GeoCoordinate: OfflineWorldMap.Match] = [:]
        for fact in facts {
            guard let spot = fact.asset.usableLocation, let said = fact.gpsPlace?.isoCountryCode?.uppercased(), !said.isEmpty else { continue }
            guard raster.isAtABorder(spot) else { continue }
            let cell = cell(spot), match = known[cell] ?? map.lookup(cell)
            known[cell] = match
            // Nearest first: the first other one is the one whose border is near. None: it is a little farther than the map looks.
            let near = match.countryCandidates.lazy.map { $0.isoCode.uppercased() }.first { $0 != said && !$0.isEmpty } ?? "-"
            var pair = pairs[Pair(said: said, near: near)] ?? .init(said: said, near: near, photos: 0, mapSaysOther: 0, fromAfar: 0, mapDoubts: 0)
            let isOther = match.country.map { $0.isoCode.uppercased() != said } ?? false
            let isFromAfar = precision[fact.id].map { $0 > raster.borderCellMeters } ?? true
            pair.photos += 1
            if isOther { pair.mapSaysOther += 1 }
            if isFromAfar { pair.fromAfar += 1 }
            if isOther, isFromAfar { pair.mapDoubts += 1 }
            pairs[Pair(said: said, near: near)] = pair
        }
        return pairs.values.sorted { ($1.photos, $0.said, $0.near) < ($0.photos, $1.said, $1.near) }
    }

    /// The photos off every coast of the map, by how far, and those with a lake's name on its land: the map has no lakes, and its coast is
    /// drawn simply, so a photo close to it may well lie on land.
    private static func waters(_ facts: [AssetFacts], _ map: OfflineWorldMap) -> [OwnerReport.Water] {
        var rows = steps.map { OwnerReport.Water(place: $0.words, photos: 0, withCountry: 0, withName: 0) }
        rows.append(.init(place: lake, photos: 0, withCountry: 0, withName: 0))
        var known: [GeoCoordinate: Int?] = [:]
        for fact in facts {
            guard let spot = fact.asset.usableLocation else { continue }
            let cell = cell(spot), place = fact.gpsPlace, isLake = place?.inlandWater?.isEmpty == false
            // Step by step from the coast: on land the first look is the last one.
            let steps = Self.steps, step = known[cell] ?? steps.prefix { map.isOpenWater(cell, coastMeters: $0.metres) }.indices.last
            known[cell] = .some(step)
            guard let row = step ?? (isLake ? steps.count : nil) else { continue }
            rows[row].photos += 1
            if place?.isoCountryCode?.isEmpty == false { rows[row].withCountry += 1 }
            if isLake || place?.ocean?.isEmpty == false { rows[row].withName += 1 }
        }
        return rows.filter { $0.photos > 0 }
    }

    static let lake = "a lake by its name"
    static let steps: [(metres: Double, words: String)] = [
        (0, "up to 1 km off the coast"), (1_000, "1 to 3 km off the coast"), (3_000, "3 to 10 km off the coast"), (10_000, "10 to 50 km off the coast"),
        (50_000, "more than 50 km off the coast"),
    ]

    /// About eleven metres: many photos of one place are one look.
    private static func cell(_ spot: GeoCoordinate) -> GeoCoordinate {
        .init(latitude: (spot.latitude * 10_000).rounded() / 10_000, longitude: (spot.longitude * 10_000).rounded() / 10_000)
    }

    // MARK: What it says

    static let missing = "L1 a country is missing", border = "L2 the map names another country", afar = "L3 a country from an answer for a place farther off"

    /// A country with a photo on the ground is counted, a change of planes or an open question on some screen: else it is a fault. The
    /// other lines are only worth a look: such a photo is asked for again, at night at the latest, and until then it may be wrong.
    var checks: [OwnerReport.CheckResult] {
        let gone = countries.filter { Why(rawValue: $0.why)?.isMissing ?? true }
        let other = borders.filter { $0.mapDoubts > 0 }, afar = borders.filter { $0.fromAfar > 0 }
        return [
            .init(code: Self.missing, isFault: true, count: gone.count, why: nil, suggestions: [], seconds: nil,
                  how: gone.isEmpty ? nil : gone.map(Self.words)),
            .init(code: Self.border, isFault: false, count: other.reduce(0) { $0 + $1.mapDoubts }, why: nil, suggestions: [], seconds: nil,
                  how: other.isEmpty ? nil : other.map { "said \($0.said), map \($0.near): \($0.mapDoubts)" }),
            .init(code: Self.afar, isFault: false, count: afar.reduce(0) { $0 + $1.fromAfar }, why: nil, suggestions: [], seconds: nil,
                  how: afar.isEmpty ? nil : afar.map { "said \($0.said), near \($0.near): \($0.fromAfar) of \($0.photos)" }),
        ]
    }

    private static func words(_ country: OwnerReport.Country) -> String {
        "\(country.code): \(country.why), \(country.onGround) photos on \(country.trips) trips, \(country.atAirport) at an airport, "
            + "\(country.inFlight) in flight"
    }

    /// Three lines more for the diagnostic report in the file; the one every user can share has none of them.
    var lines: [String] {
        let left = countries.filter { $0.why != Why.counted.rawValue }.map(Self.words)
        let near = borders.map { "\($0.said) near \($0.near) \($0.photos), map says other \($0.mapSaysOther), from afar \($0.fromAfar)" }
        let water = waters.map { "\($0.place) \($0.photos), with a country \($0.withCountry), with a water's name \($0.withName)" }
        return [("countries not counted", left), ("photos near a border", near), ("photos on the water", water)].map { title, found in
            "\(title): " + (found.isEmpty ? "none" : found.joined(separator: "; "))
        }
    }
}
#endif
