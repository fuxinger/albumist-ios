import Foundation

/// Draft B „Reisebuch“ (A151, version 3; behind Fuchs' hidden switch „Entwurf (Test)“, `DesignDraft`): the trips of the
/// start page "Reisen" as the chapters of a book, one per year, newest first. The newest year shows up to `largeCards`
/// trips as large cards and one row for the rest ("Alle 7 Reisen von 2025"), the earlier years one row each (FABLE-4);
/// each chapter says what it holds ("3 Reisen · 9 Tage"). Decided here and tested on Linux; the app only draws it.
public struct TripBook: Equatable, Sendable {
    /// One trip as the book needs it: when it began and ended.
    public struct Trip: Equatable, Sendable {
        public var id: AlbumistID
        public var start: Date
        /// The end of its time (`DateInterval.end`, as the suggestion has it).
        public var end: Date

        public init(id: AlbumistID, start: Date, end: Date) {
            self.id = id
            self.start = start
            self.end = end
        }
    }

    /// One year of the book.
    public struct Chapter: Equatable, Sendable, Identifiable {
        public var year: Int
        /// Its trips, newest first.
        public var trips: [AlbumistID]
        /// The days of its trips together, each trip from its first to its last day on the wall clock.
        public var days: Int

        public var id: Int { year }

        public init(year: Int, trips: [AlbumistID], days: Int) {
            self.year = year
            self.trips = trips
            self.days = days
        }
    }

    /// The years, newest first.
    public var chapters: [Chapter]

    /// How many trips of the newest year show as large cards (FABLE-4); the rest is one row.
    public static let largeCards = 3

    public init(chapters: [Chapter]) {
        self.chapters = chapters
    }

    /// The chapters of `trips` in `calendar` (its time zone too): each trip in the year it began, newest first within a
    /// year and among the years; a trip of the same start comes in the order given.
    public static func make(_ trips: [Trip], calendar: Calendar) -> TripBook {
        let sorted = trips.enumerated().sorted { lhs, rhs in
            lhs.element.start != rhs.element.start ? lhs.element.start > rhs.element.start : lhs.offset < rhs.offset
        }.map(\.element)
        var chapters: [Chapter] = []
        for trip in sorted {
            let year = calendar.component(.year, from: trip.start)
            let days = Self.days(trip, zone: calendar.timeZone)
            if let last = chapters.indices.last, chapters[last].year == year {
                chapters[last].trips.append(trip.id)
                chapters[last].days += days
            } else {
                chapters.append(Chapter(year: year, trips: [trip.id], days: days))
            }
        }
        return TripBook(chapters: chapters)
    }

    /// A trip's days from its first to its last on the wall clock, at least one (as `TravelText` counts them).
    public static func days(_ trip: Trip, zone: TimeZone) -> Int {
        let last = trip.end.addingTimeInterval(-1) > trip.start ? trip.end.addingTimeInterval(-1) : trip.start
        return max(1, LocalTime.days(from: trip.start, to: last, in: zone) + 1)
    }

    /// The newest year's trips shown as large cards.
    public var largeTrips: [AlbumistID] { Array(chapters.first?.trips.prefix(Self.largeCards) ?? []) }

    /// The newest year has more trips than large cards: "Alle N Reisen von <Jahr>".
    public var hasMoreInNewestYear: Bool { (chapters.first?.trips.count ?? 0) > Self.largeCards }

    /// The earlier years, one row each ("Frühere Jahre").
    public var earlierYears: [Chapter] { Array(chapters.dropFirst()) }
}

extension TripBook {
    /// "Tag 3": the trip's day of each of its photo days (`PhotoDay.day`, days since 2001 on the wall clock), the first day
    /// with photos as day 1, so a day without photos keeps its place ("Tag 1", "Tag 3"); nil for the photos without a date.
    public static func dayNumbers(_ days: [Int?]) -> [Int?] {
        guard let first = days.compactMap({ $0 }).min() else { return days.map { _ in nil } }
        return days.map { day in day.map { $0 - first + 1 } }
    }
}

/// Draft B (version 3, FABLE-1, FABLE-14): how a day of a trip's page lays out its photos. The first photo across the page
/// (another than the collage's at the top where the day has one), then the others two by two, an odd last one across the
/// page and never alone in half a row; at most `shown` photos until "Alle N Fotos ansehen", then every other photo of the
/// day in a grid (`rest`).
public struct DayPhotoLayout: Equatable, Sendable {
    /// The day's first photo, across the page.
    public var lead: AssetID?
    /// The photos shown two by two: always an even number.
    public var pairs: [AssetID]
    /// An odd last photo across the page.
    public var wide: AssetID?
    /// Every other photo of the day once "Alle N Fotos ansehen" was tapped, in the day's order.
    public var rest: [AssetID]
    /// The photos of the day.
    public var total: Int

    /// At most this many photos before "Alle N Fotos ansehen".
    public static let shown = 5

    /// "Alle N Fotos ansehen" shows: the day has more than `shown` and they are not all shown yet.
    public var offersAll: Bool { total > Self.shown && rest.isEmpty }

    public init(lead: AssetID?, pairs: [AssetID], wide: AssetID?, rest: [AssetID], total: Int) {
        self.lead = lead
        self.pairs = pairs
        self.wide = wide
        self.rest = rest
        self.total = total
    }

    /// The layout of a day's photos `ids` (in the day's order). `avoiding`: the collage's photos at the top of the page.
    /// `all`: every photo, the first `shown` as above and the others in `rest`.
    public static func make(_ ids: [AssetID], avoiding collage: Set<AssetID>, all: Bool = false) -> DayPhotoLayout {
        let lead = ids.first { !collage.contains($0) } ?? ids.first
        let others = ids.filter { $0 != lead }
        let first = Array(others.prefix(shown - 1))
        let pairs = first.count.isMultiple(of: 2) ? first : Array(first.dropLast())
        let wide = pairs.count < first.count ? first.last : nil
        let rest = all ? Array(others.dropFirst(first.count)) : []
        return DayPhotoLayout(lead: lead, pairs: pairs, wide: wide, rest: rest, total: ids.count)
    }

    /// The photos in the order the page shows them (VoiceOver's "Foto i von n", the photo view's order).
    public var ordered: [AssetID] {
        [lead].compactMap { $0 } + pairs + [wide].compactMap { $0 } + rest
    }
}
