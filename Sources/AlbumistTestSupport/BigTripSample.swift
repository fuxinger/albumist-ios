import Foundation
import AlbumistCore

/// Test data, not a real trip: the big trip of the film review of 4.12.2026 (probe 5; Fuchs 4.12.2026, 20:13: „große
/// Reise mit 30 Orten ausdrücklich erproben“). Three weeks through Tuscany in September 2025, 30 public towns in the
/// trip's order from Florence to Montepulciano. The towns and their places are real and public; each town's height is
/// its centre's, rounded; everything else is made up for the tests: the days, the photos, the favourites among them, how
/// good each town's best photo is (0 ... 1) and how varied its motifs are (0 ... 1), and the busiest day.
/// The Linux tests of the film (`FilmBigTripTests`) and the Mac proof's film (`FilmProofTests.testGrosseReise`) play
/// this trip, so both show the same film.
public enum BigTripSample {
    public struct Place: Hashable, Sendable {
        public let name: String
        public let coordinate: GeoCoordinate
        /// Metres above sea level of the town's centre, rounded (the film's camera looks at the ground there).
        public let height: Double
        /// Made up: the day of the trip (1 ... `days`), the photos, the favourites among them, the best photo's quality
        /// and the motifs' variety.
        public let day: Int
        public let photos: Int
        public let favorites: Int
        public let quality: Double
        public let variety: Double
    }

    /// The trip's name and time, and its days (made up: 6 to 26 September 2025).
    public static let title = "Toskana"
    public static let when = "September 2025"
    public static let days = 21
    /// Made up: the most photos of one day, at Siena.
    public static let busiestDay = 118
    public static let busiestPlace = "Siena"

