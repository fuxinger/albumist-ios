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
///   `FlightJudgement`; a picture loaded again is no second one, `SameShot`, BEFUNDE Z778), unless it is the home country
///   (today's, or the one of the home the user had then, T1-F2 b) or the trip only changed planes there
///   (`TripReading.isTransfer`: every stay there at one airport for less than a day, between two flights):
///   such a country is hatched, and a tap counts it (`countedTransfers`). The visited countries
///   are those of the trips, together.
/// - A town counts with as many photos on one trip, from the same photos (in the home country too); a disputed area is
///   no country, its towns count.
/// - The days are the local days where the photos were taken (rule P17-R1), as the map counts them
///   (`TripGeometry.days`).
/// - A photo the user took out of a trip („Aus Vorschlag entfernen“, `TravelCountInput.takenOut`) is none of its photos any more:
///   not counted, no day of it, no picture; a trip without any other photo to draw does not count. A country or a town of which none
///   is left goes too, and comes back with the first one put back (Fuchs 28.12.2026, E30-168; sortly-review/z599/SOLLWERTE.md). As
///   long as one is left, all of them tell whether it was a visit, or only a change of planes: two photos of thirty are one.
/// - Any other country with a photo on the ground is not counted in silence: with fewer photos than that, on no trip, only next to an
///   airport, or only from the water off its coast, the passport shows it pale and asks („Warst du hier?“, `OpenCountry`; Fuchs
///   28.12.2026, E30-173, E30-174). One tap counts it like any other, on every screen (`countedTransfers`), and its photos on no trip
///   stay counted beside a later trip there (BEFUNDE Z790); a no takes the question away (`declined`). It makes no trip, and a country
///   goes with its last photo here too.
public struct TravelCount: Sendable, Equatable {
    /// Fuchs' answers to the open questions of the rule (sortly-review/a159-sollwerte/OFFENE-FRAGEN.md). Until he
    /// answers, the recommendations: one place in the code each.
    public struct Rules: Sendable, Equatable {
        /// T1-F3 b: the photos on one trip a country and a town need.
        public var minimumPhotos = 3
        /// T1-F8 a (P4-R5 U3, „ohne Übernachtung“): a stay at an airport shorter than this can be a change of planes.
        public var transferSeconds = AirportStay.seconds
        /// How near an airport a photo is taken there (`Airports.radiusMeters`; P4-R5 U1).
        public var airportMeters = Airports.radiusMeters
        /// The same for a trip that was nowhere else, and how long it lasted at most (E30-106 rule 5, `AirportStay`).
        public var aloneMeters = AirportStay.aloneMeters
        public var aloneSeconds = AirportStay.aloneSeconds
        /// P4-R5 U2 (A15; DEC Z167, E30-50: „an denselben Ort (5 km)“): no two photos of a change of planes farther apart.
        public var onePlaceMeters = AirportStay.onePlaceMeters
        /// P4-R5 S2 (A11; DEC Z67: „über Land 250 km/h“): the fastest way by land. Quicker than that between a stay and the
        /// photo next to it, the way was flown.
        public var landMetersPerSecond = 250_000.0 / 3_600
        /// P4-R5 S3 (A12; DEC Z67: „Flugzeug 900 km/h plus 30 Minuten, über Land 250 km/h“): from this far from home on, a
        /// flight is quicker than the fastest way by land (2250/13 km), so the way from or to home was flown.
        public var homeFlightMeters = AirportStay.homeFlightMeters
        /// P4-R5 S4 (A13; DEC Z67 „über 300 km“): farther than this from the photo next to a stay, the way was flown, even
        /// with a night between them, unless a ship could have gone it (`shipMetersPerSecond`).
        public var flightMeters = 300_000.0
        /// BEFUNDE Z600: the fastest cruise, 50 km/h (27 knots). A day ashore in a port next to its airport (George Town, Cozumel)
        /// is a visit however far the next port is (E30-110 rule 3), but a few hours at the airport itself (`aloneMeters`,
        /// `aloneSeconds`) stay a change of planes though the next photo comes days later.
        public var shipMetersPerSecond = 50_000.0 / 3_600
        /// T1-F11 (P4-R5 U4, „zwischen zwei Flügen“): both ways to and from a change of planes were flown (a: the reading
        /// of Fuchs' „reines Umsteigen“, E30-92 note of 17.12.2026); false: one is enough (b).
        public var flightOnBothSides = true
        /// Where the airports are: those of `Airports` when nil. Tests that say of each photo whether it was taken at an
        /// airport (the reference's „Flughafen ja“) give the places of those photos.
        public var airports: [GeoCoordinate]?

