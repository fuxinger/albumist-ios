import Foundation
import AlbumistCore

/// The one count of trips, countries and towns every screen shows (A159 point 4, Fuchs 17.12.2026, E30-90: „Heimatland
/// und reines Umsteigen zählen nicht als bereistes Land. Eine Quelle für „Reise“ und „Land“ auf allen Bildschirmen
/// (Kachel, Atlas, Karte, „Deine Reisen“, Film-Ende)“). The tile on „Reisen“, the atlas and its share picture
/// (`TravelAtlas(count:)`), the map's header, countries and pins (`MapSummary`) and a film's end (`FilmFacts`) all read
/// it, so the same library gives the same numbers and the same countries everywhere (rule P4-R1 of the target values,
/// sortly-review/a159-sollwerte/t1/REGEL.md).
///
/// - A trip counts when the app suggests it as a trip (`countedTrips`, rule P4-R2 with the reading of T1-F1 agreed for
///   Fuchs' card on 17.12.2026: whatever the user decided about its album) and has a photo on the ground away from
///   home. Photos at home are never travel photos: those the analysis found at home, and on a trip made from today's
///   home those near it (`Homes.isFromToday`).
/// - A country is visited on a trip with `Rules.minimumPhotos` of its photos on the ground (none taken in flight,
///   `FlightJudgement`), unless it is the home country (today's, or the one of the home the user had then, T1-F2 b) or
///   the trip only changed planes there (`TripReading.isTransfer`: every stay there at one airport for less than a day,
///   none a day trip by land): such a country is hatched, and a tap counts it (`countedTransfers`). The visited countries
///   are those of the trips, together.
/// - A town counts with as many photos on one trip, from the same photos (in the home country too); a disputed area is
///   no country, its towns count.
/// - The days are the local days where the photos were taken (rule P17-R1), as the map counts them
///   (`TripGeometry.days`).
public struct TravelCount: Sendable, Equatable {
    /// Fuchs' answers to the open questions of the rule (sortly-review/a159-sollwerte/OFFENE-FRAGEN.md). Until he
    /// answers, the recommendations: one place in the code each.
    public struct Rules: Sendable, Equatable {
        /// T1-F3 b: the photos on one trip a country and a town need.
        public var minimumPhotos = 3
        /// T1-F8: at one airport for less than this, a country is a change of planes.
        public var transferSeconds: TimeInterval = 24 * 3_600
        /// A day trip by land or boat to a place next to an airport (Gibraltar from Málaga, Macau from Hong Kong) is a
        /// visit, not a change of planes: the trip's photos right before and right after it are both nearer than this.
        public var flightMeters = 300_000.0
        /// How near an airport a photo is taken there (`Airports.radiusMeters`).
        public var airportMeters = Airports.radiusMeters

        public init() {}
    }

    /// A town: its country's code (or "disputed-<id>" in a disputed area) and its name.
    public struct Town: Hashable, Sendable, Comparable {
        public var country: String
        public var name: String

        public init(country: String, name: String) {
            self.country = country
            self.name = name
        }

        public static func < (a: Town, b: Town) -> Bool { (a.country, a.name) < (b.country, b.name) }
    }

    /// When a country was first visited on a trip: its first photo there on the ground, that photo's local year, and how
    /// many of the trip's photos on the ground it has.
    public struct Visit: Sendable, Equatable {
        public var date: Date
        public var year: Int
        public var photos: Int

        public init(date: Date, year: Int, photos: Int = 1) {
            self.date = date
            self.year = year
            self.photos = photos
        }
    }

    /// A photo for a share picture: a real photo the image analysis has looked at (`PreviewRank.photo`: its image
    /// leaves the device when shared). Favourites rank first, then the larger, then the larger id.
    public struct Cover: Sendable, Equatable, Comparable {
        public var id: AssetID
        public var favorite: Bool
        public var pixels: Int

        public init(id: AssetID, favorite: Bool, pixels: Int) {
            self.id = id
            self.favorite = favorite
            self.pixels = pixels
        }

        public static func < (a: Cover, b: Cover) -> Bool {
            (a.favorite ? 1 : 0, a.pixels, a.id.rawValue) < (b.favorite ? 1 : 0, b.pixels, b.id.rawValue)
        }
    }

    /// One counted trip.
    public struct CountedTrip: Sendable, Equatable, Identifiable {
        public var id: AlbumistID
        /// When it began: its first photo, else the stored start.
        public var start: Date
        /// The countries visited on it (rule P4-R3), with their first visit on it. Its film ends with them (P4-R13).
        public var countries: [String: Visit]
        /// Countries it only changed planes in (P4-R5), not counted by a tap, sorted.
        public var transfers: [String]
        /// Its towns (P4-R7), and how many of its photos each has.
        public var towns: [Town: Int]
        /// Its best photo in each of its towns that has one (`Cover`).
        public var covers: [Town: Cover] = [:]
        /// Its first and last local day (P17-R1) of all its dated photos.
        public var firstDay: LocalDay
        public var lastDay: LocalDay
        /// Its earliest photo away from home (P4-R10) and that photo's local year.
        public var firstPhoto: Visit
        /// Where it mostly went: the country (or "disputed-<id>") with the most of its photos on the ground away from
        /// home, the town or country name with the most, and a disputed area's name.
        public var mainCountry: String?
        public var mainPlace: String?
        public var areaName: String?
        /// All its photos.
        public var photoCount: Int

