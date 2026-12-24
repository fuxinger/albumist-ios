import Foundation
import AlbumistCore

/// What a stop's photos show, as far as it can be heard: from what the image analysis saw in them (`PhotoPair.Look.keywords`).
public enum FilmMotif: String, CaseIterable, Codable, Hashable, Sendable {
    case sea, brook, waterfall, forest, green, heights, snow, desert, city, church

    /// The image labels that stand for it (`SearchLexicon`). Only what is outdoors and
    /// can be heard: a lake and a wide river are silent.
    var labels: Set<String> {
        switch self {
        case .sea: ["ocean", "beach", "shore"]
        case .brook: ["creek"]
        case .waterfall: ["waterfall"]
        case .forest: ["forest", "jungle"]
        case .green: ["garden", "park", "vineyard", "farm", "grass", "hill", "sunflower", "tree"]
        case .heights: ["mountain", "glacier", "cliff", "canyon", "volcano"]
        case .snow: ["snow", "skiing", "blizzard", "iceberg"]
        case .desert: ["desert", "sand_dune"]
        case .city: ["cityscape", "street", "alley", "crosswalk", "skyscraper", "storefront"]
        case .church: ["church_exterior", "belltower"]
        }
    }

    /// The share of `looks` that show each motif; a photo the analysis has not looked at counts for none.
    static func shares(of looks: [PhotoPair.Look?]) -> [FilmMotif: Double] {
        guard !looks.isEmpty else { return [:] }
        var shares: [FilmMotif: Double] = [:]
        for motif in allCases {
            let seen = looks.count { $0.map { !motif.labels.isDisjoint(with: $0.keywords) } ?? false }
            // One photo among many may be a mistake of the analysis: a wrong sound is worse than none.
            if seen >= min(2, (looks.count + 3) / 4), seen > 0 { shares[motif] = Double(seen) / Double(looks.count) }
        }
        return shares
    }
}

/// What is known of a place when its sound is chosen. Worked out on the iPhone, only while the film is prepared, never stored.
public struct FilmSoundScene: Hashable, Sendable {
    public var coordinate: GeoCoordinate
    /// Metres above the sea, as far as the photos tell.
    public var altitude: Double?
    /// When its photo was taken; nil: unknown.
    public var taken: Date?
    public var motifs: [FilmMotif: Double]

    public init(coordinate: GeoCoordinate, altitude: Double? = nil, taken: Date? = nil, motifs: [FilmMotif: Double] = [:]) {
        self.coordinate = coordinate
        self.altitude = altitude
        self.taken = taken
        self.motifs = motifs
    }

    public init(coordinate: GeoCoordinate, altitude: Double? = nil, taken: Date? = nil, looks: [PhotoPair.Look?]) {
        self.init(coordinate: coordinate, altitude: altitude, taken: taken, motifs: FilmMotif.shares(of: looks))
    }

    /// A motif counts from this share of the photos on.
    static let least = 0.12

    func shows(_ motif: FilmMotif) -> Bool { motifs[motif, default: 0] >= Self.least }

    // MARK: Where and when

    var sun: Double? { taken.map { FilmSolar.position(at: coordinate, taken: $0).elevation } }

    /// The hour by the sun (0 ..< 24, 12: noon), not the clock's: whether bells ring needs no time zone.
    var hour: Double? {
        taken.map { moment in
            let day = moment.timeIntervalSince1970 / 3_600 + coordinate.longitude / 15
            return day - (day / 24).rounded(.down) * 24
        }
    }

    /// The month (1 ... 12), on the southern half turned by six: 7 is always the height of summer.
    var season: Int? {
        taken.map { moment in
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? calendar.timeZone
            let month = calendar.component(.month, from: moment)
            return coordinate.latitude < 0 ? (month + 5) % 12 + 1 : month
        }
    }

    func isInside(_ latitudes: ClosedRange<Double>, _ longitudes: ClosedRange<Double>) -> Bool {
        latitudes.contains(coordinate.latitude) && longitudes.contains(coordinate.longitude)
    }

    var isEurope: Bool { isInside(35...71, -25...40) && !isInside(35...42, 26...40) }
    var isMediterranean: Bool { isInside(35...44.5, -10...36) }
    /// Where church bells ring: Europe, the Americas, Australia and New Zealand.
    var hasChurchBells: Bool { isEurope || isInside(-56...60, -130...(-34)) || isInside(-48...(-10), 112...179) }
}

/// What is heard at a place: one or two beds and at most one sound that comes once.
public struct FilmAtmosphere: Hashable, Sendable {
    public struct Bed: Hashable, Sendable {
        public var sound: FilmSound
        /// dB, as in the draft.
        public var level: Double
    }

    public var beds: [Bed]
    public var accent: Bed?
    /// Nothing typical is known: only soft air, which is wrong nowhere outdoors.
    public var isNeutral = false

