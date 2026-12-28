import Foundation
import AlbumistCore

// "Siri, spiel meinen Film aus Italien" (A217, E30-151, Fuchs 24.12.2026): which trip is meant, when Siri asks back instead of guessing, and
// what stands in the way. Free of Siri itself (App Intents), so every case is tested on Linux (`TripVoiceTests`); the app's part is
// `TripIntents.swift`.

/// A trip as Albumist finds it for Siri, Shortcuts and the iPhone's search. Those get its name, its time and how many photos it has,
/// nothing else (`TripEntity`).
public struct SpokenTrip: Hashable, Sendable, Identifiable {
    public var id: AlbumistID
    public var title: String
    /// The first and the last day of its photos, on their own clocks (`FactsByID.tripDays`).
    public var days: ClosedRange<Int>
    public var photos: Int
    /// The country it mostly went to, and all it visited (`TravelCount.CountedTrip`): codes.
    public var mainCountry: String?
    public var countries: Set<String>
    /// The names of its countries and towns, so that an answer to Siri's question finds it ("Rom" of "Italien 2025"). They stay in Albumist.
    public var places: [String]
    /// "Nicht jetzt" was tapped on it: nothing proposes it, but who asks for it gets it.
    public var isSetAside: Bool

    public init(id: AlbumistID, title: String, days: ClosedRange<Int>, photos: Int, mainCountry: String? = nil, countries: Set<String> = [],
                places: [String] = [], isSetAside: Bool = false) {
        self.id = id
        self.title = title
        self.days = days
        self.photos = photos
        self.mainCountry = mainCountry
        self.countries = countries
        self.places = places
        self.isSetAside = isSetAside
    }

    /// When it was, where its name does not say it: "Oktober 2024", "Oktober" beside "Kyoto 2024", "" beside "Kyoto, Oktober 2024".
    public func when(locale: Locale = .current) -> String {
        TripTime.words(from: LocalDay(wallDay: days.lowerBound), to: LocalDay(wallDay: days.upperBound), title: title, locale: locale)
    }

    /// The newest first: by the last day, then by the first, then by the id, so the order never changes by itself.
    static func isNewer(_ a: SpokenTrip, _ b: SpokenTrip) -> Bool {
        (a.days.upperBound, a.days.lowerBound, b.id.rawValue) > (b.days.upperBound, b.days.lowerBound, a.id.rawValue)
    }

    /// What a list, the iPhone's search and Siri's questions propose: the newest first, those set aside only where there is no other.
    public static func proposed(_ trips: [SpokenTrip]) -> [SpokenTrip] {
        let sorted = trips.sorted(by: isNewer), wanted = sorted.filter { !$0.isSetAside }
        return wanted.isEmpty ? sorted : wanted
    }
}

/// What someone asked for.
public enum TripWish: Hashable, Sendable {
    /// "Spiel einen Reisefilm": Siri asks which.
    case any
    /// "Zeig meine letzte Reise".
    case latest
    /// "Spiel meinen Film aus Italien": the country's code.
    case country(String)
    /// This one, picked from a list; nil: it is gone since.
    case trip(AlbumistID?)
}

/// What Siri does with a wish: goes, asks back, or says in one sentence why not.
public enum TripVoice {
    /// What the app knows at that moment.
    public struct Input: Sendable {
        /// Albumist could start, and its introduction is done.
        public var isSetUp: Bool
        public var access: LibraryAccess
        /// The first analysis went through once: before that there is no film.
        public var analysedOnce: Bool
        /// The trips are not being made anew just now.
        public var knowsTrips: Bool
        /// "Orte online genauer bestimmen": without it there is no map and no film.
        public var mapIsOn: Bool
        /// The trips that play as a film; nil: not known in time. Then the trip's page finds out.
        public var films: Set<AlbumistID>?
        public var trips: [SpokenTrip]

