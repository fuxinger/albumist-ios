import Foundation

/// The reminder of a trip on the day it began a year or more ago (A158, Fuchs 23.12.2026, „Ja, so bauen“, E30-126): which trip on
/// which morning, worked out ahead while the app is open and at the end of a night run, and handed to iOS. At most one in a
/// calendar week, each trip at most once a year. Which trips count: `TripAnniversary`, but for those the user wants no reminder of
/// (`ReminderSettings`) or set aside with "Nicht jetzt". Beside them the trip that is just over (`TripReady`, A277).
///
/// Several in one week take turns: the one whose turn is longest ago (school holidays bring the same week every year, and the trip with
/// the most favourites would hide the others for good). Whose turn it was follows from the trips alone, year by year since the first:
/// nothing is kept, and the choice does not depend on when the app was opened.
///
/// Days are `LocalTime.day` numbers, as in `TripAnniversary`; today and the time are the iPhone's own.
public enum TripReminders {
    /// In the morning, for the day it says "today" of. Without a sound it is often read hours later.
    public static let hour = 9
    /// iOS keeps 64 notifications of an app, and the analysis has two of its own.
    public static let limit = 30
    /// So many days ahead: each trip once.
    public static let horizon = 365

    /// A trip as the choice sees it.
    public struct Trip: Hashable, Sendable {
        public var id: AlbumistID
        /// Its first and last day on the clocks of its photos (`FactsByID.tripDays`).
        public var days: ClosedRange<Int>
        public var photos: Int
        public var favorites: Int
        /// The question "Bist du hier öfter?" is open for its place: a week at work, not one to announce (`TripReady`).
        public var isOftenHere: Bool

        public init(id: AlbumistID, days: ClosedRange<Int>, photos: Int, favorites: Int = 0, isOftenHere: Bool = false) {
            self.id = id
            self.days = days
            self.photos = photos
            self.favorites = favorites
            self.isOftenHere = isOftenHere
        }

        /// One to remember (`TripAnniversary`).
        var counts: Bool { days.count >= TripAnniversary.minimumDays && photos >= TripAnniversary.minimumPhotos }
    }

    public struct Reminder: Hashable, Sendable {
        public var trip: AlbumistID
        public var firstDay: Int
        /// The day it comes.
        public var day: Int
        public var occasion: Occasion

        public enum Occasion: Hashable, Sendable {
            /// The trip began so many years ago.
            case anniversary(years: Int)
            /// The trip is over (`TripReady`); its last day.
            case ready(lastDay: Int)
        }

        public init(trip: AlbumistID, firstDay: Int, day: Int, years: Int) {
            self.trip = trip
            self.firstDay = firstDay
            self.day = day
            occasion = .anniversary(years: years)
        }

        /// "Deine Reise ist fertig".
        public init(trip: AlbumistID, days: ClosedRange<Int>, day: Int) {
            self.trip = trip
            firstDay = days.lowerBound
            self.day = day
            occasion = .ready(lastDay: days.upperBound)
        }

        /// 0 for a trip that is just over.
        public var years: Int {
            if case .anniversary(let years) = occasion { years } else { 0 }
        }
        public var isReady: Bool {
            if case .ready = occasion { true } else { false }
        }
    }

    /// All reminders to come, the next first: the anniversaries, and the trip that is just over in the first week without one. One list for
    /// the open app and the night run, so neither takes back what the other gave iOS. `home`: the photos at home.
    public static func plan(_ trips: [Trip], home: [TripReady.HomePhoto], log: TripReminderLog, today: Int, minute: Int) -> [Reminder] {
        let spent = log.spent(today: today, minute: minute)
        let anniversaries = plan(trips, today: today, minute: minute, spent: spent)
        let taken = spent.union(anniversaries.map { week(of: $0.day) })
        guard let ready = TripReady.reminder(trips, home: home, log: log, today: today, minute: minute, taken: taken) else { return anniversaries }
        return Array((anniversaries + [ready]).sorted { $0.day < $1.day }.prefix(limit))
    }