    static let neutral = FilmAtmosphere(beds: [Bed(sound: .wind, level: -40)], isNeutral: true)

    /// The sound of `scene`. Time of day, season and the part of the world must all allow it; what is unknown allows nothing that depends on it.
    /// `bells`: whether church bells may ring here (not at two stops in a row).
    public init(_ scene: FilmSoundScene, bells: Bool = true) {
        let day = scene.sun.map { $0 > 6 } ?? false, evening = scene.sun.map { $0 < -3 } ?? false
        var beds = Self.water(scene, day: day)
        if beds.isEmpty, scene.shows(.city), scene.sun != nil {
            // People on a square by day, a quiet town in the evening; at an unknown hour neither.
            beds.append(evening ? Bed(sound: .evening, level: -33) : Bed(sound: .square, level: -32))
        }
        if beds.count < 2, let life = Self.life(scene, day: day, evening: evening) { beds.append(life) }
        if beds.isEmpty, scene.shows(.forest) { beds.append(Bed(sound: .leaves, level: -36)) }
        if beds.count < 2, scene.shows(.heights) || scene.shows(.snow) || scene.shows(.desert) || scene.altitude ?? 0 > 1_200 {
            beds.append(Bed(sound: .wind, level: -34))
        }
        accent = bells ? Self.bell(scene) : nil
        if beds.isEmpty, accent == nil {
            self = .neutral
        } else {
            self.beds = beds.isEmpty ? Self.neutral.beds : beds
        }
    }

    private static func water(_ scene: FilmSoundScene, day: Bool) -> [Bed] {
        if scene.shows(.waterfall) { return [Bed(sound: .waterfall, level: -33)] }
        if scene.shows(.sea) {
            let gulls = day && abs(scene.coordinate.latitude) > 25 ? [Bed(sound: .gulls, level: -34)] : []
            return [Bed(sound: .waves, level: -32)] + gulls
        }
        return scene.shows(.brook) && !scene.shows(.city) ? [Bed(sound: .brook, level: -36)] : []
    }

    init(beds: [Bed], accent: Bed? = nil, isNeutral: Bool = false) {
        self.beds = beds
        self.accent = accent
        self.isNeutral = isNeutral
    }

    /// What sings or chirps there at that hour: insects and birds of the wrong country or season are the wrong sound a listener notices first.
    private static func life(_ scene: FilmSoundScene, day: Bool, evening: Bool) -> Bed? {
        guard let season = scene.season, let sun = scene.sun, !scene.shows(.snow), !scene.shows(.desert) else { return nil }
        let low = scene.altitude ?? 0 < 900, latitude = abs(scene.coordinate.latitude)
        let outdoors = scene.shows(.green) || scene.shows(.forest) || scene.shows(.sea)
        if scene.isMediterranean, low, (6...9).contains(season), sun > 10, outdoors, !scene.shows(.city) { return Bed(sound: .cicadas, level: -37) }
        if evening, low, latitude < 50, latitude < 23.5 || (6...9).contains(season), !scene.shows(.city) { return Bed(sound: .crickets, level: -37) }
        guard scene.isEurope, day, !scene.shows(.sea) else { return nil }
        // Swifts are only here from May to early August.
        if (5...7).contains(season), scene.shows(.city) || scene.shows(.church), latitude < 50 { return Bed(sound: .summerHills, level: -36) }
        if (3...9).contains(season), outdoors { return Bed(sound: scene.shows(.city) ? .park : .songbirds, level: -37) }
        return nil
    }

    private static func bell(_ scene: FilmSoundScene) -> Bed? {
        guard scene.shows(.church), scene.hasChurchBells, let hour = scene.hour, (8...21).contains(hour) else { return nil }
        return scene.shows(.city) ? Bed(sound: .cityBells, level: -31) : Bed(sound: .villageBell, level: -26)
    }

    /// The end of the film, whatever the hour of the last photo was: the evening at the last place.
    public static func evening(_ scene: FilmSoundScene) -> FilmAtmosphere {
        let low = scene.altitude ?? 0 < 900, latitude = abs(scene.coordinate.latitude)
        let cold = scene.shows(.snow) || scene.shows(.desert)
        if let season = scene.season, low, !cold, latitude < 23.5 || (latitude < 50 && (6...9).contains(season)) {
            return FilmAtmosphere(beds: [Bed(sound: .crickets, level: -39)])
        }
        if scene.shows(.sea) { return FilmAtmosphere(beds: [Bed(sound: .waves, level: -38)]) }
        if scene.shows(.city) { return FilmAtmosphere(beds: [Bed(sound: .evening, level: -40)]) }
        return FilmAtmosphere(beds: [Bed(sound: .wind, level: -40)], isNeutral: true)
    }
}