        public init() {}

        /// Whether a photo at `coordinate` was taken at an airport (P4-R5 U1): within `airportMeters` of one, on a trip
        /// that was nowhere else (`alone`) within `aloneMeters`.
        func isAtAirport(_ coordinate: GeoCoordinate, alone: Bool) -> Bool {
            let meters = alone ? aloneMeters : airportMeters
            guard let airports else { return Airports.airport(at: coordinate, within: meters) != nil }
            return airports.contains { GeoMath.distance(coordinate, $0) <= meters }
        }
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
        /// Of `countries`, those it only changed planes in too: a tap counts them (`countedTransfers`), and the passport says
        /// so on their page (E30-109).
        public var countedTransfers: Set<String> = []
        /// The local days (P17-R1) in each of `countries`, for the month of the passport's stamp and the days there (E30-109): those of its
        /// photos on the ground, and the days without any photo of the trip between two of them. A day with photos only elsewhere parts them:
        /// Paris, Rome and Paris again are not three days in France.
        public var countryDays: [String: Set<LocalDay>] = [:]
        /// The countries it has a photo of and that do not count for it (`OpenCountry`).
        public var few: [String: Few] = [:]
        /// Those of `countries` that count on it only because the user says so.
        public var tapped: Set<String> = []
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
        /// All its photos, but those the user took out of it.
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

    /// What a trip has of a country that does not count for it.
    public struct Few: Sendable, Equatable {
        public var visit: Visit
        /// The day of the first.
        public var firstDay: LocalDay
        /// None of the photos was taken ashore.
        public var isOffshore = false
        /// It only changed planes there, also with one or two photos of it, which are too few for `transfers`.
        public var isTransfer = false
    }

    /// Why the passport asks.
    public enum OpenReason: Sendable, Equatable {
        /// Every trip there only changed planes: „ein Umstieg steht als ‚Umstieg‘ da“ (E30-173), however few photos there are (Z793).
        case planes
        /// Fewer photos than a visit needs, or none on a trip.
        case few
        /// Its photos were taken off its coast, none ashore.
        case water
    }

    /// A country with a photo of it that does not count: the passport asks the user (E30-173, E30-174).
    public struct OpenCountry: Sendable, Equatable, Identifiable {
        public var code: String
        public var reason: OpenReason
        /// Its first photo there, and how many there are.
        public var first: Visit
        public var firstDay: LocalDay
        /// The trips with these photos, by start; none for photos on no trip.
        public var tripIDs: [AlbumistID]
        /// The user said no.
        public var isDeclined = false

        public var id: String { code }
    }

    /// Photos of a country on no counted trip (`TravelCountInput`): what the passport asks about, and what a yes counts.
    struct Loose: Sendable, Equatable {
        /// By the local year of the photos, never empty: a year shows its own (`only(year:)`).
        var parts: [Int: LooseYear]
        /// The user counts the country.
        var isCounted: Bool

        /// The first of all, with how many there are.
        var visit: Visit {
            var first = parts.values.map(\.visit).min { $0.date < $1.date } ?? Visit(date: .distantPast, year: 1, photos: 0)
            first.photos = parts.values.reduce(0) { $0 + $1.visit.photos }
            return first
        }
        var days: Set<LocalDay> { parts.values.reduce(into: []) { $0.formUnion($1.days) } }
        /// None of them was taken ashore.
        var isOffshore: Bool { parts.values.allSatisfy(\.isOffshore) }
    }

