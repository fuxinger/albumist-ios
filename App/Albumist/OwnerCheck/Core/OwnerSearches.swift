#if ALBUMIST_OWNER
import Foundation
import AlbumistCore
import AlbumistEngine

/// Searches for every country, every town, every month and every year of the library, as the user would type them, and compares what
/// the app's search finds with the photos themselves (E30-164). In the report only what was searched for by its kind and how many photos
/// were missing or too many: the photos' places and times stand in it anyway, so the search itself can be found again from them.
struct OwnerSearches {
    enum Kind: String, CaseIterable {
        case country = "Q1 the search for a country"
        case town = "Q2 the search for a town"
        case month = "Q3 the search for a month"
        case year = "Q4 the search for a year"
    }

    /// One search and what it must find.
    struct Search {
        var kind: Kind
        var words: String
        var photos: Set<AssetID>
    }

    /// The most photos first, and of so many the smaller words.
    let searches: [Search]
    /// Months and years nobody can search for: a camera whose clock was never set, or a scan dated 1880. The search takes such a number for
    /// no year (`QueryParser.years`), so a photo it does not find for it is no fault.
    let left: [Kind: Int]

    /// `calendar`: the one of photos whose place says no time zone, as the app's search has it.
    init(_ facts: [AssetFacts], calendar: Calendar) {
        let wall = LocalTime.wallCalendar(calendar)
        var countries: [String: (names: [String: Int], photos: Set<AssetID>)] = [:]
        var towns: [String: (names: [String: Int], photos: Set<AssetID>)] = [:]
        var months: [Int: Set<AssetID>] = [:], years: [Int: Set<AssetID>] = [:], days: [Int: (year: Int, month: Int)] = [:]
        for fact in facts {
            if let place = fact.gpsPlace {
                if let code = place.isoCountryCode, let name = place.country, !name.isEmpty {
                    countries[code, default: ([:], [])].names[name, default: 0] += 1
                    countries[code]?.photos.insert(fact.id)
                }
                if let town = place.locality, case let key = PlaceKey.normalize(town), !key.isEmpty {
                    towns[key, default: ([:], [])].names[town, default: 0] += 1
                    towns[key]?.photos.insert(fact.id)
                }
            }
            guard let clock = fact.wallClock(or: calendar.timeZone) else { continue }
            let day = Int((clock.timeIntervalSinceReferenceDate / 86_400).rounded(.down))
            let date = days[day] ?? (wall.component(.year, from: clock), wall.component(.month, from: clock))
            days[day] = date
            months[date.year * 12 + date.month - 1, default: []].insert(fact.id)
            years[date.year, default: []].insert(fact.id)
        }
        func named(_ found: [String: (names: [String: Int], photos: Set<AssetID>)], _ kind: Kind) -> [Search] {
            found.values.map { one in
                Search(kind: kind, words: one.names.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key ?? "", photos: one.photos)
            }
        }
        let known = QueryParser.years, typedMonths = months.filter { known.contains($0.key / 12) }, typedYears = years.filter { known.contains($0.key) }
        left = [.month: months.count - typedMonths.count, .year: years.count - typedYears.count]
        let all = named(countries, .country) + named(towns, .town)
            + typedMonths.map { Search(kind: .month, words: "\(Self.months[$0.key % 12]) \($0.key / 12)", photos: $0.value) }
            + typedYears.map { Search(kind: .year, words: String($0.key), photos: $0.value) }
        searches = all.sorted { ($0.photos.count, $1.words) > ($1.photos.count, $0.words) }
    }

    /// The app's own language of the project's builds; the search knows the English ones too, by the same rule.
    private static let months = ["Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August", "September", "Oktober", "November", "Dezember"]

    /// One line for each kind. A photo that is not found is a fault; one too many is only worth a look for a country or a town, as an album or
    /// a topic may have the same name. `stop` is asked before each search: what was not searched for then says so.
    func checks(in index: SearchIndex, now: Date = Date(), stoppingWhen stop: () -> Bool = { false }) -> [OwnerReport.CheckResult] {
        struct Found { var searched = 0, wrong = 0, seconds = 0.0, how: [String] = [] }
        var missing: [Kind: Found] = [:], more: [Kind: Found] = [:]
        for search in searches where !stop() {
            let begun = ContinuousClock.now
            let hits = Set(index.search(search.words, now: now).ids)
            let seconds = begun.duration(to: .now) / .seconds(1)
            func note(_ count: Int, _ word: String, in found: inout [Kind: Found]) {
                found[search.kind, default: .init()].searched += 1
                found[search.kind]?.seconds += seconds
                guard count > 0 else { return }
                found[search.kind]?.wrong += 1
                if found[search.kind]?.how.count ?? 0 < OwnerFilm.storiesKept { found[search.kind]?.how.append("\(count) \(word), of \(search.photos.count)") }
            }
            note(search.photos.subtracting(hits).count, "not found", in: &missing)
            note(hits.subtracting(search.photos).count, "too many", in: &more)
        }
        return Kind.allCases.flatMap { kind in
            [(missing, "lacks photos", true), (more, "finds others", kind == .month || kind == .year)].map { found, word, isFault in
                let all = searches.count { $0.kind == kind }, one = found[kind], left = left[kind] ?? 0
                return .init(code: "\(kind.rawValue) \(word)", isFault: isFault, count: one.map(\.wrong) ?? (all == 0 ? 0 : nil),
                             why: one == nil && all > 0 ? SelfCheckKind.Skip.stopped.rawValue : nil, suggestions: [],
                             seconds: one.map { ($0.seconds * 1_000).rounded() / 1_000 }, how: one.flatMap { $0.how.isEmpty ? nil : $0.how },
                             tried: "\(one?.searched ?? 0) of \(all) searches" + (left > 0 ? ", \(left) not a year the search knows" : ""))
            }
        }
    }
}
#endif
