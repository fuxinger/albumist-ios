#if ALBUMIST_OWNER
import Foundation
import AlbumistCore

/// How one page of the app opened on Fuchs' iPhone (A228, third part; E30-164): the big self-test opens every page by itself, first as he
/// would, then twice to read it from top to bottom, at the usual size of text and dark with the largest. Only counts, times and measures:
/// no word of a page, no name, no picture.
struct OwnerScreen: Codable, Equatable, Sendable {
    enum Page: String, Codable, CaseIterable, Sendable {
        case start, suggestions, moreAlbums = "more albums", trip, suggestion, unsorted, albums, album, history, search, settings
        case selfTest = "self-test", passport, country, countryPhotos = "photos of a country", globe, timeJourney = "time journey"
    }

    /// One page of the plan.
    struct Stop: Hashable, Codable, Sendable {
        var page: Page
        /// Which trip, suggestion, album or country: it stays on the iPhone.
        var thing: String?
        /// The how-manyth of its kind, from 1.
        var place = 1

        var id: String { thing.map { "\(page.rawValue) \($0)" } ?? page.rawValue }
    }

    var stop: Stop
    var opened: Date
    /// The app's build that showed it.
    var build: String
    /// All of it, the reading included.
    var seconds: Double
    var opening: Opening
    var readings: [Reading]

    /// As the user opens it: light, his size of text, nothing else at work.
    struct Opening: Codable, Equatable, Sendable {
        /// Until something of the page was there, and until nothing loaded any more, milliseconds; nil: it never was.
        var shown: Int?
        var ready: Int?
        /// The longest the app stood meanwhile, and when that ended.
        var stand: Int
        var standAt: Int
        var covers = Covers()
        /// The way down and up again; nil: nothing to scroll.
        var scroll: OwnerFrames?
        /// How many screens long it is.
        var screens: Double
        /// What iOS still gave the app, megabytes; nil where it does not say.
        var memoryLeft: Int?
    }

    enum Look: String, Codable, CaseIterable, Sendable { case light, largest = "dark, largest text" }

    struct Reading: Codable, Equatable, Sendable {
        var look: Look
        /// How many screens of it were read, and whether that was all.
        var screens: Int
        var isWhole: Bool
        var texts: Int
        var cuts: [Cut]
        var covers = Covers()
    }

    /// The title photos of the page (`CoverPhoto`).
    struct Covers: Codable, Equatable, Sendable {
        var asked = 0
        var sharp = 0
        /// There were photos to try and none is sharp: the calm surface stands there.
        var noneSharp = 0
        /// Photos never answered.
        var silent = 0
        /// The slowest answer, milliseconds.
        var slowest: Int?
    }

    /// A text that ends in "…": how it stands there, not what it says.
    struct Cut: Codable, Hashable, Sendable {
        var lines: Int
        /// The letters that still show.
        var letters: Int
        /// Of its box and of one line, points.
        var width: Int
        var lineHeight: Int
        /// On which screen of the page, from 1.
        var screen: Int
    }
}

/// The pictures of a stretch of time and how many came too late, from what the screen said at each (`CADisplayLink`): when the picture was
/// due and when it came.
struct OwnerFrames: Codable, Equatable, Sendable {
    var seconds = 0.0
    var pictures = 0
    var hitches = 0
    /// Milliseconds a second without a new picture although one was due.
    var lost = 0.0
    /// The longest one picture stood, milliseconds, and when it ended.
    var longest = 0
    var longestAt = 0

    struct Tick: Equatable, Sendable {
        /// When this picture came and when the next was due, seconds.
        var at: Double
        var due: Double
    }

    init() {}

    init(_ ticks: [Tick]) {
        guard let first = ticks.first, let last = ticks.last, last.at > first.at else { return }
        seconds = Self.rounded(last.at - first.at, 100)
        pictures = ticks.count - 1
        var late = 0.0
        for (one, next) in zip(ticks, ticks.dropFirst()) {
            let stood = next.at - one.at, due = max(one.due - one.at, 0.001)
            if stood > due * 1.5 {
                hitches += 1
                late += stood - due
            }
            let stand = Int((stood * 1_000).rounded())
            if stand > longest { (longest, longestAt) = (stand, Int(((next.at - first.at) * 1_000).rounded())) }
        }
        lost = Self.rounded(late * 1_000 / (last.at - first.at), 10)
    }

    private static func rounded(_ value: Double, _ parts: Double) -> Double { (value * parts).rounded() / parts }
}

extension OwnerScreen {
    enum Rule: String, CaseIterable, Sendable {
        case empty = "B1 a page stays empty"
        case loading = "B2 a page never stops loading"
        case stands = "B3 the app stands while a page opens"
        case frames = "B4 a page stutters while scrolling"
        case memory = "B5 memory short"
        case covers = "B6 a title photo is not sharp"
        case late = "B7 a title photo comes late"
        case cut = "B8 a cut text"
        case cutLargest = "B9 a cut text with the largest letters"

