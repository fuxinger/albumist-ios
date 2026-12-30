#if ALBUMIST_OWNER
import Foundation

/// The report of the big self-test in Fuchs' own builds (A226, A228; Fuchs 27.12.2026: „Und ja zur mediathwk“, „der Knopf kann doch
/// sicher auch selbst auslesen und eine Diagnose senden“, „Theoretisch kannst du auf meinen Selbsttests alles einbauen was nötig ist um
/// jede Kleinigkeit durchzutesten“; E30-161, E30-162, E30-164). It holds what the checks found, the diagnostic report and one line for
/// each photo with its time, its place and its kind, so that his library can be worked out again on Linux.
///
/// Never in it: a picture, recognised text, a person, a file name, the name of an album or a trip, a name the user gave (a place
/// called "Oma"), an identifier of Photos. Photos and suggestions are numbers. `OwnerReportTests` plants each of them and looks for it.
/// It leaves the iPhone only encrypted (`OwnerEnvelope`).
struct OwnerReport: Codable, Equatable {
    static let schema = "albumist-owner-report/1"

    var schema = Self.schema
    var made: Date
    var app: App
    var library: Library
    var decisions: Decisions
    var shown: Shown
    var checks: [CheckResult]
    /// Every country there are photos of, and the borders near some of them (`OwnerCountries`).
    var countries: [Country] = []
    var borders: [Border] = []
    var waters: [Water] = []
    /// How the trips' films played on this iPhone (`OwnerFilm`); nil: none did.
    var films: [Film]?
    /// How the pages of the app opened on this iPhone (`OwnerScreen`); nil: none was.
    var screens: [Screen]?
    /// The covers and film photos with something wrong (`OwnerPicture`); nil: none was looked at, or none is wrong.
    var pictures: [Picture]?
    var diagnosis: [String]

    struct App: Codable, Equatable {
        var version: String
        var commit: String
        var device: String
        var system: String
        var language: String
    }

    /// The exchange format `a137-library/1` (research `kampagnen/linux/referenz-v1/FORMAT.md`) as `WorldExportTests` reads it, with a few
    /// fields more, which that reader leaves out: `accuracy`, `clock`, `also`, `burst`.
    struct Library: Codable, Equatable {
        var schema = "a137-library/1"
        var assets: [Photo]
        var settings: Settings
    }

    struct Photo: Codable, Equatable {
        /// Its number in the order of time, "f1" the oldest: never the identifier of Photos.
        var id: String
        /// `photo`, `video` or `other`.
        var kind: String
        /// `screenshot`, `live`, `screen_recording`: those the reader knows.
        var subtypes: [String]
        /// Its other kinds: `panorama`, `slow_motion`, `raw`, `forwarded` (it came through a messenger) and so on.
        var also: [String]?
        /// The instant in UTC, whole seconds.
        var capturedAt: String?
        /// The time zone Albumist reads its day in.
        var clock: String?
        var location: Place?
        /// Its burst, a number.
        var burst: Int?
        var ignored: Bool
        var excluded: Bool
    }

    struct Place: Codable, Equatable {
        var lat: Double
        var lon: Double
        /// Metres.
        var accuracy: Double?
        /// The town and the country (its code) Apple's map service gave; never a name of the user's.
        var city: String?
        var country: String?
        var timezone: String?
    }

    struct Settings: Codable, Equatable {
        var scopeYear: Int?
        var trips: Bool
        var cities: Bool
        var months: Bool
        var homeAlbum: Bool
        var mainAreas: [String]
    }

    /// What the user decided, in time and place and in numbers of photos and suggestions.
    struct Decisions: Codable, Equatable {
        var home: Home
        var answers: [Answer]
        /// "Reise teilen" and "Reisen zusammenlegen".
        var breaks: [Date]
        var joins: [Span]
        /// Photos taken out of the trips.
        var takenOutOfTrips: [Int]
        /// Photos taken out of a suggestion ("Aus Vorschlag nehmen").
        var takenOut: [TakenOut]
        /// "Nicht jetzt", and albums the user deleted. Suggestions that are not there any more are only counted.
        var declined: [Int]
        var declinedGone: Int
        var renamed: Int
        var albums: Int
    }

    struct Home: Codable, Equatable {
        var mode: String
        var place: Point?
        var since: Date?
        var former: [Former]
        /// Where Albumist itself takes home to be.
        var detected: Point?
        /// Where it found the user to be regularly, and when (`RegularPlace`), also where their own answer decides.
        var regular: [Regular]?
    }

    struct Regular: Codable, Equatable {
        var place: Point
        /// The last one ends in the year 4001: the user still goes there.
        var times: [Span]
        /// Trips there that stay some, because the user chose or named them.
        var trips: Int
        /// What the user said of it, if they were asked.
        var answered: Bool?
    }