        public init(isSetUp: Bool, access: LibraryAccess, analysedOnce: Bool, knowsTrips: Bool, mapIsOn: Bool, films: Set<AlbumistID>?,
                    trips: [SpokenTrip]) {
            self.isSetUp = isSetUp
            self.access = access
            self.analysedOnce = analysedOnce
            self.knowsTrips = knowsTrips
            self.mapIsOn = mapIsOn
            self.films = films
            self.trips = trips
        }
    }

    public enum Step: Hashable, Sendable {
        case go(SpokenTrip)
        /// Several fit, the newest first.
        case ask([SpokenTrip])
        /// Too many to list, and nothing said of them: which one?
        case askForName
        case refuse(Refusal)
    }

    /// Why nothing opens. Each is one sentence of Siri's (`TripVoiceRefusal` in the app).
    public enum Refusal: Hashable, Sendable {
        case notSetUp
        case noAccess
        /// Films need all photos, as on a trip's page.
        case filmNeedsFullAccess
        case filmNeedsTheMap
        case notAnalysed
        case tripsAreBeingMade
        case noTrips
        case noTripTo(country: String)
        /// The trip is gone: its photos were deleted, or it was put together with another one.
        case tripIsGone
        /// All its photos are from one place.
        case noFilm(of: String)
        /// The same of every trip that was meant.
        case noFilms

        /// For the diagnosis: which one it was, without the trip or the country.
        public var kind: String { String("\(self)".prefix { $0 != "(" }) }
    }

    /// So many trips Siri lists when nothing was said of them; with more she asks for the name.
    static let listed = 12

    /// - Parameter film: its film is wanted, not only its page.
    public static func step(for wish: TripWish, film: Bool, _ input: Input) -> Step {
        if let refusal = refusal(film: film, input) { return .refuse(refusal) }
        let meant: [SpokenTrip]
        switch wish {
        case .any, .latest:
            meant = SpokenTrip.proposed(input.trips)
        case .country(let code):
            meant = SpokenTrip.proposed(trips(to: code, among: input.trips))
            if meant.isEmpty { return .refuse(.noTripTo(country: code)) }
        case .trip(let id):
            meant = input.trips.filter { $0.id == id }
            if meant.isEmpty { return .refuse(.tripIsGone) }
        }
        let fitting = film ? meant.filter { input.films?.contains($0.id) ?? true } : meant
        guard let newest = fitting.first else {
            return .refuse(meant.count == 1 ? .noFilm(of: meant[0].title) : .noFilms)
        }
        if fitting.count == 1 || wish == .latest { return .go(newest) }
        return wish == .any && fitting.count > listed ? .askForName : .ask(fitting)
    }

    /// What Siri does before a film, by the one gate of the free films (`FilmGate`).
    public enum FilmStep: Hashable, Sendable {
        case play
        /// It takes one of the free films: only after a yes. So many are left.
        case ask(left: Int)
        /// The app opens on the trip's page, and its own gate shows the purchase sheet or says that the App Store has not answered.
        case leaveToTheApp
    }

    /// - Parameters:
    ///   - decision: `FilmGate.decide` for the trip; nil: not known yet, the page decides as after a tap.
    ///   - knowsPurchase: the App Store has said whether the unlock is bought. Before, nobody is asked for a free film: a buyer would
    ///     be (BEFUNDE Z597), and the trip's page finds out by itself.
    public static func step(beforeFilm decision: FilmDecision?, knowsPurchase: Bool, left: Int) -> FilmStep {
        switch decision {
        case .play(claims: false): .play
        case .play(claims: true): knowsPurchase ? .ask(left: left) : .leaveToTheApp
        case .unlock, .waitForPurchase, nil: .leaveToTheApp
        }
    }

    /// What stands in the way of every wish.
    private static func refusal(film: Bool, _ input: Input) -> Refusal? {
        guard input.isSetUp else { return .notSetUp }
        guard input.access.canRead else { return .noAccess }
        if film {
            if input.access != .full { return .filmNeedsFullAccess }
            if !input.mapIsOn { return .filmNeedsTheMap }
            if !input.analysedOnce { return .notAnalysed }
        }
        if !input.knowsTrips { return input.analysedOnce ? .tripsAreBeingMade : .notAnalysed }
        if input.trips.isEmpty { return input.analysedOnce ? .noTrips : .notAnalysed }
        return nil
    }