        /// Calendar days from the first to the last local day, both included (P17-R5), as `TripGeometry.days`.
        public var days: Int { firstDay.days(to: lastDay) + 1 }
    }

    /// A visited country: its first visit over all counted trips and the trips that visited it, by start.
    public struct Country: Sendable, Equatable {
        public var code: String
        public var firstVisit: Visit
        public var tripIDs: [AlbumistID]
        /// Its photos on the ground on those trips.
        public var photoCount: Int
    }

    /// The counted trips, by start.
    public var trips: [CountedTrip] = []
    /// The visited countries, by first visit.
    public var countries: [Country] = []
    /// Countries some trip only changed planes in, visited on none and not counted by a tap: the map hatches them.
    public var transferCountries: [String] = []
    /// Today's home country: on the passport's data page, never a visited country (P4-R4).
    public var homeCountry: String?
    /// The town with the most photos of all trips (of two as many the first by country and name), and its best photo
    /// on them for a share picture (`TravelAtlas`), if one is a real photo (`Cover`).
    public var favoriteTown: String?
    public var favoriteCover: AssetID?
    public var rules = Rules()

    public init() {}

    /// Every town of the counted trips.
    public var towns: Set<Town> { Set(trips.flatMap(\.towns.keys)) }
    /// The visited countries' codes.
    public var countryCodes: Set<String> { Set(countries.map(\.code)) }
    /// „unterwegs seit“ (P4-R10): the local year of the earliest photo of a counted trip.
    public var sinceYear: Int? { trips.min { $0.firstPhoto.date < $1.firstPhoto.date }?.firstPhoto.year }
    /// The visited countries that are one of the 195 states: what the share of the world counts (P4-R11, T1-F5 a).
    public var stateCount: Int { countries.filter { WorldStates.isState($0.code) }.count }
    /// The continents of the visited countries (P4-R12).
    public var continents: Set<Continent> { Set(countries.compactMap { Continent.forCountryCode($0.code) }) }
    /// The longest trip in days; of two as long the more recent one.
    public var longestTrip: CountedTrip? { trips.max { ($0.days, $0.start) < ($1.days, $1.start) } }

    /// The years with a counted trip, newest first: the local year of its first photo away from home (its `start`), as
    /// „unterwegs seit“ (P4-R10). The atlas offers them.
    public var years: [Int] { Set(trips.map(\.firstPhoto.year)).sorted(by: >) }

    /// The count of one year (the atlas of a year, „Mein Reisejahr“): the counted trips that began in it (`years`), their
    /// countries, towns and favourite.
    public func only(year: Int) -> TravelCount {
        var count = TravelCount()
        count.rules = rules
        count.homeCountry = homeCountry
        count.trips = trips.filter { $0.firstPhoto.year == year }
        count.gatherCountries()
        count.pickFavorite()
        return count
    }

    /// The countries a film of the trip ends with (P4-R13), sorted; none for a trip that is not counted.
    public func countries(ofTrip id: AlbumistID) -> [String] {
        trips.first { $0.id == id }.map { $0.countries.keys.sorted() } ?? []
    }
}

/// What the count is made from: what the analysis stored, nothing else (as `MapInput`).
public struct TravelCountInput: Sendable {
    /// All facts of the library.
    public var facts: [AssetFacts]
    /// The stored trips.
    public var trips: [Trip]
    /// The trips the app suggests as trips (`MapInput.countedTrips(shown:dismissed:)`); nil counts every stored trip.
    public var countedTrips: Set<AlbumistID>?
    public var homeSettings: HomeSettings
    public var detectedHome: DetectedHome?
    /// Countries the user counted with a tap although the trip only changed planes there (P4-R5).
    public var countedTransfers: Set<String>
    public var altitudes: [AssetID: Double]
    /// Dates a photo whose clock is not known, on a trip without any.
    public var deviceTimeZone: TimeZone
    public var now: Date
    public var rules: TravelCount.Rules

    /// Whether `other` counts as this input does with the same facts (the caller compares those): the same trips, trips
    /// counted, homes (and home today), tapped changes of planes, altitudes, clock and rules.
    public func countsAlike(_ other: TravelCountInput) -> Bool {
        trips == other.trips && countedTrips == other.countedTrips && homeSettings == other.homeSettings && detectedHome == other.detectedHome
            && countedTransfers == other.countedTransfers && altitudes == other.altitudes && deviceTimeZone == other.deviceTimeZone
            && rules == other.rules && homeSettings.home(at: now) == other.homeSettings.home(at: other.now)
    }

    public init(facts: [AssetFacts], trips: [Trip], countedTrips: Set<AlbumistID>? = nil, homeSettings: HomeSettings = HomeSettings(),
                detectedHome: DetectedHome? = nil, countedTransfers: Set<String> = [], altitudes: [AssetID: Double] = [:],
                deviceTimeZone: TimeZone = .current, now: Date = Date(), rules: TravelCount.Rules = .init()) {
        self.facts = facts
        self.trips = trips
        self.countedTrips = countedTrips
        self.homeSettings = homeSettings
        self.detectedHome = detectedHome
        self.countedTransfers = countedTransfers
        self.altitudes = altitudes
        self.deviceTimeZone = deviceTimeZone
        self.now = now
        self.rules = rules
    }
}
