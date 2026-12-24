import Foundation

/// The recordings the trip film's sound is made of (E30-146): real ones, bundled with the app, short and few. The album, the paper country and
/// the photos always sound the same; the places take one that fits (`FilmAtmosphere`), or none („lieber nichts als ein falscher Klang“).
///
/// Every file is cut, filtered and set to the same loudness beforehand: a stroke's loudest 40 ms at `FilmSound.level`, a bed's middle loudness
/// there too. So the levels in this code are those of the accepted draft (`5-ganzer-film-mit-geraeuschen.mp4`).
public enum FilmSound: String, CaseIterable, Codable, Hashable, Sendable {
    // The travel album: a hand on its cover, the cover, a leaf that is taken and turned, the cover going back.
    case hand, coverOpens, coverLies, rustle1, rustle2, rustle3, page1, page2, page3, coverCloses, coverShuts
    // The country that rises out of the page.
    case rumble, debris, creak, pop1, pop2, letter
    // A photo laid on the map; sheets thrown into the air; doves that fly off with them; air going past.
    case card1, card2, card3, card4, papers1, papers2, papers3, wings, doves, whoosh, flutter
    // On the way.
    case cabin, car1, car2, car3, car4, car5, moped
    // Places.
    case wind, garden, songbirds, park, summerHills, cicadas, crickets, leaves, waves, gulls, brook, waterfall, square, street, evening
    case villageBell, cityBells

    /// One that goes on under a scene; the others sound once.
    public var isBed: Bool {
        switch self {
        case .cabin, .wind, .garden, .songbirds, .park, .summerHills, .cicadas, .crickets, .leaves, .waves, .gulls, .brook, .waterfall, .square,
             .street, .evening, .cityBells: true
        default: false
        }
    }

    /// How loud every file is made (dB of full scale).
    public static let level = -26.0

    /// The file in the app, without its folder.
    public var file: String { "\(rawValue).m4a" }

    /// How a recording may be used.
    public enum Licence: String, Codable, Hashable, Sendable {
        /// Creative Commons Zero: free, nobody has to be named.
        case zero = "CC0 1.0"
        /// Creative Commons Attribution: free, its author has to be named (`FilmSoundCredits`).
        case attribution3 = "CC BY 3.0"
        case attribution4 = "CC BY 4.0"

        public var asksForName: Bool { self != .zero }
        public var address: String {
            switch self {
            case .zero: "https://creativecommons.org/publicdomain/zero/1.0/"
            case .attribution3: "https://creativecommons.org/licenses/by/3.0/"
            case .attribution4: "https://creativecommons.org/licenses/by/4.0/"
            }
        }
    }

    /// Where a file comes from: a recording on freesound.org.
    public struct Recording: Hashable, Sendable {
        public let number: Int
        public let title: String
        public let author: String
        public let licence: Licence

        public var address: String { "https://freesound.org/s/\(number)/" }
    }
}