        /// The others are only worth a look: iCloud may hold the photo, and a long name may end in "…" on purpose.
        var isFault: Bool {
            switch self {
            case .empty, .loading, .stands, .frames, .memory: true
            case .covers, .late, .cut, .cutLargest: false
            }
        }
    }

    /// Longer than this nobody waits for a page: until something is there, and until all of it is, seconds.
    static let longestEmpty = 10.0, longestLoading = 30.0
    /// So long an app that stands seems to have hung (Apple's "severe hang"), milliseconds.
    static let longestStand = 1_000
    static let latestCover = 3_000

    /// What is wrong with it, each with its words: fixed words and numbers, no name, no place.
    var faults: [(rule: Rule, words: String)] {
        var faults: [(Rule, String)] = []
        if opening.shown == nil { faults.append((.empty, "nothing after \(Int(Self.longestEmpty)) s")) }
        if opening.shown != nil, opening.ready == nil {
            faults.append((.loading, "still loading after \(Int(Self.longestLoading)) s, \(opening.covers.silent) title photos without an answer"))
        }
        if opening.stand >= Self.longestStand { faults.append((.stands, "\(opening.stand) ms, at \(opening.standAt) ms")) }
        if let scroll = opening.scroll, scroll.lost > OwnerFilm.mostLost || scroll.longest > OwnerFilm.longestStand {
            faults.append((.frames, "\(Int(scroll.lost.rounded())) ms lost a second, \(scroll.hitches) hitches, longest \(scroll.longest) ms"))
        }
        if let left = opening.memoryLeft, left < OwnerFilm.leastLeft { faults.append((.memory, "\(left) MB left")) }
        let dull = ([opening.covers] + readings.map(\.covers)).map(\.noneSharp).max() ?? 0
        if dull > 0 { faults.append((.covers, "\(dull) not sharp")) }
        if let slowest = opening.covers.slowest, slowest > Self.latestCover { faults.append((.late, "after \(slowest) ms")) }
        for reading in readings where !reading.cuts.isEmpty {
            let places = reading.cuts.prefix(5).map { "screen \($0.screen), \($0.lines) lines of \($0.width) pt, \($0.lineHeight) pt high" }
            faults.append((reading.look == .light ? .cut : .cutLargest, "\(reading.cuts.count): " + places.joined(separator: "; ")))
        }
        return faults
    }

    /// One line for each rule over all pages; none if none was opened. Of trips and suggestions the numbers are those of the report.
    static func checks(_ screens: [OwnerScreen], numbers: OwnerNumbers) -> [OwnerReport.CheckResult] {
        guard !screens.isEmpty else { return [] }
        let found = OwnerReport.Screen.sorted(screens).map { (screen: $0, number: $0.number(numbers), faults: $0.faults) }
        return Rule.allCases.map { rule in
            let broken = found.compactMap { one in one.faults.first { $0.rule == rule }.map { (screen: one.screen, number: one.number, words: $0.words) } }
            let story = broken.prefix(OwnerFilm.storiesKept).map { "\($0.screen.stop.page.rawValue) \($0.number.map(String.init) ?? "-"): \($0.words)" }
            let suggestions = broken.filter(\.screen.isSuggestion).compactMap(\.number)
            return .init(code: rule.rawValue, isFault: rule.isFault, count: broken.count, why: nil, suggestions: suggestions.sorted(), seconds: nil,
                         how: story.isEmpty ? nil : Array(story), tried: "\(screens.count) pages")
        }
    }

    var isSuggestion: Bool { stop.page == .trip || stop.page == .suggestion }

    /// Of a trip or suggestion its number in the report; nil: it is not there any more.
    func number(_ numbers: OwnerNumbers) -> Int? {
        isSuggestion ? stop.thing.flatMap { numbers.number(of: AlbumistID($0)) } : stop.place
    }
}

extension OwnerReport {
    /// How a page opened: all that was measured, so that a fault can be looked up without asking Fuchs again.
    struct Screen: Codable, Equatable {
        var page: OwnerScreen.Page
        /// Of a trip or suggestion its number in the report, else which of its kind; nil: the suggestion is not there any more.
        var number: Int?
        var opened: Date
        var build: String
        var seconds: Double
        var opening: OwnerScreen.Opening
        var readings: [OwnerScreen.Reading]

        init(_ screen: OwnerScreen, numbers: OwnerNumbers) {
            (page, number, opened, build) = (screen.stop.page, screen.number(numbers), screen.opened, screen.build)
            (seconds, opening, readings) = (screen.seconds, screen.opening, screen.readings)
        }

        static func all(_ screens: [OwnerScreen], numbers: OwnerNumbers) -> [Screen] { sorted(screens).map { Screen($0, numbers: numbers) } }

        /// By kind and then as the app has them.
        static func sorted(_ screens: [OwnerScreen]) -> [OwnerScreen] {
            let kinds = OwnerScreen.Page.allCases
            return screens.sorted {
                (kinds.firstIndex(of: $0.stop.page) ?? 0, $0.stop.place, $0.stop.id) < (kinds.firstIndex(of: $1.stop.page) ?? 0, $1.stop.place, $1.stop.id)
            }
        }
    }
}
#endif