    /// The anniversaries to come, the next first. `minute`: of the day now; this morning's only while it is still to come. `spent`: the weeks
    /// that had theirs (`TripReminderLog`), whatever changed about the trips since.
    public static func plan(_ trips: [Trip], today: Int, minute: Int, spent: Set<Int> = []) -> [Reminder] {
        // To the end of the last week, whose choice needs all of it.
        var turns = Turns(trips, through: today + horizon + 6)
        var coming: [Reminder] = []
        while let week = turns.next() {
            guard let chosen = week.max(by: turns.ranksBelow) else { continue }
            turns.had(chosen)
            let isToCome = chosen.day > today || (chosen.day == today && minute < hour * 60)
            if isToCome, chosen.day < today + horizon, !spent.contains(self.week(of: chosen.day)) { coming.append(chosen) }
        }
        return Array(coming.prefix(limit))
    }

    /// The trip of this day for the start page's big photo, whether or not it has the week's reminder: of several the one the reminder
    /// would take, so the two never name two trips on one day.
    public static func ofToday(_ trips: [Trip], today: Int) -> Reminder? {
        let began = trips.compactMap { trip in
            TripAnniversary.years(of: trip.days, photos: trip.photos, today: today)
                .map { Reminder(trip: trip.id, firstDay: trip.days.lowerBound, day: today, years: $0) }
        }
        guard began.count > 1 else { return began.first }
        var turns = Turns(trips, through: today)
        while let week = turns.next() {
            guard let first = week.first, self.week(of: first.day) < self.week(of: today) else { break }
            if let chosen = week.max(by: turns.ranksBelow) { turns.had(chosen) }
        }
        return began.max(by: turns.ranksBelow)
    }

    /// The calendar week of a day, from Monday to Sunday: day 0 (1 January 2001) was a Monday.
    public static func week(of day: Int) -> Int { day >= 0 ? day / 7 : (day - 6) / 7 }

    /// All anniversaries up to a day, week by week, and whose turn it was last.
    private struct Turns {
        private let all: [Reminder]
        private let favorites: [AlbumistID: Int]
        private var index = 0
        private var last: [AlbumistID: Int] = [:]

        init(_ trips: [Trip], through end: Int) {
            var all: [Reminder] = [], favorites: [AlbumistID: Int] = [:]
            var calendar = TripAnniversary.Years()
            for trip in trips where trip.counts && trip.days.lowerBound < end && favorites[trip.id] == nil {
                favorites[trip.id] = trip.favorites
                let first = trip.days.lowerBound
                for (day, years) in calendar.anniversaries(of: first, through: end) {
                    all.append(Reminder(trip: trip.id, firstDay: first, day: day, years: years))
                }
            }
            self.all = all.sorted { $0.day < $1.day }
            self.favorites = favorites
        }

        /// The anniversaries of the next week that has one.
        mutating func next() -> ArraySlice<Reminder>? {
            guard index < all.count else { return nil }
            let week = TripReminders.week(of: all[index].day)
            let end = all[index...].firstIndex { TripReminders.week(of: $0.day) != week } ?? all.count
            defer { index = end }
            return all[index..<end]
        }

        mutating func had(_ reminder: Reminder) { last[reminder.trip] = reminder.day }

        /// `a` has to wait for `b`: its turn is less long ago; else it has fewer favourites, else it is the older trip (ties: the smaller id,
        /// so the order of the trips never decides).
        func ranksBelow(_ a: Reminder, _ b: Reminder) -> Bool {
            let turnA = last[a.trip] ?? .min, turnB = last[b.trip] ?? .min
            if turnA != turnB { return turnA > turnB }
            let likedA = favorites[a.trip] ?? 0, likedB = favorites[b.trip] ?? 0
            if likedA != likedB { return likedA < likedB }
            if a.firstDay != b.firstDay { return a.firstDay < b.firstDay }
            return a.trip.rawValue < b.trip.rawValue
        }
    }
}

// MARK: - What was sent

