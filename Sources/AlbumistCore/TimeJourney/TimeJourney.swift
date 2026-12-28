import Foundation

/// „Deine Zeitreise“ (A195, E30-143): while the first analysis runs, a flight through one's own travel years, oldest first, each
/// year with the photos of its trips. Shown once by itself, later from the settings.
///
/// Nothing here decides about an album or a suggestion. The photos are chosen from what the image recognition stored, and
/// nothing of it leaves the iPhone.
public struct TimeJourney: Hashable, Sendable, Codable {
    /// Ten years at most („Höchstens zehn Halte“): 27 seconds.
    public static let maximumStops = 10
    /// „Unter drei Jahren oder zwölf guten Fotos keine Zeitreise.“
    public static let minimumStops = 3
    public static let minimumPhotos = 12
    /// The one in front and four that pass by.
    public static let photosPerStop = 5

    public struct Photo: Hashable, Sendable, Codable, Identifiable {
        public var id: AssetID
        /// Width by height, as Photos shows it.
        public var aspect: Double

        public init(id: AssetID, aspect: Double) {
            self.id = id
            self.aspect = aspect
        }

        /// Shown in a wide frame („Querfotos im breiten Rahmen“).
        public var isWide: Bool { aspect > 1.02 }
    }

    /// A country, or a region of one's own country, in both languages: the names do not wait for a map later.
    public struct Place: Hashable, Sendable, Codable {
        public var german: String
        public var english: String

        public init(german: String, english: String) {
            self.german = german
            self.english = english
        }

        public func name(_ language: TitleLanguage) -> String { language == .german ? german : english }
    }

    /// One year with a trip.
    public struct Stop: Hashable, Sendable, Codable, Identifiable {
        public var year: Int
        public var places: [Place]
        /// The best one first: it stands in front.
        public var photos: [Photo]

        public init(year: Int, places: [Place], photos: [Photo]) {
            self.year = year
            self.places = places
            self.photos = photos
        }

        public var id: Int { year }

        /// „Dänemark und Island“; more than two are cut short: „Italien, Japan und mehr“.
        public func title(_ language: TitleLanguage) -> String {
            let names = places.map { $0.name(language) }
            guard names.count > 2 else { return Labels(language).list(names) }
            return "\(names[0]), \(names[1]) " + (language == .german ? "und mehr" : "and more")
        }
    }

    /// Oldest first.
    public var stops: [Stop]

    public init(stops: [Stop]) { self.stops = stops }

    /// Enough to be a journey.
    public var isWorthwhile: Bool {
        stops.count >= Self.minimumStops && stops.reduce(0) { $0 + $1.photos.count } >= Self.minimumPhotos
    }

    /// Without the photos that are gone from the library since (a replay from the settings); a year without any left goes too.
    public func keeping(_ there: (AssetID) -> Bool) -> TimeJourney {
        TimeJourney(stops: stops.compactMap { stop in
            var stop = stop
            stop.photos.removeAll { !there($0.id) }
            return stop.photos.isEmpty ? nil : stop
        })
    }
}
