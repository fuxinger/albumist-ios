import Foundation

/// A place from the user's own photos that can be chosen as home in "Dein Zuhause": a town
/// (offline, where no town is known, a region), with where it is and how often the user was there.
public struct HomeCandidate: Hashable, Sendable, Identifiable {
    /// The place key it stands for.
    public var id: String
    public var center: GeoCoordinate
    public var components: PlaceComponents
    public var photoCount: Int
    public var photoDays: Int
    public var firstDate: Date?
    public var lastDate: Date?

    public init(id: String, center: GeoCoordinate, components: PlaceComponents, photoCount: Int, photoDays: Int,
                firstDate: Date? = nil, lastDate: Date? = nil) {
        self.id = id
        self.center = center
        self.components = components
        self.photoCount = photoCount
        self.photoDays = photoDays
        self.firstDate = firstDate
        self.lastDate = lastDate
    }

    public var name: HomeName { HomeName(components) }
    public var homePlace: HomePlace { HomePlace(center: center, components: components) }
}

/// The places the user can choose a home (or another place of theirs) from: every town of the
/// library with photos on a few days, from the analysis on the device. Works offline: without
/// online place names the regions are the candidates.
public enum HomeCandidates {
    /// A place needs photos on this many days to be offered.
    public static let minimumDays = 2

    /// Towns (or regions where no town is known) by photo days, most first: the days of the
    /// clocks where the photos were taken (review P1-15); `calendar`'s zone for facts without one.
    public static func make(facts: [AssetFacts], calendar: Calendar = .albumistDefault) -> [HomeCandidate] {
        struct Group {
            var components: PlaceComponents
            var coordinates: [GeoCoordinate] = []
            var days = Set<Int>()
            var first: Date?
            var last: Date?
        }
        var groups: [PlaceKey: Group] = [:]
        for f in facts {
            guard let place = f.gpsPlace, let c = f.asset.usableLocation, !f.asset.isScreenshotLike,
                  let key = place.key(at: .locality) ?? place.key(at: .administrativeArea) ?? place.key(at: .country) else { continue }
            var group = groups[key] ?? Group(components: PlaceComponents(
                isoCountryCode: place.isoCountryCode, country: place.country, administrativeArea: place.administrativeArea,
                subAdministrativeArea: key.level == .locality ? place.subAdministrativeArea : nil,
                locality: key.level == .locality ? place.locality : nil, administrativeAreaKey: place.administrativeAreaKey,
                localityKey: key.level == .locality ? place.localityKey : nil,
                disputedArea: place.disputedArea))
            group.coordinates.append(c)
            if let date = f.asset.creationDate, let wall = f.wallClock(or: calendar.timeZone) {
                group.days.insert(LocalTime.day(wall))
                group.first = min(group.first ?? date, date)
                group.last = max(group.last ?? date, date)
            }
            groups[key] = group
        }
        return groups.compactMap { key, group -> HomeCandidate? in
            guard group.days.count >= minimumDays, let center = center(of: group.coordinates) else { return nil }
            return HomeCandidate(id: key.description, center: center, components: group.components,
                                 photoCount: group.coordinates.count, photoDays: group.days.count, firstDate: group.first, lastDate: group.last)
        }
        .sorted { ($0.photoDays, $0.photoCount, $1.id) > ($1.photoDays, $1.photoCount, $0.id) }
    }

    /// A time away is a stretch of this many days…
    public static let moveStretchDays = 28
    /// …of which more than this share are days elsewhere: with photos only elsewhere, or between two such days at one
    /// place at most three weeks apart (`HabitualArea.stayGap`). Days without photos say nothing, so a holiday of
    /// three weeks with photos every day is a time away and a week elsewhere each month is not; photos at home on
    /// only a few days (Z223) leave the holidays between them short times away.
    public static let moveShareElsewhere = 0.5
    /// A time away of up to this many days never ends the stay before it; after a longer one (up to a year), the user
    /// lived at the place before it only if they were there at least this long. A busy month of trips right after the
    /// first photos at home does not move the date (ChatGPT's reference A154, world h5-four-close).
    public static let shortTimeAwayDays = 90

    /// When the user moved to `center`, for "Seit wann wohnst du dort?" (the home question after the first analysis,
    /// "Ändern"): the first day of their first stay near the place (within `radius`), also after a time elsewhere and
    /// back (Fuchs 16.12.2026, E30-77). Each day with photos counts near the place or elsewhere, by where most of its
    /// photos are. Holidays and up to a year away (as the analysis counts time away, `HabitualArea.maximumSojourn`) do
    /// not end the stay; living elsewhere for longer does, and visits before a move do not start it
    /// (`HomeStayHistory`). Too late a date does little harm (before it the detection decides, and the user can change
    /// it); too early would make the time in the old town a trip.
    public static func stayStart(near center: GeoCoordinate, assets: some Sequence<AssetSnapshot>,
                                 radius: Double = TripDetector.Configuration().homeRadiusMeters,
                                 calendar: Calendar = .albumistDefault) -> Date? {
        HomeStayHistory(near: center, assets: assets, radius: radius, calendar: calendar)?.firstMoveIn()
    }

    /// Where the photos of a place are densest: the median of the photos within
    /// `RecurringPlaceAnswers.matchRadiusMeters` of the busiest cell of about 11 km. Not the
    /// median of all of them: offline a candidate is a whole region ("Bayern"), and the median of
    /// everyday photos in Munich and trips to Nuremberg and Würzburg lies near Nuremberg, more
    /// than the home radius away from where the user lives. For a town it is its busy part.
    static func center(of coordinates: [GeoCoordinate]) -> GeoCoordinate? {
        guard !coordinates.isEmpty else { return nil }
        struct Cell: Hashable { var lat: Int; var lon: Int }
        var cells: [Cell: [GeoCoordinate]] = [:]
        for c in coordinates {
            cells[Cell(lat: Int((c.latitude * 10).rounded(.down)), lon: Int((c.longitude * 10).rounded(.down))), default: []].append(c)
        }
        let busiest = cells.max { a, b in (a.value.count, b.key.lat, b.key.lon) < (b.value.count, a.key.lat, a.key.lon) }!.value
        let anchor = GeoCoordinate(latitude: busiest.map(\.latitude).sorted()[busiest.count / 2],
                                   longitude: busiest.map(\.longitude).sorted()[busiest.count / 2])
        let near = coordinates.filter { GeoMath.distance($0, anchor) <= RecurringPlaceAnswers.matchRadiusMeters }
        // The median, not the mean: a few photos at the edge of a large town do not move it.
        return GeoCoordinate(latitude: near.map(\.latitude).sorted()[near.count / 2],
                             longitude: near.map(\.longitude).sorted()[near.count / 2])
    }

    /// The candidates whose town, region or country contains `query` (case, accents and "ß"
    /// do not matter). An empty query keeps all.
    public static func filter(_ candidates: [HomeCandidate], query: String) -> [HomeCandidate] {
        let needle = PlaceKey.normalize(query)
        guard !needle.isEmpty else { return candidates }
        return candidates.filter { candidate in
            [candidate.components.locality, candidate.components.subAdministrativeArea, candidate.components.administrativeArea, candidate.components.country]
                .compactMap { $0 }
                .contains { PlaceKey.normalize($0).contains(needle) }
        }
    }
}