    struct Former: Codable, Equatable {
        var place: Point
        var from: Date?
        var until: Date
    }

    /// The answer to "Bist du hier öfter?", without what the place is called.
    struct Answer: Codable, Equatable {
        var place: Point
        var oftenHere: Bool
    }

    struct Point: Codable, Equatable {
        var lat: Double
        var lon: Double
    }

    struct Span: Codable, Equatable {
        var start: Date
        var end: Date
    }

    struct TakenOut: Codable, Equatable {
        /// The suggestion's number; nil: it is not there any more.
        var suggestion: Int?
        var photos: [Int]
    }

    /// What the app shows now.
    struct Shown: Codable, Equatable {
        var suggestions: [Suggestion]
        /// How many suggestions of the other areas there are ("documents 7"): their photos are not named, so what is on a photo is not said.
        var others: [Count]
        var numbers: [Count]
    }

    struct Suggestion: Codable, Equatable {
        var number: Int
        /// `trip`, `place` or `often`.
        var kind: String
        /// `open` or `declined`.
        var state: String
        /// Whether an album of the user's stands for it (`MatchStatus`).
        var match: String?
        /// The numbers of its photos (`Photo.id` without the letter), those it offers as "vielleicht passend", and its cover.
        var photos: [Int]
        var maybe: [Int]
        var cover: Int?
        var start: Date?
        var end: Date?
    }

    struct Count: Codable, Equatable {
        var name: String
        var count: Int
    }

    /// One thing looked at.
    struct CheckResult: Codable, Equatable {
        /// The code of the rule: `SelfCheckKind` ("S1a") or one of the big self-test's own.
        var code: String
        /// Whether a number above 0 is a fault or only worth a look.
        var isFault: Bool
        /// nil: not checked, `why` says why.
        var count: Int?
        var why: String?
        /// The suggestions it is about, by number, at most `OwnerReport.subjectsKept`.
        var suggestions: [Int]
        /// How long the part it belongs to took.
        var seconds: Double?
        /// More about what was found: fixed words, numbers and codes of countries, no name, place or date.
        var how: [String]?
        /// Which edits were tried and how many: "seeds 1 to 40, 380 edits".
        var tried: String?
    }

    struct Country: Codable, Equatable {
        /// Its code, "disputed-" and the area where no country has one.
        var code: String
        /// Its photos away from home and on the ground, those of them at an airport, those in flight and those at home.
        var onGround: Int
        var atAirport: Int
        var inFlight: Int
        var atHome: Int
        /// The trips with a photo on the ground there.
        var trips: Int
        /// `OwnerCountries.Why`.
        var why: String
    }

    /// Photos at a border (`PlaceRaster.isAtABorder`).
    struct Border: Codable, Equatable {
        /// The country the photos are said to be in, and the other one; "-": none that the map sees from there.
        var said: String
        var near: String
        var photos: Int
        /// For so many of them the map itself names the other one.
        var mapSaysOther: Int
        /// So many have their country from an answer for a cell of 400 m or more, which can lie across the border (Z630); and for so many of
        /// these the map names the other one.
        var fromAfar: Int
        var mapDoubts: Int
    }

    /// Photos taken on the water, and what is stored of their place (Fuchs 28.12.2026).
    struct Water: Codable, Equatable {
        /// `OwnerCountries.lake`, or how far off the map's coast: "1 to 3 km off the coast".
        var place: String
        var photos: Int
        /// For so many of them a country is stored, and for so many the name of a sea or a lake.
        var withCountry: Int
        var withName: Int
    }

    static let subjectsKept = 200

    // MARK: As data

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        // What is no number never costs the whole report (`AlbumistStore`).
        encoder.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "+inf", negativeInfinity: "-inf", nan: "nan")
        return try encoder.encode(self)
    }

    static func decoded(_ data: Data) throws -> OwnerReport {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(OwnerReport.self, from: data)
    }
}

extension OwnerReport.Library {
    init(assets: [OwnerReport.Photo], settings: OwnerReport.Settings) {
        self.assets = assets
        self.settings = settings
    }

    enum CodingKeys: String, CodingKey { case schema, assets, albums, settings }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schema = try c.decode(String.self, forKey: .schema)
        assets = try c.decode([OwnerReport.Photo].self, forKey: .assets)
        settings = try c.decode(OwnerReport.Settings.self, forKey: .settings)
    }

    func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(schema, forKey: .schema)
        try c.encode(assets, forKey: .assets)
        // Always empty: which albums the user has is not said, only how many (`Decisions.albums`).
        try c.encode([String](), forKey: .albums)
        try c.encode(settings, forKey: .settings)
    }
}
#endif