    /// The 30 places in the trip's order. Siena weighs 1.34 times as much as Florence, the next main place (12.12.2026:
    /// with nine favourites in Florence it was 1.11, a close second, and the film rightly had no high point).
    public static let places: [Place] = [
        Place(name: "Florenz", coordinate: GeoCoordinate(latitude: 43.7696, longitude: 11.2558), height: 50, day: 1,
              photos: 260, favorites: 6, quality: 0.92, variety: 0.9),
        Place(name: "Fiesole", coordinate: GeoCoordinate(latitude: 43.8066, longitude: 11.2915), height: 295, day: 3,
              photos: 24, favorites: 0, quality: 0.7, variety: 0.4),
        Place(name: "Prato", coordinate: GeoCoordinate(latitude: 43.8777, longitude: 11.1022), height: 65, day: 4,
              photos: 9, favorites: 0, quality: 0.5, variety: 0.3),
        Place(name: "Pistoia", coordinate: GeoCoordinate(latitude: 43.9330, longitude: 10.9177), height: 65, day: 4,
              photos: 14, favorites: 0, quality: 0.6, variety: 0.3),
        Place(name: "Lucca", coordinate: GeoCoordinate(latitude: 43.8429, longitude: 10.5027), height: 19, day: 5,
              photos: 48, favorites: 1, quality: 0.75, variety: 0.6),
        Place(name: "Pisa", coordinate: GeoCoordinate(latitude: 43.7228, longitude: 10.4017), height: 4, day: 6,
              photos: 36, favorites: 0, quality: 0.7, variety: 0.5),
        Place(name: "Vinci", coordinate: GeoCoordinate(latitude: 43.7867, longitude: 10.9256), height: 97, day: 7,
              photos: 12, favorites: 0, quality: 0.6, variety: 0.3),
        Place(name: "San Miniato", coordinate: GeoCoordinate(latitude: 43.6797, longitude: 10.8498), height: 140, day: 7,
              photos: 10, favorites: 0, quality: 0.55, variety: 0.3),
        Place(name: "Certaldo", coordinate: GeoCoordinate(latitude: 43.5477, longitude: 11.0411), height: 67, day: 8,
              photos: 15, favorites: 0, quality: 0.6, variety: 0.3),
        Place(name: "Volterra", coordinate: GeoCoordinate(latitude: 43.4022, longitude: 10.8606), height: 531, day: 8,
              photos: 52, favorites: 1, quality: 0.8, variety: 0.6),
        Place(name: "San Gimignano", coordinate: GeoCoordinate(latitude: 43.4677, longitude: 11.0432), height: 324, day: 9,
              photos: 140, favorites: 4, quality: 0.88, variety: 0.8),
        Place(name: "Colle di Val d'Elsa", coordinate: GeoCoordinate(latitude: 43.4229, longitude: 11.1252), height: 141, day: 10,
              photos: 11, favorites: 0, quality: 0.5, variety: 0.3),
        Place(name: "Monteriggioni", coordinate: GeoCoordinate(latitude: 43.3896, longitude: 11.2234), height: 274, day: 10,
              photos: 30, favorites: 0, quality: 0.7, variety: 0.4),
        Place(name: "Castellina in Chianti", coordinate: GeoCoordinate(latitude: 43.4706, longitude: 11.2866), height: 578, day: 11,
              photos: 55, favorites: 2, quality: 0.82, variety: 0.5),
        Place(name: "Radda in Chianti", coordinate: GeoCoordinate(latitude: 43.4869, longitude: 11.3745), height: 530, day: 11,
              photos: 20, favorites: 0, quality: 0.6, variety: 0.4),
        Place(name: "Gaiole in Chianti", coordinate: GeoCoordinate(latitude: 43.4669, longitude: 11.4339), height: 356, day: 12,
              photos: 14, favorites: 0, quality: 0.6, variety: 0.3),
        Place(name: "Siena", coordinate: GeoCoordinate(latitude: 43.3188, longitude: 11.3308), height: 322, day: 12,
              photos: 300, favorites: 12, quality: 0.95, variety: 0.9),
        Place(name: "Asciano", coordinate: GeoCoordinate(latitude: 43.2341, longitude: 11.5612), height: 200, day: 15,
              photos: 58, favorites: 2, quality: 0.85, variety: 0.5),
        Place(name: "Buonconvento", coordinate: GeoCoordinate(latitude: 43.1336, longitude: 11.4836), height: 147, day: 15,
              photos: 9, favorites: 0, quality: 0.5, variety: 0.2),
        Place(name: "Montalcino", coordinate: GeoCoordinate(latitude: 43.0581, longitude: 11.4890), height: 564, day: 16,
              photos: 120, favorites: 3, quality: 0.9, variety: 0.7),
        Place(name: "Sant'Antimo", coordinate: GeoCoordinate(latitude: 43.0004, longitude: 11.5137), height: 300, day: 17,
              photos: 28, favorites: 0, quality: 0.75, variety: 0.4),
        Place(name: "Bagno Vignoni", coordinate: GeoCoordinate(latitude: 43.0283, longitude: 11.6191), height: 306, day: 17,
              photos: 32, favorites: 1, quality: 0.7, variety: 0.4),
        Place(name: "San Quirico d'Orcia", coordinate: GeoCoordinate(latitude: 43.0583, longitude: 11.6047), height: 410, day: 18,
              photos: 62, favorites: 2, quality: 0.86, variety: 0.5),
        Place(name: "Pienza", coordinate: GeoCoordinate(latitude: 43.0767, longitude: 11.6779), height: 491, day: 18,
              photos: 150, favorites: 5, quality: 0.9, variety: 0.8),
        Place(name: "Monticchiello", coordinate: GeoCoordinate(latitude: 43.0700, longitude: 11.7234), height: 539, day: 19,
              photos: 54, favorites: 2, quality: 0.84, variety: 0.5),
        Place(name: "Chianciano Terme", coordinate: GeoCoordinate(latitude: 43.0603, longitude: 11.8295), height: 550, day: 19,
              photos: 8, favorites: 0, quality: 0.5, variety: 0.2),
        Place(name: "Chiusi", coordinate: GeoCoordinate(latitude: 43.0167, longitude: 11.9497), height: 398, day: 20,
              photos: 16, favorites: 0, quality: 0.6, variety: 0.3),
        Place(name: "Castiglione del Lago", coordinate: GeoCoordinate(latitude: 43.1269, longitude: 12.0497), height: 304, day: 20,
              photos: 34, favorites: 0, quality: 0.72, variety: 0.5),
        Place(name: "Cortona", coordinate: GeoCoordinate(latitude: 43.2753, longitude: 11.9853), height: 494, day: 20,
              photos: 46, favorites: 1, quality: 0.78, variety: 0.6),
        Place(name: "Montepulciano", coordinate: GeoCoordinate(latitude: 43.0925, longitude: 11.7808), height: 605, day: 21,
              photos: 130, favorites: 4, quality: 0.9, variety: 0.7),
    ]

    /// All the trip's photos (made up, 1,797).
    public static var photos: Int { places.reduce(0) { $0 + $1.photos } }

    /// The way from place to place through all 30, in whole kilometres.
    public static var kilometers: Int {
        Int((zip(places, places.dropFirst()).reduce(0) { $0 + GeoMath.distance($1.0.coordinate, $1.1.coordinate) } / 1_000).rounded())
    }
}