    /// The trips that mostly went there; only without one those that came through.
    private static func trips(to country: String, among trips: [SpokenTrip]) -> [SpokenTrip] {
        let code = country.uppercased()
        let there = trips.filter { $0.mainCountry?.uppercased() == code }
        return there.isEmpty ? trips.filter { $0.countries.contains { $0.uppercased() == code } } : there
    }

    // MARK: The answer to Siri's question

    /// Words that say nothing about which trip is meant.
    private static let fillers: Set<String> = [
        "mein", "meine", "meinen", "meiner", "der", "die", "das", "den", "dem", "des", "eine", "einen", "reise", "reisen", "urlaub", "film", "reisefilm",
        "nach", "aus", "in", "im", "ins", "von", "vom", "und", "mit",
        "my", "the", "a", "an", "trip", "trips", "vacation", "holiday", "movie", "to", "from", "of", "and", "with"
    ]
    private static let newest: Set<String> = ["letzte", "letzten", "letzter", "neueste", "neuesten", "neuste", "neusten", "last", "latest", "newest"]

    /// The trips a spoken or typed name means ("Rom", "Italien 2025", "die letzte", "die im Juli"), the newest first; those whose own name
    /// says it before those that only went there. Every word has to fit. Empty: none does.
    public static func trips(named text: String, among trips: [SpokenTrip], locale: Locale = .current) -> [SpokenTrip] {
        let said = words(of: text), wanted = said.filter { !fillers.contains($0) && !newest.contains($0) }
        guard !said.isEmpty else { return [] }
        func fits(_ words: [String]) -> Bool { wanted.allSatisfy { word in words.contains { $0 == word || (word.count > 2 && $0.hasPrefix(word)) } } }
        let byName = SpokenTrip.proposed(trips.filter { fits(words(of: $0.title)) }), known = Set(byName.map(\.id))
        let found = byName + SpokenTrip.proposed(trips.filter { !known.contains($0.id) && fits(words(of: $0, locale: locale)) })
        guard said.contains(where: newest.contains) else { return found }
        return found.min(by: SpokenTrip.isNewer).map { [$0] } ?? []
    }

    private static func words(of text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// Its name, its countries and towns, its months and years.
    private static func words(of trip: SpokenTrip, locale: Locale) -> [String] {
        let first = LocalDay(wallDay: trip.days.lowerBound), last = LocalDay(wallDay: trip.days.upperBound)
        // At most a year of months: of a longer one all are in it.
        let months = (0...min(11, max(0, (last.year - first.year) * 12 + last.month - first.month))).map { step in
            TripTime.month(LocalDay(year: first.year + (first.month - 1 + step) / 12, month: (first.month - 1 + step) % 12 + 1, day: 1), locale: locale)
        }
        return words(of: ([trip.title] + trip.places + months + (first.year...max(first.year, last.year)).map(String.init)).joined(separator: " "))
    }
}

/// How often trips and films were opened with Siri, Shortcuts or the iPhone's search, and how often there was only an answer: numbers for the
/// diagnosis, on this iPhone. No name, no country, no day.
public struct TripVoiceUse: Codable, Hashable, Sendable {
    public private(set) var trips = 0
    public private(set) var films = 0
    /// By `TripVoice.Refusal.kind`.
    public private(set) var refused: [String: Int] = [:]

    public init() {}

    public mutating func opened(film: Bool) {
        if film { films += 1 } else { trips += 1 }
    }

    public mutating func refused(_ refusal: TripVoice.Refusal) { refused[refusal.kind, default: 0] += 1 }

    /// "trips by Siri, Shortcuts or search 3, films 2, refused 1 (noTrips 1)".
    public var report: String {
        let reasons = refused.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")
        let count = refused.values.reduce(0, +)
        return "trips opened by Siri, Shortcuts or search \(trips), films \(films), refused \(count)" + (reasons.isEmpty ? "" : " (\(reasons))")
    }
}
