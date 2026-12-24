import Foundation

extension FilmSound {
    /// How a recording may be used.
    public enum Licence: String, Codable, Hashable, Sendable {
        /// Creative Commons Zero: free, nobody has to be named.
        case zero = "CC0 1.0"
        /// Creative Commons Attribution: free, its author has to be named, and that it was changed (`FilmSoundCredits`).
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

    /// Where a file comes from: a recording on freesound.org. Each one's licence was read on its own page on 24.12.2026.
    public struct Recording: Hashable, Sendable {
        public let number: Int
        public let title: String
        public let author: String
        public let licence: Licence

        init(_ number: Int, _ title: String, by author: String, _ licence: Licence = .zero) {
            (self.number, self.title, self.author, self.licence) = (number, title, author, licence)
        }

        public var address: String { "https://freesound.org/s/\(number)/" }
    }

    public var recording: Recording {
        switch self {
        case .hand: Recording(403_611, "Human_Stroke_Skin-to-Book", by: "LamaMakesMusic")
        case .coverOpens, .coverLies, .page1, .page2, .page3, .coverCloses, .coverShuts, .creak:
            Recording(178_224, "sound from opening and closing a book", by: "jantov", .attribution3)
        case .rustle1, .rustle2, .rustle3: Recording(574_160, "Turning Book Pages", by: "MWsfx")
        case .rumble: Recording(321_812, "Cinematic Deep Bass Rumble", by: "mmasonghi")
        case .debris: Recording(569_746, "Gravel Stone Dirt Debris Falling Small 1 13", by: "Sheyvan")
        case .pop1: Recording(442_858, "Page Flip", by: "qubodup")
        case .pop2: Recording(614_079, "Page Turn 1", by: "mateusboga")
        case .letter: Recording(614_082, "Closing a book", by: "mateusboga")
        case .card1, .card2, .card3, .card4: Recording(119_110, "Turning pages; one by one_1-2", by: "domrodrig")
        case .papers1, .papers2, .papers3: Recording(418_634, "throwing a pile of paper series", by: "Mikes-MultiMedia")
        case .wings: Recording(231_270, "(suddenly) flying pigeons in Istanbul", by: "radiofm")
        case .doves: Recording(574_656, "Wing flaps doves fly away NOTL 181225", by: "TRP")
        case .whoosh, .flutter: Recording(475_872, "ESE - WHOOSH - CALM - Dynamic Transition B", by: "EpicSoundEffects")
        case .cabin, .car1, .car2, .car3, .car4, .car5, .wind, .garden, .songbirds, .park, .summerHills, .cicadas, .crickets, .leaves, .waves,
             .gulls, .brook, .waterfall, .square, .evening, .villageBell, .cityBells: placeRecording
        }
    }

    private var placeRecording: Recording {
        switch self {
        case .car1, .car2, .car3, .car4, .car5: Recording(577_092, "Cars passing, PEI, 2011", by: "TRP")
        case .wind: Recording(537_549, "Wind_Light_2", by: "SoundAppProject")
        case .garden: Recording(475_971, "Garden birdsong with Curlew", by: "mossie55")
        case .songbirds: Recording(37_286, "Birdsong in Tuscany", by: "evernaut", .attribution4)
        case .park: Recording(510_066, "Singing Birds [Florence, Italy, 2020-02-12]", by: "GirlWithSoundRecorder")
        case .summerHills: Recording(81_796, "Silencyo_CC_Wind Mistral_Strong_Dry grass_swifts", by: "silencyo")
        case .cicadas: Recording(322_616, "Cicada2", by: "burkay")
        case .crickets: Recording(265_539, "Night crickets @ Almargem", by: "Refrain")
        case .leaves: Recording(534_487, "september forest wind", by: "Vital_Sounds")
        case .waves: Recording(341_574, "beach waves binaural", by: "jakobhandersen")
        case .gulls: Recording(202_996, "Seagulls", by: "sinewave1kHz")
        case .brook: Recording(197_023, "small stream forest", by: "Yuval")
        case .waterfall: Recording(442_479, "Big waterfall from stone bridge", by: "BonnyOrbit")
        case .square: Recording(237_137, "Ambience Rome Piazza di Spagna fountain", by: "GiovanniProvenzale", .attribution4)
        case .evening: Recording(384_353, "Cologne City Center Ambience 1 (Surround)", by: "Pfannkuchn")
        case .villageBell: Recording(321_627, "sigle bell", by: "extrafonia")
        case .cityBells: Recording(57_177, "sorana bells_0845sunmass", by: "dADDoiT")
        default: Recording(434_151, "amb, int, driving, minivan, accelerate, drive, decelerate, quad (L,R,Ls,Rs)", by: "drewhalasz")
        }
    }
}

/// Who has to be named for the film's sound: shown in the settings under „Über“, word for word as their licences ask for it.
public enum FilmSoundCredits {
    /// The music: the author's own wording (joshwoodward.com/faq), and that it was cut.
    public static let music = "Music - \u{201C}\(FilmTune.title)\u{201D} by \(FilmTune.author), \(FilmTune.licence.rawValue), shortened and cut to the film. "
        + "Free download: \(FilmTune.address)/"

    /// Where the licences of those named stand.
    public static var licences: String {
        [FilmSound.Licence.attribution3, .attribution4].map { "\($0.rawValue): \($0.address)" }.joined(separator: "\n")
    }

    /// The recordings whose authors ask to be named, each once.
    public static var named: [FilmSound.Recording] { recordings.filter(\.licence.asksForName) }
    /// The others, given to everybody (CC0): their authors are thanked.
    public static var free: [FilmSound.Recording] { recordings.filter { !$0.licence.asksForName } }

    /// Every recording the app carries, in the order the film uses them.
    static var recordings: [FilmSound.Recording] {
        FilmSound.allCases.map(\.recording).reduce(into: []) { found, one in if !found.contains(one) { found.append(one) } }
    }

    public static func line(_ one: FilmSound.Recording) -> String {
        "\u{201C}\(one.title)\u{201D} by \(one.author), \(one.licence.rawValue), shortened and filtered. \(one.address)"
    }
}