    /// Those of one local year.
    struct LooseYear: Sendable, Equatable {
        var visit: Visit
        var days: Set<LocalDay>
        var isOffshore: Bool
    }

    /// The counted trips, by start.
    public var trips: [CountedTrip] = []
    /// The visited countries, by first visit.
    public var countries: [Country] = []
    /// Countries some trip only changed planes in, visited on none and not counted by a tap: the map hatches them.
    public var transferCountries: [String] = []
    /// Every country with a photo of it that does not count, by its first photo; also those the user said no to.
    public var openCountries: [OpenCountry] = []
    /// By country, the photos on no counted trip.
    var loose: [String: Loose] = [:]
    /// By country, the photos taken off its coast (`TravelCountInput.offshore`): no place of theirs names it.
    public var offshore: [String: Set<AssetID>] = [:]
    /// The countries the user said no to.
    var declined: Set<String> = []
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
    /// The country counts, wholly or in part, because the user said yes to „Warst du hier?“: that can be taken back.
    public func countsByAnswer(_ country: String) -> Bool {
        loose[country]?.isCounted == true || trips.contains { $0.tapped.contains(country) }
    }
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
        count.loose = loose.compactMapValues { there in there.parts[year].map { Loose(parts: [year: $0], isCounted: there.isCounted) } }
        count.declined = declined
        count.offshore = offshore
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
    /// Countries the user counted with a tap although the trip only changed planes there (P4-R5), or although there are too few photos of
    /// them (E30-173).
    public var countedTransfers: Set<String>
    /// Countries the user said no to („Warst du hier?“).
    public var declinedCountries: Set<String>
    /// The country off whose coast a photo was taken that lies in none (`OfflineWorldMap.countryOffshore`, E30-174).
    public var offshore: [AssetID: String]
    /// The photos the user took out of each trip („Aus Vorschlag entfernen“; a trip's suggestion has its id).
    public var takenOut: [AlbumistID: Set<AssetID>]
    public var altitudes: [AssetID: Double]
    /// Dates a photo whose clock is not known, on a trip without any.
    public var deviceTimeZone: TimeZone
    public var now: Date
    public var rules: TravelCount.Rules

    /// Whether `other` counts as this input does with the same facts (the caller compares those): the same trips, trips
    /// counted, homes (and home today), tapped changes of planes, photos taken out, altitudes, clock and rules.
    public func countsAlike(_ other: TravelCountInput) -> Bool {
        trips == other.trips && countedTrips == other.countedTrips && homeSettings == other.homeSettings && detectedHome == other.detectedHome
            && countedTransfers == other.countedTransfers && declinedCountries == other.declinedCountries && offshore == other.offshore
            && takenOut == other.takenOut && altitudes == other.altitudes
            && deviceTimeZone == other.deviceTimeZone && rules == other.rules && homeSettings.home(at: now) == other.homeSettings.home(at: other.now)
    }

    public init(facts: [AssetFacts], trips: [Trip], countedTrips: Set<AlbumistID>? = nil, homeSettings: HomeSettings = HomeSettings(),
                detectedHome: DetectedHome? = nil, countedTransfers: Set<String> = [], takenOut: [AlbumistID: Set<AssetID>] = [:],
                altitudes: [AssetID: Double] = [:],
                deviceTimeZone: TimeZone = .current, now: Date = Date(), rules: TravelCount.Rules = .init(),
                declinedCountries: Set<String> = [], offshore: [AssetID: String] = [:]) {
        self.facts = facts
        self.trips = trips
        self.countedTrips = countedTrips
        self.homeSettings = homeSettings
        self.detectedHome = detectedHome
        self.countedTransfers = countedTransfers
        self.takenOut = takenOut
        self.altitudes = altitudes
        self.deviceTimeZone = deviceTimeZone
        self.now = now
        self.rules = rules
        self.declinedCountries = declinedCountries
        self.offshore = offshore
    }
}
