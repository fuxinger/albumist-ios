#if ALBUMIST_OWNER
import Foundation
import AlbumistCore
import AlbumistMap

/// How a trip's film played on Fuchs' iPhone (A228, second part; E30-164): the big self-test plays every trip's film once, as he would
/// see it, and each of them measures itself (`FilmMeasurement`: counts, seconds and points, no place, no name). Until 28.12.2026 nobody
/// had measured more than the last film played on a real iPhone.
struct OwnerFilm: Codable, Equatable, Sendable {
    enum End: String, Codable, Sendable {
        /// It played to its end.
        case whole
        /// It was not over after `OwnerFilm.longest`.
        case stuck
        /// The app could make no film of the trip though the start page offers one.
        case unmade
    }

    /// The trip as the app knows it: it stays on the iPhone. The report has its number (`OwnerReport.Film`).
    var trip: String
    var played: Date
    /// The app's build that played it.
    var build: String
    var end: End
    /// From the moment it was opened, the album and the waiting included.
    var seconds: Double
    var measured: FilmMeasurement?
    /// What was still there once it was gone; nil: a build before 30.12.2026 played it.
    var left: Left?

    /// What stays in memory after a film (BEFUNDE Z802: on 30.12.2026 the graphics memory before each of 19 films had grown from 19 to 1,603 MB, after
    /// nine of them by about one full-screen picture or several, and nothing said whose it was).
    struct Left: Codable, Equatable, Sendable {
        /// Something the film had, by what it is; how many of it there were and how many are still there.
        struct Thing: Codable, Equatable, Sendable {
            var name: String
            var had: Int
            var stays: Int
            /// What the pictures of those that are still there take on the graphics chip at most, megabytes; nil: they have none of their own.
            var megabytes: Int?
        }

        /// What the app has on the graphics chip and in all, and what the globe under the film takes of it, megabytes.
        var graphics: Int?
        var whole: Int?
        var globe = 0
        var things: [Thing] = []
        /// The graphics memory after the app was told that memory runs short, asked once after the last film: what went was only kept in store.
        var warned: Int?

        var stays: [Thing] { things.filter { $0.stays > 0 } }

        var words: String {
            stays.isEmpty ? "nothing of \(things.reduce(0) { $0 + $1.had })"
                : stays.map { "\($0.stays) of \($0.had) \($0.name)" + ($0.megabytes.map { " (\($0) MB)" } ?? "") }.joined(separator: ", ")
        }

        var line: String {
            func number(_ value: Int?) -> String { value.map(String.init) ?? "-" }
            return "after it: graphics \(number(graphics)) MB, in all \(number(whole)) MB, globe \(globe) MB; still there: \(words)"
                + (warned.map { "; graphics after a memory warning of the self-test's own: \($0) MB" } ?? "")
        }
    }

    /// No film takes longer than this, its album and the waiting for the map included.
    static let longest = 480.0

    enum Rule: String, CaseIterable, Sendable {
        case end = "F1 not to its end"
        case frames = "F2 it stutters"
        case grey = "F3 a grey piece"
        case line = "F4 the line jumps"
        case photos = "F5 a photo is missing"
        case memory = "F6 memory short"
        case undrawn = "F7 map not all drawn"
        case waits = "F8 it waits for the map"
        case landing = "F9 lands beside the place"
        case warmth = "F10 the iPhone gets hot"
        case stays = "F11 something of it stays"

        /// The others are only worth a look: an undrawn map can be grey or only softer, and the network and the warmth of the room are not
        /// the app's; what stays may be Apple's.
        var isFault: Bool {
            switch self {
            case .end, .frames, .grey, .line, .photos, .memory: true
            case .undrawn, .waits, .landing, .warmth, .stays: false
            }
        }
    }

    /// Apple's own measure for frames that come too late: from this many milliseconds a second on it calls them critical ("hitch time
    /// ratio", under 5 is good).
    static let mostLost = 10.0
    /// One picture that stands longer than this is seen by everybody, milliseconds.
    static let longestStand = 250
    /// iOS ends an app that has nothing left; with less than this the next large photo may be the last, megabytes.
    static let leastLeft = 300
    /// So long and on so much of the screen an undrawn map is worth a look: seconds and hundredths.
    static let undrawn = (seconds: 0.5, share: 10)
    /// It stood this long at its waits, not under the album, seconds.
    static let longestWait = 2.0