/// The days of the reminders handed to iOS last, in the app's small memories: those whose morning is over were shown, and their week has
/// had its reminder, whatever happens to the trips after it ("Höchstens einmal pro Woche").
public struct TripReminderLog: Hashable, Sendable, Codable {
    public private(set) var days: [Int]
    /// Those of `days` that were over once: it stays so when the clock goes back a day (BEFUNDE Z621, E3: a reminder shown on a Sunday in
    /// Auckland came again after the flight to Honolulu, where it was Saturday).
    private var shown: Set<Int> = []
    /// The first day the reminders were looked at by a build that says "Deine Reise ist fertig": no trip that was over before is told.
    public private(set) var since: Int?
    /// The trips told of as ready, and the one iOS has for a morning to come. Those of the last `memory` days: older ones are never told.
    public private(set) var ready: [Ready] = []

    public struct Ready: Hashable, Sendable, Codable {
        public var trip: AlbumistID
        public var days: ClosedRange<Int>
        /// Its morning.
        public var day: Int
        /// The morning was over once (as `shown`).
        public var isOver: Bool
    }

    private static let memory = 60

    public init(days: [Int] = []) { self.days = days }

    /// A log of an earlier build has no `shown`, one from before A277 no `since` and no `ready`.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        days = try values.decode([Int].self, forKey: .days)
        shown = try values.decodeIfPresent(Set<Int>.self, forKey: .shown) ?? []
        since = try values.decodeIfPresent(Int.self, forKey: .since)
        ready = try values.decodeIfPresent([Ready].self, forKey: .ready) ?? []
    }

    /// Over since the reminders know of it, and not told yet: neither under this id nor as another one that shares days with it (put
    /// together, split, or found again under a new id).
    public func mayTell(_ trip: TripReminders.Trip, today: Int, minute: Int) -> Bool {
        guard let since, trip.days.upperBound >= since else { return false }
        return !told(today: today, minute: minute).contains { $0.trip == trip.id || ReminderSettings.areOne($0.days, trip.days) }
    }

    /// Those whose morning is over.
    public func told(today: Int, minute: Int) -> [Ready] {
        ready.filter { $0.isOver || $0.day < today || ($0.day == today && minute >= TripReminders.hour * 60) }
    }

    /// The weeks that had their reminder, of those that still matter: this one.
    public func spent(today: Int, minute: Int) -> Set<Int> {
        Set(sent(today: today, minute: minute).map(TripReminders.week(of:)))
    }

    /// iOS has these from now on, and none of the others.
    public mutating func planned(_ reminders: [TripReminders.Reminder], today: Int, minute: Int) {
        let sent = sent(today: today, minute: minute)
        days = sent + reminders.map(\.day)
        shown = Set(sent)
        // The clock may have been wrong on the first day.
        since = min(since ?? today, today)
        ready = told(today: today, minute: minute).filter { $0.days.upperBound > today - Self.memory }.map { told in
            var told = told
            told.isOver = true
            return told
        }
        for reminder in reminders {
            guard case .ready(let lastDay) = reminder.occasion else { continue }
            ready.append(Ready(trip: reminder.trip, days: reminder.firstDay...max(reminder.firstDay, lastDay), day: reminder.day, isOver: false))
        }
    }

    private func sent(today: Int, minute: Int) -> [Int] {
        days.filter { day in
            TripReminders.week(of: day) == TripReminders.week(of: today)
                && (day < today || (day == today && minute >= TripReminders.hour * 60) || shown.contains(day))
        }
    }
}

// MARK: - What iOS is given

/// A reminder as iOS is given it: never the trip's name, a place or a photo (`docs/PRIVACY.md`), only which trip a tap opens.
public struct TripReminderNotice: Hashable, Sendable {
    /// Only what begins with this is Albumist's to take back; "Analyse fertig" stays.
    public static let prefix = "trip.anniversary."

    public let reminder: TripReminders.Reminder
    /// The day it comes, as the Gregorian calendar has it.
    public let year: Int
    public let month: Int
    public let day: Int
    public let title: String
    public let body: String
    /// The iPhone's calendar, in whose years iOS is told the day (`TripReminderCenter`): with another one it is told anew.
    let calendar: String

    public init(_ reminder: TripReminders.Reminder, title: String, body: String, calendar: String = "") {
        self.reminder = reminder
        let date = TripAnniversary.date(reminder.day)
        (year, month, day) = (date.year ?? 0, date.month ?? 0, date.day ?? 0)
        self.title = title
        self.body = body
        self.calendar = calendar
    }

