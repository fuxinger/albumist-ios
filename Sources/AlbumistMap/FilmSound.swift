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
    case cabin, car1, car2, car3, car4, car5
    // Places.
    case wind, garden, songbirds, park, summerHills, cicadas, crickets, leaves, waves, gulls, brook, waterfall, square, evening
    case villageBell, cityBells

    /// One that goes on under a scene; the others sound once.
    public var isBed: Bool {
        switch self {
        case .cabin, .wind, .garden, .songbirds, .park, .summerHills, .cicadas, .crickets, .leaves, .waves, .gulls, .brook, .waterfall, .square,
             .evening, .cityBells: true
        default: false
        }
    }

    /// How loud every file is made (dB of full scale).
    public static let level = -26.0

    /// A bed goes round without a seam: any stretch of exactly `loop` seconds of its file does, and the file is `margin` longer at either end,
    /// so that it makes no difference by how much the decoder shifts it.
    public static let loop = 20.0, margin = 0.1

    /// The file's name in the app.
    public var file: String { "film-\(rawValue)" }
    public static let fileKind = "m4a"
}
