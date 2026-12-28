import Foundation

/// Personal travel summary for the shareable atlas card. Numbers only, no photos.
public struct TravelAtlas: Hashable, Sendable {
    public struct TripSummary: Hashable, Sendable {
        public var place: String
        public var countryCode: String
        public var start: Date
        public var days: Int
        public var photoCount: Int
        /// The disputed area the trip mostly went to ("Taiwan"), shown in place of a country
        /// (decision Fuchs 18.11.2026); then `countryCode` is empty.
        public var areaName: String? = nil
        /// The trip itself, so a tile of the atlas can open it on the map (A69, Fuchs 30.11.2026).
        public var tripID: AlbumistID?

        public init(place: String, countryCode: String, start: Date, days: Int, photoCount: Int, areaName: String? = nil,
                    tripID: AlbumistID? = nil) {
            self.place = place
            self.countryCode = countryCode
            self.start = start
            self.days = days
            self.photoCount = photoCount
            self.areaName = areaName
            self.tripID = tripID
        }
    }

    /// ISO codes of the visited countries (`TravelCount`).
    public var countryCodes: Set<String> = []
    public var cityCount = 0
    public var tripCount = 0
    /// Nothing travelled yet: the start page says the map fills with the first trip. Trips in the home country alone count
    /// (P4-R4): they have towns and no country (second check 22.12.2026, M11).
    public var isEmpty: Bool { tripCount == 0 && countryCodes.isEmpty }
    public var sinceYear: Int?
    public var longestTripDays: Int?
    /// The longest trip itself, so the atlas can say where it went (Fuchs 15.11.: "Bei der
    /// längsten Reise wäre gerne das Land angezeigt"). The more recent one wins a tie.
    public var longestTrip: TripSummary? {
        trips.max { ($0.days, $0.start) < ($1.days, $1.start) }
    }
    /// Most photographed town outside the home area (by trip photos), if any.
    public var favoriteTripCity: String?
    /// A good photo from the favorite destination for the share image: a real photo the image
    /// analysis has looked at (no screenshot, document, card, video or photo not analysed yet;
    /// `PreviewRank.photo`: the image leaves the device), favorites first, then the largest
    /// one. `nil` when there is none: the image is then shared without a photo.
    public var favoriteTripCover: AssetID?
    /// First photo per country, for the "countries light up in order" animation.
    public var firstVisits: [String: Date] = [:]
    /// All trips, oldest first (main town or country of each trip).
    public var trips: [TripSummary] = []
    /// The first trip: where "unterwegs seit" leads on the map (A69).
    public var firstTrip: TripSummary? { trips.first }
    /// Set when the atlas covers one calendar year only ("Mein Reisejahr 2025").
    public var year: Int?
    /// In a year atlas: countries visited for the very first time in that year.
    public var newCountryCodes: Set<String> = []

    /// How many of `countryCodes` are one of the 195 states (193 UN members, the Vatican, Palestine); nil counts them
    /// all. Set by the one count (`TravelAtlas(count:year:)` in AlbumistMap, A159 point 4, rule P4-R11 with T1-F5 a):
    /// an area with its own code (Hong Kong, Puerto Rico, Greenland) is a country of the atlas but no state.
    public var stateCount: Int?

    public var continents: Set<Continent> { Set(countryCodes.compactMap(Continent.forCountryCode)) }

    /// Emoji flag for an ISO 3166-1 alpha-2 code ("IT" → 🇮🇹).
    public static func flag(_ code: String) -> String {
        let base: UInt32 = 0x1F1E6 - 65
        let scalars = code.uppercased().prefix(2).unicodeScalars.compactMap { Unicode.Scalar(base + $0.value) }
        guard scalars.count == 2 else { return "" }
        return String(String.UnicodeScalarView(scalars))
    }

    public init() {}

    static let disputedPrefix = "disputed-"
    static func isDisputed(_ key: String) -> Bool { key.hasPrefix(disputedPrefix) }

    /// A place's country code, or "disputed-<id>" in a disputed area (no code there).
    static func countryKey(of place: PlaceComponents) -> String? {
        place.isoCountryCode ?? place.disputedArea.map { disputedPrefix + $0 }
    }
}