    /// What is wrong with it, each with its words: fixed words and numbers, no name, no place.
    var faults: [(rule: Rule, words: String)] {
        guard end == .whole, let film = measured else { return [(.end, end == .unmade ? "no film was made" : "not over after \(Self.whole(seconds)) s")] }
        var faults: [(Rule, String)] = []
        if !film.finished { faults.append((.end, "closed before its end")) }
        let lost = Self.lost(film)
        if let lost, lost > Self.mostLost || film.longestFrame > Self.longestStand {
            faults.append((.frames, "\(Self.whole(lost)) ms lost a second, \(film.hitches) hitches, longest \(film.longestFrame) ms"))
        }
        if let blanks = film.bare?.blanks, blanks > 0 {
            faults.append((.grey, "\(blanks) pictures with a piece missing, \(film.bare?.askedAgain ?? 0) asked for again"))
        }
        if let line = film.line, line.jumps > 0 {
            faults.append((.line, "\(line.jumps) jumps, farthest \(Self.tenths(line.farthest?.points)) pt at \(Self.whole(line.farthest?.at.second)) s"))
        }
        let empty = film.cards?.nothing ?? 0
        if film.photosMissing > 0 || empty > 0 { faults.append((.photos, "\(film.photosMissing) of \(film.photosAsked) missing, \(empty) empty cards")) }
        if let left = film.memory?.leastLeft, left < Self.leastLeft { faults.append((.memory, "\(left) MB left, \(film.memory?.most ?? 0) MB used")) }
        let undrawn = (film.bare?.longest ?? []).filter { $0.seconds >= Self.undrawn.seconds && $0.share >= Self.undrawn.share }
        if let first = undrawn.first {
            faults.append((.undrawn, "\(undrawn.count) times, longest \(Self.tenths(first.seconds)) s on \(first.share) % at \(Self.whole(first.at.second)) s"))
        }
        let waited = film.waited - (film.waitedHidden ?? 0)
        if film.waitsTimedOut > 0 || waited > Self.longestWait {
            faults.append((.waits, "\(film.waits) waits, \(Self.tenths(waited)) s seen, \(film.waitsTimedOut) in vain"))
        }
        if let off = film.landingsOff, off > 0 { faults.append((.landing, "\(off) of \(film.landings ?? 0), farthest \(film.farthestLanding ?? 0) pt")) }
        if let warmth = film.warmthAtEnd, ["serious", "critical"].contains(warmth) { faults.append((.warmth, warmth)) }
        if let left, !left.stays.isEmpty { faults.append((.stays, left.words)) }
        return faults
    }

    /// Milliseconds a second in which the screen had no new picture although one was due; nil where the iPhone itself allowed fewer
    /// (Low Power Mode, a hot iPhone): then the fastest pace of the film says nothing.
    static func lost(_ film: FilmMeasurement) -> Double? {
        guard film.lowPowerAtStart != true, film.lowPowerAtEnd != true, !["serious", "critical"].contains(film.warmthAtEnd ?? ""),
              let rate = film.allowedRate, rate > 0, film.played > 1 else { return nil }
        return max(1 - Double(film.intervals) / (film.played * Double(rate)), 0) * 1_000
    }

    private static func whole(_ value: Double?) -> String { value.map { DiagnosticNumbers.whole($0) } ?? "-" }
    private static func tenths(_ value: Double?) -> String { value.map { String(($0 * 10).rounded() / 10) } ?? "-" }
}

extension OwnerFilm {
    /// One line for each rule over all the films that played; none if none did.
    static func checks(_ films: [OwnerFilm], numbers: OwnerNumbers) -> [OwnerReport.CheckResult] {
        guard !films.isEmpty else { return [] }
        let found = films.sorted { $0.trip < $1.trip }.map { (film: $0, number: numbers.number(of: AlbumistID($0.trip)), faults: $0.faults) }
        return Rule.allCases.map { rule in
            let broken = found.compactMap { one in one.faults.first { $0.rule == rule }.map { (number: one.number, words: $0.words) } }
            let story = broken.prefix(storiesKept).map { "suggestion \($0.number.map(String.init) ?? "-"): \($0.words)" }
            return .init(code: rule.rawValue, isFault: rule.isFault, count: broken.count, why: nil, suggestions: broken.compactMap(\.number).sorted(),
                         seconds: nil, how: story.isEmpty ? nil : Array(story), tried: "\(films.count) films")
        }
    }

    static let storiesKept = 20
}

extension OwnerReport {
    /// How a trip's film played: all it measured, so that a fault can be looked up without asking Fuchs again.
    struct Film: Codable, Equatable {
        /// nil: the trip is not there any more.
        var suggestion: Int?
        var played: Date
        var build: String
        var end: OwnerFilm.End
        var seconds: Double
        var measured: FilmMeasurement?
        var left: OwnerFilm.Left?
        /// What the diagnostic report says of it, and what stayed after it.
        var lines: [String]

        init(_ film: OwnerFilm, numbers: OwnerNumbers) {
            suggestion = numbers.number(of: AlbumistID(film.trip))
            (played, build, end, seconds, measured, left) = (film.played, film.build, film.end, film.seconds, film.measured, film.left)
            lines = (film.measured?.lines ?? []) + [film.left?.line].compactMap { $0 }
        }

        /// In the order of the suggestions, trips that are gone last.
        static func all(_ films: [OwnerFilm], numbers: OwnerNumbers) -> [Film] {
            films.map { Film($0, numbers: numbers) }.sorted { ($0.suggestion ?? .max, $0.played) < ($1.suggestion ?? .max, $1.played) }
        }
    }
}
#endif