    public var target: TripReminderTarget { TripReminderTarget(trip: reminder.trip, firstDay: reminder.firstDay) }

    /// Its own for the trip that is just over: a trip over New Year has its first anniversary in the same year.
    public var identifier: String { "\(Self.start(of: reminder.trip))\(reminder.isReady ? "ready" : String(year))" }

    /// How the identifiers of all reminders of a trip begin.
    public static func start(of trip: AlbumistID) -> String { "\(prefix)\(trip.rawValue)." }

    /// Everything about it that can change under the same identifier: another language, another day after the trip was split.
    var stamp: String { "\(year)-\(month)-\(day)|\(calendar)|\(target.firstDay)|\(title)|\(body)" }

    private static let stampKey = "stamp"

    /// What travels with the notification.
    public var userInfo: [String: String] { target.userInfo.merging([Self.stampKey: stamp]) { own, _ in own } }

    /// One that iOS keeps for later.
    public struct Pending: Hashable, Sendable {
        public var identifier: String
        public var userInfo: [String: String]

        public init(identifier: String, userInfo: [String: String]) {
            self.identifier = identifier
            self.userInfo = userInfo
        }
    }

    /// What to take back and what to hand over so that iOS has exactly `wanted`; nothing the second time. One that changed is only handed
    /// over: iOS puts it in the place of the one with its identifier, and takes back in its own time, which could be after that. Another app
    /// part's notifications are none of it.
    public static func changes(from pending: [Pending], to wanted: [TripReminderNotice]) -> (remove: [String], add: [TripReminderNotice]) {
        let own = pending.filter { $0.identifier.hasPrefix(prefix) }
        let stamps = Dictionary(own.map { ($0.identifier, $0.userInfo[stampKey] ?? "") }, uniquingKeysWith: { first, _ in first })
        let stays = Set(wanted.map(\.identifier))
        return (own.map(\.identifier).filter { !stays.contains($0) }, wanted.filter { stamps[$0.identifier] != $0.stamp })
    }
}

/// Which trip a reminder, a shortcut or a hit in the iPhone's search is of: its id, and the day it began for the case that the id is another
/// one by now.
public struct TripReminderTarget: Hashable, Sendable {
    public var trip: AlbumistID
    public var firstDay: Int

    public init(trip: AlbumistID, firstDay: Int) {
        self.trip = trip
        self.firstDay = firstDay
    }

    private static let tripKey = "trip", dayKey = "firstDay"

    public var userInfo: [String: String] { [Self.tripKey: trip.rawValue, Self.dayKey: String(firstDay)] }

    public init?(userInfo: [String: String]) {
        guard let trip = userInfo[Self.tripKey], !trip.isEmpty, let day = userInfo[Self.dayKey].flatMap(Int.init) else { return nil }
        self.init(trip: AlbumistID(trip), firstDay: day)
    }

    /// The id of a trip in Shortcuts and in the iPhone's search (`TripEntity`): a shortcut made once finds the trip also when a new
    /// analysis gave it another id.
    public var text: String { "\(trip.rawValue)@\(firstDay)" }

    public init?(text: String) {
        guard let at = text.lastIndex(of: "@"), at > text.startIndex, let day = Int(text[text.index(after: at)...]) else { return nil }
        self.init(trip: AlbumistID(String(text[..<at])), firstDay: day)
    }

    /// The trip it leads to now, nil when it is gone. After a split the id may stay with the part that began later: the part that began on
    /// this day is meant. After trips were put together, or on a new iPhone, the id is another one: the trip that began on this day, or the
    /// one that has the day. Not one that only ended on it: that is another trip, and this one is gone (BEFUNDE Z621, E4).
    public func found(among trips: [AlbumistID: ClosedRange<Int>]) -> AlbumistID? {
        if trips[trip]?.lowerBound == firstDay { return trip }
        func first(_ fits: (ClosedRange<Int>) -> Bool) -> AlbumistID? {
            trips.filter { fits($0.value) }.keys.min { $0.rawValue < $1.rawValue }
        }
        return first { $0.lowerBound == firstDay } ?? (trips[trip] == nil ? nil : trip)
            ?? first { $0.lowerBound < firstDay && firstDay < $0.upperBound }
    }
}
